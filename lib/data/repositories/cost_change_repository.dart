import 'package:sqflite/sqflite.dart';

import '../../core/utils/shop_clock.dart';
import '../../core/money/rounding.dart';
import '../../domain/models/cost_change.dart';
import '../../domain/models/profit.dart';
import '../../domain/models/purchase.dart' show minorOfE6;
import '../../domain/models/voucher.dart';
import 'audit_repository.dart';
import 'average_costs.dart';
import 'stock_ledger.dart';

/// Bulk COST changes and their one-step undo (schema version 12) — the twin
/// of `PriceChangeRepository`.
///
/// Takes a [Database] because applying and undoing must each be ONE
/// transaction: every cost, the undo record and the audit line land
/// together, or none of them does.
///
/// WHAT CHANGES: the cost a product was GIVEN (`products.cost_minor`, in its
/// cost currency) and the cost a package was given of its own
/// (`product_packages.cost_minor`). A product without a cost has nothing to
/// scale and is left "cost unknown"; a package costed as base × factor
/// follows its product. A cost of zero stays zero.
///
/// A PRODUCT WITH AN AVERAGE COST (app 2.0.1) is changed by a `COST` entry
/// at its average × the percentage; its packages follow it. Undoing it is
/// one more entry: what the average would be without the first.
///
/// WHAT NEVER CHANGES: a sale. Every invoice line keeps the cost snapshot it
/// was saved with (lib/domain/models/profit.dart) — a new price list from
/// the supplier does not rewrite last month's profit.
class CostChangeRepository {
  CostChangeRepository(this._db);

  final Database _db;

  /// The costs a change is about, as the preview lists them: of active and
  /// inactive products alike, by name, a product's packages right under it.
  /// [currencyCode] limits it to products whose COST is in that currency;
  /// [productIds] to a chosen set.
  Future<CostChangePlan> preview({
    required int basisPoints,
    required PriceRounding rounding,
    required PriceChangeScope scope,
    String? currencyCode,
    Set<int> productIds = const {},
  }) async {
    final scopeCurrency =
        scope == PriceChangeScope.currency ? currencyCode : null;
    if (scope == PriceChangeScope.selected && productIds.isEmpty) {
      return CostChangePlan(
        basisPoints: basisPoints,
        rounding: rounding,
        scope: scope,
        lines: const [],
      );
    }
    const code = 'COALESCE(a.cost_currency_code, p.cost_currency_code)';
    const average = 'LEFT JOIN stock_costs a ON a.product_id = p.id '
        'AND a.average_e6 IS NOT NULL ';
    final inCurrency =
        scope == PriceChangeScope.currency ? ' AND $code = ?' : '';
    final args = <Object?>[
      if (scope == PriceChangeScope.currency) ...[currencyCode, currencyCode],
    ];
    // One list, in the order of the product list: each product's own cost
    // (pos −1), then its packages' own costs in their order.
    final rows = await _db.rawQuery(
      'SELECT p.id AS product_id, p.name AS name, '
      '$code AS currency_code, p.cost_minor AS cost_minor, '
      '0 AS package_id, NULL AS unit_id, p.is_active AS is_active, '
      'p.name_norm AS name_norm, -1 AS pos, a.average_e6 AS average_e6 '
      'FROM products p $average'
      'WHERE (a.average_e6 IS NOT NULL OR p.cost_minor IS NOT NULL) '
      'AND $code IS NOT NULL$inCurrency '
      'UNION ALL '
      'SELECT p.id, p.name, $code, k.cost_minor, k.id, '
      'k.unit_id, p.is_active, p.name_norm, k.sort_order, NULL '
      'FROM product_packages k JOIN products p ON p.id = k.product_id $average'
      'WHERE a.average_e6 IS NULL AND k.cost_minor IS NOT NULL '
      'AND p.cost_currency_code IS NOT NULL$inCurrency '
      'ORDER BY is_active DESC, name_norm ASC, product_id ASC, pos ASC, '
      'package_id ASC',
      args,
    );
    // Chosen in Dart, not with "id IN (?, ?, …)": SQLite before 3.32 takes
    // at most 999 parameters, and "select all shown" in a big shop passes
    // that.
    bool inScope(Object? productId) =>
        scope != PriceChangeScope.selected || productIds.contains(productId);
    final lines = [
      for (final row in rows)
        if (inScope(row['product_id']))
          PriceChangeLine(
            productId: row['product_id'] as int,
            packageId: row['package_id'] as int,
            unitId: row['unit_id'] as int?,
            name: row['name'] as String,
            currencyCode: row['currency_code'] as String,
            oldPriceMinor: _shown(row),
            newPriceMinor: bulkNewPrice(_shown(row), basisPoints, rounding),
          ),
    ];
    // The products of the scope that have no cost at all. With the scope
    // "one cost currency" there are none by definition: a product without a
    // cost has no cost currency to be chosen by.
    var withoutCost = 0;
    if (scope != PriceChangeScope.currency) {
      final costed = {for (final line in lines) line.productId};
      final all = await _db.query('products', columns: ['id']);
      for (final row in all) {
        if (inScope(row['id']) && !costed.contains(row['id'])) withoutCost++;
      }
    }
    return CostChangePlan(
      basisPoints: basisPoints,
      rounding: rounding,
      scope: scope,
      scopeCurrency: scopeCurrency,
      lines: lines,
      withoutCost: withoutCost,
    );
  }

