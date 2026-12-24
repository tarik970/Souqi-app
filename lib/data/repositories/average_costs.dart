import 'dart:async';

import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/profit.dart';
import '../../domain/models/stock.dart';

/// THE MOVING AVERAGE COST (app 2.0.1, docs/inventory-design.md §7): what
/// the shop paid, on average, for one base unit of a product.
///
/// IT IS NEVER SENT. It is a result, like a customer's balance: every device
/// works it out from the same rows — the product's movements in their one
/// order (`moved_at`, then the row's id) and the cost the product was given
/// before ([StockMovementType.purchase] and the rule: `replayAverageCost`) —
/// and gets the same number. This device keeps it in `stock_costs`, marked
/// `stale` by the triggers of `MigrationV15` when something moved that
/// changes it.
///
/// IT IS THERE ONLY WHILE THE SHOP ENTERS WHAT IT BUYS ([since]): with
/// purchases switched off every average is empty, and everything that asks
/// for a cost (`SaleCosting.costOf`, `StockLedger.costBook`) finds the
/// product's own, as it always did. The shop's own SETTING decides, never a
/// device's licence: two devices must not cost the same goods differently.
abstract final class AverageCosts {
  /// What moved goods and has nothing to do with the cost. (The opposite of
  /// a return to the supplier too: it is only written for a purchase that is
  /// voided, whose returns count as the movements they are.)
  static const String _plain = 's.type NOT IN $_costed';

  static const String _costed =
      "('PURCHASE', 'PURCHASE_VOID', 'PURCHASE_RETURN', 'COST')";

  /// The settings an average depends on: when one of them arrives from the
  /// main device, every average is worked out again ([forgetAll]).
  static const Set<String> settings = {
    SettingsKeys.inventoryEnabled,
    SettingsKeys.purchasesEnabled,
    SettingsKeys.purchasesSince,
  };

  /// Since when the shop works with averages (epoch ms); null = it does not.
  static Future<int?> since(DatabaseExecutor db) async {
    final rows = await db.query(
      'settings',
      columns: ['key', 'value'],
      where: 'key IN (?, ?, ?)',
      whereArgs: [...settings],
    );
    final stored = {
      for (final row in rows) row['key']! as String: row['value'] as String?,
    };
    if (stored[SettingsKeys.inventoryEnabled] != '1' ||
        stored[SettingsKeys.purchasesEnabled] != '1') {
      return null;
    }
    return int.tryParse(stored[SettingsKeys.purchasesSince] ?? '') ?? 0;
  }

  /// Every average must be worked out again: the shop's switch changed.
  static Future<void> forgetAll(DatabaseExecutor db) =>
      db.execute('UPDATE stock_costs SET stale = 1 WHERE stale = 0');

  /// The cost [productId] was given changed: it is what its average starts
  /// from.
  static Future<void> ownCostChanged(DatabaseExecutor db, Object? productId) =>
      db.rawUpdate(
        'UPDATE stock_costs SET stale = 1 WHERE product_id = ? AND stale = 0',
        [productId],
      );

  /// THE AVERAGES THAT NEED WORKING OUT AGAIN (`stale`). Nothing to do
  /// almost always — in a shop without purchases, always.
  static Future<int> refresh(DatabaseExecutor db, {int? productId}) async {
    final stale = await db.query(
      'stock_costs',
      columns: ['product_id'],
      where: 'stale = 1${productId == null ? '' : ' AND product_id = ?'}',
      whereArgs: [?productId],
    );
    if (stale.isEmpty) return 0;
    final from = await since(db);
    for (final row in stale) {
      final id = row['product_id']! as int;
      await _store(db, id, await _of(db, id, from));
    }
    return stale.length;
  }

  static Future<void> _store(
    DatabaseExecutor db,
    int productId,
    AverageCost average,
  ) =>
      db.update(
        'stock_costs',
        {
          'average_e6': average.averageE6,
          'cost_currency_code': average.currencyCode,
          'stale': 0,
        },
        where: 'product_id = ?',
        whereArgs: [productId],
      );

