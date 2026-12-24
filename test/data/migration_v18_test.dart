import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/migrations/migration_v18.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/stock_levels.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'stock_rows.dart';
import 'v13_test_kit.dart';

/// v17 → v18 (app 2.0.7: vans, the field copy, the archive of old
/// movements).
///
/// THE PROMISE: no row of the shop is lost and none is changed; what is new
/// is empty; nothing is logged as a change. The databases it is tried on were
/// written by app 2.0.6 itself (test/fixtures/sync_2_0_6/), a main device
/// and a counter with work it had not sent.
void main() {
  setUpAll(sqfliteFfiInit);

  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('souqi-v18-test-');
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
    await File('test/fixtures/sync_2_0_6/$name').copy(path);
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

  for (final name in ['hub.db', 'client.db']) {
    test('$name of app 2.0.6: every row of every table is what it was, to the '
        'last stamp; the new tables and columns are there, empty; nothing is '
        'logged as a change', () async {
      final path = await copyOf(name);
      final old = await raw(path);
      expect(await old.getVersion(), 17);
      final before = await dumpDatabase(old);
      for (final table in [
        'invoices',
        'invoice_returns',
        'change_log',
        'audit_log',
        'stock_movements',
        'stock_levels',
        'stock_costs',
        'purchases',
        'purchase_order_items',
        'stock_transfers',
        'supplier_transactions',
        'debt_transactions',
        'devices',
        'local_state',
      ]) {
        expect(before[table], isNotEmpty, reason: table);
      }
      await old.close();

      final db = await upgrade(path);
      expect(await db.getVersion(), 18);
      final after = await dumpDatabase(db);
      expect(
        after.keys.toSet().difference(before.keys.toSet()),
        MigrationV18.newTables.toSet(),
      );
      for (final table in MigrationV18.newTables) {
        expect(after[table], isEmpty, reason: table);
      }
      for (final MapEntry(key: table, value: rows) in before.entries) {
        expect(after[table], hasLength(rows.length), reason: table);
        for (var i = 0; i < rows.length; i++) {
          expect(before18(table, after[table]![i]), rows[i],
              reason: '$table, row $i');
        }
      }
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(
        (await db.rawQuery('PRAGMA integrity_check')).single.values.single,
        'ok',
      );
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

  test('the new columns come last among what a row\'s change is made of',
      () async {
    final path = await copyOf('client.db');
    final old = await raw(path);
    const added = {
      'devices': ['field_copy'],
      'archive_runs': ['stock_cut'],
    };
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

  test('a counter of 2.0.6 may not write what an archive kept', () async {
    final db = await upgrade(await copyOf('client.db'));
    await SyncRepository(db).adoptVersion();
    expect((await db.query('local_state')).single['ro_mask'],
        SyncSchema.clientReadOnlyMask);
    for (final table in MigrationV18.newTables) {
      await expectLater(
        insertStockRow(db, table),
        throwsA(isA<DatabaseException>()),
        reason: table,
      );
    }
  });

  test('what an archive kept counts in the level like a movement, however it '
      'comes, changes and goes', () async {
    final db = await upgrade(await copyOf('hub.db'));
    final level = (await db.query('stock_levels',
            where: 'last_sale_at IS NOT NULL', limit: 1))
        .single;
    final product = level['product_id']! as int;
    final place = level['location_id']! as int;
    Future<(int, int?)> now() async {
      final row = (await db.query('stock_levels',
              where: 'product_id = ? AND location_id = ?',
              whereArgs: [product, place]))
          .single;
      return (row['qty_thousandths']! as int, row['last_sale_at'] as int?);
    }

    final (qty, sold) = await now();
    final run = await db.insert('archive_runs', {
      'created_at': 1,
      'range_from': 1,
      'range_to': 2,
      'label': 'a',
      'file_name': 'a',
      'stock_cut': 0,
    });
    final id = await db.insert('archived_stock', {
      'archive_id': run,
      'product_id': product,
      'location_id': place,
      'qty_thousandths': -3000,
      'sold_thousandths': 3000,
      'last_sale_at': sold! + 5,
    });
    expect(await now(), (qty - 3000, sold + 5));
    await db.update('archived_stock',
        {'qty_thousandths': -1000, 'last_sale_at': sold - 5},
        where: 'id = ?', whereArgs: [id]);
    expect(await now(), (qty - 1000, sold));
    await db.delete('archive_runs', where: 'id = ?', whereArgs: [run]);
    expect(await now(), (qty, sold));
    expect((await StockLevels.check(db)).wrong, 0);
  });
}
