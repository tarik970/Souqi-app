import 'package:sqflite/sqflite.dart';

import '../../core/utils/barcode.dart';
import '../../core/utils/normalize.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/product.dart';
import '../../domain/models/purchase.dart' show minorOfE6, unitCostE6From;
import '../../domain/models/voucher.dart' show AuditAction;
import '../sync/product_revival.dart';
import 'activity_log.dart';
import 'audit_repository.dart';
import 'average_costs.dart';
import 'stock_ledger.dart';

/// What [ProductRepository.assignBarcode] did.
enum BarcodeAssignResult {
  /// The product carries the barcode now.
  assigned,

  /// It already did.
  alreadyThere,

  /// The product has a DIFFERENT barcode and `replace` was not asked: a
  /// product has one barcode, so the caller asks the seller first.
  hasOther,

  /// Another product carries this barcode (one barcode, one product).
  takenByOther,

  /// Nothing to assign (blank), or the product is gone.
  invalid,
}

enum ProductDeleteResult {
  /// The product had no invoice/voucher history and was removed.
  deleted,

  /// The product is referenced by history and was deactivated instead.
  deactivated,
}

class ProductRepository {
  /// [logs] false: whoever calls says in the activity log what was done
  /// ("5,000 products imported" is one line, not 5,000).
  ProductRepository(this._db, {this._logs = true});

  final DatabaseExecutor _db;
  final bool _logs;

  /// "Most sold" everywhere in the app means the last 30 days.
  static const salesWindow = Duration(days: 30);

  /// As a group to filter by: the products that are in none.
  static const int withoutGroup = 0;

  /// The favorites bar never grows past this by itself (stars can exceed it).
  static const favoritesBarLimit = 12;

  /// How often each product was sold since `?` (one bound argument: the
  /// window start in epoch ms). `times` counts invoice lines — the number of
  /// sales — rather than adding quantities up, because quantities of
  /// different units cannot be compared (0.25 kg of coffee, 24 bottles).
  /// The quantity only breaks ties.
  static const _salesSubquery = '''
    SELECT ii.product_id AS pid,
           COUNT(*) AS times,
           SUM(ii.qty_thousandths) AS qty
      FROM invoice_items ii
      JOIN invoices i ON i.id = ii.invoice_id
     WHERE ii.product_id IS NOT NULL AND i.created_at >= ?
       AND i.voided_at IS NULL
     GROUP BY ii.product_id''';

  int _windowStart(DateTime? now) => (now ?? ShopClock.now())
      .toUtc()
      .subtract(salesWindow)
      .millisecondsSinceEpoch;

  /// `%` and `_` typed by the user must match themselves.
  static String _escapeLike(String text) => text
      .replaceAll('!', '!!')
      .replaceAll('%', '!%')
      .replaceAll('_', '!_');

