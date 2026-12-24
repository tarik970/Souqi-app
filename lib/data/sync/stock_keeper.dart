import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../domain/models/stock.dart';
import '../../domain/models/voucher.dart';
import '../db/sync_schema.dart';
import '../repositories/audit_repository.dart';
import '../repositories/average_costs.dart';
import '../repositories/stock_ledger.dart';
import '../repositories/stocktake_repository.dart';
import 'cut_papers.dart';
import 'field_costs.dart';
import 'review_list.dart';
import 'supplier_rules.dart';
import 'sync_spec.dart';
import 'transfer_rules.dart';

/// WHAT THE MAIN DEVICE DOES ABOUT STOCK once rows of a device are in (app
/// 2.0.0, docs/inventory-design.md §5.2, §6.2, §9.3) — with the triggers
/// on: what it writes is its own change and travels.
///
/// 1. A PAPER WITHOUT ITS MOVEMENTS ([complete]): the device had not heard
///    that the shop keeps stock. The main device writes them — under the
///    very ids the device would have used ([StockIds]). When the SWITCH
///    itself arrives from another device (a main device that was away hands
///    in what it did, a restored one hears what it had forgotten), every
///    paper made since gets the same look.
/// 2. A COUNT THE MOVEMENTS DO NOT ADD UP TO ([StockLedger.settle]).
/// 3. MORE SOLD THAN THERE WAS, where the shop forbids it: both sales
///    stand, the owner is told.
/// 4. A PRODUCT SOLD OR COUNTED IN A UNIT IT DOES NOT HAVE ANY MORE: the
///    movement stands, the owner is asked to count it again.
abstract final class StockKeeper {
  /// WHAT THE ROWS CHANGE ABOUT THE AVERAGE COSTS of this device — the main
  /// device's or a counter's (app 2.0.1): a product was given another cost,
  /// the shop switched purchases on or off, or deliveries arrived (which the
  /// triggers of the ledger noted). In the transaction that wrote the rows,
  /// so that no sale is costed in between.
  static Future<void> costs(
    DatabaseExecutor txn,
    Iterable<WireRow> rows,
  ) async {
    for (final row in rows) {
      if (row.deleted) continue;
      if (row.table == 'settings' &&
          AverageCosts.settings.contains(row.values['key'])) {
        await AverageCosts.forgetAll(txn);
      } else if (row.table == 'products') {
        await txn.rawUpdate(
          'UPDATE stock_costs SET stale = 1 WHERE stale = 0 '
          'AND product_id = (SELECT id FROM products WHERE uuid = ?)',
          [row.uuid],
        );
      } else if (row.table == 'archived_stock') {
        // How many there were when the year was archived: what its average
        // starts from (app 2.0.7).
        if (SyncSchema.uuidFromText(row.parents['product_id'])
            case final product?) {
          await txn.rawUpdate(
            'UPDATE stock_costs SET stale = 1 WHERE stale = 0 '
            'AND product_id = (SELECT id FROM products WHERE uuid = ?)',
            [product],
          );
        }
      }
    }
    await AverageCosts.refresh(txn);
  }

