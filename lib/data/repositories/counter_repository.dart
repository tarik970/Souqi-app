import 'package:sqflite/sqflite.dart';

import '../db/sync_schema.dart';

/// A counter that was handed a block of numbers has used the last of it
/// (`counters.block_end`; app 1.3.0 — nothing sets a block before the
/// multi-device sync does).
class CounterBlockExhaustedException implements Exception {
  const CounterBlockExhaustedException(this.name);

  final String name;

  @override
  String toString() => 'CounterBlockExhaustedException($name)';
}

/// Persistent, never-reused sequential counters (invoice numbers, payment
/// receipt numbers).
class CounterRepository {
  const CounterRepository();

  static const invoiceNo = 'invoice_no';

  /// Payment receipts ("سند قبض") of the debt ledger.
  static const receiptNo = 'receipt_no';

  /// Return documents ("مرتجع") — their own sequence, apart from the
  /// invoices'.
  static const returnNo = 'return_no';

  /// Shifts of the cash drawer.
  static const shiftNo = 'shift_no';

  /// Purchases, returns to a supplier, payments to a supplier (app 2.0.1).
  static const purchaseNo = 'purchase_no';
  static const purchaseReturnNo = 'purchase_return_no';

  /// Orders to a supplier (app 2.0.6).
  static const purchaseOrderNo = 'purchase_order_no';
  static const supplierReceiptNo = 'supplier_receipt_no';

  /// Transfers between two places, and what became of one (app 2.0.2).
  static const transferNo = 'transfer_no';
  static const transferReceiptNo = 'transfer_receipt_no';

  /// EVERY NUMBERED PAPER: the counter, and the table and column its numbers
  /// are in. What gives a joining device its block, raises a counter after
  /// its papers came back, and starts a replaced phone above the old one's
  /// numbers.
  static const List<(String name, String table, String column)> documents = [
    (invoiceNo, 'invoices', 'invoice_no'),
    (receiptNo, 'debt_transactions', 'receipt_no'),
    (returnNo, 'invoice_returns', 'return_no'),
    (shiftNo, 'shifts', 'shift_no'),
    (purchaseNo, 'purchases', 'purchase_no'),
    (purchaseReturnNo, 'purchase_returns', 'return_no'),
    (purchaseOrderNo, 'purchase_orders', 'order_no'),
    (supplierReceiptNo, 'supplier_transactions', 'receipt_no'),
    (transferNo, 'stock_transfers', 'transfer_no'),
    (transferReceiptNo, 'transfer_receipts', 'receipt_no'),
  ];

  /// Increments [name] and returns the new value.
  ///
  /// MUST be called with the enclosing transaction's executor when the new
  /// number is written in the same unit of work (e.g. saving an invoice),
  /// so a rolled-back transaction does not leak a gap unnecessarily and two
  /// concurrent saves can never share a number.
  ///
  /// A counter with a `block_end` never goes past it
  /// ([CounterBlockExhaustedException]): the numbers after it belong to
  /// another device.
  Future<int> next(DatabaseExecutor txn, String name) async {
    final updated = await txn.rawUpdate(
      'UPDATE counters SET value = value + 1 WHERE name = ? '
      'AND (block_end IS NULL OR value < block_end)',
      [name],
    );
    if (updated == 0) {
      final existing = await txn.query(
        'counters',
        columns: ['value'],
        where: 'name = ?',
        whereArgs: [name],
        limit: 1,
      );
      if (existing.isNotEmpty) throw CounterBlockExhaustedException(name);
      return _first(txn, name);
    }
    final rows = await txn.query(
      'counters',
      columns: ['value'],
      where: 'name = ?',
      whereArgs: [name],
      limit: 1,
    );
    return rows.first['value'] as int;
  }

  /// THE FIRST NUMBER OF A COUNTER THIS DATABASE DOES NOT HAVE YET: 1 on a
  /// phone on its own. A device of a shop that joined before this paper
  /// existed has no row for it, and starts in ITS OWN BLOCK like the others
  /// (device N from N × 10⁹ + 1) — above whatever of the block is in use.
  Future<int> _first(DatabaseExecutor txn, String name) async {
    final state = await txn.query(
      'local_state',
      columns: ['device_no', 'role'],
      limit: 1,
    );
    final device =
        state.isEmpty ? 0 : (state.first['device_no'] as int?) ?? 0;
    final base = device * SyncSchema.numberSpan;
    final top = base + SyncSchema.numberSpan - 1;
    var value = base;
    for (final (counter, table, column) in documents) {
      if (counter != name) continue;
      final used = await txn.rawQuery(
        'SELECT MAX("$column") AS n FROM "$table" '
        'WHERE "$column" BETWEEN ? AND ?',
        [base, top],
      );
      value = (used.first['n'] as int?) ?? base;
    }
    await txn.insert('counters', {
      'name': name,
      'value': value + 1,
      if (state.isNotEmpty && state.first['role'] == 'C') 'block_end': top,
    });
    return value + 1;
  }
}
