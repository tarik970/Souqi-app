part of 'sync_receiver.dart';

/// What one batch of a RECONCILE did on the main device
/// ([ReconcileReceive.reconcile]).
class ReconcileTaken {
  const ReconcileTaken({
    this.written = 0,
    this.waiting = 0,
    this.skipped = 0,
    this.back = 0,
    this.tables = const {},
  });

  /// Rows written here that this device did NOT hold (written down under
  /// the reconcile's `backPrefix`: the links that point at them are
  /// compared before it ends).
  final int back;

  /// Rows inserted or changed here.
  final int written;

  /// Rows of this reconcile that cannot be written yet (each waits for a
  /// row that has not arrived).
  final int waiting;

  /// Rows the main device does not take at all (a sale of a period it has
  /// archived, a setting that is one device's own, a device it knows under
  /// another row).
  final int skipped;
  final Set<String> tables;
}

/// What the main device remembers ACROSS the batches of one reconcile — in
/// memory only: a reconcile that is cut starts again from the beginning.
class ReconcileGuard {
  /// table → the rows (uuid, hex) the main device did not take: whatever
  /// hangs on one of them is not taken either.
  final Map<String, Set<String>> skipped = {};

  /// The periods this device has archived ([ArchiveMirror.takenRanges]).
  /// Read once per batch: a year may be on its way into the archive.
  List<(int, int)>? _archived;
  Set<String>? _localKeys;
}

