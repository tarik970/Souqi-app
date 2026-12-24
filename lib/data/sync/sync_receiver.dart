import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../domain/models/voucher.dart' show AuditAction;
import '../db/sync_schema.dart';
import '../repositories/audit_repository.dart';
import '../repositories/customer_merge_repository.dart';
import '../repositories/supplier_merge_repository.dart';
import '../repositories/sync_repository.dart';
import 'archive_mirror.dart';
import 'code_leases.dart' show CodeLeases;
import 'correction_claims.dart';
import 'customer_twins.dart';
import 'field_copy.dart';
import 'field_costs.dart';
import 'hand_in.dart';
import 'payment_intents.dart';
import 'product_revival.dart';
import 'review_list.dart';
import 'sync_outbox.dart';
import 'sync_protocol.dart';
import 'sync_reader.dart';
import 'stock_keeper.dart';
import 'sync_rows.dart';
import 'sync_spec.dart';
import 'sync_store.dart';

// A device's rows in a RECONCILE (app 1.4.3): `SyncReceiver.reconcile`.
part 'reconcile_receive.dart';

/// What receiving one batch of a client's rows did.
class PushResult {
  const PushResult({
    required this.applied,
    required this.to,
    this.written = 0,
    this.waiting = 0,
    this.dropped = 0,
    this.returned = 0,
    this.tables = const {},
  });

  /// False: the Hub already has this batch (it arrived twice — the answer
  /// to the first one was lost), or it does not continue from where the
  /// Hub is in this device's log (out of order). Nothing was written;
  /// [to] says where the Hub is.
  final bool applied;

  /// The line of the CLIENT'S log the Hub has everything up to.
  final int to;

  /// Rows inserted, changed or deleted on the Hub.
  final int written;

  /// Rows that cannot be written yet: each waits for a row that has not
  /// arrived (kept on the Hub, tried again with every later batch of the
  /// device).
  final int waiting;

  /// Rows the Hub does not keep: what they belonged to was deleted here
  /// while the device was away. Each is in the audit log.
  final int dropped;

  /// Rows the Hub answered with its own: a delete it does not carry out, a
  /// row it had deleted itself.
  final int returned;

  /// The tables a row of which was written.
  final Set<String> tables;
}

/// WRITES A CLIENT'S ROWS INTO THE HUB'S DATABASE (the Hub's side of a
/// push; app 1.4b).
///
/// ONE BATCH, ONE TRANSACTION — the rows, the rows of this device that had
/// been waiting, the lines of the Hub's log that carry them on to the other
/// devices, and the Hub's position in the client's log (`sync_peers.
/// pushed_seq`). Whatever interrupts it, either all of it happened or none
/// of it. A BATCH THAT ARRIVES AGAIN, OR OUT OF ORDER, WRITES NOTHING: it
/// does not continue from the position the Hub holds, and the answer names
/// that position so the client goes on from the right place. The client
/// forgets a line only when the Hub has said so — so a sale is never lost
/// and never there twice (a row is its uuid).
///
/// THE SYNC TRIGGERS STAND STILL (`local_state.paused`, set and cleared
/// inside the transaction): a client's row keeps its uuid, version, author
/// and stamps, and the line in the Hub's log is written here, by hand —
/// UNDER THE NUMBER OF THE DEVICE THE ROW CAME FROM when the Hub now holds
/// exactly what that device sent, and under the Hub's own number whenever
/// it does not (a merge, a value it could not take, a row it would not
/// keep). A device is not sent its own lines back (`SyncReader`), so the
/// rule is what guarantees that whoever is wrong about a row gets the
/// Hub's.
///
/// MERGING. A new row is simply written. For a row the Hub already has,
/// the client says which columns it changed ([WireRow.cols]) and what it
/// had seen of the Hub's log ([PushBatch.cursor]); the Hub's log says which
/// columns others changed after that:
/// - a column only the client changed takes the client's value;
/// - a column only others changed keeps the Hub's;
/// - a column both changed: the later change wins (`updated_at`, a
///   client's stamp at most [maxAhead] in the future), a tie goes to the
///   Hub — and the audit log says what lost.
/// A VALUE THAT MUST BE UNIQUE and is taken (a barcode two devices gave to
/// two products) is not written: the row comes in without it, and the
/// audit log says so. A ROW THAT IS THE SAME THING AS ONE THE HUB HAS
/// under another uuid (`SyncSpec.keyOf`: a price of a level, a product's
/// package for one unit) IS that row; the Hub remembers the other uuid.
/// THE LEDGER, CASH MOVEMENTS AND AUDIT LINES are written once and never
/// touched again.
///
/// WHAT THE HUB DOES NOT TAKE: a row of a table a client may not write, a
/// delete of something a client may not delete (or of a product that has
/// been sold meanwhile — it is deactivated, as the app itself would), a row
/// whose parent was deleted here. The client gets the Hub's state back.
class SyncReceiver {
  SyncReceiver(this._db, {DateTime Function()? now})
      : _now = now ?? DateTime.now;

  final Database _db;
  final DateTime Function() _now;

  /// A client's stamp further in the future than this is taken as "now":
  /// a phone with a wrong clock must not win every argument.
  static const Duration maxAhead = Duration(minutes: 5);

  final Map<String, SyncTable> _tables = {};
  final Map<String, SyncRowSql> _sql = {};
  final Map<String, List<String>> _merge = {};

  /// Throws [SyncRefusedException] (`revoked`) when [deviceNo] is no
  /// device of the shop any more.
  ///
  /// [handIn] (app 1.4.3, only from a hand-in session — `hand_in.dart`):
  /// [deviceNo] is a REMOVED device that hands in what it never sent. The
  /// position is the one the main device kept at the removal (`gone:<N>`),
  /// a batch is written exactly as any other — and a change to the catalog
  /// is not applied, a document is shown to the owner. [retire]: the device
  /// has sent everything ([batch] is empty and stands at the position):
  /// what still waits is settled, and the device is retired.
  Future<PushResult> receive(
    int deviceNo,
    PushBatch batch, {
    bool handIn = false,
    bool retire = false,
  }) =>
      _db.transaction((txn) async {
        final desk = handIn ? await HandIn.open(txn, deviceNo) : null;
        final int at;
        if (desk != null) {
          at = desk.position;
        } else {
          final peers = await txn.rawQuery(
            'SELECT p.pushed_seq FROM sync_peers p JOIN devices d '
            'ON d.device_no = p.device_no '
            'WHERE p.device_no = ? AND d.revoked_at IS NULL AND d.is_hub = 0',
            [deviceNo],
          );
          if (peers.isEmpty) {
            throw const SyncRefusedException(SyncRefusal.revoked);
          }
          at = (peers.first['pushed_seq'] as int?) ?? 0;
        }
        if (batch.from != at || (batch.upTo <= at && !(retire && handIn))) {
          return PushResult(applied: false, to: at);
        }
        final state = await txn.rawQuery(
          'SELECT device_no FROM local_state WHERE id = 1',
        );
        final hubNo = (state.first['device_no'] as int?) ?? 0;
        final floor = await SyncRepository(txn).floor();
        await txn.rawUpdate('UPDATE local_state SET paused = 1 WHERE id = 1');
        final store = SyncStore(txn);
        final run = _Receive(
          txn: txn,
          store: store,
          device: deviceNo,
          hubNo: hubNo,
          cursor: batch.cursor,
          // Usually none at all: read once for the batch.
          aliases: {
            for (final MapEntry(:key, :value) in (await store
                    .readPrefix(SyncStore.aliasPrefix))
                .entries)
              if (value is String)
                key.substring(SyncStore.aliasPrefix.length): value,
          },
          blind: batch.cursor < floor,
          nowMs: _now().toUtc().millisecondsSinceEpoch,
          tables: _tables,
          sql: _sql,
          merge: _merge,
          handIn: desk,
        );
        // The rows of this device that wait, by table and uuid: a row that
        // arrives again takes the place of its older self.
        final prefix = SyncStore.waitKeyPrefix(deviceNo);
        final waiting = <String, WireRow>{};
        final stored = await store.readPrefix(prefix);
        for (final value in stored.values) {
          final row = WireRow.fromJson(
            (jsonDecode(value! as String) as Map).cast<String, Object?>(),
          );
          waiting[_key(row)] = row;
        }
        // (What may get in with this batch, for `CustomerRules` below.)
        final waited = List.of(waiting.values);
        final why = <String, String>{};
        for (final row in batch.rows) {
          waiting.remove(_key(row));
          final refused = await run.apply(row);
          if (refused != null) {
            waiting[_key(row)] = row;
            why[_key(row)] = refused;
          }
        }
        // Those that waited: again and again while any of them gets in —
        // and, when none does any more, a row of a circle
        // ([_Receive.openACircle]).
        run.waiting = waiting;
        Future<void> retry() async {
          var progress = waiting.isNotEmpty;
          while (progress) {
            progress = false;
            for (final MapEntry(:key, value: row)
                in List.of(waiting.entries)) {
              final refused = await run.apply(row);
              if (refused == null) {
                waiting.remove(key);
                progress = true;
              } else {
                why[key] = refused;
              }
            }
            progress = progress || await run.openACircle() != null;
          }
          await run.payLinks();
        }

        await retry();
        if (waiting.isNotEmpty && batch.reachesHead) {
          // The device has sent everything it has made: what a row of these
          // waited for FROM THE DEVICE ITSELF (the rest of a correction —
          // [_Receive._code]) is not on its way any more.
          run.allSent = true;
          await retry();
        }
        if (waiting.isNotEmpty &&
            (run.blind || desk != null) &&
            batch.reachesHead) {
          // The device was away for longer than the Hub's log reaches back,
          // and has now sent everything: a row these still wait for was
          // deleted here so long ago that not even its tombstone is left.
          // (A REMOVED device that has sent everything will never send the
          // row either: a sale is not left waiting for ever.)
          run.orphansAreGone = true;
          await retry();
        }
        if (desk != null && retire && waiting.isNotEmpty) {
          // THE DEVICE IS RETIRED and these could not be written even now
          // (a rule of this database refuses them): each is written into
          // the audit log with what it held — never dropped silently.
          for (final MapEntry(:key, value: row) in waiting.entries) {
            run.unplaced(row, why[key]);
          }
          waiting.clear();
        }
        if (stored.isNotEmpty || waiting.isNotEmpty) {
          await store.deletePrefix(prefix);
          for (final MapEntry(:key, value: row) in waiting.entries) {
            final seq = row.seq.toString().padLeft(15, '0');
            await txn.insert('sync_state', {
              'key': '$prefix$seq:${SyncSchema.tableNo[row.table]}:'
                  '${row.uuidHex}',
              'value': jsonEncode({...row.toJson(), 'why': ?why[key]}),
            });
          }
        }
        if (desk != null) {
          await desk.moveTo(batch.upTo);
        } else {
          await txn.rawUpdate(
            'UPDATE sync_peers SET pushed_seq = ? WHERE device_no = ?',
            [batch.upTo, deviceNo],
          );
        }
        await store.write(
          SyncStore.deviceKey(deviceNo, SyncStore.devicePending),
          batch.reachesHead ? 0 : batch.pending,
        );
        await store.write(
          SyncStore.deviceKey(deviceNo, SyncStore.deviceSyncAt),
          run.nowMs,
        );
        await run.checkLimits();
        await run.checkOverpaid();
        await txn.rawUpdate('UPDATE local_state SET paused = 0 WHERE id = 1');
        // CUSTOMERS ACROSS DEVICES (app 1.4.3, `CustomerRules` — a device's
        // batch and a removed device's hand-in alike): rows for a customer
        // that was merged away, a new customer that is already here, an
        // account two devices renewed while apart. The last is said once,
        // by its own line — not also as "two devices changed the dates".
        final renewed = await CustomerRules.afterBatch(
          txn,
          deviceNo,
          [...batch.rows, ...waited],
        );
        if (renewed.isNotEmpty) {
          run.notes.removeWhere(
            (note) =>
                note.action == AuditAction.syncConflict &&
                note.table == 'customer_accounts' &&
                renewed.contains(SyncSchema.uuidText(note.uuid)) &&
                CustomerRules.datesOnly(note.details),
          );
        }
        // What the owner must be able to read later — written with the
        // triggers on, like every line the Hub writes itself: it is stamped
        // and travels to the other devices.
        await run.writeNotes();
        // Products deleted and made again (app 1.4.3): what was linked is
        // said, and lines that waited for a product this batch brought are
        // linked.
        await run.revival.finish();
        // What the batch moved in the stock (app 2.0.0, `StockKeeper`).
        await StockKeeper.afterBatch(
          txn,
          deviceNo,
          [...batch.rows, ...waited],
        );
        if (desk != null) {
          // Every document the batch brought, for the owner's review list.
          await desk.write(written: run.written);
          if (retire) {
            await desk.retire(nowMs: run.nowMs, dropped: run.dropped);
          }
        }
        return PushResult(
          applied: true,
          to: batch.upTo,
          written: run.written,
          waiting: waiting.length,
          dropped: run.dropped,
          returned: run.returned,
          tables: run.touched,
        );
      });

