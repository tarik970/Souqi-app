import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../db/sync_schema.dart';
import '../repositories/stock_ledger.dart';
import 'field_copy.dart';
import 'sync_reader.dart';
import 'sync_store.dart';

/// PAPERS WITHOUT THEIR GOODS (app 2.0.7). A counter takes the main device's
/// news in pieces, and its connection may be cut between a paper and what
/// that paper moved. The rest comes with the next connection — unless the
/// main device is lost before that: then nobody has the other half (chaos
/// 31467: a sale; chaos 31500: a transfer that was received).
///
/// A counter therefore remembers where its papers stood when a piece began
/// that did not reach the end ([noted]). When it takes over as the main
/// device, or brings such papers back to the one that did, the goods of
/// THOSE papers are written from their lines, under the ids they had
/// ([complete]). Never of older ones: a sale of something the shop did not
/// count then moved nothing, whatever the product says today.
abstract final class CutPapers {
  /// The highest id of each table of papers before the piece (JSON).
  static const String key = 'cut:papers';

  /// In the order their goods are written.
  static const List<String> tables = [
    'purchases',
    'purchase_returns',
    'invoices',
    'invoice_returns',
    'stock_transfers',
    'transfer_receipts',
  ];

  /// A batch of the main device's is about to be written ([before]), or was
  /// (in its transaction). A small piece that says everything there is — any
  /// ordinary day — writes nothing.
  static Future<void> noted(
    Transaction txn,
    SyncBatch batch, {
    required bool before,
  }) async {
    // Rows of a comparison come outside the log (`ArchiveMirror.pulled`).
    final outside = batch.upTo == batch.from && batch.rows.isNotEmpty;
    if (batch.reachesHead && !outside) {
      if (!before) await closed(txn);
      return;
    }
    if (!before || batch.rows.isEmpty) return;
    final store = SyncStore(txn);
    if (await store.read(key) != null) return;
    await store.write(
      key,
      jsonEncode({
        for (final table in tables)
          table: Sqflite.firstIntValue(
                await txn.rawQuery('SELECT MAX(id) FROM $table'),
              ) ??
              0,
      }),
    );
  }

  /// This device has everything the main device has.
  static Future<void> closed(DatabaseExecutor txn) async {
    final store = SyncStore(txn);
    if (await store.read(key) != null) await store.write(key, null);
  }

  /// The papers that came in the unfinished piece and lack goods they should
  /// have moved: table → uuids. None on a distributor's phone: it lacks most
  /// of them, and rightly (`Reconcile` sees to its papers).
  static Future<Map<String, List<Uint8List>>> found(DatabaseExecutor db) async {
    final note = await SyncStore(db).readString(key);
    if (note == null || await FieldPhone.holdsLess(db)) return const {};
    final since = await StockLedger.switchedOnAt(db);
    if (since == null) return const {};
    final from = (jsonDecode(note) as Map).cast<String, Object?>();
    final tracked = StockLedger.trackedSql('p');
    String none(String link, String line, [String? type]) =>
        'NOT EXISTS (SELECT 1 FROM stock_movements m WHERE m.$link = $line.id'
        "${type == null ? '' : " AND m.type = '$type'"})";
    String some(String link, String line, String type) =>
        'EXISTS (SELECT 1 FROM stock_movements m WHERE m.$link = $line.id '
        "AND m.type = '$type')";
    String moves(String type) =>
        '(SELECT COUNT(*) FROM stock_movements m WHERE m.invoice_id = h.id '
        "AND m.type = '$type')";
    final sql = {
      'purchases': '(h.id > ?1 AND h.created_at >= ?2 AND EXISTS (SELECT 1 '
          'FROM purchase_items t JOIN products p ON p.id = t.product_id '
          'WHERE t.purchase_id = h.id AND t.base_qty_thousandths > 0 '
          "AND $tracked AND ${none('purchase_item_id', 't', 'PURCHASE')})) "
          // (Of an older one the void alone may have been cut.)
          'OR (h.voided_at IS NOT NULL AND EXISTS (SELECT 1 '
          'FROM purchase_items t WHERE t.purchase_id = h.id '
          "AND ${some('purchase_item_id', 't', 'PURCHASE')} "
          "AND ${none('purchase_item_id', 't', 'PURCHASE_VOID')}))",
      'purchase_returns': 'h.id > ?1 AND h.created_at >= ?2 AND EXISTS '
          '(SELECT 1 FROM purchase_return_items t '
          'WHERE t.purchase_return_id = h.id AND t.base_qty_thousandths > 0 '
          "AND ${none('purchase_return_item_id', 't')})",
      'invoices': '(h.id > ?1 AND h.created_at >= ?2 '
          "AND h.location_id IS NOT NULL AND ${moves('SALE')} < (SELECT "
          'COUNT(*) FROM invoice_items t JOIN products p '
          'ON p.id = t.product_id WHERE t.invoice_id = h.id '
          'AND COALESCE(t.base_qty_thousandths, t.qty_thousandths) > 0 '
          'AND $tracked)) OR (h.voided_at IS NOT NULL '
          "AND ${moves('SALE_VOID')} < ${moves('SALE')})",
      'invoice_returns': 'h.id > ?1 AND h.created_at >= ?2 AND (SELECT '
          'COUNT(*) FROM stock_movements m WHERE m.return_id = h.id '
          "AND m.type = 'RETURN') < (SELECT COUNT(*) "
          'FROM invoice_return_items t JOIN products p '
          'ON p.id = t.product_id WHERE t.return_id = h.id '
          'AND t.location_id IS NOT NULL '
          'AND COALESCE(t.base_qty_thousandths, t.qty_thousandths) > 0 '
          'AND $tracked)',
      'stock_transfers': 'h.id > ?1 AND h.created_at >= ?2 AND EXISTS '
          '(SELECT 1 FROM stock_transfer_items t JOIN products p '
          'ON p.id = t.product_id WHERE t.transfer_id = h.id AND $tracked '
          "AND ${none('transfer_item_id', 't')})",
      'transfer_receipts': 'h.id > ?1 AND h.created_at >= ?2 AND EXISTS '
          '(SELECT 1 FROM transfer_receipt_items t JOIN products p '
          'ON p.id = t.product_id WHERE t.receipt_id = h.id AND $tracked '
          'AND t.base_qty_thousandths > 0 '
          "AND ${none('receipt_item_id', 't')})",
    };
    final papers = <String, List<Uint8List>>{};
    for (final table in tables) {
      final rows = await db.rawQuery(
        'SELECT h.uuid FROM $table h WHERE ${sql[table]} ORDER BY h.id',
        [from[table] ?? 0, since],
      );
      if (rows.isEmpty) continue;
      papers[table] = [for (final row in rows) row['uuid']! as Uint8List];
    }
    return papers;
  }

