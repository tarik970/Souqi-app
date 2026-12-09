import 'dart:convert';

import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/invoice_repository.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/currency.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// WHAT THE CUSTOMER TESTS OF 1.4.3 SHARE (accounts and renewals on every
/// device, twins and merges): the app's own sale and the app's own
/// repositories, on whichever device — and a few ways of reading a
/// database by what is the same on every device (the uuid).
final CurrencyContext custCtx = CurrencyContext.of(
  [
    Currency(
      code: 'SYP',
      nameAr: 'SYP',
      nameEn: 'SYP',
      decimalPlaces: 0,
      rate: RateFraction.one,
      rateUpdatedAt: DateTime.utc(2026),
    ),
  ],
  baseCode: 'SYP',
);

Future<Map<String, Object?>?> rowByUuid(
  DatabaseExecutor db,
  String table,
  Object? uuid,
) async {
  final rows = await db.query(table, where: 'uuid = ?', whereArgs: [uuid]);
  return rows.isEmpty ? null : rows.single;
}

Future<Object?> uuidOf(DatabaseExecutor db, String table, int id) async =>
    (await db.query(table, columns: ['uuid'], where: 'id = ?', whereArgs: [id]))
        .single['uuid'];

/// The id on [db] of the row that is [id] on [from].
Future<int> idOn(Database db, String table, Database from, int id) async =>
    (await rowByUuid(db, table, await uuidOf(from, table, id)))!['id']! as int;

Future<List<Map<String, Object?>>> auditNotes(
  DatabaseExecutor db,
  String action,
) async =>
    [
      for (final row in await db.query('audit_log',
          where: 'action = ?', whereArgs: [action], orderBy: 'id'))
        {
          ...row,
          'details': row['details'] == null
              ? const <String, Object?>{}
              : (jsonDecode(row['details']! as String) as Map)
                  .cast<String, Object?>(),
        },
    ];

/// The audit lines on the owner's review list of [db], by action.
Future<List<String>> reviewKinds(Database db) async {
  final keys = await SyncStore(db).readPrefix('rev:');
  final out = <String>[];
  for (final key in keys.keys) {
    final rows = await db.query('audit_log',
        columns: ['action'],
        where: 'id = ?',
        whereArgs: [int.parse(key.substring(4))]);
    if (rows.isNotEmpty) out.add(rows.single['action']! as String);
  }
  return out..sort();
}

/// What the customer [customerUuid] owes on [db].
Future<int> balanceOf(DatabaseExecutor db, Object? customerUuid) async {
  final rows = await db.rawQuery(
    'SELECT COALESCE(SUM(t.amount_base_minor * t.direction), 0) AS b '
    'FROM debt_transactions t JOIN customers c ON c.id = t.customer_id '
    'WHERE c.uuid = ?',
    [customerUuid],
  );
  return rows.single['b']! as int;
}

Future<int> newCustomer(
  Database db,
  String name, {
  String? phone,
}) =>
    CustomerRepository(db).insert(Customer(name: name, phone: phone));

Future<int> newAccount(
  Database db,
  int customerId, {
  String number = '0011-2233',
  int? renewalDays = 30,
  DateTime? lastRenewalAt,
  DateTime? nextDueAt,
}) =>
    CustomerRepository(db).insertAccount(CustomerAccount(
      customerId: customerId,
      accountNumber: number,
      provider: 'MTN',
      renewalDays: renewalDays,
      lastRenewalAt: lastRenewalAt,
      nextDueAt: nextDueAt,
    ));

/// A sale on [db] — the very transaction the sale button runs. With
/// [accountUuid] it is a renewal of that account (a SERVICE line); with
/// [paid] less than [price] the rest goes on the customer's account.
Future<Invoice> sellTo(
  Database db, {
  Object? customerUuid,
  Object? accountUuid,
  required DateTime at,
  int price = 35000,
  int? paid,
}) async {
  final customer = customerUuid == null
      ? null
      : await rowByUuid(db, 'customers', customerUuid);
  final account = accountUuid == null
      ? null
      : await rowByUuid(db, 'customer_accounts', accountUuid);
  final owner = account == null
      ? customer
      : (await db.query('customers',
              where: 'id = ?', whereArgs: [account['customer_id']]))
          .single;
  // The products are the shop's (made on the main device before the test
  // sells): a typed item would be made again on every device.
  final name = account == null ? 'Sugar' : 'ADSL 4 Mbps';
  final product = await db.query('products',
      columns: ['id'], where: 'name = ?', whereArgs: [name], limit: 1);
  final cart = const Cart().add(
    CartLine(
      productId: product.isEmpty ? null : product.single['id'] as int?,
      name: name,
      kind: account == null ? ProductKind.goods : ProductKind.service,
      unitPriceMinor: price,
      priceCurrencyCode: 'SYP',
      qtyThousandths: 1000,
      requiresAccount: account != null,
    ),
  );
  return InvoiceRepository(db).save(
    Invoice.fromCart(
      cart: cart,
      ctx: custCtx,
      createdAt: at.toUtc(),
      customerId: owner?['id'] as int?,
      customerName: owner?['name'] as String?,
      customerPhone: owner?['phone'] as String?,
      accountId: account?['id'] as int?,
      accountNumber: account?['account_number'] as String?,
      accountProvider: account?['provider'] as String?,
    ),
    payment: SalePayment(paidMinor: paid ?? price),
  );
}

String uuidHex(Object? uuid) => SyncSchema.uuidText(uuid);