  /// A REMOVED DEVICE HAS SENT EVERYTHING AND ASKS TO BE RETIRED (app
  /// 1.4.3; [at]: where it is in its own log, [cursor]: what it had seen of
  /// the shop). One transaction: what still waits is settled, the main
  /// device forgets what it kept for the device, and the device is retired.
  /// The answer to its question: `ok` 1 — or `ok` 0 with `pushed` when the
  /// main device is somewhere else in the device's log (it sends from
  /// there and asks again). A device that is retired already is refused
  /// (`revoked` with `retired` 1), which tells it the same.
  Future<Map<String, Object?>> retire(
    int deviceNo, {
    required int at,
    int cursor = 0,
  }) async {
    final result = await receive(
      deviceNo,
      PushBatch(from: at, upTo: at, head: at, cursor: cursor, rows: const []),
      handIn: true,
      retire: true,
    );
    return result.applied
        ? {'ok': 1}
        : {'ok': 0, 'why': 'position', 'pushed': result.to};
  }

  static String _key(WireRow row) => '${row.table}:${row.uuidHex}';

  /// How many rows of [deviceNo] wait on the Hub for a row that has not
  /// arrived (0 unless something is wrong).
  static Future<int> waitingCount(DatabaseExecutor db, int deviceNo) =>
      SyncStore(db).countPrefix(SyncStore.waitKeyPrefix(deviceNo));

  /// Forgets what the Hub kept FOR a device that is no device of the shop
  /// any more: the rows that waited for others of its rows, and what it
  /// last said about itself. (What it uploaded stays, of course.)
  static Future<void> forget(DatabaseExecutor db, int deviceNo) async {
    final store = SyncStore(db);
    await store.deletePrefix(SyncStore.waitKeyPrefix(deviceNo));
    await store.write(
      SyncStore.deviceKey(deviceNo, SyncStore.devicePending),
      null,
    );
  }
}

/// Something the audit log must say once the batch is in.
class _Note {
  _Note(this.action, this.table, this.uuid, this.details);

  final AuditAction action;
  final String table;
  final Uint8List? uuid;
  final Map<String, Object?> details;
}

class _Receive {
  _Receive({
    required this.txn,
    required this.store,
    required this.device,
    required this.hubNo,
    required this.cursor,
    required this.aliases,
    required this.blind,
    required this.nowMs,
    required this.tables,
    required this.sql,
    required this.merge,
    this.handIn,
  });

  /// The rows come from a REMOVED device (app 1.4.3, `hand_in.dart`); null
  /// in every ordinary upload.
  final HandIn? handIn;

  final Transaction txn;
  final SyncStore store;

  /// The device the rows come from.
  final int device;
  final int hubNo;

  /// What the client had seen of the Hub's log.
  final int cursor;

  /// "table:uuid a device knows" → the uuid the Hub holds that row under
  /// (`SyncStore.aliasPrefix`).
  final Map<String, String> aliases;

  /// The Hub's log no longer reaches back to [cursor]: what others changed
  /// since cannot be known — every column counts as changed by them, and
  /// the later stamp decides.
  final bool blind;

  /// A row a link points at and that is not here counts as DELETED here
  /// (see [SyncReceiver.receive]).
  bool orphansAreGone = false;

  /// The rows of the device that wait, by [SyncReceiver._key], as they are at
  /// this moment. What one of them is waited for by is NOT gone, whatever
  /// [orphansAreGone] says (app 2.0.7, chaos seed 30635: an old main device
  /// handed in a cashier it had made, who had changed their own record; the
  /// cashier waited for themselves, the shift for the cashier, the sale for
  /// the shift — and the lines of the sale were given up as orphans, a moment
  /// before the sale got in without them).
  Map<String, WireRow> waiting = {};

  /// The rows already let in by [openACircle].
  final Set<String> _opened = {};

  /// Links left empty by [openACircle], until [payLinks].
  final List<
      ({
        String table,
        Uint8List uuid,
        String column,
        String parent,
        String to,
        Object? none,
      })> _links = [];
  bool _opening = false;

  /// ROWS THAT WAIT FOR EACH OTHER, or for themselves ([rowOfACircle]; what
  /// `SyncApplier` does about rows that come down): one of them is written
  /// without the link it cannot have yet. Returns that row; null = there is no
  /// circle, or its rows are refused for another reason.
  Future<WireRow?> openACircle() async {
    while (waiting.isNotEmpty) {
      final needs = <String, List<String>>{};
      for (final MapEntry(:key, value: row) in waiting.entries) {
        if (row.deleted || !SyncSchema.tableNo.containsKey(row.table)) continue;
        final table = await _table(row.table);
        for (final MapEntry(key: column, value: uuid) in row.parents.entries) {
          if (uuid == null || !table.columns.contains(column)) continue;
          final parent = table.parentOf(column, row.values);
          if (parent == null || await _idOf(parent, uuid) != null) continue;
          if (await _gone(parent, uuid)) continue;
          (needs[key] ??= []).add('$parent:$uuid');
        }
      }
      final key = rowOfACircle(needs, _opened);
      if (key == null) return null;
      _opened.add(key);
      final owed = _links.length;
      _opening = true;
      try {
        if (await apply(waiting[key]!) == null) return waiting.remove(key);
      } finally {
        _opening = false;
      }
      _links.removeRange(owed, _links.length);
    }
    return null;
  }

  /// The links [openACircle] left empty, now that what they point at is in.
  Future<void> payLinks() async {
    for (final link in _links) {
      final id = await _idOf(link.parent, link.to);
      if (id == null) continue;
      // The row's own stamps stand: it is now what the device sent.
      await txn.rawUpdate(
        'UPDATE "${link.table}" SET "${link.column}" = ? '
        'WHERE uuid = ? AND "${link.column}" IS ?',
        [id, link.uuid, link.none],
      );
    }
    _links.clear();
  }

  /// The rows are a device's whole rows in a RECONCILE (app 1.4.3,
  /// `reconcile_receive.dart`), not its changes.
  bool reconcile = false;

  /// The device has sent everything it has made (app 1.4.3): nothing more
  /// of a correction of its own is coming ([_code]).
  bool allSent = false;
  final int nowMs;
  final Map<String, SyncTable> tables;
  final Map<String, SyncRowSql> sql;
  final Map<String, List<String>> merge;

  final Map<String, int?> _ids = {};
  final List<_Note> notes = [];

  /// The customers a debt of this batch was written for.
  final Set<int> _owing = {};

  /// The payments of this batch (app 1.4.6, [checkOverpaid]), by customer.
  final Map<int, List<({Uint8List uuid, int amount, int before, Object? no})>>
      _payments = {};
  int written = 0;
  int dropped = 0;
  int returned = 0;
  final Set<String> touched = {};

  /// What this batch does about products that were deleted and made again
  /// (app 1.4.3).
  late final ProductRevivalRun revival = ProductRevivalRun(txn, device);

  Future<SyncTable> _table(String name) async =>
      tables[name] ??= await SyncTable.of(txn, name);

  // ---- Finding rows --------------------------------------------------------

