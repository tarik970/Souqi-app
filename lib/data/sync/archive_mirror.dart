import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../domain/models/voucher.dart' show AuditAction;
import '../db/sync_schema.dart';
import '../repositories/year_archive_repository.dart';
import 'correction_claims.dart';
import 'sync_reader.dart';
import 'sync_spec.dart';
import 'sync_store.dart';

/// Why a counter cannot go on removing an archived year right now.
enum MirrorWait {
  /// It has not taken everything the main device has since it last sent
  /// something: what it may remove is only known then.
  sync,

  /// What is left of the year has a line this device has not sent yet.
  unsent,
}

/// What one [ArchiveMirror.step] did.
class MirrorStep {
  const MirrorStep({this.removed = 0, this.finished = false, this.wait});

  /// Nothing to do: no archived year waits on this device.
  static const MirrorStep idle = MirrorStep();

  /// Invoices of an archived year removed from this device by this step.
  final int removed;

  /// An archived year is done on this device: its days are the main
  /// device's now.
  final bool finished;
  final MirrorWait? wait;

  /// Whether the next step has something to do right away.
  bool get more => removed > 0 || finished;
}

/// AN ARCHIVED YEAR ON A DEVICE THAT IS NOT THE MAIN DEVICE (app 1.4.3,
/// docs/sync-design.md §12).
///
/// The main device archives a year (`YearArchiveRepository`): the archive run
/// and its `archived_days` travel like any row; the invoices it removed do
/// NOT (they went while the sync triggers stood still — one record for the
/// period, not one per invoice). A counter still holds its copy of those
/// invoices, and must get rid of it WITHOUT A DAY EVER BEING COUNTED TWICE
/// OR NOT AT ALL, while the cashier goes on selling.
///
/// THE ONE RULE STAYS THE ONE RULE, ON EVERY DEVICE, AT EVERY MOMENT: the
/// invoices in the database plus the rows of `archived_days` are the whole
/// truth of this device. So:
///
/// - WHILE THIS DEVICE HOLDS INVOICES OF THE RUN'S PERIOD, the main device's
///   `archived_days` of that run are not written into the table: they are
///   PUT ASIDE ([stashPrefix], this device's own `sync_state`) — the days
///   are still counted from the invoices here. A device that holds none
///   (a new device; a run of a period it knows nothing of) takes the rows as
///   they come.
/// - WHEN THE RUN IS COMPLETE and this device has taken everything the main
///   device has ([atHead]), it removes its copy THE WAY THE MAIN DEVICE DID:
///   chunk by chunk, each chunk folded into its own `archived_days` in the
///   transaction that deletes it (`YearArchiveRepository.foldChunk`, with
///   the sync triggers standing still — nothing of this is a change to
///   send). Killed between two chunks, it goes on where it was.
/// - WHEN NOTHING IS LEFT, the days it folded itself are replaced by the
///   main device's (one small transaction): from then on the table is the
///   main device's, row for row.
///
/// WHAT IS NEVER REMOVED: an invoice with a line this device has not sent
/// ([_busy]) — the run waits for it —, and a LATE SALE: one that reached the
/// main device after the archive of its year had begun. The main device
/// keeps such a sale as an ordinary invoice (it is in no archive file and in
/// no archived day), says so in the audit log (`SYNC_LATE_SALE`, with the
/// runs it came too late for) and in the owner's review list; every device
/// reads that line and leaves the invoice alone ([lateIds]).
///
/// A backup made half way holds invoices and folded days that add up (what
/// was put aside is not in a backup): restored anywhere, nothing is twice.
class ArchiveMirror {
  ArchiveMirror(this._db);

  final Database _db;

  /// `sync_state`: "cursor:pushed" as they were when this device last took
  /// the END of the main device's log ([pulled], [atHead]).
  static const String headKey = 'arch:head';

  /// `sync_state`: `arch:t:<run uuid>:<day>` → a row of `archived_days` of
  /// the main device's, put aside (JSON, as it travelled).
  static const String stashPrefix = 'arch:t:';

  /// `sync_state`: `arch:own:<run uuid>:<day>` → 1: a day this device made
  /// while folding its own copy (the main device had sent none for it).
  static const String ownPrefix = 'arch:own:';

  /// `sync_state`: `arch:run:<run uuid>` → 'd': the run is done here.
  static const String runPrefix = 'arch:run:';

  static const String _done = 'd';

  static String _day(Object? day) => '${day ?? 0}'.padLeft(15, '0');

  // ---- What came down (hooks of `SyncApplier`) ----------------------------

