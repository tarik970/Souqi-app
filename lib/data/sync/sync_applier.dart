import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../db/sync_schema.dart';
import 'sync_reader.dart';
import 'sync_spec.dart';
import 'sync_store.dart';

/// What applying one batch did.
class ApplyResult {
  const ApplyResult({
    required this.accepted,
    this.cursor = 0,
    this.changed = 0,
    this.waiting = 0,
    this.tables = const {},
  });

  /// False: the batch did not continue from this device's position (an old
  /// answer that arrived twice, or out of order). Nothing was written.
  final bool accepted;

  /// This device's position after the batch.
  final int cursor;

  /// Rows inserted, changed or deleted.
  final int changed;

  /// Rows that could not be applied yet and wait for a row that has not
  /// arrived (`SyncStore.pendingPrefix`).
  final int waiting;

  /// The tables a row of which was inserted, changed or deleted.
  final Set<String> tables;
}

/// WRITES THE HUB'S ROWS INTO THIS DEVICE'S DATABASE (the client's side of a
/// pull).
///
/// ONE BATCH, ONE TRANSACTION — the rows, the rows that had been waiting,
/// and this device's position in the Hub's log. Whatever interrupts it
/// (the app is killed, the battery dies), either all of it happened or none
/// of it, and the next pull asks from the right place. Applying the same
/// batch twice changes nothing: the second one does not continue from the
/// position the first one left, and a row that already is what the batch
/// says is not written at all.
///
/// THE SYNC TRIGGERS STAND STILL MEANWHILE (`local_state.paused`, set and
/// cleared INSIDE the transaction — so a sale saved by the cashier a moment
/// before or after is logged as usual, and a failure puts the switch back):
/// a row of the Hub's is not a change made here. It keeps the Hub's uuid,
/// version, author and stamps.
///
/// IDS. A link arrives as the uuid of the row it points at
/// ([WireRow.parents]) and is turned into this database's own id. A row
/// whose parent is not here yet WAITS (it is kept in `sync_state` and tried
/// again after every later batch); the reader sends rows in an order in
/// which that resolves.
///
/// THE DATABASE'S OWN RULES STILL BIND (a closed shift is never edited, a
/// ledger entry never changed…): the Hub obeyed the same rules, so its rows
/// pass — and a row that does not pass is a bug to be seen, not written
/// around.
class SyncApplier {
  SyncApplier(this._db);

  static String _key(WireRow row) => '${row.table}:${row.uuidHex}';

  final Database _db;

  final Map<String, _Table> _tables = {};