  /// Active products matching [query] (name or code) and [kind].
  /// [includeInactive] additionally returns deactivated products.
  ///
  /// Without a query: favorites first, then by name. With a query the best
  /// match comes first — exact code or barcode, then exact name, then names
  /// (or codes) starting with the text, then names containing it — and within
  /// each group the most-sold products of the last 30 days lead. The name is
  /// compared in its normalized form (see [normalizeName]), so "السكر" finds
  /// "سكر". [groupId]: one group only (app 2.0.1); [withoutGroup] = those in
  /// none. [now] exists for tests.
  Future<List<Product>> list({
    String query = '',
    ProductKind? kind,
    bool includeInactive = false,
    bool favoritesOnly = false,
    int? groupId,
    DateTime? now,
  }) async {
    final where = StringBuffer('1 = 1');
    final whereArgs = <Object?>[];
    if (!includeInactive) {
      where.write(' AND p.is_active = 1');
    }
    if (kind != null) {
      where.write(' AND p.kind = ?');
      whereArgs.add(kind.db);
    }
    if (favoritesOnly) {
      where.write(' AND p.is_favorite = 1');
    }
    if (groupId == withoutGroup) {
      where.write(' AND p.group_id IS NULL');
    } else if (groupId != null) {
      where.write(' AND p.group_id = ?');
      whereArgs.add(groupId);
    }
    final q = query.trim();
    if (q.isEmpty) {
      final rows = await _db.rawQuery(
        'SELECT p.* FROM products p WHERE $where '
        'ORDER BY p.is_active DESC, p.is_favorite DESC, p.name_norm ASC',
        whereArgs,
      );
      return rows.map(Product.fromMap).toList();
    }

    final name = normalizeName(q);
    final exactCode = normalizeCode(q);
    // The barcode is compared in its canonical form (and the other form a
    // UPC-E may be stored under): "036000291452" finds "0036000291452".
    final barcodeKeys = barcodeLookupKeys(q);
    final barcodeIn = barcodeKeys.isEmpty
        ? '0'
        : 'p.barcode IN (${List.filled(barcodeKeys.length, '?').join(', ')})';
    final codePrefix = '${_escapeLike(normalizeDigits(q))}%';
    // A query that normalizes to nothing (only diacritics, say) must not turn
    // into LIKE '%%' and match every product: '' never equals a name.
    final namePrefix = name.isEmpty ? '' : '${_escapeLike(name)}%';
    final nameAnywhere = name.isEmpty ? '' : '%${_escapeLike(name)}%';

    final rows = await _db.rawQuery(
      '''
      SELECT p.*,
             CASE
               WHEN p.code = ? OR $barcodeIn THEN 0
               WHEN p.name_norm = ? THEN 1
               WHEN p.name_norm LIKE ? ESCAPE '!'
                    OR p.code LIKE ? ESCAPE '!' THEN 2
               ELSE 3
             END AS match_rank
        FROM products p
        LEFT JOIN ($_salesSubquery) s ON s.pid = p.id
       WHERE $where
         AND (p.name_norm LIKE ? ESCAPE '!'
              OR p.code LIKE ? ESCAPE '!'
              OR p.code = ?
              OR $barcodeIn)
       ORDER BY p.is_active DESC,
                match_rank ASC,
                COALESCE(s.times, 0) DESC,
                COALESCE(s.qty, 0) DESC,
                p.is_favorite DESC,
                p.name_norm ASC''',
      [
        exactCode, ...barcodeKeys, name, namePrefix, codePrefix, // CASE
        _windowStart(now), // sales subquery
        ...whereArgs,
        nameAnywhere, codePrefix, exactCode, ...barcodeKeys,
      ],
    );
    return rows.map(Product.fromMap).toList();
  }

  /// The sale screen's favorites bar: every starred product first (by name),
  /// then — when [includeAuto] — the most-sold products of the last 30 days
  /// that are not starred, until the bar holds [limit] buttons. Stars are
  /// never cut off: a shop that starred 15 products sees all 15.
  Future<List<Product>> favoritesBar({
    bool includeAuto = true,
    int limit = favoritesBarLimit,
    DateTime? now,
  }) async {
    final starred = await list(favoritesOnly: true);
    final room = limit - starred.length;
    if (!includeAuto || room <= 0) return starred;
    final rows = await _db.rawQuery(
      '''
      SELECT p.*
        FROM products p
        JOIN ($_salesSubquery) s ON s.pid = p.id
       WHERE p.is_active = 1 AND p.is_favorite = 0
       ORDER BY s.times DESC, s.qty DESC, p.name_norm ASC
       LIMIT ?''',
      [_windowStart(now), room],
    );
    return [...starred, ...rows.map(Product.fromMap)];
  }

  /// The product whose normalized name equals that of [name], if any — the
  /// duplicate guard. Inactive products count too (an active one wins), so a
  /// product the shop once deactivated is reused instead of duplicated.
  Future<Product?> findByName(String name) async {
    final normalized = normalizeName(name);
    if (normalized.isEmpty) return null;
    final rows = await _db.query(
      'products',
      where: 'name_norm = ?',
      whereArgs: [normalized],
      orderBy: 'is_active DESC, id ASC',
      limit: 1,
    );
    return rows.isEmpty ? null : Product.fromMap(rows.first);
  }

