import 'package:sqflite/sqflite.dart';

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
      await txn.insert('counters', {'name': name, 'value': 1});
      return 1;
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
}