  /// The uuid the Hub holds the row [uuidHex] of [table] under — itself,
  /// unless the Hub once found that the device's row IS another one.
  String _known(String table, String uuidHex) =>
      aliases['$table:$uuidHex'] ?? uuidHex;

  Future<int?> _idOf(String table, String uuidHex) async {
    final key = '$table:$uuidHex';
    final known = _ids[key];
    if (known != null) return known;
    for (final hex in {uuidHex, _known(table, uuidHex)}) {
      final rows = await txn.rawQuery(
        'SELECT id FROM "$table" WHERE uuid = ? LIMIT 1',
        [SyncSchema.uuidFromText(hex)],
      );
      if (rows.isNotEmpty) return _ids[key] = rows.first['id']! as int;
    }
    return null;
  }

  /// Whether the Hub DELETED the row [uuidHex] of [table] (its tombstone
  /// is still here: no device that knows the row has been told yet).
  Future<bool> _gone(String table, String uuidHex) async {
    final number = SyncSchema.tableNo[table];
    if (number == null) return false;
    for (final hex in {uuidHex, _known(table, uuidHex)}) {
      final rows = await txn.rawQuery(
        'SELECT 1 FROM deleted_rows WHERE tbl = ? AND row_uuid = ? LIMIT 1',
        [number, SyncSchema.uuidFromText(hex)],
      );
      if (rows.isNotEmpty) return true;
    }
    return false;
  }

  Future<Map<String, Object?>?> _find(SyncTable table, WireRow row) async {
    for (final hex in {row.uuidHex, _known(table.name, row.uuidHex)}) {
      final rows = await txn.rawQuery(
        'SELECT rowid AS "@rowid", * FROM "${table.name}" WHERE uuid = ? '
        'LIMIT 1',
        [SyncSchema.uuidFromText(hex)],
      );
      if (rows.isNotEmpty) return rows.first;
    }
    return null;
  }

  // ---- The Hub's log -------------------------------------------------------

  /// One line of the Hub's log about [uuid]: under the device's number when
  /// the Hub now holds what the device sent ([asSent]), under the Hub's
  /// otherwise.
  Future<void> _line(
    String table,
    Uint8List uuid,
    int op, {
    required bool asSent,
    int? cols,
  }) =>
      txn.rawInsert(
        'INSERT INTO change_log (tbl, row_uuid, op, at, device_no, cols) '
        'VALUES (?, ?, ?, ${SyncSchema.shopNowSql}, ?, ?)',
        [
          SyncSchema.tableNo[table],
          uuid,
          op,
          asSent ? device : hubNo,
          op == SyncSchema.opUpdate ? (cols ?? 0) : null,
        ],
      );

  Future<void> _tombstone(
    String table,
    Uint8List uuid, {
    required int version,
    required int by,
    String? naturalKey,
  }) =>
      // The table of tombstones is this device's own (not a sync table);
      // the delete trigger writes it the same way.
      txn.rawInsert(
        'INSERT OR REPLACE INTO deleted_rows (tbl, row_uuid, row_version, '
        'deleted_at, device_no, deleted_by_user_id, natural_key) '
        'VALUES (?, ?, ?, ${SyncSchema.shopNowSql}, ?, NULL, ?)',
        [SyncSchema.tableNo[table], uuid, version, by, naturalKey],
      );

  /// Whether the Hub's row [row.uuid] is, column for column, what the
  /// device sent.
  Future<bool> _asSent(SyncTable table, WireRow row) async {
    final read = sql[table.name] ??= await SyncRowSql.of(txn, table.name);
    final rows =
        await txn.rawQuery('${read.select} WHERE t.uuid = ?', [row.uuid]);
    if (rows.isEmpty) return false;
    final stored = read.toWire(rows.first);
    for (final MapEntry(key: column, :value) in row.values.entries) {
      if (!stored.values.containsKey(column)) continue;
      if (!SyncTable.same(stored.values[column], value)) return false;
    }
    for (final MapEntry(key: column, :value) in row.parents.entries) {
      if (!stored.parents.containsKey(column)) continue;
      if (stored.parents[column] != value) return false;
    }
    return true;
  }

  // ---- One row -------------------------------------------------------------

  /// Null = dealt with; otherwise why the row must wait.
  Future<String?> apply(WireRow row) async {
    if (!SyncSchema.tableNo.containsKey(row.table)) return null;
    final table = await _table(row.table);
    try {
      if (!reconcile && !SyncSchema.clientWritable.contains(row.table)) {
        // A REPLACED OLD MAIN DEVICE HANDS IN (app 1.4.4): it wrote these
        // tables as the main device. A new row is taken, a change is a
        // conflict the owner may put back, a delete is not carried out
        // ([_upsert], [_merge], [_delete]) — the list of devices and what
        // was archived are this device's alone, and left as they are.
        final former = handIn?.formerMain;
        if (former == null) return await _notYours(table, row);
        if (HandIn.formerMainSkips.contains(row.table)) {
          returned++;
          return null;
        }
      }
      return row.deleted ? await _delete(table, row) : await _upsert(table, row);
    } on DatabaseException catch (error) {
      // A rule of this database refused it as things are now: tried again
      // when the rows after it are in, and shown to the owner if it stays.
      final text = '$error'.split('\n').first;
      return text.length > 200 ? text.substring(0, 200) : text;
    }
  }

  /// A row of a table that is the Hub's alone (the client's own database
  /// refuses such a write — this is the second lock): the Hub's state goes
  /// back.
  Future<String?> _notYours(SyncTable table, WireRow row) async {
    final local = await _find(table, row);
    if (local != null) {
      await _line(
        table.name,
        local['uuid']! as Uint8List,
        SyncSchema.opUpdate,
        asSent: false,
      );
    } else if (!row.deleted) {
      await _tombstone(table.name, row.uuid, version: 1, by: hubNo);
      await _line(table.name, row.uuid, SyncSchema.opDelete, asSent: false);
    }
    returned++;
    return null;
  }

