import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/sync_outbox.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'ops_14d.dart';
import 'simulator.dart';
import 'stock_sim.dart';

/// THE UPDATE TO 2.0.0 (schema 15, protocol 8) FINDS A COUNTER WITH UNSENT
/// WORK.
///
/// `test/fixtures/sync_1_4_7/` holds two database files written BY APP
/// 1.4.7+15 ITSELF (see `README.md` there): a main device, and a counter
/// that sold, took goods back, voided, took money and added a product while
/// the main device was away. Both phones are updated before the two meet
/// again.
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;
  late SimDevice counter;

  setUp(() async {
    final dir = Directory('test/fixtures/sync_1_4_7');
    sim = await Sim.adopt(
      hub: File('${dir.path}/hub.db'),
      clients: {'Counter 2': File('${dir.path}/client.db')},
    );
    counter = sim.clients.single;
  });
  tearDown(() => sim.close());

  Future<void> start() async {
    await sim.hub.restart();
    await counter.restart();
  }

  Future<void> settleDown() async {
    for (var pass = 0; pass < 3; pass++) {
      final result = await sim.sync(counter);
      expect(result.refused, isNull);
      expect(result.stuck, isEmpty);
    }
  }

  Future<List<Map<String, Object?>>> unsentSales() async => [
        for (final row in await counter.db.query('invoices', orderBy: 'id'))
          if (await SyncOutbox.isPrivate(counter.db, 'invoices', row['uuid']))
            row,
      ];

  Future<int> rows(Database db, String table) async => Sqflite.firstIntValue(
      await db.rawQuery('SELECT COUNT(*) FROM $table'))!;

  Future<String> uuidOfProduct(Database db, String name) async =>
      SyncSchema.uuidText((await db.query('products',
              columns: ['uuid'], where: 'name = ?', whereArgs: [name]))
          .single['uuid']);

  test('both databases come up to schema 15 with the new tables empty and '
      'every old row as it was', () async {
    for (final device in [sim.hub, counter]) {
      expect(
        (await device.db.rawQuery('PRAGMA user_version')).first.values.first,
        AppDatabase.schemaVersion,
      );
      expect(await rows(device.db, 'invoices'), greaterThan(4));
      for (final table in const [
        'stock_locations',
        'stock_rules',
        'stock_movements',
        'stock_levels',
        'stock_costs',
      ]) {
        expect(await rows(device.db, table), 0, reason: '${device.name} $table');
      }
      expect(
        Sqflite.firstIntValue(await device.db.rawQuery(
          'SELECT COUNT(*) FROM invoice_items WHERE location_id IS NOT NULL',
        )),
        0,
      );
    }
  });

  test('THE WORK THE COUNTER HAD NOT SENT GOES UP: every paper with its '
      'number, its lines, its void — and both hold the same shop', () async {
    final before = await unsentSales();
    expect(before.length, greaterThanOrEqualTo(4));
    await start();
    expect(await SyncStore(counter.db).readInt(SyncStore.rulesVersion),
        SyncRepository.clientRules);
    expect([for (final row in await unsentSales()) row['uuid']],
        [for (final row in before) row['uuid']]);

    await settleDown();
    for (final sale in before) {
      final there = (await sim.hub.db.query('invoices',
              where: 'uuid = ?', whereArgs: [sale['uuid']]))
          .single;
      for (final column in const [
        'invoice_no',
        'series_no',
        'series_prefix',
        'total_minor',
        'total_base_minor',
        'created_at',
        'voided_at',
        'location_id',
      ]) {
        expect(there[column], sale[column],
            reason: '${sale['invoice_no']}.$column');
      }
      expect(
        await sim.hub.db.query('invoice_items',
            where: 'invoice_id = ?', whereArgs: [there['id']]),
        hasLength((await counter.db.query('invoice_items',
                where: 'invoice_id = ?', whereArgs: [sale['id']]))
            .length),
        reason: '${sale['invoice_no']}',
      );
    }
    // The product the counter had made itself is the shop's now.
    await uuidOfProduct(sim.hub.db, 'Coffee');
    await SimStock.expectSameShop(sim.hub, [counter]);
    for (final device in [sim.hub, counter]) {
      expect(await rows(device.db, 'stock_movements'), 0,
          reason: '${device.name}: inventory is off, nothing moves');
    }
  });

  test('INVENTORY SWITCHED ON BEFORE THE COUNTER CAME BACK: what was sold '
      'before the switch moves nothing, what it sells after it — before it '
      'has heard of the switch — does, once', () async {
    await start();
    await SimStock.switchOn(sim.hub);
    final tea = await uuidOfProduct(sim.hub.db, 'Tea');
    await SimStock.count(sim.hub, tea, 50);
    final sale = await SimShop(sim).sell(counter, {tea: 3});
    expect(await rows(counter.db, 'stock_movements'), 0);

    await settleDown();
    await SimStock.expectSameShop(sim.hub, [counter]);
    await SimStock.expectGoodsLaw(sim.hub, [counter]);
    for (final device in [sim.hub, counter]) {
      expect(await SimStock.of(device, tea), 47, reason: device.name);
      final moved =
          await device.db.query('stock_movements', where: "type = 'SALE'");
      final paper = (await device.db.query('invoices',
              where: 'invoice_no = ?', whereArgs: [sale.invoiceNo]))
          .single;
      expect([for (final row in moved) row['invoice_id']], [paper['id']],
          reason: device.name);
    }
  });

  test('a sale made on 1.4.7 and voided after the switch gives nothing back '
      'that never left', () async {
    await start();
    final old = (await counter.db.query('invoices',
            where: 'voided_at IS NULL AND id NOT IN '
                '(SELECT invoice_id FROM invoice_returns '
                'WHERE invoice_id IS NOT NULL)',
            orderBy: 'id DESC'))
        .first;
    await settleDown();
    await SimStock.switchOn(sim.hub);
    await settleDown();
    final tea = await uuidOfProduct(sim.hub.db, 'Tea');
    await SimStock.count(counter, tea, 10);
    await SimShop(sim).voidSale(counter, SyncSchema.uuidText(old['uuid']));
    await settleDown();
    await SimStock.expectSameShop(sim.hub, [counter]);
    await SimStock.expectGoodsLaw(sim.hub, [counter]);
    expect(await SimStock.of(sim.hub, tea), 10);
  });
}
