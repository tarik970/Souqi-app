import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/migrations/migration_v17.dart';
import 'package:souqi/data/db/migrations/migration_v18.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/activity_index.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'v13_test_kit.dart';

/// v15 → v16 (app 2.0.4: the activity log).
///
/// THE PROMISE: no row of the shop is lost and none is changed but the lines
/// of the log, which get three new columns — without a new version and
/// without a word in the change log. The databases it is tried on were
/// written by app 2.0.3 itself (test/fixtures/sync_2_0_3/), a main device and
/// a counter with work it had not sent.
void main() {
  setUpAll(sqfliteFfiInit);

  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('souqi-v16-test-');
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
    await File('test/fixtures/sync_2_0_3/$name').copy(path);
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

  const added = {'customer_id', 'amount_minor', 'search'};

  for (final name in ['hub.db', 'client.db']) {
    test('$name of app 2.0.3: every row of every table is what it was, to the '
        'last stamp; only the lines of the log know more than before; '
        'nothing is logged as a change', () async {
      final path = await copyOf(name);
      final old = await raw(path);
      expect(await old.getVersion(), 15);
      final before = await dumpDatabase(old);
      for (final table in [
        'invoices',
        'change_log',
        'audit_log',
        'stock_movements',
        'purchases',
        'debt_transactions',
      ]) {
        expect(before[table], isNotEmpty, reason: table);
      }
      await old.close();

      final db = await upgrade(path);
      expect(await db.getVersion(), AppDatabase.schemaVersion);
      final after = await dumpDatabase(db);
      // (Version 17 brings its own: migration_v17_test.dart.)
      expect(after.keys.toSet().difference(before.keys.toSet()), {
        ...MigrationV17.newTables,
        'import_runs',
        'import_rows',
        ...MigrationV18.newTables,
      });
      const later = {
        'purchase_items': ['order_item_id'],
        'stock_movements': ['expires_at', 'dated_thousandths'],
        'stocktake_lines': ['expires_at'],
      };
      for (final MapEntry(key: table, value: rows) in before.entries) {
        expect(after[table], hasLength(rows.length), reason: table);
        for (var i = 0; i < rows.length; i++) {
          final row = before18(table, after[table]![i]);
          for (final column in later[table] ?? const <String>[]) {
            expect(row.remove(column), isNull);
          }
          if (table == 'audit_log') {
            for (final column in added) {
              expect(row.containsKey(column), isTrue, reason: column);
              row.remove(column);
            }
            if (row['entity_type'] == 'product') {
              expect(row['product_id'], row['entity_id']);
              row['product_id'] = rows[i]['product_id'];
            }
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

  test('the old lines are found by their customer, their amount and their '
      'words, as a line written today would be', () async {
    final db = await upgrade(await copyOf('hub.db'));
    final ahmad = (await db
            .query('customers', where: 'name = ?', whereArgs: ['Ahmad']))
        .single['id'];
    Future<List<Map<String, Object?>>> of(AuditAction action) => db.query(
          'audit_log',
          where: 'action = ? AND customer_id = ?',
          whereArgs: [action.db, ahmad],
        );
    // The void, the return, the adjustment and the special price.
    final voided = (await of(AuditAction.invoiceVoid)).single;
    expect('${voided['search']}', contains('wrong customer'));
    final adjusted = (await of(AuditAction.debtAdjustment)).single;
    expect(adjusted['amount_minor'], 2500);
    expect('${adjusted['search']}', contains('ahmad'));
    expect(await of(AuditAction.invoiceReturn), hasLength(1));
    final special = (await of(AuditAction.customerPriceSet)).single;
    expect('${special['search']}', allOf(contains('sugar'), contains('ahmad')));

    // Every line: what the code of today works out from its facts.
    for (final row in await db.query('audit_log')) {
      final stored = row['details'] as String?;
      final details = stored == null
          ? const <String, Object?>{}
          : (jsonDecode(stored) as Map).cast<String, Object?>();
      expect(
        row['search'],
        ActivityIndex.searchText(details,
            product: row['product_name'] as String?),
        reason: '${row['action']} $stored',
      );
      expect(
        row['amount_minor'],
        ActivityIndex.amount(details, baseCurrency: 'SYP'),
        reason: '${row['action']} $stored',
      );
    }
  });

  test('a line nobody can read (written by hand, cut off) stops nothing',
      () async {
    final path = await copyOf('hub.db');
    final old = await raw(path);
    await old.insert('audit_log', {
      'created_at': 1,
      'action': 'SOMETHING_NEW',
      'details': '{"cut": ',
    });
    await old.close();
    final db = await upgrade(path);
    final row = (await db.query('audit_log',
            where: 'action = ?', whereArgs: ['SOMETHING_NEW']))
        .single;
    expect(row['details'], '{"cut": ');
    expect(row['search'], isNull);
    expect(row['amount_minor'], isNull);
  });

  test('an upgraded database and a new one have the same schema', () async {
    final upgraded = await schemaOf(await upgrade(await copyOf('client.db')));
    final fresh = await schemaOf(await upgrade(p.join(root.path, 'fresh.db')));
    String? tidy(String? sql) => sql?.replaceAll(RegExp(r'\s+'), ' ').trim();
    expect(
      upgraded.map((name, sql) => MapEntry(name, tidy(sql))),
      fresh.map((name, sql) => MapEntry(name, tidy(sql))),
    );
    expect(fresh.keys, containsAll(['trg_audit_frozen', 'trg_audit_no_delete']));
  });

  test('the new columns come last among what a row\'s change is made of: a '
      'bit in an unsent line of a counter\'s log means the column it meant',
      () async {
    final path = await copyOf('client.db');
    final old = await raw(path);
    final before = await SyncSchema.mergeColumns(old, 'audit_log');
    await old.close();
    final now =
        await SyncSchema.mergeColumns(await upgrade(path), 'audit_log');
    expect(now.take(before.length), before);
    expect(now.skip(before.length).toSet(), added);
  });

  group('NOBODY EDITS OR DELETES A LINE', () {
    late Database db;
    setUp(() async => db = await upgrade(await copyOf('hub.db')));

    Matcher refused(String word) => throwsA(isA<DatabaseException>()
        .having((e) => '$e', 'text', contains(word)));

    test('not the one who is signed in, not the owner, not a new line, not an '
        'old one', () async {
      final fresh = await AuditRepository(db).log(
        AuditAction.sale,
        amountMinor: 5000,
        details: {'invoice_no': 7, 'total': 5000},
      );
      for (final id in [1, fresh]) {
        for (final change in <Map<String, Object?>>[
          {'details': '{}'},
          {'created_at': 5},
          {'action': 'CASH_IN'},
          {'amount_minor': 1},
          {'search': 'nothing'},
          {'product_name': 'x'},
          {'created_by_user_id': 77},
          {'device_id': '9'},
        ]) {
          await expectLater(
            db.update('audit_log', change, where: 'id = ?', whereArgs: [id]),
            refused('never edited'),
            reason: '$id $change',
          );
        }
        await expectLater(
          db.delete('audit_log', where: 'id = ?', whereArgs: [id]),
          refused('never deleted'),
        );
      }
      await expectLater(db.delete('audit_log'), refused('never deleted'));
    });

    test('a line cannot be made to speak of another product or customer; a '
        'link goes when its row goes', () async {
      Future<int> product(String name) => db.insert('products', {
            'name': name,
            'name_norm': name.toLowerCase(),
            'kind': 'GOODS',
            'price_minor': 1000,
            'currency_code': 'SYP',
            'created_at': 1,
            'updated_at': 1,
          });
      final one = await product('One');
      final two = await product('Two');
      final line = await AuditRepository(db)
          .log(AuditAction.productEdit, entityType: 'product', entityId: one);
      for (final value in [two, null]) {
        await expectLater(
          db.update('audit_log', {'product_id': value},
              where: 'id = ?', whereArgs: [line]),
          refused('never edited'),
          reason: '$value',
        );
      }
      await db.delete('products', where: 'id = ?', whereArgs: [one]);
      final row =
          (await db.query('audit_log', where: 'id = ?', whereArgs: [line]))
              .single;
      expect(row['product_id'], isNull);
      expect(row['entity_id'], isNull);
      expect(row['product_name'], 'One', reason: 'what it was called stays');
    });
  });
}