  /// The cost of a row of the preview: the average as it is read, or the
  /// cost it was given.
  static int _shown(Map<String, Object?> row) {
    final average = row['average_e6'] as int?;
    return average == null ? row['cost_minor']! as int : minorOfE6(average);
  }

  /// The average [average] changed by [basisPoints]: exactly, or — with a
  /// rounding — the rounded cost the preview showed.
  static int _nextAverage(
    int average,
    int basisPoints,
    PriceRounding rounding,
  ) {
    if (rounding.step != 1) {
      return bulkNewPrice(minorOfE6(average), basisPoints, rounding) *
          ProductCost.averageScale;
    }
    final next = divRoundHalfUp(
      BigInt.from(average) * BigInt.from(10000 + basisPoints),
      BigInt.from(10000),
    );
    return next < 0 ? 0 : next;
  }

  /// The cost [line] is about as it is stored NOW, with its product's cost
  /// currency; null when it is gone (the product or the package deleted, or
  /// the cost cleared).
  static Future<({int cost, String currency})?> _stored(
    DatabaseExecutor db,
    PriceChangeLine line,
  ) async {
    final rows = line.packageId == 0
        ? await db.rawQuery(
            'SELECT cost_minor, cost_currency_code FROM products '
            'WHERE id = ? AND cost_minor IS NOT NULL '
            'AND cost_currency_code IS NOT NULL',
            [line.productId],
          )
        : await db.rawQuery(
            'SELECT k.cost_minor, p.cost_currency_code '
            'FROM product_packages k '
            'JOIN products p ON p.id = k.product_id '
            'WHERE k.id = ? AND k.product_id = ? '
            'AND k.cost_minor IS NOT NULL '
            'AND p.cost_currency_code IS NOT NULL',
            [line.packageId, line.productId],
          );
    if (rows.isEmpty) return null;
    return (
      cost: rows.first['cost_minor'] as int,
      currency: rows.first['cost_currency_code'] as String,
    );
  }

  /// Sets one stored cost to [to] — only where it still is [from] and its
  /// product's cost is still in [currency] (the undo relies on it). Returns
  /// the rows written: 0 or 1.
  static Future<int> _write(
    DatabaseExecutor db, {
    required int productId,
    required int packageId,
    required int from,
    required int to,
    required String currency,
    required int at,
  }) =>
      packageId == 0
          ? db.rawUpdate(
              'UPDATE products SET cost_minor = ?, updated_at = ? '
              'WHERE id = ? AND cost_minor = ? AND cost_currency_code = ?',
              [to, at, productId, from, currency],
            )
          : db.rawUpdate(
              'UPDATE product_packages SET cost_minor = ? '
              'WHERE id = ? AND product_id = ? AND cost_minor = ? '
              'AND EXISTS (SELECT 1 FROM products p '
              'WHERE p.id = product_packages.product_id '
              'AND p.cost_currency_code = ?)',
              [to, packageId, productId, from, currency],
            );

