import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../core/utils/normalize.dart';
import '../../domain/models/product.dart';
import '../../domain/models/voucher.dart';
import '../db/sync_schema.dart';
import '../repositories/audit_repository.dart';
import '../repositories/product_repository.dart';
import '../repositories/stock_ledger.dart';
import 'review_list.dart';
import 'sync_spec.dart';
import 'sync_store.dart';

/// A DELETED PRODUCT MADE AGAIN (app 1.4.3). The owner: "Restoring a
/// deleted product by re-creating it (same barcode) links back cleanly, no
/// duplicates."
///
/// THE STORY. The main device deletes a product nothing was sold of — for
/// good, the row is gone (`ProductRepository.delete`). A counter that has
/// not heard goes on selling it. Its lines arrive naming a product that no
/// longer exists; until 1.4.3 they lost the link for good and the owner
/// found "sold a deleted product" on the review list with nothing to do
/// about it. When the product is made again — the shop typed it in once
/// more, scanned the same barcode — it is a NEW row; nothing tied the old
/// sales to it.
///
/// WHAT THE MAIN DEVICE REMEMBERS — `sync_state`, never synced:
/// `pgone:<uuid of the deleted product>` → JSON
///
///     barcode, code, name, name_norm   what it was known by
///     row                              its other values (price, kind, …),
///                                      for making it again as it was
///     to                               the uuid of the product that stands
///                                      in for it, once one does
///     lines                            the sold lines (uuids) that arrived
///                                      for it and have no product yet
///
/// written in the transaction that deletes the product ([remember]: the
/// main device's own delete, and a counter's delete the main device carries
/// out), dropped with the product's tombstone — when every device has heard
/// of the delete, nobody can sell it any more — unless lines still wait for
/// it ([tidy]).
///
/// THE RULES
///  1. A LINK TO THE DELETED PRODUCT ARRIVES (a line of a sale, of a
///     return, an account's package) and a product stands in for it — the
///     one it was linked to before, else THE PRODUCT THAT CARRIES ITS
///     BARCODE: the row is linked to that product, as if the counter had
///     sold it ([ProductRevivalRun.standIn]). No review item; one audit
///     line (`PRODUCT_RELINKED`). The row is the main device's from there
///     on and travels back to the counter, which so holds the same link.
///  2. NO PRODUCT STANDS IN: as before the line keeps its own name and
///     price, without a product, and the owner finds it on the review list
///     (`SYNC_SOLD_DELETED`) — now with what the product was, and
///     remembered here ([ProductRevivalRun.orphan]).
///  3. THE PRODUCT IS MADE AGAIN LATER (the product form saved, a counter's
///     new product arrived, the review list is read): the lines that wait
///     are linked and their items leave the list by themselves ([sweep]).
///  4. "BRING IT BACK" on the review item ([bringBack]): the product that
///     carries the barcode, else one of the same name (switched on again
///     when it was off), else the product MADE AGAIN from what is
///     remembered — never a second product. Every line that waited for it
///     is linked, every one of its items leaves the list.
///  5. TWO DEVICES MADE IT AGAIN WHILE APART ([ProductRevivalRun.twin]):
///     a NEW product arrives whose barcode a product on sale here carries,
///     of the same name, kind, unit and currency — they are ONE product.
///     The main device keeps its own row; the device's uuid becomes another
///     name for it (`alias:products:<uuid>`, as for a package made twice),
///     and the device is told to drop its row: everything it sold of it
///     arrives under the alias, is linked to the row that stays, and
///     travels back. Another name under the same barcode is NOT the same
///     product: the second goes without the barcode and the owner is asked
///     (`SYNC_DUPLICATE`), as before.
///
/// WHY NOT AN ALIAS FOR THE DELETED PRODUCT TOO. An alias also redirects
/// the row ITSELF: a counter's late delete of the old product would delete
/// the one made again, a late edit of the old one would change it. A
/// deleted product stays deleted; only LINKS to it are led to its stand-in.
///
/// Nothing here is new schema: keys of the main device's own `sync_state`.
abstract final class ProductRevival {
  /// MAIN DEVICE, `sync_state`: what a hard-deleted product was.
  static const String prefix = 'pgone:';

