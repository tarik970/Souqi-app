import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../db/sync_schema.dart';
import 'field_copy.dart';
import 'sync_reader.dart';
import 'sync_rows.dart';
import 'sync_spec.dart';
import 'sync_store.dart';

/// A piece of a CLIENT'S change log on its way to the Hub.
class PushBatch {
  const PushBatch({
    required this.from,
    required this.upTo,
    required this.head,
    required this.cursor,
    required this.rows,
    this.pending = 0,
  });

  factory PushBatch.fromJson(Map<String, Object?> json) => PushBatch(
        from: json['from']! as int,
        upTo: json['upTo']! as int,
        head: json['head']! as int,
        cursor: (json['cursor'] as int?) ?? 0,
        pending: (json['pending'] as int?) ?? 0,
        rows: [
          for (final row in (json['rows'] as List?) ?? const [])
            WireRow.fromJson((row as Map).cast<String, Object?>()),
        ],
      );

  /// The line of the client's log the Hub has acknowledged everything up
  /// to: what this batch continues from…
  final int from;

  /// …and where the client is once the Hub has it.
  final int upTo;

  /// The last line of the client's log when the batch was read.
  final int head;

  /// THE CLIENT'S POSITION IN THE HUB'S LOG when it read these rows: what
  /// the client had seen of the shop. A change the Hub's log has after it
  /// is one the client did not know about when it made its own.
  final int cursor;

  /// How many records the client had not sent when it read the batch
  /// (these included) — for the Hub's list of devices.
  final int pending;
  final List<WireRow> rows;

  bool get reachesHead => upTo >= head;

  Map<String, Object?> toJson() => {
        'from': from,
        'upTo': upTo,
        'head': head,
        'cursor': cursor,
        'pending': pending,
        'rows': [for (final row in rows) row.toJson()],
      };
}

/// A CLIENT'S UNSENT WORK (app 1.4b): its change log, read as rows for the
/// Hub.
///
/// On a client the change log holds exactly what the Hub has not
/// acknowledged. A line leaves it in [acknowledge] — in the transaction
/// that moves this device's position — and in no other way: neither age
/// nor the size of the log ever drops one (`SyncRepository.compact`).
///
/// Like the Hub's log on its way down, A ROW TRAVELS AT ITS NEWEST LINE,
/// as it is now, in the order of the log — a state every row before it
/// allows. With it travels WHICH COLUMNS this device changed since the Hub
/// last had the row ([WireRow.cols]: all of them for a row made here), so
/// the Hub can let two devices both be right about one product.
class SyncOutbox {
  SyncOutbox(this._db);

  final Database _db;

  /// How many rows one batch holds (a sale is three to six of them): small
  /// enough that the Hub's own cashier never waits long behind a batch —
  /// the Hub writes one in one transaction.
  static const int defaultLimit = 100;

  final Map<String, SyncRowSql> _sql = {};

  /// The most rows that ride along with one batch ([read]) — far more than
  /// a day's work ever needs; beyond it a row waits on the Hub for the one
  /// it needs.
  static const int maxCompanions = 2000;