  /// THE GOODS OF [papers] of [table] are written — a movement that is there
  /// already stays as it is. In a transaction of the main device's.
  ///
  /// Their time is the paper's: a device that still holds the real movement
  /// (with the cost it was really given) wins over them.
  static Future<Set<StockKey>> complete(
    Transaction txn,
    StockLedger ledger,
    String table,
    Iterable<Uint8List> papers,
  ) async {
    final last = Sqflite.firstIntValue(
          await txn.rawQuery('SELECT MAX(id) FROM stock_movements'),
        ) ??
        0;
    final moved = <StockKey>{};
    for (final uuid in papers) {
      final rows = await txn.query(
        table,
        where: 'uuid = ?',
        whereArgs: [uuid],
        limit: 1,
      );
      if (rows.isEmpty) continue;
      final paper = rows.first;
      final id = paper['id']! as int;
      final voided = paper['voided_at'] != null;
      final old = (paper['created_at']! as int) < ledger.sinceMs;
      switch (table) {
        case 'purchases':
          if (!old) moved.addAll(await ledger.purchased(id));
          if (voided) moved.addAll(await ledger.purchaseVoided(id));
        case 'purchase_returns':
          if (!old) moved.addAll(await ledger.purchaseReturned(id));
        case 'invoices':
          final place = paper['location_id'] as int?;
          if (!old && place != null) {
            moved.addAll(await ledger.sold(id, locationId: place));
          }
          if (voided) moved.addAll(await ledger.voided(id));
        case 'invoice_returns':
          final places = await txn.rawQuery(
            'SELECT 1 FROM invoice_return_items '
            'WHERE return_id = ? AND location_id IS NOT NULL LIMIT 1',
            [id],
          );
          if (!old && places.isNotEmpty) {
            moved.addAll(await ledger.returned(id));
          }
        case 'stock_transfers':
          if (!old) moved.addAll(await ledger.transferSent(id));
        case 'transfer_receipts':
          if (!old) moved.addAll(await ledger.receiptWritten(id));
      }
    }
    if (moved.isEmpty) return moved;
    await txn.rawUpdate('UPDATE local_state SET paused = 1 WHERE id = 1');
    await txn.rawUpdate(
      'UPDATE stock_movements SET updated_at = moved_at WHERE id > ?',
      [last],
    );
    await txn.rawUpdate('UPDATE local_state SET paused = 0 WHERE id = 1');
    return moved;
  }

  /// [found] as a device says it to the main device: table number → uuids.
  static Map<String, String> toJson(Map<String, List<Uint8List>> papers) => {
        for (final MapEntry(key: table, value: uuids) in papers.entries)
          '${SyncSchema.tableNo[table]}': base64Encode([
            for (final uuid in uuids) ...uuid,
          ]),
      };

  /// What a device said: only tables of papers, in the order of [tables].
  static Map<String, List<Uint8List>> fromJson(Object? json) {
    final papers = <String, List<Uint8List>>{};
    if (json is! Map) return papers;
    for (final table in tables) {
      final text = json['${SyncSchema.tableNo[table]}'];
      if (text is! String) continue;
      final bytes = base64Decode(text);
      papers[table] = [
        for (var at = 0; at + 16 <= bytes.length; at += 16)
          Uint8List.fromList(bytes.sublist(at, at + 16)),
      ];
    }
    return papers;
  }
}