  /// The average cost of [productId] from its movements; none when the shop
  /// does not work with averages, or nothing with a cost ever moved it (its
  /// own cost counts then).
  ///
  /// [withoutLines] (ids of `purchase_items`) and [withoutMovement]: what it
  /// would be if these had never been there.
  static Future<AverageCost> of(
    DatabaseExecutor db,
    int productId, {
    Set<int> withoutLines = const {},
    int? withoutMovement,
  }) async =>
      _of(
        db,
        productId,
        await since(db),
        withoutLines: withoutLines,
        withoutMovement: withoutMovement,
      );

  /// The averages of [products] as they were at the end of [at] (app 2.0.6,
  /// stock on a past day); those nothing with a cost had moved by then are
  /// not in it. Read in blocks: one question per product is seconds in a
  /// shop with thousands of them.
  static Future<Map<int, AverageCost>> at(
    DatabaseExecutor db,
    List<int> products,
    DateTime at, {
    required int? since,
  }) async {
    const block = 300;
    final out = <int, AverageCost>{};
    if (since == null) return out;
    for (var from = 0; from < products.length; from += block) {
      final some = products.skip(from).take(block).join(', ');
      final events = <int, List<Map<String, Object?>>>{};
      for (final row in await _events(
        db,
        'IN ($some)',
        upTo: at.toUtc().millisecondsSinceEpoch,
      )) {
        (events[row['product_id']! as int] ??= []).add(row);
      }
      if (events.isEmpty) continue;
      final own = {
        for (final row in await db.query(
          'products',
          columns: ['id', 'cost_minor', 'cost_currency_code'],
          where: 'id IN ($some)',
        ))
          row['id']! as int: _ownIn(row),
      };
      for (final MapEntry(key: id, value: rows) in events.entries) {
        final average = await _replay(rows, since, () => own[id] ?? _none);
        if (average.averageE6 != null) out[id] = average;
      }
    }
    return out;
  }

  static const AverageCost _none = (averageE6: null, currencyCode: null);

  static Future<AverageCost> _of(
    DatabaseExecutor db,
    int productId,
    int? since, {
    Set<int> withoutLines = const {},
    int? withoutMovement,
  }) async {
    if (since == null) return _none;
    return _replay(
      await _events(db, '= $productId'),
      since,
      () => _own(db, productId),
      withoutLines: withoutLines,
      withoutMovement: withoutMovement,
    );
  }

  /// ONE STATEMENT reads the events of the products [which] and what moved
  /// between them: each event with the plain movements since the event
  /// before it (`between_qty`) and those of its own moment that come before
  /// it (`same_qty`). Everything but the latter is answered by the index on
  /// (product, moment, location, type, quantity) alone.
  static Future<List<Map<String, Object?>>> _events(
    DatabaseExecutor db,
    String which, {
    int? upTo,
  }) =>
      db.rawQuery(
        'SELECT e.id, e.product_id, e.type, e.moved_at, '
        'e.qty_thousandths, e.unit_cost_e6, e.cost_currency_code, '
        'e.created_at, e.purchase_item_id, '
        '(SELECT r.purchase_item_id FROM purchase_return_items r '
        'WHERE r.id = e.purchase_return_item_id) AS returned_item_id, '
        '(SELECT COALESCE(SUM(s.qty_thousandths), 0) FROM stock_movements s '
        'WHERE s.product_id = e.product_id AND s.moved_at < e.moved_at '
        'AND s.moved_at >= COALESCE((SELECT b.moved_at FROM stock_movements b '
        'WHERE b.product_id = e.product_id AND b.moved_at < e.moved_at '
        'AND b.type IN $_costed ORDER BY b.moved_at DESC LIMIT 1), '
        '-9000000000000000) '
        'AND $_plain) AS between_qty, '
        '(SELECT COALESCE(SUM(s.qty_thousandths), 0) FROM stock_movements s '
        'WHERE s.product_id = e.product_id AND s.moved_at = e.moved_at '
        'AND s.uuid < e.uuid AND $_plain) AS same_qty '
        'FROM stock_movements e WHERE e.product_id $which AND e.type IN $_costed '
        '${upTo == null ? '' : 'AND e.moved_at <= $upTo '}'
        'ORDER BY e.product_id, e.moved_at, e.uuid',
      );

