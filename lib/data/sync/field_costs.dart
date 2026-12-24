import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../domain/models/invoice.dart';
import '../../domain/models/profit.dart';
import '../../domain/models/stock.dart';
import '../db/sync_schema.dart';
import '../repositories/average_costs.dart';
import '../repositories/sale_costing.dart';
import '../repositories/stock_ledger.dart';
import 'field_copy.dart';
import 'sync_spec.dart';

/// THE MAIN DEVICE FILLS IN WHAT A FIELD PHONE DOES NOT KNOW (app 2.0.7,
/// docs/inventory-design.md §16.3): a distributor's phone sells without
/// knowing a cost, so its lines, cards, returns and movements arrive without
/// one — not "unknown": NOT SAID (the column is not in the row). Once a
/// batch of rows is in, the main device writes the costs it would have
/// written had the sale been made on it: the average AT THE MOMENT OF THE
/// SALE where the shop works with averages, the batch's cost of a card, the
/// returned share of the sold line.
///
/// A cost it does not know stays unknown, as on every device; a cost that is
/// there is never touched.
///
/// THE ROW IS THE MAIN DEVICE'S FROM THEN ON (one version more, a line of its
/// log): every full device gets it. Its time stays the phone's: when a full
/// device brings the same row with the cost it was really given (a main
/// device restored from a backup), that one wins.
class FieldCosts {
  FieldCosts._(this._txn, this._device);

  final Transaction _txn;
  final int _device;

  final Map<String, SaleCosting> _costings = {};
  final Map<String, int> _masks = {};
  int? _hubNo;

  /// Whether [row] comes from a device that does not know the costs.
  static bool unsaid(WireRow row) {
    final columns = FieldCopy.withheldColumns[row.table];
    return !row.deleted &&
        columns != null &&
        !columns.any(
          (c) => row.values.containsKey(c) || row.parents.containsKey(c),
        );
  }

  static Future<void> afterBatch(
    Transaction txn,
    int device,
    Iterable<WireRow> rows,
  ) async {
    final some = [
      for (final row in rows)
        if (unsaid(row)) row,
    ];
    if (some.isEmpty) return;
    final it = FieldCosts._(txn, device);
    await txn.rawUpdate('UPDATE local_state SET paused = 1 WHERE id = 1');
    await it._all(some);
    await txn.rawUpdate('UPDATE local_state SET paused = 0 WHERE id = 1');
  }

  Future<void> _all(List<WireRow> rows) async {
    final items = <int>{};
    await _each(rows, 'voucher_codes', (id) async {
      final item = await _code(id);
      if (item != null) items.add(item);
    });
    final lines = <int>[];
    await _each(rows, 'invoice_items', (id) async => lines.add(id));
    await _lines([...lines, ...items], again: items);
    await _each(rows, 'invoice_return_items', _returned);
    await _each(rows, 'stock_movements', _moved);
  }

  /// [work] for the id of every row of [table] that is here.
  Future<void> _each(
    List<WireRow> rows,
    String table,
    Future<void> Function(int id) work,
  ) async {
    final uuids = [
      for (final row in rows)
        if (row.table == table) row.uuid,
    ];
    for (var i = 0; i < uuids.length; i += 400) {
      final some = uuids.skip(i).take(400).toList();
      for (final row in await _txn.rawQuery(
        'SELECT id FROM "$table" '
        'WHERE uuid IN (${List.filled(some.length, '?').join(', ')}) '
        'ORDER BY id',
        some,
      )) {
        await work(row['id']! as int);
      }
    }
  }

  Future<SaleCosting> _costing(String base) async =>
      _costings[base] ??= await SaleCosting.load(_txn, baseCurrencyCode: base);