  Future<ApplyResult> apply(SyncBatch batch) => _db.transaction((txn) async {
        final store = SyncStore(txn);
        final cursor = await store.readInt(SyncStore.cursor);
        if (batch.from != cursor) {
          return ApplyResult(accepted: false, cursor: cursor);
        }
        await txn.rawUpdate('UPDATE local_state SET paused = 1 WHERE id = 1');
        final run = _Run(txn, _tables);
        // The rows that wait, by table and uuid: a row that arrives
        // again takes the place of its older self.
        final waiting = <String, WireRow>{};
        for (final json in await store.pending()) {
          final row = WireRow.fromJson(json);
          waiting[_key(row)] = row;
        }
        final why = <String, String>{};
        final hadWaiting = waiting.length;
        // In the order of the Hub's log; a row that cannot be written yet
        // waits behind the others.
        for (final row in batch.rows) {
          waiting.remove(_key(row));
          // A row that is gone on the Hub: whatever waits FOR it here must
          // not wait for ever (the Hub wrote no line for what went along
          // with it, or lost its link to it).
          if (row.deleted) await run.parentGone(row, waiting);
          final refused = await run.apply(row);
          if (refused != null) {
            waiting[_key(row)] = row;
            why[_key(row)] = refused;
          }
        }
        // Those that waited: again and again while any of them gets in.
        Future<void> retry() async {
          var progress = waiting.isNotEmpty;
          while (progress) {
            progress = false;
            for (final MapEntry(:key, value: row)
                in List.of(waiting.entries)) {
              // Let in meanwhile, or dropped with the row it waited for.
              if (!waiting.containsKey(key)) continue;
              final refused = await run.apply(row);
              if (refused == null) {
                waiting.remove(key);
                progress = true;
              } else {
                why[key] = refused;
              }
            }
          }
        }

        await retry();
        // ROWS THAT WAIT FOR EACH OTHER (a user who changed their own
        // record; two users, each written by the other): none of them can
        // ever be first. One is let in WITHOUT the link it cannot have yet,
        // stays on the waiting list, and gets the link when the row it
        // points at is in — usually a moment later, in this transaction.
        final opened = <String>{};
        while (waiting.isNotEmpty) {
          final key = await run.oneOfACircle(waiting, opened);
          if (key == null) break;
          opened.add(key);
          final refused = await run.apply(waiting[key]!, defer: true);
          if (refused == null) {
            waiting.remove(key);
          } else {
            why[key] = refused;
          }
          await retry();
        }
        if (hadWaiting > 0 || waiting.isNotEmpty) {
          await store.replacePending([
            for (final MapEntry(:key, value: row) in waiting.entries)
              // With the reason, for whoever has to look at a stuck sync.
              {...row.toJson(), 'why': ?why[key]},
          ]);
        }
        await store.write(SyncStore.cursor, batch.upTo);
        await txn.rawUpdate('UPDATE local_state SET paused = 0 WHERE id = 1');
        return ApplyResult(
          accepted: true,
          cursor: batch.upTo,
          changed: run.changed,
          waiting: waiting.length,
          tables: run.touched,
        );
      });
}

/// The columns of one table of THIS database.
class _Table {
  _Table(this.name, this.columns, this.notNull, this.cascade, this.references);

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

