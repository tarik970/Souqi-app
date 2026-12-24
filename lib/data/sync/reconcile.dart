import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../domain/models/voucher.dart' show AuditAction;
import '../db/sync_schema.dart';
import '../repositories/audit_repository.dart';
import '../repositories/average_costs.dart';
import '../repositories/counter_repository.dart';
import '../repositories/sync_repository.dart';
import 'archive_mirror.dart';
import 'correction_claims.dart';
import 'cut_papers.dart';
import 'field_copy.dart';
import 'hand_in.dart' show RemovedDevice;
import 'stock_keeper.dart';
import 'sync_applier.dart';
import 'sync_outbox.dart';
import 'sync_protocol.dart';
import 'sync_reader.dart';
import 'sync_receiver.dart';
import 'sync_spec.dart';
import 'sync_store.dart';

/// EPOCH + RECONCILE (app 1.4.3): what two devices do when the main
/// device's change log is NOT the log a device's position refers to.
///
/// A device follows its main device by a position in that device's log
/// (`SyncStore.cursor`). Three things make the position meaningless:
/// - ANOTHER DEVICE BECAME THE MAIN DEVICE (promote, move): its log is
///   another log;
/// - THE MAIN DEVICE WAS RESTORED FROM A BACKUP: its log starts again;
/// - THE DEVICE WAS AWAY FOR SO LONG that the log no longer reaches back to
///   its position (`SyncRepository.floor`).
/// In the first two the shop's EPOCH goes up (`local_state.epoch`); the
/// third is the same epoch. In all three the two devices stop talking about
/// the log and COMPARE WHAT THEY HOLD — every row of every sync table —
/// and afterwards the device follows the log again, from a position that
/// means something.
///
/// ---------------------------------------------------------------------
/// FOR WHOEVER BUILDS ON THIS (promote / move / demote / restore)
///
/// * RAISING THE EPOCH: call [Reconcile.raiseEpoch] INSIDE the transaction
///   that makes this device the main device of a new epoch (after its own
///   `devices` row and role are what they will be). It is all a main device
///   has to do: `local_state.epoch` + 1 (above [raiseEpoch]'s `above`, for a
///   restore: the epoch of the database that is being replaced), every
///   peer's `pulled_seq` back to the log's floor (a position in another log
///   must never let the log be cut — or the floor climb above the head), and
///   every active device but this one is AWAITED ([Reconcile.awaited]) until
///   it has reconciled or is removed. `sync_peers` rows (keys) for the
///   devices are the caller's to make: a device without one cannot open a
///   session at all. `changesAfter`: the line of this device's log after
///   which its lines are ITS OWN CHANGES THE OTHERS MAY NOT KNOW — a row such
///   a line names is merged column by column with a reconciling device's,
///   any other row the device holds newer is taken whole. RESTORE: leave it
///   out (the head now: the backup's log is history everyone had seen). A
///   COUNTER PROMOTED to main device: pass 0 (every line still in its log is
///   its own work the others have not seen).
/// * HOW A SESSION DECIDES: the device's hello carries its `epoch` and
///   `cursor`; `ReconcileHub.greet` (called by `HubSession._hello`) answers:
///   device's epoch LOWER, or its position beyond this log's head →
///   `helloOk.reconcile = 1`, an EPOCH reconcile (nothing is deleted
///   anywhere, the device's rows come up); same epoch and its position
///   below the floor → `reconcile = 1`, a SAME-EPOCH reconcile (the main
///   device is the truth; rows it no longer has are removed on the device
///   unless the device has not sent them); device's epoch HIGHER → the
///   session is refused with `SyncRefusal.stale` and THIS device has learned
///   that it was replaced ([Reconcile.replaced] — the old main device should
///   stop serving and offer to become a counter). Nothing else ever starts
///   one, except the device's own "check everything" (same-epoch rules).
/// * A DEVICE THAT BECOMES A COUNTER OF A NEWER MAIN DEVICE (demote): set
///   role and keys, leave `local_state.epoch` as it is (lower) and EMPTY ITS
///   `change_log` (as a main device its log held every device's lines, which
///   must not go up as "this counter's unsent work"); the reconcile carries
///   every row it holds that the new main device lacks.
/// * WHAT THE DEVICE SHOWS MEANWHILE: `ClientEvents.onReconciling(true)` …
///   `(false)`, `SyncStatus.checking` and the sentence `reconStateChecking`.
///   It sells all the while. A reconcile that is cut starts again at the
///   next connection, from the beginning, by itself.
/// * CARD CODES: after an epoch change the main device's books of who
///   holds / sold which code are only as good as the devices that have
///   reconciled. Hand out and sell nothing from a pool whose state may be
///   older than a device's until [Reconcile.awaited] is empty (the owner
///   ends the wait by removing the devices that will never come).
///
/// ---------------------------------------------------------------------
/// THE EXCHANGE (the device asks, the main device answers — one
/// `SyncMessageType.recon` / `reconAnswer` pair per step; [ReconcileClient],
/// [ReconcileHub]). Before it the device has pushed its own unsent log as
/// always (step 1).
///
///  begin    → mode, the main device's epoch and THE HEAD OF ITS LOG NOW
///             (H0). Everything that changes on the main device from here
///             on has a line after H0 and reaches the device by the
///             ordinary pull afterwards.
///  per table, parents first (but a shift's cash before the shift —
///  [Reconcile.tableOrder]):
///   digest  → both sides read the table once, in pages (never a query per
///             row): a 64-bit hash of (uuid, row_version, updated_at,
///             device_id, which links are set) per row, summed. The same
///             count and sum: the table is done. (It compares STAMPS, not
///             content: a column changed without its row's stamp — by hand,
///             by a fault — is not seen. Every write of the app stamps the
///             row; the one write that does not — a link emptied with the
///             row it named, `ON DELETE SET NULL` — is seen by the links.)
///   buckets → the 256 sums by the LAST byte of the uuid (the random part —
///             the first bytes are time); the answer names those that
///             differ.
///   list    → the device's row hashes of those buckets; the answer: the
///             hashes the main device does not hold (rows it lacks, or
///             holds in another state).
///   known   → for those: (uuid, row_version, updated_at, device number);
///             the answer: `want` (send the row up — epoch mode), `gone`
///             (the main device no longer has it — same epoch) and `same`
///             (the same stamps, other links set).
///   children / relink → for the `same` rows: their links are compared
///             by CONTENT, both ways — an empty link takes the row the
///             other side names, or (where the database never sets such a
///             link again: a ledger entry) the other side empties its own.
///             What the main device changes is a change of its own (a new
///             version and a line), and its row then comes down.
///   rows    → the wanted rows, whole, in batches; each batch is one short
///             transaction on the main device (`SyncReceiver.reconcile`).
///   down    → the main device's rows of those buckets the device does not
///             hold in that state, in batches; each is one short
///             transaction on the device (`SyncApplier` — a column the
///             device changed and has not sent stays).
///  (same epoch) the `gone` rows are removed, children first, each chunk a
///             short transaction, never a row with an unsent line, never a
///             ledger entry.
///  pointing / unlink / back / links → ROWS BROUGHT BACK (written on a
///             side that did not hold them — a row one side had deleted):
///             the rows pointing at them are compared by CONTENT for that
///             link, both ways; an empty link (an unstamped SET NULL) takes
///             the row the other side names, or — where the database never
///             sets such a link again (a ledger entry) — the other side
///             empties its own ([Reconcile.pointingAt]). What the main
///             device changes there is a change of its own too.
///  finish   → the main device: `pulled_seq` = H0, the device is no longer
///             awaited, its counters at least at the highest number of its
///             own block, audit `SYNC_RECONCILE`. Then the device: cursor =
///             H0, the main device's epoch, its counters likewise.
///
/// NOTHING IS KEPT BETWEEN CONNECTIONS: a cut at any message leaves both
/// databases valid (every write was a whole transaction of rows that are
/// right by themselves), and the next connection starts again from `begin`.
/// SALES GO ON ON BOTH SIDES: nothing holds a database for longer than one
/// batch, and a row made or changed meanwhile is carried by the logs — the
/// device's unsent line, the main device's line after H0.
abstract final class Reconcile {
  /// The device's rows come up, nothing is deleted anywhere.
  static const String modeEpoch = 'epoch';

  /// The main device is the truth; what it no longer has goes on the
  /// device.
  static const String modeSame = 'same';

  // ---- `sync_state` of a MAIN DEVICE --------------------------------------

  /// `recon:pos:<N>` = the epoch under which this device took over device
  /// N's word for how much of N's log has been acknowledged (once per
  /// epoch — afterwards this device's own count is the truth again).
  static const String positionPrefix = 'recon:pos:';

  /// `recon:await:<N>` = the epoch since which device N has not reconciled
  /// ([awaited]).
  static const String awaitPrefix = 'recon:await:';

  /// `recon:wait:<N>:…` = rows of device N's RUNNING reconcile that wait for
  /// a row that has not arrived (emptied at its `begin` and its `finish`).
  static const String waitPrefix = 'recon:wait:';

  /// `recon:stale` = the higher epoch a device of the shop said it knows;
  /// `recon:stale:by` = that device's number ([replaced]).
  static const String replacedKey = 'recon:stale';
  static const String replacedByKey = 'recon:stale:by';

  static String waitKeyPrefix(int deviceNo) => '$waitPrefix$deviceNo:';

  /// THE ORDER IN WHICH A RECONCILE GOES THROUGH THE TABLES: parents first
  /// (`SyncSchema.tables`) — but A SHIFT'S CASH ROWS BEFORE THE SHIFTS. A
  /// closed shift's `shift_cash` rows are never changed again (a rule of
  /// the database, paused triggers or not), and the log always carries
  /// them before the close; a reconcile carries states, not changes, so it
  /// keeps that order itself: the cash rows of a shift still open on the
  /// other side are written while it is open, then the shift closes. (Cash
  /// rows of a shift the other side does not have yet wait for it, a
  /// moment, like any row whose parent is on its way; their insert into a
  /// closed shift passes with the triggers paused.)
  ///
  /// AND WHAT WAS ARCHIVED BEFORE THE INVOICES (app 2.0.7): a main device
  /// that has not followed a finished year yet does so before it compares
  /// invoices with anybody ([ReconcileHub._followed]) — also when it hears of
  /// the year from this very device.
  static final List<String> tableOrder = List.unmodifiable([
    for (final table in SyncSchema.tables)
      if (table != 'shift_cash' && !_archive.contains(table)) ...[
        if (table == 'shifts') 'shift_cash',
        if (table == 'invoices') ..._archive,
        table,
      ],
  ]);
  static const List<String> _archive = [
    'archive_runs',
    'archived_days',
    'archived_stock',
    'archived_costs',
  ];

  // ---- Rows brought back: the links that point at them -------------------
  //
  // A row one side had DELETED comes back in an epoch reconcile (it deletes
  // nothing). Its delete emptied the `ON DELETE SET NULL` links to it there
  // (and the soft links of `SyncSchema.softLinks`) WITHOUT a stamp or a
  // line: the rows that pointed at it are, on that side, the same version
  // with an empty link — and the compare, which sees stamps, never sees it.
  // So whenever a reconcile writes a row on a side that did not hold it,
  // the rows pointing at it are compared BY CONTENT for that link, both
  // ways: an empty link on a row whose stamps are the other side's takes
  // the row the other side names (an unstamped SET NULL is the only way to
  // that state). Where a rule of the database refuses that (a ledger
  // entry's link is never set again), the other side empties its link
  // too. In the same reconcile; the rows are written down first, so a cut
  // does not lose them.

