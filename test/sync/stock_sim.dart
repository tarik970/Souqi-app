import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/stock_ledger.dart';
import 'package:souqi/data/repositories/stock_levels.dart';
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/sync_spec.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'simulator.dart';

/// GOODS IN THE SIMULATOR (app 2.0.0, docs/inventory-design.md §19.3): what a
/// device's stock is, in a form two devices can be compared in, and THE GOODS
/// LAW.
abstract final class SimStock {
  static Future<void> switchOn(SimDevice main) =>
      StockRepository(main.db).switchOn();

  /// SALES THE MAIN DEVICE HELD WHEN IT SWITCHED STOCK ON, dated after that
  /// moment by a clock that ran ahead (returns as well). They were made
  /// before it, whatever the clock said: they name no place — or, from a time
  /// when stock was on before, may have been voided while it was off —, and
  /// the counting that follows already sees what is on the shelf.
  static final Set<String> soldBefore = {};

  static Future<void> noteSoldBefore(DatabaseExecutor db) async {
    final since = await StockLedger.switchedOnAt(db);
    for (final row in await db.rawQuery(
      'SELECT uuid FROM invoices WHERE created_at >= ?1 UNION ALL '
      'SELECT uuid FROM invoice_returns WHERE created_at >= ?1',
      [since],
    )) {
      soldBefore.add(SyncSchema.uuidText(row['uuid']));
    }
  }

  static Future<void> switchOff(SimDevice main) =>
      StockRepository(main.db).switchOff();

  /// The shop's place, as [device] knows it.
  static Future<int> shop(SimDevice device) async =>
      (await StockRepository(device.db).here())!.id;

  static Future<int> _product(SimDevice device, String uuid) async =>
      (await device.db.query('products',
              columns: ['id'],
              where: 'uuid = ?',
              whereArgs: [SyncSchema.uuidFromText(uuid)]))
          .single['id']! as int;

  /// The stock of the product [uuid] in the shop, in whole pieces.
  static Future<int> of(SimDevice device, String uuid) async {
    final rows = await device.db.rawQuery(
      'SELECT COALESCE(SUM(l.qty_thousandths), 0) AS n FROM stock_levels l '
      'JOIN products p ON p.id = l.product_id WHERE p.uuid = ?',
      [SyncSchema.uuidFromText(uuid)],
    );
    return (rows.single['n']! as int) ~/ 1000;
  }

  /// [pieces] counted on [device], now — or [at].
  static Future<void> count(
    SimDevice device,
    String uuid,
    int pieces, {
    DateTime? at,
  }) async {
    final product = await _product(device, uuid);
    final place = await shop(device);
    await device.db.transaction((txn) async {
      await (await StockLedger.open(txn))!.count(
        productId: product,
        locationId: place,
        countedThousandths: pieces * 1000,
        at: at,
      );
    });
  }

  /// THE GOODS OF A SALE WRITTEN BY HAND leave, the way the app's own sale
  /// does it (`InvoiceRepository.saveSale`): the invoice names the place,
  /// its lines move, and the main device checks the counts.
  static Future<void> soldByHand(Transaction txn, int invoice) async {
    final ledger = await StockLedger.open(txn);
    final place = await ledger?.sellsFrom();
    if (ledger == null || place == null) return;
    await txn.update('invoices', {'location_id': place},
        where: 'id = ?', whereArgs: [invoice]);
    await ledger.settleAsMain(await ledger.sold(invoice, locationId: place));
  }

  /// Every movement [db] holds, by uuid.
  static Future<Map<String, Map<String, Object?>>> movements(
    Database db,
  ) async =>
      {
        for (final row in await db.query('stock_movements'))
          SyncSchema.uuidText(row['uuid']): row,
      };

  /// "product @ place" → quantity, last count, last sale — as the numbers
  /// on the screen are kept.
  static Future<Map<String, String>> levels(Database db) async => {
        for (final row in await db.rawQuery(
          'SELECT p.uuid AS product, k.uuid AS place, l.* '
          'FROM stock_levels l JOIN products p ON p.id = l.product_id '
          'JOIN stock_locations k ON k.id = l.location_id',
        ))
          '${SyncSchema.uuidText(row['product'])} @ '
                  '${SyncSchema.uuidText(row['place'])}':
              '${row['qty_thousandths']} counted ${row['counted_at']} '
                  'sold ${row['last_sale_at']}',
      };