  static Future<void> afterBatch(
    Transaction txn,
    int device,
    Iterable<WireRow> rows,
  ) async {
    await costs(txn, rows);
    // What a distributor's phone could not say (app 2.0.7) — before a
    // movement is written from its lines.
    await FieldCosts.afterBatch(txn, device, rows);
    await SupplierRules.afterBatch(txn, device, rows);
    final ledger = await StockLedger.open(txn);
    if (ledger == null) {
      // STOCK IS SWITCHED OFF, but the papers in this batch were written
      // while it was on, and moved goods: the first word stands all the
      // same. (Not left for the day it is switched on again: nothing would
      // look at them then.)
      await TransferRules.afterBatch(
        txn,
        await StockLedger.forPapers(txn),
        device,
        rows,
      );
      return;
    }
    final invoices = <String>{};
    final returns = <String>{};
    final movements = <Uint8List>[];
    var switched = false;
    for (final row in rows) {
      if (row.deleted) continue;
      switch (row.table) {
        case 'invoices':
          invoices.add(row.uuidHex);
        case 'invoice_items':
          if (row.parents['invoice_id'] case final String id) invoices.add(id);
        case 'invoice_returns':
          returns.add(row.uuidHex);
        case 'invoice_return_items':
          if (row.parents['return_id'] case final String id) returns.add(id);
        case 'stock_movements':
          movements.add(row.uuid);
        case 'stock_locations':
          switched = true;
        case 'settings':
          final key = row.values['key'];
          if (key == SettingsKeys.inventoryEnabled ||
              key == SettingsKeys.inventorySince) {
            switched = true;
          }
      }
    }
    if (switched) await _since(txn, ledger, invoices, returns);
    final touched = <StockKey>{};
    final sold = <StockKey>{};
    final units = <int, (String, int)>{};
    for (final id in invoices) {
      final moved = await _completeSale(txn, ledger, id);
      touched.addAll(moved);
      sold.addAll(moved);
    }
    for (final id in returns) {
      touched.addAll(await _completeReturn(txn, ledger, id));
    }
    for (var i = 0; i < movements.length; i += 400) {
      final some = movements.sublist(
        i,
        i + 400 < movements.length ? i + 400 : movements.length,
      );
      for (final row in await txn.rawQuery(
        'SELECT type, product_id, location_id, base_unit_name, '
        'moved_at FROM stock_movements '
        'WHERE uuid IN (${List.filled(some.length, '?').join(', ')}) '
        'AND product_id IS NOT NULL AND location_id IS NOT NULL',
        some,
      )) {
        final key =
            StockKey(row['product_id']! as int, row['location_id']! as int);
        touched.add(key);
        if (row['type'] == StockMovementType.sale.db) sold.add(key);
        if (row['base_unit_name'] case final String unit) {
          final at = row['moved_at']! as int;
          final known = units[key.productId];
          if (known == null || at > known.$2) units[key.productId] = (unit, at);
        }
      }
    }
    // Transfers and stocktakes (app 2.0.2): the first word about a transfer
    // stands, a line counted after its stocktake is a question.
    touched.addAll(await TransferRules.afterBatch(txn, ledger, device, rows));
    await StocktakeRepository.afterBatch(txn, device, rows);
    await ledger.settle(touched);
    for (final key in sold) {
      await _oversold(txn, ledger, key, device);
    }
    for (final MapEntry(key: product, value: (unit, at)) in units.entries) {
      await _otherUnit(txn, ledger, product, unit, at, device);
    }
  }

  /// Whether [movement] brings back the goods of a sale that is NOT voided
  /// here: it names no sale any more (the device that wrote it deleted the
  /// sale after it had voided it), and its id is the one the void of a line
  /// of a standing sale has.
  static Future<bool> givesBackASaleThatStands(
    DatabaseExecutor db,
    Map<String, Object?> movement,
    Uint8List uuid,
  ) async {
    if (movement['type'] != StockMovementType.saleVoid.db ||
        movement['invoice_id'] != null) {
      return false;
    }
    // (A void is dated like its sale: [StockLedger.voided].)
    final id = SyncSchema.uuidText(uuid);
    for (final sale in await db.rawQuery(
      'SELECT m.uuid FROM stock_movements m '
      'JOIN invoices i ON i.id = m.invoice_id '
      "WHERE m.type = 'SALE' AND m.moved_at = ? AND i.voided_at IS NULL",
      [movement['moved_at']],
    )) {
      final back = StockIds.of(sale['uuid'], StockIds.cancelled);
      if (SyncSchema.uuidText(back) == id) return true;
    }
    return false;
  }

  /// Every paper made since the shop keeps stock that names no place, added
  /// to [invoices] and [returns].
  static Future<void> _since(
    DatabaseExecutor db,
    StockLedger ledger,
    Set<String> invoices,
    Set<String> returns,
  ) async {
    for (final row in await db.rawQuery(
      'SELECT uuid FROM invoices '
      'WHERE created_at >= ? AND location_id IS NULL ORDER BY id',
      [ledger.sinceMs],
    )) {
      invoices.add(SyncSchema.uuidText(row['uuid']));
    }
    for (final row in await db.rawQuery(
      'SELECT uuid FROM invoice_returns r WHERE created_at >= ? '
      'AND NOT EXISTS (SELECT 1 FROM invoice_return_items t '
      'WHERE t.return_id = r.id AND t.location_id IS NOT NULL) ORDER BY id',
      [ledger.sinceMs],
    )) {
      returns.add(SyncSchema.uuidText(row['uuid']));
    }
  }

