import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/migrations/migration_v17.dart';
import 'package:souqi/data/db/migrations/migration_v18.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/order_repository.dart';
import 'package:souqi/data/repositories/purchase_repository.dart';
import 'package:souqi/data/repositories/stock_ledger.dart';
import 'package:souqi/data/repositories/stock_levels.dart';
import 'package:souqi/data/repositories/stock_reports.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/domain/models/purchase_order.dart';
import 'package:souqi/domain/models/stock.dart' show WriteOffReason;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'stock_rows.dart';
import 'v13_test_kit.dart';

/// v16 → v17 (app 2.0.6: orders, expiry dates on counts, the Excel import).
///
/// THE PROMISE: no row of the shop is lost and none is changed; what is new
/// is empty; nothing is logged as a change. The databases it is tried on were
/// written by app 2.0.5 itself (test/fixtures/sync_2_0_5/), a main device
/// and a counter with work it had not sent.
void main() {
  setUpAll(sqfliteFfiInit);

  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('souqi-v17-test-');
  });
  tearDown(() async {
    try {
      await root.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle for a moment.
    }
  });

  Future<String> copyOf(String name) async {
    final path = p.join(root.path, name);
    await File('test/fixtures/sync_2_0_5/$name').copy(path);
    return path;
  }

  Future<Database> raw(String path) => databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );

  Future<Database> upgrade(String path) async {
    final db =
        (await AppDatabase.open(factory: databaseFactoryFfi, path: path)).db;
    addTearDown(db.close);
    return db;
  }

  const added = {
    'purchase_items': ['order_item_id'],
    'stock_movements': ['expires_at', 'dated_thousandths'],
    'stocktake_lines': ['expires_at'],
  };

  for (final name in ['hub.db', 'client.db']) {
    test('$name of app 2.0.5: every row of every table is what it was, to the '
        'last stamp; the new tables and columns are there, empty; nothing is '
        'logged as a change', () async {
      final path = await copyOf(name);
      final old = await raw(path);
      expect(await old.getVersion(), 16);
      final before = await dumpDatabase(old);
      for (final table in [
        'invoices',
        'change_log',
        'audit_log',
        'stock_movements',
        'stock_levels',
        'stock_costs',
        'purchases',
        'purchase_items',
        'supplier_transactions',
        'debt_transactions',
      ]) {
        expect(before[table], isNotEmpty, reason: table);
      }
      await old.close();

      final db = await upgrade(path);
      expect(await db.getVersion(), AppDatabase.schemaVersion);
      final after = await dumpDatabase(db);
      const local = {'import_runs', 'import_rows'};
      expect(
        after.keys.toSet().difference(before.keys.toSet()),
        {...MigrationV17.newTables, ...local, ...MigrationV18.newTables},
      );
      for (final table in [...MigrationV17.newTables, ...local]) {
        expect(after[table], isEmpty, reason: table);
      }
      for (final MapEntry(key: table, value: rows) in before.entries) {
        expect(after[table], hasLength(rows.length), reason: table);
        for (var i = 0; i < rows.length; i++) {
          final row = before18(table, after[table]![i]);
          for (final column in added[table] ?? const <String>[]) {
            expect(row.containsKey(column), isTrue, reason: table);
            expect(row.remove(column), isNull, reason: table);
          }
          expect(row, rows[i], reason: '$table, row $i');
        }
      }
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(
        (await db.rawQuery('PRAGMA integrity_check')).single.values.single,
        'ok',
      );
      // What the triggers of schema 15 had added up is what the new ones
      // say.
      final check = await StockLevels.check(db);
      expect((check.wrong, check.countFixes), (0, 0));
    });
  }

  test('an upgraded database and a new one have the same schema', () async {
    final upgraded = await schemaOf(await upgrade(await copyOf('client.db')));
    final fresh = await schemaOf(await upgrade(p.join(root.path, 'fresh.db')));
    String? tidy(String? sql) => sql?.replaceAll(RegExp(r'\s+'), ' ').trim();
    expect(
      upgraded.map((name, sql) => MapEntry(name, tidy(sql))),
      fresh.map((name, sql) => MapEntry(name, tidy(sql))),
    );
  });

  test('the new columns come last among what a row\'s change is made of: a '
      'bit in an unsent line of a counter\'s log means the column it meant',
      () async {
    final path = await copyOf('client.db');
    final old = await raw(path);
    final before = {
      for (final table in added.keys)
        table: await SyncSchema.mergeColumns(old, table),
    };
    await old.close();
    final db = await upgrade(path);
    for (final MapEntry(key: table, value: columns) in before.entries) {
      expect(await SyncSchema.mergeColumns(db, table),
          [...columns, ...added[table]!],
          reason: table);
    }
  });

  test('a counter of 2.0.5 may order, with a number of its own series',
      () async {
    final db = await upgrade(await copyOf('client.db'));
    await SyncRepository(db).adoptVersion();
    expect((await db.query('local_state')).single['ro_mask'],
        SyncSchema.clientReadOnlyMask);
    final id = await insertStockRow(db, 'purchase_orders');
    final row = (await db.query('purchase_orders',
            where: 'id = ?', whereArgs: [id]))
        .single;
    expect(row['device_id'], '1');
    expect(row['series_no'], isNotNull);
  });

  test('the shop of 2.0.5 goes on: the dated delivery expires, its goods can '
      'be ordered, received for the order and voided again', () async {
    final db = await upgrade(await copyOf('hub.db'));
    final tea = (await db.query('products',
            where: 'name = ?', whereArgs: ['Tea']))
        .single['id']! as int;
    final expiring = await StockReports(db).expiring();
    expect(expiring.map((line) => line.name), contains('Tea'));
    expect(
      expiring.firstWhere((line) => line.productId == tea).expiresAt.toLocal(),
      DateTime(2027, 3),
    );

    final orders = OrderRepository(db);
    final need = (await orders.suggestions(only: {tea})).single;
    expect(need.counted, isTrue);
    expect(need.supplierId, isNotNull);
    final id = await orders.save(
      supplierId: need.supplierId!,
      lines: [
        OrderLine(productId: tea, name: 'Tea', qtyThousandths: 5000),
      ],
    );
    expect((await orders.orderedOpen())[tea], 5000);
    final draft = await orders.draftToReceive(id, currencyCode: 'SYP');
    final purchases = PurchaseRepository(db);
    final bought = await purchases.receive(draft);
    expect((await orders.order(id))!.state, OrderState.received);
    await purchases.voidPurchase(bought, reason: 'not ours');
    expect((await orders.order(id))!.state, OrderState.open);
  });

  group('A COUNT THAT NEVER HAPPENED', () {
    late Database db;
    late int product;
    late int location;
    late StockLedger ledger;

    setUp(() async {
      db = await upgrade(await copyOf('hub.db'));
      product = (await db.query('products',
              where: 'name = ?', whereArgs: ['Sugar']))
          .single['id']! as int;
      location = (await db.query('stock_locations',
              where: "kind = 'SHOP'", orderBy: 'id', limit: 1))
          .single['id']! as int;
      ledger = (await StockLedger.open(db))!;
    });

    Future<Map<String, Object?>> level() async => (await db.query(
          'stock_levels',
          where: 'product_id = ? AND location_id = ?',
          whereArgs: [product, location],
        ))
            .single;

    test('the stock is what it was, counted when it was counted before; a '
        'second time changes nothing; the numbers are the sum of their rows',
        () async {
      final before = await level();
      final at = DateTime.now().add(const Duration(minutes: 1));
      final id = await ledger.count(
          productId: product,
          locationId: location,
          countedThousandths: 7000,
          at: at);
      expect((await level())['qty_thousandths'], 7000);
      expect(await ledger.uncount(id), isNotNull);
      expect(await level(), before);
      expect(await ledger.uncount(id), isNull);
      expect(await level(), before);
      final check = await StockLevels.check(db);
      expect((check.wrong, check.countFixes), (0, 0));
    });

    test('a count that changed nothing is taken back as well; the link that '
        'makes it so may not be missing', () async {
      final before = await level();
      final id = await ledger.count(
        productId: product,
        locationId: location,
        countedThousandths: before['qty_thousandths']! as int,
        at: DateTime.now().add(const Duration(minutes: 1)),
      );
      expect((await level())['counted_at'], isNot(before['counted_at']));
      await ledger.uncount(id);
      expect(await level(), before);
      await expectLater(
        insertMovement(db,
            productId: product,
            locationId: location,
            type: 'REVERSAL',
            qty: 0),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('what the main device corrected about it goes with it, and a count '
        'made since stays right', () async {
      final before = await level();
      final t = DateTime.now().add(const Duration(minutes: 10));
      final id = await ledger.count(
          productId: product,
          locationId: location,
          countedThousandths: 7000,
          at: t);
      // A write-off from before it, heard of late: the count stands.
      await ledger.writeOff(
        productId: product,
        locationId: location,
        qtyThousandths: 500,
        reason: WriteOffReason.damaged,
        at: t.subtract(const Duration(minutes: 5)),
      );
      await ledger.settleAsMain({StockKey(product, location)});
      expect((await level())['qty_thousandths'], 7000);
      await ledger.uncount(id);
      expect((await level())['qty_thousandths'],
          (before['qty_thousandths']! as int) - 500);

      final again = await ledger.count(
          productId: product,
          locationId: location,
          countedThousandths: 6000,
          at: t.add(const Duration(minutes: 1)));
      await ledger.count(
          productId: product,
          locationId: location,
          countedThousandths: 4000,
          at: t.add(const Duration(minutes: 2)));
      await ledger.uncount(again);
      expect((await level())['qty_thousandths'], 4000);
      final check = await StockLevels.check(db);
      expect((check.wrong, check.countFixes), (0, 0));
    });
  });
}
