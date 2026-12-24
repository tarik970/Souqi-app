import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// A VALID NEW ROW OF EVERY TABLE OF SCHEMA 15 (stock, app 2.0.0), for the
/// tests that go through all synchronisable tables one by one
/// (sync_tables_test, sync_foundation_14_test) — with whatever new parents it
/// needs, so that it can be made any number of times.

var _n = 0;

Future<int> insertLocation(
  DatabaseExecutor db, {
  String name = '',
  String kind = 'SHOP',
  String belowZero = 'WARN',
}) =>
    db.insert('stock_locations', {
      'name': name,
      'kind': kind,
      'below_zero': belowZero,
    });

Future<int> _supplier(DatabaseExecutor db) => db.insert(
      'suppliers',
      {'name': 'Supplier ${++_n}', 'name_norm': 'supplier $_n'},
    );

/// Writes a parent with the triggers standing still: it is no change of its
/// own, and no device is refused it — the tests ask about the row itself.
Future<int> _quietly(DatabaseExecutor db, Future<int> Function() make) async {
  final was = (await db.query('local_state')).single['paused'];
  await db.update('local_state', {'paused': 1});
  final id = await make();
  await db.update('local_state', {'paused': was});
  return id;
}

Future<int> _run(DatabaseExecutor db, int n) => db.insert('archive_runs', {
      'created_at': 2000,
      'range_from': 1000 * n,
      'range_to': 1000 * n + 1,
      'label': 'year $n',
      'file_name': '$n.souqiarchive',
    });

/// A new row of [table] (one of `MigrationV15.newTables`,
/// `MigrationV17.newTables` or `MigrationV18.newTables`); its rowid.
Future<int> insertStockRow(DatabaseExecutor db, String table) async {
  final n = ++_n;
  Future<int> parent(Future<int> Function() make) => _quietly(db, make);
  switch (table) {
    case 'product_groups':
      return db.insert('product_groups', {'name': 'G$n', 'name_norm': 'g$n'});
    case 'suppliers':
      return _supplier(db);
    case 'stock_locations':
      return insertLocation(db, name: 'Place $n', kind: 'WAREHOUSE');
    case 'stock_rules':
      return db.insert('stock_rules', {
        'product_id': await parent(() => insertProduct(db, name: 'Ruled $n')),
        'location_id': await parent(() => insertLocation(db)),
        'min_thousandths': 1000,
      });
    case 'stocktakes':
      return db.insert('stocktakes', {
        'location_id': await parent(() => insertLocation(db)),
        'opened_at': 1000,
      });
    case 'stocktake_lines':
      return db.insert('stocktake_lines', {
        'stocktake_id': await parent(() => insertStockRow(db, 'stocktakes')),
        'product_name': 'Tea',
        'counted_thousandths': 5000,
        'counted_at': 2000,
      });
    case 'stock_transfers':
      return db.insert('stock_transfers', {
        'transfer_no': 9000 + n,
        'from_location_id': await parent(() => insertLocation(db)),
        'to_location_id': await parent(() => insertLocation(db, kind: 'WAREHOUSE')),
        'sent_at': 1000,
      });
    case 'stock_transfer_items':
      return db.insert('stock_transfer_items', {
        'transfer_id': await parent(() => insertStockRow(db, 'stock_transfers')),
        'product_name': 'Tea',
        'qty_thousandths': 1000,
        'base_qty_thousandths': 1000,
      });
    case 'transfer_receipts':
      return db.insert('transfer_receipts', {
        'receipt_no': 9000 + n,
        'transfer_id': await parent(() => insertStockRow(db, 'stock_transfers')),
        'location_id': await parent(() => insertLocation(db)),
        'received_at': 2000,
      });
    case 'transfer_receipt_items':
      return db.insert('transfer_receipt_items', {
        'receipt_id': await parent(() => insertStockRow(db, 'transfer_receipts')),
        'product_name': 'Tea',
        'base_qty_thousandths': 1000,
      });
    case 'purchase_orders':
      return db.insert('purchase_orders', {
        'order_no': 9000 + n,
        'supplier_id': await parent(() => _supplier(db)),
        'ordered_at': 1000,
      });
    case 'purchase_order_items':
      return db.insert('purchase_order_items', {
        'order_id': await parent(() => insertStockRow(db, 'purchase_orders')),
        'product_name': 'Tea',
        'qty_thousandths': 1000,
        'base_qty_thousandths': 1000,
      });
    case 'purchases':
      return db.insert('purchases', {
        'purchase_no': 9000 + n,
        'supplier_id': await parent(() => _supplier(db)),
        'location_id': await parent(() => insertLocation(db)),
        'purchased_at': 1000,
        'currency_code': 'SYP',
        'base_currency_code': 'SYP',
        'rate_num': 1,
        'rate_den': 1,
      });
    case 'purchase_items':
      return db.insert('purchase_items', {
        'purchase_id': await parent(() => insertStockRow(db, 'purchases')),
        'product_name': 'Tea',
        'qty_thousandths': 1000,
        'base_qty_thousandths': 1000,
      });
    case 'purchase_returns':
      return db.insert('purchase_returns', {
        'return_no': 9000 + n,
        'supplier_id': await parent(() => _supplier(db)),
        'location_id': await parent(() => insertLocation(db)),
        'returned_at': 1000,
        'currency_code': 'SYP',
        'base_currency_code': 'SYP',
        'rate_num': 1,
        'rate_den': 1,
      });
    case 'purchase_return_items':
      return db.insert('purchase_return_items', {
        'purchase_return_id': await parent(() => insertStockRow(db, 'purchase_returns')),
        'product_name': 'Tea',
        'qty_thousandths': 1000,
        'base_qty_thousandths': 1000,
      });
    case 'supplier_transactions':
      return db.insert('supplier_transactions', {
        'supplier_id': await parent(() => _supplier(db)),
        'type': 'OPENING',
        'direction': 1,
        'amount_minor': 500,
        'currency_code': 'USD',
        'dated_at': 1000,
      });
    case 'archived_stock':
      return db.insert('archived_stock', {
        'archive_id': await parent(() => _run(db, n)),
        'product_id': await parent(() => insertProduct(db, name: 'Kept $n')),
        'location_id': await parent(() => insertLocation(db)),
        'qty_thousandths': -4000,
        'sold_thousandths': 4000,
      });
    case 'archived_costs':
      return db.insert('archived_costs', {
        'archive_id': await parent(() => _run(db, n)),
        'product_id': await parent(() => insertProduct(db, name: 'Cost $n')),
        'average_e6': 500000000,
        'cost_currency_code': 'SYP',
        'made_at': 2000,
      });
    case 'stock_movements':
      return insertMovement(
        db,
        productId: await parent(() => insertProduct(db, name: 'Moved $n')),
        locationId: await parent(() => insertLocation(db)),
        invoiceId: await parent(() => insertInvoice(db, invoiceNo: 60000 + n)),
      );
  }
  throw ArgumentError.value(table, 'table', 'no row for this table');
}