  /// The next rows for the Hub: those whose newest line comes after the
  /// acknowledged position, oldest first, at most [limit] — AND WHAT MUST
  /// NOT ARRIVE WITHOUT THEM. [pending]: what to tell the Hub about how
  /// much waits.
  ///
  /// A PAPER GOES UP WHOLE, AND NOTHING GOES UP BEFORE WHAT IT POINTS AT.
  /// With the rows of the batch ride along, as they are now:
  /// - the parts of every paper in it that have not gone up (the lines and
  ///   the ledger entry of a sale or a return, the cash of a shift), and
  /// - every row MADE ON THIS DEVICE that one of them points at and that
  ///   the Hub does not have (the product typed in at the till and priced
  ///   again later; the shift the sale was rung up in) — with ITS parts.
  /// Such a row's own turn would come later (a row travels at its newest
  /// line); it goes now, and [acknowledge] strikes its lines. The Hub
  /// writes a batch in one transaction — so it never holds a sale without
  /// what belongs to it, whatever becomes of this device before the next
  /// batch. The rows of a batch are in the order of the log: a shift's
  /// cash before the shift that was closed after it was counted.
  Future<PushBatch> read({int limit = defaultLimit, int pending = 0}) =>
      _db.transaction((txn) async {
        final store = SyncStore(txn);
        final from = await store.readInt(SyncStore.pushed);
        final headRows = await txn.rawQuery(
          "SELECT seq FROM sqlite_sequence WHERE name = 'change_log'",
        );
        final head =
            headRows.isEmpty ? 0 : (headRows.first['seq'] as int?) ?? 0;
        final base = await txn.rawQuery(
          '$_newestLines ORDER BY c.seq LIMIT ?',
          [from, limit],
        );
        var upTo = base.length < limit ? head : base.last['seq']! as int;
        final lines = [...base];
        final have = <String>{
          for (final line in base)
            SyncLines.key(line['tbl'], line['row_uuid']),
        };
        final found = <String, WireRow>{};
        final asked = <String>{};
        final omitCosts = await FieldPhone.omitsCosts(txn);
        var added = base;
        while (true) {
          found.addAll(await SyncReader.rowsOf(
            txn,
            added,
            _sql,
            omitCosts: omitCosts,
          ));
          // Everything after [upTo] is in the batch already, or the batch
          // is as large as a batch may be.
          if (upTo >= head || lines.length - base.length >= maxCompanions) {
            break;
          }
          final more = [
            for (final line in [
              ...await _partsOf(txn, added, upTo),
              ...await _parentsOf(txn, added, found, asked, upTo),
            ])
              if (have.add(SyncLines.key(line['tbl'], line['row_uuid']))) line,
          ];
          if (more.isEmpty) break;
          lines.addAll(more);
          added = more;
        }
        if (upTo < head) {
          // ALL THAT IS LEFT RIDES ALONG: then this batch is the last one,
          // and says so. (No other would follow it: chaos 30544, a row
          // waited on the Hub for "the device has sent everything" for good.)
          final left = await txn.rawQuery(
            '$_newestLines LIMIT ?',
            [upTo, lines.length - base.length + 1],
          );
          if (left.every((line) =>
              have.contains(SyncLines.key(line['tbl'], line['row_uuid'])))) {
            upTo = head;
          }
        }
        lines.sort((a, b) => (a['seq']! as int).compareTo(b['seq']! as int));
        // Every line this device still holds about these rows — also the
        // older ones that stayed because the row had not travelled yet.
        final about = await SyncLines.of(txn, lines, after: 0);
        final rows = <WireRow>[];
        for (final line in lines) {
          final table = SyncSchema.tableOf(line['tbl']! as int);
          if (table == null) continue;
          final uuid = line['row_uuid']! as Uint8List;
          final seq = line['seq']! as int;
          if (line['op'] == SyncSchema.opDelete) {
            rows.add(WireRow(table: table, uuid: uuid, seq: seq, deleted: true));
            continue;
          }
          final row = found['$table:${SyncSchema.uuidText(uuid)}'];
          // Gone with its parent, or while the triggers stood still.
          if (row == null) continue;
          final said = about[SyncLines.key(line['tbl'], uuid)];
          rows.add(
            row.copy(
              seq: seq,
              cols: said == null || said.made ? WireRow.allColumns : said.cols,
            ),
          );
        }
        return PushBatch(
          from: from,
          upTo: upTo,
          head: head,
          cursor: await store.readInt(SyncStore.cursor),
          pending: pending,
          rows: rows,
        );
      });