/// A DEVICE'S ROWS IN A RECONCILE (app 1.4.3, `reconcile.dart`): the main
/// device's log is not the log the device's position refers to (another
/// device became the main device; the main device was restored from a
/// backup), so nothing says what the device has seen — the two compare what
/// they HOLD, and the device sends every row the main device lacks or holds
/// in an older state.
///
/// Unlike a push ([SyncReceiver.receive]):
/// - NO POSITIONS. A batch may arrive twice, or again after a cut: a row
///   that is already here as it was sent changes nothing.
/// - EVERY TABLE IS TAKEN, also those a counter may not write: the device
///   does not claim to have changed the row, it holds a copy of it that the
///   main device has lost.
/// - NOTHING IS DELETED. A reconcile carries rows, never "this is gone".
/// - WHICH OF TWO STATES OF A ROW IS NEWER — nothing says which columns the
///   device "changed": its row is whole. See [_ReconcileRows._reconciled].
/// - THE WAITING LIST IS ITS OWN (`Reconcile.waitPrefix`): a push must never
///   retry these rows under a push's rules (which would send a row of a
///   table that is not a counter's straight back as "deleted").
extension ReconcileReceive on SyncReceiver {
  /// One batch, one transaction. [waitPrefix]: where the rows of this
  /// device's reconcile wait (`Reconcile.waitKeyPrefix`).
  Future<ReconcileTaken> reconcile(
    int deviceNo,
    List<WireRow> rows, {
    required ReconcileGuard guard,
    required String waitPrefix,
    int? since,
    String? backPrefix,
  }) =>
      _db.transaction((txn) async {
        final peers = await txn.rawQuery(
          'SELECT 1 FROM sync_peers p JOIN devices d '
          'ON d.device_no = p.device_no '
          'WHERE p.device_no = ? AND d.revoked_at IS NULL',
          [deviceNo],
        );
        if (peers.isEmpty) {
          throw const SyncRefusedException(SyncRefusal.revoked);
        }
        final state = await txn.rawQuery(
          'SELECT device_no FROM local_state WHERE id = 1',
        );
        final hubNo = (state.first['device_no'] as int?) ?? 0;
        final floor = await SyncRepository(txn).floor();
        await txn.rawUpdate('UPDATE local_state SET paused = 1 WHERE id = 1');
        guard._archived = null;
        final store = SyncStore(txn);
        final run = _Receive(
          txn: txn,
          store: store,
          device: deviceNo,
          hubNo: hubNo,
          // "Since the epoch began" (`Reconcile.changesSince`): the lines
          // after [since] — never below the floor (lines below it are gone).
          cursor: since != null && since > floor ? since : floor,
          aliases: {
            for (final MapEntry(:key, :value) in (await store
                    .readPrefix(SyncStore.aliasPrefix))
                .entries)
              if (value is String)
                key.substring(SyncStore.aliasPrefix.length): value,
          },
          blind: false,
          nowMs: _now().toUtc().millisecondsSinceEpoch,
          tables: _tables,
          sql: _sql,
          merge: _merge,
        )..reconcile = true;

        final waiting = <String, WireRow>{};
        final stored = await store.readPrefix(waitPrefix);
        for (final value in stored.values) {
          final row = WireRow.fromJson(
            (jsonDecode(value! as String) as Map).cast<String, Object?>(),
          );
          waiting[SyncReceiver._key(row)] = row;
        }
        // Rows that waited since an earlier batch: their table's DOWN may
        // have passed them by ([_toldAgain]).
        final earlier = {...waiting.keys};
        final mark = Sqflite.firstIntValue(
              await txn.rawQuery('SELECT MAX(seq) FROM change_log'),
            ) ??
            0;
        // Rows of earlier messages that get in with this one — what the main
        // device does about a row once it is in, it does about these too
        // (app 2.0.0, chaos 24002: a counter's goods had waited for their
        // sale, and the count they came before was never put right).
        final late = <WireRow>[];
        final why = <String, String>{};
        var skipped = 0;
        // The rows this main device did not have: customers among them are
        // the only ones that can be a customer made twice
        // ([CustomerRules.afterBatch] below); any of them written here is
        // a row brought back, whose links are compared later
        // ([backPrefix]).
        final fresh = <String>{};
        final absent = <WireRow>[];
        // (Rows that waited from an earlier batch may get in now too.)
        for (final sent in [...rows, ...waiting.values]) {
          if (sent.deleted || !SyncSchema.tableNo.containsKey(sent.table)) {
            continue;
          }
          final here = await txn.rawQuery(
            'SELECT 1 FROM "${sent.table}" WHERE uuid = ? LIMIT 1',
            [sent.uuid],
          );
          if (here.isNotEmpty) continue;
          absent.add(sent);
          if (sent.table == 'customers') fresh.add(sent.uuidHex);
        }
        for (final sent in rows) {
          final key = SyncReceiver._key(sent);
          waiting.remove(key);
          final row = await _prepare(txn, run, guard, sent);
          if (row == null) {
            skipped++;
            continue;
          }
          final refused = await run.apply(row);
          if (refused != null) {
            waiting[key] = row;
            why[key] = refused;
          } else if (earlier.contains(key)) {
            await _toldAgain(txn, run, row, mark);
          }
        }
        run.waiting = waiting;
        var progress =
            waiting.isNotEmpty && (run.written > 0 || why.isNotEmpty);
        while (progress) {
          progress = false;
          for (final MapEntry(:key, value: row) in List.of(waiting.entries)) {
            final refused = await run.apply(row);
            if (refused == null) {
              waiting.remove(key);
              progress = true;
              if (earlier.contains(key)) {
                late.add(row);
                await _toldAgain(txn, run, row, mark);
              }
            } else {
              why[key] = refused;
            }
          }
          if (!progress) {
            // Rows that wait for each other (a cashier who changed their own
            // record): one gets in without the link, the others follow.
            final opened = await run.openACircle();
            if (opened != null) {
              progress = true;
              if (earlier.contains(SyncReceiver._key(opened))) {
                late.add(opened);
                await _toldAgain(txn, run, opened, mark);
              }
            }
          }
        }
        await run.payLinks();
        if (stored.isNotEmpty || waiting.isNotEmpty) {
          await store.deletePrefix(waitPrefix);
          var n = 0;
          for (final MapEntry(:key, value: row) in waiting.entries) {
            await txn.insert('sync_state', {
              'key': '$waitPrefix${(n++).toString().padLeft(9, '0')}:'
                  '${SyncSchema.tableNo[row.table]}:${row.uuidHex}',
              'value': jsonEncode({...row.toJson(), 'why': ?why[key]}),
            });
          }
        }
        // What a PUSH of this device left waiting may have waited for a row
        // that has just arrived: tried again, under a push's rules.
        if (run.written > 0) {
          late.addAll(await _retryPushed(txn, run, store, deviceNo));
        }
        var back = 0;
        if (backPrefix != null) {
          for (final sent in absent) {
            final here = await txn.rawQuery(
              'SELECT 1 FROM "${sent.table}" WHERE uuid = ? LIMIT 1',
              [sent.uuid],
            );
            if (here.isEmpty) continue;
            back++;
            await store.write(
              '$backPrefix${SyncSchema.tableNo[sent.table]}:${sent.uuidHex}',
              1,
            );
          }
        }
        await txn.rawUpdate('UPDATE local_state SET paused = 0 WHERE id = 1');
        // What the main device does once ANY device's rows are in (with the
        // triggers on — its own changes, they travel): rows of a customer
        // merged away, a customer twice, an account renewed twice while
        // apart; products deleted and made again.
        await CustomerRules.afterBatch(txn, deviceNo, [
          for (final row in rows)
            if (row.table != 'customers' || fresh.contains(row.uuidHex)) row,
          ...late,
        ]);
        await run.writeNotes();
        await run.revival.finish();
        await StockKeeper.afterBatch(txn, deviceNo, [...rows, ...late]);
        return ReconcileTaken(
          written: run.written,
          waiting: waiting.length,
          skipped: skipped,
          back: back,
          tables: run.touched,
        );
      });