/// A movement written by hand (a write-off of one piece unless told
/// otherwise).
Future<int> insertMovement(
  DatabaseExecutor db, {
  required int? productId,
  required int locationId,
  String type = 'WRITE_OFF',
  int qty = -1000,
  int at = 5000,
  int? counted,
  int? invoiceId,
  int? returnId,
  int? reversesId,
}) =>
    db.insert('stock_movements', {
      'type': type,
      'moved_at': at,
      'location_id': locationId,
      'product_id': productId,
      'qty_thousandths': qty,
      'counted_thousandths': counted,
      'invoice_id': invoiceId,
      'return_id': returnId,
      'reverses_id': reversesId,
    });

/// A change the database accepts on a row of each new table.
const Map<String, (String, Object?)> stockRowChange = {
  'product_groups': ('sort_order', 5),
  'suppliers': ('notes', 'comes on Mondays'),
  'stock_locations': ('below_zero', 'FORBID'),
  'stock_rules': ('min_thousandths', 3000),
  'stocktakes': ('note', 'the cellar too'),
  'stocktake_lines': ('place', 'fridge'),
  'stock_transfers': ('note', 'with the van'),
  'stock_transfer_items': ('sort_order', 3),
  'transfer_receipts': ('note', 'one carton open'),
  'transfer_receipt_items': ('sort_order', 3),
  'purchase_orders': ('cancelled_at', 3000),
  'purchase_order_items': ('sort_order', 3),
  'archived_stock': ('qty_thousandths', -5000),
  'archived_costs': ('average_e6', 600000000),
  'purchases': ('note', 'paid half'),
  'purchase_items': ('sort_order', 3),
  'purchase_returns': ('note', 'broken'),
  'purchase_return_items': ('sort_order', 3),
  // Who owed is settled; whose shift it was may be filled in once — and the
  // printed name of a person at any time.
  'supplier_transactions': ('user_name', 'Somebody Else'),
  // The ledger: a link may be cleared, nothing else may change.
  'stock_movements': ('invoice_id', null),
};

/// What the two ledgers refuse.
const Map<String, (String, Object?)> stockRowChangeRefused = {
  'supplier_transactions': ('amount_minor', 1),
  'stock_movements': ('qty_thousandths', -5000),
};

/// The tables whose rows never go.
const Map<String, String> stockNeverDeleted = {
  'stock_locations': 'a place is switched off, never deleted',
  'supplier_transactions': 'ledger entries are never deleted',
  'stock_movements': 'stock movements are never deleted',
};