  Future<String?> _upsert(SyncTable table, WireRow row) async {
    final incoming = <String, Object?>{};
    for (final MapEntry(key: column, :value) in row.values.entries) {
      if (table.columns.contains(column)) incoming[column] = value;
    }
    // A STAMP FROM THE FUTURE (a phone whose clock was moved after it last
    // saw the Hub) is taken as "a moment from now": kept as it came, the
    // row would win every argument about it for as long as that clock was
    // wrong. The device gets the row back with the stamp the shop keeps.
    final stamp = incoming['updated_at'];
    final latest = nowMs + SyncReceiver.maxAhead.inMilliseconds;
    if (stamp is int && stamp > latest) incoming['updated_at'] = latest;
    if (reconcile && stamp is int && FieldCosts.unsaid(row)) {
      // A FIELD PHONE'S COPY LACKS THE COSTS (app 2.0.7): it stands for the
      // row until a device that has them brings its own — which then is the
      // later one, by a hair.
      incoming['updated_at'] = min(stamp, latest) - 1;
    }
    for (final MapEntry(key: column, value: parentUuid)
        in row.parents.entries) {
      if (!table.columns.contains(column)) continue;
      final zeroIsNone =
          SyncSpec.zeroIsNone[table.name]?.contains(column) ?? false;
      final none = zeroIsNone ? 0 : null;
      if (parentUuid == null) {
        incoming[column] = none;
        continue;
      }
      final parent = table.parentOf(column, row.values);
      if (parent == null) {
        incoming[column] = null;
        continue;
      }
      final id = await _idOf(parent, parentUuid);
      if (id != null) {
        incoming[column] = id;
        continue;
      }
      if (_opening && !await _gone(parent, parentUuid)) {
        if (table.cascade.contains(column) || !table.canBeEmpty(column)) {
          return 'no $parent $parentUuid for $column';
        }
        _links.add((
          table: table.name,
          uuid: row.uuid,
          column: column,
          parent: parent,
          to: parentUuid,
          none: none,
        ));
        incoming[column] = none;
        continue;
      }
      if ((!orphansAreGone || waiting.containsKey('$parent:$parentUuid')) &&
          !await _gone(parent, parentUuid) &&
          // A LINE OF AN INVOICE DELETED HERE leaves no tombstone of its own
          // (it went with its invoice — `SyncSchema.cascadeParents`): a row
          // that names both, the invoice gone, waits for nothing (app 1.4.3,
          // a card of a deleted sale corrected on a device: lease chaos
          // seed 2057).
          !(parent == 'invoice_items' &&
              row.parents['invoice_id'] is String &&
              await _gone('invoices', row.parents['invoice_id']!)) &&
          // An invoice that went with an archive the device had not
          // followed when it wrote this row (app 1.4.3): nothing waits for it —
          // but only once the device has sent everything ([allSent]). Until
          // then the invoice may simply come later in the batch: a row
          // travels at its newest line, so a sale corrected after it was
          // made comes AFTER its own ledger entry (chaos seed 1038: the
          // entry lost its link on the main device only).
          // (Nor is it gone when the sale itself waits, in this very batch,
          // for a place this device has not heard of: its lines were dropped
          // and the sale stood without them, chaos 32058.)
          !(parent == 'invoices' &&
              !reconcile &&
              allSent &&
              !waiting.containsKey('$parent:$parentUuid') &&
              await ArchiveMirror.wentWithAnArchive(txn, parentUuid))) {
        return 'no $parent $parentUuid for $column';
      }
      // What it pointed at was deleted on the Hub while the device was
      // away: the row goes too where the link is its life, and otherwise
      // loses the link — as it did, or will, on every other device.
      if (table.cascade.contains(column) || !table.canBeEmpty(column)) {
        return _drop(table, row, parent);
      }
      if (parent == 'products') {
        // A DELETED PRODUCT THAT WAS MADE AGAIN (app 1.4.3): the link goes
        // to the product that stands in for it (`ProductRevival`).
        final standIn = await revival.standIn(table.name, row, parentUuid);
        if (standIn != null) {
          incoming[column] = standIn;
          continue;
        }
      }
      incoming[column] = none;
      if (table.name == 'invoice_items' && column == 'product_id') {
        // SOLD ON THE DEVICE, DELETED HERE: the sale stands without the
        // product (the line keeps its own name and price) — and the owner
        // is told, once per line, with what the product was.
        _soldDeleted[row.uuidHex] = _Note(
          AuditAction.syncSoldDeleted,
          'invoice_items',
          row.uuid,
          {
            'names': incoming['product_name'],
            ...await revival.orphan(row, parentUuid),
          },
        );
      }
    }

    if (table.name == 'voucher_codes') {
      final local = await _find(table, row);
      return reconcile
          ? _reconciledCode(table, row, incoming, local)
          : _code(table, row, incoming, local);
    }
    var local = await _find(table, row);
    if (local == null) {
      // The same thing under another uuid: it IS that row.
      final key = SyncSpec.keyOf(table.name);
      if (key != null && key.every(incoming.containsKey)) {
        final rows = await txn.rawQuery(
          'SELECT rowid AS "@rowid", * FROM "${table.name}" WHERE '
          '${key.map((c) => '"$c" = ?').join(' AND ')} LIMIT 1',
          [for (final c in key) incoming[c]],
        );
        if (rows.isNotEmpty) {
          local = rows.first;
          final held = SyncSchema.uuidText(local['uuid']);
          aliases['${table.name}:${row.uuidHex}'] = held;
          await store.write(
            '${SyncStore.aliasPrefix}${table.name}:${row.uuidHex}',
            held,
          );
        }
      }
    }
    if (local == null &&
        table.name == 'users' &&
        incoming['is_primary'] == 1) {
      // THE SHOP HAS ONE OWNER (app 1.4.3): two main devices at once (the
      // old one away, a counter promoted) may each have made the primary
      // owner when users were switched on. The owner here stands; the
      // device's IS that row from now on — its uuid is another name for it
      // (what points at it here follows), and the device takes this uuid
      // for its own row (`SyncApplier`). Never a second primary owner, and
      // never one demoted (the database refuses both).
      final rows = await txn.rawQuery(
        'SELECT rowid AS "@rowid", * FROM users WHERE is_primary = 1 LIMIT 1',
      );
      if (rows.isNotEmpty) {
        local = rows.first;
        final held = SyncSchema.uuidText(local['uuid']);
        aliases['users:${row.uuidHex}'] = held;
        _ids.remove('users:${row.uuidHex}');
        await store.write('${SyncStore.aliasPrefix}users:${row.uuidHex}', held);
        // The device holds its row under the other uuid: it is sent this
        // one (and renames its own).
        await _line('users', local['uuid']! as Uint8List, SyncSchema.opUpdate,
            asSent: false);
      }
    }
    if (local == null &&
        (reconcile || handIn?.formerMain != null) &&
        table.name == 'roles' &&
        await _gone('roles', row.uuidHex)) {
      // A ROLE DELETED HERE THAT A FORMER MAIN DEVICE STILL HOLDS (app
      // 1.4.3, an epoch reconcile: chaos seed 5063). A role is deleted only
      // while nobody has it — here; the other main device may have given it
      // to a user while the two were apart, and a user is never deleted.
      // An epoch reconcile deletes nothing: the role comes back, for every
      // device (the owner deletes it again once nobody has it).
      await txn.rawDelete(
        'DELETE FROM deleted_rows WHERE tbl = ? AND row_uuid = ?',
        [SyncSchema.tableNo['roles'], row.uuid],
      );
      return _insert(table, row, incoming);
    }
    if (local == null &&
        table.name == 'stock_movements' &&
        await StockKeeper.givesBackASaleThatStands(txn, incoming, row.uuid)) {
      // VOIDED AND THEN DELETED on an old main device while the two were
      // apart (chaos 21168): the shop kept the sale ("deleted there, kept
      // here": the owner decides), so its goods are still out. A void made
      // here later writes this very movement again ([StockIds]).
      await _tombstone(table.name, row.uuid, version: 1, by: hubNo);
      await _line(table.name, row.uuid, SyncSchema.opDelete, asSent: false);
      returned++;
      return null;
    }
    if (local == null) {
      if (await _gone(table.name, row.uuidHex)) {
        // The Hub deleted this very row; the device changed it meanwhile.
        // The delete stands, and is said again so that it surely arrives.
        await _line(table.name, row.uuid, SyncSchema.opDelete, asSent: false);
        returned++;
        handIn?.deletedHere(table.name, row);
        return null;
      }
      if (table.name == 'products') {
        // TWO DEVICES MADE THE SAME PRODUCT WHILE APART (app 1.4.3,
        // `ProductRevival`, rule 5): the Hub's row stays, this uuid is
        // another name for it from here on, and the device is told to drop
        // its own row — it gets the Hub's.
        final twin = await revival.twin(row, incoming);
        if (twin != null) {
          aliases['${table.name}:${row.uuidHex}'] = SyncSchema.uuidText(twin);
          _ids.remove('${table.name}:${row.uuidHex}');
          await _tombstone(
            table.name,
            row.uuid,
            version: ((row.values['row_version'] as int?) ?? 0) + 1,
            by: hubNo,
          );
          await _line(table.name, row.uuid, SyncSchema.opDelete, asSent: false);
          await _line(table.name, twin, SyncSchema.opUpdate, asSent: false);
          returned++;
          return null;
        }
      }
      if (table.name == 'invoices' && !reconcile) {
        // A SALE DATED IN A YEAR THAT WAS ARCHIVED HERE (app 1.4.3,
        // `ArchiveMirror.judge`): a new one is kept as an invoice and the
        // owner is told; a change of one the archive took comes too late.
        final late = await ArchiveMirror.judge(txn, row, incoming);
        if (late != null) {
          if (!late.take) {
            notes.add(
              _Note(AuditAction.syncLateSale, table.name, null, late.note),
            );
            return null;
          }
          final refused = await _insert(table, row, incoming);
          if (refused == null) {
            notes.add(
              _Note(AuditAction.syncLateSale, table.name, row.uuid, late.note),
            );
          }
          return refused;
        }
      }
      final desk = handIn;
      if (desk != null &&
          desk.sameLog &&
          // NOT A REPLACED OLD MAIN DEVICE (app 2.0.0, chaos 22061): how far
          // the new one had read its log is no proof that it has every row
          // made before that line — a row travels at its NEWEST line, and the
          // connection may have been cut before it. What the new main device
          // deleted itself has its tombstone (`HandInDesk.replaced` holds its
          // log from the promote on), and was answered above.
          desk.formerMain == null &&
          row.cols != WireRow.allColumns) {
        // A REMOVED DEVICE CHANGED A ROW THE HUB HAD (it says "changed", not
        // "made": the Hub acknowledged the row, or sent it) AND NO LONGER
        // HAS — deleted here while the device was away, so long ago that
        // the tombstone is gone (app 1.4.3; `HandInDesk.holding`). The
        // delete stands: the row does not come back, the owner is shown it.
        // (After a restore or a new main device this is no proof: taken.)
        desk.deletedHere(table.name, row);
        returned++;
        return null;
      }
      return _insert(table, row, incoming);
    }
    if (SyncSpec.writtenOnce.contains(table.name)) {
      // WRITTEN ONCE: the Hub's copy stands. A device whose copy carries
      // OTHER STAMPS (a stamp from a wrong clock, taken here as "a moment
      // from now" when the row came another way — app 1.4.3, a reconcile)
      // is sent the Hub's: written once = the same everywhere, stamps too.
      if (reconcile && await _costsAtLast(table, row, incoming, local)) {
        return null;
      }
      if (_compareStamps(row.values, local) != 0) {
        await _line(
          table.name,
          local['uuid']! as Uint8List,
          SyncSchema.opUpdate,
          asSent: false,
        );
        returned++;
      }
      return null;
    }
    return reconcile
        ? _reconciled(table, row, incoming, local)
        : _merge(table, row, incoming, local);
  }

  /// A ROW WRITTEN ONCE THAT IS HERE WITHOUT ITS COSTS, because a field phone
  /// brought it (app 2.0.7, a main device restored from a backup), arrives
  /// from a device that has them: they are taken — what a delivery cost is
  /// said nowhere else. True when they were.
  Future<bool> _costsAtLast(
    SyncTable table,
    WireRow row,
    Map<String, Object?> incoming,
    Map<String, Object?> local,
  ) async {
    final costs = {
      for (final column in FieldCopy.columnsOf(table.name))
        if (incoming[column] != null && local[column] == null)
          column: incoming[column],
    };
    if (costs.isEmpty || FieldCosts.unsaid(row)) return false;
    final uuid = local['uuid']! as Uint8List;
    final later = _compareStamps(incoming, local) > 0;
    await txn.update(
      table.name,
      {
        ...costs,
        'row_version': later
            ? incoming['row_version']
            : ((local['row_version'] as int?) ?? 0) + 1,
        'updated_at': later ? incoming['updated_at'] : nowMs,
        'device_id': later ? incoming['device_id'] : '$hubNo',
      },
      where: 'rowid = ?',
      whereArgs: [local['@rowid']],
    );
    written++;
    touched.add(table.name);
    final columns = await _mergeColumns(table.name);
    var mask = 0;
    for (final column in costs.keys) {
      final index = columns.indexOf(column);
      if (index >= 0) mask |= 1 << SyncSchema.columnBit(index);
    }
    await _line(
      table.name,
      uuid,
      SyncSchema.opUpdate,
      cols: mask,
      asSent: await _asSent(table, row),
    );
    return true;
  }