  /// A ROW THAT WAITED PAST ITS TABLE'S DOWN (chaos 1112: products that
  /// waited for a user the device made while apart — the users come up
  /// after the products) is taken at last. The DOWN did not answer it (a
  /// waiting row is not answered with this device's older state), and the
  /// lines that changed it here lie below the device's position after the
  /// reconcile: when the Hub's row is not what the device sent (merged,
  /// held newer here, the same content under other stamps) and nothing of
  /// this batch said it, the Hub says it again — one copy everywhere,
  /// stamps too.
  Future<void> _toldAgain(
    Transaction txn,
    _Receive run,
    WireRow row,
    int mark,
  ) async {
    final here = await txn.rawQuery(
      'SELECT row_version, updated_at, device_id FROM "${row.table}" '
      'WHERE uuid = ? LIMIT 1',
      [row.uuid],
    );
    if (here.isEmpty || _compareStamps(row.values, here.first) == 0) return;
    final said = await txn.rawQuery(
      'SELECT 1 FROM change_log WHERE seq > ? AND tbl = ? AND row_uuid = ? '
      'AND (device_no IS NULL OR device_no != ?) LIMIT 1',
      [mark, SyncSchema.tableNo[row.table], row.uuid, run.device],
    );
    if (said.isNotEmpty) return;
    await run._line(row.table, row.uuid, SyncSchema.opUpdate, asSent: false);
  }

  /// Returns the rows that got in.
  Future<List<WireRow>> _retryPushed(
    Transaction txn,
    _Receive run,
    SyncStore store,
    int deviceNo,
  ) async {
    final prefix = SyncStore.waitKeyPrefix(deviceNo);
    final stored = await store.readPrefix(prefix);
    final done = <WireRow>[];
    if (stored.isEmpty) return done;
    run.reconcile = false;
    try {
      var progress = true;
      while (progress) {
        progress = false;
        for (final MapEntry(:key, :value) in List.of(stored.entries)) {
          final row = WireRow.fromJson(
            (jsonDecode(value! as String) as Map).cast<String, Object?>(),
          );
          if (await run.apply(row) == null) {
            stored.remove(key);
            done.add(row);
            await store.write(key, null);
            progress = true;
          }
        }
      }
    } finally {
      run.reconcile = true;
    }
    return done;
  }