  /// LAW 3 on [device]: `stock_levels` is the sum of the movements it holds
  /// and of what the archived years kept of theirs (app 2.0.7).
  static Future<void> expectLevelsAreSums(
    SimDevice device, {
    String when = '',
  }) async {
    final sums = {
      for (final row in await device.db.rawQuery(
        'SELECT product_id, location_id, SUM(qty_thousandths) AS n FROM ('
        'SELECT product_id, location_id, qty_thousandths '
        'FROM stock_movements UNION ALL '
        'SELECT product_id, location_id, qty_thousandths '
        'FROM archived_stock) '
        'WHERE product_id IS NOT NULL AND location_id IS NOT NULL '
        'GROUP BY location_id, product_id',
      ))
        '${row['product_id']}@${row['location_id']}': row['n'],
    };
    final held = {
      for (final row in await device.db.query('stock_levels'))
        // (A place a distributor's phone sold from once and holds nothing of
        // any more: 0 of nothing, never counted.)
        if (sums.containsKey('${row['product_id']}@${row['location_id']}') ||
            row['qty_thousandths'] != 0 ||
            row['counted_at'] != null)
          '${row['product_id']}@${row['location_id']}': row['qty_thousandths'],
    };
    expect(held, sums,
        reason: '$when — ${device.name}: the stock is the sum of its '
            'movements');
  }

  /// "product" → its average cost now.
  static Future<Map<String, String>> averages(Database db) async {
    await db.transaction(StockLevels.refreshCosts);
    return {
      for (final row in await db.rawQuery(
        'SELECT p.uuid, c.* FROM stock_costs c '
        'JOIN products p ON p.id = c.product_id '
        'WHERE c.average_e6 IS NOT NULL',
      ))
        SyncSchema.uuidText(row['uuid']):
            '${row['average_e6']} ${row['cost_currency_code']}',
    };
  }

