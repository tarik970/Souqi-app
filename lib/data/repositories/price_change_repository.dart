import 'package:sqflite/sqflite.dart';

import '../../core/utils/shop_clock.dart';
import '../../domain/models/price_change.dart';
import '../../domain/models/pricing.dart';
import '../../domain/models/voucher.dart';
import 'audit_repository.dart';

/// Bulk price changes and their one-step undo (schema version 6).
///
/// Takes a [Database] because applying and undoing must each be ONE
/// transaction: every price, the undo record and the audit line land
/// together, or none of them does.
///
/// WHOLESALE (schema version 10): a change is about ONE price level, and may
/// take the packages along.
///
/// - Retail (level 1, the default — and all there is while the wholesale
///   features are off): `products.price_minor`, exactly as before; with
///   `includePackages`, also the Retail price a package was GIVEN
///   (`product_packages.price_minor`). A package priced as base × factor
///   has no price of its own: it follows its product.
/// - A level above Retail: only the prices that were SET for that level —
///   the rows of `product_level_prices` and, with `includePackages`, of
///   `package_level_prices`. A product with no price at the level falls
///   back to Retail (or to the level's rule) and is not touched.
class PriceChangeRepository {
  PriceChangeRepository(this._db);

  final Database _db;

  /// The prices a change is about, as the preview lists them: of active and
  /// inactive products alike (an inactive product keeps a price and may come
  /// back), by name, a product's packages right under it. [currencyCode]
  /// limits it to products priced in that currency; [productIds] to a
  /// chosen set; [levelId] says whose prices (Retail by default);
  /// [includePackages] adds the packages' own prices.
  Future<PriceChangePlan> preview({
    required int basisPoints,
    required PriceRounding rounding,
    required PriceChangeScope scope,
    String? currencyCode,
    Set<int> productIds = const {},
    int levelId = retailLevelId,
    bool includePackages = false,
  }) async {
    final retail = levelId <= retailLevelId;
    final scopeCurrency =
        scope == PriceChangeScope.currency ? currencyCode : null;
    if (retail && !includePackages) {
      final rows = await _db.query(
        'products',
        columns: ['id', 'name', 'currency_code', 'price_minor'],
        where: switch (scope) {
          PriceChangeScope.all => null,
          PriceChangeScope.currency => 'currency_code = ?',
          // Chosen in Dart below, not with "id IN (?, ?, …)": SQLite before
          // 3.32 (Android 11 and older) takes at most 999 parameters, and
          // "select all shown" in a big shop passes that.
          PriceChangeScope.selected => productIds.isEmpty ? '0' : null,
        },
        whereArgs: switch (scope) {
          PriceChangeScope.all => null,
          PriceChangeScope.currency => [currencyCode],
          PriceChangeScope.selected => null,
        },
        orderBy: 'is_active DESC, name_norm ASC, id ASC',
      );
      return planBulkPriceChange(
        products: [
          for (final row in rows)
            if (scope != PriceChangeScope.selected ||
                productIds.contains(row['id']))
              (
                id: row['id'] as int,
                name: row['name'] as String,
                currencyCode: row['currency_code'] as String,
                priceMinor: row['price_minor'] as int,
              ),
        ],
        basisPoints: basisPoints,
        rounding: rounding,
        scope: scope,
        scopeCurrency: scopeCurrency,
      );
    }
    if (scope == PriceChangeScope.selected && productIds.isEmpty) {
      return PriceChangePlan(
        levelId: retail ? retailLevelId : levelId,
        basisPoints: basisPoints,
        rounding: rounding,
        scope: scope,
        lines: const [],
      );
    }

    // One list, in the order of the product list: each product's own price
    // (pos −1), then its packages in their order.
    final inCurrency =
        scope == PriceChangeScope.currency ? ' AND p.currency_code = ?' : '';
    final parts = <String>[];
    final args = <Object?>[];
    void add(String select, {bool level = false}) {
      parts.add(select + inCurrency);
      if (level) args.add(levelId);
      if (scope == PriceChangeScope.currency) args.add(currencyCode);
    }

    if (retail) {
      add('SELECT p.id AS product_id, p.name AS name, '
          'p.currency_code AS currency_code, p.price_minor AS price_minor, '
          '0 AS package_id, NULL AS unit_id, p.is_active AS is_active, '
          'p.name_norm AS name_norm, -1 AS pos '
          'FROM products p WHERE 1 = 1');
      add('SELECT p.id, p.name, p.currency_code, k.price_minor, k.id, '
          'k.unit_id, p.is_active, p.name_norm, k.sort_order '
          'FROM product_packages k JOIN products p ON p.id = k.product_id '
          'WHERE k.price_minor IS NOT NULL');
    } else {
      add(
        'SELECT p.id AS product_id, p.name AS name, '
        'p.currency_code AS currency_code, lp.price_minor AS price_minor, '
        '0 AS package_id, NULL AS unit_id, p.is_active AS is_active, '
        'p.name_norm AS name_norm, -1 AS pos '
        'FROM product_level_prices lp '
        'JOIN products p ON p.id = lp.product_id WHERE lp.level_id = ?',
        level: true,
      );
      if (includePackages) {
        add(
          'SELECT p.id, p.name, p.currency_code, lp.price_minor, k.id, '
          'k.unit_id, p.is_active, p.name_norm, k.sort_order '
          'FROM package_level_prices lp '
          'JOIN product_packages k ON k.id = lp.package_id '
          'JOIN products p ON p.id = k.product_id WHERE lp.level_id = ?',
          level: true,
        );
      }
    }
    final rows = await _db.rawQuery(
      '${parts.join(' UNION ALL ')} '
      'ORDER BY is_active DESC, name_norm ASC, product_id ASC, pos ASC, '
      'package_id ASC',
      args,
    );
    return PriceChangePlan(
      levelId: retail ? retailLevelId : levelId,
      basisPoints: basisPoints,
      rounding: rounding,
      scope: scope,
      scopeCurrency: scopeCurrency,
      lines: [
        for (final row in rows)
          if (scope != PriceChangeScope.selected ||
              productIds.contains(row['product_id']))
            PriceChangeLine(
              productId: row['product_id'] as int,
              packageId: row['package_id'] as int,
              unitId: row['unit_id'] as int?,
              name: row['name'] as String,
              currencyCode: row['currency_code'] as String,
              oldPriceMinor: row['price_minor'] as int,
              newPriceMinor: bulkNewPrice(
                row['price_minor'] as int,
                basisPoints,
                rounding,
              ),
            ),
      ],
    );
  }