  /// A batch of the main device's was applied (in its transaction): whether
  /// this device now stands at the end of the main device's log.
  static Future<void> pulled(Transaction txn, SyncBatch batch) async {
    final store = SyncStore(txn);
    // Rows that came down OUTSIDE the log (a reconcile hands them to the
    // applier without moving this device's position): where this device
    // stands is not known until it has pulled again.
    final outside = batch.upTo == batch.from && batch.rows.isNotEmpty;
    if (!batch.reachesHead || outside) {
      if (await store.read(headKey) != null) await store.write(headKey, null);
      return;
    }
    await store.write(
      headKey,
      '${batch.upTo}:${await store.readInt(SyncStore.pushed)}',
    );
  }

  /// WHETHER THIS DEVICE HAS EVERYTHING THE MAIN DEVICE HAD when it last
  /// answered — and has sent nothing since that the main device may have
  /// answered with a line this device has not read (a late sale is noted in
  /// the transaction that receives it). Nothing waits for a row either.
  static Future<bool> atHead(DatabaseExecutor db) async {
    final store = SyncStore(db);
    final stamp = await store.read(headKey);
    if (stamp is! String) return false;
    final now = '${await store.readInt(SyncStore.cursor)}:'
        '${await store.readInt(SyncStore.pushed)}';
    if (stamp != now) return false;
    return await store.pendingCount() == 0;
  }

  /// A row of `archived_days` came down: true = it was PUT ASIDE (this
  /// device still counts the days of that run from its own invoices), and
  /// the applier writes nothing.
  static Future<bool> divert(Transaction txn, WireRow row) async {
    if (row.table != 'archived_days' || row.deleted) return false;
    final runHex = row.parents['archive_id'];
    final uuid = SyncSchema.uuidFromText(runHex);
    if (runHex == null || uuid == null) return false;
    final runs = await txn.rawQuery(
      'SELECT range_from, range_to FROM archive_runs WHERE uuid = ? LIMIT 1',
      [uuid],
    );
    // The run is not here yet: the row waits for it, as any row would.
    if (runs.isEmpty) return false;
    final store = SyncStore(txn);
    final key = '$stashPrefix$runHex:${_day(row.values['day_start'])}';
    final holds = await store.read('$runPrefix$runHex') != _done &&
        (await txn.rawQuery(
          'SELECT 1 FROM invoices WHERE created_at >= ? AND created_at < ? '
          'LIMIT 1',
          [runs.first['range_from'], runs.first['range_to']],
        ))
            .isNotEmpty;
    if (!holds) {
      // Written as it is — and an older one of the same day that was put
      // aside must not come back over it.
      if (await store.read(key) != null) await store.write(key, null);
      return false;
    }
    await store.write(key, jsonEncode(row.toJson()));
    return true;
  }

  // ---- What came up (hooks of `SyncReceiver`, on the main device) ---------

  /// AN INVOICE THE MAIN DEVICE DOES NOT HAVE arrived from a device, dated
  /// [createdAt]: null when no archive covers that moment; otherwise what
  /// the `SYNC_LATE_SALE` line says — with the runs it came too late for,
  /// begun or finished (a run takes what the main device had when it began).
  ///
  /// `take` false: the device did not MAKE this invoice now, it CHANGED one
  /// the main device once had (`WireRow.cols` says which columns) — the
  /// archive took that invoice as it was, and it does not come back: the
  /// change is not taken (`kept: 0`), the owner is told, and the device
  /// drops its copy when it follows the archive.
  static Future<({bool take, Map<String, Object?> note})?> judge(
    DatabaseExecutor db,
    WireRow row,
    Map<String, Object?> incoming,
  ) async {
    final at = incoming['created_at'];
    if (at is! int) return null;
    final runs = await db.rawQuery(
      'SELECT uuid, label FROM archive_runs '
      'WHERE range_from <= ? AND range_to > ? ORDER BY id',
      [at, at],
    );
    if (runs.isEmpty) return null;
    final take = row.cols == WireRow.allColumns;
    return (
      take: take,
      note: {
        'runs': [for (final run in runs) SyncSchema.uuidText(run['uuid'])],
        'year': runs.last['label'],
        'invoice_no': incoming['invoice_no'],
        'at': at,
        'amount': incoming['total_base_minor'],
        if (incoming['voided_at'] != null) 'voided': 1,
        if (!take) ...{'kept': 0, 'invoice': row.uuidHex},
      },
    );
  }