  /// MAIN DEVICE: `recon:up:<N>:<table number>:<uuid>` = a row device N's
  /// reconcile wrote here that this device did not hold (its links are
  /// still to be compared).
  static const String upPrefix = 'recon:up:';
  static String upKeyPrefix(int deviceNo) => '$upPrefix$deviceNo:';

  /// DEVICE: `recon:down:<table number>:<uuid>` = the same for a row the
  /// main device's reconcile answer wrote here.
  static const String downPrefix = 'recon:down:';

  /// Whether any link of a sync table points into [table].
  static bool _isParent(String table) =>
      _parents.contains(table);
  static final Set<String> _parents = {
    for (final child in SyncSchema.tables)
      ...SyncSpec.referencesOf(child).values,
    ...SyncSpec.auditEntityTables.values,
  };

  /// Whether [child].[column] points into [parent].
  static bool _linksTo(String child, String column, String parent) =>
      SyncSpec.referencesOf(child)[column] == parent ||
      (child == 'audit_log' &&
          column == SyncSpec.auditEntityColumn &&
          SyncSpec.auditEntityTables.containsValue(parent));

  /// THE ROWS OF [db] THAT POINT AT the rows [uuids] of [table] by a link
  /// that is set — each `[child table number, child uuid, column, parent
  /// table number, parent uuid, row_version, updated_at, device number]`
  /// (the child's stamps). One query per link and 400 rows. [view]: only
  /// what that field phone holds.
  static Future<List<List<Object?>>> pointingAt(
    DatabaseExecutor db,
    String table,
    List<Uint8List> uuids, {
    FieldView? view,
  }) async {
    final out = <List<Object?>>[];
    final parentNo = SyncSchema.tableNo[table];
    if (parentNo == null || !_isParent(table)) return out;
    final columnsOf = <String, Set<String>>{};
    // A link always names its row's `id` (`SyncSpec.references`); a table
    // without one is nobody's parent.
    final own = columnsOf[table] = {
      for (final c in await db.rawQuery('PRAGMA table_info("$table")'))
        c['name']! as String,
    };
    if (!own.contains('id')) return out;
    for (var at = 0; at < uuids.length; at += 400) {
      final some =
          uuids.sublist(at, at + 400 < uuids.length ? at + 400 : uuids.length);
      final ids = <int, String>{
        for (final row in await db.rawQuery(
          'SELECT id, uuid FROM "$table" '
          'WHERE uuid IN (${List.filled(some.length, '?').join(', ')})',
          some,
        ))
          row['id']! as int: SyncSchema.uuidText(row['uuid']),
      };
      if (ids.isEmpty) continue;
      final marks = List.filled(ids.length, '?').join(', ');
      Future<void> read(String child, String column, String extra,
          List<Object?> args) async {
        final columns = columnsOf[child] ??= {
          for (final c in await db.rawQuery('PRAGMA table_info("$child")'))
            c['name']! as String,
        };
        if (!columns.contains(column)) return;
        if (view?.columnsOf(child).contains(column) ?? false) return;
        final seen = view?.where(child);
        for (final row in await db.rawQuery(
          'SELECT uuid, row_version, updated_at, device_id, "$column" AS link '
          'FROM "$child" t WHERE "$column" IN ($marks)$extra '
          'AND uuid IS NOT NULL${seen == null ? '' : ' AND $seen'}',
          [...ids.keys, ...args],
        )) {
          out.add([
            SyncSchema.tableNo[child],
            SyncSchema.uuidText(row['uuid']),
            column,
            parentNo,
            ids[row['link']],
            (row['row_version'] as int?) ?? 0,
            (row['updated_at'] as int?) ?? 0,
            _deviceNumber(row['device_id']),
          ]);
        }
      }

      for (final child in SyncSchema.tables) {
        for (final MapEntry(key: column, value: parent)
            in SyncSpec.referencesOf(child).entries) {
          if (parent == table) await read(child, column, '', const []);
        }
      }
      for (final MapEntry(key: type, value: parent)
          in SyncSpec.auditEntityTables.entries) {
        if (parent != table) continue;
        await read('audit_log', SyncSpec.auditEntityColumn,
            ' AND entity_type = ?', [type]);
      }
    }
    return out;
  }

  /// [refs] ([pointingAt] of the other side) HERE: an EMPTY link, on a row
  /// whose stamps are the other side's, takes the row the other side
  /// names. Returns the refs a rule of this database refused: the other
  /// side empties its own ([emptyLinks]). See [relink].
  static Future<List<List<Object?>>> fillLinks(
    Database db,
    List<Object?> refs, {
    int? lineBy,
  }) =>
      relink(db, fill: refs, lineBy: lineBy);

  /// [refs] this side could not take (see [fillLinks]): the link is
  /// emptied here too — where the row is still in the state the ref names.
  static Future<void> emptyLinks(
    Database db,
    List<Object?> refs, {
    int? lineBy,
  }) =>
      relink(db, empty: refs, lineBy: lineBy);

  /// Both at once, in one transaction: [fill] as [fillLinks], [empty] as
  /// [emptyLinks] — each ref checked against the row's stamps as they were
  /// before any of them. With the sync triggers paused.
  ///
  /// - A DEVICE ([lineBy] null) changes the link only: the row is now what
  ///   the main device holds, stamps and all.
  /// - THE MAIN DEVICE ([lineBy] = its number) makes it a change of its
  ///   own: a new version, stamped now, and a line. Every other device
  ///   takes it — by its log, and in a reconcile by the stamps (a change
  ///   without a stamp would be lost on a device whose position jumps past
  ///   the line: chaos 1137, 5060). Returns the [fill] refs refused here.
  static Future<List<List<Object?>>> relink(
    Database db, {
    List<Object?> fill = const [],
    List<Object?> empty = const [],
    int? lineBy,
  }) async {
    final refused = <List<Object?>>[];
    if (fill.isEmpty && empty.isEmpty) return refused;
    await db.transaction((txn) async {
      await txn.rawUpdate('UPDATE local_state SET paused = 1 WHERE id = 1');
      final merge = <String, List<String>>{};
      // child table → rowid → (uuid, the bits of the links changed).
      final changed = <String, Map<int, (Uint8List, int)>>{};
      // The stamps each row had before this call changed anything.
      final before = <String, (int, int, int)>{};
      Future<void> one(List<Object?> ref, {required bool fill}) async {
        if (ref.length < 8) return;
        final child = SyncSchema.tableOf((ref[0] as num?)?.toInt() ?? -1);
        final parent = SyncSchema.tableOf((ref[3] as num?)?.toInt() ?? -1);
        final column = ref[2];
        if (child == null || parent == null || column is! String) return;
        if (!_linksTo(child, column, parent)) return;
        final childUuid = ref[1];
        final parentUuid = ref[4];
        if (childUuid is! String || parentUuid is! String) return;
        final uuid = SyncSchema.uuidFromText(childUuid);
        if (uuid == null) return;
        final rows = await txn.rawQuery(
          'SELECT rowid AS "@rowid", row_version, updated_at, device_id, '
          '"$column" AS link FROM "$child" WHERE uuid = ? LIMIT 1',
          [uuid],
        );
        if (rows.isEmpty) return;
        final here = rows.first;
        final stamps = before['$child:$childUuid'] ??= (
          (here['row_version'] as int?) ?? 0,
          (here['updated_at'] as int?) ?? 0,
          _deviceNumber(here['device_id']),
        );
        int? number(Object? value) => value is num ? value.toInt() : null;
        if (stamps.$1 != number(ref[5]) ||
            stamps.$2 != number(ref[6]) ||
            stamps.$3 != number(ref[7])) {
          return;
        }
        final zeroIsNone =
            SyncSpec.zeroIsNone[child]?.contains(column) ?? false;
        final link = here['link'];
        // EMPTY: no link — or one that names a row that is not here (a
        // soft link into a table whose ids never come back, `AUTOINCREMENT`:
        // the row it named was deleted, and came back under a new id;
        // into any other table the database empties such a link itself,
        // `SyncSchema.softLinks`) — so it can never come to name another
        // row.
        var isEmpty = link == null || (zeroIsNone && link == 0);
        if (!isEmpty && fill) {
          isEmpty = (await txn.rawQuery(
            'SELECT 1 FROM "$parent" WHERE id = ? LIMIT 1',
            [link],
          ))
              .isEmpty;
        }
        final parentRows = await txn.rawQuery(
          'SELECT id FROM "$parent" WHERE uuid = ? LIMIT 1',
          [SyncSchema.uuidFromText(parentUuid)],
        );
        final parentId =
            parentRows.isEmpty ? null : parentRows.first['id'] as int?;
        if (fill) {
          if (!isEmpty || parentId == null) return;
        } else if (isEmpty || link != parentId) {
          return;
        }
        final columns =
            merge[child] ??= await SyncSchema.mergeColumns(txn, child);
        final index = columns.indexOf(column);
        final bit = index < 0 ? 0 : 1 << SyncSchema.columnBit(index);
        final rowid = here['@rowid']! as int;
        final rowsOf = changed[child] ??= {};
        try {
          await txn.rawUpdate(
            'UPDATE "$child" SET "$column" = ? WHERE rowid = ?',
            [fill ? parentId : (zeroIsNone ? 0 : null), rowid],
          );
        } on DatabaseException {
          if (!fill) return;
          refused.add(ref);
          // The main device's EMPTY link stands (the other side empties its
          // own): said again as its own, so that every device that holds
          // the link set — not only the one asking — empties it too.
        }
        rowsOf[rowid] = (uuid, (rowsOf[rowid]?.$2 ?? 0) | bit);
      }

      for (final ref in fill) {
        if (ref is List) await one(ref, fill: true);
      }
      for (final ref in empty) {
        if (ref is List) await one(ref, fill: false);
      }
      if (lineBy != null) {
        for (final MapEntry(key: child, value: rows) in changed.entries) {
          for (final MapEntry(key: rowid, value: (uuid, bits))
              in rows.entries) {
            await txn.rawUpdate(
              'UPDATE "$child" SET row_version = COALESCE(row_version, 0) + 1, '
              'updated_at = ${SyncSchema.shopNowSql}'
              // (An expense stays its maker's: its stamp is all that says
              // which device recorded it.)
              '${child == 'expenses' ? '' : ', device_id = ${SyncSchema.deviceSql}'} '
              'WHERE rowid = ?',
              [rowid],
            );
            await txn.rawInsert(
              'INSERT INTO change_log (tbl, row_uuid, op, at, device_no, cols) '
              'VALUES (?, ?, ?, ${SyncSchema.shopNowSql}, ?, ?)',
              [
                SyncSchema.tableNo[child],
                uuid,
                SyncSchema.opUpdate,
                lineBy,
                bits == 0 ? null : bits,
              ],
            );
          }
        }
      }
      await txn.rawUpdate('UPDATE local_state SET paused = 0 WHERE id = 1');
    });
    return refused;
  }

  /// `recon:since` = the line of this main device's log after which its
  /// lines are CHANGES MADE SINCE THE EPOCH BEGAN ([raiseEpoch]'s
  /// `changesAfter`): what a device that reconciles may not know. A row
  /// such a line names is merged column by column with the device's; any
  /// other row the device holds in a newer state is taken whole.
  static const String sinceKey = 'recon:since';

