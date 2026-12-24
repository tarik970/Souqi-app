import 'package:sqflite/sqflite.dart';

import '../../domain/models/transfer.dart';
import '../../domain/models/voucher.dart';
import '../db/sync_schema.dart';
import '../repositories/audit_repository.dart';
import '../repositories/stock_ledger.dart';
import '../repositories/transfer_repository.dart';
import 'review_list.dart';
import 'sync_spec.dart';

/// TRANSFERS ACROSS DEVICES (app 2.0.2, docs/inventory-design.md §5.4, §10)
/// — what the main device decides once papers about a transfer are in.
///
/// THE FIRST WORD STANDS. Of the papers that say the first word about a
/// transfer (received, cancelled) the one that reached the main device
/// first stands; another one — two phones that both received it offline,
/// one that cancelled while the other received — is TAKEN BACK: the exact
/// opposite of each of its movements ([StockLedger.receiptUndone]), and a
/// line on the review list. A paper about what was still on the way (came
/// later, never left, lost) stands only while it fits what is still on the
/// way after the papers before it. Decided in the order the main device has
/// the papers (its own ids), and what was taken back once stays taken back
/// — a new main device decides the same.
///
/// MORE RECEIVED THAN SENT: the receiving device took the difference from
/// the sender's stock; the owner is told (the review list).
abstract final class TransferRules {
  static Future<Set<StockKey>> afterBatch(
    Transaction txn,
    StockLedger ledger,
    int device,
    Iterable<WireRow> rows,
  ) async {
    final receipts = <String>{};
    final lines = <String>{};
    for (final row in rows) {
      if (row.deleted) continue;
      switch (row.table) {
        case 'transfer_receipts':
          receipts.add(row.uuidHex);
        case 'transfer_receipt_items':
          if (row.parents['receipt_id'] case final String id) receipts.add(id);
          lines.add(row.uuidHex);
      }
    }
    if (receipts.isEmpty) return const {};
    final transfers = <int>{};
    final fresh = <int>{};
    for (final hex in receipts) {
      final found = await txn.query(
        'transfer_receipts',
        columns: ['id', 'transfer_id'],
        where: 'uuid = ?',
        whereArgs: [SyncSchema.uuidFromText(hex)],
        limit: 1,
      );
      if (found.isEmpty) continue;
      transfers.add(found.first['transfer_id']! as int);
      fresh.add(found.first['id']! as int);
    }
    final moved = <StockKey>{};
    for (final transfer in transfers.toList()..sort()) {
      moved.addAll(
        await decide(txn, ledger, transfer, device: device, fresh: fresh),
      );
    }
    return moved;
  }

  /// A device that takes over as the main device may have got HALF OF WHAT
  /// A TRANSFER MOVED: its connection was cut between two rows, and the main
  /// device that had the other half is gone (chaos 30558: the goods had
  /// left the shop and were nowhere). What is missing is written from the
  /// paper, under the id it had.
  static Future<Set<StockKey>> completeAll(
    DatabaseExecutor txn,
    StockLedger ledger,
  ) async {
    final moved = <StockKey>{};
    for (final row in await txn.rawQuery(
      'SELECT DISTINCT t.transfer_id FROM stock_transfer_items t '
      'JOIN stock_movements m ON m.transfer_item_id = t.id '
      'GROUP BY t.id HAVING SUM(m.qty_thousandths) != 0 '
      'ORDER BY t.transfer_id',
    )) {
      moved.addAll(await ledger.transferSent(row['transfer_id']! as int));
    }
    for (final row in await txn.rawQuery(
      'SELECT DISTINCT ri.receipt_id FROM transfer_receipt_items ri '
      'JOIN transfer_receipts r ON r.id = ri.receipt_id '
      'JOIN stock_movements m ON m.receipt_item_id = ri.id '
      "WHERE r.kind != '${ReceiptKind.lost.db}' "
      'GROUP BY ri.id HAVING SUM(m.qty_thousandths) != 0 '
      "AND SUM(m.type = 'REVERSAL') = 0 ORDER BY ri.receipt_id",
    )) {
      moved.addAll(await ledger.receiptWritten(row['receipt_id']! as int));
    }
    return moved;
  }

  /// Every transfer with more than one paper about it, decided once more — a
  /// device that takes over as the main device.
  static Future<void> decideAll(
    DatabaseExecutor txn,
    StockLedger ledger,
  ) async {
    for (final row in await txn.rawQuery(
      'SELECT transfer_id FROM transfer_receipts '
      'GROUP BY transfer_id HAVING COUNT(*) > 1 ORDER BY transfer_id',
    )) {
      await decide(txn, ledger, row['transfer_id']! as int);
    }
  }

