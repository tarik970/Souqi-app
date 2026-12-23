@Tags(['slow'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/activity_alerts.dart';
import 'package:souqi/data/repositories/activity_repository.dart';
import 'package:souqi/data/repositories/invoice_repository.dart';
import 'package:souqi/domain/models/activity.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/currency.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';


/// Times the activity log (app 2.0.4) with 500,000 LINES in a database file:
/// the first page, a page far down, every kind of filter with its worst case
/// — a filter that matches nothing, which has to walk past every line —, the
/// alerts of the home page, and A SALE on top of all of it.
///
///     SOUQI_PERF=1 flutter test test/data/activity_performance_test.dart
///
/// The assertions are loose (a lost index is what they catch); the printed
/// timings are the point.
void main() {
  if (Platform.environment['SOUQI_PERF'] != '1') {
    test('activity log timings', () {}, skip: 'set SOUQI_PERF=1 to run');
    return;
  }

  setUpAll(sqfliteFfiInit);

  const lines = 500000;
  const products = 400;
  const customers = 2000;

  late Directory directory;
  late AppDatabase appDb;
  late Database db;
  late ActivityRepository log;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('souqi-perf');
    appDb = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: '${directory.path}/souqi.db',
    );
    db = appDb.db;
    log = ActivityRepository(db);
    // (As the sync writes: 500,000 lines one by one would take minutes. The
    // stamps are what the triggers would have put there.)
    await db.update('local_state', {'paused': 1});
    await db.transaction((txn) async {
      await txn.execute('CREATE TEMP TABLE n(i INTEGER PRIMARY KEY)');
      await txn.execute('INSERT INTO n WITH RECURSIVE k(i) AS (SELECT 1 UNION '
          'ALL SELECT i + 1 FROM k WHERE i < $lines) SELECT i FROM k');
      await txn.execute(
        'INSERT INTO products (id, name, name_norm, kind, price_minor, '
        'currency_code, created_at, updated_at, uuid, device_id, row_version) '
        "SELECT i, 'Product ' || i, 'product ' || i, 'GOODS', 1000, 'SYP', 1, "
        "1, randomblob(16), '0', 1 FROM n WHERE i <= $products",
      );
      await txn.execute(
        'INSERT INTO customers (id, name, name_norm, created_at, updated_at, '
        "uuid, device_id, row_version) SELECT i, 'Customer ' || i, "
        "'customer ' || i, 1, 1, randomblob(16), '0', 1 "
        'FROM n WHERE i <= $customers',
      );
      // Seven sales in ten; the rest is everything else, in turn.
      await txn.execute(
        'INSERT INTO audit_log (created_at, action, entity_type, entity_id, '
        'details, product_id, product_name, customer_id, amount_minor, '
        'search, uuid, device_id, row_version, updated_at) SELECT '
        "1700000000000 + i * 60000, CASE i % 10 WHEN 0 THEN 'INVOICE_VOID' "
        "WHEN 1 THEN 'PRICE_CHANGE' WHEN 2 THEN 'DEBT_PAYMENT' "
        "ELSE 'SALE' END, 'invoice', i, "
        "'{\"invoice_no\":' || i || ',\"amount\":' || (i % 100000) || "
        "',\"customer\":\"Customer ' || (i % $customers + 1) || '\"}', "
        'CASE i % 10 WHEN 1 THEN i % $products + 1 END, NULL, '
        'CASE WHEN i % 4 = 0 THEN i % $customers + 1 END, i % 100000, '
        "'#' || i || ' customer ' || (i % $customers + 1) || ' ', "
        "randomblob(16), CAST(i % 3 AS TEXT), 1, 1 FROM n",
      );
      await txn.execute('DROP TABLE n');
    });
    await db.update('local_state', {'paused': 0});
    await db.execute('ANALYZE');
  });
  tearDownAll(() async {
    await appDb.close();
    await directory.delete(recursive: true);
  });

  Future<int> timed(String what, Future<Object?> Function() run,
      {required int atMost}) async {
    final watch = Stopwatch()..start();
    final result = await run();
    final took = watch.elapsedMilliseconds;
    // ignore: avoid_print
    print('${what.padRight(58)} $took ms ($result)');
    expect(took, lessThan(atMost), reason: what);
    return took;
  }

  Future<int> count(ActivityFilter filter,
          {ActivityReach reach = (userId: null, deviceNo: null)}) async =>
      (await log.page(filter, reach: reach)).entries.length;

  test('half a million lines: every page and every filter', () async {
    await timed('the first page', () => count(ActivityFilter.none), atMost: 300);
    await timed('a page 400,000 lines down', () async {
      final page = await log.page(ActivityFilter.none,
          after: (at: 1700000000000 + 100000 * 60000, id: 100000));
      return page.entries.length;
    }, atMost: 300);
    for (final (what, filter) in [
      ('a type', const ActivityFilter(kind: ActivityKind.voids)),
      ('a type that never happened',
          const ActivityFilter(kind: ActivityKind.backups)),
      ('an amount range',
          const ActivityFilter(minAmount: 5000, maxAmount: 5010)),
      ('an amount nothing has', const ActivityFilter(minAmount: 100000000)),
      ('one device', const ActivityFilter(deviceNo: 2)),
      ('a device that does not exist', const ActivityFilter(deviceNo: 9)),
      ('one customer', const ActivityFilter(customerId: 9)),
      ('one product', const ActivityFilter(productId: 12)),
      ('a month', ActivityFilter(
          from: DateTime.utc(2024, 2), to: DateTime.utc(2024, 3))),
      ('the number of a document', const ActivityFilter(text: '#250000')),
    ]) {
      await timed(what, () => count(filter), atMost: 4000);
    }
    await timed('a customer by name', () => count(
        const ActivityFilter(text: 'customer 77')), atMost: 4000);
    await timed('words nothing has (every line is read)',
        () => count(const ActivityFilter(text: 'zebra crossing')),
        atMost: 15000);
    await timed('a scope of one user who did nothing',
        () => count(ActivityFilter.none, reach: (userId: 5, deviceNo: null)),
        atMost: 4000);
    await timed('the alerts of the home page', () async {
      final alerts = await ActivityAlerts(db).unseen(
        now: DateTime.fromMillisecondsSinceEpoch(
          1700000000000 + lines * 60000,
        ),
      );
      return alerts.length;
    }, atMost: 3000);
  });

  test('A SALE with half a million lines of log behind it, and one while the '
      'log is being searched: neither waits', () async {
    final ctx = CurrencyContext.of(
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
    final invoices = InvoiceRepository(db);
    Future<int> sell() async {
      var cart = const Cart();
      for (var i = 1; i <= 5; i++) {
        cart = cart.add(CartLine(
          productId: i,
          name: 'Product $i',
          unitPriceMinor: 1000,
          priceCurrencyCode: 'SYP',
          qtyThousandths: 1000,
        ));
      }
      final watch = Stopwatch()..start();
      await invoices.save(
          Invoice.fromCart(cart: cart, ctx: ctx, createdAt: DateTime.now()));
      return watch.elapsedMicroseconds;
    }

    int median(List<int> all) => (all..sort())[all.length ~/ 2];
    final with_ = [for (var i = 0; i < 40; i++) await sell()];
    expect(
      (await db.query('audit_log',
              where: 'action = ?',
              whereArgs: [AuditAction.sale.db],
              orderBy: 'id DESC',
              limit: 1))
          .single['amount_minor'],
      5000,
    );
    // The same sales without the log: its trigger swallows the line.
    await db.execute('CREATE TRIGGER t_no_log BEFORE INSERT ON audit_log '
        'BEGIN SELECT RAISE(IGNORE); END');
    final without = [for (var i = 0; i < 40; i++) await sell()];
    await db.execute('DROP TRIGGER t_no_log');
    // While somebody searches the whole log for words nothing has.
    var searching = true;
    final search = log
        .page(const ActivityFilter(text: 'zebra crossing'))
        .whenComplete(() => searching = false);
    final during = <int>[];
    while (searching && during.length < 200) {
      during.add(await sell());
    }
    await search;
    // ignore: avoid_print
    print('a sale of 5 lines: ${median(with_) / 1000} ms with the log, '
        '${median(without) / 1000} ms without; while the log is searched '
        '${median(during) / 1000} ms, at most ${during.last / 1000} ms '
        '(${during.length} sales)');
    expect(median(with_), lessThan(median(without) + 15000));
    expect(during.last, lessThan(700000));
  });
}