  Future<String?> _insert(
    SyncTable table,
    WireRow row,
    Map<String, Object?> incoming,
  ) async {
    final values = <String, Object?>{...incoming, 'uuid': row.uuid};
    for (var attempt = 0;; attempt++) {
      try {
        await txn.insert(table.name, values);
        break;
      } on DatabaseException catch (error) {
        final column = SyncTable.uniqueColumn(table.name, '$error');
        if (table.name == 'debt_transactions' && column == 'reverses_id') {
          // THE ENTRY WAS CANCELLED ALREADY (by another device, in the
          // same moments): an entry is cancelled once. This second
          // reversal is not kept — the device is told to drop its copy,
          // gets the one that stands, and the audit log says so. Never
          // left waiting. (A device asks the Hub before it cancels an
          // entry the Hub has — `CorrectionClaims` — so this is the net
          // under that, not the rule.)
          return _drop(table, row, 'debt_transactions');
        }
        if (column == null ||
            column == 'uuid' ||
            attempt > 3 ||
            values[column] == null ||
            !table.canBeEmpty(column)) {
          rethrow;
        }
        notes.add(
          _Note(AuditAction.syncDuplicate, table.name, row.uuid, {
            'names': '$column: ${values[column]}',
            'column': column,
            'value': _plain(values[column]),
          }),
        );
        values[column] = null;
        // (Not the device's row any more: see [_merge].)
        if (values['row_version'] case final int version) {
          values['row_version'] = version + 1;
        }
        if (values.containsKey('device_id')) values['device_id'] = '$hubNo';
      }
    }
    written++;
    touched.add(table.name);
    await _line(
      table.name,
      row.uuid,
      SyncSchema.opInsert,
      asSent: await _asSent(table, row),
    );
    await handIn?.inserted(table.name, row.uuid, incoming);
    if (table.name == 'debt_transactions') {
      if (incoming['direction'] == 1) {
        final customer = incoming['customer_id'];
        if (customer is int) _owing.add(customer);
      }
      if (incoming['type'] == 'PAYMENT') {
        // What the device announced is here ([PaymentIntents]).
        await PaymentIntents.arrived(
          txn,
          row.parents['customer_id'],
          device,
        );
        final customer = incoming['customer_id'];
        final amount = incoming['amount_base_minor'];
        if (customer is int && amount is int) {
          _payments.putIfAbsent(customer, () => []).add((
            uuid: row.uuid,
            amount: amount,
            // (Nothing said = nobody knows better: no question about it.)
            before: (incoming['balance_before_base_minor'] as int?) ?? 0,
            no: incoming['receipt_no'],
          ));
        }
      }
      // The correction a device had asked for has arrived.
      final reversed = row.parents['reverses_id'];
      if (reversed != null) {
        await CorrectionClaims.done(txn, CorrectionClaims.debt, reversed);
      }
    } else if (table.name == 'invoice_returns') {
      // The return a device had asked the invoice for has arrived (app
      // 1.4.3): whoever returns the rest asks again.
      final returned = row.parents['invoice_id'];
      if (returned != null) {
        await CorrectionClaims.release(
          txn,
          device,
          CorrectionClaims.invoice,
          returned,
        );
      }
    } else if (table.name == 'purchase_returns') {
      // The same for goods sent back of a purchase (app 2.0.1).
      final returned = row.parents['purchase_id'];
      if (returned != null) {
        await CorrectionClaims.release(
          txn,
          device,
          CorrectionClaims.purchase,
          returned,
        );
      }
    } else if (!reconcile &&
        table.name == 'audit_log' &&
        ReviewList.isKind(incoming['action'])) {
      // What a device decided or allowed on its own and the owner may want
      // to see (it extended "stop selling", it settled a conflict).
      final line = await txn.rawQuery(
        'SELECT id FROM audit_log WHERE uuid = ? LIMIT 1',
        [row.uuid],
      );
      if (line.isNotEmpty) await ReviewList.open(txn, line.first['id']! as int);
    } else if (table.name == 'invoice_items') {
      final note = _soldDeleted.remove(row.uuidHex);
      if (note != null) notes.add(note);
    } else if (table.name == 'invoices') {
      await _deletedElsewhere(row, incoming);
    }
    return null;
  }

  /// Whether any invoice a hand-in deleted waits ([HandIn.deleteKeptPrefix];
  /// read once per batch).
  bool? _anyDeleteKept;

  /// AN INVOICE A REPLACED OLD MAIN DEVICE DELETED WHILE IT WAS AWAY
  /// ARRIVES NOW (app 1.4.4) — a counter that held it brought it, by its
  /// upload or its reconcile: it is kept, and the owner is told, with the
  /// returns that went with the delete there (the review list).
  Future<void> _deletedElsewhere(
    WireRow row,
    Map<String, Object?> incoming,
  ) async {
    _anyDeleteKept ??= await store.countPrefix(HandIn.deleteKeptPrefix) > 0;
    if (_anyDeleteKept != true) return;
    final key = '${HandIn.deleteKeptPrefix}${row.uuidHex}';
    final text = await store.readString(key);
    if (text == null) return;
    await store.write(key, null);
    final Object? said;
    try {
      said = jsonDecode(text);
    } on FormatException {
      return;
    }
    if (said is! Map) return;
    final returns =
        await HandIn.lostReturns(txn, incoming['invoice_no'], 0);
    notes.add(
      _Note(AuditAction.syncDeleteKept, 'invoices', row.uuid, {
        'invoice_no': incoming['invoice_no'],
        'amount': incoming['total_base_minor'],
        'customer': incoming['customer_name'],
        'returns': returns.isEmpty ? null : returns,
        'device': said['device'],
        'device_name': said['device_name'],
      }),
    );
  }

  // ---- Card codes ----------------------------------------------------------

  /// What a sale writes on a code.
  static const List<String> _saleColumns = [
    'status',
    'status_changed_at',
    'status_note',
    'sold_at',
    'invoice_id',
    'invoice_item_id',
    'sold_invoice_no',
    'sold_customer_id',
    'sold_customer_name',
    'sold_account_number',
    'sold_price_base_minor',
    'sold_cost_base_minor',
  ];

  /// A CARD CODE FROM A DEVICE (app 1.4.2). A code has one owner
  /// (`reserved_device_id`) and the Hub's row says who:
  ///
  /// - THE SENDER OWNS IT: what it changed is taken like any other row's
  ///   (it sold the code; it gave it back — the only owner it may name
  ///   besides itself is the Hub).
  /// - THE SENDER DOES NOT OWN IT, AND SAYS IT SOLD IT. A card that was
  ///   handed to a customer is gone, whatever the books said: while the
  ///   Hub's row is still unsold the sale is taken (and noted); when the
  ///   code was sold elsewhere meanwhile, it was SOLD TWICE — the Hub's row
  ///   stands, the device gets it back, and the owner finds it in the
  ///   review list.
  /// - THE SENDER DOES NOT OWN IT, AND TOOK IT OUT OF A SALE (app 1.4.3: it
  ///   voided another device's card sale, or returned from it). Taken when
  ///   the sender corrected the sale the code is on HERE — it holds the
  ///   claim of that invoice, or its void / its return of it has arrived —
  ///   and then the code is void, or back in the main device's own stock.
  ///   While the rest of the correction may still be on its way the row
  ///   waits; it never overwrites another sale.
  /// - ANYTHING ELSE from a device that does not own the code is not
  ///   taken: it gets the Hub's row back.
  /// A device never MAKES a code.
  Future<String?> _code(
    SyncTable table,
    WireRow row,
    Map<String, Object?> incoming,
    Map<String, Object?>? local,
  ) async {
    if (local == null) {
      // CARDS A REPLACED OLD MAIN DEVICE LOADED while it was away (app
      // 1.4.4): a main device makes codes. They are taken in its pool —
      // its card key, handed over next, makes them this device's.
      if (handIn?.formerMain != null && !row.deleted) {
        if (await _gone(table.name, row.uuidHex)) {
          returned++;
          return null;
        }
        return _insert(table, row, incoming);
      }
      return _notYours(table, row);
    }
    final uuid = local['uuid']! as Uint8List;
    final owner = local['reserved_device_id'];
    final sender = '$device';
    if (owner == sender) {
      final to = incoming['reserved_device_id'];
      if (incoming.containsKey('reserved_device_id') &&
          to != sender &&
          to != '$hubNo') {
        incoming.remove('reserved_device_id');
      }
      return _merge(table, row, incoming, local);
    }
    if (incoming['status'] == 'SOLD') {
      // A REMOVED DEVICE HANDS IN (app 1.4.3) a sale the main device heard
      // of before, as a bare word at a refused greeting
      // (`CodeLeases.reportSold`: sold on that invoice, and no more): now
      // the sale itself is here, and the code says all of it.
      final heardOf = handIn != null &&
          local['status'] == 'SOLD' &&
          local['invoice_id'] == null &&
          local['sold_invoice_no'] == incoming['sold_invoice_no'];
      if (local['status'] == 'AVAILABLE' || heardOf) {
        final columns = await _mergeColumns(table.name);
        final values = <String, Object?>{
          for (final column in _saleColumns)
            if (incoming.containsKey(column)) column: incoming[column],
          'reserved_device_id': sender,
        };
        var mask = 0;
        for (final column in values.keys) {
          final index = columns.indexOf(column);
          if (index >= 0) mask |= 1 << SyncSchema.columnBit(index);
        }
        await txn.update(
          table.name,
          {
            ...values,
            'row_version': max(
                  (local['row_version'] as int?) ?? 0,
                  (incoming['row_version'] as int?) ?? 0,
                ) +
                1,
            'updated_at': nowMs,
            'device_id': '$hubNo',
          },
          where: 'rowid = ?',
          whereArgs: [local['@rowid']],
        );
        written++;
        touched.add(table.name);
        await _line(
          table.name,
          uuid,
          SyncSchema.opUpdate,
          cols: mask,
          asSent: false,
        );
        final desk = handIn;
        if (desk != null) {
          // It rides on its sale's line of the review list.
          desk.cardSold(local, incoming);
          return null;
        }
        notes.add(
          _Note(AuditAction.codeLateSale, table.name, uuid, {
            'count': 1,
            'invoice_no': incoming['sold_invoice_no'],
            'was_with': owner,
          }),
        );
        return null;
      }
      if (CodeLeases.soldElsewhere(local, incoming['sold_invoice_no']) &&
          // Told again (a row that rode along before an answer was lost, a
          // greeting's `sold`), noted once.
          !await CodeLeases.soldTwiceNoted(
            txn,
            local['id'],
            local['sold_invoice_no'],
            incoming['sold_invoice_no'],
          )) {
        notes.add(
          _Note(AuditAction.codeSoldTwice, table.name, uuid, {
            'invoice_no': local['sold_invoice_no'],
            'other_invoice_no': incoming['sold_invoice_no'],
          }),
        );
      }
    } else if (local['status'] == 'SOLD' &&
        (incoming['status'] == 'AVAILABLE' || incoming['status'] == 'VOID')) {
      // TAKEN OUT OF A SALE by a device that does not own the code (app
      // 1.4.3): only as part of that device's correction of the very sale
      // the code is on here (`CorrectionClaims.tookOut`) — in whatever
      // order the rows of the correction arrive. Never over another sale.
      final corrected = await CorrectionClaims.tookOut(
        txn,
        device,
        local,
        incoming,
        invoiceUuid: row.parents['invoice_id'],
      );
      if (corrected == null && !allSent) {
        return 'the correction of invoice ${local['sold_invoice_no']}';
      }
      if (corrected ?? false) {
        final restocked = incoming['status'] == 'AVAILABLE';
        await _takeCode(table, local, incoming, {
          // Back on the shelf as if it had never left — the main device's
          // shelf, whoever sold it: what the main device does itself
          // (`VoucherRepository.changeStatusIn`). Taken back as used, it
          // keeps the sale it was on, and its seller.
          if (restocked)
            for (final column in _saleColumns) column: null,
          if (restocked) 'reserved_device_id': '$hubNo',
          for (final column in const [
            'status',
            'status_changed_at',
            'status_note',
          ])
            if (incoming.containsKey(column)) column: incoming[column],
        });
        return null;
      }
    }
    await _line(table.name, uuid, SyncSchema.opUpdate, asSent: false);
    returned++;
    return null;
  }