  /// THIS DEVICE IS THE MAIN DEVICE OF A NEW EPOCH (see the notes above).
  /// Runs inside the caller's transaction. Returns the new epoch.
  ///
  /// [changesAfter]: the line of this device's log after which its lines
  /// are its own changes the other devices may not know. Default: the head
  /// now (a RESTORE — the log of the backup is history every device had
  /// seen, only what is written from now on is new). A device PROMOTED from
  /// counter passes 0: every line its log still holds is work of its own
  /// that the others have not seen.
  static Future<int> raiseEpoch(
    DatabaseExecutor txn, {
    int above = 0,
    int? changesAfter,
  }) async {
    final state = await txn.query('local_state', where: 'id = 1', limit: 1);
    final current = (state.first['epoch'] as int?) ?? 0;
    final own = (state.first['device_no'] as int?) ?? 0;
    final epoch = (current > above ? current : above) + 1;
    await txn.update('local_state', {'epoch': epoch}, where: 'id = 1');
    final sync = SyncRepository(txn);
    final floor = await sync.floor();
    await txn.rawUpdate('UPDATE sync_peers SET pulled_seq = ?', [floor]);
    final store = SyncStore(txn);
    await store.write(sinceKey, changesAfter ?? await sync.head());
    await store.deletePrefix(awaitPrefix);
    for (final row in await txn.rawQuery(
      'SELECT device_no FROM devices WHERE revoked_at IS NULL '
      'AND device_no != ?',
      [own],
    )) {
      await store.write('$awaitPrefix${row['device_no']}', epoch);
    }
    await store.write(replacedKey, null);
    await store.write(replacedByKey, null);
    return epoch;
  }

  /// MAIN DEVICE: the line of its log after which its lines are changes
  /// made since the epoch began ([sinceKey]) — never below the floor of
  /// the log (lines below it are gone).
  static Future<int> changesSince(DatabaseExecutor db) async {
    final since = await SyncStore(db).read(sinceKey);
    final floor = await SyncRepository(db).floor();
    return since is int && since > floor ? since : floor;
  }

  /// MAIN DEVICE: the active devices that have not reconciled since the
  /// epoch last went up (their numbers) — what this device knows of the
  /// shop may be older than what they hold.
  static Future<List<int>> awaited(DatabaseExecutor db) async {
    final marks = await SyncStore(db).readPrefix(awaitPrefix);
    if (marks.isEmpty) return const [];
    final active = {
      for (final row in await db.rawQuery(
        'SELECT device_no FROM devices WHERE revoked_at IS NULL',
      ))
        row['device_no'],
    };
    return [
      for (final key in marks.keys)
        if (int.tryParse(key.substring(awaitPrefix.length)) case final int no)
          if (active.contains(no)) no,
    ]..sort();
  }

  /// A device of the shop told this one that the shop is at a HIGHER epoch:
  /// this device is not the shop's main device any more. Null = nobody did.
  static Future<({int epoch, int byDevice})?> replaced(
    DatabaseExecutor db,
  ) async {
    final store = SyncStore(db);
    final epoch = await store.read(replacedKey);
    if (epoch is! int) return null;
    return (epoch: epoch, byDevice: await store.readInt(replacedByKey));
  }

  /// A DOCUMENT COUNTER NEVER GOES BACK: after rows of this device's own
  /// number block arrived from elsewhere (its sales, held by the others,
  /// coming back after a restore) each counter is at least at the highest
  /// number of its block that is in use.
  static Future<void> raiseCounters(DatabaseExecutor txn, int deviceNo) async {
    final base = deviceNo * SyncSchema.numberSpan;
    final top = base + SyncSchema.numberSpan - 1;
    for (final (name, table, column) in CounterRepository.documents) {
      final used = await txn.rawQuery(
        'SELECT MAX("$column") AS n FROM "$table" '
        'WHERE "$column" BETWEEN ? AND ?',
        [base, top],
      );
      final highest = used.first['n'] as int?;
      if (highest == null) continue;
      final updated = await txn.rawUpdate(
        'UPDATE counters SET value = ? WHERE name = ? AND value < ?',
        [highest, name, highest],
      );
      if (updated > 0) continue;
      final there = await txn.query(
        'counters',
        columns: ['name'],
        where: 'name = ?',
        whereArgs: [name],
        limit: 1,
      );
      if (there.isEmpty) {
        await txn.insert('counters', {'name': name, 'value': highest});
      }
    }
  }

  // ---- Hashes --------------------------------------------------------------

  /// One state of one row as 64 bits: FNV-1a over the uuid and the row's
  /// stamps — and which of its links are set ([links], see [scan]) — then
  /// mixed (so that a SUM of them says something).
  static int rowHash(
    Uint8List uuid,
    int version,
    int stamp,
    String device, {
    int links = 0,
  }) {
    const prime = 0x100000001b3;
    var h = _fnvBasis;
    for (var i = 0; i < uuid.length; i++) {
      h = (h ^ uuid[i]) * prime;
    }
    h = (h ^ version) * prime;
    h = (h ^ stamp) * prime;
    for (var i = 0; i < device.length; i++) {
      h = (h ^ device.codeUnitAt(i)) * prime;
    }
    if (links != 0) h = (h ^ links) * prime;
    h ^= h >>> 33;
    h *= _mix1;
    h ^= h >>> 33;
    h *= _mix2;
    h ^= h >>> 33;
    return h;
  }

  // (Written as signed 64-bit numbers: 0xcbf29ce484222325,
  // 0xff51afd7ed558ccd, 0xc4ceb9fe1a85ec53.)
  static const int _fnvBasis = -3750763034362895579;
  static const int _mix1 = -49064778989728563;
  static const int _mix2 = -4265267296055464877;

  /// The rows of [table] this device compares: every row that has a uuid,
  /// but the settings that are one device's own and (on a counter) the
  /// ledger entries that stand in for the main device's (`twin:`).
  ///
  /// A row is compared by its stamps AND BY WHICH OF ITS LINKS ARE SET
  /// ([linkMaskSql]): a link emptied without a stamp (its row deleted on
  /// one device — `ON DELETE SET NULL`, a soft link — and come back since,
  /// a reconcile deletes nothing) leaves two copies with the same stamps
  /// that say different things. Such a row is found here, and its links
  /// are compared by content (`same` of `known`).
  ///
  /// [view] (app 2.0.7): the rows, and the links, as that field phone holds
  /// them. [salt]: every row in a state nobody else holds — so that all of
  /// them come down again (`FieldPhone.mustRefill`).
  static Future<TableScan> scan(
    DatabaseExecutor db,
    String table, {
    Set<String> localKeys = const {},
    Set<int> skipRowids = const {},
    int page = 4000,
    FieldView? view,
    int salt = 0,
  }) async {
    final settings = table == 'settings';
    final hashes = _Int64Buffer();
    final rowids = _Int64Buffer();
    final buckets = BytesBuilder(copy: false);
    final links = await linkMaskSql(db, table, view: view);
    final seen = view?.where(table);
    var after = -0x7fffffffffffffff;
    while (true) {
      final rows = await db.rawQuery(
        'SELECT rowid AS r, uuid, row_version, updated_at, device_id'
        '${settings ? ', "key"' : ''}, $links AS "@links" FROM "$table" t '
        'WHERE rowid > ?${seen == null ? '' : ' AND $seen'} '
        'ORDER BY rowid LIMIT $page',
        [after],
      );
      for (final row in rows) {
        final rowid = row['r']! as int;
        after = rowid;
        final uuid = row['uuid'];
        if (uuid is! Uint8List || uuid.isEmpty) continue;
        if (settings && localKeys.contains(row['key'])) continue;
        if (skipRowids.contains(rowid)) continue;
        hashes.add(
          rowHash(
            uuid,
            (row['row_version'] as int?) ?? 0,
            (row['updated_at'] as int?) ?? 0,
            '${row['device_id'] ?? ''}',
            links: ((row['@links'] as int?) ?? 0) ^ salt,
          ),
        );
        rowids.add(rowid);
        buckets.addByte(uuid[uuid.length - 1]);
      }
      if (rows.length < page) break;
    }
    return TableScan._(hashes.take(), rowids.take(), buckets.takeBytes());
  }

  /// The link columns of [table] — those it has, in name order (the bits
  /// of [linkMaskSql]).
  static Future<List<String>> _linkColumns(
    DatabaseExecutor db,
    String table,
  ) async {
    final have = {
      for (final c in await db.rawQuery('PRAGMA table_info("$table")'))
        c['name']! as String,
    };
    return [
      for (final column in {
        ...SyncSpec.referencesOf(table).keys,
        if (table == 'audit_log') SyncSpec.auditEntityColumn,
      })
        if (have.contains(column)) column,
    ]..sort();
  }