  /// [row] as the main device takes it; null = it does not take it.
  Future<WireRow?> _prepare(
    Transaction txn,
    _Receive run,
    ReconcileGuard guard,
    WireRow row,
  ) async {
    if (row.deleted || !SyncSchema.tableNo.containsKey(row.table)) return null;
    var values = row.values;
    switch (row.table) {
      case 'settings':
        // A device's own settings stay its own.
        final local = guard._localKeys ??= {
          for (final r in await txn.query('local_setting_keys'))
            r['key']! as String,
        };
        if (local.contains(values['key'])) return null;
      case 'devices':
        // The list of devices is the main device's: a device it does not
        // know at all is put on it (its number is taken, its rows name it)
        // — never as the main device —, and nothing else is touched.
        final known = await txn.rawQuery(
          'SELECT 1 FROM devices WHERE uuid = ? OR device_no = ? '
          'OR install_id = ? LIMIT 1',
          [row.uuid, values['device_no'], values['install_id']],
        );
        if (known.isNotEmpty) return null;
        values = {...values, 'is_hub': 0};
      case 'archived_days' || 'archived_stock':
        // Of a year whose sales this device still holds (it became the main
        // device before it had followed the archive): the sales are counted
        // from the invoices here, and these wait (`ArchiveMirror`).
        // A year that is not finished here is this device's to finish, from
        // its own invoices: what another one had been told so far is a part.
        if (await ArchiveMirror.unfinishedHere(txn, row)) return null;
        if (await ArchiveMirror.divert(txn, row)) return null;
      case 'invoices':
        // A SALE OF A PERIOD THIS DEVICE HAS ARCHIVED and no longer holds
        // as rows: the device's copy is the same sale, counted in the
        // archive's totals already. (A sale the shop has never seen goes up
        // with the device's own log, before the reconcile — that one is
        // taken.)
        final archived =
            guard._archived ??= await ArchiveMirror.takenRanges(txn);
        final at = values['created_at'];
        if (at is int && archived.any((r) => at >= r.$1 && at < r.$2)) {
          final here = await txn.rawQuery(
            'SELECT 1 FROM invoices WHERE uuid = ? LIMIT 1',
            [row.uuid],
          );
          if (here.isEmpty) {
            (guard.skipped['invoices'] ??= {}).add(row.uuidHex);
            return null;
          }
        }
    }
    // What hangs on a row that was not taken is not taken either; what
    // merely points at one loses the link.
    final table = await run._table(row.table);
    Map<String, String?>? parents;
    for (final MapEntry(key: column, value: uuid) in row.parents.entries) {
      if (uuid == null) continue;
      final parent = table.parentOf(column, values);
      if (parent == null) continue;
      if (!(guard.skipped[parent]?.contains(uuid) ?? false)) continue;
      if (table.cascade.contains(column) ||
          !table.canBeEmpty(column) ||
          (row.table == 'stock_movements' &&
              await ArchiveMirror.foldedMovement(txn, values))) {
        (guard.skipped[row.table] ??= {}).add(row.uuidHex);
        return null;
      }
      (parents ??= {...row.parents})[column] = null;
    }
    if (parents == null && identical(values, row.values)) return row;
    return WireRow(
      table: row.table,
      uuid: row.uuid,
      seq: row.seq,
      values: values,
      parents: parents ?? row.parents,
    );
  }
}

/// The stamps of a row: which of two states of the same row is the newer.
/// Compared by version, then by when it was written, then by the number of
/// the device that wrote it (so that two devices always agree).
int _compareStamps(Map<String, Object?> a, Map<String, Object?> b) {
  int number(Object? value) =>
      value is int ? value : (value is String ? int.tryParse(value) ?? -1 : -1);
  for (final column in const ['row_version', 'updated_at', 'device_id']) {
    final x = number(a[column]);
    final y = number(b[column]);
    if (x != y) return x < y ? -1 : 1;
  }
  return 0;
}

/// HOW MANY TIMES THE MAIN DEVICE CHANGED A ROW since a line of its log —
/// the changes NOT written for [device] (the device that reconciles): what
/// a reconcile subtracts from the row's version to find the state those
/// changes started from ([_ReconcileRows._reconciled], `Reconcile`'s
/// `known`). The log does not keep a version per line, so the lines are
/// counted as the changes they are (chaos 1120):
/// - A LINE THAT CHANGED NOTHING is not counted: an update line without
///   columns is the main device saying its row again (a device's change it
///   did not take, a twin, a ledger entry's stamps) — the row stayed as it
///   was.
/// - A VOID IS ONE CHANGE. `trg_invoice_void_stamp` (migration_v14 — the
///   only trigger of the schema that updates its own row) fills who voided
///   and in which shift from inside the void's statement; when it runs
///   before the sync trigger, the row's update trigger writes a line for
///   that nested update and then one for the void itself, both under the
///   SAME version. The first of such a pair (its columns are only those
///   two, the next line of the log is the void of the same row, written by
///   the same device at the same moment) is not counted. In the other order
///   the two are two versions, and two lines.
/// Lines cut below the floor are not seen at all (the caller starts there).
abstract final class ReconcileChanges {
  static final Expando<(int, int)> _voidMasks = Expando();