  /// Writes [values] on the Hub's code row [local] as a change of the
  /// Hub's own making (the row is not what the device sent: every device
  /// gets it, the sender too).
  Future<void> _takeCode(
    SyncTable table,
    Map<String, Object?> local,
    Map<String, Object?> incoming,
    Map<String, Object?> values,
  ) async {
    final columns = await _mergeColumns(table.name);
    var mask = 0;
    for (final column in values.keys) {
      final index = columns.indexOf(column);
      if (index >= 0) mask |= 1 << SyncSchema.columnBit(index);
    }
    await txn.update(
      table.name,
      {
        ...values,
        'row_version': max(
              (local['row_version'] as int?) ?? 0,
              (incoming['row_version'] as int?) ?? 0,
            ) +
            1,
        'updated_at': nowMs,
        'device_id': '$hubNo',
      },
      where: 'rowid = ?',
      whereArgs: [local['@rowid']],
    );
    written++;
    touched.add(table.name);
    await _line(
      table.name,
      local['uuid']! as Uint8List,
      SyncSchema.opUpdate,
      cols: mask,
      asSent: false,
    );
  }

  /// Lines sold on the device whose product the Hub had deleted, until the
  /// line is in ([_insert]) — a row that waits is tried more than once.
  final Map<String, _Note> _soldDeleted = {};

  static const Set<String> _voidColumns = {
    'voided_at',
    'void_reason',
    'voided_by_user_id',
    'void_shift_id',
  };

  static const Set<String> _cancelColumns = {
    'cancelled_at',
    'cancel_reason',
    'cancelled_by_user_id',
  };

  Future<List<String>> _mergeColumns(String table) async =>
      merge[table] ??= await SyncSchema.mergeColumns(txn, table);

  Future<String?> _merge(
    SyncTable table,
    WireRow row,
    Map<String, Object?> incoming,
    Map<String, Object?> local,
  ) async {
    final uuid = local['uuid']! as Uint8List;
    final number = SyncSchema.tableNo[table.name]!;
    var theirs = WireRow.allColumns;
    if (!blind) {
      final lines = await SyncLines.of(
        txn,
        [
          {'tbl': number, 'row_uuid': uuid},
        ],
        after: cursor,
        device: device,
      );
      final about = lines[SyncLines.key(number, uuid)];
      // A device that sends a CHANGE of a row under the row's own uuid
      // HOLDS the row: it has seen the line that made it, whatever its
      // position says (app 1.4.3: before an epoch reconcile the position
      // means nothing, and every line here counts).
      theirs = about == null
          ? 0
          : row.cols != WireRow.allColumns && SyncTable.same(uuid, row.uuid)
              ? about.othersChanged
              : about.others;
    }
    // A REMOVED DEVICE DOES NOT CHANGE THE CATALOG (app 1.4.3): what it
    // changed on a product, a price, a customer the shop has counts as
    // changed here too, and later — the device's value "lost", is written
    // down as a conflict, and the owner puts it back if it is wanted.
    // A REPLACED OLD MAIN DEVICE (app 1.4.4) neither changes what only a
    // main device writes: settings, users, roles, units, currencies…
    final keepOurs = handIn != null &&
        (HandIn.catalog.contains(table.name) ||
            (handIn?.formerMain != null &&
                !SyncSchema.clientWritable.contains(table.name)));
    if (keepOurs) theirs = WireRow.allColumns;
    // A CLOSED SHIFT IS FINAL (app 2.0.0, chaos 23019), whatever the stamps
    // say: the open shift is only what it was before. (Opened by a clock that
    // ran ahead, closed after the clock was put right, the close looks older
    // — and a device cannot take its closed shift back as an open one.) A
    // shift's cash lines are counted by the close and by nothing else.
    // AN APPLIED (OR CANCELLED) STOCKTAKE IS FINAL (app 2.0.2) the same
    // way: a device's copy that is still open is an old copy.
    final closing = switch (table.name) {
      'shifts' => 'closed_at',
      'shift_cash' => 'counted_minor',
      'stocktakes' => 'applied_at',
      // A CANCELLED ORDER STAYS CANCELLED (app 2.0.6).
      'purchase_orders' => 'cancelled_at',
      _ => null,
    };
    final closedHere = closing != null &&
        local[closing] != null &&
        incoming.containsKey(closing) &&
        incoming[closing] == null;
    if (closing != null &&
        !keepOurs &&
        local[closing] == null &&
        incoming[closing] != null) {
      theirs = 0;
    }
    final sentAt = min(
      (incoming['updated_at'] as int?) ?? 0,
      nowMs + SyncReceiver.maxAhead.inMilliseconds,
    );
    final hubAt = (local['updated_at'] as int?) ?? 0;
    final clientIsLater = !keepOurs && sentAt > hubAt;
    final columns = await _mergeColumns(table.name);
    final diff = <String, Object?>{};
    final kept = <String, Object?>{};
    final replaced = <String, Object?>{};
    var mask = 0;
    // A column the device did not change and holds otherwise: the row here
    // is not the device's row (see `book` below).
    var older = false;
    // A VOID IS FINAL (app 2.0.0, chaos 21095 and 21168): nothing in the app
    // takes one back. A device that held the sale before it was voided here
    // — and changed something else on it later (an old main device that gave
    // it the place it was sold from) — sends the whole row in a reconcile:
    // its empty "voided" is an old copy, not a later change. (A purchase
    // likewise, app 2.0.1.)
    // (An order cancelled twice: the first word stands, and that is no
    // conflict anybody has to hear of.)
    final cancelledHere =
        table.name == 'purchase_orders' && local['cancelled_at'] != null;
    final voidedHere = const {'invoices', 'purchases'}.contains(table.name) &&
        local['voided_at'] != null &&
        incoming['voided_at'] == null;
    // A CUSTOMER MERGED INTO ANOTHER ONE STAYS SWITCHED OFF (app 2.0.4,
    // chaos 28018): a counter that never heard of the merge, and whose
    // clock ran ahead when it made the customer, sends its whole row in a
    // reconcile with a later stamp. Its "active" is an old copy. Only taking
    // the merge back switches such a customer on again. (A supplier
    // likewise, app 2.0.5.)
    final mergedAway = local['is_active'] == 0 &&
        incoming['is_active'] == 1 &&
        switch (table.name) {
          'customers' => await CustomerMergeRepository.isMergedAway(txn, uuid),
          'suppliers' => await SupplierMergeRepository.isMergedAway(txn, uuid),
          _ => false,
        };
    // THE SAME STAMPS, and a link that is empty there only: what it named
    // was deleted on that device, and the link went without a word (an old
    // main device that hands in: it had taken an import back, chaos 31765).
    // Here the row it names is still there — so is the link.
    final links = SyncSpec.references[table.name] ?? const <String, String>{};
    final sameStamps = [
      for (final column in const ['row_version', 'updated_at', 'device_id'])
        incoming.containsKey(column) &&
            SyncTable.same(local[column], incoming[column]),
    ].every((same) => same);
    for (var i = 0; i < columns.length; i++) {
      final column = columns[i];
      if (!incoming.containsKey(column)) continue;
      if (SyncTable.same(local[column], incoming[column])) continue;
      if (sameStamps && incoming[column] == null && links[column] != null) {
        older = true;
        continue;
      }
      if (closedHere ||
          voidedHere && _voidColumns.contains(column) ||
          cancelledHere && _cancelColumns.contains(column) ||
          mergedAway && column == 'is_active') {
        older = true;
        continue;
      }
      final bit = 1 << SyncSchema.columnBit(i);
      // Not changed by the device: its copy of the column is merely old.
      if (row.cols & bit == 0) {
        older = true;
        continue;
      }
      if (theirs & bit != 0) {
        if (!clientIsLater) {
          kept[column] = incoming[column];
          continue;
        }
        replaced[column] = local[column];
      }
      diff[column] = incoming[column];
      mask |= bit;
    }
    // A value another row here holds (a unique code): not taken.
    var taken = false;
    if (diff.isNotEmpty) {
      final book = <String, Object?>{};
      // EQUAL STAMPS MEAN EQUAL ROWS (app 1.4.3: a reconcile compares
      // stamps only). The device's stamps are taken only when the row
      // becomes the device's row; a column it holds older (a change it
      // has not seen that no line here names — the row came from another
      // log: a promote, a restore) makes it a row of two makings.
      if (theirs == 0 && !older) {
        // Nobody else touched the row since the device saw it: the Hub's
        // row becomes the device's, stamps and all.
        for (final column in const [
          'row_version',
          'updated_at',
          'device_id',
          'updated_by_user_id',
        ]) {
          if (incoming.containsKey(column)) book[column] = incoming[column];
        }
      } else {
        // A row of two devices' making: the Hub's from here on.
        book['row_version'] = max(
              (local['row_version'] as int?) ?? 0,
              (incoming['row_version'] as int?) ?? 0,
            ) +
            1;
        book['updated_at'] = max(hubAt, sentAt);
        // (An expense stays its maker's: its stamp is all that says which
        // device recorded it — `ExpenseRepository.update`.)
        book['device_id'] =
            table.name == 'expenses' ? local['device_id'] : '$hubNo';
        if (incoming.containsKey('updated_by_user_id')) {
          book['updated_by_user_id'] = incoming['updated_by_user_id'];
        }
      }
      for (var attempt = 0; diff.isNotEmpty || taken; attempt++) {
        if (taken) {
          // EQUAL STAMPS MEAN EQUAL ROWS, here too (app 2.0.0, chaos 22073):
          // this row keeps a value the device's does not have, so it is the
          // main device's from here on, newer than both.
          book['row_version'] = max(
                (local['row_version'] as int?) ?? 0,
                (incoming['row_version'] as int?) ?? 0,
              ) +
              1;
          book['updated_at'] = max(hubAt, sentAt);
          if (local.containsKey('device_id')) {
            book['device_id'] =
                table.name == 'expenses' ? local['device_id'] : '$hubNo';
          }
        }
        try {
          await txn.update(
            table.name,
            {...diff, ...book},
            where: 'rowid = ?',
            whereArgs: [local['@rowid']],
          );
          break;
        } on DatabaseException catch (error) {
          final column = SyncTable.uniqueColumn(table.name, '$error');
          if (column == null || attempt > 3 || !diff.containsKey(column)) {
            rethrow;
          }
          // Taken by another row: this one keeps what the Hub had.
          notes.add(
            _Note(AuditAction.syncDuplicate, table.name, uuid, {
              'names': '$column: ${diff[column]}',
              'column': column,
              'value': _plain(diff[column]),
            }),
          );
          final index = columns.indexOf(column);
          if (index >= 0) mask &= ~(1 << SyncSchema.columnBit(index));
          diff.remove(column);
          taken = true;
        }
      }
    }
    if (kept.isNotEmpty || replaced.isNotEmpty) {
      notes.add(
        _Note(AuditAction.syncConflict, table.name, uuid, {
          'names': [...kept.keys, ...replaced.keys].join(', '),
          // Changed on a device that had been removed: not applied.
          if (keepOurs) 'handin': 1,
          if (kept.isNotEmpty) 'kept': kept.keys.toList(),
          if (replaced.isNotEmpty) 'replaced': replaced.keys.toList(),
          // What lost, for whoever wants it back.
          'lost': {
            for (final MapEntry(:key, :value) in kept.entries)
              key: _plain(value),
            for (final MapEntry(:key, :value) in replaced.entries)
              key: _plain(value),
          },
        }),
      );
    }
    if (table.name == 'invoices' && incoming['voided_at'] != null) {
      // The void a device had asked the invoice for has arrived (app
      // 1.4.3) — a voided invoice is nobody's to correct any more.
      await CorrectionClaims.done(txn, CorrectionClaims.invoice, uuid);
    }
    if (table.name == 'purchases' && incoming['voided_at'] != null) {
      await CorrectionClaims.done(txn, CorrectionClaims.purchase, uuid);
    }
    final same = SyncTable.same(uuid, row.uuid) && await _asSent(table, row);
    if (diff.isNotEmpty || taken) {
      written++;
      touched.add(table.name);
      await _line(
        table.name,
        uuid,
        SyncSchema.opUpdate,
        cols: mask,
        asSent: same,
      );
      handIn?.merged(table.name, local, diff);
    } else if (!same && theirs == 0) {
      // Nothing to write, and yet the device holds something else (another
      // uuid for the same thing, a value the Hub could not take): nobody
      // else's line would tell it, so the Hub says the row again.
      await _line(table.name, uuid, SyncSchema.opUpdate, asSent: false);
      returned++;
    }
    return null;
  }

