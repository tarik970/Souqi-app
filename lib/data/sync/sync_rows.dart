import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import 'sync_spec.dart';

/// The columns of one table of THIS database, as whoever writes another
/// device's rows into it needs them (`SyncApplier` on a client,
/// `SyncReceiver` on the Hub).
class SyncTable {
  SyncTable(
    this.name,
    this.columns,
    this.notNull,
    this.cascade,
    this.references,
  );

  final String name;
  final Set<String> columns;

  /// The columns that must have a value.
  final Set<String> notNull;

  /// The link columns whose row goes when the row they point at goes
  /// (ON DELETE CASCADE).
  final Set<String> cascade;
  final Map<String, String> references;

  /// Whether a row can be written without [column] for a while.
  bool canBeEmpty(String column) =>
      !notNull.contains(column) ||
      (SyncSpec.zeroIsNone[name]?.contains(column) ?? false);

  /// The table [column] of a row with these [values] points into; null =
  /// it is not a link this version knows.
  String? parentOf(String column, Map<String, Object?> values) =>
      column == SyncSpec.auditEntityColumn && name == 'audit_log'
          ? SyncSpec.auditEntityTables[values['entity_type']]
          : references[column];

  static Future<SyncTable> of(DatabaseExecutor db, String name) async {
    final info = await db.rawQuery('PRAGMA table_info("$name")');
    final keys = await db.rawQuery('PRAGMA foreign_key_list("$name")');
    return SyncTable(
      name,
      {for (final row in info) row['name']! as String},
      {
        for (final row in info)
          if (row['notnull'] == 1) row['name']! as String,
      },
      {
        for (final row in keys)
          if ('${row['on_delete']}'.toUpperCase() == 'CASCADE')
            row['from']! as String,
      },
      SyncSpec.referencesOf(name),
    );
  }

  /// "UNIQUE constraint failed: products.barcode" → `barcode`; null for
  /// anything else (several columns, another table, another error).
  static String? uniqueColumn(String table, String message) {
    // Each column is written "table.column"; what follows the list differs
    // between SQLite builds (" (code 2067 …)" on Android, ", constraint
    // failed (code 2067)" on the desktop library the tests run on).
    final match = RegExp(
      r'UNIQUE constraint failed: (\w+\.\w+(?:, \w+\.\w+)*)',
    ).firstMatch(message);
    if (match == null) {
      // One barcode, one thing to sell, across products and packages: a
      // trigger says it, not an index (migration_v7).
      if (message.contains('barcode belongs to') &&
          (table == 'products' || table == 'product_packages')) {
        return 'barcode';
      }
      return null;
    }
    final columns = match.group(1)!.split(', ');
    if (columns.length != 1) return null;
    final parts = columns.single.split('.');
    if (parts.first != table) return null;
    return parts.last;
  }

  /// Whether two column values are the same value.
  static bool same(Object? a, Object? b) {
    if (a is Uint8List && b is Uint8List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (a[i] != b[i]) return false;
      }
      return true;
    }
    if (a is num && b is num) return a == b;
    return a == b;
  }
}