  /// [values] on row [id] of [table], as a change of the main device's.
  Future<void> _write(
    String table,
    int id,
    Map<String, Object?> values,
  ) async {
    final hub = _hubNo ??= ((await _txn.rawQuery(
      'SELECT device_no FROM local_state WHERE id = 1',
    ))
            .first['device_no'] as int?) ??
        0;
    if (!_masks.containsKey(table)) {
      final columns = await SyncSchema.mergeColumns(_txn, table);
      var mask = 0;
      for (final column in FieldCopy.columnsOf(table)) {
        final index = columns.indexOf(column);
        if (index >= 0) mask |= 1 << SyncSchema.columnBit(index);
      }
      _masks[table] = mask;
    }
    await _txn.rawUpdate(
      'UPDATE "$table" SET ${values.keys.map((c) => '"$c" = ?').join(', ')}, '
      'row_version = row_version + 1, device_id = ? WHERE id = ?',
      [...values.values, '$hub', id],
    );
    await _txn.rawInsert(
      'INSERT INTO change_log (tbl, row_uuid, op, at, device_no, cols) '
      'SELECT ?, uuid, ${SyncSchema.opUpdate}, ${SyncSchema.shopNowSql}, ?, ? '
      'FROM "$table" WHERE id = ?',
      [SyncSchema.tableNo[table], hub, _masks[table], id],
    );
  }

  // ---- Cards ---------------------------------------------------------------