  /// "Count «Sugar» again": the device wrote [unit], and the product is kept
  /// in another one now. Only when [unit] IS another unit of the shop — a
  /// unit that was merely given a new name is the same unit — and only for
  /// a product somebody counted, and not since in the unit it has now.
  static Future<void> _otherUnit(
    Transaction txn,
    StockLedger ledger,
    int productId,
    String unit,
    int movedAt,
    int device,
  ) async {
    final rows = await txn.rawQuery(
      'SELECT p.name, u.name_ar, u.name_en, d.name AS device_name '
      'FROM products p JOIN units u ON u.id = p.unit_id '
      'LEFT JOIN devices d ON d.device_no = ? '
      'WHERE p.id = ? AND u.name_ar != ? AND u.name_en != ? '
      'AND EXISTS (SELECT 1 FROM units o WHERE o.name_ar = ? OR o.name_en = ?) '
      'AND EXISTS (SELECT 1 FROM stock_levels l '
      'WHERE l.product_id = p.id AND l.counted_at >= ?) '
      'AND NOT EXISTS (SELECT 1 FROM stock_movements c '
      'WHERE c.product_id = p.id AND c.moved_at > ? '
      "AND c.type IN ('OPENING', 'COUNT') "
      'AND c.base_unit_name IN (u.name_ar, u.name_en))',
      [
        device,
        productId,
        unit,
        unit,
        unit,
        unit,
        ledger.sinceMs,
        movedAt,
      ],
    );
    if (rows.isEmpty) return;
    if (await ReviewList.waitsFor(
      txn,
      AuditAction.syncCountAgain,
      productId,
    )) {
      return;
    }
    final row = rows.first;
    final name = row['device_name'] as String?;
    final line = await AuditRepository(txn).log(
      AuditAction.syncCountAgain,
      productId: productId,
      productName: row['name'] as String?,
      entityType: 'product',
      entityId: productId,
      details: {
        'old_unit': unit,
        'unit': row['name_ar'],
        'unit_en': row['name_en'],
        'device': device,
        'device_name': name == null || name.isEmpty ? null : name,
      },
    );
    await ReviewList.open(txn, line);
  }

