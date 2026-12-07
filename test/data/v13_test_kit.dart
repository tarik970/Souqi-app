import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// EVERY COLUMN SCHEMA VERSION 13 ADDED, by table — written out, not read
/// from the database, so a column that appears (or goes) by accident fails
/// a test. A table that already had a `created_at` or an `updated_at` of
/// its own kept it: it is not in its list.
const Map<String, List<String>> v13AddedColumns = {
  'archive_runs': [
    'uuid',
    'device_id',
    'row_version',
    'updated_at',
    'created_by_user_id',
    'updated_by_user_id',
  ],
  'archived_days': _all,
  'audit_log': [
    'uuid',
    'device_id',
    'row_version',
    'updated_at',
    'created_by_user_id',
    'updated_by_user_id',
  ],
  'cost_changes': ['created_by_user_id'],
  'counters': ['block_end'],
  'currencies': _all,
  'customer_accounts': [
    'uuid',
    'device_id',
    'row_version',
    'updated_at',
    'created_by_user_id',
    'updated_by_user_id',
  ],
  'customer_prices': [
    'uuid',
    'device_id',
    'row_version',
    'created_at',
    'created_by_user_id',
    'updated_by_user_id',
  ],
  'customers': [
    'uuid',
    'device_id',
    'row_version',
    'updated_at',
    'created_by_user_id',
    'updated_by_user_id',
  ],
  'debt_transactions': [
    'cashier_name',
    'shift_id',
    'series_prefix',
    'series_no',
    'uuid',
    'device_id',
    'row_version',
    'updated_at',
    'created_by_user_id',
    'updated_by_user_id',
  ],
  'expense_categories': [
    'uuid',
    'device_id',
    'row_version',
    'updated_at',
    'created_by_user_id',
    'updated_by_user_id',
  ],
  'expenses': [
    'shift_id',
    'uuid',
    'device_id',
    'row_version',
    'created_by_user_id',
    'updated_by_user_id',
  ],
  'invoice_items': _all,
  'invoice_return_items': _all,
  'invoice_returns': [
    'cashier_name',
    'shift_id',
    'series_prefix',
    'series_no',
    'uuid',
    'device_id',
    'row_version',
    'updated_at',
    'created_by_user_id',
    'updated_by_user_id',
  ],
  'invoices': [
    'cashier_name',
    'voided_by_user_id',
    'shift_id',
    'void_shift_id',
    'series_prefix',
    'series_no',
    'uuid',
    'device_id',
    'row_version',
    'updated_at',
    'created_by_user_id',
    'updated_by_user_id',
  ],
  'package_level_prices': _all,
  'price_changes': ['created_by_user_id'],
  'price_levels': _all,
  'product_level_prices': _all,
  'product_packages': [
    'uuid',
    'device_id',
    'row_version',
    'updated_at',
    'created_by_user_id',
    'updated_by_user_id',
  ],
  'products': [
    'uuid',
    'device_id',
    'row_version',
    'created_by_user_id',
    'updated_by_user_id',
  ],
  'recurring_expenses': [
    'uuid',
    'device_id',
    'row_version',
    'updated_at',
    'created_by_user_id',
    'updated_by_user_id',
  ],
  'settings': [
    'uuid',
    'device_id',
    'row_version',
    'created_at',
    'created_by_user_id',
    'updated_by_user_id',
  ],
  'units': _all,
  'voucher_batches': [
    'uuid',
    'device_id',
    'row_version',
    'updated_at',
    'created_by_user_id',
    'updated_by_user_id',
  ],
  'voucher_codes': [
    'reserved_device_id',
    'uuid',
    'device_id',
    'row_version',
    'updated_at',
    'created_by_user_id',
    'updated_by_user_id',
  ],
};

const List<String> _all = [
  'uuid',
  'device_id',
  'row_version',
  'created_at',
  'updated_at',
  'created_by_user_id',
  'updated_by_user_id',
];

/// The tables version 13 made.
const Set<String> v13NewTables = {
  'local_state',
  'change_log',
  'deleted_rows',
  'roles',
  'users',
  'user_pin_guards',
  'shifts',
  'shift_cash',
  'cash_movements',
};

/// [row] of [table] as it was before version 13: without the columns that
/// version added.
Map<String, Object?> pre13(String table, Map<String, Object?> row) {
  final added = v13AddedColumns[table] ?? const <String>[];
  return {
    for (final MapEntry(:key, :value) in row.entries)
      if (!added.contains(key)) key: value,
  };
}

List<Map<String, Object?>> pre13Rows(
  String table,
  List<Map<String, Object?>> rows,
) =>
    [for (final row in rows) pre13(table, row)];

/// The tables version 14 made (the first three are local to a device;
/// `devices` is the one new synchronisable table).
const Set<String> v14NewTables = {
  'devices',
  'sync_state',
  'sync_peers',
  'local_setting_keys',
};

