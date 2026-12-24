import 'package:sqflite/sqflite.dart';

import '../db/migrations/migration_v17.dart';
import 'average_costs.dart';
import 'stock_ledger.dart';

/// WHAT THE MOVEMENTS ADD UP TO, on this device (`stock_levels`,
/// `stock_costs`): kept by the triggers of `MigrationV15`, never sent, never
/// in a backup — and so made again here, after a restore and on a device
/// that joined a shop, and CHECKED at night (docs/inventory-design.md §2.6).
///
/// A LEVEL IS THE MOVEMENTS PLUS WHAT AN ARCHIVED YEAR TOOK OUT OF THEM
/// (`archived_stock`, app 2.0.7).
abstract final class StockLevels {
  static const String _names =
      'product_id, location_id, SUM(qty) AS qty, '
      'MAX(counted_at) AS counted_at, MAX(last_sale_at) AS last_sale_at';

  /// The numbers of the products [which] picks (an SQL condition on
  /// `product_id`).
  static String _sums(String which) => 'SELECT $_names FROM ('
      'SELECT m.product_id, m.location_id, SUM(m.qty_thousandths) AS qty, '
      'MAX(CASE WHEN ${MigrationV17.standingCount('m')} THEN m.moved_at END) '
      'AS counted_at, '
      "MAX(CASE WHEN m.type = 'SALE' THEN m.moved_at END) AS last_sale_at "
      'FROM stock_movements m WHERE m.$which AND m.location_id IS NOT NULL '
      'GROUP BY m.product_id, m.location_id UNION ALL '
      'SELECT a.product_id, a.location_id, SUM(a.qty_thousandths), NULL, '
      'MAX(a.last_sale_at) FROM archived_stock a WHERE a.$which '
      'GROUP BY a.product_id, a.location_id) '
      'GROUP BY product_id, location_id';

  static const String _costed =
      "type IN ('PURCHASE', 'PURCHASE_VOID', 'PURCHASE_RETURN', 'COST')";

  /// Both tables from nothing — inside the transaction that makes the file
  /// this device's own.
  static Future<void> rebuild(DatabaseExecutor db) async {
    await db.delete('stock_levels');
    await db.delete('stock_costs');
    await db.execute(
      'INSERT INTO stock_levels (product_id, location_id, qty_thousandths, '
      'counted_at, last_sale_at) ${_sums('product_id IS NOT NULL')}',
    );
    await db.execute(
      'INSERT INTO stock_costs (product_id, stale) SELECT DISTINCT '
      'product_id, 1 FROM (SELECT product_id FROM stock_movements '
      'WHERE product_id IS NOT NULL AND $_costed '
      'UNION SELECT product_id FROM archived_costs)',
    );
    await refreshCosts(db);
  }

  /// The average costs that need working out again ([AverageCosts]).
  static Future<int> refreshCosts(DatabaseExecutor db, {int? productId}) =>
      AverageCosts.refresh(db, productId: productId);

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
            '0), COALESCE((SELECT MAX(product_id) FROM stock_movements), 0), '
            'COALESCE((SELECT MAX(product_id) FROM archived_stock), 0))',
          ),
        ) ??
        0;
    var wrong = 0;
    var fixes = 0;
    final main = await StockLedger.isMain(db);
    for (var from = 0; from < top; from += block) {
      final args = [from, from + block];
      final which = 'product_id BETWEEN ${from + 1} AND ${from + block}';
      await db.transaction((txn) async {
        final levels = await txn.rawQuery(
          'SELECT product_id, location_id, qty_thousandths AS qty, '
          'counted_at, last_sale_at FROM stock_levels '
          'WHERE product_id > ? AND product_id <= ?',
          args,
        );
        final sums = await txn.rawQuery(_sums(which));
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