  /// THE GOODS LAW, once everybody has sent and taken everything:
  ///
  ///  1. every device has the same stock and the same average cost of every
  ///     product;
  ///  2. the stock is the last count plus everything after it: up to the
  ///     moment of the latest count, the movements add up to exactly what
  ///     was counted;
  ///  3. `stock_levels` is the sum of the movements (added up here by other
  ///     SQL than the app's);
  ///  5. every paper moved its goods exactly once, whatever was sent twice
  ///     and whoever wrote the movement: one SALE per sold line of a counted
  ///     product, its exact opposite when — and only when — the sale was
  ///     voided, one RETURN per returned line.
  ///
  /// (What was sold before inventory was switched on LAST is held to less:
  /// a sale voided, or a product found again, while the shop kept no stock
  /// moved nothing. What such a paper did move is still checked.)
  ///
  /// (5 for purchases and 6, what is owed to suppliers, are
  /// `SimPurchases.expectPurchaseLaw`; 4, transfers, comes with the phase
  /// that writes them.)
  static Future<void> expectGoodsLaw(
    SimDevice main,
    Iterable<SimDevice> others, {
    String when = '',
  }) async {
    final db = main.db;
    final since = await StockLedger.switchedOnAt(db);

    // 3, on every device.
    for (final device in [main, ...others]) {
      await expectLevelsAreSums(device, when: when);
    }

    // 1.
    final levels = await SimStock.levels(db);
    final averaged = await averages(db);
    for (final device in others) {
      expect(await SimStock.levels(device.db), levels,
          reason: '$when — ${device.name} has the stock ${main.name} has');
      expect(await averages(device.db), averaged,
          reason: '$when — ${device.name} has the averages ${main.name} has');
    }
    if (since == null) return;

    // 2. (A count from before the last switch-on does not count any more;
    // one of an archived year is kept in the archive's figures.)
    final cut = await StockLedger.cutMs(db);
    for (final level in await db.query(
      'stock_levels',
      where: 'counted_at >= ? AND counted_at >= ?',
      whereArgs: [since, cut],
    )) {
      final args = [
        level['product_id'],
        level['location_id'],
        level['counted_at'],
      ];
      final count = (await db.rawQuery(
        'SELECT counted_thousandths AS n, hex(uuid) AS id '
        'FROM stock_movements WHERE product_id = ? '
        "AND location_id = ? AND moved_at = ? AND type IN ('COUNT', 'OPENING') "
        // (One that was taken back with its import never happened.)
        'AND id NOT IN (SELECT reverses_id FROM stock_movements '
        'WHERE reverses_id IS NOT NULL) '
        'ORDER BY uuid DESC LIMIT 1',
        args,
      ))
          .single;
      final upTo = (await db.rawQuery(
        'SELECT SUM(qty_thousandths) AS n FROM ('
        'SELECT qty_thousandths FROM stock_movements '
        'WHERE product_id = ?1 AND location_id = ?2 AND moved_at <= ?3 '
        'UNION ALL SELECT qty_thousandths FROM archived_stock '
        'WHERE product_id = ?1 AND location_id = ?2)',
        args,
      ))
          .single['n'];
      expect(upTo, count['n'],
          reason: '$when — ${main.name}: product ${level['product_id']} was '
              'counted ${count['n']} at ${level['counted_at']} '
              '(${count['id']}); its movements up to then add up to $upTo');
    }

    // 5.
    final moved = await movements(db);
    final wanted = <String, (int, String)>{};
    final excused = <String>{};
    final open = <String>{};
    for (final line in await db.rawQuery(
      'SELECT t.uuid, t.qty_thousandths, t.base_qty_thousandths, '
      't.location_id AS own, i.location_id, i.created_at, i.voided_at, '
      'i.invoice_no, i.uuid AS paper FROM invoice_items t JOIN invoices i ON i.id = t.invoice_id '
      'JOIN products p ON p.id = t.product_id '
      'WHERE ${StockLedger.trackedSql('p')}',
    )) {
      final sale = StockIds.of(line['uuid'], StockIds.sale);
      final saleId = SyncSchema.uuidText(sale);
      final voidId = SyncSchema.uuidText(StockIds.of(sale, StockIds.cancelled));
      final qty =
          (line['base_qty_thousandths'] ?? line['qty_thousandths'])! as int;
      if (line['location_id'] == null) {
        // Sold while the shop kept no stock.
        expect(
            (line['created_at']! as int) < since ||
                soldBefore.contains(SyncSchema.uuidText(line['paper'])),
            isTrue,
            reason: '$when — sale ${line['invoice_no']} was made while the '
                'shop keeps stock and names no place');
        expect(moved.containsKey(saleId), isFalse,
            reason: '$when — sale ${line['invoice_no']} names no place');
        continue;
      }
      if ((line['created_at']! as int) < since ||
          soldBefore.contains(SyncSchema.uuidText(line['paper']))) {
        excused.addAll([saleId, voidId]);
      }
      wanted[saleId] = (-qty, 'SALE');
      if (line['voided_at'] != null) {
        wanted[voidId] = (qty, 'SALE_VOID');
      } else {
        open.add(voidId);
      }
    }
    for (final line in await db.rawQuery(
      'SELECT t.uuid, t.qty_thousandths, t.base_qty_thousandths, '
      't.location_id, r.created_at, r.uuid AS paper FROM invoice_return_items t '
      'JOIN invoice_returns r ON r.id = t.return_id '
      'JOIN products p ON p.id = t.product_id '
      'WHERE t.location_id IS NOT NULL AND ${StockLedger.trackedSql('p')}',
    )) {
      final id = SyncSchema.uuidText(StockIds.of(line['uuid'], StockIds.back));
      if ((line['created_at']! as int) < since ||
          soldBefore.contains(SyncSchema.uuidText(line['paper']))) {
        excused.add(id);
      }
      wanted[id] = (
        (line['base_qty_thousandths'] ?? line['qty_thousandths'])! as int,
        'RETURN',
      );
    }
    for (final MapEntry(key: id, value: (qty, type)) in wanted.entries) {
      final row = moved[id];
      if (row == null && excused.contains(id)) continue;
      expect(row, isNotNull,
          reason: '$when — ${main.name}: the $type $id ($qty) moved no goods');
      expect((row!['qty_thousandths'], row['type']), (qty, type),
          reason: '$when — ${main.name}: what $id moved');
    }
    for (final id in open) {
      expect(moved.containsKey(id), isFalse,
          reason: '$when — ${main.name}: goods of a sale that stands came '
              'back ($id: ${moved[id]})');
    }
    // No movement of a sale without its paper, unless the paper is gone.
    for (final MapEntry(key: id, value: row) in moved.entries) {
      if (!const {'SALE', 'SALE_VOID'}.contains(row['type'])) continue;
      if (row['invoice_id'] == null || row['product_id'] == null) continue;
      expect(wanted.containsKey(id), isTrue,
          reason: '$when — ${main.name}: ${row['type']} $id belongs to no '
              'line of invoice ${row['doc_no']}');
    }
  }

