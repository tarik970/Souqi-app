import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/sync/sync_spec.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// `SyncSpec` AGAINST THE REAL SCHEMA. A row leaves a device with every
/// link written as the uuid of the row it points at; a link the spec does
/// not know would travel as a bare local id and point at some OTHER row on
/// the device that receives it — silently. So a column that looks like a
/// link must be declared one way or the other, and what is declared must
/// exist.
void main() {
  setUpAll(sqfliteFfiInit);

  late Database db;

  setUp(() async => db = (await openTestDb()).db);
  tearDown(() => db.close());

  Future<Map<String, String>> columnsOf(String table) async => {
        for (final row in await db.rawQuery('PRAGMA table_info("$table")'))
          row['name']! as String: (row['type']! as String).toUpperCase(),
      };

  test('every column of a synced table that looks like a link is declared: '
      'a reference, or expressly not one', () async {
    final missing = <String>[];
    for (final table in SyncSchema.tables) {
      final declared = SyncSpec.referencesOf(table).keys.toSet();
      final not = SyncSpec.notReferences[table] ?? const <String>{};
      for (final MapEntry(key: column, value: type)
          in (await columnsOf(table)).entries) {
        if (column == 'id' || column == 'device_id') continue;
        final looksLikeALink =
            column.endsWith('_id') || column.endsWith('_key');
        if (!looksLikeALink || !type.contains('INT')) continue;
        if (table == 'audit_log' && column == SyncSpec.auditEntityColumn) {
          continue;
        }
        if (!declared.contains(column) && !not.contains(column)) {
          missing.add('$table.$column');
        }
      }
    }
    expect(missing, isEmpty,
        reason: 'declare each in SyncSpec.references or .notReferences');
  });

  test('every foreign key the database itself knows is a declared reference '
      'to the same table', () async {
    final wrong = <String>[];
    for (final table in SyncSchema.tables) {
      final declared = SyncSpec.referencesOf(table);
      final not = SyncSpec.notReferences[table] ?? const <String>{};
      for (final key
          in await db.rawQuery('PRAGMA foreign_key_list("$table")')) {
        final column = key['from']! as String;
        final parent = key['table']! as String;
        // A link by a value both devices share (a currency code, a level
        // number) travels as it is.
        if (key['to'] != 'id' || not.contains(column)) continue;
        if (declared[column] != parent) {
          wrong.add('$table.$column → $parent (declared: ${declared[column]})');
        }
      }
    }
    expect(wrong, isEmpty);
  });

  test('a link the database does not know as one, into a table whose ids '
      'SQLite hands out again, is kept honest by the schema itself '
      '(SyncSchema.softLinks)', () async {
    Future<bool> idsComeBack(String table) async {
      final sql = (await db.rawQuery(
        "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = ?",
        [table],
      ))
          .single['sql']! as String;
      return !sql.toUpperCase().contains('AUTOINCREMENT');
    }

    String name(String table, String column, String parent, String? type) =>
        '$table.$column → $parent${type == null ? '' : ' ($type)'}';

    final wanted = <String>{};
    for (final table in SyncSchema.tables) {
      final real = {
        for (final key
            in await db.rawQuery('PRAGMA foreign_key_list("$table")'))
          key['from'],
      };
      final columns = await columnsOf(table);
      final declared = <(String, String, String?)>[
        for (final MapEntry(key: column, value: parent)
            in SyncSpec.referencesOf(table).entries)
          (column, parent, null),
        if (table == 'audit_log')
          for (final MapEntry(key: type, value: parent)
              in SyncSpec.auditEntityTables.entries)
            (SyncSpec.auditEntityColumn, parent, type),
      ];
      for (final (column, parent, type) in declared) {
        if (!columns.containsKey(column) || real.contains(column)) continue;
        if (SyncSpec.sharedIdTables.contains(parent)) continue;
        if (!await idsComeBack(parent)) continue;
        wanted.add(name(table, column, parent, type));
      }
    }
    expect(
      {
        for (final link in SyncSchema.softLinks)
          name(link.table, link.column, link.parent, link.whenValue),
      },
      wanted,
      reason: 'a link without REFERENCES into a table without '
          'AUTOINCREMENT must be listed in SyncSchema.softLinks',
    );

    // The database has the triggers and the indexes that do the keeping.
    final made = {
      for (final row in await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE name LIKE 'trg_soft_links_%'",
      ))
        row['name'],
    };
    expect(made, {
      for (final link in SyncSchema.softLinks)
        SyncSchema.softLinkTriggerName(link.parent, 'ad'),
      for (final table in SyncSchema.softLinkWrittenLate)
        SyncSchema.softLinkTriggerName(table, 'ai'),
    });
    for (final link in SyncSchema.softLinks) {
      final plan = await db.rawQuery(
        'EXPLAIN QUERY PLAN UPDATE "${link.table}" SET "${link.column}" = NULL '
        'WHERE "${link.column}" = 5${link.whenSql('')}',
      );
      expect('$plan', matches(RegExp('USING (COVERING )?INDEX')),
          reason: '${link.table}.${link.column}: a deleted ${link.parent} '
              'row must not read the whole table');
    }
  });

  test('what is declared exists: the column, and a synced parent table '
      'with a uuid', () async {
    final wrong = <String>[];
    final columns = <String, Map<String, String>>{};
    for (final table in SyncSchema.tables) {
      columns[table] = await columnsOf(table);
    }
    void check(String table, String column, String parent) {
      // The columns every table has are checked where the table has them.
      final specific = SyncSpec.references[table]?.containsKey(column) ?? false;
      if (specific && !columns[table]!.containsKey(column)) {
        wrong.add('$table.$column does not exist');
      }
      if (!SyncSchema.tableNo.containsKey(parent)) {
        wrong.add('$table.$column → $parent, which is not synced');
      }
    }

    for (final table in SyncSchema.tables) {
      SyncSpec.referencesOf(table)
          .forEach((column, parent) => check(table, column, parent));
      for (final column in SyncSpec.notReferences[table] ?? const <String>{}) {
        if (!columns[table]!.containsKey(column)) {
          wrong.add('$table.$column (notReferences) does not exist');
        }
      }
      for (final column in SyncSpec.zeroIsNone[table] ?? const <String>{}) {
        if (!SyncSpec.referencesOf(table).containsKey(column)) {
          wrong.add('$table.$column (zeroIsNone) is not a reference');
        }
      }
      final natural = SyncSpec.naturalKeys[table];
      if (natural != null) {
        for (final column in natural) {
          if (!columns[table]!.containsKey(column)) {
            wrong.add('$table.$column (naturalKeys) does not exist');
          }
        }
      }
    }
    for (final table in SyncSpec.references.keys) {
      if (!SyncSchema.tableNo.containsKey(table)) {
        wrong.add('$table has references but is not synced');
      }
    }
    for (final parent in SyncSpec.auditEntityTables.values) {
      if (!SyncSchema.tableNo.containsKey(parent)) {
        wrong.add('audit entity table $parent is not synced');
      }
    }
    expect(wrong, isEmpty);
  });
}