  /// The price [line] is about as it is stored NOW, with its product's
  /// currency; null when it is gone (the product or the package deleted, the
  /// level price or the package's own price removed).
  static Future<({int price, String currency})?> _stored(
    DatabaseExecutor db,
    int levelId,
    PriceChangeLine line,
  ) async {
    final retail = levelId <= retailLevelId;
    final List<Map<String, Object?>> rows;
    if (line.packageId == 0) {
      rows = retail
          ? await db.rawQuery(
              'SELECT price_minor, currency_code FROM products WHERE id = ?',
              [line.productId],
            )
          : await db.rawQuery(
              'SELECT lp.price_minor, p.currency_code '
              'FROM product_level_prices lp '
              'JOIN products p ON p.id = lp.product_id '
              'WHERE lp.product_id = ? AND lp.level_id = ?',
              [line.productId, levelId],
            );
    } else {
      rows = retail
          ? await db.rawQuery(
              'SELECT k.price_minor, p.currency_code FROM product_packages k '
              'JOIN products p ON p.id = k.product_id '
              'WHERE k.id = ? AND k.product_id = ? '
              'AND k.price_minor IS NOT NULL',
              [line.packageId, line.productId],
            )
          : await db.rawQuery(
              'SELECT lp.price_minor, p.currency_code '
              'FROM package_level_prices lp '
              'JOIN product_packages k ON k.id = lp.package_id '
              'JOIN products p ON p.id = k.product_id '
              'WHERE lp.package_id = ? AND k.product_id = ? '
              'AND lp.level_id = ?',
              [line.packageId, line.productId, levelId],
            );
    }
    if (rows.isEmpty) return null;
    return (
      price: rows.first['price_minor'] as int,
      currency: rows.first['currency_code'] as String,
    );
  }