  /// Writes [plan] in one transaction: the new costs, the undo record
  /// (replacing the previous one — the undo is one step) and the audit line.
  ///
  /// A cost that changed since the preview was made is written from its
  /// CURRENT value, not from the stale one on screen: the percentage is what
  /// the owner chose, the preview only showed it. Returns how many costs
  /// changed.
  Future<int> apply(CostChangePlan plan, {DateTime? now}) async {
    final at = (now ?? ShopClock.now()).toUtc().millisecondsSinceEpoch;
    return _db.transaction((txn) async {
      await txn.delete('cost_change_items');
      await txn.delete('cost_changes');
      final changeId = await txn.insert('cost_changes', {
        'created_at': at,
        'percent_bp': plan.basisPoints,
        'rounding_step': plan.rounding.step,
        'scope': plan.scope.db,
        'scope_currency': plan.scopeCurrency,
        'product_count': 0,
      });
      var changed = 0;
      var packages = 0;
      for (final line in plan.lines) {
        if (await AverageCosts.has(txn, line.productId)) {
          // (A package line is from before the product had an average.)
          if (line.packageId != 0) continue;
          final now = await AverageCosts.now(txn, line.productId);
          final was = now.averageE6!;
          if (plan.scope == PriceChangeScope.currency &&
              now.currencyCode != plan.scopeCurrency) {
            continue;
          }
          final next = _nextAverage(was, plan.basisPoints, plan.rounding);
          if (next == was) continue;
          await StockLedger.setCost(
            txn,
            productId: line.productId,
            costE6: next,
            currencyCode: now.currencyCode!,
            at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
          );
          await txn.insert('cost_change_items', {
            'change_id': changeId,
            'product_id': line.productId,
            'package_id': 0,
            'currency_code': now.currencyCode,
            'old_cost_minor': minorOfE6(was),
            'new_cost_minor': minorOfE6(next),
          });
          changed++;
          continue;
        }
        final stored = await _stored(txn, line);
        if (stored == null) continue; // deleted or cleared meanwhile
        // Still in scope? A product whose cost moved to another currency
        // meanwhile is no longer one of "the products costed in USD".
        if (plan.scope == PriceChangeScope.currency &&
            stored.currency != plan.scopeCurrency) {
          continue;
        }
        final next = bulkNewPrice(stored.cost, plan.basisPoints, plan.rounding);
        if (next == stored.cost) continue;
        await _write(
          txn,
          productId: line.productId,
          packageId: line.packageId,
          from: stored.cost,
          to: next,
          currency: stored.currency,
          at: at,
        );
        if (line.packageId == 0) {
          await AverageCosts.ownCostChanged(txn, line.productId);
        }
        await txn.insert('cost_change_items', {
          'change_id': changeId,
          'product_id': line.productId,
          'package_id': line.packageId,
          'currency_code': stored.currency,
          'old_cost_minor': stored.cost,
          'new_cost_minor': next,
        });
        changed++;
        if (line.packageId != 0) packages++;
      }
      await AverageCosts.refresh(txn);
      await txn.update(
        'cost_changes',
        {'product_count': changed},
        where: 'id = ?',
        whereArgs: [changeId],
      );
      await AuditRepository(txn).log(
        AuditAction.costBulkChange,
        entityType: 'cost_change',
        entityId: changeId,
        details: {
          'percent': formatBasisPoints(plan.basisPoints),
          'rounding': plan.rounding.step == 1 ? null : plan.rounding.step,
          'scope': plan.scope.db,
          'currency': plan.scopeCurrency,
          'products': changed,
          'packages': packages > 0 ? packages : null,
          // Products of the scope that had no cost to change.
          'skipped': plan.withoutCost > 0 ? plan.withoutCost : null,
        },
        at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
      );
      return changed;
    });
  }