  static Future<_Table> of(DatabaseExecutor db, String name) async {
    final info = await db.rawQuery('PRAGMA table_info("$name")');
    final keys = await db.rawQuery('PRAGMA foreign_key_list("$name")');
    return _Table(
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
}

class _Run {
  _Run(this._txn, this._tables);

  final Transaction _txn;
  final Map<String, _Table> _tables;

  /// uuid → this database's id, for the rows looked up in this batch.
  final Map<String, int?> _ids = {};
  int changed = 0;
  final Set<String> touched = {};

  Future<int?> _idOf(String table, String uuidHex) async {
    final key = '$table:$uuidHex';
    final known = _ids[key];
    if (known != null) return known;
    final rows = await _txn.rawQuery(
      'SELECT id FROM "$table" WHERE uuid = ? LIMIT 1',
      [SyncSchema.uuidFromText(uuidHex)],
    );
    if (rows.isEmpty) return null;
    return _ids[key] = rows.first['id']! as int;
  }

  Future<_Table> _table(String name) async =>
      _tables[name] ??= await _Table.of(_txn, name);

  /// The table [column] of [row] points into; null = it is not a link
  /// this version knows.
  static String? _parentTable(_Table table, WireRow row, String column) =>
      column == SyncSpec.auditEntityColumn && table.name == 'audit_log'
          ? SyncSpec.auditEntityTables[row.values['entity_type']]
          : table.references[column];

  /// The rows [row] points at that are not in this database: (column, the
  /// waiting-list key of that row).
  Future<List<(String, String)>> _missing(WireRow row) async {
    if (row.deleted || !SyncSchema.tableNo.containsKey(row.table)) {
      return const [];
    }
    final table = await _table(row.table);
    final missing = <(String, String)>[];
    for (final MapEntry(key: column, value: uuid) in row.parents.entries) {
      if (uuid == null || !table.columns.contains(column)) continue;
      final parent = _parentTable(table, row, column);
      if (parent == null) continue;
      if (await _idOf(parent, uuid) == null) {
        missing.add((column, '$parent:$uuid'));
      }
    }
    return missing;
  }

  /// A row of [waiting] that is part of a circle of rows waiting for each
  /// other (or for itself) and was not [opened] yet; null = there is none.
  Future<String?> oneOfACircle(
    Map<String, WireRow> waiting,
    Set<String> opened,
  ) async {
    final needs = <String, List<String>>{};
    for (final MapEntry(:key, value: row) in waiting.entries) {
      final missing = await _missing(row);
      if (missing.isNotEmpty) needs[key] = [for (final m in missing) m.$2];
    }
    // What is left when every row that waits for something that is not
    // even here has been taken away, again and again: rows that wait for
    // each other only.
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
      // Follow the links until a row comes up again: that one is ON the
      // circle (the start may only hang on to it).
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

  /// [gone] was deleted on the Hub. A waiting row that points at it: goes
  /// too where the link is its life (a line of an invoice — the Hub wrote
  /// no line of its own for that), and otherwise loses the link, as it did
  /// on the Hub.
  Future<void> parentGone(WireRow gone, Map<String, WireRow> waiting) async {
    final goneKey = '${gone.table}:${gone.uuidHex}';
    for (final MapEntry(:key, value: row) in List.of(waiting.entries)) {
      if (row.deleted || !waiting.containsKey(key)) continue;
      if (!row.parents.containsValue(gone.uuidHex)) continue;
      if (!SyncSchema.tableNo.containsKey(row.table)) continue;
      final table = await _table(row.table);
      final cleared = <String>{};
      var dropped = false;
      for (final MapEntry(key: column, value: uuid) in row.parents.entries) {
        if (uuid != gone.uuidHex) continue;
        final parent = _parentTable(table, row, column);
        if (parent == null || '$parent:$uuid' != goneKey) continue;
        if (table.cascade.contains(column) || !table.canBeEmpty(column)) {
          dropped = true;
        } else {
          cleared.add(column);
        }
      }
      if (dropped) {
        waiting.remove(key);
        // …and whatever waited for THAT row.
        await parentGone(row, waiting);
      } else if (cleared.isNotEmpty) {
        waiting[key] = WireRow(
          table: row.table,
          uuid: row.uuid,
          seq: row.seq,
          values: row.values,
          parents: {
            for (final MapEntry(key: column, value: uuid)
                in row.parents.entries)
              column: cleared.contains(column) ? null : uuid,
          },
        );
      }
    }
  }

  /// Null = the row is in (or needed nothing); otherwise why it must
  /// wait. [defer]: a link to a row that is not here is left empty where
  /// the column allows it — the row is written and STILL waits, for the
  /// link.
  Future<String?> apply(WireRow row, {bool defer = false}) async {
    if (!SyncSchema.tableNo.containsKey(row.table)) return null;
    final table = await _table(row.table);
    try {
      return row.deleted
          ? await _delete(table, row)
          : await _upsert(table, row, defer: defer);
    } on DatabaseException catch (error) {
      // A rule of this database refused it as things are now (a parent
      // that is still referenced, a unique value another row still holds):
      // tried again when the rows after it are in.
      final text = '$error'.split('\n').first;
      return text.length > 200 ? text.substring(0, 200) : text;
    }
  }

  Future<String?> _delete(_Table table, WireRow row) async {
    final n = await _txn.rawDelete(
      'DELETE FROM "${table.name}" WHERE uuid = ?',
      [row.uuid],
    );
    if (n > 0) {
      changed += n;
      touched.add(table.name);
      // Rows that went along (ON DELETE CASCADE) may be in the id cache.
      _ids.clear();
    }
    return null;
  }

  Future<String?> _upsert(
    _Table table,
    WireRow row, {
    bool defer = false,
  }) async {
    // Why the row still waits although it was written ([defer]).
    String? deferred;
    final incoming = <String, Object?>{};
    for (final MapEntry(key: column, :value) in row.values.entries) {
      if (table.columns.contains(column)) incoming[column] = value;
    }
    for (final MapEntry(key: column, value: parentUuid)
        in row.parents.entries) {
      if (!table.columns.contains(column)) continue;
      final zeroIsNone =
          SyncSpec.zeroIsNone[table.name]?.contains(column) ?? false;
      if (parentUuid == null) {
        incoming[column] = zeroIsNone ? 0 : null;
        continue;
      }
      final parent = _parentTable(table, row, column);
      if (parent == null) {
        incoming[column] = null;
        continue;
      }
      final id = await _idOf(parent, parentUuid);
      if (id == null) {
        final reason = 'no $parent $parentUuid for $column';
        if (!defer || !table.canBeEmpty(column)) return reason;
        deferred = reason;
        incoming[column] = zeroIsNone ? 0 : null;
        continue;
      }
      incoming[column] = id;
    }

    var local = await _txn.rawQuery(
      'SELECT rowid AS "@rowid", * FROM "${table.name}" WHERE uuid = ? LIMIT 1',
      [row.uuid],
    );
    if (local.isEmpty) {
      // A table whose row IS its key: the row this device already has
      // under that key is the same row.
      final key = SyncSpec.naturalKeys[table.name];
      if (key != null && key.every(incoming.containsKey)) {
        local = await _txn.rawQuery(
          'SELECT rowid AS "@rowid", * FROM "${table.name}" WHERE '
          '${key.map((c) => '"$c" = ?').join(' AND ')} LIMIT 1',
          [for (final c in key) incoming[c]],
        );
      }
    }
    if (local.isEmpty) {
      await _write(
        table,
        row,
        () => _txn.insert(table.name, {...incoming, 'uuid': row.uuid}),
      );
      changed++;
      touched.add(table.name);
      return deferred;
    }
    final current = local.first;
    final diff = <String, Object?>{
      for (final MapEntry(key: column, :value) in incoming.entries)
        if (!_same(current[column], value)) column: value,
      if (!_same(current['uuid'], row.uuid)) 'uuid': row.uuid,
    };
    if (diff.isEmpty) return deferred;
    await _write(
      table,
      row,
      () => _txn.update(
        table.name,
        diff,
        where: 'rowid = ?',
        whereArgs: [current['@rowid']],
      ),
    );
    changed++;
    touched.add(table.name);
    return deferred;
  }

  /// Runs [write]; when ONE value that must be unique is still held by
  /// another row — which the Hub has changed since, or this row could not
  /// have it — that row lets go of it (NULL; its own newest state is on its
  /// way) and the write is tried once more.
  Future<void> _write(
    _Table table,
    WireRow row,
    Future<int> Function() write,
  ) async {
    try {
      await write();
    } on DatabaseException catch (error) {
      final column = _uniqueColumn(table.name, '$error');
      if (column == null) rethrow;
      final value = column == 'uuid' ? null : _valueOf(row, column);
      if (value == null) rethrow;
      final freed = await _txn.rawUpdate(
        'UPDATE "${table.name}" SET "$column" = NULL '
        'WHERE "$column" = ? AND uuid IS NOT ?',
        [value, row.uuid],
      );
      if (freed == 0) rethrow;
      await write();
    }
  }

  Object? _valueOf(WireRow row, String column) => row.values[column];

  /// "UNIQUE constraint failed: products.barcode" → `barcode`; null for
  /// anything else (several columns, another table, another error).
  static String? _uniqueColumn(String table, String message) {
    // Each column is written "table.column"; what follows the list differs
    // between SQLite builds (" (code 2067 …)" on Android, ", constraint
    // failed (code 2067)" on the desktop library the tests run on).
    final match = RegExp(
      r'UNIQUE constraint failed: (\w+\.\w+(?:, \w+\.\w+)*)',
    ).firstMatch(message);
    if (match == null) return null;
    final columns = match.group(1)!.split(', ');
    if (columns.length != 1) return null;
    final parts = columns.single.split('.');
    if (parts.first != table) return null;
    return parts.last;
  }

  static bool _same(Object? a, Object? b) {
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
