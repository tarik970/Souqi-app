import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../domain/models/voucher.dart' show AuditAction;
import '../db/sync_schema.dart';
import '../repositories/audit_repository.dart';
import 'archive_mirror.dart';
import 'product_revival.dart';
import 'stock_keeper.dart';
import 'sync_reader.dart';
import 'sync_rows.dart';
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

  final Map<String, SyncTable> _tables = {};
  final Map<String, List<String>> _merge = {};

  Future<ApplyResult> apply(SyncBatch batch) => _db.transaction((txn) async {
        final store = SyncStore(txn);
        final cursor = await store.readInt(SyncStore.cursor);
        if (batch.from != cursor) {
          return ApplyResult(accepted: false, cursor: cursor);
        }
        await txn.rawUpdate('UPDATE local_state SET paused = 1 WHERE id = 1');
        final run = _Run(txn, _tables, _merge);
        // The rows that wait, by table and uuid: a row that arrives
        // again takes the place of its older self.
        final waiting = <String, WireRow>{};
        for (final json in await store.pending()) {
          final row = WireRow.fromJson(json);
          waiting[_key(row)] = row;
        }
        final why = <String, String>{};
        final hadWaiting = waiting.length;
        final waited = List.of(waiting.values);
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
        // Whether this device now has everything the main device has: what
        // an archived year may remove here is only known then.
        await ArchiveMirror.pulled(txn, batch);
        // What a product costs on average, by the rows there are now.
        await StockKeeper.costs(txn, [...batch.rows, ...waited]);
        await txn.rawUpdate('UPDATE local_state SET paused = 0 WHERE id = 1');
        // With the triggers on again: these lines are this device's own
        // and go up to the Hub like everything it writes.
        await run.writeNotes();
        return ApplyResult(
          accepted: true,
          cursor: batch.upTo,
          changed: run.changed,
          waiting: waiting.length,
          tables: run.touched,
        );
      });
}

class _Run {
  _Run(this._txn, this._tables, this._merge);

  final Transaction _txn;
  final Map<String, SyncTable> _tables;
  final Map<String, List<String>> _merge;

  /// What the audit log must say once the batch is in: (action, table,
  /// the row's uuid, the facts).
  final List<(AuditAction, String, Uint8List, Map<String, Object?>)> _notes =
      [];

  /// WHAT THIS DEVICE HAS CHANGED ABOUT A ROW AND NOT SENT YET (app 1.4b;
  /// nothing on a device that sends nothing): the columns — a bit each,
  /// `WireRow.allColumns` for a row made here —, and whether the newest
  /// line says the row was deleted here.
  ///
  /// `exact`: every line is a change that says which columns it was — so a
  /// column can be struck from what is unsent ([_giveWay]).
  Future<({int cols, bool deleted, bool exact})> _unsent(
    String table,
    Object? uuid,
  ) async {
    if (uuid == null) return (cols: 0, deleted: false, exact: false);
    final lines = await _txn.rawQuery(
      'SELECT op, cols FROM change_log WHERE tbl = ? AND row_uuid = ? '
      'ORDER BY seq',
      [SyncSchema.tableNo[table], uuid],
    );
    var cols = 0;
    var exact = lines.isNotEmpty;
    for (final line in lines) {
      final mask = line['cols'] as int?;
      if (line['op'] == SyncSchema.opUpdate && mask != null) {
        cols |= mask;
      } else {
        cols |= WireRow.allColumns;
        exact = false;
      }
    }
    return (
      cols: cols,
      deleted: lines.isNotEmpty && lines.last['op'] == SyncSchema.opDelete,
      exact: exact,
    );
  }

  /// This device's unsent change of the columns [mask] of a row LOST to a
  /// later change that came down: they are no longer among what it has to
  /// send about the row.
  Future<void> _giveWay(String table, Object? uuid, int mask) =>
      _txn.rawUpdate(
        'UPDATE change_log SET cols = cols & ? WHERE tbl = ? AND row_uuid = ? '
        'AND op = ${SyncSchema.opUpdate} AND cols IS NOT NULL',
        [~mask, SyncSchema.tableNo[table], uuid],
      );