  /// The average the events of ONE product ([_events]) make, starting from
  /// its [own] cost.
  static Future<AverageCost> _replay(
    List<Map<String, Object?>> rows,
    int since,
    FutureOr<AverageCost> Function() own, {
    Set<int> withoutLines = const {},
    int? withoutMovement,
  }) async {
    // A delivery from before purchases were switched on (again) moved goods
    // and says nothing about the cost any more.
    final old = {
      for (final row in rows)
        if (row['type'] == StockMovementType.purchase.db &&
            ((row['created_at'] as int?) ?? 0) < since)
          row['purchase_item_id'],
    };
    final events = <CostEvent>[];
    void plain(int qty) {
      if (qty == 0) return;
      events.add(
        CostEvent(type: StockMovementType.countFix, qtyThousandths: qty),
      );
    }

    int? moment;
    var before = 0; // everything plain before [moment]
    var told = 0; // of it, what [events] say already
    var costs = false;
    for (final row in rows) {
      if (row['moved_at'] != moment) {
        moment = row['moved_at']! as int;
        before += row['between_qty']! as int;
      }
      final here = before + (row['same_qty']! as int);
      plain(here - told);
      told = here;
      if (row['id'] == withoutMovement) continue;
      final type = StockMovementType.fromDb(row['type'])!;
      final line =
          (row['purchase_item_id'] ?? row['returned_item_id']) as int?;
      if (withoutLines.contains(line)) continue;
      final qty = row['qty_thousandths']! as int;
      if (type == StockMovementType.cost) {
        if (((row['created_at'] as int?) ?? 0) < since) continue;
      } else if (old.contains(line)) {
        plain(qty);
        continue;
      }
      final cost = row['unit_cost_e6'] as int?;
      costs |= cost != null &&
          (type == StockMovementType.purchase ||
              type == StockMovementType.cost);
      events.add(
        CostEvent(
          type: type,
          qtyThousandths: qty,
          unitCostE6: cost,
          currencyCode: row['cost_currency_code'] as String?,
          purchaseLine: line,
        ),
      );
    }
    if (!costs) return _none;
    final start = await own();
    return replayAverageCost(
      events,
      start: start.averageE6,
      startCurrency: start.currencyCode,
    );
  }

  /// The cost [productId] was given by hand, as an average to start from;
  /// none without one.
  static Future<AverageCost> ownOf(DatabaseExecutor db, int productId) =>
      _own(db, productId);

  static Future<AverageCost> _own(DatabaseExecutor db, int productId) async {
    final rows = await db.query(
      'products',
      columns: ['cost_minor', 'cost_currency_code'],
      where: 'id = ?',
      whereArgs: [productId],
      limit: 1,
    );
    return rows.isEmpty ? _none : _ownIn(rows.first);
  }

  static AverageCost _ownIn(Map<String, Object?> product) {
    final cost = product['cost_minor'] as int?;
    final currency = product['cost_currency_code'] as String?;
    if (cost == null || currency == null) return _none;
    return (
      averageE6: cost * ProductCost.averageScale,
      currencyCode: currency,
    );
  }

  /// What a product costs now: its average, else its own cost.
  static Future<AverageCost> now(DatabaseExecutor db, int productId) async {
    final kept = await db.query(
      'stock_costs',
      columns: ['average_e6', 'cost_currency_code'],
      where: 'product_id = ?',
      whereArgs: [productId],
      limit: 1,
    );
    final average = kept.isEmpty ? null : kept.first['average_e6'] as int?;
    final currency =
        kept.isEmpty ? null : kept.first['cost_currency_code'] as String?;
    return average == null || currency == null
        ? _own(db, productId)
        : (averageE6: average, currencyCode: currency);
  }

  /// Whether [productId] has an average — its cost is then set by a COST
  /// entry, and not in the product.
  static Future<bool> has(DatabaseExecutor db, int productId) async =>
      (await db.rawQuery(
        'SELECT 1 FROM stock_costs WHERE product_id = ? '
        'AND average_e6 IS NOT NULL',
        [productId],
      ))
          .isNotEmpty;

  // ---- The usual purchase ----------------------------------------------------

