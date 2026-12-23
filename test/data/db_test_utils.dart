import 'dart:io';
import 'dart:typed_data';

import 'package:souqi/core/utils/normalize.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'quick_database.dart';

/// Opens a fresh in-memory database with the full v1 schema and seeds.
/// What the sync triggers keep about a row and move with EVERY change of
/// it (app 1.3.0): a test that says "nothing else of this row changed"
/// leaves these out — a cleared link is a change, and is counted as one.
const syncBookkeepingColumns = {
  'row_version',
  'updated_at',
  'updated_by_user_id',
};

Future<AppDatabase> openTestDb() {
  return AppDatabase.open(
    factory: quickDatabaseFactory,
    path: inMemoryDatabasePath,
  );
}

Future<int> insertUnit(DatabaseExecutor db) {
  return db.insert('units', {
    'name_ar': 'كغ',
    'name_en': 'kg',
    'is_preset': 0,
    'is_active': 1,
    'sort_order': 99,
  });
}

Future<int> insertProduct(
  DatabaseExecutor db, {
  String name = 'Sugar',
  String? code,
  String kind = 'GOODS',
  int? unitId,
  String currency = 'SYP',
  int soldFromCodeStock = 0,
}) {
  final now = DateTime.now().millisecondsSinceEpoch;
  return db.insert('products', {
    'name': name,
    'name_norm': name.toLowerCase(),
    'code': code,
    'kind': kind,
    'unit_id': unitId,
    'price_minor': 1000,
    'currency_code': currency,
    'sold_from_code_stock': soldFromCodeStock,
    'created_at': now,
    'updated_at': now,
  });
}

Future<int> insertCustomer(DatabaseExecutor db, {String name = 'Ahmad'}) {
  return db.insert('customers', {
    'name': name,
    'name_norm': name.toLowerCase(),
    'created_at': DateTime.now().millisecondsSinceEpoch,
  });
}

/// An invoice row. Defaults to a 1,000-minor SYP sale; the named arguments
/// cover the cases the archive and statistics tests need (another currency
/// with its own rate snapshot, a discount, customer snapshots).
Future<int> insertInvoice(
  DatabaseExecutor db, {
  required int invoiceNo,
  DateTime? createdAt,
  String currency = 'SYP',
  int rateNum = 1,
  int rateDen = 1,
  int subtotalMinor = 1000,
  int discountMinor = 0,
  int? totalMinor,
  int? totalBaseMinor,
  String? customerName,
  String? customerPhone,
  String? accountNumber,
}) {
  final total = totalMinor ?? (subtotalMinor - discountMinor);
  return db.insert('invoices', {
    'invoice_no': invoiceNo,
    'created_at':
        (createdAt ?? DateTime.now()).toUtc().millisecondsSinceEpoch,
    'currency_code': currency,
    'base_currency_code': 'SYP',
    'rate_num': rateNum,
    'rate_den': rateDen,
    'subtotal_minor': subtotalMinor,
    'discount_type': discountMinor > 0 ? 'AMOUNT' : null,
    'discount_value': discountMinor > 0 ? discountMinor : null,
    'discount_minor': discountMinor,
    'total_minor': total,
    'total_base_minor': totalBaseMinor ?? total,
    'customer_name': customerName,
    'customer_name_norm':
        customerName == null ? null : normalizeName(customerName),
    'customer_phone': customerPhone,
    'customer_phone_norm':
        customerPhone == null ? null : normalizePhone(customerPhone),
    'account_number': accountNumber,
    'account_number_norm':
        accountNumber == null ? null : normalizeCode(accountNumber),
  });
}

Future<int> insertInvoiceItem(
  DatabaseExecutor db, {
  required int invoiceId,
  int? productId,
  String name = 'Sugar',
  int qtyThousandths = 1000,
  int unitPriceMinor = 1000,
  int? lineTotalMinor,
  String currency = 'SYP',
  int rateNum = 1,
  int rateDen = 1,
  int sortOrder = 0,
}) {
  return db.insert('invoice_items', {
    'invoice_id': invoiceId,
    'product_id': productId,
    'sort_order': sortOrder,
    'product_name': name,
    'product_name_norm': normalizeName(name),
    'kind': 'GOODS',
    'qty_thousandths': qtyThousandths,
    'orig_unit_price_minor': unitPriceMinor,
    'orig_currency_code': currency,
    'orig_rate_num': rateNum,
    'orig_rate_den': rateDen,
    'unit_price_minor': unitPriceMinor,
    'line_total_minor': lineTotalMinor ??
        (unitPriceMinor * qtyThousandths) ~/ 1000,
  });
}