  /// THE RULE for one transfer. [fresh]: the papers that have just arrived
  /// (only they are told about as "more received than sent").
  static Future<Set<StockKey>> decide(
    DatabaseExecutor txn,
    StockLedger ledger,
    int transferId, {
    int? device,
    Set<int> fresh = const {},
  }) async {
    final heads = await txn.query(
      'stock_transfers',
      where: 'id = ?',
      whereArgs: [transferId],
      limit: 1,
    );
    if (heads.isEmpty) return const {};
    final head = heads.first;
    final waiting = <int, int>{
      for (final row in await txn.query(
        'stock_transfer_items',
        columns: ['id', 'base_qty_thousandths'],
        where: 'transfer_id = ?',
        whereArgs: [transferId],
      ))
        row['id']! as int: row['base_qty_thousandths']! as int,
    };
    final papers = await txn.rawQuery(
      'SELECT r.*, EXISTS (SELECT 1 FROM stock_movements m '
      'JOIN transfer_receipt_items ri ON ri.id = m.receipt_item_id '
      "WHERE ri.receipt_id = r.id AND m.type = 'REVERSAL') AS undone "
      'FROM transfer_receipts r WHERE r.transfer_id = ? ORDER BY r.id',
      [transferId],
    );
    final moved = <StockKey>{};
    Map<String, Object?>? first;
    for (final paper in papers) {
      final uuid = SyncSchema.uuidText(paper['uuid']);
      if (paper['undone'] == 1 ||
          await TransferRepository.isUndone(txn, uuid)) {
        continue;
      }
      final kind = ReceiptKind.fromDb(paper['kind']);
      final id = paper['id']! as int;
      final qty = <int, int>{
        for (final row in await txn.query(
          'transfer_receipt_items',
          columns: ['transfer_item_id', 'base_qty_thousandths'],
          where: 'receipt_id = ?',
          whereArgs: [id],
        ))
          if (row['transfer_item_id'] case final int line)
            line: row['base_qty_thousandths']! as int,
      };
      String? why;
      if (head['needs_receipt'] == 0) {
        why = 'more';
      } else if (kind.opens) {
        if (first != null) {
          why = ReceiptKind.fromDb(first['kind']) == ReceiptKind.cancelled ||
                  kind == ReceiptKind.cancelled
              ? 'cancelled'
              : 'twice';
        }
      } else if (first == null ||
          ReceiptKind.fromDb(first['kind']) != ReceiptKind.received ||
          qty.entries.any((e) => e.value > (waiting[e.key] ?? 0))) {
        why = 'more';
      }
      if (why != null) {
        moved.addAll(await ledger.receiptUndone(id));
        await _tell(txn, AuditAction.syncTransferTwice, head, paper, {
          'why': why,
          'first': first == null ? null : _paperNo(first),
          'first_device': first == null ? null : _deviceOf(first),
        }, device);
        continue;
      }
      if (kind.opens) first = paper;
      final extra = <int, int>{};
      for (final MapEntry(key: line, value: q) in qty.entries) {
        final before = waiting[line] ?? 0;
        final taken = q < before ? q : before;
        waiting[line] = before - taken;
        if (kind == ReceiptKind.received && q > before) {
          extra[line] = q - before;
        }
      }
      if (extra.isNotEmpty && fresh.contains(id)) {
        await _extra(txn, head, paper, extra, device);
      }
    }
    return moved;
  }

  static String _paperNo(Map<String, Object?> paper) =>
      TransferRepository.docNo(
        paper['receipt_no']! as int,
        paper['series_prefix'] as String?,
        seriesNo: paper['series_no'] as int?,
      );

  static int _deviceOf(Map<String, Object?> paper) =>
      (paper['receipt_no']! as int) ~/ SyncSchema.numberSpan;

  static Future<void> _tell(
    DatabaseExecutor txn,
    AuditAction action,
    Map<String, Object?> head,
    Map<String, Object?> paper,
    Map<String, Object?> more,
    int? device,
  ) async {
    final uuid = SyncSchema.uuidText(paper['uuid']);
    // Once per paper, whatever runs again.
    final said = await txn.rawQuery(
      'SELECT 1 FROM audit_log WHERE action = ? AND details LIKE ? LIMIT 1',
      [action.db, '%"receipt":"$uuid"%'],
    );
    if (said.isNotEmpty) return;
    final writer = _deviceOf(paper);
    final name = await txn.query(
      'devices',
      columns: ['name'],
      where: 'device_no = ?',
      whereArgs: [writer],
      limit: 1,
    );
    final line = await AuditRepository(txn).log(
      action,
      entityType: 'transfer',
      entityId: head['id'] as int?,
      details: {
        'receipt': uuid,
        'transfer': TransferRepository.docNo(
          head['transfer_no']! as int,
          head['series_prefix'] as String?,
          seriesNo: head['series_no'] as int?,
        ),
        'doc': _paperNo(paper),
        'kind': paper['kind'],
        'device': writer,
        'device_name': name.isEmpty ? null : name.first['name'],
        ...more,
      },
    );
    await ReviewList.open(txn, line);
  }

  static Future<void> _extra(
    DatabaseExecutor txn,
    Map<String, Object?> head,
    Map<String, Object?> paper,
    Map<int, int> extra,
    int? device,
  ) async {
    final items = [
      for (final MapEntry(key: line, value: q) in extra.entries)
        if ((await txn.query(
          'stock_transfer_items',
          columns: ['product_name', 'base_unit_name'],
          where: 'id = ?',
          whereArgs: [line],
          limit: 1,
        ))
            case [final row])
          [row['product_name'], q, row['base_unit_name']],
    ];
    final from = await txn.query(
      'stock_locations',
      columns: ['name', 'kind'],
      where: 'id = ?',
      whereArgs: [head['from_location_id']],
      limit: 1,
    );
    await _tell(txn, AuditAction.syncTransferExtra, head, paper, {
      'items': items,
      'from': from.isEmpty ? null : from.first['name'],
      'from_kind': from.isEmpty ? null : from.first['kind'],
    }, device);
  }
}