  /// A card the phone sold costs what its batch says. Returns the line it
  /// was sold on.
  Future<int?> _code(int id) async {
    final rows = await _txn.rawQuery(
      'SELECT c.invoice_item_id, b.cost_per_card_minor AS cost, '
      'b.cost_currency_code AS currency, i.base_currency_code AS base '
      'FROM voucher_codes c JOIN voucher_batches b ON b.id = c.batch_id '
      'JOIN invoices i ON i.id = c.invoice_id '
      "WHERE c.id = ? AND c.status = 'SOLD' "
      'AND c.sold_cost_base_minor IS NULL AND ${_madeThere('i')}',
      [id],
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    final cost = (await _costing(row['base']! as String)).cardCostBaseMinor(
      row['cost'] as int?,
      row['currency'] as String?,
    );
    if (cost != null) {
      await _write('voucher_codes', id, {'sold_cost_base_minor': cost});
    }
    return row['invoice_item_id'] as int?;
  }

  /// The paper [i] was made on this phone: a cost that is empty on a paper
  /// of another device is one that nobody knew.
  String _madeThere(String i) =>
      '$i.invoice_no / ${SyncSchema.numberSpan} = $_device';

  // ---- Sold lines ----------------------------------------------------------

  /// [again]: lines whose cards were found only now.
  Future<void> _lines(List<int> ids, {required Set<int> again}) async {
    if (ids.isEmpty) return;
    final since = await AverageCosts.since(_txn);
    // By the moment of the sale: the average of then.
    final sales = <int, List<Map<String, Object?>>>{};
    for (var i = 0; i < ids.length; i += 400) {
      final some = ids.skip(i).take(400).join(', ');
      for (final row in await _txn.rawQuery(
        'SELECT t.*, i.created_at AS "@at", i.base_currency_code AS "@base" '
        'FROM invoice_items t JOIN invoices i ON i.id = t.invoice_id '
        'WHERE t.id IN ($some) AND t.product_id IS NOT NULL '
        'AND ${_madeThere('i')} ORDER BY t.id',
      )) {
        if (row['cost_base_minor'] != null && !again.contains(row['id'])) {
          continue;
        }
        (sales[row['@at']! as int] ??= []).add(row);
      }
    }
    for (final MapEntry(key: at, value: lines) in sales.entries) {
      final averages = await AverageCosts.at(
        _txn,
        {for (final line in lines) line['product_id']! as int}.toList(),
        DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
        since: since,
      );
      for (final line in lines) {
        final id = line['id']! as int;
        final product = line['product_id']! as int;
        final costing = await _costing(line['@base']! as String);
        final average = averages[product];
        final cost = await costing.forCards(
              _txn,
              itemId: id,
              productId: product,
            ) ??
            await costing.forLine(
              _txn,
              productId: product,
              item: InvoiceItem.fromMap(line),
              then: (average: average),
            );
        if (cost == null || cost.baseMinor == line['cost_base_minor']) continue;
        await _write('invoice_items', id, cost.toRow());
      }
    }
  }

  // ---- Returned lines ------------------------------------------------------

  Future<void> _returned(int id) async {
    final rows = await _txn.rawQuery(
      'SELECT t.qty_thousandths AS qty, s.qty_thousandths AS sold, '
      's.cost_base_minor AS cost, '
      '(SELECT COALESCE(SUM(o.qty_thousandths), 0) '
      'FROM invoice_return_items o JOIN invoice_returns q '
      'ON q.id = o.return_id WHERE o.invoice_item_id = t.invoice_item_id '
      'AND (q.created_at < r.created_at '
      'OR (q.created_at = r.created_at AND o.id < t.id))) AS before '
      'FROM invoice_return_items t JOIN invoice_returns r '
      'ON r.id = t.return_id JOIN invoice_items s ON s.id = t.invoice_item_id '
      'WHERE t.id = ? AND t.cost_base_minor IS NULL '
      'AND s.cost_base_minor IS NOT NULL '
      'AND r.return_no / ${SyncSchema.numberSpan} = $_device',
      [id],
    );
    if (rows.isEmpty) return;
    final row = rows.first;
    await _write('invoice_return_items', id, {
      'cost_base_minor': returnedShareMinor(
        totalMinor: row['cost']! as int,
        soldQty: row['sold']! as int,
        returnedBefore: row['before']! as int,
        returning: row['qty']! as int,
      ),
    });
  }

  // ---- Movements -----------------------------------------------------------

  /// Goods that came in from a supplier: only the paper says what they cost,
  /// and a field phone has no such paper.
  static const Set<String> _papers = {
    'PURCHASE',
    'PURCHASE_VOID',
    'PURCHASE_RETURN',
    'COST',
  };

  Future<void> _moved(int id) async {
    final rows = await _txn.query(
      'stock_movements',
      where: 'id = ? AND value_base_minor IS NULL',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty || _papers.contains(rows.first['type'])) return;
    final value = await _valueOf(rows.first);
    if (value == null) return;
    await _write('stock_movements', id, {'value_base_minor': value});
  }

  Future<int?> _valueOf(Map<String, Object?> move) async {
    final uuid = SyncSchema.uuidText(move['uuid']);
    // What it takes back, by its calculated id.
    Future<int?> opposite(String where, List<Object?> args) async {
      for (final row in await _txn.query(
        'stock_movements',
        columns: ['uuid', 'value_base_minor'],
        where: where,
        whereArgs: args,
      )) {
        if (SyncSchema.uuidText(StockIds.of(row['uuid'], StockIds.cancelled)) !=
            uuid) {
          continue;
        }
        final value = row['value_base_minor'] as int?;
        return value == null ? null : -value;
      }
      return null;
    }

    // The line of a paper the movement was calculated from. (The paper may
    // have been archived: the movement of a return made later stays.)
    Future<int?> ofLine(String table, String link, String kind) async {
      if (move[link] == null) return null;
      for (final row in await _txn.query(
        table,
        columns: ['uuid', 'cost_base_minor'],
        where: '$link = ?',
        whereArgs: [move[link]],
      )) {
        final id = StockIds.of(row['uuid']! as Uint8List, kind);
        if (SyncSchema.uuidText(id) == uuid) {
          return row['cost_base_minor'] as int?;
        }
      }
      return null;
    }

    final type = move['type'];
    if (type == StockMovementType.sale.db) {
      final cost = await ofLine('invoice_items', 'invoice_id', StockIds.sale);
      return cost == null ? null : -cost;
    }
    if (type == StockMovementType.saleVoid.db) {
      if (move['invoice_id'] == null) return null;
      return opposite(
        'invoice_id = ? AND type = ?',
        [move['invoice_id'], StockMovementType.sale.db],
      );
    }
    if (move['reverses_id'] != null) {
      return opposite('id = ?', [move['reverses_id']]);
    }
    if (type == StockMovementType.customerReturn.db) {
      return ofLine('invoice_return_items', 'return_id', StockIds.back);
    }
    if (move['return_id'] != null) {
      final cost =
          await ofLine('invoice_return_items', 'return_id', StockIds.damaged);
      return cost == null ? null : -cost;
    }
    final product = move['product_id'] as int?;
    if (product == null) return null;
    return (await StockLedger.forPapers(_txn))
        .valueOf(product, move['qty_thousandths']! as int);
  }
}