  /// The lines after a position at which their row travels: its newest.
  static const String _newestLines =
      'SELECT c.seq, c.tbl, c.row_uuid, c.op FROM change_log c '
      'WHERE c.seq > ? AND NOT EXISTS (SELECT 1 FROM change_log n '
      'WHERE n.tbl = c.tbl AND n.row_uuid = c.row_uuid AND n.seq > c.seq)';

  final Map<String, SyncTable> _tables = {};

  /// The newest lines — after [upTo] — of the rows MADE ON THIS DEVICE
  /// (a line of theirs still says so: the Hub does not have them) that the
  /// rows of [lines] point at. [asked]: the rows already looked at for
  /// this batch.
  Future<List<Map<String, Object?>>> _parentsOf(
    DatabaseExecutor db,
    List<Map<String, Object?>> lines,
    Map<String, WireRow> found,
    Set<String> asked,
    int upTo,
  ) async {
    final wanted = <(int, Uint8List)>[];
    for (final line in lines) {
      final table = SyncSchema.tableOf(line['tbl']! as int);
      if (table == null) continue;
      final row = found['$table:${SyncSchema.uuidText(line['row_uuid'])}'];
      if (row == null) continue;
      final info = _tables[table] ??= await SyncTable.of(db, table);
      for (final MapEntry(key: column, value: uuid) in row.parents.entries) {
        if (uuid == null) continue;
        final parent = info.parentOf(column, row.values);
        // Only what a client can make can be missing on the Hub.
        if (parent == null || !SyncSchema.clientWritable.contains(parent)) {
          continue;
        }
        if (!asked.add('$parent:$uuid')) continue;
        final bytes = SyncSchema.uuidFromText(uuid);
        if (bytes != null) wanted.add((SyncSchema.tableNo[parent]!, bytes));
      }
    }
    final out = <Map<String, Object?>>[];
    for (var i = 0; i < wanted.length; i += 100) {
      final some = wanted.sublist(
        i,
        i + 100 > wanted.length ? wanted.length : i + 100,
      );
      // Every line this device holds about them (a handful each).
      final rows = await db.rawQuery(
        'SELECT seq, tbl, row_uuid, op FROM change_log WHERE '
        '${List.filled(some.length, '(tbl = ? AND row_uuid = ?)').join(' OR ')} '
        'ORDER BY seq',
        [
          for (final (tbl, uuid) in some) ...[tbl, uuid],
        ],
      );
      final newest = <String, Map<String, Object?>>{};
      final made = <String>{};
      for (final row in rows) {
        final key = SyncLines.key(row['tbl'], row['row_uuid']);
        newest[key] = row;
        if (row['op'] == SyncSchema.opInsert) made.add(key);
      }
      for (final MapEntry(:key, value: line) in newest.entries) {
        if (!made.contains(key)) continue;
        if (line['op'] == SyncSchema.opDelete) continue;
        if ((line['seq']! as int) > upTo) out.add(line);
      }
    }
    return out;
  }

  /// What hangs on a paper: (the paper's table, the table of its parts,
  /// the column of the part that points at the paper).
  static const List<(String, String, String)> _parts = [
    ('invoices', 'invoice_items', 'invoice_id'),
    ('invoices', 'debt_transactions', 'invoice_id'),
    // A card code sold on the invoice (app 1.4.2): the sale and the cards
    // it handed out arrive together.
    ('invoices', 'voucher_codes', 'invoice_id'),
    ('invoice_returns', 'invoice_return_items', 'return_id'),
    ('invoice_returns', 'debt_transactions', 'return_id'),
    // What a paper moved in the stock (app 2.0.0).
    ('invoices', 'stock_movements', 'invoice_id'),
    ('invoice_returns', 'stock_movements', 'return_id'),
    ('purchase_orders', 'purchase_order_items', 'order_id'),
    ('purchases', 'purchase_items', 'purchase_id'),
    ('purchases', 'supplier_transactions', 'purchase_id'),
    ('purchase_returns', 'purchase_return_items', 'purchase_return_id'),
    ('purchase_returns', 'supplier_transactions', 'purchase_return_id'),
    // (The parts of the parts just found: a batch is completed in rounds.)
    ('purchase_items', 'stock_movements', 'purchase_item_id'),
    ('purchase_return_items', 'stock_movements', 'purchase_return_item_id'),
    ('stock_transfers', 'stock_transfer_items', 'transfer_id'),
    ('transfer_receipts', 'transfer_receipt_items', 'receipt_id'),
    // What a transfer and a paper about it moved (app 2.0.2): they go up
    // whole, like a purchase.
    ('stock_transfer_items', 'stock_movements', 'transfer_item_id'),
    ('transfer_receipt_items', 'stock_movements', 'receipt_item_id'),
    ('shifts', 'shift_cash', 'shift_id'),
    ('shifts', 'cash_movements', 'shift_id'),
  ];