  /// Sets one stored price to [to] — only where it still is [from] and its
  /// product is still priced in [currency] (always so right after
  /// [_stored]; the undo relies on it). Returns the rows written: 0 or 1.
  static Future<int> _write(
    DatabaseExecutor db, {
    required int levelId,
    required int productId,
    required int packageId,
    required int from,
    required int to,
    required String currency,
    required int at,
  }) {
    final retail = levelId <= retailLevelId;
    if (packageId == 0) {
      return retail
          ? db.rawUpdate(
              'UPDATE products SET price_minor = ?, updated_at = ? '
              'WHERE id = ? AND price_minor = ? AND currency_code = ?',
              [to, at, productId, from, currency],
            )
          : db.rawUpdate(
              'UPDATE product_level_prices SET price_minor = ? '
              'WHERE product_id = ? AND level_id = ? AND price_minor = ? '
              'AND EXISTS (SELECT 1 FROM products p '
              'WHERE p.id = product_level_prices.product_id '
              'AND p.currency_code = ?)',
              [to, productId, levelId, from, currency],
            );
    }
    return retail
        ? db.rawUpdate(
            'UPDATE product_packages SET price_minor = ? '
            'WHERE id = ? AND product_id = ? AND price_minor = ? '
            'AND EXISTS (SELECT 1 FROM products p '
            'WHERE p.id = product_packages.product_id '
            'AND p.currency_code = ?)',
            [to, packageId, productId, from, currency],
          )
        : db.rawUpdate(
            'UPDATE package_level_prices SET price_minor = ? '
            'WHERE package_id = ? AND level_id = ? AND price_minor = ? '
            'AND EXISTS (SELECT 1 FROM product_packages k '
            'JOIN products p ON p.id = k.product_id '
            'WHERE k.id = package_level_prices.package_id '
            'AND k.product_id = ? AND p.currency_code = ?)',
            [to, packageId, levelId, from, productId, currency],
          );
  }

  /// What the audit line says about the level: nothing for Retail (the line
  /// reads as it always did), both names of a level above it.
  static Future<Map<String, Object?>> _levelDetails(
    DatabaseExecutor db,
    int levelId,
  ) async {
    if (levelId <= retailLevelId) return const {};
    final rows = await db.query(
      'price_levels',
      columns: ['name_ar', 'name_en'],
      where: 'id = ?',
      whereArgs: [levelId],
      limit: 1,
    );
    return {
      'level': levelId,
      if (rows.isNotEmpty) 'level_ar': rows.first['name_ar'],
      if (rows.isNotEmpty) 'level_en': rows.first['name_en'],
    };
  }

  /// Writes [plan] in one transaction: the new prices, the undo record
  /// (replacing the previous one — the undo is one step) and the audit line.
  ///
  /// A product whose price changed since the preview was made is written
  /// from its CURRENT price, not from the stale one on screen: the percentage
  /// is what the seller chose, the preview only showed it. Returns how many
  /// prices changed.
  Future<int> apply(PriceChangePlan plan, {DateTime? now}) async {
    final at = (now ?? ShopClock.now()).toUtc().millisecondsSinceEpoch;
    final levelId = plan.levelId <= retailLevelId ? retailLevelId : plan.levelId;
    return _db.transaction((txn) async {
      await txn.delete('price_change_items');
      await txn.delete('price_changes');
      final changeId = await txn.insert('price_changes', {
        'created_at': at,
        'percent_bp': plan.basisPoints,
        'rounding_step': plan.rounding.step,
        'scope': plan.scope.db,
        'scope_currency': plan.scopeCurrency,
        'product_count': 0,
        'level_id': levelId,
      });
      var changed = 0;
      var packages = 0;
      for (final line in plan.lines) {
        final stored = await _stored(txn, levelId, line);
        if (stored == null) continue; // deleted meanwhile
        final old = stored.price;
        final currency = stored.currency;
        // Still in scope? A product moved to another currency meanwhile is
        // no longer one of "the products priced in USD".
        if (plan.scope == PriceChangeScope.currency &&
            currency != plan.scopeCurrency) {
          continue;
        }
        final next = bulkNewPrice(old, plan.basisPoints, plan.rounding);
        if (next == old) continue;
        await _write(
          txn,
          levelId: levelId,
          productId: line.productId,
          packageId: line.packageId,
          from: old,
          to: next,
          currency: currency,
          at: at,
        );
        await txn.insert('price_change_items', {
          'change_id': changeId,
          'product_id': line.productId,
          'package_id': line.packageId,
          'currency_code': currency,
          'old_price_minor': old,
          'new_price_minor': next,
        });
        changed++;
        if (line.packageId != 0) packages++;
      }
      await txn.update(
        'price_changes',
        {'product_count': changed},
        where: 'id = ?',
        whereArgs: [changeId],
      );
      await AuditRepository(txn).log(
        AuditAction.priceBulkChange,
        entityType: 'price_change',
        entityId: changeId,
        details: {
          'percent': formatBasisPoints(plan.basisPoints),
          'rounding': plan.rounding.step == 1 ? null : plan.rounding.step,
          'scope': plan.scope.db,
          'currency': plan.scopeCurrency,
          'products': changed,
          'packages': packages > 0 ? packages : null,
          ...await _levelDetails(txn, levelId),
        },
        at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
      );
      return changed;
    });
  }

