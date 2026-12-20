import 'package:sqflite/sqflite.dart';

import '../../domain/models/stock.dart';
import 'stock_ledger.dart';

/// WHAT THE MOVEMENTS ADD UP TO, on this device (`stock_levels`,
/// `stock_costs`): kept by the triggers of `MigrationV15`, never sent, never
/// in a backup — and so made again here, after a restore and on a device
/// that joined a shop, and CHECKED at night (docs/inventory-design.md §2.6).
abstract final class StockLevels {
  static const String _sums =
      'SELECT m.product_id, m.location_id, SUM(m.qty_thousandths) AS qty, '
      "MAX(CASE WHEN m.type IN ('OPENING', 'COUNT') THEN m.moved_at END) "
      'AS counted_at, '
      "MAX(CASE WHEN m.type = 'SALE' THEN m.moved_at END) AS last_sale_at "
      'FROM stock_movements m '
      'WHERE m.product_id IS NOT NULL AND m.location_id IS NOT NULL';

  static const String _costed =
      "type IN ('PURCHASE', 'PURCHASE_VOID', 'PURCHASE_RETURN', 'COST')";

  /// Both tables from nothing — inside the transaction that makes the file
  /// this device's own.
  static Future<void> rebuild(DatabaseExecutor db) async {
    await db.delete('stock_levels');
    await db.delete('stock_costs');
    await db.execute(
      'INSERT INTO stock_levels (product_id, location_id, qty_thousandths, '
      'counted_at, last_sale_at) $_sums GROUP BY m.product_id, m.location_id',
    );
    await db.execute(
      'INSERT INTO stock_costs (product_id, stale) SELECT DISTINCT '
      'product_id, 1 FROM stock_movements '
      'WHERE product_id IS NOT NULL AND $_costed',
    );
    await refreshCosts(db);
  }

  /// THE AVERAGES THAT NEED WORKING OUT AGAIN (`stale`): each product's
  /// movements are read once more, in their fixed order. Nothing to do
  /// almost always — in a shop without purchases, always.
  static Future<int> refreshCosts(DatabaseExecutor db, {int? productId}) async {
    final stale = await db.query(
      'stock_costs',
      columns: ['product_id'],
      where: 'stale = 1${productId == null ? '' : ' AND product_id = ?'}',
      whereArgs: [?productId],
    );
    for (final row in stale) {
      final id = row['product_id']! as int;
      final average = await averageOf(db, id);
      await db.update(
        'stock_costs',
        {
          'average_e6': average.averageE6,
          'cost_currency_code': average.currencyCode,
          'stale': 0,
        },
        where: 'product_id = ?',
        whereArgs: [id],
      );
    }
    return stale.length;
  }

  /// The average cost of a product, worked out from its movements; none
  /// when nothing with a cost ever moved it (its own cost counts then).
  static Future<AverageCost> averageOf(
    DatabaseExecutor db,
    int productId,
  ) async {
    final rows = await db.rawQuery(
      'SELECT type, qty_thousandths, unit_cost_e6, cost_currency_code, '
      'purchase_item_id, purchase_return_item_id, '
      '(SELECT r.purchase_item_id FROM purchase_return_items r '
      'WHERE r.id = purchase_return_item_id) AS returned_item_id '
      'FROM stock_movements WHERE product_id = ? ORDER BY moved_at, uuid',
      [productId],
    );
    final events = [
      for (final row in rows)
        if (StockMovementType.fromDb(row['type']) case final type?)
          CostEvent(
            type: type,
            qtyThousandths: row['qty_thousandths']! as int,
            unitCostE6: row['unit_cost_e6'] as int?,
            currencyCode: row['cost_currency_code'] as String?,
            purchaseLine:
                (row['purchase_item_id'] ?? row['returned_item_id']) as int?,
          ),
    ];
    if (!events.any((e) =>
        e.unitCostE6 != null &&
        (e.type == StockMovementType.purchase ||
            e.type == StockMovementType.cost))) {
      return (averageE6: null, currencyCode: null);
    }
    final own = await db.query(
      'products',
      columns: ['cost_minor', 'cost_currency_code'],
      where: 'id = ?',
      whereArgs: [productId],
      limit: 1,
    );
    final cost = own.isEmpty ? null : own.first['cost_minor'] as int?;
    return replayAverageCost(
      events,
      start: cost == null ? null : cost * 1000000,
      startCurrency:
          own.isEmpty ? null : own.first['cost_currency_code'] as String?,
    );
  }

  // ---- The nightly check ---------------------------------------------------

  /// How many products one step of the check looks at.
  static const int blockSize = 300;

  /// COMPARES EVERY NUMBER WITH THE SUM OF ITS MOVEMENTS and puts right
  /// what differs — in blocks of [blockSize] products, each a transaction
  /// of its own, so that a sale never waits for more than one of them. On
  /// the main device (or a phone on its own) the rule of a count is checked
  /// as well ([StockLedger.settle]). Returns how many numbers were wrong.
  static Future<StockCheck> check(
    Database db, {
    int block = blockSize,
    Future<void> Function()? between,
  }) async {
    final top = Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT MAX(COALESCE((SELECT MAX(product_id) FROM stock_levels), '
            '0), COALESCE((SELECT MAX(product_id) FROM stock_movements), 0))',
          ),
        ) ??
        0;
    var wrong = 0;
    var fixes = 0;
    final main = await StockLedger.isMain(db);
    for (var from = 0; from < top; from += block) {
      final args = [from, from + block];
      await db.transaction((txn) async {
        final levels = await txn.rawQuery(
          'SELECT product_id, location_id, qty_thousandths AS qty, '
          'counted_at, last_sale_at FROM stock_levels '
          'WHERE product_id > ? AND product_id <= ?',
          args,
        );
        final sums = await txn.rawQuery(
          '$_sums AND m.product_id > ? AND m.product_id <= ? '
          'GROUP BY m.product_id, m.location_id',
          args,
        );
        final held = {
          for (final row in levels)
            StockKey(row['product_id']! as int, row['location_id']! as int):
                row,
        };
        final right = {
          for (final row in sums)
            StockKey(row['product_id']! as int, row['location_id']! as int):
                row,
        };
        for (final key in {...held.keys, ...right.keys}) {
          final have = held[key];
          final want = right[key];
          final same = have != null &&
              have['qty'] == (want?['qty'] ?? 0) &&
              have['counted_at'] == want?['counted_at'] &&
              have['last_sale_at'] == want?['last_sale_at'];
          if (same) continue;
          wrong++;
          await txn.delete(
            'stock_levels',
            where: 'product_id = ? AND location_id = ?',
            whereArgs: [key.productId, key.locationId],
          );
          if (want == null) continue;
          await txn.insert('stock_levels', {
            'product_id': key.productId,
            'location_id': key.locationId,
            'qty_thousandths': want['qty'],
            'counted_at': want['counted_at'],
            'last_sale_at': want['last_sale_at'],
          });
        }
        if (main) {
          final ledger = await StockLedger.open(txn);
          if (ledger != null) {
            final counted = [
              for (final MapEntry(:key, :value) in right.entries)
                if (value['counted_at'] != null) key,
            ];
            fixes += (await ledger.settle(counted)).length;
          }
        }
      });
      await between?.call();
    }
    await db.transaction(refreshCosts);
    return StockCheck(wrong: wrong, countFixes: fixes);
  }
}

/// What the nightly check found.
class StockCheck {
  const StockCheck({required this.wrong, required this.countFixes});

  /// Numbers that were not the sum of their movements.
  final int wrong;

  /// Counts the movements did not add up to.
  final int countFixes;
}