/// WHAT VERSIONS 13 AND 14 GAVE A ROW THAT WAS THERE BEFORE THEM, as the
/// app of today leaves it: a uuid of its own — 16 bytes, stored as a blob
/// (version 14 made the ids of version 13 anew) —, the NUMBER of the device
/// ([deviceId], as text: '0' in every shop that never paired), version 1 —
/// and nothing else (no author, no shift, no prefix). Returns the row
/// without those columns ([pre13]).
Map<String, Object?> expectV13Stamp(
  String table,
  Map<String, Object?> row, {
  String deviceId = '0',
}) {
  final reason = '$table ${row['id'] ?? row['key'] ?? row['code'] ?? ''}';
  final added = v13AddedColumns[table]!;
  if (added.contains('uuid')) {
    expect(SyncSchema.isUuid(row['uuid']), isTrue, reason: reason);
    expect(row['row_version'], 1, reason: reason);
    expect(row['device_id'], deviceId, reason: reason);
    expect(row['created_at'], isNotNull, reason: reason);
    expect(row['updated_at'], isNotNull, reason: reason);
    expect(row['updated_by_user_id'], isNull, reason: reason);
  }
  for (final column in const [
    'created_by_user_id',
    'cashier_name',
    'voided_by_user_id',
    'shift_id',
    'void_shift_id',
    'series_prefix',
    'reserved_device_id',
    'block_end',
  ]) {
    if (added.contains(column)) {
      expect(row[column], isNull, reason: '$reason.$column');
    }
  }
  return pre13(table, row);
}

/// A database exactly as schema [version] left it (no later migration).
Future<Database> openAtVersion(String path, int version) =>
    databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: version,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, _) async {
          for (final m in AppDatabase.migrations) {
            if (m.version <= version) await m.apply(db);
          }
        },
      ),
    );

/// How the rows of a table are read in a stable order: by rowid — or by
/// its key, for a table that has no rowid (schema 14 keeps the tombstones
/// and two small local tables WITHOUT ROWID). [createSql] is the table's
/// text in `sqlite_master`.
String rowOrderOf(Object? createSql) =>
    '$createSql'.toUpperCase().contains('WITHOUT ROWID') ? '1' : 'rowid';

/// Every row of every table of [db], by table.
Future<Map<String, List<Map<String, Object?>>>> dumpDatabase(
  Database db,
) async {
  final tables = await db.rawQuery(
    "SELECT name, sql FROM sqlite_master WHERE type = 'table' "
    "AND name NOT LIKE 'sqlite_%' AND name != 'android_metadata' "
    'ORDER BY name',
  );
  return {
    for (final table in tables)
      table['name']! as String: [
        for (final row in await db.rawQuery(
          'SELECT * FROM "${table['name']}" '
          'ORDER BY ${rowOrderOf(table['sql'])}',
        ))
          Map<String, Object?>.of(row),
      ],
  };
}

/// Takes out of a [dumpDatabase] of a database of TODAY what schema 14
/// leaves among the local `counters` for the housekeeping (app 1.4.1: "this
/// file is worth a VACUUM once it is open", `MigrationV14.vacuumCounter`) —
/// a note of the app's own, not a row the shop had: a test that says "every
/// table has the rows it had before the upgrade" compares without it.
/// test/data/schema14_vacuum_test.dart is about the note itself.
void dropSchema14Notes(Map<String, List<Map<String, Object?>>> dump) =>
    dump['counters']
        ?.removeWhere((row) => '${row['name']}'.startsWith('schema14_'));

/// name → sql of every table, index and trigger of [database].
Future<Map<String, String?>> schemaOf(Database database) async => {
      for (final row in await database.rawQuery(
        'SELECT name, sql FROM sqlite_master '
        "WHERE name NOT LIKE 'sqlite_%' AND name != 'android_metadata'",
      ))
        row['name']! as String: row['sql'] as String?,
    };

/// A CREATE TABLE text of version 13 without what `ALTER TABLE … ADD
/// COLUMN` appended for [table] — the text the table had in version 12.
/// Fails when a column of [v13AddedColumns] is not in the text.
String tableSqlBefore13(String table, String sql) {
  var text = sql;
  for (final column in v13AddedColumns[table] ?? const <String>[]) {
    final pattern = RegExp(', $column (TEXT|INTEGER)(?=[,\\n)]|\$)');
    expect(pattern.hasMatch(text), isTrue, reason: '$table.$column in\n$sql');
    text = text.replaceFirst(pattern, '');
  }
  return text;
}

/// [sql] of the schema object [name] as version 12 had it: a table's text
/// without the columns version 13 appended, anything else as it is.
Object? sqlBefore13(Object? name, Object? sql) =>
    sql is String && v13AddedColumns.containsKey(name)
        ? tableSqlBefore13(name! as String, sql)
        : sql;
