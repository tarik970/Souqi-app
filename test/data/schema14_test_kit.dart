import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';
import 'v13_test_kit.dart';

/// A SHOP OF RELEASE 1.3 ON A FILE, big enough for the size of the file to
/// say something: [invoices] sales of three lines, every tenth on credit,
/// written the way version 13 stamped a row (a 36-character uuid, the
/// install id as the device) with its change log as full as the sales fill
/// it (at most the 20,000 lines 1.3 kept). Returns the closed file's path.
///
/// The same shop test/data/migration_v14_test.dart times at 50,000 sales.
Future<void> writeShop13(String path, {int invoices = 3000}) async {
  const linesEach = 3;
  final old = await openAtVersion(path, 13);
  final installId =
      (await old.query('local_state')).single['device_id']! as String;
  final product = await insertProduct(old, name: 'Sugar');
  final customer = await insertCustomer(old);

  // Written with the triggers standing still, then stamped as 1.3 did.
  await old.update('local_state', {'paused': 1});
  const day = Duration.millisecondsPerDay;
  final start = DateTime.utc(2025).millisecondsSinceEpoch;
  await old.transaction((txn) async {
    final batch = txn.batch();
    for (var i = 0; i < invoices; i++) {
      final at = start + (i * (365 * day ~/ invoices));
      batch.insert('invoices', {
        'id': i + 1,
        'invoice_no': i + 1,
        'series_no': i + 1,
        'created_at': at,
        'currency_code': 'SYP',
        'base_currency_code': 'SYP',
        'rate_num': 1,
        'rate_den': 1,
        'subtotal_minor': 3000,
        'discount_minor': 0,
        'total_minor': 3000,
        'total_base_minor': 3000,
      });
      for (var line = 0; line < linesEach; line++) {
        batch.insert('invoice_items', {
          'invoice_id': i + 1,
          'product_id': product,
          'sort_order': line,
          'product_name': 'Sugar',
          'product_name_norm': 'sugar',
          'kind': 'GOODS',
          'qty_thousandths': 1000,
          'orig_unit_price_minor': 1000,
          'orig_currency_code': 'SYP',
          'orig_rate_num': 1,
          'orig_rate_den': 1,
          'unit_price_minor': 1000,
          'line_total_minor': 1000,
        });
      }
      if (i % 10 == 0) {
        batch.insert('debt_transactions', {
          'customer_id': customer,
          'type': 'DEBT',
          'direction': 1,
          'amount_base_minor': 3000,
          'invoice_id': i + 1,
          'invoice_no': i + 1,
          'created_at': at,
          'recorded_at': at,
        });
      }
    }
    await batch.commit(noResult: true);
  });
  const uuid13 = "(lower(hex(randomblob(4))) || '-' || "
      "lower(hex(randomblob(2))) || '-4' || "
      "substr(lower(hex(randomblob(2))), 2) || '-' || "
      "substr('89ab', 1 + (random() & 3), 1) || "
      "substr(lower(hex(randomblob(2))), 2) || '-' || "
      'lower(hex(randomblob(6))))';
  for (final table in ['invoices', 'invoice_items', 'debt_transactions']) {
    await old.rawUpdate(
      'UPDATE "$table" SET uuid = $uuid13, device_id = ?, '
      'row_version = 1, created_at = COALESCE(created_at, ?), '
      'updated_at = COALESCE(updated_at, created_at, ?) '
      'WHERE uuid IS NULL',
      [installId, start, start],
    );
  }
  await old.execute(
    'INSERT INTO change_log (table_name, row_uuid, op, at, device_id) '
    "SELECT 'invoices', uuid, 'I', created_at, device_id FROM invoices "
    'ORDER BY id DESC LIMIT 20000',
  );
  await old.update('local_state', {'paused': 0});
  await old.close();
}

/// A whole-number PRAGMA of [db] (`page_count`, `freelist_count`…).
Future<int> pragmaOf(Database db, String name) async =>
    ((await db.rawQuery('PRAGMA $name')).first.values.first as int?) ?? 0;