  /// How many waiting lines one deleted product remembers.
  static const int maxLines = 500;

  /// What is kept of the deleted row besides its names, for making it
  /// again as it was.
  static const List<String> _kept = [
    'kind',
    'unit_id',
    'price_minor',
    'currency_code',
    'requires_account',
    'sold_from_code_stock',
    'low_stock_threshold',
    'tax_rate_bp',
    'cost_minor',
    'cost_currency_code',
    'track_stock',
  ];

  static Future<bool> _isHub(DatabaseExecutor db) async {
    final rows = await db.query(
      'local_state',
      columns: ['role'],
      where: 'id = 1',
      limit: 1,
    );
    return rows.isNotEmpty && rows.first['role'] == 'H';
  }

  static Future<Map<String, Object?>?> _read(
    DatabaseExecutor db,
    String uuidHex,
  ) async {
    final value = await SyncStore(db).readString('$prefix$uuidHex');
    if (value == null) return null;
    try {
      final decoded = jsonDecode(value);
      return decoded is Map ? decoded.cast<String, Object?>() : null;
    } on FormatException {
      return null;
    }
  }

  static Future<void> _write(
    DatabaseExecutor db,
    String uuidHex,
    Map<String, Object?> memory,
  ) =>
      SyncStore(db).write(
        '$prefix$uuidHex',
        jsonEncode({
          for (final MapEntry(:key, :value) in memory.entries)
            if (value != null && !(value is List && value.isEmpty)) key: value,
        }),
      );

  static List<String> _linesOf(Map<String, Object?>? memory) => [
        if (memory?['lines'] case final List<Object?> lines)
          for (final line in lines)
            if (line is String) line,
      ];

  /// THE MAIN DEVICE IS DELETING THE PRODUCT [product] (a row of
  /// `products`, read before the delete) — call it in the transaction that
  /// deletes it. Nothing on any other device.
  static Future<void> remember(
    DatabaseExecutor db,
    Map<String, Object?> product,
  ) async {
    final uuid = product['uuid'];
    if (uuid is! Uint8List || !await _isHub(db)) return;
    // Its group (app 2.0.2): kept by the group's uuid — an id means nothing
    // on another device, and the product made again goes back into it.
    String? group;
    if (product['group_id'] case final int groupId) {
      final rows = await db.query(
        'product_groups',
        columns: ['uuid'],
        where: 'id = ?',
        whereArgs: [groupId],
        limit: 1,
      );
      if (rows.isNotEmpty) group = SyncSchema.uuidText(rows.first['uuid']);
    }
    await _write(db, SyncSchema.uuidText(uuid), {
      'group': group,
      'barcode': product['barcode'],
      'code': product['code'],
      'name': product['name'],
      'name_norm': product['name_norm'],
      'row': {
        for (final column in _kept)
          if (product[column] != null) column: product[column],
      },
    });
  }

  /// [remember] for the product with the id [id].
  static Future<void> rememberId(DatabaseExecutor db, int id) async {
    final rows =
        await db.query('products', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isNotEmpty) await remember(db, rows.first);
  }