  /// [uuids] of [table] → how many changes (rows without any are left out).
  static Future<Map<String, int>> count(
    DatabaseExecutor db,
    String table,
    List<Uint8List> uuids, {
    required int after,
    required int device,
  }) async {
    if (uuids.isEmpty) return const {};
    final update = SyncSchema.opUpdate;
    final args = <Object?>[SyncSchema.tableNo[table], ...uuids, after, device];
    var nested = '';
    if (table == 'invoices') {
      final (stamp, voided) =
          _voidMasks[db] ??= await _masksOfVoid(db);
      if (stamp != 0 && voided != 0) {
        nested = ' AND NOT (c.op = $update AND (c.cols & ?) = 0 '
            'AND EXISTS (SELECT 1 FROM change_log o WHERE o.seq = c.seq + 1 '
            'AND o.tbl = c.tbl AND o.row_uuid = c.row_uuid AND o.op = $update '
            'AND o.at = c.at AND o.device_no IS c.device_no '
            'AND (o.cols & ?) != 0))';
        args
          ..add(~stamp)
          ..add(voided);
      }
    }
    final rows = await db.rawQuery(
      'SELECT c.row_uuid, COUNT(*) AS n FROM change_log c '
      'WHERE c.tbl = ? '
      'AND c.row_uuid IN (${List.filled(uuids.length, '?').join(', ')}) '
      'AND c.seq > ? AND (c.device_no IS NULL OR c.device_no != ?) '
      'AND NOT (c.op = $update AND COALESCE(c.cols, 0) = 0)$nested '
      'GROUP BY c.row_uuid',
      args,
    );
    return {
      for (final row in rows)
        SyncSchema.uuidText(row['row_uuid']): (row['n'] as int?) ?? 0,
    };
  }

  /// (the bits of `voided_by_user_id` and `void_shift_id`, the bit of
  /// `voided_at`) in an invoices line's columns; (0, 0) when they cannot be
  /// told apart.
  static Future<(int, int)> _masksOfVoid(DatabaseExecutor db) async {
    final columns = await SyncSchema.mergeColumns(db, 'invoices');
    int bit(String column) {
      final index = columns.indexOf(column);
      return index < 0 ? 0 : 1 << SyncSchema.columnBit(index);
    }

    final stamp = bit('voided_by_user_id') | bit('void_shift_id');
    final voided = bit('voided_at');
    return stamp & voided == 0 ? (stamp, voided) : (0, 0);
  }
}

extension _ReconcileRows on _Receive {
  /// How many times the main device changed the row ([ReconcileChanges]) —
  /// its own changes and what it took from others, "since it became what
  /// it is" (its log reaches back no further).
  Future<int> _othersLines(String table, Uint8List uuid) async =>
      (await ReconcileChanges.count(
        txn,
        table,
        [uuid],
        after: cursor,
        device: device,
      ))
          .values
          .fold<int>(0, (a, b) => a + b);

  /// A ROW BOTH HOLD, IN DIFFERENT STATES ([local] here, [incoming] the
  /// device's whole row).
  ///
  /// - NOBODY CHANGED IT HERE since this device became what it is (no line
  ///   of its log speaks of it, but for the device's own): the two states
  ///   are two points of one history, and THE NEWER ONE STANDS WHOLE — the
  ///   device's is taken as it is, stamps and all; the main device's goes
  ///   down to the device.
  /// - IT WAS CHANGED HERE (N changes — counted as versions, not as lines:
  ///   [ReconcileChanges]): when the device's state is no newer than what
  ///   those changes started from (its version is not above this row's
  ///   version minus N), the row here already contains it and stands.
  ///   Otherwise both went on from a common state: the columns changed here
  ///   are merged by the ordinary rule (the later change wins, a tie goes
  ///   to the main device), every other column takes the device's, and the
  ///   row is the main device's from here on (it goes down to everybody).
  ///
  /// "Kept" is not noted: the device did not make a competing change, it
  /// held an older state. What the device's row REPLACED is noted like any
  /// conflict.
  Future<String?> _reconciled(
    SyncTable table,
    WireRow row,
    Map<String, Object?> incoming,
    Map<String, Object?> local,
  ) async {
    final order = _compareStamps(incoming, local);
    if (order == 0) return null;
    final others = await _othersLines(table.name, local['uuid']! as Uint8List);
    if (others == 0) {
      if (order < 0) return null;
    } else {
      final base = ((local['row_version'] as int?) ?? 0) - others;
      if (((incoming['row_version'] as int?) ?? 0) <= base) return null;
    }
    final before = notes.length;
    final result = await _merge(
      table,
      row.copy(cols: WireRow.allColumns),
      incoming,
      local,
    );
    for (var i = notes.length - 1; i >= before; i--) {
      final note = notes[i];
      if (note.action == AuditAction.syncConflict &&
          !note.details.containsKey('replaced')) {
        notes.removeAt(i);
      }
    }
    return result;
  }