  /// The change "undo" would take back: the last one, if it has not been
  /// undone yet.
  Future<CostChangeRecord?> lastUndoable() async {
    final rows = await _db.query(
      'cost_changes',
      where: 'undone_at IS NULL AND product_count > 0',
      orderBy: 'id DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return CostChangeRecord(
      id: row['id'] as int,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row['created_at'] as int,
        isUtc: true,
      ),
      basisPoints: row['percent_bp'] as int,
      rounding: PriceRounding.fromStep(row['rounding_step'] as int),
      scope: PriceChangeScope.fromDb(row['scope'] as String?),
      scopeCurrency: row['scope_currency'] as String?,
      costCount: row['product_count'] as int,
    );
  }

  /// Takes back what the change of [changedAt] did to the average of
  /// [productId]: a new `COST` entry at what it would be without the first
  /// one — deliveries since count. False when there is nothing of that
  /// change, or the cost was set again since.
  static Future<bool> _undoAverage(
    DatabaseExecutor db,
    int productId, {
    required int changedAt,
    required int at,
  }) async {
    final last = await db.query(
      'stock_movements',
      columns: ['id', 'created_at'],
      where: "product_id = ? AND type = 'COST'",
      whereArgs: [productId],
      orderBy: 'moved_at DESC, uuid DESC',
      limit: 1,
    );
    if (last.isEmpty || last.first['created_at'] != changedAt) return false;
    var without = await AverageCosts.of(
      db,
      productId,
      withoutMovement: last.first['id']! as int,
    );
    if (without.averageE6 == null) {
      without = await AverageCosts.ownOf(db, productId);
    }
    if (without.averageE6 == null) return false;
    await StockLedger.setCost(
      db,
      productId: productId,
      costE6: without.averageE6!,
      currencyCode: without.currencyCode!,
      at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
    );
    return true;
  }

  /// Puts back the costs of the last change, in one transaction, and logs
  /// it. A cost that is no longer what the change set (edited by hand since,
  /// cleared, or moved to another currency) is left alone: undo must never
  /// overwrite a newer decision. Null when there is nothing to undo.
  Future<PriceUndoResult?> undoLast({DateTime? now}) async {
    final at = (now ?? ShopClock.now()).toUtc().millisecondsSinceEpoch;
    return _db.transaction((txn) async {
      final changes = await txn.query(
        'cost_changes',
        where: 'undone_at IS NULL AND product_count > 0',
        orderBy: 'id DESC',
        limit: 1,
      );
      if (changes.isEmpty) return null;
      final changeId = changes.first['id'] as int;
      final items = await txn.query(
        'cost_change_items',
        where: 'change_id = ?',
        whereArgs: [changeId],
      );
      var restored = 0;
      for (final item in items) {
        final productId = item['product_id']! as int;
        if (await AverageCosts.has(txn, productId)) {
          final done = await _undoAverage(
            txn,
            productId,
            changedAt: changes.first['created_at']! as int,
            at: at,
          );
          if (done) {
            restored++;
            continue;
          }
        }
        restored += await _write(
          txn,
          productId: item['product_id'] as int,
          packageId: (item['package_id'] as int?) ?? 0,
          from: item['new_cost_minor'] as int,
          to: item['old_cost_minor'] as int,
          currency: item['currency_code'] as String,
          at: at,
        );
        await AverageCosts.ownCostChanged(txn, productId);
      }
      await AverageCosts.refresh(txn);
      // Products deleted since are not in `items` any more (cascade).
      final skipped = (changes.first['product_count'] as int) - restored;
      await txn.update(
        'cost_changes',
        {'undone_at': at},
        where: 'id = ?',
        whereArgs: [changeId],
      );
      await AuditRepository(txn).log(
        AuditAction.costBulkUndo,
        entityType: 'cost_change',
        entityId: changeId,
        details: {
          'percent': formatBasisPoints(changes.first['percent_bp'] as int),
          'products': restored,
          'skipped': skipped > 0 ? skipped : null,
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
