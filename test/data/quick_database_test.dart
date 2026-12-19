import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/data/db/app_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'quick_database.dart';

/// THE TESTS' OWN SHORT CUT TO A NEW DATABASE IS NO OTHER DATABASE: made
/// from the template ([quickDatabaseFactory]) it holds what the migrations
/// make, object for object and row for row — and its random ids are its own.
void main() {
  setUpAll(sqfliteFfiInit);

  late Directory root;
  setUp(() async => root = await Directory.systemTemp.createTemp('souqi-qdb-'));
  tearDown(() => root.delete(recursive: true));

  Future<AppDatabase> open(DatabaseFactory factory, String name) =>
      AppDatabase.open(factory: factory, path: p.join(root.path, name));

  /// What is different in every new database: row → what stands for it.
  Object? plain(String table, String column, Object? value, int since) {
    if (column == 'uuid') return (value! as Uint8List).length;
    if (table == 'local_state' && column == 'device_id') {
      return RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$')
          .hasMatch(value! as String);
    }
    if (value is int && value >= since) return 'now';
    return value;
  }

  Future<Map<String, Object?>> contentOf(Database db, int since) async {
    final master = await db.rawQuery(
      'SELECT type, name, tbl_name, sql FROM sqlite_master '
      'ORDER BY type, name',
    );
    return {
      for (final pragma in ['user_version', 'foreign_keys', 'busy_timeout'])
        pragma: (await db.rawQuery('PRAGMA $pragma')).single.values.single,
      'schema': master,
      // The order the triggers were made in is the order they run in.
      'triggers': [
        for (final row in await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'trigger' "
          'ORDER BY rowid',
        ))
          row['name'],
      ],
      for (final row in master)
        if (row['type'] == 'table')
          row['name']! as String: [
            for (final line in await db.rawQuery(
              'SELECT * FROM "${row['name']}"',
            ))
              {
                for (final MapEntry(key: column, :value) in line.entries)
                  column: plain(row['name']! as String, column, value, since),
              },
          ],
    };
  }

  test('the same objects, the same rows, sound — and ids of its own',
      () async {
    final since = DateTime.now().toUtc().millisecondsSinceEpoch;
    final made = await open(databaseFactoryFfi, 'migrated.db');
    final quick = await open(quickDatabaseFactory, 'quick.db');
    final again = await open(quickDatabaseFactory, 'again.db');
    expect(await contentOf(quick.db, since), await contentOf(made.db, since));
    expect(await contentOf(again.db, since), await contentOf(made.db, since));
    expect(
      (await quick.db.rawQuery('PRAGMA integrity_check')).single.values.single,
      'ok',
    );
    expect(await quick.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);

    Future<Set<String>> ids(AppDatabase database) async => {
          for (final table in ['settings', 'currencies', 'units', 'roles'])
            for (final row in await database.db.query(table))
              '${row['uuid']}',
          '${(await database.db.query('local_state')).single['device_id']}',
        };
    final own = await ids(quick);
    expect(own.length, greaterThan(10));
    expect(own.intersection(await ids(again)), isEmpty);

    for (final database in [made, quick, again]) {
      await database.close();
    }
  });

  test('a database that exists is opened, not made again', () async {
    final first = await open(quickDatabaseFactory, 'shop.db');
    await first.db.insert('settings', {
      'key': 'shop_name',
      'value': 'Hope',
      'updated_at': 1,
    });
    await first.close();
    final second = await open(quickDatabaseFactory, 'shop.db');
    expect(
      (await second.db.query('settings', where: "key = 'shop_name'")).single[
          'value'],
      'Hope',
    );
    await second.close();
  });
}
