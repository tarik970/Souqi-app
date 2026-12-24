@Tags(['slow'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/order_repository.dart';
import 'package:souqi/data/repositories/purchase_repository.dart';
import 'package:souqi/data/repositories/purchase_switch.dart';
import 'package:souqi/data/repositories/stock_ledger.dart';
import 'package:souqi/data/repositories/stock_reports.dart';
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/data/repositories/supplier_repository.dart';
import 'package:souqi/domain/models/purchase.dart';
import 'package:souqi/domain/models/supplier.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';
import 'stock_rows.dart';

/// Times "What to order", "Expires soon" and the reports (app 2.0.6) in a
/// shop of 5,000 counted products, 10,000 lines bought on 100 deliveries and
/// 40,000 sales of 60 days. On a real file, and gated like the others:
///
///     pwsh tool/run_slow_suite.ps1 -Part timing
///
/// The limits are loose (a lost index is what they catch); the printed
/// timings are the point.
void main() {
  if (Platform.environment['SOUQI_PERF'] != '1') {
    test('stock report timings', () {}, skip: 'set SOUQI_PERF=1 to run');
    return;
  }

  setUpAll(sqfliteFfiInit);

  const products = 5000;
  const sales = 40000;
  late Directory directory;
  late AppDatabase appDb;
  late int first;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('souqi-perf');
    appDb = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: '${directory.path}/souqi.db',
    );
    final db = appDb.db;
    final watch = Stopwatch()..start();
    void lap(String what) {
      // ignore: avoid_print
      print('setup, $what: ${watch.elapsedMilliseconds} ms');
      watch.reset();
    }

    final now = DateTime.now();
    DateTime ago(int days) => now.subtract(Duration(days: days));
    final unit = await insertUnit(db);
    first = await db.transaction((txn) async {
      var id = 0;
      for (var i = 0; i < products; i++) {
        id = await insertProduct(txn, name: 'Product $i', unitId: unit);
      }
      return id - products + 1;
    });
    await StockRepository(db).switchOn();
    await PurchaseSwitch(db).on();
    await db.update('settings', {'value': '1000'},
        where: "key IN ('inventory_since', 'purchases_since')");
    final place = (await StockRepository(db).here())!.id;
    await db.transaction((txn) async {
      final ledger = (await StockLedger.open(txn))!;
      for (var i = 0; i < products; i++) {
        await ledger.count(
          productId: first + i,
          locationId: place,
          countedThousandths: 100000,
          at: ago(90),
        );
      }
    });
    lap('$products counts');
    final supplier = await SupplierRepository(db)
        .save(const Supplier(name: 'Ahmad', deliveryDays: 3));
    final purchases = PurchaseRepository(db);
    for (var n = 0; n < 100; n++) {
      await purchases.receive(PurchaseDraft(
        supplierId: supplier,
        currencyCode: 'SYP',
        purchasedAt: ago(80 - n * 75 ~/ 100),
        lines: [
          for (var i = 0; i < 50; i++)
            PurchaseLine(
              productId: first + (n * 50 + i) % products,
              name: 'Product',
              qtyThousandths: 10000,
              priceMinor: 700 + n,
              expiresAt: now.add(Duration(days: 5 + n)),
            ),
        ],
      ));
    }
    lap('100 deliveries');
    await db.transaction((txn) async {
      for (var i = 0; i < sales; i++) {
        await insertMovement(
          txn,
          productId: first + (i * 7) % products,
          locationId: place,
          type: 'SALE',
          qty: -1000,
          at: ago(60).millisecondsSinceEpoch +
              i * (60 * Duration.millisecondsPerDay ~/ sales),
        );
      }
    });
    lap('$sales sales');
  });

  tearDownAll(() async {
    await appDb.close();
    await directory.delete(recursive: true);
  });

  Future<T> timed<T>(String what, int limitMs, Future<T> Function() run) async {
    final watch = Stopwatch()..start();
    final result = await run();
    // ignore: avoid_print
    print('$what: ${watch.elapsedMilliseconds} ms');
    expect(watch.elapsedMilliseconds, lessThan(limitMs), reason: what);
    return result;
  }

  test('what to order and the reports of 5,000 products', () async {
    final reports = StockReports(appDb.db);
    final orders = OrderRepository(appDb.db);
    final all = await timed(
        'what to order', 5000, () => orders.suggestions(coverDays: 30));
    expect(all, isNotEmpty);
    await timed('days out of stock', 8000,
        () => orders.daysOut([for (var i = 0; i < products; i++) first + i]));
    final soon = await timed('expires soon', 5000, reports.expiring);
    expect(soon, isNotEmpty);
    await timed('slow movers', 5000, () => reports.slow(days: 30));
    final past = await timed(
        'stock on a past date',
        15000,
        () => reports
            .onDay(DateTime.now().subtract(const Duration(days: 30))));
    expect(past.lines, hasLength(products));
    expect(past.unknownCost, 0);
    await timed('price history', 1000, () => reports.priceHistory(first));
    await timed('owed by age', 2000, reports.owedByAge);
  });
}