  static Future<Map<String, Object?>?> _row(
    DatabaseExecutor db,
    String table,
    String uuidHex,
  ) async {
    final rows = await db.query(
      table,
      where: 'uuid = ?',
      whereArgs: [SyncSchema.uuidFromText(uuidHex)],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// A sale made since the shop keeps stock that names no location: the
  /// device did not know. (With a location, a line without a movement is a
  /// product that was not counted then: left alone.) A voided one is taken
  /// back as well, whoever had written the sale's movements.
  static Future<Set<StockKey>> _completeSale(
    Transaction txn,
    StockLedger ledger,
    String uuidHex,
  ) async {
    final invoice = await _row(txn, 'invoices', uuidHex);
    if (invoice == null) return const {};
    final id = invoice['id']! as int;
    final moved = <StockKey>{};
    if (invoice['location_id'] == null &&
        (invoice['created_at']! as int) >= ledger.sinceMs) {
      final location = await ledger.sellsFrom(
        deviceNo: (invoice['invoice_no']! as int) ~/ SyncSchema.numberSpan,
      );
      if (location != null) {
        await txn.update(
          'invoices',
          {'location_id': location},
          where: 'id = ?',
          whereArgs: [id],
        );
        moved.addAll(await ledger.sold(id, locationId: location));
      }
    }
    if (invoice['voided_at'] != null) moved.addAll(await ledger.voided(id));
    return moved;
  }

  /// The same for a return: one that moved its goods names a place on every
  /// line.
  static Future<Set<StockKey>> _completeReturn(
    Transaction txn,
    StockLedger ledger,
    String uuidHex,
  ) async {
    final paper = await _row(txn, 'invoice_returns', uuidHex);
    if (paper == null || (paper['created_at']! as int) < ledger.sinceMs) {
      return const {};
    }
    final known = await txn.rawQuery(
      'SELECT 1 FROM invoice_return_items '
      'WHERE return_id = ? AND location_id IS NOT NULL LIMIT 1',
      [paper['id']],
    );
    if (known.isNotEmpty) return const {};
    return ledger.returned(paper['id']! as int);
  }

  /// PAPERS A DEVICE BROUGHT BACK to a main device that did not have them
  /// (app 2.0.7, `Reconcile`): they name the place the goods left or came to,
  /// but the device may not hold the movements (a distributor's phone: none
  /// of another place; any counter: those of a paper its connection was cut
  /// in). Written here from the lines, under the ids those movements had.
  static Future<void> broughtBack(
    Transaction txn,
    int device,
    String table,
    Iterable<Uint8List> papers,
  ) async {
    final ledger = await StockLedger.open(txn);
    if (ledger == null) return;
    final moved = await CutPapers.complete(txn, ledger, table, papers);
    if (table == 'transfer_receipts') {
      // One that had been taken back is taken back with its goods.
      await TransferRules.decideAll(txn, ledger);
    }
    if (moved.isEmpty) return;
    await ledger.settle(moved);
    for (final key in moved) {
      await _oversold(txn, ledger, key, device);
    }
  }

  /// "«Sugar»: 2 more sold than there were" — only where selling below zero
  /// is forbidden, only for a counted product, and once until the owner has
  /// answered.
  static Future<void> _oversold(
    Transaction txn,
    StockLedger ledger,
    StockKey key,
    int device,
  ) async {
    final rows = await txn.rawQuery(
      'SELECT l.qty_thousandths, p.name, p.uuid, u.name_ar AS unit, '
      'u.name_en AS unit_en, '
      'd.name AS device_name FROM stock_levels l '
      'JOIN stock_locations k ON k.id = l.location_id '
      'JOIN products p ON p.id = l.product_id '
      'LEFT JOIN units u ON u.id = p.unit_id '
      'LEFT JOIN devices d ON d.device_no = ? '
      'WHERE l.product_id = ? AND l.location_id = ? '
      "AND k.below_zero = 'FORBID' AND l.qty_thousandths < 0 "
      'AND l.counted_at >= ?',
      [device, key.productId, key.locationId, ledger.sinceMs],
    );
    if (rows.isEmpty) return;
    if (await ReviewList.waitsFor(
      txn,
      AuditAction.syncOversold,
      key.productId,
    )) {
      return;
    }
    final row = rows.first;
    final name = row['device_name'] as String?;
    final line = await AuditRepository(txn).log(
      AuditAction.syncOversold,
      productId: key.productId,
      productName: row['name'] as String?,
      entityType: 'product',
      entityId: key.productId,
      details: {
        'qty': -(row['qty_thousandths']! as int),
        'unit': row['unit'],
        'unit_en': row['unit_en'],
        'device': device,
        'device_name': name == null || name.isEmpty ? null : name,
      },
    );
    await ReviewList.open(txn, line);
  }

  /// A DEVICE TAKES OVER AS THE MAIN DEVICE: what it sold before it had
  /// heard of the switch is nobody else's to complete any more, and the
  /// counts it holds are checked once, all of them. So are the transfers
  /// about which it holds more than one paper (its own may never have
  /// reached the main device it replaces). And the papers its connection was
  /// cut in get their goods ([CutPapers]).
  static Future<void> settleAll(Transaction db) async {
    final papers = await StockLedger.forPapers(db);
    final ledger = await StockLedger.open(db);
    if (ledger != null) {
      for (final MapEntry(key: table, value: uuids)
          in (await CutPapers.found(db)).entries) {
        await CutPapers.complete(db, ledger, table, uuids);
      }
    }
    await CutPapers.closed(db);
    await TransferRules.completeAll(db, papers);
    await TransferRules.decideAll(db, papers);
    if (ledger == null) return;
    final invoices = <String>{};
    final returns = <String>{};
    await _since(db, ledger, invoices, returns);
    for (final id in invoices) {
      await _completeSale(db, ledger, id);
    }
    for (final id in returns) {
      await _completeReturn(db, ledger, id);
    }
    final rows = await db.query(
      'stock_levels',
      columns: ['product_id', 'location_id'],
      where: 'counted_at IS NOT NULL',
    );
    await ledger.settle([
      for (final row in rows)
        StockKey(row['product_id']! as int, row['location_id']! as int),
    ]);
  }
}