  /// SQL (over `"table" t`) for WHICH LINKS OF A ROW ARE SET, one bit per
  /// column of [_linkColumns]. Set = it names a row: not NULL (not 0, where
  /// 0 means none) — and for an audit line's soft link, a row that is
  /// there (its table's ids never come back: a deleted row's id stays).
  /// [view]: a link a field phone does not hold is not set.
  static Future<String> linkMaskSql(
    DatabaseExecutor db,
    String table, {
    FieldView? view,
  }) async {
    final columns = await _linkColumns(db, table);
    final without = view?.columnsOf(table) ?? const <String>{};
    final references = SyncSpec.referencesOf(table);
    final terms = <String>[];
    for (var i = 0; i < columns.length && i < 62; i++) {
      final column = columns[i];
      if (without.contains(column)) continue;
      final String set;
      final parent = references[column];
      final seen = parent == null ? null : view?.where(parent, 'p');
      if (table == 'audit_log' && column == SyncSpec.auditEntityColumn) {
        final cases = [
          for (final MapEntry(key: type, value: parent)
              in SyncSpec.auditEntityTables.entries)
            "WHEN '$type' THEN EXISTS (SELECT 1 FROM \"$parent\" p "
                'WHERE p.id = t."$column"'
                '${switch (view?.where(parent, 'p')) {
                  final String seen => ' AND $seen',
                  _ => '',
                }})',
        ].join(' ');
        set = '(t."$column" IS NOT NULL AND '
            '(CASE t.entity_type $cases ELSE 0 END))';
      } else if (seen != null) {
        set = 'EXISTS (SELECT 1 FROM "$parent" p '
            'WHERE p.id = t."$column" AND $seen)';
      } else if (SyncSpec.zeroIsNone[table]?.contains(column) ?? false) {
        set = '(t."$column" IS NOT NULL AND t."$column" != 0)';
      } else {
        set = '(t."$column" IS NOT NULL)';
      }
      terms.add(i == 0 ? set : '($set << $i)');
    }
    return terms.isEmpty ? '0' : '(${terms.join(' | ')})';
  }

  /// THE LINKS THAT ARE SET of the rows [uuids] of [table] — each a ref
  /// like [pointingAt]'s: `[table number, uuid, column, parent table
  /// number, parent uuid, row_version, updated_at, device number]`.
  static Future<List<List<Object?>>> linksOf(
    DatabaseExecutor db,
    String table,
    List<Uint8List> uuids, {
    FieldView? view,
  }) async {
    final out = <List<Object?>>[];
    final number = SyncSchema.tableNo[table];
    if (number == null || uuids.isEmpty) return out;
    final columns = await _linkColumns(db, table);
    if (columns.isEmpty) return out;
    final sql = await SyncRowSql.of(db, table, view: view);
    for (var at = 0; at < uuids.length; at += 400) {
      final some =
          uuids.sublist(at, at + 400 < uuids.length ? at + 400 : uuids.length);
      final rows = await db.rawQuery(
        '${sql.select} WHERE t.uuid IN '
        '(${List.filled(some.length, '?').join(', ')})${sql.andVisible}',
        some,
      );
      for (final found in rows) {
        final row = sql.toWire(found);
        for (final column in columns) {
          final parentUuid = row.parents[column];
          if (parentUuid == null) continue;
          final parent = column == SyncSpec.auditEntityColumn &&
                  table == 'audit_log'
              ? SyncSpec.auditEntityTables[row.values['entity_type']]
              : SyncSpec.referencesOf(table)[column];
          final parentNo = parent == null ? null : SyncSchema.tableNo[parent];
          if (parentNo == null) continue;
          out.add([
            number,
            row.uuidHex,
            column,
            parentNo,
            parentUuid,
            (row.values['row_version'] as int?) ?? 0,
            (row.values['updated_at'] as int?) ?? 0,
            _deviceNumber(row.values['device_id']),
          ]);
        }
      }
    }
    return out;
  }

  static Future<Set<String>> _localKeys(DatabaseExecutor db) async => {
        for (final row in await db.query('local_setting_keys'))
          row['key']! as String,
      };

  // ---- The wire ------------------------------------------------------------

  static String _packInts(List<int> values) {
    final data = ByteData(values.length * 8);
    for (var i = 0; i < values.length; i++) {
      data.setInt64(i * 8, values[i], Endian.little);
    }
    return base64Encode(data.buffer.asUint8List());
  }

  static Int64List _unpackInts(Object? text) {
    if (text is! String || text.isEmpty) return Int64List(0);
    final bytes = base64Decode(text);
    if (bytes.length % 8 != 0) throw const FormatException('not 64-bit');
    final data = ByteData.sublistView(bytes);
    final out = Int64List(bytes.length ~/ 8);
    for (var i = 0; i < out.length; i++) {
      out[i] = data.getInt64(i * 8, Endian.little);
    }
    return out;
  }

  static String _packUuids(List<Uint8List> uuids) {
    final out = BytesBuilder(copy: false);
    for (final uuid in uuids) {
      out.add(uuid);
    }
    return base64Encode(out.takeBytes());
  }

  static List<Uint8List> _unpackUuids(Object? text) {
    if (text is! String || text.isEmpty) return const [];
    final bytes = base64Decode(text);
    if (bytes.length % 16 != 0) throw const FormatException('not uuids');
    return [
      for (var i = 0; i < bytes.length; i += 16)
        Uint8List.sublistView(bytes, i, i + 16),
    ];
  }

  /// uuid (16) + row_version (8) + updated_at (8) + device number (4).
  static const int _entrySize = 36;

  static int _deviceNumber(Object? deviceId) => deviceId is int
      ? deviceId
      : (deviceId is String ? int.tryParse(deviceId) ?? -1 : -1);
}

/// One reading of one table for a reconcile ([Reconcile.scan]): the rows in
/// rowid order — their hash, rowid and bucket.
class TableScan {
  TableScan._(this.hashes, this.rowids, this.buckets);

  final Int64List hashes;
  final Int64List rowids;
  final Uint8List buckets;

  int get count => hashes.length;

  /// The sum of every row's hash (wrapping).
  int get total {
    var sum = 0;
    for (var i = 0; i < hashes.length; i++) {
      sum += hashes[i];
    }
    return sum;
  }

  /// The 256 sums, by bucket.
  Int64List get sums {
    final out = Int64List(256);
    for (var i = 0; i < hashes.length; i++) {
      out[buckets[i]] += hashes[i];
    }
    return out;
  }
}

class _Int64Buffer {
  Int64List _data = Int64List(1024);
  int _length = 0;

  void add(int value) {
    if (_length == _data.length) {
      final grown = Int64List(_data.length * 2)..setRange(0, _length, _data);
      _data = grown;
    }
    _data[_length++] = value;
  }

  Int64List take() => Int64List.sublistView(_data, 0, _length);
}

/// What a reconcile did, as the device that ran it knows it.
class ReconcileResult {
  const ReconcileResult({
    required this.mode,
    this.up = 0,
    this.down = 0,
    this.removed = 0,
    this.waiting = 0,
    this.tables = const {},
    this.steps = 0,
  });

  /// [Reconcile.modeEpoch] or [Reconcile.modeSame].
  final String mode;

  /// Rows this device sent to the main device.
  final int up;

  /// Rows of the main device's written here.
  final int down;

  /// Rows removed here because the main device no longer has them.
  final int removed;

  /// Rows of the main device's that wait here for a row that has not
  /// arrived.
  final int waiting;

  /// The tables a row of which was written or removed here.
  final Set<String> tables;

  /// How many questions the exchange took.
  final int steps;

  bool get changedNothing => up == 0 && down == 0 && removed == 0;
}

/// One step of the exchange: the request, the answer.
typedef ReconcileExchange = Future<Map<String, Object?>> Function(
  Map<String, Object?> request,
);

/// THE DEVICE'S SIDE OF A RECONCILE (see [Reconcile]). Drives the whole
/// exchange over [exchange]; throws what [exchange] throws when the
/// connection ends (nothing needs undoing — the next one starts again).
class ReconcileClient {
  ReconcileClient({
    required this.db,
    required this.exchange,
    this.check = false,
    this.rowLimit = SyncOutbox.defaultLimit,
  });

  final Database db;
  final ReconcileExchange exchange;

  /// Asked for by the person ("check everything"), not by the main device.
  final bool check;

  /// How many rows go up, or come down, in one batch.
  final int rowLimit;

  /// A batch of rows is closed at about this many bytes of JSON, whatever
  /// [rowLimit] says (a row may carry a picture).
  static const int batchBytes = 300 * 1024;

  /// How many row hashes one message carries (8 bytes each), and how many
  /// rows' stamps (36 bytes each).
  static const int hashesPerMessage = 40000;
  static const int entriesPerMessage = 6000;

  /// How many rows are removed in one transaction.
  static const int removeChunk = 200;

  int _steps = 0;

  Future<Map<String, Object?>> _ask(Map<String, Object?> request) {
    _steps++;
    return exchange(request);
  }

