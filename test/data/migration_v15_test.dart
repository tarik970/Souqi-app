import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/migrations/migration_v15.dart';
import 'package:souqi/data/db/migrations/migration_v17.dart';
import 'package:souqi/data/db/migrations/migration_v18.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'v13_test_kit.dart';

/// v14 → v15 (app 2.0.0: stock, docs/inventory-design.md §17).
///
/// THE PROMISE OF THIS MIGRATION: no row of the shop is touched, not even
/// its version — new, empty tables and new, empty columns. The database it
/// is tried on was written by app 1.4.7 itself (test/fixtures/sync_1_4_7/),
/// on a main device and on a counter with work it had not sent.
void main() {
  setUpAll(sqfliteFfiInit);

  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('souqi-v15-test-');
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
    await File('test/fixtures/sync_1_4_7/$name').copy(path);
    return path;
  }

  Future<Database> raw(String path) => databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );

  const newColumns = {
    'products': {'track_stock', 'supplier_id', 'group_id'},
    'invoices': {'location_id'},
    'invoice_items': {'location_id'},
    'invoice_return_items': {'location_id'},
    'devices': {'location_id'},
    'voucher_batches': {'purchase_item_id'},
    'shift_cash': {'suppliers_minor'},
    // Version 16 (the activity log): worked out for the lines that were
    // there, see migration_v16_test.dart.
    'audit_log': {'customer_id', 'amount_minor', 'search'},
  };
  const localTables = {
    'stock_levels',
    'stock_costs',
    'stock_drafts',
    // Version 17 (orders, the Excel import): see migration_v17_test.dart.
    ...MigrationV17.newTables,
    'import_runs',
    'import_rows',
    // Version 18 (the archive of old movements): migration_v18_test.dart.
    ...MigrationV18.newTables,
  };

  Future<Map<String, String?>> normalised(Database db) async => {
        for (final MapEntry(key: name, value: sql)
            in (await schemaOf(db)).entries)
          name: sql?.replaceAll(RegExp(r'\s+'), ' ').trim(),
      };

  for (final name in ['hub.db', 'client.db']) {
    test('$name of app 1.4.7: every row of every table is what it was, to '
        'the last stamp; the new columns and tables are there, empty; '
        'nothing is logged as a change', () async {
      final path = await copyOf(name);
      final old = await raw(path);
      expect(await old.getVersion(), 14);
      final before = await dumpDatabase(old);
      expect(before['invoices'], isNotEmpty);
      expect(before['change_log'], isNotEmpty);
      await old.close();

      final db =
          (await AppDatabase.open(factory: databaseFactoryFfi, path: path)).db;
      addTearDown(db.close);
      expect(await db.getVersion(), AppDatabase.schemaVersion);
      final after = await dumpDatabase(db);
      expect(
        after.keys.toSet().difference(before.keys.toSet()),
        {...MigrationV15.newTables, ...localTables},
      );
      for (final table in [...MigrationV15.newTables, ...localTables]) {
        expect(after[table], isEmpty, reason: table);
      }
      for (final MapEntry(key: table, value: rows) in before.entries) {
        final added = newColumns[table] ?? const <String>{};
        expect(after[table], hasLength(rows.length), reason: table);
        for (var i = 0; i < rows.length; i++) {
          final row = before18(table, after[table]![i]);
          for (final column in added) {
            expect(row.containsKey(column), isTrue, reason: '$table.$column');
            final value = row.remove(column);
            if (table == 'audit_log') continue;
            expect(value, isNull, reason: '$table.$column');
          }
          if (table == 'audit_log' &&
              row['entity_type'] == 'product' &&
              rows[i]['product_id'] == null) {
            expect(row['product_id'], row['entity_id']);
            row['product_id'] = null;
          }
          expect(row, rows[i], reason: '$table, row $i');
        }
      }
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(
        (await db.rawQuery('PRAGMA integrity_check')).single.values.single,
        'ok',
      );
    });
  }

  test('an upgraded database and a new one have the same schema', () async {
    final upgraded = (await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: await copyOf('hub.db'),
    ))
        .db;
    addTearDown(upgraded.close);
    final fresh = (await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: p.join(root.path, 'fresh.db'),
    ))
        .db;
    addTearDown(fresh.close);
    expect(await normalised(upgraded), await normalised(fresh));
  });

  test('the new columns come last among what a row\'s change is made of: a '
      'bit in an unsent line of a counter\'s log means the column it meant',
      () async {
    final path = await copyOf('client.db');
    final old = await raw(path);
    final before = {
      for (final table in newColumns.keys)
        table: await SyncSchema.mergeColumns(old, table),
    };
    await old.close();
    final db =
        (await AppDatabase.open(factory: databaseFactoryFfi, path: path)).db;
    addTearDown(db.close);
    for (final MapEntry(key: table, value: columns) in before.entries) {
      final now = await SyncSchema.mergeColumns(db, table);
      expect(now.take(columns.length), columns, reason: table);
      expect(
          now.skip(columns.length).toSet().difference(
              {...?v18AddedColumns[table]?.keys}),
          newColumns[table],
          reason: table);
    }
  });

  group('the rules of the ledger in the database', () {
    late Database db;
    late int product;
    late int location;

    setUp(() async {
      db = (await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: p.join(root.path, 'rules.db'),
      ))
          .db;
      product = await db.insert('products', {
        'name': 'Sugar',
        'name_norm': 'sugar',
        'kind': 'GOODS',
        'price_minor': 1000,
        'currency_code': 'SYP',
        'created_at': 1,
        'updated_at': 1,
      });
      location = await db.insert('stock_locations', {'kind': 'SHOP'});
    });
    tearDown(() => db.close());

    Future<int> move(String type, int qty, {int at = 1000, int? counted}) =>
        db.insert('stock_movements', {
          'type': type,
          'moved_at': at,
          'location_id': type == 'COST' ? null : location,
          'product_id': product,
          'qty_thousandths': qty,
          'counted_thousandths': counted,
        });

    Future<Map<String, Object?>> level() async =>
        (await db.query('stock_levels')).single;

    test('type, sign and location are checked', () async {
      await move('SALE', -1000);
      await move('COST', 0);
      await move('OPENING', 5000, counted: 4000);
      for (final (type, qty) in [
        ('SALE', 1000),
        ('SALE', 0),
        ('RETURN', -1000),
        ('WRITE_OFF', 1000),
        ('COUNT', 1000),
        ('MERGE', 0),
        ('GIFT', 1000),
        ('COST', 5),
      ]) {
        await expectLater(move(type, qty), throwsA(isA<DatabaseException>()),
            reason: '$type $qty');
      }
      await expectLater(
        db.insert('stock_movements',
            {'type': 'SALE', 'moved_at': 1, 'qty_thousandths': -1}),
        throwsA(isA<DatabaseException>()),
        reason: 'no location',
      );
    });

    test('a movement is never edited and never deleted; a product with '
        'movements is not deleted; a location never is', () async {
      final id = await move('SALE', -1000);
      for (final change in [
        {'qty_thousandths': -2000},
        {'moved_at': 5},
        {'note': 'x'},
        {'invoice_id': null, 'value_base_minor': 7},
      ]) {
        await expectLater(
          db.update('stock_movements', change, where: 'id = ?', whereArgs: [id]),
          throwsA(isA<DatabaseException>()),
          reason: '$change',
        );
      }
      await expectLater(db.delete('stock_movements'),
          throwsA(isA<DatabaseException>()));
      await expectLater(
          db.delete('products'), throwsA(isA<DatabaseException>()));
      await expectLater(
          db.delete('stock_locations'), throwsA(isA<DatabaseException>()));
      // A product link is emptied and filled again (`ProductRevival`).
      await db.update('stock_movements', {'product_id': null},
          where: 'id = ?', whereArgs: [id]);
      expect((await level())['qty_thousandths'], 0);
      await db.update('stock_movements', {'product_id': product},
          where: 'id = ?', whereArgs: [id]);
      expect((await level())['qty_thousandths'], -1000);
    });

    test('a deleted invoice leaves its movements, without the link', () async {
      final invoice = await db.insert('invoices', {
        'invoice_no': 1,
        'created_at': 1000,
        'currency_code': 'SYP',
        'base_currency_code': 'SYP',
        'rate_num': 1,
        'rate_den': 1,
        'subtotal_minor': 0,
        'total_minor': 0,
        'total_base_minor': 0,
        'location_id': location,
      });
      await db.insert('stock_movements', {
        'type': 'SALE',
        'moved_at': 1000,
        'location_id': location,
        'product_id': product,
        'qty_thousandths': -3000,
        'invoice_id': invoice,
      });
      await db.delete('invoices');
      final row = (await db.query('stock_movements')).single;
      expect(row['invoice_id'], isNull);
      expect(row['row_version'], 1, reason: 'the parent\'s delete says it');
      expect((await level())['qty_thousandths'], -3000);
    });

    test('stock_levels follows every insert, update and delete, with the last '
        'count and the last sale', () async {
      await move('OPENING', 10000, at: 1000, counted: 10000);
      await move('SALE', -3000, at: 2000);
      await move('SALE', -1000, at: 1500);
      var row = await level();
      expect(row['qty_thousandths'], 6000);
      expect(row['counted_at'], 1000);
      expect(row['last_sale_at'], 2000);
      // What the sync writes — its triggers stand still — is added up too.
      await db.update('local_state', {'paused': 1});
      await db.delete('stock_movements', where: 'moved_at = 2000');
      row = await level();
      expect(row['qty_thousandths'], 9000);
      expect(row['last_sale_at'], 1500);
      await db.update('stock_movements', {'qty_thousandths': -4000},
          where: 'moved_at = 1500');
      expect((await level())['qty_thousandths'], 6000);
      await db.update('local_state', {'paused': 0});
      // Inserted with "OR IGNORE", as a trigger hands it down.
      await db.rawInsert(
        'INSERT OR IGNORE INTO stock_movements (type, moved_at, location_id, '
        "product_id, qty_thousandths) VALUES ('SALE', 3000, ?, ?, -500)",
        [location, product],
      );
      expect((await level())['qty_thousandths'], 5500);
    });
  });
}