  /// The ACTIVE product, other than [excludeId], whose name is [name] once
  /// spelling is ignored — the product form's duplicate check ("ارز" when
  /// "أرز" exists). A deactivated product does not block a name: the shop
  /// put it away, and the sale's guard reuses it only when it is sold again.
  Future<Product?> findActiveByName(String name, {int? excludeId}) async {
    final normalized = normalizeName(name);
    if (normalized.isEmpty) return null;
    final rows = await _db.query(
      'products',
      where: excludeId == null
          ? 'is_active = 1 AND name_norm = ?'
          : 'is_active = 1 AND name_norm = ? AND id != ?',
      whereArgs: excludeId == null ? [normalized] : [normalized, excludeId],
      orderBy: 'id ASC',
      limit: 1,
    );
    return rows.isEmpty ? null : Product.fromMap(rows.first);
  }

  /// "Remember last price": sets the saved price to what the product was just
  /// sold for. Only when the product is priced in [currencyCode] — a price in
  /// another currency is a different number, not a new price — and never to
  /// zero. Returns whether the price changed.
  Future<bool> updatePriceFromSale(
    int id, {
    required int priceMinor,
    required String currencyCode,
    int? invoiceNo,
  }) async {
    if (priceMinor <= 0) return false;
    final before = await ActivityLog.row(_db, 'products', id);
    final changed = await _db.update(
      'products',
      {
        'price_minor': priceMinor,
        'updated_at': ShopClock.now().toUtc().millisecondsSinceEpoch,
      },
      where: 'id = ? AND currency_code = ? AND price_minor != ?',
      whereArgs: [id, currencyCode, priceMinor],
    );
    if (changed > 0) {
      await ActivityLog.productChanged(_db, id, before, invoiceNo: invoiceNo);
    }
    return changed > 0;
  }

  /// Exact lookup for the sale screen's "type a code and press Enter" flow:
  /// matches the short code first, then the barcode. Active products only.
  Future<Product?> getByExactCode(String code) async {
    final normalized = normalizeCode(code);
    if (normalized.isEmpty) return null;
    final rows = await _db.query(
      'products',
      where: 'is_active = 1 AND code = ?',
      whereArgs: [normalized],
      limit: 1,
    );
    if (rows.isNotEmpty) return Product.fromMap(rows.first);
    final byBarcode = await findByBarcode(code);
    return byBarcode != null && byBarcode.isActive ? byBarcode : null;
  }