  Future<void> writeNotes() async {
    if (_notes.isEmpty) return;
    final audit = AuditRepository(_txn);
    for (final (action, table, uuid, details) in _notes) {
      final rows = await _txn.rawQuery(
        'SELECT * FROM "$table" WHERE uuid = ? LIMIT 1',
        [uuid],
      );
      final name = rows.isEmpty ? null : rows.first['name'];
      await audit.log(
        action,
        entityType: 'sync',
        productId: table == 'products' && rows.isNotEmpty
            ? rows.first['id'] as int?
            : null,
        productName: table == 'products' && name is String ? name : null,
        details: {
          'table': table,
          // Which row, for the owner's review list on the main device.
          'row': SyncSchema.uuidText(uuid),
          'label': table != 'products' && name is String ? name : null,
          ...details,
        },
      );
    }
  }

  /// uuid → this database's id, for the rows looked up in this batch.
  final Map<String, int?> _ids = {};
  int changed = 0;
  final Set<String> touched = {};

  /// `sync_state`: the uuid of the Hub's reversal → the id of this device's own
  /// reversal of the same entry, which stands in for it ([_upsert]).
  static const String twinPrefix = 'twin:';

  Future<int?> _idOf(String table, String uuidHex) async {
    final key = '$table:$uuidHex';
    final known = _ids[key];
    if (known != null) return known;
    final rows = await _txn.rawQuery(
      'SELECT id FROM "$table" WHERE uuid = ? LIMIT 1',
      [SyncSchema.uuidFromText(uuidHex)],
    );
    if (rows.isEmpty) {
      if (table != 'debt_transactions') return null;
      // The reversal of this device's own that stands in for it.
      final twin = await SyncStore(_txn).read('$twinPrefix$uuidHex');
      return twin is int ? _ids[key] = twin : null;
    }
    return _ids[key] = rows.first['id']! as int;
  }

  Future<SyncTable> _table(String name) async =>
      _tables[name] ??= await SyncTable.of(_txn, name);

  /// The table [column] of [row] points into; null = it is not a link
  /// this version knows.
  static String? _parentTable(SyncTable table, WireRow row, String column) =>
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
    // AN ARCHIVED DAY OF A YEAR THIS DEVICE STILL HOLDS THE INVOICES OF is
    // put aside, not written: the day is counted from the invoices until
    // this device has removed them itself (`ArchiveMirror`, app 1.4.3).
    if (row.table == 'archived_days' && await ArchiveMirror.divert(_txn, row)) {
      return null;
    }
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