  static Object? _plain(Object? value) =>
      value is Uint8List ? SyncSchema.uuidText(value) : value;

  /// The Hub does not keep [row]: its [parent] was deleted here. The
  /// device is told to delete it too, and the audit log keeps what it was.
  Future<String?> _drop(SyncTable table, WireRow row, String parent) async {
    await _tombstone(
      table.name,
      row.uuid,
      version: ((row.values['row_version'] as int?) ?? 0) + 1,
      by: hubNo,
    );
    await _line(table.name, row.uuid, SyncSchema.opDelete, asSent: false);
    dropped++;
    notes.add(
      _Note(AuditAction.syncDropped, table.name, null, {
        'names': '${table.name} / $parent',
        'parent': parent,
        'row': {
          for (final MapEntry(:key, :value) in row.values.entries)
            if (value != null &&
                !SyncSchema.bookkeepingColumns.contains(key) &&
                value is! Uint8List)
              key: value,
        },
      }),
    );
    return null;
  }

  /// A row of a REMOVED device that could not be written even when the
  /// device had sent everything ([why]: what this database said): it is not
  /// kept waiting for a device that will never come again — the audit log
  /// keeps what it was (app 1.4.3).
  void unplaced(WireRow row, String? why) {
    dropped++;
    notes.add(
      _Note(AuditAction.syncDropped, row.table, null, {
        'names': row.table,
        'why': why,
        'unplaced': 1,
        'row': {
          for (final MapEntry(:key, :value) in row.values.entries)
            if (value != null &&
                !SyncSchema.bookkeepingColumns.contains(key) &&
                value is! Uint8List)
              key: value,
        },
      }),
    );
  }

  Future<String?> _delete(SyncTable table, WireRow row) async {
    final local = await _find(table, row);
    if (local == null) {
      // An invoice a hand-in deleted that is not here (app 1.4.4): should
      // it come later, the owner is told then ([_insert]).
      if (table.name == 'invoices') handIn?.deleteAbsent(row.uuidHex);
      return null;
    }
    final uuid = local['uuid']! as Uint8List;
    final rowid = local['@rowid'];

    Future<String?> back() async {
      await _line(table.name, uuid, SyncSchema.opUpdate, asSent: false);
      returned++;
      await _sayAgainWhatPointsAt(table.name, local['id']);
      return null;
    }

    // …NOR deletes it (app 1.4.4) — and is not told so either.
    if (handIn?.formerMain != null &&
        !SyncSchema.clientWritable.contains(table.name)) {
      returned++;
      return null;
    }
    if (!SyncSpec.clientDeletable.contains(table.name)) {
      // AN INVOICE THE DEVICE DELETED (a replaced old main device, while
      // it was away — app 1.4.4): it is kept here, and the owner is told,
      // with the returns that went with the delete there.
      if (table.name == 'invoices') handIn?.deleteKept(local);
      return back();
    }
    // THE DEVICE'S OWN COPY of a product the Hub holds under another uuid
    // (two devices made it while apart — app 1.4.3, `ProductRevival`): the
    // copy is gone, as the Hub asked; the Hub's product is not the
    // device's to delete by that.
    if (table.name == 'products' && !SyncTable.same(uuid, row.uuid)) {
      return null;
    }
    // A REMOVED DEVICE DELETES NOTHING OF THE CATALOG (app 1.4.3) — and is
    // not told so: nothing is sent to it any more.
    if (handIn != null && HandIn.catalog.contains(table.name)) {
      returned++;
      return null;
    }
    if (table.name == 'products' && await _productInUse(local['id']! as int)) {
      // What the app itself does with a product that has a history: it is
      // switched off, not deleted (`ProductRepository.delete`).
      if (local['is_active'] != 0) {
        final columns = await _mergeColumns(table.name);
        await txn.rawUpdate(
          'UPDATE products SET is_active = 0, '
          'row_version = COALESCE(row_version, 0) + 1, '
          'updated_at = ${SyncSchema.shopNowSql}, device_id = ? '
          'WHERE rowid = ?',
          ['$hubNo', rowid],
        );
        await _line(
          table.name,
          uuid,
          SyncSchema.opUpdate,
          cols: 1 << SyncSchema.columnBit(columns.indexOf('is_active')),
          asSent: false,
        );
        written++;
        touched.add(table.name);
        returned++;
        await _sayAgainWhatPointsAt(table.name, local['id']);
        // DELETED ON THE DEVICE, SOLD ELSEWHERE: the owner may want it on
        // sale again, or is glad to know why it is still there.
        notes.add(_Note(AuditAction.syncProductKept, table.name, uuid, {}));
        return null;
      }
      return back();
    }
    final keySql = SyncSchema.naturalKeySql[table.name];
    String? natural;
    if (keySql != null) {
      final rows = await txn.rawQuery(
        'SELECT ${keySql.replaceAll('OLD.', 't.')} AS k '
        'FROM "${table.name}" t WHERE t.rowid = ?',
        [rowid],
      );
      natural = rows.isEmpty ? null : rows.first['k'] as String?;
    }
    try {
      await txn.rawDelete(
        'DELETE FROM "${table.name}" WHERE rowid = ?',
        [rowid],
      );
    } on DatabaseException {
      // Something here still needs it.
      return back();
    }
    // Rows that went along (ON DELETE CASCADE) may be in the id cache.
    _ids.clear();
    // What the product was, for the day it is made again (app 1.4.3).
    if (table.name == 'products') await revival.remember(local);
    handIn?.deleted(table.name, local);
    await _tombstone(
      table.name,
      uuid,
      version: ((local['row_version'] as int?) ?? 0) + 1,
      by: device,
      naturalKey: natural,
    );
    await _line(
      table.name,
      uuid,
      SyncSchema.opDelete,
      asSent: SyncTable.same(uuid, row.uuid),
    );
    written++;
    touched.add(table.name);
    return null;
  }