  /// THE SAME THROUGH LINES THAT DID NOT CHANGE: (the paper, its lines, the
  /// column of the line that points at the paper, the parts of the lines,
  /// their column). A VOIDED purchase travels without its lines — nothing
  /// changed about them —, and the movements that take its goods back hang
  /// on those lines. Without this the main device knew the void and, when
  /// the phone was lost before its next batch, kept the goods (app 2.0.1,
  /// chaos 26208).
  static const List<(String, String, String, String, String)> _throughLines = [
    (
      'purchases',
      'purchase_items',
      'purchase_id',
      'stock_movements',
      'purchase_item_id',
    ),
  ];

  /// The newest lines — after [upTo] — of the parts of the papers among
  /// [lines]: what this device still has to say about them.
  static Future<List<Map<String, Object?>>> _partsOf(
    DatabaseExecutor db,
    List<Map<String, Object?>> lines,
    int upTo,
  ) async {
    final out = <Map<String, Object?>>[];
    final links = [
      for (final (paper, part, column) in _parts)
        (
          paper,
          part,
          column,
          'SELECT p.id FROM "$paper" p WHERE p.uuid IN ',
        ),
      for (final (paper, line, up, part, column) in _throughLines)
        (
          paper,
          part,
          column,
          'SELECT l.id FROM "$paper" p JOIN "$line" l ON l."$up" = p.id '
              'WHERE p.uuid IN ',
        ),
    ];
    for (final (paper, part, column, parents) in links) {
      final number = SyncSchema.tableNo[paper];
      final uuids = [
        for (final line in lines)
          if (line['tbl'] == number && line['op'] != SyncSchema.opDelete)
            line['row_uuid'],
      ];
      for (var i = 0; i < uuids.length; i += 200) {
        final some = uuids.sublist(
          i,
          i + 200 > uuids.length ? uuids.length : i + 200,
        );
        // From the paper to its parts to their lines (CROSS JOIN: in that
        // order, whatever the log's size) — never a walk through the log.
        out.addAll(
          await db.rawQuery(
            'SELECT c.seq, c.tbl, c.row_uuid, c.op FROM "$part" t '
            'CROSS JOIN change_log c ON c.tbl = ? AND c.row_uuid = t.uuid '
            // (IS NOT NULL: lets a partial index on the link be used.)
            'WHERE t."$column" IS NOT NULL '
            'AND t."$column" IN ($parents'
            '(${List.filled(some.length, '?').join(', ')})) '
            'AND c.seq > ? AND c.op != ${SyncSchema.opDelete} '
            'AND NOT EXISTS (SELECT 1 FROM change_log n WHERE n.tbl = c.tbl '
            'AND n.row_uuid = c.row_uuid AND n.seq > c.seq)',
            [SyncSchema.tableNo[part], ...some, upTo],
          ),
        );
      }
    }
    return out;
  }

