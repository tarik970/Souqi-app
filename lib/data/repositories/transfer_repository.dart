import 'package:sqflite/sqflite.dart';

import '../../core/format/document_number.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/stock.dart' show StockLocation;
import '../../domain/models/transfer.dart';
import '../../domain/models/voucher.dart';
import '../db/sync_schema.dart';
import 'audit_repository.dart';
import 'counter_repository.dart';
import 'stock_ledger.dart';
import 'stock_repository.dart';

/// TRANSFERS (app 2.0.2, docs/inventory-design.md §10): send goods from one
/// place to another, say what came, what came later, what never left, what
/// was lost — or cancel before anything was received. On any device with
/// the permission, also offline; every paper writes its movements in its
/// own transaction ([StockLedger]) and is finished. Two devices that both
/// say the first word about one transfer are put right by the main device
/// (`TransferRules`): the first stands, the other is taken back.
class TransferRepository {
  TransferRepository(this._db);

  final Database _db;

  static const _counters = CounterRepository();

  /// Transfers a list loads at once.
  static const int pageSize = 60;

  /// After how long a transfer nobody received is a reminder on the main
  /// device's home page.
  static const Duration remindAfter = Duration(days: 3);

  static int _ms(DateTime at) => at.toUtc().millisecondsSinceEpoch;

  static DateTime _at(Object? ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms! as int, isUtc: true);