  /// Every device holds the same rows of the shop.
  static Future<void> expectSameShop(
    SimDevice main,
    Iterable<SimDevice> others, {
    String when = '',
  }) async {
    final wanted = await shopRows(main);
    for (final device in others) {
      final mine = await shopRows(device);
      for (final table in SyncSchema.tables) {
        expect(mine[table], wanted[table],
            reason: '$when — ${device.name}: $table '
                '(${SyncSpec.referencesOf(table).keys})');
      }
      expect((await SyncRepository(device.db).pendingUploads()).shown, 0,
          reason: '$when — ${device.name}: nothing is left to send');
    }
  }
}

/// EVERY MOVEMENT ANY DEVICE EVER WROTE — kept outside the databases. Goods
/// that moved have moved: at rest each of them is on the main device, as it
/// was written.
class StockBook {
  final Map<String, (SimDevice, String)> _made = {};

  /// Voids that were not taken because the shop kept the sale
  /// ([expectOnMain]), by the device that wrote them. It stays right when
  /// the sale is deleted later (seed 26117) — until ANOTHER device voids it.
  final Map<String, SimDevice> _refused = {};

  int get length => _made.length;

  /// The movements that went into an archive with their sales (app 2.0.7;
  /// `ChaosVans` looks at each chunk that goes).
  final Set<String> archived = {};

  static String _facts(Map<String, Object?> row) =>
      '${row['type']} ${row['qty_thousandths']} at ${row['moved_at']} '
      '(${row['counted_thousandths']})';

  /// Writes down what [device] holds and the book does not know yet.
  Future<void> note(SimDevice device) async {
    for (final MapEntry(:key, :value)
        in (await SimStock.movements(device.db)).entries) {
      if (_refused[key] case final by? when by != device) _refused.remove(key);
      _made.putIfAbsent(key, () => (device, _facts(value)));
    }
  }

  /// [excused]: devices that are away with what they made.
  Future<void> expectOnMain(
    SimDevice main, {
    Set<SimDevice> excused = const {},
    String when = '',
  }) async {
    final held = await SimStock.movements(main.db);
    final elsewhere = <String>{
      for (final device in excused)
        ...(await SimStock.movements(device.db)).keys,
    };
    // The void of a sale the shop KEPT when an old main device had voided
    // and deleted it: not taken, the goods are still out.
    final standing = <String>{
      for (final row in await main.db.rawQuery(
        'SELECT m.uuid FROM stock_movements m '
        'JOIN invoices i ON i.id = m.invoice_id '
        "WHERE m.type = 'SALE' AND i.voided_at IS NULL",
      ))
        SyncSchema.uuidText(StockIds.of(row['uuid'], StockIds.cancelled)),
    };
    final missing = <String>[];
    for (final MapEntry(key: id, value: (maker, facts)) in _made.entries) {
      final row = held[id];
      if (row == null) {
        if (excused.contains(maker) || elsewhere.contains(id)) continue;
        if (archived.contains(id)) continue;
        if (standing.contains(id)) {
          _refused[id] = maker;
        } else if (!_refused.containsKey(id)) {
          missing.add('$id of ${maker.name}: $facts');
        }
        continue;
      }
      expect(_facts(row), facts,
          reason: '$when — the movement $id of ${maker.name} is what it was');
    }
    expect(missing, isEmpty,
        reason: '$when — GOODS VANISHED: movements made on a device and not '
            'on the main device');
  }
}