  Future<ReconcileResult> run() async {
    final sync = SyncRepository(db);
    final identity = await sync.identity();
    if (identity == null || identity.role != DeviceRole.client) {
      throw const SyncRefusedException(SyncRefusal.protocol);
    }
    final begin = await _ask({
      'op': 'begin',
      'epoch': identity.epoch,
      if (check) 'check': 1,
    });
    final mode = begin['mode'] == Reconcile.modeEpoch
        ? Reconcile.modeEpoch
        : Reconcile.modeSame;
    final head = begin['head']! as int;
    // Rows a reconcile of this device wrote on the main device that it did
    // not hold, whose links are still to be compared (one that was cut).
    var upBack = ((begin['back'] as int?) ?? 0) > 0;
    final hubEpoch = (begin['epoch'] as int?) ?? identity.epoch;
    if (hubEpoch < identity.epoch) {
      // An old main device: not this shop's any more.
      throw SyncRefusedException(SyncRefusal.stale, {'epoch': hubEpoch});
    }

    final localKeys = await Reconcile._localKeys(db);
    // This device's reversals that stand in for the main device's
    // (`SyncApplier`): never compared — they are right as they are.
    final twins = <int>{
      for (final value in (await SyncStore(db).readPrefix('twin:')).values)
        if (value is int) value,
    };
    final applier = SyncApplier(db);
    final store = SyncStore(db);
    // Rows of the main device's that waited here for a parent (`pend:`)
    // were read from a log this device no longer follows (or one that was
    // cut): every row the main device holds that this device does not is
    // sent below anyway — whatever waits then waits for a reason of now.
    // (Not on a check asked for here: a check that is cut is not done
    // again, and the log it follows would not bring them back.)
    if (!check) await store.deletePrefix(SyncStore.pendingPrefix);
    // THIS PHONE WAS A FIELD PHONE AND HOLDS THE WHOLE SHOP AGAIN (app
    // 2.0.7): its rows say what the main device's say but for what was
    // withheld, and no stamp tells — every row of those tables comes anew.
    final refill = await FieldPhone.mustRefill(db);
    final omitCosts = await FieldPhone.omitsCosts(db);
    final sql = <String, SyncRowSql>{};
    final gone = <String, List<Uint8List>>{};
    final touched = <String>{};
    var up = 0;
    var down = 0;
    var waiting = 0;

    for (final table in Reconcile.tableOrder) {
      final number = SyncSchema.tableNo[table]!;
      // What an archived year came to, as the last main device said it and
      // as it waits here: this one may never have heard that the year was
      // finished. It goes up in place of what this device holds of it.
      final aside = mode == Reconcile.modeEpoch
          ? await ArchiveMirror.waitingRows(db, table)
          : const <WireRow>[];
      for (var at = 0; at < aside.length; at += rowLimit) {
        final rows = aside.skip(at).take(rowLimit).toList();
        final answer = await _ask({
          'op': 'rows',
          't': number,
          'rows': [for (final row in rows) row.toJson()],
        });
        if (((answer['back'] as int?) ?? 0) > 0) upBack = true;
        up += rows.length;
      }
      final said = {for (final row in aside) ArchiveMirror.keyOf(row)};
      final own = await ArchiveMirror.ownRows(db, table);
      final scan = await Reconcile.scan(
        db,
        table,
        localKeys: localKeys,
        skipRowids: table == 'debt_transactions' ? twins : const {},
        salt: refill && FieldCopy.columnsOf(table).isNotEmpty ? 1 << 62 : 0,
      );
      final digest = await _ask({
        'op': 'digest',
        't': number,
        'n': scan.count,
        'sum': scan.total,
      });
      if (digest['same'] == 1) continue;
      final answer = await _ask({
        'op': 'buckets',
        't': number,
        'sums': Reconcile._packInts(scan.sums),
      });
      final differing = Uint8List(256);
      for (final bucket in (answer['buckets'] as List?) ?? const []) {
        if (bucket is int && bucket >= 0 && bucket < 256) differing[bucket] = 1;
      }
      // This device's rows of those buckets, by hash.
      final mine = <int, int>{};
      final listed = <int>[];
      for (var i = 0; i < scan.count; i++) {
        if (differing[scan.buckets[i]] == 0) continue;
        mine[scan.hashes[i]] = scan.rowids[i];
        listed.add(scan.hashes[i]);
      }
      final asked = <int>[];
      for (var at = 0; at == 0 || at < listed.length; at += hashesPerMessage) {
        final end = at + hashesPerMessage < listed.length
            ? at + hashesPerMessage
            : listed.length;
        final part = await _ask({
          'op': 'list',
          't': number,
          'h': Reconcile._packInts(listed.sublist(at, end)),
          if (end >= listed.length) 'last': 1,
        });
        asked.addAll(Reconcile._unpackInts(part['asked']));
      }
      // What the main device does not hold in this state: which rows, and
      // in which state here.
      final want = <Uint8List>[];
      final goneHere = <Uint8List>[];
      final same = <Uint8List>[];
      for (var at = 0; at < asked.length; at += entriesPerMessage) {
        final end = at + entriesPerMessage < asked.length
            ? at + entriesPerMessage
            : asked.length;
        final entries = BytesBuilder(copy: false);
        final rowids = [
          for (final hash in asked.sublist(at, end))
            if (mine[hash] case final int rowid) rowid,
        ];
        for (var i = 0; i < rowids.length; i += 400) {
          final some = rowids.sublist(
            i,
            i + 400 < rowids.length ? i + 400 : rowids.length,
          );
          final rows = await db.rawQuery(
            'SELECT uuid, row_version, updated_at, device_id FROM "$table" '
            'WHERE rowid IN (${List.filled(some.length, '?').join(', ')})',
            some,
          );
          for (final row in rows) {
            final uuid = row['uuid'];
            if (uuid is! Uint8List || uuid.length != 16) continue;
            final entry = ByteData(Reconcile._entrySize);
            entry.buffer.asUint8List().setRange(0, 16, uuid);
            entry
              ..setInt64(16, (row['row_version'] as int?) ?? 0, Endian.little)
              ..setInt64(24, (row['updated_at'] as int?) ?? 0, Endian.little)
              ..setInt32(
                32,
                Reconcile._deviceNumber(row['device_id']),
                Endian.little,
              );
            entries.add(entry.buffer.asUint8List());
          }
        }
        final known = await _ask({
          'op': 'known',
          't': number,
          'e': base64Encode(entries.takeBytes()),
        });
        want.addAll(Reconcile._unpackUuids(known['want']));
        goneHere.addAll(Reconcile._unpackUuids(known['gone']));
        same.addAll(Reconcile._unpackUuids(known['same']));
      }
      if (goneHere.isNotEmpty) gone[table] = goneHere;

      // UP: whole rows, as they are now.
      for (var at = 0; at < want.length;) {
        final end = at + rowLimit < want.length ? at + rowLimit : want.length;
        final found = await SyncReader.rowsOf(
          db,
          [
            for (final uuid in want.sublist(at, end))
              {'tbl': number, 'row_uuid': uuid, 'op': SyncSchema.opInsert},
          ],
          sql,
          omitCosts: omitCosts,
        );
        final rows = <Map<String, Object?>>[];
        var bytes = 0;
        var taken = 0;
        for (final uuid in want.sublist(at, end)) {
          taken++;
          final row = found['$table:${SyncSchema.uuidText(uuid)}'];
          if (row == null) continue;
          if (said.isNotEmpty && said.contains(ArchiveMirror.keyOf(row))) {
            continue;
          }
          if (own(row)) continue;
          final json = row.toJson();
          rows.add(json);
          bytes += jsonEncode(json).length;
          if (bytes > batchBytes) break;
        }
        at += taken;
        if (rows.isEmpty) continue;
        final answer = await _ask({'op': 'rows', 't': number, 'rows': rows});
        if (((answer['back'] as int?) ?? 0) > 0) upBack = true;
        if (answer['part'] case final Object part) {
          (gone[table] ??= []).addAll(Reconcile._unpackUuids(part));
        }
        up += rows.length;
      }

      // THE SAME STAMPS, OTHER LINKS: compared by content first; the main
      // device's row (now what both say) comes down below.
      if (!refill || FieldCopy.columnsOf(table).isEmpty) {
        await _relinkSame(number, same);
      }

      // DOWN: the main device's rows this device does not hold like that.
      var from = 0;
      while (true) {
        final part = await _ask({
          'op': 'down',
          't': number,
          'at': from,
          'max': rowLimit,
        });
        final rows = [
          for (final row in (part['rows'] as List?) ?? const [])
            WireRow.fromJson((row as Map).cast<String, Object?>()),
        ];
        if (rows.isNotEmpty) {
          // Rows this device does not hold, written down FIRST: the links
          // that point at them are compared at the end (a cut keeps them).
          await _noteAbsent(table, rows);
          final cursor = await store.readInt(SyncStore.cursor);
          final result = await applier.apply(
            SyncBatch(from: cursor, upTo: cursor, head: cursor, rows: rows),
          );
          down += result.changed;
          waiting = result.waiting;
          touched.addAll(result.tables);
        }
        from = (part['next'] as int?) ?? from;
        if (part['more'] != 1) break;
      }
    }

    // A DISTRIBUTOR'S PHONE THAT BROUGHT ROWS BACK to a main device which
    // holds it for another place than the last one did (it took over and
    // had not heard of the van): they were news there — and are not this
    // phone's to keep (chaos 31220).
    if (upBack && await FieldPhone.isOne(db)) {
      final answer = await _ask({'op': 'unseen'});
      for (final MapEntry(:key, :value)
          in ((answer['rows'] as Map?) ?? const {}).entries) {
        final table = SyncSchema.tableOf(int.tryParse('$key') ?? -1);
        if (table == null) continue;
        (gone[table] ??= []).addAll(Reconcile._unpackUuids(value));
      }
    }

    // SAME EPOCH: what the main device no longer has goes here too —
    // children first, and never something this device has not sent.
    var removed = 0;
    for (final table in SyncSchema.tables.reversed) {
      final uuids = gone[table];
      if (uuids == null || table == 'debt_transactions') continue;
      final n = await _remove(table, uuids);
      if (n > 0) touched.add(table);
      removed += n;
    }

    // ROWS BROUGHT BACK, on either side: the links that point at them
    // (`Reconcile.pointingAt`).
    await _relinkBroughtBack(upBack);

    await _ask({'op': 'finish', 'down': down, 'removed': removed});
    await db.transaction((txn) async {
      final store = SyncStore(txn);
      await store.write(SyncStore.cursor, head);
      await txn.rawUpdate(
        'UPDATE local_state SET epoch = ? WHERE id = 1 AND epoch < ?',
        [hubEpoch, hubEpoch],
      );
      await Reconcile.raiseCounters(txn, identity.deviceNo);
      // A right to correct a paper was given by a main device whose books
      // are not this one's (it was put back, or replaced): asked again.
      if (mode == Reconcile.modeEpoch) {
        await store.deletePrefix(CorrectionClaims.prefix);
      }
      if (refill ||
          touched.contains('stock_movements') ||
          touched.contains('archived_stock')) {
        await FieldPhone.dropEmptyLevels(txn);
      }
      if (refill) await FieldPhone.refilled(txn);
      await FieldPhone.compared(txn);
      await CutPapers.closed(txn);
      // How many there were when a year was archived is what an average
      // starts from: rows of `archived_stock` that came with this comparison
      // (a phone that has the whole shop again) change it without a movement.
      if (refill || touched.contains('archived_stock')) {
        await AverageCosts.forgetAll(txn);
      }
      // What an older version wrote when it could not go on by itself.
      if (await store.readString(SyncStore.problem) == 'behind') {
        await store.write(SyncStore.problem, null);
      }
    });
    await AverageCosts.refreshInPieces(db);
    return ReconcileResult(
      mode: mode,
      up: up,
      down: down,
      removed: removed,
      waiting: waiting,
      tables: touched,
      steps: _steps,
    );
  }

  /// ROWS BOTH HOLD WITH THE SAME STAMPS AND OTHER LINKS ([uuids] of
  /// table [number] — a link emptied without a stamp on one side): a link
  /// that is empty on one side and set on the other takes the row it names;
  /// where a rule refuses that (a ledger entry's link is never set again),
  /// the other side empties its own. The main device stamps what it
  /// changes (`Reconcile.relink`).
  Future<void> _relinkSame(int number, List<Uint8List> uuids) async {
    final table = SyncSchema.tableOf(number);
    if (table == null || uuids.isEmpty) return;
    for (var at = 0; at < uuids.length; at += 400) {
      final some =
          uuids.sublist(at, at + 400 < uuids.length ? at + 400 : uuids.length);
      final mine = await Reconcile.linksOf(db, table, some);
      final theirs = await _ask({
        'op': 'children',
        't': number,
        'u': Reconcile._packUuids(some),
      });
      final refusedHere = await Reconcile.fillLinks(
        db,
        (theirs['refs'] as List?) ?? const [],
      );
      final answer = await _ask({
        'op': 'relink',
        'fill': mine,
        'empty': refusedHere,
      });
      await Reconcile.emptyLinks(
        db,
        (answer['refused'] as List?) ?? const [],
      );
    }
  }

  /// The rows of [rows] (the main device's, of [table]) this device does
  /// not hold: written down (`Reconcile.downPrefix`) before they are.
  Future<void> _noteAbsent(String table, List<WireRow> rows) async {
    final number = SyncSchema.tableNo[table];
    if (number == null) return;
    final sent = [
      for (final row in rows)
        if (!row.deleted) row.uuid,
    ];
    if (sent.isEmpty) return;
    final held = <String>{
      for (final row in await db.rawQuery(
        'SELECT uuid FROM "$table" '
        'WHERE uuid IN (${List.filled(sent.length, '?').join(', ')})',
        sent,
      ))
        SyncSchema.uuidText(row['uuid']),
    };
    final absent = [
      for (final uuid in sent)
        if (!held.contains(SyncSchema.uuidText(uuid)))
          SyncSchema.uuidText(uuid),
    ];
    if (absent.isEmpty) return;
    await db.transaction((txn) async {
      final store = SyncStore(txn);
      for (final hex in absent) {
        await store.write('${Reconcile.downPrefix}$number:$hex', 1);
      }
    });
  }

  /// THE LINKS THAT POINT AT ROWS BROUGHT BACK (see `Reconcile.pointingAt`).
  /// Down: the main device's links to the rows written here fill the empty
  /// ones here (what this device cannot take, the main device empties).
  /// Up ([upBack]: the main device wrote rows of this device's that it
  /// did not hold): this device's links fill the main device's (what it
  /// cannot take, this device empties).
  Future<void> _relinkBroughtBack(bool upBack) async {
    final store = SyncStore(db);
    final noted = await store.readPrefix(Reconcile.downPrefix);
    if (noted.isNotEmpty) {
      final byTable = <int, List<Uint8List>>{};
      for (final key in noted.keys) {
        final parts = key.substring(Reconcile.downPrefix.length).split(':');
        final number = parts.length == 2 ? int.tryParse(parts[0]) : null;
        final uuid = parts.length == 2 ? SyncSchema.uuidFromText(parts[1]) : null;
        if (number == null || uuid == null) continue;
        if (SyncSchema.tableOf(number) == null) continue;
        (byTable[number] ??= []).add(uuid);
      }
      final refused = <List<Object?>>[];
      for (final MapEntry(key: number, value: uuids) in byTable.entries) {
        for (var at = 0; at < uuids.length; at += 400) {
          final some = uuids.sublist(
              at, at + 400 < uuids.length ? at + 400 : uuids.length);
          final answer = await _ask({
            'op': 'pointing',
            't': number,
            'u': Reconcile._packUuids(some),
          });
          refused.addAll(await Reconcile.fillLinks(
            db,
            (answer['refs'] as List?) ?? const [],
          ));
        }
      }
      for (var at = 0; at < refused.length; at += 500) {
        await _ask({
          'op': 'unlink',
          'refs': refused.sublist(
              at, at + 500 < refused.length ? at + 500 : refused.length),
        });
      }
      await store.deletePrefix(Reconcile.downPrefix);
    }
    // What the last main device had not finished telling this one: the paper
    // may be there already, and only its void is news.
    final cut = CutPapers.toJson(await CutPapers.found(db));
    if (!upBack && cut.isEmpty) return;
    final back = await _ask({'op': 'back'});
    final refs = <List<Object?>>[];
    for (final MapEntry(:key, :value)
        in ((back['rows'] as Map?) ?? const {}).entries) {
      final table = SyncSchema.tableOf(int.tryParse('$key') ?? -1);
      if (table == null) continue;
      refs.addAll(await Reconcile.pointingAt(
        db,
        table,
        Reconcile._unpackUuids(value),
      ));
    }
    for (var at = 0;; at += 500) {
      final end = at + 500 < refs.length ? at + 500 : refs.length;
      final answer = await _ask({
        'op': 'links',
        'refs': refs.sublist(at < end ? at : end, end),
        if (end >= refs.length) ...{'done': 1, 'cut': cut},
      });
      await Reconcile.emptyLinks(
        db,
        (answer['refused'] as List?) ?? const [],
      );
      if (end >= refs.length) break;
    }
  }

