import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/format/series_number.dart';
import 'package:souqi/data/repositories/daily_summary_repository.dart';
import 'package:souqi/data/repositories/debt_report_repository.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/device_scope.dart';
import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/data/repositories/profit_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/stats_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_report_repository.dart';
import 'package:souqi/domain/models/daily_summary.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/profit.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/features/daily_summary/daily_summary_output.dart';
import 'package:souqi/features/debts/report/daily_job.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'device_reports_kit.dart';
import 'profit_test_kit.dart';

/// REPORTS ACROSS DEVICES (app 1.4.1): the main device's reports cover the
/// work of every device, and each can be narrowed to one. The day these
/// tests read is written out, figure by figure, on [ThreeDeviceShop].
///
/// The rule every group checks twice: one device's figure is exactly its
/// column of that table, and the three devices add up to the shop's — no
/// record is counted for two devices, none for nobody.
void main() {
  setUpAll(sqfliteFfiInit);

  late ThreeDeviceShop world;
  late Database db;

  setUp(() async {
    world = await ThreeDeviceShop.seed();
    db = world.db;
  });
  tearDown(() => world.close());

  const main = ThreeDeviceShop.main;
  const b = ThreeDeviceShop.b;
  const c = ThreeDeviceShop.c;
  const devices = ThreeDeviceShop.devices;
  final day = ThreeDeviceShop.day;
  final nextDay = ThreeDeviceShop.nextDay;
  final dayBefore = ThreeDeviceShop.dayBefore;

  /// [figure] for the whole shop, then for the main device, B and C.
  Future<List<T>> across<T>(Future<T> Function(int? deviceNo) figure) async => [
        await figure(null),
        for (final device in devices) await figure(device),
      ];

  void expectAddsUp(List<int> figures, {required List<int> parts}) {
    expect(figures.sublist(1), parts, reason: 'each device its own column');
    expect(
      figures.first,
      parts.fold<int>(0, (sum, part) => sum + part),
      reason: 'the shop is the sum of its devices',
    );
  }

  group('what tells a device', () {
    test('the real code stamps every record with where it was made',
        () async {
      expect(deviceNumberOf(world.mainCash.invoiceNo), main);
      expect(deviceNumberOf(world.bCash.invoiceNo), b);
      expect(deviceNumberOf(world.cCredit.invoiceNo), c);
      expect(seriesNumberOf(world.bDayBefore.invoiceNo), 1);
      expect(deviceNumberOf(world.bReturn.returnNo), b);

      final shifts = await db.query('shifts', orderBy: 'id');
      expect(
        [for (final row in shifts) row['opened_device_id']],
        ['0', '1', '2'],
      );
      // Every sale went into the shift of ITS device.
      final byShift = await db.rawQuery(
        'SELECT i.invoice_no / $deviceNumberSpan AS device, '
        's.opened_device_id AS shift_device FROM invoices i '
        'JOIN shifts s ON s.id = i.shift_id',
      );
      expect(byShift, hasLength(7));
      for (final row in byShift) {
        expect('${row['device']}', row['shift_device']);
      }

      // The ledger: the document number says the device, and so does the
      // stamp — while nothing has touched the row since.
      final ledger = await db.rawQuery(
        'SELECT t.type, t.device_id, '
        '(${DeviceScope.ledgerOriginSql('t')}) AS origin '
        'FROM debt_transactions t ORDER BY t.id',
      );
      expect(
        [for (final row in ledger) '${row['type']} ${row['origin']}'],
        [
          'MANUAL_DEBT 0', // Salma
          'MANUAL_DEBT 2', // Rami
          'DEBT 0', // the tea
          'PAYMENT 1',
          'DEBT 2', // the sugar
        ],
      );
      for (final row in ledger) {
        expect(row['device_id'], '${row['origin']}');
      }
    });

    test(
        'a ledger entry and a sold card stay their device\'s whatever the '
        'main device does to the row later', () async {
      // The main device deletes the two invoices (an archive, a clean-up):
      // the links on the ledger entry and on the card code are cleared…
      await db.delete(
        'invoices',
        where: 'id IN (?, ?)',
        whereArgs: [world.cCredit.id, world.bCard.id],
      );
      final entry = (await db.query(
        'debt_transactions',
        where: 'invoice_no = ?',
        whereArgs: [world.cCredit.invoiceNo],
      ))
          .single;
      expect(entry['invoice_id'], isNull);
      // …and it writes something on the sold code: the STAMP now names the
      // main device, the number of the invoice that sold it does not move.
      await db.update(
        'voucher_codes',
        {'sold_customer_name': 'Ahmad'},
        where: "status = 'SOLD'",
      );
      final code =
          (await db.query('voucher_codes', where: "status = 'SOLD'")).single;
      expect(code['invoice_id'], isNull);
      expect(code['device_id'], '0', reason: 'the last writer');
      expect(deviceNumberOf(code['sold_invoice_no']! as int), b);

      final debts = DebtRepository(db);
      final stats = await debts.stats(
        from: day,
        to: nextDay,
        now: nextDay,
        deviceNo: c,
      );
      expect(stats.newDebtBaseMinor, 7000);
      expect(await debts.customersWithEntriesFrom(c), {world.shop.ahmad, world.rami});

      final cards = StatsRepository(db);
      expect(
        (await cards.cardSales(from: dayBefore, to: day, deviceNo: b))
            .single
            .count,
        1,
      );
      expect(
        await cards.cardSales(from: dayBefore, to: day, deviceNo: main),
        isEmpty,
      );
    });

    test('the device filter leaves the date index in charge', () async {
      // One device's day must cost what the shop's day costs: a range read
      // of the date index — never a walk over every invoice the device
      // ever made (the index of the number).
      Future<String> plan(String sql, List<Object?> args) async => [
            for (final row in await db.rawQuery('EXPLAIN QUERY PLAN $sql', args))
              row['detail'],
          ].join(' | ');

      final range = [
        day.toUtc().millisecondsSinceEpoch,
        nextDay.toUtc().millisecondsSinceEpoch,
      ];
      final invoices = await plan(
        'SELECT COUNT(*), SUM(i.total_base_minor) FROM invoices i '
        'WHERE i.created_at >= ? AND i.created_at < ?'
        '${DeviceScope.number('i.invoice_no', b)}',
        range,
      );
      expect(invoices, contains('idx_invoices_created'));
      final returns = await plan(
        'SELECT COUNT(*), SUM(r.refund_base_minor) FROM invoice_returns r '
        'WHERE r.created_at >= ? AND r.created_at < ?'
        '${DeviceScope.number('r.return_no', b)}',
        range,
      );
      expect(returns, contains('idx_returns_created'));
      final ledger = await plan(DebtRepository.periodQueryFor(b), range);
      expect(ledger, contains('idx_debt_created'));
      // The whole shop: the queries are the ones they always were.
      expect(DebtRepository.periodQueryFor(null), DebtRepository.periodQuery);
      expect(DeviceScope.number('i.invoice_no', null), isEmpty);
    });
  });

  group('sales statistics', () {
    late StatsRepository stats;
    setUp(() => stats = StatsRepository(db));

    Future<PeriodStats> summary(int? deviceNo, {DateTime? from, DateTime? to}) =>
        stats.summary(
          from: from ?? day,
          to: to ?? nextDay,
          baseDecimals: 0,
          deviceNo: deviceNo,
        );

    test('the day, device by device', () async {
      final all = await across(summary);
      expectAddsUp(
        [for (final s in all) s.invoiceCount],
        parts: [2, 2, 2],
      );
      expectAddsUp(
        [for (final s in all) s.totalBaseMinor],
        parts: [19000, 24000, 11000],
      );
      expectAddsUp([for (final s in all) s.returnCount], parts: [0, 1, 0]);
      expectAddsUp(
        [for (final s in all) s.returnsBaseMinor],
        parts: [0, 8000, 0],
      );
      expectAddsUp(
        [for (final s in all) s.netBaseMinor],
        parts: [19000, 16000, 11000],
      );
      expect(all.first.totalBaseMinor, 54000);
      for (final s in all) {
        expect(s.includesArchived, isFalse);
        expect(s.archivedLeftOut, isFalse);
      }
    });

    test('a period only one device worked in', () async {
      final all = await across(
        (deviceNo) => summary(deviceNo, from: dayBefore, to: day),
      );
      expectAddsUp(
        [for (final s in all) s.totalBaseMinor],
        parts: [0, 13000, 0],
      );
      expectAddsUp([for (final s in all) s.invoiceCount], parts: [0, 2, 0]);
    });

    test('by currency, top products, top customers', () async {
      final currency = await across(
        (deviceNo) => stats.byCurrency(from: day, to: nextDay, deviceNo: deviceNo),
      );
      expectAddsUp(
        [for (final rows in currency) rows.isEmpty ? 0 : rows.single.totalMinor],
        parts: [19000, 24000, 11000],
      );

      Future<Map<String, int>> products(int? deviceNo) async => {
            for (final row in await stats.topProducts(
              from: day,
              to: nextDay,
              baseDecimals: 0,
              deviceNo: deviceNo,
            ))
              row.name: row.amountBaseMinor,
          };
      // Net of what came back — on the device that took it back.
      expect(await products(null), {'Sugar': 40000, 'Tea': 6000});
      expect(await products(main), {'Sugar': 16000, 'Tea': 3000});
      expect(await products(b), {'Sugar': 16000});
      expect(await products(c), {'Sugar': 8000, 'Tea': 3000});

      final customers = await across(
        (deviceNo) =>
            stats.topCustomers(from: day, to: nextDay, deviceNo: deviceNo),
      );
      expectAddsUp(
        [
          for (final rows in customers)
            rows.isEmpty ? 0 : rows.single.totalBaseMinor,
        ],
        parts: [3000, 0, 8000],
      );
      expect(customers.first.single.invoiceCount, 2);
    });

    test('cards are counted for the device that sold them', () async {
      final cards = await across(
        (deviceNo) =>
            stats.cardSales(from: dayBefore, to: day, deviceNo: deviceNo),
      );
      expectAddsUp(
        [for (final rows in cards) rows.isEmpty ? 0 : rows.single.count],
        parts: [0, 1, 0],
      );
      expectAddsUp(
        [
          for (final rows in cards)
            rows.isEmpty ? 0 : rows.single.revenueBaseMinor,
        ],
        parts: [0, 5000, 0],
      );
    });

    test('archived days are the shop\'s, and left out of one device\'s',
        () async {
      await ProfitScenario.archiveSeptember(world.shop);
      final september = DateTime(2026, 9);
      final october = DateTime(2026, 10);
      final shop = await summary(null, from: september, to: october);
      expect(shop.includesArchived, isTrue);
      expect(shop.archivedLeftOut, isFalse);
      expect(shop.totalBaseMinor, 100000);
      expect(shop.returnsBaseMinor, 5000);
      for (final device in devices) {
        final one = await summary(device, from: september, to: october);
        expect(one.includesArchived, isFalse);
        expect(one.archivedLeftOut, isTrue);
        expect(one.totalBaseMinor, 0);
        expect(one.invoiceCount, 0);
        expect(one.returnsBaseMinor, 0);
      }
      // A period without archived days says nothing of the kind.
      expect((await summary(b)).archivedLeftOut, isFalse);
    });
  });

  group('profit', () {
    late ProfitRepository profit;
    setUp(() => profit = ProfitRepository(db));

    test('the day, device by device', () async {
      final all = await across(
        (deviceNo) => profit.summary(from: day, to: nextDay, deviceNo: deviceNo),
      );
      expectAddsUp(
        [for (final f in all) f.netSalesBaseMinor],
        parts: [19000, 16000, 11000],
      );
      expectAddsUp(
        [for (final f in all) f.coveredNetBaseMinor],
        parts: [19000, 16000, 11000],
      );
      expectAddsUp(
        [for (final f in all) f.cogsBaseMinor],
        parts: [14500, 12000, 8500],
      );
      expectAddsUp(
        [for (final f in all) f.grossProfitBaseMinor],
        parts: [4500, 4000, 2500],
      );
    });

    test('the series, the tables and "sold below cost"', () async {
      final periods = [
        (from: dayBefore, to: day),
        (from: day, to: nextDay),
      ];
      final series = await across(
        (deviceNo) => profit.series(periods, deviceNo: deviceNo),
      );
      // The day before: B's sugar (8,000 − 6,000); its card has no cost.
      expectAddsUp(
        [for (final s in series) s[0].grossProfitBaseMinor],
        parts: [0, 2000, 0],
      );
      expectAddsUp(
        [for (final s in series) s[1].grossProfitBaseMinor],
        parts: [4500, 4000, 2500],
      );

      Future<Map<String, int>> products(int? deviceNo) async => {
            for (final row in await profit.byProduct(
              from: day,
              to: nextDay,
              deviceNo: deviceNo,
            ))
              row.name: row.figures.grossProfitBaseMinor,
          };
      expect(await products(null), {'Sugar': 10000, 'Tea': 1000});
      expect(await products(main), {'Sugar': 4000, 'Tea': 500});
      expect(await products(b), {'Sugar': 4000});
      expect(await products(c), {'Sugar': 2000, 'Tea': 500});

      final kinds = await across(
        (deviceNo) => profit.byKind(from: day, to: nextDay, deviceNo: deviceNo),
      );
      expectAddsUp(
        [for (final rows in kinds) rows.single.figures.netSalesBaseMinor],
        parts: [19000, 16000, 11000],
      );

      final customers = await across(
        (deviceNo) =>
            profit.byCustomer(from: day, to: nextDay, deviceNo: deviceNo),
      );
      expectAddsUp(
        [
          for (final rows in customers)
            rows.isEmpty ? 0 : rows.single.figures.grossProfitBaseMinor,
        ],
        parts: [500, 0, 2000],
      );

      // C sells a tea under its cost: only C's list has it.
      late final int lossInvoice;
      await world.stage.as(c, () async {
        lossInvoice = (await world.shop.sell(
          [world.shop.tea(price: 2000)],
          at: ThreeDeviceShop.at(18),
        ))
            .id!;
      });
      final below = await across(
        (deviceNo) =>
            profit.belowCost(from: day, to: nextDay, deviceNo: deviceNo),
      );
      expect([for (final rows in below) rows.length], [1, 0, 0, 1]);
      expect(below.last.single.invoiceId, lossInvoice);
      expect(below.last.single.lossBaseMinor, 500);
    });

    test('archived days are left out of one device\'s profit', () async {
      await ProfitScenario.archiveSeptember(world.shop);
      final september = DateTime(2026, 9);
      final october = DateTime(2026, 10);
      final shop = await profit.summary(from: september, to: october);
      expect(shop.includesArchived, isTrue);
      expect(shop.archivedLeftOut, isFalse);
      expect(shop.grossProfitBaseMinor, 28000);
      final one =
          await profit.summary(from: september, to: october, deviceNo: main);
      expect(one, ProfitFigures.zero);
      expect(one.includesArchived, isFalse);
      expect(one.archivedLeftOut, isTrue);
    });
  });

  group('expenses', () {
    test('totals, categories and the list, device by device', () async {
      final expenses = ExpenseRepository(db);
      final totals = await across(
        (deviceNo) =>
            expenses.totals(from: day, to: nextDay, deviceNo: deviceNo),
      );
      expectAddsUp(
        [for (final t in totals) t.totalBaseMinor],
        parts: [1000, 500, 0],
      );
      expectAddsUp(
        [for (final t in totals) t.drawerBaseMinor],
        parts: [1000, 0, 0],
      );
      expectAddsUp([for (final t in totals) t.count], parts: [1, 1, 0]);

      final categories = await across(
        (deviceNo) =>
            expenses.byCategory(from: day, to: nextDay, deviceNo: deviceNo),
      );
      expectAddsUp(
        [
          for (final rows in categories)
            rows.isEmpty ? 0 : rows.single.totalBaseMinor,
        ],
        parts: [1000, 500, 0],
      );

      final lists = await across(
        (deviceNo) => expenses.list(from: day, to: nextDay, deviceNo: deviceNo),
      );
      expect([for (final rows in lists) rows.length], [2, 1, 1, 0]);
    });
  });

  group('the daily summary', () {
    Future<DailySummary> summaryOf(int? deviceNo) =>
        DailySummaryRepository(db).forDay(
          day,
          withProfit: true,
          withShifts: true,
          deviceNo: deviceNo,
        );

    test('every figure, device by device', () async {
      final all = await across(summaryOf);
      expect([for (final s in all) s.deviceNo], [null, main, b, c]);
      expectAddsUp([for (final s in all) s.invoiceCount], parts: [2, 2, 2]);
      expectAddsUp(
        [for (final s in all) s.salesBaseMinor],
        parts: [19000, 24000, 11000],
      );
      expectAddsUp([for (final s in all) s.returnCount], parts: [0, 1, 0]);
      expectAddsUp(
        [for (final s in all) s.returnsBaseMinor],
        parts: [0, 8000, 0],
      );
      expectAddsUp(
        [for (final s in all) s.netSalesBaseMinor],
        parts: [19000, 16000, 11000],
      );
      expectAddsUp(
        [for (final s in all) s.profit!.grossProfitBaseMinor],
        parts: [4500, 4000, 2500],
      );
      expectAddsUp([for (final s in all) s.expenseCount], parts: [1, 1, 0]);
      expectAddsUp(
        [for (final s in all) s.expensesBaseMinor],
        parts: [1000, 500, 0],
      );
      expectAddsUp(
        [for (final s in all) s.cashSalesBaseMinor],
        parts: [16000, 24000, 4000],
      );
      expectAddsUp(
        [for (final s in all) s.cashRefundsBaseMinor],
        parts: [0, 8000, 0],
      );
      expectAddsUp(
        [for (final s in all) s.cashExpensesBaseMinor],
        parts: [1000, 0, 0],
      );
      expectAddsUp(
        [for (final s in all) s.cashPaymentsBaseMinor],
        parts: [0, 2000, 0],
      );
      expectAddsUp(
        [for (final s in all) s.expectedCashBaseMinor],
        parts: [15000, 18000, 4000],
      );
      expectAddsUp(
        [for (final s in all) s.newDebtBaseMinor],
        parts: [3000, 0, 7000],
      );
      expectAddsUp(
        [for (final s in all) s.collectedBaseMinor],
        parts: [0, 2000, 0],
      );
      // The shifts of the day and what each drawer was over or short.
      expect([for (final s in all) s.shifts.length], [3, 1, 1, 1]);
      expectAddsUp(
        [for (final s in all) s.shiftsDifferenceBaseMinor ?? 0],
        parts: [0, -500, 200],
      );
      for (final device in devices) {
        expect(
          all[device + 1].shifts.single.openedDeviceId,
          '$device',
        );
      }
      // The best sellers are the device's own.
      expect(
        [for (final product in all[2].topProducts) product.name],
        ['Sugar'],
      );
    });

    test('a sale of yesterday voided today comes off the drawer of its device',
        () async {
      // The main device voids B's sale of the day before: the money leaves
      // B's figures — a void counts with the invoice it voids.
      await world.shop.corrections.voidInvoice(
        world.bDayBefore.id!,
        reason: 'returned to the supplier',
        now: ThreeDeviceShop.at(18),
      );
      final all = await across(summaryOf);
      expectAddsUp(
        [for (final s in all) s.cashRefundsBaseMinor],
        parts: [0, 16000, 0],
      );
    });

    test('without a device it is the whole shop', () async {
      final whole = await DailySummaryRepository(db)
          .forDay(day, withProfit: true, withShifts: true);
      expect(whole.deviceNo, isNull);
      expect(whole.invoiceCount, 6);
      expect(whole.salesBaseMinor, 54000);
      expect(whole.expectedCashBaseMinor, 37000);
      expect(whole.shifts, hasLength(3));
    });

    group('what the daily job sends', () {
      late Directory staging;
      setUp(() async {
        staging = await Directory.systemTemp.createTemp('souqi-device-job');
      });
      tearDown(() => staging.delete(recursive: true));

      /// The job's own output, run on this database as it is.
      Future<DailySummary> jobSummary() async {
        final output = DailySummaryOutput(day: day, withProfit: true);
        final files = await output.build(
          DailyJobContext(
            db: db,
            now: ThreeDeviceShop.at(21, 30),
            stagingDir: staging,
          ),
        );
        expect(files, isEmpty);
        return output.data!;
      }

      Future<void> become(DeviceRole role, {int deviceNo = 0}) => db.update(
            'local_state',
            {
              'role': role.db,
              'shop_id': Uint8List.fromList(List<int>.filled(16, 9)),
              'device_no': deviceNo,
            },
            where: 'id = 1',
          );

      void expectWholeShop(DailySummary summary) {
        expect(summary.deviceNo, isNull);
        expect(summary.invoiceCount, 6);
        expect(summary.salesBaseMinor, 54000);
        expect(summary.netSalesBaseMinor, 46000);
        expect(summary.expectedCashBaseMinor, 37000);
        expect(summary.newDebtBaseMinor, 10000);
        expect(summary.collectedBaseMinor, 2000);
        expect(summary.profit!.grossProfitBaseMinor, 11000);
      }

      test('on the MAIN DEVICE: the day of every device', () async {
        await become(DeviceRole.hub);
        expectWholeShop(await jobSummary());
      });

      test('on a device on its own: everything, as before', () async {
        expectWholeShop(await jobSummary());
      });

      test('on a CLIENT: its own day — what its summary screen shows',
          () async {
        await become(DeviceRole.client, deviceNo: b);
        final own = await jobSummary();
        expect(own.deviceNo, b);
        expect(own.invoiceCount, 2);
        expect(own.netSalesBaseMinor, 16000);
        expect(own.expectedCashBaseMinor, 18000);
        expect(own.profit!.grossProfitBaseMinor, 4000);
      });
    });
  });

  group('the debt ledger', () {
    late DebtRepository debts;
    setUp(() => debts = DebtRepository(db));

    test('what happened in the period is the device\'s; what is owed is the '
        'shop\'s', () async {
      final all = await across(
        (deviceNo) => debts.stats(
          from: day,
          to: nextDay,
          now: nextDay,
          deviceNo: deviceNo,
        ),
      );
      expectAddsUp(
        [for (final s in all) s.newDebtBaseMinor],
        parts: [3000, 0, 7000],
      );
      expectAddsUp(
        [for (final s in all) s.collectedBaseMinor],
        parts: [0, 2000, 0],
      );
      // A balance is never split by device: Ahmad 8,000, Salma 4,000,
      // Rami 1,500 — whoever is asked.
      for (final stats in all) {
        expect(stats.outstandingBaseMinor, 13500);
        expect(stats.owedAtStartBaseMinor, 5500);
        expect(stats.topDebtors.first.balanceBaseMinor, 8000);
      }
    });

    test('the customers a device has entries of', () async {
      final ahmad = world.shop.ahmad;
      expect(await debts.customersWithEntriesFrom(main), {ahmad, world.salma});
      expect(await debts.customersWithEntriesFrom(b), {ahmad});
      expect(await debts.customersWithEntriesFrom(c), {ahmad, world.rami});
      expect(await debts.customersWithEntriesFrom(7), isEmpty);
      // The list itself always tells the real balance.
      final snapshot = await debts.debtors(now: nextDay);
      expect(
        {for (final d in snapshot.debtors) d.name: d.balanceBaseMinor},
        {'Ahmad': 8000, 'Salma': 4000, 'Rami': 1500},
      );
    });

    test('a reversed payment counts for nobody', () async {
      final payment = (await db.query(
        'debt_transactions',
        where: "type = 'PAYMENT'",
      ))
          .single;
      // The main device takes B's payment back.
      await debts.reverse(payment['id']! as int, reason: 'wrong customer');
      final all = await across(
        (deviceNo) => debts.stats(
          from: day,
          to: nextDay,
          now: nextDay,
          deviceNo: deviceNo,
        ),
      );
      expect([for (final s in all) s.collectedBaseMinor], [0, 0, 0, 0]);
    });

    test('the daily debt report: the job\'s covers every device', () async {
      final reports = DebtReportRepository(db);
      final now = ThreeDeviceShop.at(22);
      final shop = await reports.build(now: now);
      expect(shop.summary.newDebtTodayBaseMinor, 10000);
      expect(shop.summary.collectedTodayBaseMinor, 2000);
      expect(shop.movements, hasLength(3));
      expect(shop.debtors.map((d) => d.name), ['Ahmad', 'Salma', 'Rami']);
      expect(shop.balances, hasLength(3));
      expect(shop.summary.totalOutstandingBaseMinor, 13500);

      final ofB = await reports.build(now: now, deviceNo: b);
      expect(ofB.summary.newDebtTodayBaseMinor, 0);
      expect(ofB.summary.collectedTodayBaseMinor, 2000);
      expect(
        ofB.movements.map((m) => m.entry.type),
        [DebtEntryType.payment],
      );
      // B's customers — with what they really owe.
      expect(ofB.debtors.map((d) => d.name), ['Ahmad']);
      expect(ofB.debtors.single.balanceBaseMinor, 8000);
      expect(ofB.balances.map((r) => r.name), ['Ahmad']);
      expect(ofB.summary.totalOutstandingBaseMinor, 13500);

      final ofC = await reports.build(now: now, deviceNo: c);
      expect(ofC.summary.newDebtTodayBaseMinor, 7000);
      expect(ofC.movements, hasLength(1));
      expect(ofC.debtors.map((d) => d.name), ['Ahmad', 'Rami']);
    });
  });

  group('per user', () {
    test('sales, returns, voids and over/short of one device', () async {
      final reports = UserReportRepository(db);
      final all = await across(
        (deviceNo) => reports.report(
          from: day,
          to: nextDay,
          baseDecimals: 0,
          withShifts: true,
          deviceNo: deviceNo,
        ),
      );
      // A shop without users: one line, "nobody's".
      final lines = [for (final report in all) report.rows.single];
      expectAddsUp([for (final l in lines) l.invoiceCount], parts: [2, 2, 2]);
      expectAddsUp(
        [for (final l in lines) l.salesBaseMinor],
        parts: [19000, 24000, 11000],
      );
      expectAddsUp([for (final l in lines) l.returnCount], parts: [0, 1, 0]);
      expectAddsUp(
        [for (final l in lines) l.returnsBaseMinor],
        parts: [0, 8000, 0],
      );
      expectAddsUp([for (final l in lines) l.voidCount], parts: [0, 1, 0]);
      expectAddsUp(
        [for (final l in lines) l.voidsBaseMinor],
        parts: [0, 6000, 0],
      );
      expectAddsUp([for (final l in lines) l.shiftCount], parts: [1, 1, 1]);
      expectAddsUp(
        [for (final l in lines) l.overBaseMinor],
        parts: [0, 0, 200],
      );
      expectAddsUp(
        [for (final l in lines) l.shortBaseMinor],
        parts: [0, -500, 0],
      );
    });
  });

  group('shifts', () {
    late ShiftRepository shifts;
    setUp(() => shifts = ShiftRepository(db));

    test('every device\'s shifts on the main device, or one device\'s',
        () async {
      final all = await across((deviceNo) => shifts.list(deviceNo: deviceNo));
      expect([for (final list in all) list.length], [3, 1, 1, 1]);
      for (final device in devices) {
        final shift = all[device + 1].single;
        expect(shift.id, world.shiftIds[device]);
        expect(shift.openedDeviceId, '$device');
      }
      // The filter goes with the others.
      expect(
        await shifts.list(deviceNo: b, open: true),
        isEmpty,
      );
      expect(
        (await shifts.list(deviceNo: b, from: day, to: nextDay, open: false))
            .single
            .adjustedDifferenceBaseMinor,
        -500,
      );
      final overShort = await across(
        (deviceNo) =>
            shifts.overShortByUser(from: day, to: nextDay, deviceNo: deviceNo),
      );
      expectAddsUp(
        [for (final rows in overShort) rows.single.netBaseMinor],
        parts: [0, -500, 200],
      );
    });

    test(
        'a shift that arrives late is listed where its time puts it, and the '
        'pages follow', () async {
      // B was out of reach: its shift of the 24th reaches this database
      // after everything of the 25th — the highest id, the oldest shift.
      late final Shift late_;
      await world.stage.as(b, () async {
        final opened = DateTime(2026, 11, 24, 7);
        final shift = await ShiftRepository(db, clock: () => opened).open();
        late_ = await ShiftRepository(
          db,
          clock: () => DateTime(2026, 11, 24, 8),
        ).close(
          shift.id,
          counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 0)],
        );
      });
      final order = [
        world.shiftIds[c], // 09:30
        world.shiftIds[b], // 09:00
        world.shiftIds[main], // 08:00
        late_.id, // the day before
      ];
      expect(late_.id, greaterThan(world.shiftIds[c]!));
      expect([for (final s in await shifts.list()) s.id], order);

      final first = await shifts.list(limit: 2);
      expect([for (final s in first) s.id], order.sublist(0, 2));
      final second = await shifts.list(limit: 2, beforeId: first.last.id);
      expect([for (final s in second) s.id], order.sublist(2));
      expect(await shifts.list(limit: 2, beforeId: second.last.id), isEmpty);
      // One device's pages too.
      final ofB = await shifts.list(deviceNo: b, limit: 1);
      expect(ofB.single.id, world.shiftIds[b]);
      expect(
        (await shifts.list(deviceNo: b, limit: 1, beforeId: ofB.single.id))
            .single
            .id,
        late_.id,
      );
    });
  });
}