  /// BEFORE a purchase of [productId] at [movedAtMs] is written: what makes
  /// the new average ONE STEP of the formula instead of reading everything
  /// back. Null = it has to be read back (something that has a cost is dated
  /// like it or later, or the average is not up to date).
  static Future<AverageStep?> stepBefore(
    DatabaseExecutor db,
    int productId,
    int movedAtMs,
  ) async {
    final kept = await db.query(
      'stock_costs',
      columns: ['average_e6', 'cost_currency_code', 'stale'],
      where: 'product_id = ?',
      whereArgs: [productId],
      limit: 1,
    );
    if (kept.isNotEmpty && kept.first['stale'] != 0) return null;
    final rows = await db.rawQuery(
      'SELECT (SELECT COALESCE(SUM(l.qty_thousandths), 0) FROM stock_levels l '
      'WHERE l.product_id = ?) AS whole, '
      '(SELECT COALESCE(SUM(m.qty_thousandths), 0) FROM stock_movements m '
      'WHERE m.product_id = ? AND m.moved_at >= ?) AS later, '
      '(SELECT 1 FROM stock_movements m WHERE m.product_id = ? '
      'AND m.moved_at >= ? AND m.type IN $_costed LIMIT 1) AS costed_later, '
      '(SELECT 1 FROM stock_movements m WHERE m.product_id = ? '
      'AND m.moved_at = ? LIMIT 1) AS same_moment',
      [
        productId,
        productId,
        movedAtMs,
        productId,
        movedAtMs,
        productId,
        movedAtMs,
      ],
    );
    final row = rows.first;
    // (Rows of the very same moment are in the order of their ids: read
    // back.)
    if (row['costed_later'] != null || row['same_moment'] != null) return null;
    final average = kept.isEmpty ? null : kept.first['average_e6'] as int?;
    return AverageStep(
      stock: (row['whole']! as int) - (row['later']! as int),
      before: average == null
          ? await _own(db, productId)
          : (
              averageE6: average,
              currencyCode: kept.first['cost_currency_code'] as String?,
            ),
      hadAverage: average != null,
    );
  }

  /// AFTER it was written: the average with it.
  static Future<void> stepAfter(
    DatabaseExecutor db,
    int productId,
    AverageStep step, {
    required int qtyThousandths,
    required int? unitCostE6,
    required String? currencyCode,
  }) async {
    if (await since(db) == null) return;
    if (unitCostE6 == null && !step.hadAverage) {
      // Its price is missing, and nothing else has a cost.
      return _store(db, productId, _none);
    }
    await _store(
      db,
      productId,
      replayAverageCost(
        [
          CostEvent(
            type: StockMovementType.countFix,
            qtyThousandths: step.stock,
          ),
          CostEvent(
            type: StockMovementType.purchase,
            qtyThousandths: qtyThousandths,
            unitCostE6: unitCostE6,
            currencyCode: currencyCode,
          ),
        ],
        start: step.before.averageE6,
        startCurrency: step.before.currencyCode,
      ),
    );
  }

  // ---- The switch --------------------------------------------------------------

  /// PURCHASES ARE ABOUT TO BE SWITCHED OFF: what every product costs now
  /// becomes the cost it was given (design §4.4), so that the next sale
  /// costs what the last one did. Main device only; nothing is lost — the
  /// movements stay. Returns how many products.
  static Future<int> writeBack(DatabaseExecutor db) async {
    await refresh(db);
    final at = ShopClock.now().toUtc().millisecondsSinceEpoch;
    final rows = await db.query(
      'stock_costs',
      columns: ['product_id', 'average_e6', 'cost_currency_code'],
      where: 'average_e6 IS NOT NULL AND cost_currency_code IS NOT NULL',
    );
    for (final row in rows) {
      final cost = ProductCost.average(
        row['average_e6']! as int,
        row['cost_currency_code']! as String,
      );
      await db.update(
        'products',
        {
          'cost_minor': cost.costMinor,
          'cost_currency_code': cost.currencyCode,
          'updated_at': at,
        },
        where: 'id = ?',
        whereArgs: [row['product_id']],
      );
      // A package with a cost of its own was costed by its pieces all the
      // while: an old number must not come back to life.
      await db.update(
        'product_packages',
        {'cost_minor': null},
        where: 'product_id = ? AND cost_minor IS NOT NULL',
        whereArgs: [row['product_id']],
      );
    }
    return rows.length;
  }
}

/// What [AverageCosts.stepBefore] read.
class AverageStep {
  const AverageStep({
    required this.stock,
    required this.before,
    required this.hadAverage,
  });

  /// The whole shop's stock just before the purchase.
  final int stock;
  final AverageCost before;
  final bool hadAverage;
}