  /// Removes the rows [uuids] of [table] — each chunk one short
  /// transaction, with the sync triggers standing still (this is the main
  /// device's delete, not a change made here). A row this device has
  /// changed and not sent stays; a row something here still needs stays; the
  /// sales of an archived year go the way the main device's went
  /// (`ArchiveMirror.following`).
  Future<int> _remove(String table, List<Uint8List> uuids) async {
    var removed = 0;
    // A row that another one of them names (a write-off, and what took it
    // back) can only go after that one: what is refused is tried again for
    // as long as something goes.
    var left = uuids;
    while (left.isNotEmpty) {
      final refused = <Uint8List>[];
      final n = await _removeOnce(table, left, refused);
      removed += n;
      if (n == 0) break;
      left = refused;
    }
    return removed;
  }

  Future<int> _removeOnce(
    String table,
    List<Uint8List> uuids,
    List<Uint8List> refused,
  ) async {
    final number = SyncSchema.tableNo[table];
    var removed = 0;
    for (var at = 0; at < uuids.length; at += removeChunk) {
      final some = uuids.sublist(
        at,
        at + removeChunk < uuids.length ? at + removeChunk : uuids.length,
      );
      removed += await db.transaction((txn) async {
        final kept = await ArchiveMirror.following(txn, table, some);
        await txn.rawUpdate('UPDATE local_state SET paused = 1 WHERE id = 1');
        var n = 0;
        for (final uuid in some) {
          if (kept.contains(SyncSchema.uuidText(uuid))) continue;
          final unsent = await txn.rawQuery(
            'SELECT 1 FROM change_log WHERE tbl = ? AND row_uuid = ? LIMIT 1',
            [number, uuid],
          );
          if (unsent.isNotEmpty) continue;
          try {
            n += await txn.rawDelete(
              'DELETE FROM "$table" WHERE uuid = ?',
              [uuid],
            );
          } on DatabaseException {
            // Something here still needs it (a rule of the database).
            refused.add(uuid);
          }
        }
        await txn.rawUpdate('UPDATE local_state SET paused = 0 WHERE id = 1');
        return n;
      });
    }
    return removed;
  }
}