  /// Whether a product with this id still exists.
  Future<bool> exists(int id) async {
    final rows = await _db.query(
      'products',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<Product?> getById(int id) async {
    final rows =
        await _db.query('products', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Product.fromMap(rows.first);
  }

  /// A barcode as it is stored and looked up: THE barcode normalizer
  /// ([normalizeBarcodeOrNull] in core/utils/barcode.dart — the camera, a
  /// hardware scanner, the product form, the search and the unique index
  /// all go through it). Null for nothing at all.
  static String? normalizeBarcode(String? barcode) =>
      normalizeBarcodeOrNull(barcode);

  /// The first product (other than [excludeId]) carrying [barcode] in any
  /// of its stored forms ([barcodeLookupKeys]): the canonical form first,
  /// then an active product, then the oldest.
  Future<Product?> _carrying(String barcode, {int? excludeId}) async {
    final keys = barcodeLookupKeys(barcode);
    if (keys.isEmpty) return null;
    final marks = List.filled(keys.length, '?').join(', ');
    final rows = await _db.rawQuery(
      'SELECT * FROM products WHERE barcode IN ($marks)'
      '${excludeId == null ? '' : ' AND id != ?'} '
      'ORDER BY barcode = ? DESC, is_active DESC, id ASC LIMIT 1',
      [...keys, ?excludeId, keys.first],
    );
    return rows.isEmpty ? null : Product.fromMap(rows.first);
  }

  /// The product carrying [barcode] — active or not, the active one first.
  Future<Product?> findByBarcode(String barcode) => _carrying(barcode);

  /// True when [barcode] is already on a different product (one barcode,
  /// one product: a scan must never have to choose).
  ///
  /// A barcode on a PACKAGE (schema version 10) is taken too — also for
  /// the package's own product ([excludeId]): the carton and the piece
  /// cannot share one.
  Future<bool> isBarcodeTaken(String barcode, {int? excludeId}) async =>
      await barcodeOwner(barcode, excludeId: excludeId) != null;

  /// The product other than [excludeId] that carries [barcode], if any —
  /// on itself, or on one of its packages.
  Future<Product?> barcodeOwner(String barcode, {int? excludeId}) async =>
      await _carrying(barcode, excludeId: excludeId) ??
      await _packageOwner(barcode);

  /// The product one of whose packages carries [barcode].
  Future<Product?> _packageOwner(String barcode) async {
    final keys = barcodeLookupKeys(barcode);
    if (keys.isEmpty) return null;
    final marks = List.filled(keys.length, '?').join(', ');
    final rows = await _db.rawQuery(
      'SELECT p.* FROM product_packages k '
      'JOIN products p ON p.id = k.product_id '
      'WHERE k.barcode IN ($marks) '
      'ORDER BY p.is_active DESC, k.id ASC LIMIT 1',
      keys,
    );
    return rows.isEmpty ? null : Product.fromMap(rows.first);
  }

  /// Puts [barcode] on product [id] NOW — "link this barcode to an existing
  /// product" on the sale screen, and a name typed for an unknown barcode
  /// that turned out to be a product the shop already has. A product with a
  /// different barcode keeps it unless [replace] (the seller was asked); a
  /// barcode another product carries is never moved.
  Future<BarcodeAssignResult> assignBarcode(
    int id,
    String barcode, {
    bool replace = false,
  }) async {
    final normalized = normalizeBarcode(barcode);
    if (normalized == null) return BarcodeAssignResult.invalid;
    final product = await getById(id);
    if (product == null) return BarcodeAssignResult.invalid;
    if (barcodeLookupKeys(normalized).contains(product.barcode)) {
      return BarcodeAssignResult.alreadyThere;
    }
    if (await isBarcodeTaken(normalized, excludeId: id)) {
      return BarcodeAssignResult.takenByOther;
    }
    if (product.barcode != null && !replace) {
      return BarcodeAssignResult.hasOther;
    }
    await _change(
      id,
      (db) => db.update(
        'products',
        {
          'barcode': normalized,
          'updated_at': ShopClock.now().toUtc().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [id],
      ),
    );
    await _revive();
    return BarcodeAssignResult.assigned;
  }

  /// Gives a product the barcode it was first sold under, unless it has one
  /// or another product does.
  Future<void> adoptBarcode(int id, String barcode) async {
    final normalized = normalizeBarcode(barcode);
    if (normalized == null || await isBarcodeTaken(normalized, excludeId: id)) {
      return;
    }
    await _change(
      id,
      (db) => db.update(
        'products',
        {
          'barcode': normalized,
          'updated_at': ShopClock.now().toUtc().millisecondsSinceEpoch,
        },
        where: 'id = ? AND barcode IS NULL',
        whereArgs: [id],
      ),
    );
    await _revive();
  }

  /// Changes product [id] with [write], and says in the activity log what
  /// changed (app 2.0.4) — both or neither.
  Future<void> _change(
    int id,
    Future<void> Function(DatabaseExecutor db) write,
  ) =>
      ActivityLog.atomic(_db, (db) async {
        final before = await ActivityLog.row(db, 'products', id);
        await write(db);
        if (_logs) await ActivityLog.productChanged(db, id, before);
      });

  /// A short code as it is stored and looked up: [normalizeCode] (Western
  /// digits, no spaces or dashes, upper case) — the form every lookup
  /// compares with. Stored as typed, "١٠١" from an Arabic keyboard could
  /// never be found by typing 101, or ١٠١. Null for nothing at all.
  static String? normalizeProductCode(String? code) {
    if (code == null) return null;
    final normalized = normalizeCode(code);
    return normalized.isEmpty ? null : normalized;
  }

  /// True when [code] is already used by a different product.
  Future<bool> isCodeTaken(String code, {int? excludeId}) async {
    code = normalizeCode(code);
    final rows = await _db.query(
      'products',
      columns: ['id'],
      where: excludeId == null ? 'code = ?' : 'code = ? AND id != ?',
      whereArgs: excludeId == null ? [code] : [code, excludeId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  /// [revive]: false only for `ProductRevival` itself, which is making a
  /// deleted product again and links its sales in the same breath.
  Future<int> insert(Product product, {bool revive = true}) async {
    final now = ShopClock.now().toUtc().millisecondsSinceEpoch;
    final id = await ActivityLog.atomic(_db, (db) async {
      final id = await db.insert('products', {
        ..._toRow(product),
        'created_at': now,
        'updated_at': now,
      });
      // (`ProductRevival` says what it does itself.)
      if (revive && _logs) await ActivityLog.productMade(db, id);
      return id;
    });
    if (revive) await _revive();
    return id;
  }

  Future<void> update(Product product) async {
    await _change(
      product.id!,
      (db) => db.update(
        'products',
        {
          ..._toRow(product),
          'updated_at': ShopClock.now().toUtc().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [product.id],
      ),
    );
    await _averageAgain(product.id!);
    await _revive();
  }

  /// The cost a product was GIVEN is what its average starts from (app
  /// 2.0.1): it is worked out again. Nothing in a shop without purchases.
  Future<void> _averageAgain(int id) async {
    await AverageCosts.ownCostChanged(_db, id);
    await AverageCosts.refresh(_db, productId: id);
  }

  /// What ONE unit of the product costs the shop, typed while it is counted
  /// (app 2.0.0) or under "Correct the cost" (app 2.0.1) — in
  /// [currencyCode].
  ///
  /// A product WITH AN AVERAGE gets a `COST` entry: from now on it costs
  /// that, and what was sold keeps the cost it was sold with. [package]
  /// (app 2.0.5): [costMinor] is what a whole package of it costs. Said in the
  /// activity log, with [reason].
  Future<void> setCost(
    int id, {
    required int costMinor,
    required String currencyCode,
    String? reason,
    ({String name, int factorThousandths})? package,
  }) async {
    final unitE6 = unitCostE6From(
      costMinor,
      factorThousandths: package?.factorThousandths,
    );
    if (await AverageCosts.has(_db, id)) {
      final was = await AverageCosts.now(_db, id);
      await StockLedger.setCost(
        _db,
        productId: id,
        costE6: unitE6,
        currencyCode: currencyCode,
        note: reason,
      );
      final note = reason?.trim() ?? '';
      await AuditRepository(_db).log(
        AuditAction.costSet,
        entityType: 'product',
        entityId: id,
        details: {
          'cash_amount': costMinor,
          'currency': currencyCode,
          'package': package?.name,
          'was_e6': was.averageE6,
          'was_currency': was.currencyCode,
          'reason': note.isEmpty ? null : note,
        },
      );
      return;
    }
    await _change(
      id,
      (db) => db.update(
        'products',
        {
          'cost_minor': minorOfE6(unitE6),
          'cost_currency_code': currencyCode,
          'updated_at': ShopClock.now().toUtc().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [id],
      ),
    );
    await _averageAgain(id);
  }

  Future<void> setFavorite(int id, bool favorite) async {
    await _db.update(
      'products',
      {
        'is_favorite': favorite ? 1 : 0,
        'updated_at': ShopClock.now().toUtc().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// WHOM THIS PRODUCT IS ORDERED FROM (app 2.0.6); null = whoever it was
  /// last bought from.
  Future<void> setSupplier(int id, int? supplierId) => _change(
        id,
        (db) => db.update(
          'products',
          {
            'supplier_id': supplierId,
            'updated_at': ShopClock.now().toUtc().millisecondsSinceEpoch,
          },
          // (Already so: nothing is written, as in [setActive].)
          where: supplierId == null
              ? 'id = ? AND supplier_id IS NOT NULL'
              : 'id = ? AND supplier_id IS NOT ?',
          whereArgs: [id, ?supplierId],
        ),
      );

  /// The supplier chosen for a product; null = none is.
  Future<int?> supplierOf(int id) async => Sqflite.firstIntValue(
        await _db.query(
          'products',
          columns: ['supplier_id'],
          where: 'id = ?',
          whereArgs: [id],
        ),
      );

  Future<void> setActive(int id, bool active) => _change(
        id,
        (db) => db.update(
          'products',
          {
            'is_active': active ? 1 : 0,
            'updated_at': ShopClock.now().toUtc().millisecondsSinceEpoch,
          },
          // Already so: nothing is written. (A stamp that moves while no
          // column of the row changes is never sent — the main device's copy
          // of the row would differ from every other device's for good.)
          where: 'id = ? AND is_active IS NOT ?',
          whereArgs: [id, active ? 1 : 0],
        ),
      );

  /// Hard-deletes the product unless it is referenced by invoice items or
  /// voucher stock, has stock movements (app 2.0.0), or is the default
  /// package of a customer's account; then
  /// it is deactivated so history — and the account's package — stay intact.
  ///
  /// The schema alone would let the delete through and quietly clear the
  /// account's package (ON DELETE SET NULL); a renewal would then open with
  /// an empty cart and nobody would know why.
  Future<ProductDeleteResult> delete(int id) async {
    final used = Sqflite.firstIntValue(await _db.rawQuery(
          'SELECT EXISTS('
          '  SELECT 1 FROM invoice_items WHERE product_id = ?'
          '  UNION ALL'
          '  SELECT 1 FROM voucher_batches WHERE product_id = ?'
          '  UNION ALL'
          '  SELECT 1 FROM customer_accounts WHERE default_product_id = ?'
          '  UNION ALL'
          '  SELECT 1 FROM stock_movements WHERE product_id = ?'
          '  UNION ALL'
          '  SELECT 1 FROM archived_stock WHERE product_id = ?'
          '  UNION ALL'
          '  SELECT 1 FROM purchase_items WHERE product_id = ?'
          '  UNION ALL'
          '  SELECT 1 FROM purchase_order_items WHERE product_id = ?'
          '  UNION ALL'
          '  SELECT 1 FROM stock_transfer_items WHERE product_id = ?'
          '  UNION ALL'
          '  SELECT 1 FROM stocktake_lines WHERE product_id = ?'
          ')',
          [id, id, id, id, id, id, id, id, id],
        )) ==
        1;
    if (used) {
      await setActive(id, false);
      return ProductDeleteResult.deactivated;
    }
    // THE MAIN DEVICE REMEMBERS WHAT IT DELETES (app 1.4.3,
    // `ProductRevival`), in the same transaction: a counter that has not
    // heard may still sell the product, and the day it is made again those
    // sales are linked to it.
    await ActivityLog.atomic(_db, (db) async {
      final gone = await ActivityLog.row(db, 'products', id);
      await ProductRevival.rememberId(db, id);
      await db.delete('products', where: 'id = ?', whereArgs: [id]);
      if (gone == null || !_logs) return;
      // (Without a link: the row is not there any more.)
      await AuditRepository(db).log(
        AuditAction.productDelete,
        productName: gone['name'] as String?,
        details: {
          'from': gone['price_minor'],
          'currency': gone['currency_code'],
          'barcode': gone['barcode'],
        },
      );
    });
    return ProductDeleteResult.deleted;
  }

  /// A PRODUCT WAS SAVED (app 1.4.3): on the main device, sales of a
  /// deleted product that carried this barcode are linked to it
  /// (`ProductRevival.sweep` — two counts when nothing waits, and on every
  /// other device).
  Future<void> _revive() => ProductRevival.sweep(_db);

  Map<String, Object?> _toRow(Product p) => rowOf(p);

  static Map<String, Object?> rowOf(Product p) {
    final isService = p.kind == ProductKind.service;
    return {
      'name': p.name.trim(),
      'name_norm': normalizeName(p.name),
      'code': normalizeProductCode(p.code),
      'barcode': normalizeBarcode(p.barcode),
      'kind': p.kind.db,
      'unit_id': isService ? null : p.unitId,
      'price_minor': p.priceMinor,
      'currency_code': p.currencyCode,
      'is_favorite': p.isFavorite ? 1 : 0,
      'is_active': p.isActive ? 1 : 0,
      'requires_account': isService && p.requiresAccount ? 1 : 0,
      'sold_from_code_stock': isService && p.soldFromCodeStock ? 1 : 0,
      'low_stock_threshold': p.lowStockThreshold,
      'tax_rate_bp': p.taxRateBp,
      'cost_minor': p.costMinor,
      // Kept only while something is priced in it: the product's own cost,
      // or (the caller's business) one of its packages'.
      'cost_currency_code': p.costCurrencyCode,
    };
  }
}