  Future<String?> _delete(SyncTable table, WireRow row) async {
    if (table.name == 'debt_transactions') {
      // A LEDGER ENTRY IS NEVER DELETED, on no device (a rule of the
      // database itself). The only such word the Hub ever sends is "your
      // second reversal of this entry does not stand" — and this device's
      // reversal stays where it is, standing in for the Hub's ([_upsert],
      // which also wrote the audit line). Nothing waits for what can
      // never happen.
      return null;
    }
    if (table.name == 'products') {
      // A product this device sold and has not sent the sale of yet goes
      // after the sale has gone up (app 1.4.3, `ProductRevival`).
      final wait = await ProductRevival.deleteMustWait(_txn, row.uuid);
      if (wait != null) return wait;
    }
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
    SyncTable table,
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
        // A LINE OF AN INVOICE THE MAIN DEVICE DELETED leaves no word of its
        // own (it went with its invoice). A card sold on it came here before
        // the invoice did — a cut connection — and lost the invoice when the
        // delete arrived ([parentGone]): it waits for no line either. A row
        // that names a line names its invoice, unless that is gone (app
        // 2.0.4, lease chaos seed 29135; the main device's own rule for this
        // is in `SyncReceiver`).
        if (parent == 'invoice_items' &&
            table.columns.contains('invoice_id') &&
            row.parents['invoice_id'] == null &&
            table.canBeEmpty(column)) {
          incoming[column] = null;
          continue;
        }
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
      // A table whose row IS its key — or that allows one row per key: the
      // row this device already has under that key is the same row.
      final key = SyncSpec.keyOf(table.name);
      if (key != null && key.every(incoming.containsKey)) {
        local = await _txn.rawQuery(
          'SELECT rowid AS "@rowid", * FROM "${table.name}" WHERE '
          '${key.map((c) => '"$c" = ?').join(' AND ')} LIMIT 1',
          [for (final c in key) incoming[c]],
        );
      }
    }
    if (local.isEmpty &&
        table.name == 'users' &&
        incoming['is_primary'] == 1) {
      // THE SHOP HAS ONE OWNER (app 1.4.3): two main devices at once (the
      // old one away, a counter promoted) may each have made the primary
      // owner when users were switched on. The main device's IS this
      // device's: the row here takes its uuid, and whatever points at it
      // here follows (the main device knows the other uuid as this one —
      // `SyncReceiver`). The database holds one primary owner, and never
      // demotes one.
      local = await _txn.rawQuery(
        'SELECT rowid AS "@rowid", * FROM users WHERE is_primary = 1 LIMIT 1',
      );
    }
    // THE LAST NET UNDER "ONE REVERSAL PER ENTRY" (app 1.4.2). It cannot
    // happen (`CorrectionClaims`) — and if it ever did: this device made a
    // reversal of an entry of which the Hub holds another one. A ledger
    // entry is never deleted and never edited — its uuid neither — on no
    // device (rules of the database itself), so this device's own cannot
    // go, cannot be renamed, and the Hub's cannot come in beside it. They
    // say the same thing — the entry is cancelled, by the same amount — so
    // this device's row STANDS IN for the Hub's: it is not sent (the Hub
    // would not keep it), whatever points at the Hub's row points at it
    // here ([twinPrefix], [_idOf]), and the audit log says so. One
    // reversal on every device, every balance the same, nothing waiting.
    if (local.isEmpty &&
        table.name == 'debt_transactions' &&
        incoming['reverses_id'] != null) {
      final mine = await _txn.rawQuery(
        'SELECT id, uuid FROM debt_transactions WHERE reverses_id = ? LIMIT 1',
        [incoming['reverses_id']],
      );
      if (mine.isNotEmpty) {
        final store = SyncStore(_txn);
        final key = '$twinPrefix${SyncSchema.uuidText(row.uuid)}';
        if (await store.read(key) == null) {
          await store.write(key, mine.first['id']);
          await _txn.delete(
            'change_log',
            where: 'tbl = ? AND row_uuid = ?',
            whereArgs: [SyncSchema.tableNo[table.name], mine.first['uuid']],
          );
          _ids.clear();
          final own = mine.first['uuid'];
          if (own is Uint8List) {
            _notes.add((
              AuditAction.syncDropped,
              table.name,
              own,
              {'names': 'reverses_id', 'here': 1},
            ));
          }
        }
        return null;
      }
    }
    if (local.isEmpty) {
      // Deleted HERE, and the Hub has not heard yet: the row does not come
      // back for the moment in between. (When the Hub will not carry the
      // delete out, it sends the row again — after this device's line is
      // gone.)
      if ((await _unsent(table.name, row.uuid)).deleted) return deferred;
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
    // WHAT THIS DEVICE CHANGED AND HAS NOT SENT STAYS AS IT IS HERE — the
    // Hub hears of it next. Everything else of the row is the Hub's. The
    // row's stamps stay this device's too: it is still a row changed here.
    //
    // EXCEPT A COLUMN SOMEBODY ELSE CHANGED TOO, AND LATER (the Hub says
    // which columns others changed since this device last asked): the rule
    // is the Hub's own — the later change wins, a tie goes to the Hub — and
    // it is applied HERE, because only here is it known that this device's
    // change was made without having seen the other. (Sent up afterwards,
    // it would look to the Hub like a change made in full knowledge.) The
    // column takes what came down and is no longer something to send; the
    // audit log says what was lost. This device's change being the later
    // one, it stays and goes up, and the note says what it replaces.
    final mine = await _unsent(table.name, current['uuid']);
    final unsent = mine.cols;
    if (unsent != 0) {
      final columns =
          _merge[table.name] ??= await SyncSchema.mergeColumns(_txn, table.name);
      final theirAt = incoming['updated_at'];
      final myAt = current['updated_at'];
      final theirsIsLater =
          mine.exact && theirAt is int && (myAt is! int || theirAt >= myAt);
      final kept = <String, Object?>{};
      final replaced = <String, Object?>{};
      var lost = 0;
      // An order the main device knows as cancelled (app 2.0.6): its word
      // stands, and this device's own "cancelled" is no conflict.
      final cancelled = table.name == 'purchase_orders' &&
          incoming['cancelled_at'] != null;
      for (var i = 0; i < columns.length; i++) {
        final column = columns[i];
        final bit = 1 << SyncSchema.columnBit(i);
        if (unsent & bit == 0 || !incoming.containsKey(column)) continue;
        if (cancelled && column.startsWith('cancel')) {
          lost |= bit;
          continue;
        }
        if (row.others & bit != 0 &&
            !SyncTable.same(current[column], incoming[column])) {
          if (theirsIsLater) {
            replaced[column] = current[column];
            lost |= bit;
            continue;
          }
          kept[column] = incoming[column];
        }
        incoming.remove(column);
      }
      for (final column in const [
        'row_version',
        'updated_at',
        'device_id',
        'updated_by_user_id',
      ]) {
        incoming.remove(column);
      }
      if (lost != 0) await _giveWay(table.name, current['uuid'], lost);
      if (kept.isNotEmpty || replaced.isNotEmpty) {
        _notes.add((
          AuditAction.syncConflict,
          table.name,
          row.uuid,
          {
            'names': [...kept.keys, ...replaced.keys].join(', '),
            'here': 1,
            if (kept.isNotEmpty) 'kept': kept.keys.toList(),
            if (replaced.isNotEmpty) 'replaced': replaced.keys.toList(),
            // What lost, for whoever wants it back.
            'lost': {
              for (final MapEntry(:key, :value) in kept.entries)
                key: value is Uint8List ? SyncSchema.uuidText(value) : value,
              for (final MapEntry(:key, :value) in replaced.entries)
                key: value is Uint8List ? SyncSchema.uuidText(value) : value,
            },
          },
        ));
      }
    }
    final renamed = !SyncTable.same(current['uuid'], row.uuid);
    final diff = <String, Object?>{
      for (final MapEntry(key: column, :value) in incoming.entries)
        if (!SyncTable.same(current[column], value)) column: value,
      if (!SyncTable.same(current['uuid'], row.uuid)) 'uuid': row.uuid,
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
    if (renamed) {
      // The row has the Hub's uuid now: so does what this device still has
      // to say about it.
      await _txn.rawUpdate(
        'UPDATE change_log SET row_uuid = ? WHERE tbl = ? AND row_uuid = ?',
        [row.uuid, SyncSchema.tableNo[table.name], current['uuid']],
      );
    }
    changed++;
    touched.add(table.name);
    return deferred;
  }

  /// Runs [write]; when ONE value that must be unique is still held by
  /// another row — which the Hub has changed since, or this row could not
  /// have it — that row lets go of it (NULL; its own newest state is on its
  /// way) and the write is tried once more.
  Future<void> _write(
    SyncTable table,
    WireRow row,
    Future<int> Function() write,
  ) async {
    try {
      await write();
    } on DatabaseException catch (error) {
      final column = SyncTable.uniqueColumn(table.name, '$error');
      if (column == null) rethrow;
      final value = column == 'uuid' ? null : _valueOf(row, column);
      if (value == null) rethrow;
      // A row of this device's own that the Hub has not seen and that holds
      // the value: the Hub's row was first, and the audit log says that
      // this one lost it.
      final holders = await _txn.rawQuery(
        'SELECT uuid FROM "${table.name}" WHERE "$column" = ? '
        'AND uuid IS NOT ?',
        [value, row.uuid],
      );
      for (final holder in holders) {
        final uuid = holder['uuid'];
        if (uuid is Uint8List && (await _unsent(table.name, uuid)).cols != 0) {
          _notes.add((
            AuditAction.syncDuplicate,
            table.name,
            uuid,
            {'names': '$column: $value', 'here': 1},
          ));
        }
      }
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
}