  /// A CARD CODE IN A RECONCILE. The main device's own copy of the code
  /// itself (`code_cipher`, `code_hash`) is never replaced — the device's
  /// may be one this device cannot read.
  ///
  /// - The main device does not have the row: it is taken whole (the codes
  ///   loaded after its backup; the stock of a main device that is gone —
  ///   `reserved_device_id` says whose each one is, as the device holds it).
  /// - Nobody changed it here: the newer state stands whole, as for every
  ///   row — who holds it, sold or not.
  /// - It was changed here: THE STATUSES ARE UNITED. A code the device
  ///   holds as no longer for sale (sold, voided) while it is for sale here
  ///   takes the device's sale; sold here too, on another invoice, it was
  ///   SOLD TWICE (the review list, once); everything else stays the main
  ///   device's.
  Future<String?> _reconciledCode(
    SyncTable table,
    WireRow row,
    Map<String, Object?> incoming,
    Map<String, Object?>? local,
  ) async {
    if (local == null) {
      if (await _gone(table.name, row.uuidHex)) {
        await _line(table.name, row.uuid, SyncSchema.opDelete, asSent: false);
        returned++;
        return null;
      }
      return _insert(table, row, incoming);
    }
    incoming
      ..remove('code_cipher')
      ..remove('code_hash');
    final order = _compareStamps(incoming, local);
    if (order == 0) return null;
    final uuid = local['uuid']! as Uint8List;
    if (await _othersLines(table.name, uuid) == 0) {
      if (order < 0) return null;
      return _merge(table, row.copy(cols: WireRow.allColumns), incoming, local);
    }
    final theirs = incoming['status'];
    final ours = local['status'];
    if (theirs == null || theirs == 'AVAILABLE') return null;
    if (ours == 'AVAILABLE') {
      final columns = await _mergeColumns(table.name);
      final values = <String, Object?>{
        for (final column in _Receive._saleColumns)
          if (incoming.containsKey(column)) column: incoming[column],
        if (incoming.containsKey('reserved_device_id'))
          'reserved_device_id': incoming['reserved_device_id'],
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
      if (theirs == 'SOLD' &&
          local['reserved_device_id'] != incoming['reserved_device_id']) {
        notes.add(
          _Note(AuditAction.codeLateSale, table.name, uuid, {
            'count': 1,
            'invoice_no': incoming['sold_invoice_no'],
            'was_with': local['reserved_device_id'],
          }),
        );
      }
      return null;
    }
    if (theirs == 'SOLD' &&
        ours == 'SOLD' &&
        local['sold_invoice_no'] != incoming['sold_invoice_no']) {
      // Said once: a second reconcile finds the same two sales.
      final said = await txn.rawQuery(
        "SELECT 1 FROM audit_log WHERE action = ? AND entity_type = 'code' "
        'AND entity_id = ? LIMIT 1',
        [AuditAction.codeSoldTwice.db, local['id']],
      );
      if (said.isEmpty) {
        notes.add(
          _Note(AuditAction.codeSoldTwice, table.name, uuid, {
            'invoice_no': local['sold_invoice_no'],
            'other_invoice_no': incoming['sold_invoice_no'],
          }),
        );
      }
    }
    return null;
  }
}