  /// Whether the audit log of this device says that the invoice [uuidHex]
  /// came too late for an archive and was kept.
  static Future<bool> isLate(DatabaseExecutor db, String uuidHex) async {
    final lines = await db.rawQuery(
      'SELECT details FROM audit_log WHERE action = ?',
      [AuditAction.syncLateSale.db],
    );
    for (final line in lines) {
      final text = line['details'];
      if (text is! String || !text.contains(uuidHex)) continue;
      try {
        final details = jsonDecode(text);
        if (details is Map &&
            details['kept'] != 0 &&
            details['row'] == uuidHex) {
          return true;
        }
      } on FormatException {
        continue;
      }
    }
    return false;
  }

  /// Whether an archive was begun on this (the main) device AFTER the line
  /// [cursor] of its log — a device that had only read up to there did not
  /// know of it. An invoice such a device points at and that is not here
  /// went with that archive: nothing waits for it.
  static Future<bool> archivedSince(DatabaseExecutor db, int cursor) async =>
      (await db.rawQuery(
        'SELECT 1 FROM change_log WHERE tbl = ? AND seq > ? LIMIT 1',
        [SyncSchema.tableNo['archive_runs'], cursor],
      ))
          .isNotEmpty;

  // ---- Which invoices a run does not take ---------------------------------

  /// The invoices HERE that came too late for the run [runHex] (and were
  /// kept): the ids. Read from the audit log, which every device has.
  static Future<Set<int>> lateIds(DatabaseExecutor db, String runHex) async {
    final lines = await db.rawQuery(
      'SELECT details FROM audit_log WHERE action = ?',
      [AuditAction.syncLateSale.db],
    );
    final ids = <int>{};
    for (final line in lines) {
      final text = line['details'];
      if (text is! String || !text.contains(runHex)) continue;
      final Object? details;
      try {
        details = jsonDecode(text);
      } on FormatException {
        continue;
      }
      if (details is! Map || details['kept'] == 0) continue;
      final runs = details['runs'];
      if (runs is! List || !runs.contains(runHex)) continue;
      final uuid = SyncSchema.uuidFromText(details['row'] as String?);
      if (uuid == null) continue;
      final rows = await db.rawQuery(
        'SELECT id FROM invoices WHERE uuid = ? LIMIT 1',
        [uuid],
      );
      if (rows.isNotEmpty) ids.add(rows.first['id']! as int);
    }
    return ids;
  }

  /// MAIN DEVICE: the invoices of [from]–[to] a device holds the claim of
  /// (`claim:inv:<uuid>`, `CorrectionClaims`) — it may be voiding or
  /// returning one right now, offline. The archive leaves them alone until
  /// the correction has arrived (or the claim ended) and takes them then:
  /// a return never arrives for an invoice that is no longer here.
  static Future<Set<int>> claimedIds(
    DatabaseExecutor db,
    int from,
    int to,
  ) async {
    const prefix = '${CorrectionClaims.prefix}${CorrectionClaims.invoice}:';
    final claims = await SyncStore(db).readPrefix(prefix);
    if (claims.isEmpty) return const {};
    final uuids = [
      for (final key in claims.keys)
        ?SyncSchema.uuidFromText(key.substring(prefix.length)),
    ];
    if (uuids.isEmpty) return const {};
    final rows = await db.rawQuery(
      'SELECT id FROM invoices WHERE created_at >= ? AND created_at < ? '
      'AND uuid IN (${List.filled(uuids.length, '?').join(', ')})',
      [from, to, ...uuids],
    );
    return {for (final row in rows) row['id']! as int};
  }

  /// [lateIds] of the run with this database's id [runId].
  static Future<Set<int>> lateIdsOf(DatabaseExecutor db, int runId) async {
    final rows = await db.rawQuery(
      'SELECT uuid FROM archive_runs WHERE id = ? LIMIT 1',
      [runId],
    );
    if (rows.isEmpty || rows.first['uuid'] == null) return const {};
    return lateIds(db, SyncSchema.uuidText(rows.first['uuid']));
  }