  static Future<Map<String, Object?>?> _product(
    DatabaseExecutor db,
    String where,
    List<Object?> args,
  ) async {
    final rows = await db.rawQuery(
      'SELECT * FROM products WHERE $where '
      'ORDER BY is_active DESC, id ASC LIMIT 1',
      args,
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// THE PRODUCT THAT STANDS IN for the deleted one [memory] speaks of: the
  /// one it was led to before, else the one that carries its barcode.
  static Future<Map<String, Object?>?> _standIn(
    DatabaseExecutor db,
    Map<String, Object?> memory,
  ) async {
    final to = SyncSchema.uuidFromText(memory['to'] as String?);
    if (to != null) {
      final product = await _product(db, 'uuid = ?', [to]);
      if (product != null) return product;
    }
    final barcode = memory['barcode'];
    if (barcode is String && barcode.isNotEmpty) {
      return _product(db, 'barcode = ?', [barcode]);
    }
    return null;
  }

  /// Links the sold lines [lines] (uuids of `invoice_items`) that have no
  /// product to [productId] — and what was returned of them. Ordinary
  /// changes of the main device's rows: they travel. Returns how many
  /// lines.
  static Future<int> _link(
    DatabaseExecutor db,
    int productId,
    Iterable<String> lines,
  ) async {
    var linked = 0;
    for (final hex in lines) {
      final uuid = SyncSchema.uuidFromText(hex);
      if (uuid == null) continue;
      final changed = await db.rawUpdate(
        'UPDATE invoice_items SET product_id = ? '
        'WHERE uuid = ? AND product_id IS NULL',
        [productId, uuid],
      );
      if (changed == 0) continue;
      linked += changed;
      await db.rawUpdate(
        'UPDATE invoice_return_items SET product_id = ? '
        'WHERE product_id IS NULL AND invoice_item_id = '
        '(SELECT id FROM invoice_items WHERE uuid = ?)',
        [productId, uuid],
      );
      await StockLedger.relinked(db, productId: productId, saleLine: uuid);
    }
    return linked;
  }

  /// The lines "sold a deleted product" the owner has not answered: the id
  /// of the audit line → its details.
  static Future<Map<int, Map<String, Object?>>> _openItems(
    DatabaseExecutor db,
  ) async {
    final keys = await SyncStore(db).readPrefix(ReviewList.prefix);
    final ids = [
      for (final key in keys.keys)
        if (int.tryParse(key.substring(ReviewList.prefix.length))
            case final int id)
          id,
    ];
    final out = <int, Map<String, Object?>>{};
    for (var i = 0; i < ids.length; i += 400) {
      final part = ids.sublist(i, i + 400 > ids.length ? ids.length : i + 400);
      for (final row in await db.rawQuery(
        'SELECT id, details FROM audit_log WHERE action = ? '
        'AND id IN (${List.filled(part.length, '?').join(', ')})',
        [AuditAction.syncSoldDeleted.db, ...part],
      )) {
        final details = row['details'];
        if (details is! String) continue;
        try {
          final decoded = jsonDecode(details);
          if (decoded is Map) {
            out[row['id']! as int] = decoded.cast<String, Object?>();
          }
        } on FormatException {
          // Not a line this version wrote.
        }
      }
    }
    return out;
  }

  static Future<void> _close(DatabaseExecutor db, Iterable<int> items) async {
    final store = SyncStore(db);
    for (final id in items) {
      await store.write(
        '${ReviewList.prefix}${id.toString().padLeft(12, '0')}',
        null,
      );
    }
  }

  // ---- The lines that wait are linked by themselves ------------------------

  /// THE MAIN DEVICE LOOKS WHETHER A PRODUCT THAT WAS DELETED AND SOLD IS
  /// THERE AGAIN: every line that waits for a deleted product whose barcode
  /// a product carries now is linked to that product, and its item leaves
  /// the review list. Called when a product was saved, when a batch of a
  /// device is in, and when the review list is read; costs two counts when
  /// nothing waits (always, on a device that is not the main device).
  ///
  /// Returns how many lines were linked.
  static Future<int> sweep(DatabaseExecutor db) async {
    final store = SyncStore(db);
    if (await store.countPrefix(prefix) == 0 &&
        await store.countPrefix(ReviewList.prefix) == 0) {
      return 0;
    }
    if (!await _isHub(db)) return 0;
    if ((await _plan(db)).isEmpty) return 0;
    if (db is Database) {
      return db.transaction((txn) async => _apply(txn, await _plan(txn)));
    }
    return _apply(db, await _plan(db));
  }

  static Future<List<_Relink>> _plan(DatabaseExecutor db) async {
    final plans = <String, _Relink>{};
    final records = await SyncStore(db).readPrefix(prefix);
    for (final key in records.keys) {
      final old = key.substring(prefix.length);
      final memory = await _read(db, old);
      final lines = _linesOf(memory);
      if (memory == null || lines.isEmpty) continue;
      final product = await _standIn(db, memory);
      if (product == null) continue;
      plans[old] = _Relink(old, memory, product)..lines.addAll(lines);
    }
    for (final MapEntry(key: id, value: details)
        in (await _openItems(db)).entries) {
      final row = details['row'];
      final product = details['product'];
      final old = product is String ? product : 'line:$id';
      var plan = plans[old];
      if (plan == null) {
        // Nothing is remembered of the product any more (every device had
        // heard of the delete): the line itself says what it was.
        final memory = (product is String ? await _read(db, product) : null) ??
            {'barcode': details['barcode'], 'name': details['name']};
        final standIn = await _standIn(db, memory);
        if (standIn == null) continue;
        plan = plans[old] = _Relink(
          product is String ? product : null,
          memory,
          standIn,
        );
      }
      plan.items.add(id);
      if (row is String) plan.lines.add(row);
    }
    return plans.values.toList();
  }

  static Future<int> _apply(DatabaseExecutor db, List<_Relink> plans) async {
    var total = 0;
    for (final plan in plans) {
      final id = plan.product['id']! as int;
      final linked = await _link(db, id, plan.lines);
      await _close(db, plan.items);
      final old = plan.old;
      if (old != null && await _read(db, old) != null) {
        await _write(db, old, {
          ...plan.memory,
          'to': SyncSchema.uuidText(plan.product['uuid']),
          'lines': null,
        });
      }
      total += linked;
      if (linked == 0 && plan.items.isEmpty) continue;
      await AuditRepository(db).log(
        AuditAction.productRelinked,
        productId: id,
        productName: plan.product['name'] as String?,
        entityType: 'product',
        entityId: id,
        details: {
          'lines': linked,
          'was_name': _otherName(plan.memory, plan.product),
          'barcode': plan.memory['barcode'],
        },
      );
    }
    return total;
  }

  /// The deleted product's name, when the product that stands in for it is
  /// called something else.
  static String? _otherName(
    Map<String, Object?> memory,
    Map<String, Object?> product,
  ) {
    final name = memory['name'];
    if (name is! String || name.trim().isEmpty) return null;
    return normalizeName(name) == product['name_norm'] ? null : name;
  }

  // ---- "Bring it back" -----------------------------------------------------

  /// THE OWNER'S ANSWER "BRING IT BACK" to the review item [line] (`SYNC_
  /// SOLD_DELETED`), inside the answer's transaction: see the class comment,
  /// rule 4. [ReviewRestore.gone] when neither a product nor a line is left
  /// to bring anything back from.
  static Future<ReviewRestore> bringBack(
    DatabaseExecutor txn,
    AuditEntry line, {
    String? approvedBy,
  }) async {
    if (!await _isHub(txn)) return ReviewRestore.notPossible;
    final details = line.details;
    final row = details['row'];
    final old = details['product'] is String ? details['product']! as String : null;
    final record = old == null ? null : await _read(txn, old);
    final lines = <String>{if (row is String) row, ..._linesOf(record)};
    final items = <int>{line.id};
    if (old != null) {
      for (final MapEntry(key: id, value: other)
          in (await _openItems(txn)).entries) {
        if (other['product'] != old) continue;
        items.add(id);
        if (other['row'] case final String otherRow) lines.add(otherRow);
      }
    }
    // What the sale itself kept of the product: the first line that is
    // still here.
    Map<String, Object?>? sold;
    for (final hex in lines) {
      final uuid = SyncSchema.uuidFromText(hex);
      if (uuid == null) continue;
      final rows = await txn.query(
        'invoice_items',
        where: 'uuid = ?',
        whereArgs: [uuid],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        sold = rows.first;
        break;
      }
    }
    final soldName = sold?['product_name'] as String?;
    final soldNorm = sold?['product_name_norm'] as String?;
    final name = _text(record?['name']) ??
        _text(details['name']) ??
        _text(soldName) ??
        _text(details['names']);
    final memory = <String, Object?>{
      'barcode': record?['barcode'] ?? details['barcode'],
      'code': record?['code'] ?? details['code'] ?? sold?['product_code'],
      'name': name,
      'name_norm': _text(record?['name_norm']) ??
          _text(details['name_norm']) ??
          _text(soldNorm) ??
          (name == null ? null : normalizeName(name)),
      'row': record?['row'],
      'to': record?['to'],
      'group': record?['group'],
    };

    final products = ProductRepository(txn);
    var product = await _standIn(txn, memory);
    final norm = memory['name_norm'];
    if (product == null && norm is String && norm.isNotEmpty) {
      product = await _product(txn, 'name_norm = ?', [norm]);
    }
    var made = false;
    var switchedOn = false;
    final int id;
    if (product == null) {
      if (sold == null && record == null) return ReviewRestore.gone;
      id = await _make(txn, memory, sold);
      made = true;
      product = (await _product(txn, 'id = ?', [id]))!;
    } else {
      id = product['id']! as int;
      if (product['is_active'] == 0) {
        await products.setActive(id, true);
        switchedOn = true;
      }
    }
    final linked = await _link(txn, id, lines);
    await _close(txn, items);
    if (old != null && record != null) {
      await _write(txn, old, {
        ...record,
        'to': SyncSchema.uuidText(product['uuid']),
        'lines': null,
      });
    }
    // The product of that name takes the barcode the deleted one had: the
    // next scan finds it. (After the lines: the product form's own sweep
    // has nothing left to do.)
    final barcode = memory['barcode'];
    if (!made && product['barcode'] == null && barcode is String) {
      await products.adoptBarcode(id, barcode);
    }
    await AuditRepository(txn).log(
      AuditAction.productRelinked,
      productId: id,
      productName: product['name'] as String?,
      entityType: 'product',
      entityId: id,
      details: {
        'lines': linked,
        'made': made ? 1 : null,
        'on_sale_again': switchedOn ? 1 : null,
        'was_name': _otherName(memory, product),
        'barcode': barcode,
        'approved_by': approvedBy,
      },
    );
    return ReviewRestore.done;
  }

  static String? _text(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;

  /// MAKES THE DELETED PRODUCT AGAIN: as it was when the main device still
  /// remembers its values, else from what the sale kept of it ([sold]: its
  /// kind, its unit by name, the price and currency it was sold at) — with
  /// the barcode and the code it had, unless something else took them
  /// meanwhile.
  static Future<int> _make(
    DatabaseExecutor txn,
    Map<String, Object?> memory,
    Map<String, Object?>? sold,
  ) async {
    final products = ProductRepository(txn);
    final was = memory['row'] is Map
        ? (memory['row']! as Map).cast<String, Object?>()
        : const <String, Object?>{};
    final kind = ProductKind.fromDb(
      (was['kind'] ?? sold?['kind'] ?? ProductKind.goods.db) as String,
    );
    int? unitId;
    if (kind == ProductKind.goods) {
      final remembered = was['unit_id'];
      if (remembered is int) {
        final rows = await txn.query(
          'units',
          columns: ['id'],
          where: 'id = ?',
          whereArgs: [remembered],
          limit: 1,
        );
        if (rows.isNotEmpty) unitId = remembered;
      } else if (was.isEmpty) {
        final unit = _text(sold?['base_unit_name']) ?? _text(sold?['unit_name']);
        if (unit != null) {
          final rows = await txn.rawQuery(
            'SELECT id FROM units WHERE name_ar = ? OR name_en = ? '
            'ORDER BY is_active DESC, id ASC LIMIT 1',
            [unit, unit],
          );
          if (rows.isNotEmpty) unitId = rows.first['id'] as int?;
        }
      }
    }
    Future<bool> currencyExists(Object? code) async =>
        code is String &&
        (await txn.query(
          'currencies',
          columns: ['code'],
          where: 'code = ?',
          whereArgs: [code],
          limit: 1,
        ))
            .isNotEmpty;

    int price;
    String currency;
    if (was['price_minor'] is int && await currencyExists(was['currency_code'])) {
      price = was['price_minor']! as int;
      currency = was['currency_code']! as String;
    } else {
      // The price of one BASE unit: a line sold by the package says how
      // many base units the package holds.
      price = (sold?['orig_unit_price_minor'] as int?) ?? 0;
      final factor = sold?['package_factor_thousandths'];
      if (factor is int && factor > 0 && factor != 1000) {
        price = (price * 1000 + factor ~/ 2) ~/ factor;
      }
      currency = (sold?['orig_currency_code'] as String?) ?? '';
    }
    final costCurrency = was['cost_currency_code'];
    final keepsCost = await currencyExists(costCurrency);
    var code = _text(memory['code']);
    if (code != null && await products.isCodeTaken(code)) code = null;
    var barcode = _text(memory['barcode']);
    if (barcode != null && await products.isBarcodeTaken(barcode)) {
      barcode = null;
    }
    final id = await products.insert(
      Product(
        name: (memory['name'] as String?) ?? '',
        code: code,
        barcode: barcode,
        kind: kind,
        unitId: unitId,
        priceMinor: price,
        currencyCode: currency,
        requiresAccount: was['requires_account'] == 1,
        soldFromCodeStock: was['sold_from_code_stock'] == 1,
        lowStockThreshold: was['low_stock_threshold'] as int?,
        taxRateBp: was['tax_rate_bp'] as int?,
        costMinor: keepsCost ? was['cost_minor'] as int? : null,
        costCurrencyCode: keepsCost ? costCurrency as String? : null,
      ),
      // The caller links the lines itself, and says so once.
      revive: false,
    );
    // Counted or not (app 2.0.0): as it was.
    if (was['track_stock'] case final int tracked) {
      await txn.update(
        'products',
        {'track_stock': tracked},
        where: 'id = ?',
        whereArgs: [id],
      );
    }
    // In its group again (app 2.0.2), when the group is still there — the
    // way `ProductGroupRepository.assign` puts a product in one.
    final group = SyncSchema.uuidFromText(memory['group'] as String?);
    if (group != null) {
      await txn.rawUpdate(
        'UPDATE products SET group_id = '
        '(SELECT g.id FROM product_groups g WHERE g.uuid = ?) '
        'WHERE id = ? AND EXISTS '
        '(SELECT 1 FROM product_groups g WHERE g.uuid = ?)',
        [group, id, group],
      );
    }
    return id;
  }

  // ---- On a counter: a delete that waits for the sale ----------------------

  /// A COUNTER IS TOLD THAT THE PRODUCT [uuid] IS GONE (the main device
  /// deleted it, or found it is a product the main device holds under
  /// another uuid — rule 5) WHILE A LINE IT SOLD OF THE PRODUCT HAS NOT GONE
  /// UP YET (a sale made between its upload and the news, on a connection
  /// that stays open). Deleted now, the product would take the line's link
  /// along without a word, and the line would go up naming no product: the
  /// main device could neither link it to the product made again nor put
  /// it on the review list. So the delete WAITS (the reason, else null):
  /// the line goes up first, still naming the product — and the main
  /// device deals with it by the rules above —, and the delete is carried
  /// out at the next batch after that.
  static Future<String?> deleteMustWait(
    DatabaseExecutor db,
    Uint8List uuid,
  ) async {
    final product = await db.query(
      'products',
      columns: ['id'],
      where: 'uuid = ?',
      whereArgs: [uuid],
      limit: 1,
    );
    if (product.isEmpty) return null;
    final id = product.first['id'];
    for (final table in const [
      'invoice_items',
      'invoice_return_items',
      'stock_movements',
    ]) {
      // (On a counter every line of its log is one it has not sent.)
      final unsent = await db.rawQuery(
        'SELECT 1 FROM "$table" t WHERE t.product_id = ? AND EXISTS '
        '(SELECT 1 FROM change_log l WHERE l.tbl = ? AND l.row_uuid = t.uuid) '
        'LIMIT 1',
        [id, SyncSchema.tableNo[table]],
      );
      if (unsent.isNotEmpty) return 'sold here, not sent yet ($table)';
    }
    return null;
  }

  // ---- Tidying -------------------------------------------------------------

  /// FORGETS THE DELETED PRODUCTS NOBODY CAN SELL ANY MORE (the main
  /// device's tidying of its log): those whose tombstone is gone — every
  /// device has heard of the delete — and for which no line waits without
  /// a product.
  static Future<void> tidy(DatabaseExecutor db) async {
    final store = SyncStore(db);
    final records = await store.readPrefix(prefix);
    if (records.isEmpty) return;
    final table = SyncSchema.tableNo['products'];
    for (final key in records.keys) {
      final hex = key.substring(prefix.length);
      final uuid = SyncSchema.uuidFromText(hex);
      if (uuid != null) {
        final tombstone = await db.rawQuery(
          'SELECT 1 FROM deleted_rows WHERE tbl = ? AND row_uuid = ? LIMIT 1',
          [table, uuid],
        );
        if (tombstone.isNotEmpty) continue;
        var waits = false;
        for (final line in _linesOf(await _read(db, hex))) {
          final rows = await db.rawQuery(
            'SELECT 1 FROM invoice_items WHERE uuid = ? '
            'AND product_id IS NULL LIMIT 1',
            [SyncSchema.uuidFromText(line)],
          );
          if (rows.isNotEmpty) {
            waits = true;
            break;
          }
        }
        if (waits) continue;
      }
      await store.write(key, null);
    }
  }
}

/// Lines to link to one product ([ProductRevival.sweep]).
class _Relink {
  _Relink(this.old, this.memory, this.product);

  /// The deleted product's uuid; null when only a line speaks of it.
  final String? old;
  final Map<String, Object?> memory;

  /// The product that stands in (a row of `products`).
  final Map<String, Object?> product;
  final Set<String> lines = {};

  /// The review items (ids of audit lines) that leave the list.
  final Set<int> items = {};
}

/// WHAT ONE RECEIVED BATCH DOES ABOUT DELETED PRODUCTS — the part of
/// `SyncReceiver` that is [ProductRevival]'s, inside the batch's
/// transaction. (The class comment of [ProductRevival] has the rules.)
class ProductRevivalRun {
  ProductRevivalRun(this._txn, this._device);

  final DatabaseExecutor _txn;

  /// The device the rows come from.
  final int _device;

  /// Stand-in product (id) → what this batch linked to it.
  final Map<int, _Linked> _linked = {};

  /// The device's uuid of a product → the main device's row it is.
  final Map<String, Map<String, Object?>> _twins = {};

  /// A LINK TO THE DELETED PRODUCT [parentUuid] ARRIVES in [column]'s place
  /// of [row]: the id of the product that stands in for it, or null — then
  /// the link is emptied, as ever.
  ///
  /// Never for a line of the audit log: it speaks of the product that was.
  Future<int?> standIn(String table, WireRow row, String parentUuid) async {
    if (table == 'audit_log') return null;
    final memory = await ProductRevival._read(_txn, parentUuid);
    if (memory == null) return null;
    final product = await ProductRevival._standIn(_txn, memory);
    if (product == null) return null;
    final to = SyncSchema.uuidText(product['uuid']);
    if (memory['to'] != to) {
      await ProductRevival._write(_txn, parentUuid, {...memory, 'to': to});
    }
    final id = product['id']! as int;
    final linked = _linked[id] ??= _Linked(memory, product);
    if (table == 'invoice_items') linked.lines.add(row.uuidHex);
    return id;
  }

  /// A SOLD LINE ARRIVED FOR THE DELETED PRODUCT [parentUuid] AND NOTHING
  /// STANDS IN FOR IT: what the review item says of the product, on top of
  /// the line's own name — and the line is remembered with the product, to
  /// be linked the day it is made again.
  Future<Map<String, Object?>> orphan(WireRow row, String parentUuid) async {
    final memory = await ProductRevival._read(_txn, parentUuid);
    if (memory != null) {
      final lines = ProductRevival._linesOf(memory);
      if (!lines.contains(row.uuidHex) &&
          lines.length < ProductRevival.maxLines) {
        await ProductRevival._write(_txn, parentUuid, {
          ...memory,
          'lines': [...lines, row.uuidHex],
        });
      }
    }
    return {
      'product': parentUuid,
      for (final key in const ['barcode', 'code', 'name', 'name_norm'])
        if (memory?[key] != null) key: memory![key],
    };
  }

  /// The main device carries out a counter's delete of the product [local]
  /// (a row of `products`).
  Future<void> remember(Map<String, Object?> local) =>
      ProductRevival.remember(_txn, local);

  /// A PRODUCT THE MAIN DEVICE HAS NEVER SEEN ARRIVES ([incoming]: its
  /// values, links already this database's ids). When a product ON SALE
  /// here carries its barcode and has the same name, kind, unit and
  /// currency, the two are one: the uuid of the row that stays — the
  /// caller tells the device to drop its own and remembers the alias for
  /// this batch — else null.
  Future<Uint8List?> twin(WireRow row, Map<String, Object?> incoming) async {
    final barcode = incoming['barcode'];
    if (barcode is! String || barcode.isEmpty || incoming['is_active'] == 0) {
      return null;
    }
    final rows = await _txn.rawQuery(
      'SELECT * FROM products WHERE barcode = ? AND is_active = 1 '
      'AND name_norm = ? AND kind = ? AND currency_code = ? '
      'AND unit_id IS ? AND uuid IS NOT NULL LIMIT 1',
      [
        barcode,
        incoming['name_norm'],
        incoming['kind'],
        incoming['currency_code'],
        incoming['unit_id'],
      ],
    );
    if (rows.isEmpty) return null;
    final uuid = rows.first['uuid']! as Uint8List;
    await SyncStore(_txn).write(
      '${SyncStore.aliasPrefix}products:${row.uuidHex}',
      SyncSchema.uuidText(uuid),
    );
    _twins[row.uuidHex] = rows.first;
    return uuid;
  }

  /// THE BATCH IS IN (the triggers are on again): the audit log says what
  /// was linked, and the lines that waited for a product this batch brought
  /// are linked ([ProductRevival.sweep]).
  Future<void> finish() async {
    if (_linked.isNotEmpty || _twins.isNotEmpty) {
      final named = await _txn.query(
        'devices',
        columns: ['name'],
        where: 'device_no = ?',
        whereArgs: [_device],
        limit: 1,
      );
      final name = named.isEmpty ? null : named.first['name'] as String?;
      final audit = AuditRepository(_txn);
      for (final MapEntry(key: id, value: linked) in _linked.entries) {
        await audit.log(
          AuditAction.productRelinked,
          productId: id,
          productName: linked.product['name'] as String?,
          entityType: 'product',
          entityId: id,
          details: {
            'device': _device,
            'device_name': name == null || name.isEmpty ? null : name,
            'lines': linked.lines.length,
            'was_name':
                ProductRevival._otherName(linked.memory, linked.product),
            'barcode': linked.memory['barcode'],
          },
        );
      }
      for (final MapEntry(key: twin, value: product) in _twins.entries) {
        final id = product['id']! as int;
        await audit.log(
          AuditAction.productRelinked,
          productId: id,
          productName: product['name'] as String?,
          entityType: 'product',
          entityId: id,
          details: {
            'device': _device,
            'device_name': name == null || name.isEmpty ? null : name,
            'twin': twin,
            'barcode': product['barcode'],
          },
        );
      }
    }
    await ProductRevival.sweep(_txn);
  }
}

class _Linked {
  _Linked(this.memory, this.product);

  final Map<String, Object?> memory;
  final Map<String, Object?> product;

  /// The sold lines (uuids) this batch linked.
  final Set<String> lines = {};
}