  static String? _blankToNull(String? text) {
    final trimmed = text?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  /// The number of a paper as it is read ("B-12").
  static String docNo(int number, String? prefix, {int? seriesNo}) =>
      documentFileNumber(
        seriesNo ?? seriesNumberOf(number),
        shownPrefixOf(prefix, number),
      );

  // ---- Sending ---------------------------------------------------------------

  /// SEND [lines] from [fromId] to [toId]: one paper, and the goods leave
  /// the sender at once. To a place that receives with confirmation they
  /// are "on the way" until somebody there says what came; to any other
  /// place they are there. Returns the id of the transfer.
  Future<int> send({
    required int fromId,
    required int toId,
    required List<TransferDraftLine> lines,
    String? note,
  }) =>
      _db.transaction(
        (txn) => sendIn(txn, fromId: fromId, toId: toId, lines: lines, note: note),
      );

  /// [send] inside a transaction of the caller's. [confirm]: somebody there
  /// has to say what came, also at a place that receives in one step — what a
  /// van brings back is counted at the shop (app 2.0.7).
  static Future<int> sendIn(
    DatabaseExecutor txn, {
    required int fromId,
    required int toId,
    required List<TransferDraftLine> lines,
    String? note,
    bool confirm = false,
    DateTime? at,
  }) async {
    final ledger = await StockRepository.mayWrite(txn);
    final wanted = [
      for (final line in lines)
        if (line.baseQtyThousandths > 0 && line.qtyThousandths > 0) line,
    ];
    if (wanted.isEmpty) throw const TransferException(TransferRefusal.empty);
    final places = {
      for (final row in await txn.query(
        'stock_locations',
        where: "id IN (?, ?) AND is_active = 1 AND kind != 'TRANSIT'",
        whereArgs: [fromId, toId],
      ))
        row['id']! as int: row,
    };
    if (fromId == toId || places.length != 2) {
      throw const TransferException(TransferRefusal.places);
    }
    final receipt = confirm || places[toId]!['needs_receipt'] == 1;
    if (receipt) await _transit(txn);
    final now = at ?? ShopClock.now();
    if (places[toId]!['kind'] == StockLocation.van) {
      await _startAtNone(txn, ledger, toId, wanted, now);
    }
    final number = await _counters.next(txn, CounterRepository.transferNo);
    final id = await txn.insert('stock_transfers', {
      'transfer_no': number,
      'from_location_id': fromId,
      'to_location_id': toId,
      'needs_receipt': receipt ? 1 : 0,
      'sent_at': _ms(now),
      'note': _blankToNull(note),
    });
    for (final (index, line) in wanted.indexed) {
      await txn.insert('stock_transfer_items', {
        'transfer_id': id,
        'product_id': line.productId,
        'sort_order': index,
        'product_name': line.productName,
        'unit_name': line.unitName,
        'qty_thousandths': line.qtyThousandths,
        'package_factor_thousandths': line.packageFactorThousandths,
        'base_qty_thousandths': line.baseQtyThousandths,
        'base_unit_name': line.baseUnitName ?? line.unitName,
      });
    }
    final moved = await ledger.transferSent(id);
    await ledger.settleAsMain(moved, movedAt: now);
    await _say(txn, AuditAction.transferSend, id, wanted.length, note);
    return id;
  }

  /// A PRODUCT THE SHOP DID NOT HAVE YET WHEN THE VAN WAS SAID TO BE EMPTY is
  /// not in the van: it starts there at none, so that what is loaded now is
  /// what the van has (app 2.0.7). Only a product made after everything in
  /// the van was known — of any other nobody can say it without counting —
  /// and only on the main device: two devices that both said it would each
  /// wipe out what the other sent.
  static Future<void> _startAtNone(
    DatabaseExecutor txn,
    StockLedger ledger,
    int vanId,
    List<TransferDraftLine> lines,
    DateTime sentAt,
  ) async {
    if (!await StockLedger.isMain(txn)) return;
    for (final productId in {for (final line in lines) line.productId}) {
      final fresh = await txn.rawQuery(
        'SELECT 1 FROM products p WHERE p.id = ? '
        'AND ${StockLedger.trackedSql('p')} '
        'AND NOT EXISTS (SELECT 1 FROM stock_levels l '
        'WHERE l.product_id = p.id AND l.location_id = ?) '
        'AND p.created_at > (SELECT MIN(l.counted_at) FROM stock_levels l '
        'WHERE l.location_id = ? AND l.counted_at >= ?)',
        [productId, vanId, vanId, ledger.sinceMs],
      );
      if (fresh.isEmpty) continue;
      await ledger.count(
        productId: productId,
        locationId: vanId,
        countedThousandths: 0,
        // (Before the goods, also in a van that receives in one step.)
        at: sentAt.subtract(const Duration(milliseconds: 1)),
      );
    }
  }

  /// The line of the log about transfer [id]: its number, from where to
  /// where, how many products it is about now.
  static Future<void> _say(
    DatabaseExecutor txn,
    AuditAction action,
    int id,
    int products,
    String? note, {
    ReceiptKind? kind,
  }) async {
    final row = (await txn.rawQuery(
      'SELECT t.transfer_no, t.series_prefix, a.name AS from_name, '
      'b.name AS to_name FROM stock_transfers t '
      'LEFT JOIN stock_locations a ON a.id = t.from_location_id '
      'LEFT JOIN stock_locations b ON b.id = t.to_location_id WHERE t.id = ?',
      [id],
    ))
        .first;
    await AuditRepository(txn).log(
      action,
      entityType: 'transfer',
      entityId: id,
      details: {
        'doc': docNo(
          row['transfer_no']! as int,
          row['series_prefix'] as String?,
        ),
        'from_name': row['from_name'],
        'to_name': row['to_name'],
        'products': products,
        'kind': kind?.db,
        'note': _blankToNull(note),
      },
    );
  }

  /// "On the way" must be there before goods go to it; on a counter it
  /// arrived with the switch.
  static Future<int> _transit(DatabaseExecutor txn) async {
    final rows =
        await txn.rawQuery('SELECT ${StockLedger.transitLocationSql} AS id');
    final id = rows.first['id'] as int?;
    if (id == null) throw const TransferException(TransferRefusal.places);
    return id;
  }

  // ---- What became of it -----------------------------------------------------

  /// "RECEIVED": what really came, line by line ([qty]: line id → base
  /// quantity; a line not in it came not at all). More than was sent is
  /// taken in, and the difference leaves the sender. What is missing stays
  /// on the way. Refused when the first word was said already here.
  Future<int> receive(
    int transferId,
    Map<int, int> qty, {
    String? note,
  }) =>
      _paper(transferId, ReceiptKind.received, qty, note: note);

  /// What was still on the way came after all ([ReceiptKind.later]), never
  /// left ([ReceiptKind.returned]) or is lost ([ReceiptKind.lost]). Each
  /// line at most what is still on the way.
  Future<int> resolve(
    int transferId,
    ReceiptKind kind,
    Map<int, int> qty, {
    String? note,
  }) {
    if (kind.opens) throw ArgumentError.value(kind, 'kind');
    return _paper(transferId, kind, qty, note: note);
  }

  /// CANCELLED before anything was received: everything goes back to the
  /// sender.
  Future<int> cancel(int transferId, {String? note}) =>
      _paper(transferId, ReceiptKind.cancelled, const {}, note: note);

  Future<int> _paper(
    int transferId,
    ReceiptKind kind,
    Map<int, int> qty, {
    String? note,
  }) =>
      _db.transaction((txn) async {
        final ledger = await StockRepository.mayWrite(txn);
        final transfer = await _read(txn, transferId);
        if (transfer == null || !transfer.needsReceipt) {
          throw const TransferException(TransferRefusal.notOpen);
        }
        final opening = transfer.opening;
        if (kind.opens && opening != null) {
          throw TransferException(
            TransferRefusal.alreadyDone,
            receipt: opening,
          );
        }
        if (!kind.opens && opening?.kind != ReceiptKind.received) {
          throw const TransferException(TransferRefusal.notOpen);
        }
        final lines = <int, int>{};
        for (final line in transfer.lines) {
          final waiting = line.onTheWayThousandths;
          final wanted = kind == ReceiptKind.cancelled
              ? (waiting > 0 ? waiting : 0)
              : (qty[line.id] ?? 0);
          if (wanted < 0) throw ArgumentError.value(wanted, 'qty');
          if (!kind.opens && wanted > waiting) {
            throw const TransferException(TransferRefusal.tooMuch);
          }
          lines[line.id] = wanted;
        }
        if (!kind.opens && lines.values.every((q) => q == 0)) {
          throw const TransferException(TransferRefusal.empty);
        }
        final place = switch (kind) {
          ReceiptKind.received || ReceiptKind.later => transfer.toId,
          ReceiptKind.returned || ReceiptKind.cancelled => transfer.fromId,
          ReceiptKind.lost => await _transit(txn),
        };
        final now = ShopClock.now();
        final number =
            await _counters.next(txn, CounterRepository.transferReceiptNo);
        final id = await txn.insert('transfer_receipts', {
          'receipt_no': number,
          'transfer_id': transferId,
          'kind': kind.db,
          'location_id': place,
          'received_at': _ms(now),
          'note': _blankToNull(note),
        });
        for (final (index, line) in transfer.lines.indexed) {
          final q = lines[line.id] ?? 0;
          if (q == 0 && !kind.opens) continue;
          await txn.insert('transfer_receipt_items', {
            'receipt_id': id,
            'transfer_item_id': line.id,
            'product_id': line.productId,
            'sort_order': index,
            'product_name': line.productName,
            'base_qty_thousandths': q,
            'base_unit_name': line.baseUnitName,
          });
        }
        final moved = await ledger.receiptWritten(id);
        await ledger.settleAsMain(moved, movedAt: now);
        await _say(
          txn,
          kind == ReceiptKind.cancelled
              ? AuditAction.transferCancel
              : AuditAction.transferReceive,
          transferId,
          lines.values.where((q) => q > 0).length,
          note,
          kind: kind,
        );
        return id;
      });

  // ---- Reading -----------------------------------------------------------------

  /// The uuid (hex) of a transfer: what the main device is asked about.
  Future<String?> uuidOf(int transferId) async {
    final rows = await _db.query(
      'stock_transfers',
      columns: ['uuid'],
      where: 'id = ?',
      whereArgs: [transferId],
      limit: 1,
    );
    return rows.isEmpty ? null : SyncSchema.uuidText(rows.first['uuid']);
  }

  /// A whole transfer, with what became of every line; null = not here.
  Future<StockTransfer?> transfer(int id) => _read(_db, id);

  static Future<StockTransfer?> _read(DatabaseExecutor db, int id) async {
    final heads = await db.query(
      'stock_transfers',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (heads.isEmpty) return null;
    final head = heads.first;
    final transit = (await db.rawQuery(
      'SELECT ${StockLedger.transitLocationSql} AS id',
    ))
        .first['id'] as int?;
    final from = head['from_location_id']! as int;
    final to = head['to_location_id']! as int;
    final devices = {
      for (final row in await db.query('devices', columns: ['device_no', 'name']))
        row['device_no']! as int: row['name'] as String?,
    };
    // The papers about it, in the order this device has them.
    final receipts = <TransferReceipt>[];
    for (final row in await db.rawQuery(
      'SELECT r.*, EXISTS (SELECT 1 FROM stock_movements m '
      'JOIN transfer_receipt_items ri ON ri.id = m.receipt_item_id '
      "WHERE ri.receipt_id = r.id AND m.type = 'REVERSAL') AS undone "
      'FROM transfer_receipts r WHERE r.transfer_id = ? ORDER BY r.id',
      [id],
    )) {
      final uuid = SyncSchema.uuidText(row['uuid']);
      var undone = row['undone'] == 1;
      if (!undone) undone = await isUndone(db, uuid);
      final device = (row['receipt_no']! as int) ~/ SyncSchema.numberSpan;
      receipts.add(
        TransferReceipt(
          id: row['id']! as int,
          uuid: uuid,
          receiptNo: row['receipt_no']! as int,
          seriesNo: row['series_no'] as int?,
          seriesPrefix: row['series_prefix'] as String?,
          kind: ReceiptKind.fromDb(row['kind']),
          locationId: row['location_id']! as int,
          receivedAt: _at(row['received_at']),
          userName: row['user_name'] as String?,
          note: row['note'] as String?,
          deviceNo: device,
          deviceName: devices[device],
          undone: undone,
          lines: {
            for (final item in await db.query(
              'transfer_receipt_items',
              columns: ['transfer_item_id', 'base_qty_thousandths'],
              where: 'receipt_id = ?',
              whereArgs: [row['id']],
            ))
              if (item['transfer_item_id'] case final int line)
                line: item['base_qty_thousandths']! as int,
          },
        ),
      );
    }
    final kindOf = {for (final r in receipts) r.id: r.kind};
    // What every movement of every line says.
    final sums = <int, Map<String, int>>{};
    void add(int line, String what, int qty) {
      final of = sums[line] ??= {};
      of[what] = (of[what] ?? 0) + qty;
    }

    for (final row in await db.rawQuery(
      'SELECT m.location_id, m.qty_thousandths, m.reason, '
      'COALESCE(ri.transfer_item_id, m.transfer_item_id) AS line, '
      'ri.receipt_id FROM stock_movements m '
      'LEFT JOIN transfer_receipt_items ri ON ri.id = m.receipt_item_id '
      'WHERE m.transfer_item_id IN '
      '(SELECT t.id FROM stock_transfer_items t WHERE t.transfer_id = ?) '
      'OR m.receipt_item_id IN (SELECT ri2.id FROM transfer_receipt_items ri2 '
      'JOIN transfer_receipts r2 ON r2.id = ri2.receipt_id '
      'WHERE r2.transfer_id = ?)',
      [id, id],
    )) {
      final line = row['line'];
      if (line is! int) continue;
      final qty = row['qty_thousandths']! as int;
      final at = row['location_id'] as int?;
      final receipt = row['receipt_id'] as int?;
      if (at == transit) {
        add(line, 'way', qty);
        if (row['reason'] == 'LOST') add(line, 'lost', -qty);
      } else if (receipt == null) {
        // The send itself: out of the sender, or (in one step) in.
        if (at == to && head['needs_receipt'] == 0) add(line, 'in', qty);
      } else if (at == to) {
        add(line, 'in', qty);
      } else if (at == from) {
        add(line, kindOf[receipt] == ReceiptKind.received ? 'extra' : 'back',
            kindOf[receipt] == ReceiptKind.received ? -qty : qty);
      }
    }
    final lines = [
      for (final row in await db.query(
        'stock_transfer_items',
        where: 'transfer_id = ?',
        whereArgs: [id],
        orderBy: 'sort_order, id',
      ))
        _line(row, sums[row['id']] ?? const {}),
    ];
    final undoneFree = [for (final r in receipts) if (!r.undone) r];
    TransferReceipt? opening;
    for (final r in undoneFree) {
      if (r.kind.opens) {
        opening = r;
        break;
      }
    }
    final waiting = lines.fold(0, (sum, l) => sum + l.onTheWayThousandths);
    final status = head['needs_receipt'] == 0
        ? TransferStatus.moved
        : opening == null
            ? TransferStatus.onTheWay
            : opening.kind == ReceiptKind.cancelled
                ? TransferStatus.cancelled
                : waiting > 0
                    ? TransferStatus.short
                    : TransferStatus.received;
    final number = head['transfer_no']! as int;
    return StockTransfer(
      id: id,
      uuid: SyncSchema.uuidText(head['uuid']),
      transferNo: number,
      seriesNo: head['series_no'] as int?,
      seriesPrefix: head['series_prefix'] as String?,
      fromId: from,
      toId: to,
      needsReceipt: head['needs_receipt'] == 1,
      sentAt: _at(head['sent_at']),
      userName: head['user_name'] as String?,
      note: head['note'] as String?,
      deviceNo: number ~/ SyncSchema.numberSpan,
      status: status,
      lines: lines,
      receipts: receipts,
    );
  }

  static TransferLine _line(Map<String, Object?> row, Map<String, int> sums) =>
      TransferLine(
        id: row['id']! as int,
        productId: row['product_id'] as int?,
        productName: row['product_name']! as String,
        unitName: row['unit_name'] as String?,
        qtyThousandths: row['qty_thousandths']! as int,
        packageFactorThousandths: row['package_factor_thousandths'] as int?,
        baseQtyThousandths: row['base_qty_thousandths']! as int,
        baseUnitName: row['base_unit_name'] as String?,
        receivedThousandths: sums['in'] ?? 0,
        onTheWayThousandths: sums['way'] ?? 0,
        lostThousandths: sums['lost'] ?? 0,
        returnedThousandths: sums['back'] ?? 0,
        extraThousandths: sums['extra'] ?? 0,
      );

  /// Whether the main device took the paper [uuidHex] back although it had
  /// nothing to move back (every line 0): its line on the review list says
  /// so.
  static Future<bool> isUndone(DatabaseExecutor db, String uuidHex) async =>
      (await db.rawQuery(
        'SELECT 1 FROM audit_log WHERE action = ? AND details LIKE ? LIMIT 1',
        [AuditAction.syncTransferTwice.db, '%"receipt":"$uuidHex"%'],
      ))
          .isNotEmpty;

  static const String _undoneSql =
      'EXISTS (SELECT 1 FROM stock_movements m '
      'JOIN transfer_receipt_items ri ON ri.id = m.receipt_item_id '
      "WHERE ri.receipt_id = r.id AND m.type = 'REVERSAL')";

  static String _summarySql(String where) =>
      'SELECT h.*, (SELECT COUNT(*) FROM stock_transfer_items t '
      'WHERE t.transfer_id = h.id) AS line_count, '
      '(SELECT r.kind FROM transfer_receipts r WHERE r.transfer_id = h.id '
      "AND r.kind IN ('RECEIVED', 'CANCELLED') AND NOT $_undoneSql "
      'ORDER BY r.id LIMIT 1) AS opening, '
      '(SELECT COALESCE(SUM(m.qty_thousandths), 0) FROM stock_movements m '
      'WHERE m.location_id = ${StockLedger.transitLocationSql} '
      'AND (m.transfer_item_id IN (SELECT t.id FROM stock_transfer_items t '
      'WHERE t.transfer_id = h.id) OR m.receipt_item_id IN '
      '(SELECT ri.id FROM transfer_receipt_items ri JOIN transfer_receipts r '
      'ON r.id = ri.receipt_id WHERE r.transfer_id = h.id))) AS way '
      'FROM stock_transfers h WHERE $where';

  static TransferSummary _summary(Map<String, Object?> row) {
    final opening = row['opening'];
    final status = row['needs_receipt'] == 0
        ? TransferStatus.moved
        : opening == null
            ? TransferStatus.onTheWay
            : opening == ReceiptKind.cancelled.db
                ? TransferStatus.cancelled
                : (row['way']! as int) > 0
                    ? TransferStatus.short
                    : TransferStatus.received;
    return TransferSummary(
      id: row['id']! as int,
      transferNo: row['transfer_no']! as int,
      seriesNo: row['series_no'] as int?,
      seriesPrefix: row['series_prefix'] as String?,
      fromId: row['from_location_id']! as int,
      toId: row['to_location_id']! as int,
      sentAt: _at(row['sent_at']),
      status: status,
      lineCount: row['line_count']! as int,
      userName: row['user_name'] as String?,
    );
  }

  /// THE LIST, newest first. [open]: only what is still on the way.
  /// [locationId]: sent from or to one place (a role that sees only this
  /// device's place).
  Future<List<TransferSummary>> list({
    bool open = false,
    int? locationId,
    int limit = pageSize,
    int offset = 0,
  }) async {
    final rows = await _db.rawQuery(
      '${_summarySql(locationId == null ? '1' : '(h.from_location_id = ? OR h.to_location_id = ?)')} '
      'ORDER BY h.sent_at DESC, h.id DESC LIMIT ? OFFSET ?',
      [?locationId, ?locationId, if (open) 100000 else limit, if (open) 0 else offset],
    );
    final out = [for (final row in rows) _summary(row)];
    if (!open) return out;
    final waiting = [
      for (final summary in out)
        if (summary.status == TransferStatus.onTheWay ||
            summary.status == TransferStatus.short)
          summary,
    ];
    return waiting.length > offset
        ? waiting.sublist(offset, (offset + limit).clamp(0, waiting.length))
        : const [];
  }

  /// "NOT RECEIVED FOR 3 DAYS": transfers to places that confirm, sent more
  /// than [remindAfter] ago, of which something is still on the way.
  Future<List<TransferSummary>> forgotten({DateTime? now}) async {
    final before = _ms((now ?? ShopClock.now()).subtract(remindAfter));
    final rows = await _db.rawQuery(
      '${_summarySql('h.needs_receipt = 1 AND h.sent_at < ?')} '
      'ORDER BY h.sent_at, h.id',
      [before],
    );
    return [
      for (final row in rows)
        if ((row['way']! as int) > 0 && row['opening'] != 'CANCELLED')
          _summary(row),
    ];
  }

  /// Every transfer nobody has received or cancelled, the oldest first — the
  /// ids and the two ends, and nothing of the ledger is read (the van
  /// screens ask after every sale, app 2.0.7).
  Future<List<({int id, int fromId, int toId})>> unreceived() async => [
        for (final row in await _db.rawQuery(
          'SELECT h.id, h.from_location_id, h.to_location_id '
          'FROM stock_transfers h WHERE h.needs_receipt = 1 AND NOT EXISTS '
          '(SELECT 1 FROM transfer_receipts r WHERE r.transfer_id = h.id '
          "AND r.kind IN ('RECEIVED', 'CANCELLED') AND NOT $_undoneSql) "
          'ORDER BY h.sent_at, h.id',
        ))
          (
            id: row['id']! as int,
            fromId: row['from_location_id']! as int,
            toId: row['to_location_id']! as int,
          ),
      ];

  /// How many transfers wait to be received AT [locationId] (null: anywhere)
  /// — the badge of the transfers tile.
  Future<int> waitingAt(int? locationId) async {
    final rows = await _db.rawQuery(
      '${_summarySql('h.needs_receipt = 1${locationId == null ? '' : ' AND h.to_location_id = ?'}')} ',
      [?locationId],
    );
    return rows
        .where((row) => row['opening'] == null && (row['way']! as int) > 0)
        .length;
  }
}