  /// The invoices of [from]–[to] about which this device still has
  /// something to send: the invoice itself, a line of it, a return of it or
  /// a line of that, its ledger entry, a card sold on it. From the unsent
  /// lines to the invoices — a counter's log is short.
  static Future<Set<int>> _busy(DatabaseExecutor db, int from, int to) async {
    if ((await db.rawQuery('SELECT 1 FROM change_log LIMIT 1')).isEmpty) {
      return const {};
    }
    int no(String table) => SyncSchema.tableNo[table]!;
    final rows = await db.rawQuery(
      'SELECT i.id FROM invoices i WHERE i.created_at >= ? '
      'AND i.created_at < ? AND i.id IN ('
      'SELECT v.id FROM change_log c JOIN invoices v ON v.uuid = c.row_uuid '
      'WHERE c.tbl = ${no('invoices')} '
      'UNION SELECT t.invoice_id FROM change_log c '
      'JOIN invoice_items t ON t.uuid = c.row_uuid '
      'WHERE c.tbl = ${no('invoice_items')} '
      'UNION SELECT r.invoice_id FROM change_log c '
      'JOIN invoice_returns r ON r.uuid = c.row_uuid '
      'WHERE c.tbl = ${no('invoice_returns')} '
      'UNION SELECT r.invoice_id FROM change_log c '
      'JOIN invoice_return_items x ON x.uuid = c.row_uuid '
      'JOIN invoice_returns r ON r.id = x.return_id '
      'WHERE c.tbl = ${no('invoice_return_items')} '
      'UNION SELECT d.invoice_id FROM change_log c '
      'JOIN debt_transactions d ON d.uuid = c.row_uuid '
      'WHERE c.tbl = ${no('debt_transactions')} '
      'UNION SELECT r.invoice_id FROM change_log c '
      'JOIN debt_transactions d ON d.uuid = c.row_uuid '
      'JOIN invoice_returns r ON r.id = d.return_id '
      'WHERE c.tbl = ${no('debt_transactions')} '
      'UNION SELECT k.invoice_id FROM change_log c '
      'JOIN voucher_codes k ON k.uuid = c.row_uuid '
      'WHERE c.tbl = ${no('voucher_codes')})',
      [from, to],
    );
    return {for (final row in rows) row['id']! as int};
  }

  // ---- The counter's own removal ------------------------------------------

  /// ONE STEP — one short transaction, so a sale saved meanwhile waits a
  /// moment at most: up to [limit] invoices of the oldest finished archive
  /// this device has not followed yet are folded and removed; or, when none
  /// is left, the run is finished here. Does nothing on a device that is
  /// not a counter.
  Future<MirrorStep> step({int limit = YearArchiveRepository.chunkSize}) =>
      _db.transaction((txn) async {
        final state = await txn.query(
          'local_state',
          columns: ['role'],
          where: 'id = 1',
          limit: 1,
        );
        if (state.isEmpty || state.first['role'] != 'C') return MirrorStep.idle;
        final store = SyncStore(txn);
        final done = await store.readPrefix(runPrefix);
        final runs = await txn.rawQuery(
          'SELECT id, uuid, range_from, range_to FROM archive_runs '
          'WHERE completed_at IS NOT NULL AND uuid IS NOT NULL '
          'ORDER BY completed_at, id',
        );
        for (final run in runs) {
          final hex = SyncSchema.uuidText(run['uuid']);
          if (done['$runPrefix$hex'] == _done) continue;
          // What this device may remove is known only when it has read
          // everything the main device wrote (the days, the late sales).
          if (!await atHead(txn)) return const MirrorStep(wait: MirrorWait.sync);
          final id = run['id']! as int;
          final from = run['range_from']! as int;
          final to = run['range_to']! as int;
          final late = await lateIds(txn, hex);
          final busy = await _busy(txn, from, to);
          final stash = await store.readPrefix('$stashPrefix$hex:');
          final removed = await YearArchiveRepository.foldChunk(
            txn,
            runId: id,
            from: from,
            to: to,
            baseDecimals: await YearArchiveRepository.baseDecimalsOf(txn),
            limit: limit,
            keep: {...late, ...busy},
            quiet: true,
            newDay: (day) => _ownDay(txn, store, id, hex, day, stash),
          );
          if (removed > 0) return MirrorStep(removed: removed);
          if (busy.difference(late).isNotEmpty) {
            return const MirrorStep(wait: MirrorWait.unsent);
          }
          await _finish(txn, store, id, hex, stash);
          return const MirrorStep(finished: true);
        }
        return MirrorStep.idle;
      });

  /// [step] after [step] until nothing more can be done now. [alive]: whether
  /// anybody is still there to go on for; [publish]: how many invoices went
  /// so far. Returns how many went, and why it stopped (null = all done).
  Future<({int removed, MirrorWait? wait})> run({
    int limit = YearArchiveRepository.chunkSize,
    bool Function()? alive,
    void Function(int removed)? publish,
  }) async {
    var removed = 0;
    while (true) {
      final did = await step(limit: limit);
      removed += did.removed;
      if (did.removed > 0) publish?.call(removed);
      if (!did.more) return (removed: removed, wait: did.wait);
      // The cashier's sale gets its turn between two chunks.
      await Future<void>.delayed(Duration.zero);
      if (alive != null && !alive()) return (removed: removed, wait: null);
    }
  }