Future<int> insertVoucherBatch(DatabaseExecutor db, {required int productId}) {
  return db.insert('voucher_batches', {
    'product_id': productId,
    'created_at': DateTime.now().millisecondsSinceEpoch,
    'code_count': 10,
  });
}

Future<int> insertVoucherCode(
  DatabaseExecutor db, {
  required int productId,
  required int batchId,
  required String codeHash,
}) {
  return db.insert('voucher_codes', {
    'product_id': productId,
    'batch_id': batchId,
    'code_cipher': Uint8List.fromList([1, 2, 3]),
    'code_hash': codeHash,
    'created_at': DateTime.now().millisecondsSinceEpoch,
  });
}

/// Damages the first page of [table] in the file at [path] UNDER the open
/// connection [db], which meets it at its next read of that table: the
/// header's change counter is raised as by another connection's write, so
/// SQLite drops the pages it still has in memory.
Future<void> damageTableUnder(Database db, String path, String table) async {
  final page = (await db.rawQuery(
    'SELECT rootpage FROM sqlite_master WHERE name = ?',
    [table],
  ))
      .single['rootpage']! as int;
  final size =
      (await db.rawQuery('PRAGMA page_size')).single.values.single! as int;
  final file = File(path);
  final bytes = file.readAsBytesSync();
  for (var i = 0; i < size; i++) {
    bytes[(page - 1) * size + i] = (i * 31 + 7) & 0xff;
  }
  final view = ByteData.sublistView(bytes);
  final counter = view.getUint32(24) + 1;
  view
    ..setUint32(24, counter)
    ..setUint32(92, counter);
  file.writeAsBytesSync(bytes, flush: true);
}

/// WHAT IS WRITTEN IN THE ACTIVITY LOG SINCE APP 2.0.4 AND WAS NOT BEFORE: the
/// everyday work. A test about a sensitive action asks "what does the log say
/// of it" and leaves these out ([sensitive]); that they are written at all is
/// test/data/activity_log_test.dart.
const Set<String> everydayActions = {
  'SALE',
  'SALE_DISCOUNT',
  'SALE_BELOW_COST',
  'INVOICE_DELETE',
  'PRICE_CHANGE',
  'COST_CHANGE',
  'PRODUCT_CREATE',
  'PRODUCT_EDIT',
  'PRODUCT_OFF',
  'PRODUCT_ON',
  'PRODUCT_DELETE',
  'CUSTOMER_CREATE',
  'CUSTOMER_EDIT',
  'CUSTOMER_OFF',
  'CUSTOMER_ON',
  'DEBT_PAYMENT',
  'DEBT_ADD',
  'EXPENSE_ADD',
  'STOCK_COUNT',
  'STOCKTAKE_OPEN',
  'PURCHASE_RECEIVE',
  'TRANSFER_SEND',
  'TRANSFER_RECEIVE',
  'TRANSFER_CANCEL',
  'SUPPLIER_PAYMENT',
  'SUPPLIER_SAVE',
  'SIGN_IN',
  'SIGN_OUT',
  'PIN_FAILED',
  'SETTING_CHANGE',
  'RATE_CHANGE',
  'CURRENCY_CHANGE',
};

/// The rows of `audit_log` in the order they were written, without the
/// [everydayActions].
Future<List<Map<String, Object?>>> sensitive(DatabaseExecutor db) async => [
      for (final row in await db.query('audit_log', orderBy: 'id'))
        if (!everydayActions.contains(row['action'])) row,
    ];

/// [sensitive] as the app reads them: newest first.
Future<List<AuditEntry>> sensitiveEntries(DatabaseExecutor db) async => [
      for (final entry in await AuditRepository(db).list())
        if (!everydayActions.contains(entry.action)) entry,
    ];

/// Takes lines out of the activity log — which nobody can in the app: with
/// the triggers paused, as only the sync and a restore work.
Future<void> emptyAuditLog(
  DatabaseExecutor db, {
  String? where,
  List<Object?>? whereArgs,
}) async {
  await db.update('local_state', {'paused': 1});
  await db.delete('audit_log', where: where, whereArgs: whereArgs);
  await db.update('local_state', {'paused': 0});
}