  /// THE HUB HAS EVERYTHING UP TO LINE [to]: those lines go, and this
  /// device's position moves, in one transaction.
  ///
  /// EXCEPT THE LINES OF A ROW THAT DID NOT TRAVEL: a row is sent at its
  /// newest line, so one that had a line after [to] when the batch was
  /// read ([head] = the last line of the log then) was left out of it — its
  /// lines stay together and go when the row has travelled. A line written
  /// AFTER the batch was read protects nothing: the row went up as it was,
  /// and only what came later is still unsent. Without [head] (the Hub
  /// says where it is, and this device no longer knows what it sent) every
  /// newer line protects — the row is then sent once more, whole.
  ///
  /// A [to] behind this device's position is the Hub saying it has LESS
  /// than this device thought: the position moves back and the next batch
  /// starts there.
  ///
  /// [sent]: THE BATCH THE HUB TOOK, when this device still has it. The
  /// rows that rode along with it (their own line lies after [to], see
  /// [read]) are on the Hub as they were when it was read: their lines up
  /// to that one go too, and they are not sent again. Without it they go
  /// up once more in their own turn, which changes nothing there.
  ///
  /// Returns how many lines were removed.
  Future<int> acknowledge(
    int to, {
    int? head,
    PushBatch? sent,
    DateTime? now,
  }) =>
      _db.transaction((txn) async {
        final store = SyncStore(txn);
        final upper = head == null ? '' : ' AND n.seq <= $head';
        var removed = await txn.rawDelete(
          'DELETE FROM change_log WHERE seq <= $to AND NOT EXISTS ('
          'SELECT 1 FROM change_log n WHERE n.tbl = change_log.tbl '
          'AND n.row_uuid = change_log.row_uuid AND n.seq > $to$upper)',
        );
        if (sent != null && sent.upTo == to) {
          for (final row in sent.rows) {
            if (row.seq <= to || row.deleted) continue;
            removed += await txn.rawDelete(
              'DELETE FROM change_log WHERE tbl = ? AND row_uuid = ? '
              'AND seq <= ?',
              [SyncSchema.tableNo[row.table], row.uuid, row.seq],
            );
          }
        }
        // A tombstone is this device's note that it deleted a row: needed
        // as long as the line that says so is, and no longer.
        await txn.rawDelete(
          'DELETE FROM deleted_rows WHERE NOT EXISTS (SELECT 1 '
          'FROM change_log c WHERE c.tbl = deleted_rows.tbl '
          'AND c.row_uuid = deleted_rows.row_uuid)',
        );
        await store.write(SyncStore.pushed, to);
        final left = await txn.rawQuery('SELECT 1 FROM change_log LIMIT 1');
        if (left.isEmpty) {
          await store.write(
            SyncStore.lastPushAt,
            (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch,
          );
        }
        return removed;
      });

  /// Whether this device still has something the Hub has not acknowledged.
  Future<bool> get isEmpty async =>
      (await _db.rawQuery('SELECT 1 FROM change_log LIMIT 1')).isEmpty;

  /// Whether the row [uuid] of [table] was MADE on this device and has not
  /// reached the Hub: its line in the log still says "made". (A client.)
  static Future<bool> isPrivate(
    DatabaseExecutor db,
    String table,
    Object? uuid,
  ) async {
    if (uuid == null) return false;
    final rows = await db.rawQuery(
      'SELECT 1 FROM change_log WHERE tbl = ? AND row_uuid = ? AND op = ? '
      'LIMIT 1',
      [SyncSchema.tableNo[table], uuid, SyncSchema.opInsert],
    );
    return rows.isNotEmpty;
  }

  /// Whether this device has changed the row [uuid] of [table] and not
  /// sent that yet.
  static Future<bool> hasUnsent(
    DatabaseExecutor db,
    String table,
    Object? uuid,
  ) async {
    if (uuid == null) return false;
    final rows = await db.rawQuery(
      'SELECT 1 FROM change_log WHERE tbl = ? AND row_uuid = ? LIMIT 1',
      [SyncSchema.tableNo[table], uuid],
    );
    return rows.isNotEmpty;
  }
}
