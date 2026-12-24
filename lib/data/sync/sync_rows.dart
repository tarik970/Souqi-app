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

/// ROWS THAT WAIT FOR EACH OTHER (a user who changed their own record; two
/// users, each written by the other): none of them can ever be first.
/// [needs]: the waiting rows that miss something and what each one misses
/// ("table:uuid", both). Returns a row that is part of such a circle and was
/// not [opened] yet — it is let in without the link it cannot have, and gets
/// the link once the row it points at is in —, or null when there is none.
String? rowOfACircle(Map<String, List<String>> needs, Set<String> opened) {
  // What is left when every row that waits for something that is not even
  // here has been taken away, again and again: rows that wait for each other
  // only.
  var changed = true;
  while (changed) {
    changed = false;
    for (final key in needs.keys.toList()) {
      if (needs[key]!.any((parent) => !needs.containsKey(parent))) {
        needs.remove(key);
        changed = true;
      }
    }
  }
  for (final start in needs.keys) {
    // Follow the links until a row comes up again: that one is ON the circle
    // (the start may only hang on to it).
    final seen = <String>{};
    var at = start;
    while (seen.add(at)) {
      at = needs[at]!.first;
    }
    // Once round the circle: the first of its rows not tried yet.
    final first = at;
    do {
      if (!opened.contains(at)) return at;
      at = needs[at]!.first;
    } while (at != first);
  }
  return null;
}