/// THE MAIN DEVICE'S SIDE OF A RECONCILE, for one connection (see
/// [Reconcile]). Holds what one running reconcile needs in memory — one
/// table at a time; nothing of it outlives the connection.
class ReconcileHub {
  ReconcileHub({
    required this.db,
    required this.receiver,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Database db;
  final SyncReceiver receiver;
  final DateTime Function() _now;

  /// What the greeting found: the device must reconcile before anything
  /// else of the main device's log reaches it ([Reconcile.modeEpoch] /
  /// [Reconcile.modeSame]); null = nothing to do.
  String? pending;

  /// The device said at its greeting that it lacks a part of the shop's
  /// books: it is a distributor's phone, or was one until now (the owner has
  /// just ended that, perhaps here, on a main device that took over).
  bool _holdsLess = false;

  _HubRun? _run;
  final Map<String, SyncRowSql> _sql = {};

  /// AT THE GREETING: what [hello] (the device's `epoch` and `cursor`)
  /// means on this main device. True = the answer must say `reconcile`.
  /// Throws `SyncRefusal.stale` when the device knows a newer main device.
  ///
  /// [view]: what the device holds of the shop (app 2.0.7; null = all). When
  /// it is not what it was last given everything of — the owner made it a
  /// field phone, or gave it another place —, the two compare everything.
  Future<bool> greet(
    int device,
    Map<String, Object?> hello,
    DeviceIdentity identity, {
    FieldView? view,
  }) async {
    _holdsLess = hello['field'] == 1 || hello['refill'] == 1;
    final sync = SyncRepository(db);
    final his = (hello['epoch'] as int?) ?? identity.epoch;
    if (his > identity.epoch) {
      await _replaced(device, his, identity.epoch);
    }
    final cursor = (hello['cursor'] as int?) ?? 0;
    if (his < identity.epoch) {
      pending = Reconcile.modeEpoch;
      // ONCE PER EPOCH: the device's own word for how much of its log has
      // been acknowledged — its lines above that are exactly what it still
      // holds, whatever this device's count from another time says (a
      // count that is too high would make the device forget unsent work).
      // And nothing of THIS log has reached it.
      await db.transaction((txn) async {
        final store = SyncStore(txn);
        final key = '${Reconcile.positionPrefix}$device';
        if (await store.read(key) == identity.epoch) return;
        final pushed = hello['pushed'];
        final floor = await SyncRepository(txn).floor();
        await txn.rawUpdate(
          'UPDATE sync_peers SET pulled_seq = ?'
          '${pushed is int ? ', pushed_seq = ?' : ''} WHERE device_no = ?',
          [floor, if (pushed is int) pushed, device],
        );
        await store.write(key, identity.epoch);
      });
    } else if (cursor > await sync.head()) {
      // A position this log never had: the device followed another log
      // (this database was put back without the epoch going up). Nothing
      // is deleted on the strength of that.
      pending = Reconcile.modeEpoch;
    } else if (cursor < await sync.floor()) {
      pending = Reconcile.modeSame;
    } else if (await FieldCopy.given(db, device) !=
            (view?.signature ?? FieldCopy.wholeShop) ||
        (hello['field'] == 1) != (view != null) ||
        hello['refill'] == 1) {
      pending = Reconcile.modeSame;
    } else {
      pending = null;
    }
    return pending != null;
  }

  Future<Never> _replaced(int device, int his, int own) async {
    await db.transaction((txn) async {
      final store = SyncStore(txn);
      if (await store.readInt(Reconcile.replacedKey) < his) {
        await store.write(Reconcile.replacedKey, his);
        await store.write(Reconcile.replacedByKey, device);
      }
      // REPLACED, NOT MOVED (app 1.4.4): from this moment nothing new
      // enters this device's log — it hands in what it has once it knows
      // to which device (`HubChange.retireReplaced`). (A main device being
      // moved learns of its new epoch from the target: a counter of it.)
      if (await store.read('moving') == null) {
        await RemovedDevice.freezeIn(txn);
      }
    });
    throw SyncRefusedException(SyncRefusal.stale, {'epoch': own});
  }

  /// A BATCH OF THE DEVICE'S OWN WORK that arrives before its epoch
  /// reconcile is done: what the device had "seen of this log" is a
  /// position in another log — the batch is merged against everything this
  /// log still has (the changes made here since this device became what it
  /// is). Rows of tables a counter never writes are left to the reconcile
  /// (a device that WAS the main device may still hold lines of them).
  ///
  /// SAME EPOCH, BEHIND THE FLOOR: see [_deletedLongAgo].
  Future<PushBatch> adapt(PushBatch batch) async {
    if (pending == Reconcile.modeSame) {
      await _deletedLongAgo(batch);
      return batch;
    }
    if (pending != Reconcile.modeEpoch) return batch;
    return PushBatch(
      from: batch.from,
      upTo: batch.upTo,
      head: batch.head,
      // EVERY LINE THIS LOG STILL HAS counts as a change the device may
      // not have seen — NOT only those since the epoch began: a device
      // that had not pulled everything before the epoch went up holds
      // older columns than this one, and a merge that thought it had seen
      // them would give this row the device's stamps over different
      // columns (equal stamps, different rows: no compare finds that).
      cursor: await SyncRepository(db).floor(),
      pending: batch.pending,
      rows: [
        for (final row in batch.rows)
          if (SyncSchema.clientWritable.contains(row.table)) row,
      ],
    );
  }

  /// THE PUSH OF A DEVICE BEHIND THE FLOOR, SAME EPOCH (before its
  /// reconcile): a CHANGE it sends (`WireRow.cols` is not every column —
  /// so this main device had the row: it acknowledged it, or sent it) to a
  /// row that is not here, under no other name, with no tombstone: this
  /// device deleted it while the other was away, so long ago that the
  /// tombstone went with the log. Same epoch = same log, same rows, so that
  /// is proof (after a restore or a new main device it is not: the epoch
  /// differs and this is never called). The tombstone is written again —
  /// the receiver then does what it always does with a change to a row
  /// deleted here: the delete stands, what hangs on the row goes or loses
  /// the link, the row does not come back. (The rule `HandIn.sameLog`
  /// applies to a removed device's hand-in.) A row the device MADE (every
  /// column) is taken as always; a sale of an archived year is left to the
  /// receiver's archive rules.
  Future<void> _deletedLongAgo(PushBatch batch) async {
    final rows = [
      for (final row in batch.rows)
        if (!row.deleted &&
            row.cols != WireRow.allColumns &&
            SyncSchema.tableNo.containsKey(row.table) &&
            SyncSpec.keyOf(row.table) == null)
          row,
    ];
    if (rows.isEmpty) return;
    await db.transaction((txn) async {
      final store = SyncStore(txn);
      final state = await txn.rawQuery(
        'SELECT device_no FROM local_state WHERE id = 1',
      );
      final hubNo = (state.first['device_no'] as int?) ?? 0;
      List<(int, int)>? archived;
      for (final row in rows) {
        final number = SyncSchema.tableNo[row.table]!;
        final here = await txn.rawQuery(
          'SELECT 1 FROM "${row.table}" WHERE uuid = ? LIMIT 1',
          [row.uuid],
        );
        if (here.isNotEmpty) continue;
        if (await store.read(
              '${SyncStore.aliasPrefix}${row.table}:${row.uuidHex}',
            ) !=
            null) {
          continue;
        }
        final gone = await txn.rawQuery(
          'SELECT 1 FROM deleted_rows WHERE tbl = ? AND row_uuid = ? LIMIT 1',
          [number, row.uuid],
        );
        if (gone.isNotEmpty) continue;
        if (row.table == 'invoices') {
          archived ??= [
            for (final r in await txn.rawQuery(
              'SELECT range_from, range_to FROM archive_runs '
              'WHERE completed_at IS NOT NULL',
            ))
              (r['range_from']! as int, r['range_to']! as int),
          ];
          final at = row.values['created_at'];
          if (at is int && archived.any((r) => at >= r.$1 && at < r.$2)) {
            continue;
          }
        }
        await txn.rawInsert(
          'INSERT OR REPLACE INTO deleted_rows (tbl, row_uuid, row_version, '
          'deleted_at, device_no, deleted_by_user_id, natural_key) '
          'VALUES (?, ?, ?, ${SyncSchema.shopNowSql}, ?, NULL, NULL)',
          [
            number,
            row.uuid,
            ((row.values['row_version'] as int?) ?? 0) + 1,
            hubNo,
          ],
        );
      }
    });
  }

  /// One step of device [device]'s reconcile; the answer.
  Future<Map<String, Object?>> handle(
    int device,
    Map<String, Object?> request,
  ) async {
    final op = request['op'];
    if (op == 'begin') return _begin(device, request);
    final run = _run;
    if (run == null) throw const SyncRefusedException(SyncRefusal.protocol);
    switch (op) {
      case 'digest':
        return _digest(run, request);
      case 'buckets':
        return _buckets(run, request);
      case 'list':
        return _list(run, request);
      case 'known':
        return _known(run, device, request);
      case 'rows':
        return _rows(run, device, request);
      case 'down':
        return _down(run, device, request);
      case 'pointing':
        // This device's rows that point at rows written on the device.
        final table = _tableOf(request);
        return {
          'refs': await Reconcile.pointingAt(
            db,
            table,
            Reconcile._unpackUuids(request['u']),
            view: run.view,
          ),
        };
      case 'unlink':
        await Reconcile.emptyLinks(
          db,
          (request['refs'] as List?) ?? const [],
          lineBy: run.hubNo,
        );
        return const {};
      case 'back':
        return {
          'rows': {
            for (final MapEntry(:key, :value)
                in (await _broughtBack(device)).entries)
              key: Reconcile._packUuids(value),
          },
        };
      case 'unseen':
        // Of the rows it brought back, those a distributor's phone does not
        // hold.
        final unseen = <String, String>{};
        for (final MapEntry(:key, value: uuids)
            in (await _broughtBack(device)).entries) {
          final table = SyncSchema.tableOf(int.tryParse(key) ?? -1);
          final seen = table == null ? null : run.view?.where(table);
          if (seen == null) continue;
          final not = <Uint8List>[];
          for (var at = 0; at < uuids.length; at += 400) {
            final some = uuids.skip(at).take(400).toList();
            for (final row in await db.rawQuery(
              'SELECT uuid FROM "$table" t WHERE uuid IN '
              '(${List.filled(some.length, '?').join(', ')}) '
              'AND NOT COALESCE($seen, 0)',
              some,
            )) {
              not.add(row['uuid']! as Uint8List);
            }
          }
          if (not.isNotEmpty) unseen[key] = Reconcile._packUuids(not);
        }
        return {'rows': unseen};
      case 'links':
        final refused = await Reconcile.fillLinks(
          db,
          (request['refs'] as List?) ?? const [],
          lineBy: run.hubNo,
        );
        if (request['done'] == 1) {
          if (run.view != null || _holdsLess) await _goodsOfPapers(device);
          await _goodsOfCutPapers(device, request['cut']);
          await SyncStore(db).deletePrefix(Reconcile.upKeyPrefix(device));
        }
        return {'refused': refused};
      case 'children':
        // The links that are set of these rows of this device's ([same]
        // of `known`).
        return {
          'refs': await Reconcile.linksOf(
            db,
            _tableOf(request),
            Reconcile._unpackUuids(request['u']),
            view: run.view,
          ),
        };
      case 'relink':
        // The device's links fill this device's empty ones; the links of
        // this device's it could not take are emptied here.
        return {
          'refused': await Reconcile.relink(
            db,
            fill: (request['fill'] as List?) ?? const [],
            empty: (request['empty'] as List?) ?? const [],
            lineBy: run.hubNo,
          ),
        };
      case 'finish':
        return _finish(run, device, request);
      default:
        throw const SyncRefusedException(SyncRefusal.protocol);
    }
  }

  Future<Map<String, Object?>> _begin(
    int device,
    Map<String, Object?> request,
  ) async {
    final sync = SyncRepository(db);
    final identity = await sync.identity();
    if (identity == null || identity.role != DeviceRole.hub) {
      throw const SyncRefusedException(SyncRefusal.notHub);
    }
    final his = (request['epoch'] as int?) ?? identity.epoch;
    if (his > identity.epoch) await _replaced(device, his, identity.epoch);
    final mode = pending ??
        (his < identity.epoch ? Reconcile.modeEpoch : Reconcile.modeSame);
    final store = SyncStore(db);
    await store.deletePrefix(Reconcile.waitKeyPrefix(device));
    // What a push of this device left waiting here is not "gone".
    final waiting = <String>{
      for (final key
          in (await store.readPrefix(SyncStore.waitKeyPrefix(device))).keys)
        _tail(key),
    };
    final aliases = <String>{
      for (final key in (await store.readPrefix(SyncStore.aliasPrefix)).keys)
        key.substring(SyncStore.aliasPrefix.length),
    };
    // WHAT THE DEVICE IS TO HOLD, as it is now: the comparison is of that,
    // and at its end the device has been given everything of it.
    final view = await FieldView.of(db, device);
    // THE HEAD FIRST, then the tables: whatever changes here from now on
    // has a line after it.
    final head = await sync.head();
    _run = _HubRun(
      mode: mode,
      head: head,
      epoch: identity.epoch,
      hubNo: identity.deviceNo,
      since: await Reconcile.changesSince(db),
      localKeys: await Reconcile._localKeys(db),
      waitingPushed: waiting,
      aliases: aliases,
      view: view,
    );
    return {
      'op': 'begin',
      'mode': mode,
      'epoch': identity.epoch,
      'head': head,
      // Rows an earlier (cut) reconcile of this device brought back here,
      // whose links are still to be compared.
      'back': await store.countPrefix(Reconcile.upKeyPrefix(device)),
    };
  }

  /// The rows device [device]'s reconcile wrote here that this device did
  /// not hold: table number → uuids.
  Future<Map<String, List<Uint8List>>> _broughtBack(int device) async {
    final prefix = Reconcile.upKeyPrefix(device);
    final byTable = <String, List<Uint8List>>{};
    for (final key in (await SyncStore(db).readPrefix(prefix)).keys) {
      final parts = key.substring(prefix.length).split(':');
      final uuid = parts.length == 2 ? SyncSchema.uuidFromText(parts[1]) : null;
      if (uuid != null) (byTable[parts[0]] ??= []).add(uuid);
    }
    return byTable;
  }

  /// PAPERS THE LAST MAIN DEVICE HAD NOT FINISHED TELLING device [device]
  /// about ([cut], `CutPapers`), and it brought back here: they get the
  /// goods nobody has any more.
  Future<void> _goodsOfCutPapers(int device, Object? cut) async {
    for (final MapEntry(key: table, value: papers)
        in CutPapers.fromJson(cut).entries) {
      for (var i = 0; i < papers.length; i += 100) {
        final some = papers.skip(i).take(100).toList();
        await db.transaction(
          (txn) => StockKeeper.broughtBack(txn, device, table, some),
        );
      }
    }
  }

  /// A distributor's phone holds every sale, but of the goods only what
  /// moved at its own place ([FieldView.where]): the sales and returns it
  /// has just brought back here get the movements it could not send (app
  /// 2.0.7) — a few papers at a time, a sale waits for no more than those.
  Future<void> _goodsOfPapers(int device) async {
    final prefix = Reconcile.upKeyPrefix(device);
    final store = SyncStore(db);
    for (final table in const ['invoices', 'invoice_returns']) {
      final papers = [
        for (final key in (await store.readPrefix(
          '$prefix${SyncSchema.tableNo[table]}:',
        ))
            .keys)
          ?SyncSchema.uuidFromText(key.substring(key.lastIndexOf(':') + 1)),
      ];
      for (var i = 0; i < papers.length; i += 100) {
        final some = papers.skip(i).take(100).toList();
        await db.transaction(
          (txn) => StockKeeper.broughtBack(txn, device, table, some),
        );
      }
    }
  }

  /// The end of a waiting-list key: `table number:uuid`.
  static String _tail(String key) {
    final parts = key.split(':');
    return parts.length < 2
        ? key
        : '${parts[parts.length - 2]}:${parts[parts.length - 1]}';
  }

  static String _tableOf(Map<String, Object?> request) {
    final number = request['t'];
    final table = number is int ? SyncSchema.tableOf(number) : null;
    if (table == null) throw const SyncRefusedException(SyncRefusal.protocol);
    return table;
  }

  /// A YEAR THE MAIN DEVICE BEFORE THIS ONE HAD FINISHED and this one has not
  /// followed yet (`ArchiveMirror`; it became the main device before it could)
  /// is followed NOW. A device that has followed it already would be given its
  /// sales back otherwise — on top of the days that hold them, and for good:
  /// this device removes its own later without a word (chaos 30797). In the
  /// steps of the archive; a sale made here meanwhile waits for one of them at
  /// most, and what was done stays done when the connection is cut.
  Future<void> _followed() async {
    final mirror = ArchiveMirror(db);
    if (await mirror.hasWork()) await mirror.run();
  }

  Future<Map<String, Object?>> _digest(
    _HubRun run,
    Map<String, Object?> request,
  ) async {
    final table = _tableOf(request);
    if (table == 'invoices') await _followed();
    final scan = await Reconcile.scan(
      db,
      table,
      localKeys: run.localKeys,
      view: run.view,
    );
    final same = scan.count == request['n'] && scan.total == request['sum'];
    run.table = same ? null : _HubTable(table, scan);
    return {'same': same ? 1 : 0};
  }

  _HubTable _current(_HubRun run, Map<String, Object?> request) {
    final table = run.table;
    if (table == null || table.name != _tableOf(request)) {
      throw const SyncRefusedException(SyncRefusal.protocol);
    }
    return table;
  }

  Future<Map<String, Object?>> _buckets(
    _HubRun run,
    Map<String, Object?> request,
  ) async {
    final table = _current(run, request);
    final theirs = Reconcile._unpackInts(request['sums']);
    if (theirs.length != 256) {
      throw const SyncRefusedException(SyncRefusal.protocol);
    }
    final mine = table.scan.sums;
    final differing = [
      for (var i = 0; i < 256; i++)
        if (mine[i] != theirs[i]) i,
    ];
    table.index(differing);
    return {'buckets': differing};
  }

  Future<Map<String, Object?>> _list(
    _HubRun run,
    Map<String, Object?> request,
  ) async {
    final table = _current(run, request);
    final asked = <int>[];
    for (final hash in Reconcile._unpackInts(request['h'])) {
      if (!table.match(hash)) asked.add(hash);
    }
    return {'asked': Reconcile._packInts(asked)};
  }

  Future<Map<String, Object?>> _known(
    _HubRun run,
    int device,
    Map<String, Object?> request,
  ) async {
    final table = _current(run, request);
    final packed = request['e'];
    final bytes = packed is String ? base64Decode(packed) : Uint8List(0);
    if (bytes.length % Reconcile._entrySize != 0) {
      throw const SyncRefusedException(SyncRefusal.protocol);
    }
    final data = ByteData.sublistView(bytes);
    final number = SyncSchema.tableNo[table.name]!;
    final once = SyncSpec.writtenOnce.contains(table.name);
    final seen = run.view?.where(table.name);
    final want = <Uint8List>[];
    final gone = <Uint8List>[];
    // THE SAME STAMPS, ANOTHER HASH: the links differ ([Reconcile.scan]).
    final same = <Uint8List>[];
    for (var at = 0; at < bytes.length; at += Reconcile._entrySize * 200) {
      final end = at + Reconcile._entrySize * 200 < bytes.length
          ? at + Reconcile._entrySize * 200
          : bytes.length;
      final uuids = [
        for (var i = at; i < end; i += Reconcile._entrySize)
          Uint8List.sublistView(bytes, i, i + 16),
      ];
      final marks = List.filled(uuids.length, '?').join(', ');
      final here = <String, Map<String, Object?>>{
        for (final row in await db.rawQuery(
          'SELECT uuid, row_version, updated_at, device_id, '
          '${seen == null ? '1' : 'COALESCE($seen, 0)'} AS seen '
          'FROM "${table.name}" t WHERE uuid IN ($marks)',
          uuids,
        ))
          SyncSchema.uuidText(row['uuid']): row,
      };
      // How many times the main device changed each (not: how many lines
      // — `ReconcileChanges`, the receiver's own count).
      final changedHere =
          run.mode == Reconcile.modeEpoch && here.isNotEmpty && !once
              ? await ReconcileChanges.count(
                  db,
                  table.name,
                  uuids,
                  after: run.since,
                  device: device,
                )
              : const <String, int>{};
      for (var i = 0; i < uuids.length; i++) {
        final uuid = uuids[i];
        final hex = SyncSchema.uuidText(uuid);
        final offset = at + i * Reconcile._entrySize;
        final version = data.getInt64(offset + 16, Endian.little);
        final stamp = data.getInt64(offset + 24, Endian.little);
        final by = data.getInt32(offset + 32, Endian.little);
        final mine = here[hex];
        if (mine == null) {
          if (run.mode == Reconcile.modeEpoch) {
            want.add(uuid);
            table.reported[hex] = (version, stamp, by);
          } else if (!run.waitingPushed.contains('$number:$hex') &&
              !run.aliases.contains('${table.name}:$hex')) {
            gone.add(uuid);
          }
          continue;
        }
        if (mine['seen'] != 1) {
          // Here, and not for a field phone to hold: it goes there.
          gone.add(uuid);
          continue;
        }
        // A ROW THAT IS WRITTEN ONCE says the same everywhere — but its
        // STAMPS may not (a stamp from a wrong clock the main device took
        // as "a moment from now", and the device had not pulled that line
        // before its position stopped meaning anything): it is never taken
        // up, and THE MAIN DEVICE'S COPY GOES DOWN (not kept here) — the
        // device takes the stamps (the columns are the same; no rule of the
        // database guards a stamp). Written once = byte-identical
        // everywhere.
        final myVersion = (mine['row_version'] as int?) ?? 0;
        final order = _compare(
          version,
          stamp,
          by,
          myVersion,
          (mine['updated_at'] as int?) ?? 0,
          Reconcile._deviceNumber(mine['device_id']),
        );
        if (order == 0) {
          same.add(uuid);
          continue;
        }
        if (once) continue;
        if (run.mode != Reconcile.modeEpoch) continue;
        final others = changedHere[hex] ?? 0;
        // The same rule the receiver applies (`_reconciled`): asked for
        // only when it can win something.
        final wanted = others == 0
            ? order > 0
            : table.name == 'voucher_codes' || version > myVersion - others;
        if (wanted) {
          want.add(uuid);
          table.reported[hex] = (version, stamp, by);
        }
      }
    }
    return {
      'want': Reconcile._packUuids(want),
      'gone': Reconcile._packUuids(gone),
      if (same.isNotEmpty) 'same': Reconcile._packUuids(same),
    };
  }

  static int _compare(int v1, int s1, int d1, int v2, int s2, int d2) {
    if (v1 != v2) return v1 < v2 ? -1 : 1;
    if (s1 != s2) return s1 < s2 ? -1 : 1;
    if (d1 != d2) return d1 < d2 ? -1 : 1;
    return 0;
  }

  Future<Map<String, Object?>> _rows(
    _HubRun run,
    int device,
    Map<String, Object?> request,
  ) async {
    if (run.mode != Reconcile.modeEpoch) {
      throw const SyncRefusedException(SyncRefusal.protocol);
    }
    final rows = [
      for (final row in (request['rows'] as List?) ?? const [])
        WireRow.fromJson((row as Map).cast<String, Object?>()),
    ];
    final taken = await receiver.reconcile(
      device,
      rows,
      guard: run.guard,
      waitPrefix: Reconcile.waitKeyPrefix(device),
      since: run.since,
      backPrefix: Reconcile.upKeyPrefix(device),
    );
    run.up += taken.written;
    run.skipped += taken.skipped;
    run.touched.addAll(taken.tables);
    // A YEAR THIS DEVICE HAS STILL TO FINISH: what the main device before it
    // had added up so far is counted from the sales here, and said again when
    // the year is done. The device does not keep it beside those sales.
    final part = [
      for (final row in rows)
        if ((row.table == 'archived_days' || row.table == 'archived_stock') &&
            await ArchiveMirror.unfinishedHere(db, row))
          row.uuid,
    ];
    return {
      'written': taken.written,
      'waiting': taken.waiting,
      'back': taken.back,
      if (part.isNotEmpty) 'part': Reconcile._packUuids(part),
    };
  }

  Future<Map<String, Object?>> _down(
    _HubRun run,
    int device,
    Map<String, Object?> request,
  ) async {
    final table = _current(run, request);
    final rowids = table.unmatched();
    var at = (request['at'] as int?) ?? 0;
    if (at < 0) at = 0;
    final asked = request['max'];
    final limit = asked is int && asked > 0 && asked <= 400
        ? asked
        : SyncOutbox.defaultLimit;
    final end = at + limit < rowids.length ? at + limit : rowids.length;
    final out = <Map<String, Object?>>[];
    var next = at;
    if (end > at) {
      final some = rowids.sublist(at, end);
      final view = run.view;
      final sql = _sql['${view?.signature}/${table.name}'] ??=
          await SyncRowSql.of(db, table.name, view: view);
      final found = await db.rawQuery(
        '${sql.select.replaceFirst('SELECT ', 'SELECT t.rowid AS "@rowid", ')} '
        'WHERE t.rowid IN (${List.filled(some.length, '?').join(', ')})'
        '${sql.andVisible} ORDER BY t.rowid',
        some,
      );
      // The rows of this very reconcile that wait here must not be
      // answered with this device's older state.
      final number = SyncSchema.tableNo[table.name];
      final waiting = <String>{
        for (final key in (await SyncStore(db)
                .readPrefix(Reconcile.waitKeyPrefix(device)))
            .keys)
          _tail(key),
      };
      var bytes = 0;
      next = end;
      for (var i = 0; i < found.length; i++) {
        final row = sql.toWire(found[i]);
        final hex = row.uuidHex;
        if (waiting.contains('$number:$hex')) {
          continue;
        }
        final reported = table.reported[hex];
        if (reported != null &&
            reported.$1 == row.values['row_version'] &&
            reported.$2 == row.values['updated_at'] &&
            reported.$3 ==
                Reconcile._deviceNumber(row.values['device_id'])) {
          // Taken as the device sent it.
          continue;
        }
        final json = row.toJson();
        out.add(json);
        bytes += jsonEncode(json).length;
        if (bytes > ReconcileClient.batchBytes && i + 1 < found.length) {
          // The rest of these the next time (both lists are in rowid
          // order).
          next = at + some.indexOf(found[i]['@rowid']! as int) + 1;
          break;
        }
      }
    }
    run.down += out.length;
    return {'rows': out, 'next': next, 'more': next < rowids.length ? 1 : 0};
  }

  Future<Map<String, Object?>> _finish(
    _HubRun run,
    int device,
    Map<String, Object?> request,
  ) async {
    final down = request['down'];
    final removed = request['removed'];
    final waiting = await db.transaction((txn) async {
      final active = await txn.rawQuery(
        'SELECT name FROM devices WHERE device_no = ? AND revoked_at IS NULL',
        [device],
      );
      if (active.isEmpty) {
        throw const SyncRefusedException(SyncRefusal.revoked);
      }
      final store = SyncStore(txn);
      final prefix = Reconcile.waitKeyPrefix(device);
      final waiting = await store.countPrefix(prefix);
      await store.deletePrefix(prefix);
      // The device stands at H0 of THIS log now, whatever was written
      // down for it before.
      await txn.rawUpdate(
        'UPDATE sync_peers SET pulled_seq = ? WHERE device_no = ?',
        [run.head, device],
      );
      await store.write('${Reconcile.awaitPrefix}$device', null);
      await FieldCopy.gave(txn, device, run.view);
      await store.write(
        SyncStore.deviceKey(device, SyncStore.deviceSyncAt),
        _now().toUtc().millisecondsSinceEpoch,
      );
      await Reconcile.raiseCounters(txn, run.hubNo);
      final name = active.first['name'] as String?;
      await AuditRepository(txn).log(
        AuditAction.syncReconcile,
        entityType: 'sync',
        details: {
          'device': device,
          'device_name': name == null || name.isEmpty ? null : name,
          'mode': run.mode,
          'rows_up': run.up,
          'rows_down': down is int ? down : run.down,
          'removed': removed is int && removed > 0 ? removed : null,
          'waiting': waiting > 0 ? waiting : null,
          'not_taken': run.skipped > 0 ? run.skipped : null,
        },
      );
      return waiting;
    });
    final result = ReconcileTaken(
      written: run.up,
      waiting: waiting,
      skipped: run.skipped,
      tables: run.touched,
    );
    _run = null;
    pending = null;
    last = result;
    return {'ok': 1, 'waiting': waiting};
  }

  /// What the reconcile that finished last on this connection wrote here
  /// (for whoever shows this device's data: it must read again).
  ReconcileTaken? last;
}

class _HubRun {
  _HubRun({
    required this.mode,
    required this.head,
    required this.epoch,
    required this.hubNo,
    required this.since,
    required this.localKeys,
    required this.waitingPushed,
    required this.aliases,
    this.view,
  });

  /// What a field phone holds (null = the whole shop).
  final FieldView? view;

  final String mode;
  final int head;
  final int epoch;
  final int hubNo;

  /// [Reconcile.changesSince]: lines after it are changes made here since
  /// the epoch began.
  final int since;
  final Set<String> localKeys;

  /// `table number:uuid` of the rows a push of the device left waiting.
  final Set<String> waitingPushed;

  /// `table:uuid` a device's row is known here under another uuid.
  final Set<String> aliases;
  final ReconcileGuard guard = ReconcileGuard();
  _HubTable? table;
  int up = 0;
  int down = 0;
  int skipped = 0;
  final Set<String> touched = {};
}

/// The table a reconcile is at, on the main device.
class _HubTable {
  _HubTable(this.name, this.scan);

  final String name;
  final TableScan scan;

  /// The rows of the differing buckets, by hash (indices into [scan]).
  Int32List _byHash = Int32List(0);
  Uint8List _matched = Uint8List(0);

  /// uuid (hex) → the state the device said it holds, for the rows asked
  /// of it.
  final Map<String, (int, int, int)> reported = {};

  void index(List<int> differing) {
    final wanted = Uint8List(256);
    for (final bucket in differing) {
      wanted[bucket] = 1;
    }
    final picked = <int>[
      for (var i = 0; i < scan.count; i++)
        if (wanted[scan.buckets[i]] == 1) i,
    ]..sort((a, b) => scan.hashes[a].compareTo(scan.hashes[b]));
    _byHash = Int32List.fromList(picked);
    _matched = Uint8List(picked.length);
  }

  /// Whether this device holds a row in exactly the state [hash].
  bool match(int hash) {
    var low = 0;
    var high = _byHash.length - 1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      final value = scan.hashes[_byHash[mid]];
      if (value == hash) {
        _matched[mid] = 1;
        return true;
      }
      if (value < hash) {
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return false;
  }

  List<int>? _unmatched;

  /// The rowids of this device's rows the other one does not hold in that
  /// state, in rowid order.
  List<int> unmatched() => _unmatched ??= [
        for (var i = 0; i < _byHash.length; i++)
          if (_matched[i] == 0) scan.rowids[_byHash[i]],
      ]..sort();
}