  /// Whether an archived year waits to be removed from this device.
  Future<bool> hasWork() async {
    final role = await _db.query(
      'local_state',
      columns: ['role'],
      where: 'id = 1',
      limit: 1,
    );
    if (role.isEmpty || role.first['role'] != 'C') return false;
    final done = await SyncStore(_db).readPrefix(runPrefix);
    final runs = await _db.rawQuery(
      'SELECT uuid FROM archive_runs WHERE completed_at IS NOT NULL '
      'AND uuid IS NOT NULL',
    );
    return runs.any(
      (run) =>
          done['$runPrefix${SyncSchema.uuidText(run['uuid'])}'] != _done,
    );
  }

  /// The row of [day] this device folds into, when it has none: with the
  /// main device's own uuid when its row of that day was put aside (the two
  /// become one row at the end), with one of its own otherwise.
  static Future<void> _ownDay(
    Transaction txn,
    SyncStore store,
    int runId,
    String hex,
    int day,
    Map<String, Object?> stash,
  ) async {
    final existing = await txn.rawQuery(
      'SELECT 1 FROM archived_days WHERE archive_id = ? AND day_start = ?',
      [runId, day],
    );
    if (existing.isNotEmpty) return;
    final aside = stash['$stashPrefix$hex:${_day(day)}'];
    Uint8List? uuid;
    if (aside is String) {
      uuid = WireRow.fromJson(
        (jsonDecode(aside) as Map).cast<String, Object?>(),
      ).uuid;
    }
    if (uuid == null) {
      final random = Random.secure();
      uuid = Uint8List.fromList(
        List<int>.generate(SyncSchema.uuidLength, (_) => random.nextInt(256)),
      );
      await store.write('$ownPrefix$hex:${_day(day)}', 1);
    }
    await txn.rawInsert(
      'INSERT INTO archived_days (archive_id, day_start, uuid, row_version, '
      'updated_at) VALUES (?, ?, ?, 1, ${SyncSchema.shopNowSql})',
      [runId, day, uuid],
    );
  }

  /// Nothing of the run is left here: its days become the main device's.
  static Future<void> _finish(
    Transaction txn,
    SyncStore store,
    int runId,
    String hex,
    Map<String, Object?> stash,
  ) async {
    final own = await store.readPrefix('$ownPrefix$hex:');
    if (stash.isNotEmpty || own.isNotEmpty) {
      final columns = {
        for (final row in await txn.rawQuery('PRAGMA table_info(archived_days)'))
          row['name']! as String,
      };
      await txn.rawUpdate('UPDATE local_state SET paused = 1 WHERE id = 1');
      for (final key in own.keys) {
        final day = key.substring('$ownPrefix$hex:'.length);
        if (stash.containsKey('$stashPrefix$hex:$day')) continue;
        // A day the main device has no row for: it counts nothing there.
        await txn.rawDelete(
          'DELETE FROM archived_days WHERE archive_id = ? AND day_start = ?',
          [runId, int.parse(day)],
        );
      }
      for (final value in stash.values) {
        if (value is! String) continue;
        final row = WireRow.fromJson(
          (jsonDecode(value) as Map).cast<String, Object?>(),
        );
        final values = <String, Object?>{
          for (final MapEntry(:key, value: v) in row.values.entries)
            if (columns.contains(key)) key: v,
          'archive_id': runId,
          'uuid': row.uuid,
        };
        final held = await txn.rawQuery(
          'SELECT rowid AS r FROM archived_days WHERE uuid = ? '
          'OR (archive_id = ? AND day_start = ?) LIMIT 1',
          [row.uuid, runId, values['day_start']],
        );
        if (held.isEmpty) {
          await txn.insert('archived_days', values);
        } else {
          await txn.update(
            'archived_days',
            values,
            where: 'rowid = ?',
            whereArgs: [held.first['r']],
          );
        }
      }
      await txn.rawUpdate('UPDATE local_state SET paused = 0 WHERE id = 1');
      await store.deletePrefix('$stashPrefix$hex:');
      await store.deletePrefix('$ownPrefix$hex:');
    }
    await store.write('$runPrefix$hex', _done);
  }
}
