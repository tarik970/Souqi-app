import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../domain/models/voucher.dart' show AuditAction;
import '../db/sync_schema.dart';
import '../repositories/average_costs.dart';
import '../repositories/stock_ledger.dart';
import '../repositories/year_archive_repository.dart';
import 'correction_claims.dart';
import 'field_copy.dart';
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
  const MirrorStep({
    this.removed = 0,
    this.settled = 0,
    this.finished = false,
    this.wait,
  });

  /// Nothing to do: no archived year waits on this device.
  static const MirrorStep idle = MirrorStep();

  /// Invoices of an archived year removed from this device by this step.
  final int removed;

  /// Rows of what its stock movements added up to that are the main
  /// device's now.
  final int settled;

  /// An archived year is done on this device: its days are the main
  /// device's now.
  final bool finished;
  final MirrorWait? wait;

  /// Whether the next step has something to do right away.
  bool get more => removed > 0 || settled > 0 || finished;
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
/// THE STOCK MOVEMENTS OF THE YEAR (app 2.0.7) go the same way: folded into
/// this device's own rows of `archived_stock` chunk by chunk, while the main
/// device's rows wait ([stockPrefix]); at the end those take the place of
/// this device's, [stockBlock] at a time — each product and place in one
/// transaction, so every level is right all the while. Taken is what is
/// LINKED to an invoice of the chunk: a movement the main device received
/// too late to take has no link there, and comes back here without one.
///
/// A COUNTER THAT BECAME THE MAIN DEVICE before it was done goes on with a
/// year whose rows still wait here.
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

  /// `sync_state`: `arch:s:<run uuid>:<row uuid>` → a row of
  /// `archived_stock` of the main device's, put aside; `arch:sown:…` → 1: one
  /// this device made while folding (the main device had sent none for it).
  static const String stockPrefix = 'arch:s:';
  static const String ownStockPrefix = 'arch:sown:';

  /// How many rows of [stockPrefix] one step puts in their place.
  static const int stockBlock = 300;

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

  /// A row of `archived_days` or `archived_stock` came down: true = it was
  /// PUT ASIDE (this device still counts that run's days and stock from its
  /// own invoices and movements), and the applier writes nothing.
  static Future<bool> divert(Transaction txn, WireRow row) async {
    final stock = row.table == 'archived_stock';
    if ((row.table != 'archived_days' && !stock) || row.deleted) return false;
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
    final key = stock
        ? '$stockPrefix$runHex:${row.uuidHex}'
        : '$stashPrefix$runHex:${_day(row.values['day_start'])}';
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

  /// THE ROWS OF [table] THAT WAIT HERE for a finished year this device has
  /// not followed yet, as the main device said them. (What waits for a year
  /// that is not finished is a part of it, and nobody's to pass on.)
  static Future<List<WireRow>> waitingRows(
    DatabaseExecutor db,
    String table,
  ) async {
    final prefix = switch (table) {
      'archived_days' => stashPrefix,
      'archived_stock' => stockPrefix,
      _ => null,
    };
    if (prefix == null) return const [];
    final store = SyncStore(db);
    return [
      for (final run in await db.rawQuery(
        'SELECT uuid FROM archive_runs '
        'WHERE completed_at IS NOT NULL AND uuid IS NOT NULL ORDER BY id',
      ))
        for (final value in (await store.readPrefix(
          '$prefix${SyncSchema.uuidText(run['uuid'])}:',
        ))
            .values)
          if (value is String)
            WireRow.fromJson(
              (jsonDecode(value) as Map).cast<String, Object?>(),
            ),
    ];
  }

  /// THE ROWS OF [table] THIS DEVICE ADDED UP BY ITSELF while following a
  /// year, and no main device has said: the test for one. They are its
  /// own business until the year is done here, and never go to another
  /// device: the day may count nothing there (its only sale was voided just
  /// before the year was finished, chaos 31901).
  static Future<bool Function(WireRow)> ownRows(
    DatabaseExecutor db,
    String table,
  ) async {
    final prefix = switch (table) {
      'archived_days' => ownPrefix,
      'archived_stock' => ownStockPrefix,
      _ => null,
    };
    final own = prefix == null
        ? const <String>{}
        : {
            for (final key in (await SyncStore(db).readPrefix(prefix)).keys)
              key.substring(prefix.length),
          };
    if (own.isEmpty) return (_) => false;
    return (row) {
      final run = row.parents['archive_id'];
      final day = row.values['day_start'];
      return own.contains(
        table == 'archived_days'
            ? '$run:${day is int ? _day(day) : day}'
            : '$run:${row.uuidHex}',
      );
    };
  }

  /// What a row of `archived_days` or `archived_stock` is about: two rows
  /// with the same key are the same row, whatever their uuids.
  static String keyOf(WireRow row) => row.table == 'archived_days'
      ? '${row.parents['archive_id']}:${row.values['day_start']}'
      : '${row.parents['archive_id']}:${row.parents['product_id']}:'
          '${row.parents['location_id']}';

  /// MAIN DEVICE: [row] belongs to a year this device has begun to archive,
  /// has not finished, and still holds invoices of.
  static Future<bool> unfinishedHere(DatabaseExecutor db, WireRow row) async {
    final uuid = SyncSchema.uuidFromText(row.parents['archive_id']);
    if (uuid == null) return false;
    return (await db.rawQuery(
      'SELECT 1 FROM archive_runs r WHERE r.uuid = ? '
      'AND r.completed_at IS NULL AND EXISTS (SELECT 1 FROM invoices i '
      'WHERE i.created_at >= r.range_from AND i.created_at < r.range_to) '
      'LIMIT 1',
      [uuid],
    ))
        .isNotEmpty;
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

  /// MAIN DEVICE: whether the invoice [uuidHex], which is not here and which
  /// a device that has sent everything points at, went with an archive:
  /// nothing waits for it. A counter holds such an invoice until it has
  /// followed the archive — long after it heard of it, too (chaos 30229) —,
  /// and an archive leaves no word about each invoice it took. It did not
  /// when no year was ever archived, or when the invoice itself waits here.
  static Future<bool> wentWithAnArchive(
    DatabaseExecutor db,
    String uuidHex,
  ) async {
    if ((await db.rawQuery('SELECT 1 FROM archive_runs LIMIT 1')).isEmpty) {
      return false;
    }
    final suffix = ':${SyncSchema.tableNo['invoices']}:$uuidHex';
    final waiting = await SyncStore(db).readPrefix(SyncStore.waitPrefix);
    return !waiting.keys.any((key) => key.endsWith(suffix));
  }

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

  /// Of the rows [uuids] of [table] the main device no longer has, those
  /// that belong to a sale of an archived year this device has not followed
  /// yet: a reconcile leaves them here, [step] takes them — with what they
  /// come to, and not without it.
  static Future<Set<String>> following(
    DatabaseExecutor db,
    String table,
    List<Uint8List> uuids,
  ) async {
    const invoiceOf = {
      'invoices': 't.id',
      'invoice_items': 't.invoice_id',
      'invoice_returns': 't.invoice_id',
      'invoice_return_items':
          '(SELECT r.invoice_id FROM invoice_returns r WHERE r.id = t.return_id)',
      'stock_movements': 'COALESCE(t.invoice_id, '
          '(SELECT r.invoice_id FROM invoice_returns r '
          'WHERE r.id = t.return_id))',
    };
    final invoice = invoiceOf[table];
    if (invoice == null || uuids.isEmpty) return const {};
    final done = await SyncStore(db).readPrefix(runPrefix);
    // A distributor's phone holds of the goods what moved at its own place:
    // the rest goes at once, archived or not (chaos 30508: a sale deleted in
    // the shop afterwards would have left its movement on the phone).
    final own = table == 'stock_movements' && await FieldPhone.isOne(db)
        ? 'AND t.location_id = '
            '${StockLedger.placeOfSql(SyncSchema.deviceNoSql)} '
        : '';
    final ranges = [
      for (final run in await db.rawQuery(
        'SELECT uuid, range_from, range_to FROM archive_runs '
        'WHERE uuid IS NOT NULL',
      ))
        if (done['$runPrefix${SyncSchema.uuidText(run['uuid'])}'] != _done)
          '(i.created_at >= ${run['range_from']} '
              'AND i.created_at < ${run['range_to']}'
              // (What moved after the period stays a movement — [step] would
              // not take it: a distributor's phone that may not hold it any
              // more would keep it for good.)
              '${table == 'stock_movements' ? " AND t.moved_at < ${run['range_to']} AND t.type IN ('SALE', 'SALE_VOID', 'RETURN')" : ''})',
    ];
    if (ranges.isEmpty) return const {};
    return {
      for (final row in await db.rawQuery(
        'SELECT t.uuid FROM "$table" t JOIN invoices i ON i.id = $invoice '
        'WHERE t.uuid IN (${List.filled(uuids.length, '?').join(', ')}) '
        '${own}AND (${ranges.join(' OR ')})',
        uuids,
      ))
        SyncSchema.uuidText(row['uuid']),
    };
  }

  /// MAIN DEVICE: the movement [values] is of a sale an archive took here
  /// (the caller knows that; the year may be half done): whether the archive
  /// took the movement as well — it is in `archived_stock` already.
  static Future<bool> foldedMovement(
    DatabaseExecutor db,
    Map<String, Object?> values,
  ) async {
    if (!const {'SALE', 'SALE_VOID', 'RETURN'}.contains(values['type'])) {
      return false;
    }
    final at = values['moved_at'];
    return (await db.rawQuery(
      'SELECT 1 FROM archive_runs WHERE stock_cut > 0 '
      'AND range_from <= ? AND range_to > ? LIMIT 1',
      [at, at],
    ))
        .isNotEmpty;
  }

  /// MAIN DEVICE: the periods [from, to) whose sales went into the archive
  /// here: what a device still holds of them, and this one does not, is
  /// counted already. Of a year that is HALF DONE it is the part up to the
  /// last day added up — the oldest sales go first — (chaos 30357: every
  /// device brought back what the archive had taken so far, and it was added
  /// up a second time). A device that took over in the middle and has not
  /// added anything up yet has taken nothing.
  static Future<List<(int, int)>> takenRanges(DatabaseExecutor db) async {
    final ranges = <(int, int)>[];
    for (final run in await db.rawQuery(
      'SELECT r.range_from, r.range_to, r.completed_at, '
      'CASE WHEN r.completed_at IS NULL THEN (SELECT MAX(d.day_start) '
      'FROM archived_days d WHERE d.archive_id = r.id '
      'AND d.invoice_count > 0) END AS last FROM archive_runs r',
    )) {
      final from = run['range_from']! as int;
      final to = run['range_to']! as int;
      if (run['completed_at'] != null) {
        ranges.add((from, to));
      } else if (run['last'] case final int last) {
        final day = DateTime.fromMillisecondsSinceEpoch(last);
        ranges.add((
          from,
          min(
            to,
            DateTime(day.year, day.month, day.day + 1).millisecondsSinceEpoch,
          ),
        ));
      }
    }
    return ranges;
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
        if (state.isEmpty) return MirrorStep.idle;
        final client = state.first['role'] == 'C';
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
          if (!client && !await _aside(store, hex)) continue;
          // What this device may remove is known only when it has read
          // everything the main device wrote (the days, the late sales).
          if (client && !await atHead(txn)) {
            return const MirrorStep(wait: MirrorWait.sync);
          }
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
            newStock: (uuid) => store.write(
              '$ownStockPrefix$hex:${SyncSchema.uuidText(uuid)}',
              1,
            ),
          );
          if (removed > 0) return MirrorStep(removed: removed);
          if (busy.difference(late).isNotEmpty) {
            return const MirrorStep(wait: MirrorWait.unsent);
          }
          final settled = await _settleStock(txn, store, id, hex, client);
          if (settled > 0) return MirrorStep(settled: settled);
          await _finish(txn, store, id, hex, stash, client);
          if (!client) await _tell(txn, id);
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

  /// THIS COUNTER BECOMES THE MAIN DEVICE (in its transaction). An archive
  /// that was not finished is finished HERE, from the invoices this device
  /// still has — all of them: what the old main device had added up so far
  /// and sent on would come on top of that, or take its place half done.
  static Future<void> takeOver(Transaction txn) async {
    final store = SyncStore(txn);
    for (final run in await txn.rawQuery(
      'SELECT uuid FROM archive_runs '
      'WHERE completed_at IS NULL AND uuid IS NOT NULL',
    )) {
      final hex = SyncSchema.uuidText(run['uuid']);
      for (final prefix in const [
        stashPrefix,
        ownPrefix,
        stockPrefix,
        ownStockPrefix,
      ]) {
        await store.deletePrefix('$prefix$hex:');
      }
    }
  }

  /// THE MAIN DEVICE has followed a year that the one before it finished: it
  /// did so without a word, and now says to everybody what the year came to.
  static Future<void> _tell(Transaction txn, int runId) async {
    for (final table in const ['archived_days', 'archived_stock']) {
      await txn.rawInsert(
        'INSERT INTO change_log (tbl, row_uuid, op, at, device_no) '
        'SELECT ${SyncSchema.tableNo[table]}, uuid, ${SyncSchema.opInsert}, '
        '${SyncSchema.shopNowSql}, ${SyncSchema.deviceNoSql} '
        'FROM "$table" WHERE archive_id = ? AND uuid IS NOT NULL',
        [runId],
      );
    }
  }

  /// Whether rows of the run [hex] wait here ([stashPrefix], [stockPrefix]).
  static Future<bool> _aside(SyncStore store, String hex) async =>
      await store.countPrefix('$stashPrefix$hex:') > 0 ||
      await store.countPrefix('$stockPrefix$hex:') > 0;

  /// Whether an archived year waits to be removed from this device.
  Future<bool> hasWork() async {
    final role = await _db.query(
      'local_state',
      columns: ['role'],
      where: 'id = 1',
      limit: 1,
    );
    if (role.isEmpty) return false;
    final store = SyncStore(_db);
    final done = await store.readPrefix(runPrefix);
    final runs = await _db.rawQuery(
      'SELECT uuid FROM archive_runs WHERE completed_at IS NOT NULL '
      'AND uuid IS NOT NULL',
    );
    for (final run in runs) {
      final hex = SyncSchema.uuidText(run['uuid']);
      if (done['$runPrefix$hex'] == _done) continue;
      if (role.first['role'] == 'C' || await _aside(store, hex)) return true;
    }
    return false;
  }

  /// NOTHING OF THE RUN IS LEFT TO FOLD: up to [stockBlock] of the main
  /// device's rows of `archived_stock` take the place of this device's own;
  /// then the rows only this device made go — not where this IS the main
  /// device ([client] false): what waited came from another device, which may
  /// hold a part of the stock only, and its own rows are from its own
  /// invoices. Returns how many it touched; 0 = the table is the main
  /// device's.
  static Future<int> _settleStock(
    Transaction txn,
    SyncStore store,
    int runId,
    String hex,
    bool client,
  ) async {
    Future<List<Map<String, Object?>>> some(String prefix) => txn.query(
          'sync_state',
          where: 'key >= ? AND key < ?',
          whereArgs: [prefix, '$prefix~'],
          orderBy: 'key ASC',
          limit: stockBlock,
        );

    final aside = await some('$stockPrefix$hex:');
    final own = aside.isEmpty ? await some('$ownStockPrefix$hex:') : aside;
    if (own.isEmpty) return 0;
    final other = <StockKey>{};
    await txn.rawUpdate('UPDATE local_state SET paused = 1 WHERE id = 1');
    if (aside.isEmpty) {
      for (final row in own) {
        final key = row['key']! as String;
        if (client) {
          await txn.rawDelete(
            'DELETE FROM archived_stock WHERE uuid = ?',
            [SyncSchema.uuidFromText(key.split(':').last)],
          );
        }
        await store.write(key, null);
      }
    } else {
      final columns = {
        for (final row
            in await txn.rawQuery('PRAGMA table_info(archived_stock)'))
          row['name']! as String,
      };
      Future<Object?> idOf(String table, String? uuid) async {
        final rows = await txn.rawQuery(
          'SELECT id FROM "$table" WHERE uuid = ? LIMIT 1',
          [SyncSchema.uuidFromText(uuid)],
        );
        return rows.isEmpty ? null : rows.first['id'];
      }

      // A DISTRIBUTOR'S PHONE KEEPS WHAT IS OF ITS OWN PLACE: what waited here
      // may have come when it sold from another one (chaos 30900).
      final field = client && await FieldPhone.isOne(txn);
      final sellsFrom = !field
          ? null
          : (await txn.rawQuery(
              'SELECT ${StockLedger.placeOfSql(SyncSchema.deviceNoSql)} AS id',
            ))
              .first['id'];
      for (final entry in aside) {
        final row = WireRow.fromJson(
          (jsonDecode(entry['value']! as String) as Map)
              .cast<String, Object?>(),
        );
        final product = await idOf('products', row.parents['product_id']);
        final place = await idOf('stock_locations', row.parents['location_id']);
        if (field && place != sellsFrom) {
          await txn.rawDelete(
            'DELETE FROM archived_stock WHERE uuid = ?',
            [row.uuid],
          );
        } else if (product != null && place != null) {
          final values = <String, Object?>{
            for (final MapEntry(:key, :value) in row.values.entries)
              if (columns.contains(key)) key: value,
            ...await _madeBy(txn, row, columns),
            'archive_id': runId,
            'product_id': product,
            'location_id': place,
            'uuid': row.uuid,
          };
          // (The same number, as a rule. Another one changes what the
          // average of the product starts from.)
          final mine = await txn.query(
            'archived_stock',
            columns: ['qty_thousandths'],
            where: 'archive_id = ? AND product_id = ? AND location_id = ?',
            whereArgs: [runId, product, place],
          );
          if (mine.isEmpty ||
              mine.first['qty_thousandths'] != values['qty_thousandths']) {
            await AverageCosts.ownCostChanged(txn, product);
            other.add(StockKey(product as int, place as int));
          }
          final updated = await txn.update(
            'archived_stock',
            values,
            where: 'uuid = ? OR (archive_id = ? AND product_id = ? '
                'AND location_id = ?)',
            whereArgs: [row.uuid, runId, product, place],
          );
          if (updated == 0) await txn.insert('archived_stock', values);
        }
        await store.write(entry['key']! as String, null);
        await store.write('$ownStockPrefix$hex:${row.uuidHex}', null);
      }
    }
    await AverageCosts.refresh(txn);
    await txn.rawUpdate('UPDATE local_state SET paused = 0 WHERE id = 1');
    if (!client && other.isNotEmpty) {
      // The one before knew something of that year this device had not heard
      // of (a sale voided): what was counted since stays what was counted.
      await (await StockLedger.open(txn))?.settle(other);
    }
    return own.length;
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

  /// Who archived, as the main device says it: links, so not among the
  /// values of [row]. (Rows with the same stamps are the same rows; until
  /// app 2.0.7 a counter left these two empty.)
  static Future<Map<String, Object?>> _madeBy(
    Transaction txn,
    WireRow row,
    Set<String> columns,
  ) async {
    final out = <String, Object?>{};
    for (final column in const ['created_by_user_id', 'updated_by_user_id']) {
      if (!columns.contains(column)) continue;
      final uuid = row.parents[column];
      final user = uuid == null
          ? const <Map<String, Object?>>[]
          : await txn.rawQuery(
              'SELECT id FROM users WHERE uuid = ? LIMIT 1',
              [SyncSchema.uuidFromText(uuid)],
            );
      out[column] = user.isEmpty ? null : user.first['id'];
    }
    return out;
  }

  /// Nothing of the run is left here: its days become the main device's.
  static Future<void> _finish(
    Transaction txn,
    SyncStore store,
    int runId,
    String hex,
    Map<String, Object?> stash,
    bool client,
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
        if (!client || stash.containsKey('$stashPrefix$hex:$day')) continue;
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
          ...await _madeBy(txn, row, columns),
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