  /// The change "undo" would take back: the last one, if it has not been
  /// undone yet.
  Future<PriceChangeRecord?> lastUndoable() async {
    final rows = await _db.query(
      'price_changes',
      where: 'undone_at IS NULL AND product_count > 0',
      orderBy: 'id DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return PriceChangeRecord(
      id: row['id'] as int,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row['created_at'] as int,
        isUtc: true,
      ),
      basisPoints: row['percent_bp'] as int,
      rounding: PriceRounding.fromStep(row['rounding_step'] as int),
      scope: PriceChangeScope.fromDb(row['scope'] as String?),
      scopeCurrency: row['scope_currency'] as String?,
      productCount: row['product_count'] as int,
      levelId: (row['level_id'] as int?) ?? retailLevelId,
    );
  }

  /// Puts back the prices of the last change, in one transaction, and logs
  /// it — each exactly where the change wrote it: the product or the
  /// package, at the level the change was about. A price that is no longer
  /// what the change set (edited by hand or by a sale since, or its product
  /// moved to another currency) is left alone: undo must never overwrite a
  /// newer decision. Null when there is nothing to undo.
  Future<PriceUndoResult?> undoLast({DateTime? now}) async {
    final at = (now ?? ShopClock.now()).toUtc().millisecondsSinceEpoch;
    return _db.transaction((txn) async {
      final changes = await txn.query(
        'price_changes',
        where: 'undone_at IS NULL AND product_count > 0',
        orderBy: 'id DESC',
        limit: 1,
      );
      if (changes.isEmpty) return null;
      final changeId = changes.first['id'] as int;
      final levelId = (changes.first['level_id'] as int?) ?? retailLevelId;
      final items = await txn.query(
        'price_change_items',
        where: 'change_id = ?',
        whereArgs: [changeId],
      );
      var restored = 0;
      for (final item in items) {
        restored += await _write(
          txn,
          levelId: levelId,
          productId: item['product_id'] as int,
          packageId: (item['package_id'] as int?) ?? 0,
          from: item['new_price_minor'] as int,
          to: item['old_price_minor'] as int,
          currency: item['currency_code'] as String,
          at: at,
        );
      }
      // Products deleted since are not in `items` any more (cascade).
      final skipped = (changes.first['product_count'] as int) - restored;
      await txn.update(
        'price_changes',
        {'undone_at': at},
        where: 'id = ?',
        whereArgs: [changeId],
      );
      await AuditRepository(txn).log(
        AuditAction.priceBulkUndo,
        entityType: 'price_change',
        entityId: changeId,
        details: {
          'percent': formatBasisPoints(changes.first['percent_bp'] as int),
          'products': restored,
          'skipped': skipped > 0 ? skipped : null,
          ...await _levelDetails(txn, levelId),
        },
        at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
      );
      return PriceUndoResult(
        restored: restored,
        skipped: skipped < 0 ? 0 : skipped,
      );
    });
  }
}