  /// THE DEVICE DELETED A ROW THE HUB KEEPS (row [id] of [table]). On the
  /// device that delete took along every row that lives with the row (ON
  /// DELETE CASCADE: the packages of a product, their prices) and emptied
  /// every link to it (an audit line's product) — none of which left a
  /// line there, and none of which the Hub's log would ever say again: the
  /// row would come back alone. So, AFTER the row itself, the Hub says
  /// again every row here that points at it and that the device will not
  /// be sent anyway (nobody else has changed it since the device last
  /// asked): what went along comes back, with what pointed at THAT, and the
  /// emptied links are filled again. For every other device these lines
  /// change nothing.
  ///
  /// (What the device has never seen — the sale of the product that made
  /// the Hub keep it — is not said again: it is on its way already, and
  /// waits on the device for the row.)
  Future<void> _sayAgainWhatPointsAt(
    String table,
    Object? id, [
    Set<String>? seen,
  ]) async {
    if (id is! int) return;
    seen ??= {};
    if (!seen.add('$table:$id')) return;
    // "…and is not on its way to the device": no line after the device's
    // position that somebody else wrote.
    final unsaid = blind
        ? ''
        : ' AND NOT EXISTS (SELECT 1 FROM change_log c WHERE c.tbl = ? '
            'AND c.row_uuid = t.uuid AND c.seq > ? '
            'AND (c.device_no IS NULL OR c.device_no != ?))';

    Future<void> say(String child, String where, List<Object?> args,
        {required bool goesAlong}) async {
      final number = SyncSchema.tableNo[child];
      if (number == null) return;
      final hasId = (await _table(child)).columns.contains('id');
      final rows = await txn.rawQuery(
        'SELECT t.uuid, ${hasId ? 't.id' : 'NULL'} AS id FROM "$child" t '
        'WHERE $where AND t.uuid IS NOT NULL$unsaid ORDER BY t.rowid',
        [...args, if (!blind) ...[number, cursor, device]],
      );
      for (final row in rows) {
        await _line(
          child,
          row['uuid']! as Uint8List,
          SyncSchema.opUpdate,
          asSent: false,
        );
        returned++;
        // What went with it took its own rows along.
        if (goesAlong) await _sayAgainWhatPointsAt(child, row['id'], seen);
      }
    }

    for (final MapEntry(key: child, value: links)
        in SyncSpec.references.entries) {
      for (final MapEntry(key: column, value: parent) in links.entries) {
        if (parent != table) continue;
        await say(
          child,
          't."$column" = ?',
          [id],
          goesAlong: (await _table(child)).cascade.contains(column),
        );
      }
    }
    // The audit lines ABOUT the row (`entity_id` of its `entity_type`).
    for (final MapEntry(key: type, value: parent)
        in SyncSpec.auditEntityTables.entries) {
      if (parent != table) continue;
      await say(
        'audit_log',
        't.entity_type = ? AND t."${SyncSpec.auditEntityColumn}" = ?',
        [type, id],
        goesAlong: false,
      );
    }
  }

  Future<bool> _productInUse(int id) async {
    final rows = await txn.rawQuery(
      'SELECT EXISTS('
      'SELECT 1 FROM invoice_items WHERE product_id = ? UNION ALL '
      'SELECT 1 FROM voucher_batches WHERE product_id = ? UNION ALL '
      'SELECT 1 FROM customer_accounts WHERE default_product_id = ? UNION ALL '
      'SELECT 1 FROM stock_movements WHERE product_id = ? UNION ALL '
      'SELECT 1 FROM archived_stock WHERE product_id = ? UNION ALL '
      'SELECT 1 FROM purchase_items WHERE product_id = ? UNION ALL '
      'SELECT 1 FROM purchase_order_items WHERE product_id = ? UNION ALL '
      'SELECT 1 FROM stock_transfer_items WHERE product_id = ? UNION ALL '
      'SELECT 1 FROM stocktake_lines WHERE product_id = ?) AS used',
      [id, id, id, id, id, id, id, id, id],
    );
    return rows.first['used'] == 1;
  }

  // ---- After the rows ------------------------------------------------------

  /// A SALE ON CREDIT MADE OFFLINE STANDS, whatever the customer owes by
  /// now — the goods have left the shop. When it takes a customer past the
  /// limit the owner set, the audit log says so.
  Future<void> checkLimits() async {
    for (final customer in _owing) {
      final rows = await txn.rawQuery(
        'SELECT c.uuid, c.name, c.credit_limit_base_minor AS credit_limit, '
        '(SELECT COALESCE(SUM(d.direction * d.amount_base_minor), 0) '
        'FROM debt_transactions d WHERE d.customer_id = c.id) AS balance '
        'FROM customers c WHERE c.id = ?',
        [customer],
      );
      if (rows.isEmpty) continue;
      final limit = rows.first['credit_limit'] as int?;
      final balance = (rows.first['balance'] as int?) ?? 0;
      if (limit == null || balance <= limit) continue;
      notes.add(
        _Note(
          AuditAction.syncOverLimit,
          'customers',
          rows.first['uuid'] as Uint8List?,
          {
            'customer': rows.first['name'],
            'new_balance': balance,
            'limit': limit,
          },
        ),
      );
    }
  }

  /// A PAYMENT TAKEN OFFLINE STANDS — the money is in the drawer. When the
  /// customer owed less by then than the device knew (another device had
  /// taken the same debt, app 1.4.6), the owner is told how much of it was
  /// too much, once per payment. What the cashier KNEW was too much (the
  /// receipt itself says so: more than its own "balance before") is no
  /// question, nor is a credit the customer has from something else.
  Future<void> checkOverpaid() async {
    for (final MapEntry(key: customer, value: payments)
        in _payments.entries) {
      final rows = await txn.rawQuery(
        'SELECT c.uuid, c.name, '
        '(SELECT COALESCE(SUM(d.direction * d.amount_base_minor), 0) '
        'FROM debt_transactions d WHERE d.customer_id = c.id) AS balance '
        'FROM customers c WHERE c.id = ?',
        [customer],
      );
      if (rows.isEmpty) continue;
      final balance = (rows.first['balance'] as int?) ?? 0;
      if (balance >= 0) continue;
      // The credit there is now, less what was credit knowingly.
      var tooMuch = -balance;
      final counted =
          <({Uint8List uuid, int amount, int before, Object? no})>[];
      for (final payment in payments) {
        final undone = await txn.rawQuery(
          'SELECT 1 FROM debt_transactions t '
          'JOIN debt_transactions rv ON rv.reverses_id = t.id '
          'WHERE t.uuid = ? LIMIT 1',
          [payment.uuid],
        );
        if (undone.isNotEmpty) continue;
        counted.add(payment);
        tooMuch -= _knownExtra(payment.amount, payment.before);
      }
      for (final payment in counted.reversed) {
        if (tooMuch <= 0) break;
        final most =
            payment.amount - _knownExtra(payment.amount, payment.before);
        final extra = tooMuch < most ? tooMuch : most;
        if (extra <= 0) continue;
        tooMuch -= extra;
        notes.add(
          _Note(
            AuditAction.syncOverpaid,
            'customers',
            rows.first['uuid'] as Uint8List?,
            {
              'customer': rows.first['name'],
              'amount': extra,
              'paid': payment.amount,
              'new_balance': balance,
              'receipt_no': payment.no,
              'payment': SyncSchema.uuidText(payment.uuid),
            },
          ),
        );
      }
    }
  }

  /// How much of a payment of [amount] was more than the balance [before] it
  /// — said on its receipt, so the cashier knew.
  static int _knownExtra(int amount, int before) {
    final owed = before > 0 ? before : 0;
    return amount > owed ? amount - owed : 0;
  }

  static const Map<String, String> _entityTypes = {
    'customers': 'customer',
    'products': 'product',
    'invoices': 'invoice',
    'expenses': 'expense',
    'shifts': 'shift',
    'invoice_returns': 'return',
    'voucher_codes': 'code',
  };

  Future<void> writeNotes() async {
    if (notes.isEmpty) return;
    final audit = AuditRepository(txn);
    final named = await txn.query(
      'devices',
      columns: ['name'],
      where: 'device_no = ?',
      whereArgs: [device],
      limit: 1,
    );
    final deviceName =
        named.isEmpty ? null : named.first['name'] as String?;
    for (final note in notes) {
      final type = _entityTypes[note.table];
      int? id;
      String? name;
      int? productId;
      final uuid = note.uuid;
      if (uuid != null) {
        final table = await _table(note.table);
        final rows = await txn.rawQuery(
          'SELECT rowid AS "@rowid", * FROM "${note.table}" WHERE uuid = ? '
          'LIMIT 1',
          [uuid],
        );
        if (rows.isNotEmpty) {
          if (type != null) id = rows.first['id'] as int?;
          if (table.columns.contains('name')) {
            name = rows.first['name'] as String?;
          } else if (note.table == 'settings') {
            // A setting a replaced old main device changed (app 1.4.4): by
            // its key.
            name = rows.first['key'] as String?;
          }
          if (note.table == 'products') {
            productId = id;
          } else if (note.table == 'voucher_codes' ||
              note.table == 'invoice_items') {
            // A card code, a line of a sale: named by its product.
            productId = rows.first['product_id'] as int?;
            if (productId != null) {
              final product = await txn.query(
                'products',
                columns: ['name'],
                where: 'id = ?',
                whereArgs: [productId],
                limit: 1,
              );
              name = product.isEmpty ? null : product.first['name'] as String?;
            }
          }
        }
      }
      final line = await audit.log(
        note.action,
        entityType: type ?? 'sync',
        entityId: id,
        productId: productId,
        productName: productId == null ? null : name,
        details: {
          'table': note.table,
          // Which row, for whoever puts the other value back
          // (`ReviewList`).
          'row': uuid == null ? null : SyncSchema.uuidText(uuid),
          'device': device,
          'device_name':
              deviceName == null || deviceName.isEmpty ? null : deviceName,
          // A customer's name is shown from its own key.
          'label': productId != null || note.details.containsKey('customer')
              ? null
              : name,
          ...note.details,
        },
      );
      if (ReviewList.kinds.contains(note.action)) {
        await ReviewList.open(txn, line);
      }
    }
  }
}
