import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/domain/models/shift_z_report.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';
import 'device_reports_kit.dart';

/// THE Z REPORT OF SEVERAL SHIFTS, AND WHOSE SHIFTS A ROLE'S SCOPE SHOWS
/// (app 1.4.5) — against the day of three devices worked out by hand in
/// `ThreeDeviceShop` (every device's rows written by the app's own
/// repositories as that device):
///
/// |                 | main   | B      | C      | SHOP   |
/// |-----------------|--------|--------|--------|--------|
/// | EXPECTED CASH   | 15,000 | 18,000 |  4,000 | 37,000 |
/// | counted (shift) | 15,000 | 17,500 |  4,200 | 36,700 |
/// | over / short    |      0 |   −500 |   +200 |   −300 |
///
/// THE RULE THAT IS TESTED FIRST: a Z report is the SUM OF THE SINGLE SHIFTS'
/// OWN REPORTS — every figure, not only the ones in the table.
void main() {
  setUpAll(sqfliteFfiInit);

  ShiftCash syp(Shift shift) =>
      shift.cash.firstWhere((line) => line.currencyCode == 'SYP');

  int sum(Iterable<Shift> shifts, int Function(Shift shift) of) =>
      shifts.fold(0, (total, shift) => total + of(shift));

  /// Every figure of [totals] is the sum of the same figure of [shifts]
  /// (closed ones, as their own reports show them).
  void expectSumOf(ZTotals totals, List<Shift> shifts) {
    expect(shifts.every((shift) => !shift.isOpen), isTrue);
    expect(totals.closedCount, shifts.length);
    final cash = totals.cashOf('SYP')!;
    final flow = cash.flow;
    expect(flow.openingMinor, sum(shifts, (s) => syp(s).flow.openingMinor));
    expect(flow.salesMinor, sum(shifts, (s) => syp(s).flow.salesMinor));
    expect(flow.refundsMinor, sum(shifts, (s) => syp(s).flow.refundsMinor));
    expect(flow.paymentsMinor, sum(shifts, (s) => syp(s).flow.paymentsMinor));
    expect(flow.expensesMinor, sum(shifts, (s) => syp(s).flow.expensesMinor));
    expect(flow.cashInMinor, sum(shifts, (s) => syp(s).flow.cashInMinor));
    expect(flow.cashOutMinor, sum(shifts, (s) => syp(s).flow.cashOutMinor));
    expect(cash.expectedMinor, sum(shifts, (s) => syp(s).expectedMinor));
    expect(cash.countedMinor, sum(shifts, (s) => syp(s).countedMinor!));
    expect(cash.differenceMinor, sum(shifts, (s) => syp(s).differenceMinor!));
    expect(
      cash.adjustmentMinor,
      sum(shifts, (s) => s.adjustmentMinor('SYP')),
    );

    final base = totals.baseOf('SYP')!;
    final summary = base.summary;
    int of(int Function(ShiftSummary summary) figure) =>
        sum(shifts, (s) => figure(s.summary!));
    expect(summary.invoiceCount, of((s) => s.invoiceCount));
    expect(summary.salesBaseMinor, of((s) => s.salesBaseMinor));
    expect(summary.creditSalesBaseMinor, of((s) => s.creditSalesBaseMinor));
    expect(summary.discountBaseMinor, of((s) => s.discountBaseMinor));
    expect(summary.returnCount, of((s) => s.returnCount));
    expect(summary.returnsBaseMinor, of((s) => s.returnsBaseMinor));
    expect(summary.voidCount, of((s) => s.voidCount));
    expect(summary.voidsBaseMinor, of((s) => s.voidsBaseMinor));
    expect(summary.paymentCount, of((s) => s.paymentCount));
    expect(summary.paymentsBaseMinor, of((s) => s.paymentsBaseMinor));
    expect(summary.expenseCount, of((s) => s.expenseCount));
    expect(summary.expensesBaseMinor, of((s) => s.expensesBaseMinor));
    expect(
      base.differenceBaseMinor,
      sum(shifts, (s) => s.differenceBaseMinor!),
    );
    expect(
      base.adjustedDifferenceBaseMinor,
      sum(shifts, (s) => s.adjustedDifferenceBaseMinor!),
    );
  }

  group('the day of three devices', () {
    late ThreeDeviceShop world;
    late ShiftRepository shifts;

    setUp(() async {
      world = await ThreeDeviceShop.seed();
      shifts = ShiftRepository(
        world.db,
        clock: () => DateTime(2026, 11, 25, 23),
      );
    });
    tearDown(() => world.close());

    Future<ZReport> report({int? deviceNo, DateTime? from, DateTime? to}) =>
        shifts.zReport(
          from: from ?? ThreeDeviceShop.day,
          to: to ?? ThreeDeviceShop.nextDay,
          deviceNo: deviceNo,
        );

    Future<Shift> single(int deviceNo) async =>
        (await shifts.byId(world.shiftIds[deviceNo]!))!;

    test('the whole shop: the figures worked out by hand, and every figure '
        'is the sum of the three shifts\' own reports', () async {
      final z = await report();

      expect(z.isEmpty, isFalse);
      expect(z.deviceNo, isNull);
      expect(z.total.closedCount, 3);
      expect(z.total.openCount, 0);
      // One currency in every drawer, and it is the base.
      expect(z.total.cash.map((line) => line.currencyCode), ['SYP']);
      expect(z.total.base.map((line) => line.currencyCode), ['SYP']);

      final cash = z.total.cashOf('SYP')!;
      expect(cash.expectedMinor, 37000);
      expect(cash.countedMinor, 36700);
      expect(cash.differenceMinor, -300);
      expect(cash.adjustedDifferenceMinor, -300);
      expect(z.total.baseOf('SYP')!.differenceBaseMinor, -300);

      expectSumOf(z.total, [
        await single(ThreeDeviceShop.main),
        await single(ThreeDeviceShop.b),
        await single(ThreeDeviceShop.c),
      ]);

      // Newest first, like the list.
      expect(z.shifts.map((shift) => shift.id), [
        world.shiftIds[ThreeDeviceShop.c],
        world.shiftIds[ThreeDeviceShop.b],
        world.shiftIds[ThreeDeviceShop.main],
      ]);
    });

    test('one line per device, each exactly that device\'s own shift, and '
        'the lines add up to the shop\'s total', () async {
      final z = await report();

      expect(z.devices.map((part) => part.deviceNo), ThreeDeviceShop.devices);
      const expected = {0: 15000, 1: 18000, 2: 4000};
      const counted = {0: 15000, 1: 17500, 2: 4200};
      const difference = {0: 0, 1: -500, 2: 200};
      for (final part in z.devices) {
        final cash = part.totals.cashOf('SYP')!;
        expect(cash.expectedMinor, expected[part.deviceNo]);
        expect(cash.countedMinor, counted[part.deviceNo]);
        expect(cash.differenceMinor, difference[part.deviceNo]);
        expectSumOf(part.totals, [await single(part.deviceNo)]);
      }

      int parts(int Function(ZTotals totals) of) =>
          z.devices.fold(0, (total, part) => total + of(part.totals));
      final all = z.total.cashOf('SYP')!;
      expect(parts((t) => t.cashOf('SYP')!.expectedMinor), all.expectedMinor);
      expect(parts((t) => t.cashOf('SYP')!.countedMinor), all.countedMinor);
      expect(
        parts((t) => t.cashOf('SYP')!.differenceMinor),
        all.differenceMinor,
      );
      expect(
        parts((t) => t.cashOf('SYP')!.flow.salesMinor),
        all.flow.salesMinor,
      );
      expect(
        parts((t) => t.baseOf('SYP')!.summary.salesBaseMinor),
        z.total.baseOf('SYP')!.summary.salesBaseMinor,
      );
      expect(
        parts((t) => t.baseOf('SYP')!.summary.invoiceCount),
        z.total.baseOf('SYP')!.summary.invoiceCount,
      );
    });

    test('one device: only its shifts, and nothing of the others',
        () async {
      for (final device in ThreeDeviceShop.devices) {
        final z = await report(deviceNo: device);
        expect(z.deviceNo, device);
        expect(z.shifts.map((shift) => shift.id), [world.shiftIds[device]]);
        expect(z.devices.map((part) => part.deviceNo), [device]);
        expectSumOf(z.total, [await single(device)]);
      }
      final b = await report(deviceNo: ThreeDeviceShop.b);
      expect(b.total.cashOf('SYP')!.expectedMinor, 18000);
      expect(b.total.cashOf('SYP')!.countedMinor, 17500);
      expect(b.total.cashOf('SYP')!.differenceMinor, -500);

      // A device that has no shift that day.
      final none = await report(deviceNo: 7);
      expect(none.isEmpty, isTrue);
      expect(none.total.closedCount, 0);
      expect(none.total.cash, isEmpty);
      expect(none.devices, isEmpty);
    });

    test('a period of several days is the same sum; a day without shifts '
        'is an empty report', () async {
      final week = await report(
        from: DateTime(2026, 11, 20),
        to: DateTime(2026, 11, 27),
      );
      expect(week.total.closedCount, 3);
      expect(week.total.cashOf('SYP')!.expectedMinor, 37000);
      expect(week.total.cashOf('SYP')!.differenceMinor, -300);

      final before = await report(
        from: ThreeDeviceShop.dayBefore,
        to: ThreeDeviceShop.day,
      );
      expect(before.isEmpty, isTrue);
      expect(before.total.shiftCount, 0);
      expect(before.total.base, isEmpty);
    });

    test('a shift belongs to the day it was OPENED, also when it was closed '
        'after midnight', () async {
      // C opens again at 22:00 and counts at 01:00 the next morning.
      late final int late_;
      await world.stage.as(ThreeDeviceShop.c, () async {
        late_ = (await ShiftRepository(
          world.db,
          clock: () => DateTime(2026, 11, 25, 22),
        ).open(openingMinor: {'SYP': 1000}))
            .id;
        await world.shop.sell(
          [world.shop.tea()],
          at: DateTime(2026, 11, 25, 23),
        );
        await ShiftRepository(
          world.db,
          clock: () => DateTime(2026, 11, 26, 1),
        ).close(
          late_,
          counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 4000)],
        );
      });

      final day = await report();
      expect(day.shifts.map((shift) => shift.id), contains(late_));
      expect(day.total.closedCount, 4);
      // 37,000 + the float 1,000 + the tea 3,000.
      expect(day.total.cashOf('SYP')!.expectedMinor, 41000);

      final next = await report(
        from: ThreeDeviceShop.nextDay,
        to: DateTime(2026, 11, 27),
      );
      expect(next.isEmpty, isTrue);
    });

    test('a shift that is STILL OPEN is listed and counted as open — and is '
        'in no total', () async {
      final before = await report();

      late final int open;
      await world.stage.as(ThreeDeviceShop.c, () async {
        open = (await ShiftRepository(
          world.db,
          clock: () => DateTime(2026, 11, 25, 22),
        ).open(openingMinor: {'SYP': 9000}))
            .id;
        // It is selling: none of this may reach a total.
        await world.shop.sell(
          [world.shop.sugar()],
          at: DateTime(2026, 11, 25, 22, 30),
        );
      });

      final z = await report();
      expect(z.shifts, hasLength(4));
      expect(z.shifts.first.id, open);
      expect(z.shifts.first.isOpen, isTrue);
      expect(z.total.openCount, 1);
      expect(z.total.closedCount, 3);
      expect(z.total.shiftCount, 4);

      final cash = z.total.cashOf('SYP')!;
      final was = before.total.cashOf('SYP')!;
      expect(cash.flow.openingMinor, was.flow.openingMinor);
      expect(cash.flow.salesMinor, was.flow.salesMinor);
      expect(cash.expectedMinor, 37000);
      expect(cash.countedMinor, 36700);
      expect(cash.differenceMinor, -300);
      expect(
        z.total.baseOf('SYP')!.summary.salesBaseMinor,
        before.total.baseOf('SYP')!.summary.salesBaseMinor,
      );
      expect(
        z.total.baseOf('SYP')!.summary.invoiceCount,
        before.total.baseOf('SYP')!.summary.invoiceCount,
      );

      // Its device's line says so too.
      final c = z.devices.firstWhere((part) => part.deviceNo == 2).totals;
      expect(c.openCount, 1);
      expect(c.closedCount, 1);
      expect(c.cashOf('SYP')!.expectedMinor, 4000);

      // A device whose only shift of the day is still open: counted, no
      // money lines at all.
      final only = await shifts.zReport(
        from: DateTime(2026, 11, 25, 21, 30),
        to: ThreeDeviceShop.nextDay,
      );
      expect(only.isEmpty, isFalse);
      expect(only.total.openCount, 1);
      expect(only.total.closedCount, 0);
      expect(only.total.cash, isEmpty);
      expect(only.total.base, isEmpty);
    });

    test('an adjustment made since stands beside the totals: what was '
        'counted does not move', () async {
      await shifts.adjust(
        shiftId: world.shiftIds[ThreeDeviceShop.b]!,
        amountMinor: 500,
        currencyCode: 'SYP',
        reason: 'a note under the tray',
      );

      final z = await report();
      final cash = z.total.cashOf('SYP')!;
      expect(cash.countedMinor, 36700);
      expect(cash.differenceMinor, -300);
      expect(cash.adjustmentMinor, 500);
      expect(cash.adjustedDifferenceMinor, 200);
      final base = z.total.baseOf('SYP')!;
      expect(base.differenceBaseMinor, -300);
      expect(base.adjustmentsBaseMinor, 500);
      expect(base.adjustedDifferenceBaseMinor, 200);
      expectSumOf(z.total, [
        await single(ThreeDeviceShop.main),
        await single(ThreeDeviceShop.b),
        await single(ThreeDeviceShop.c),
      ]);
    });

    test('a long period is added up whole — never cut at the list\'s page',
        () async {
      // 105 more shifts on the main device: more than one page of the list.
      const more = ShiftRepository.pageSize + 5;
      for (var i = 0; i < more; i++) {
        final at = DateTime(2026, 11, 26, 0, i);
        final repo = ShiftRepository(world.db, clock: () => at);
        final shift = await repo.open(openingMinor: {'SYP': 100});
        await repo.close(
          shift.id,
          counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 110)],
        );
      }

      final z = await shifts.zReport(
        from: ThreeDeviceShop.nextDay,
        to: DateTime(2026, 11, 27),
      );
      expect(z.shifts, hasLength(more));
      expect(z.total.closedCount, more);
      expect(z.total.cashOf('SYP')!.flow.openingMinor, more * 100);
      expect(z.total.cashOf('SYP')!.countedMinor, more * 110);
      expect(z.total.cashOf('SYP')!.differenceMinor, more * 10);
      // The list itself still comes a page at a time.
      expect(
        await shifts.list(from: ThreeDeviceShop.nextDay),
        hasLength(ShiftRepository.pageSize),
      );
    });
  });

  group('two currencies in the drawers', () {
    late TestShop shop;

    setUp(() async => shop = await TestShop.open());
    tearDown(() => shop.close());

    test('each currency is added up on its own; only the base figures meet',
        () async {
      var now = DateTime(2026, 12, 5, 9);
      final shifts = ShiftRepository(shop.db, clock: () => now);

      final first = await shifts.open(
        openingMinor: {'SYP': 5000, 'USD': 1000},
      );
      now = DateTime(2026, 12, 5, 12);
      await shifts.close(
        first.id,
        counts: const [
          ShiftCount(currencyCode: 'SYP', countedMinor: 4500),
          ShiftCount(currencyCode: 'USD', countedMinor: 1000),
        ],
      );
      now = DateTime(2026, 12, 5, 13);
      final second = await shifts.open(
        openingMinor: {'SYP': 1000, 'USD': 500},
      );
      now = DateTime(2026, 12, 5, 18);
      await shifts.close(
        second.id,
        counts: const [
          ShiftCount(currencyCode: 'SYP', countedMinor: 1000),
          ShiftCount(currencyCode: 'USD', countedMinor: 600),
        ],
      );

      final z = await shifts.zReport(
        from: DateTime(2026, 12, 5),
        to: DateTime(2026, 12, 6),
      );
      // The base currency first.
      expect(z.total.cash.map((line) => line.currencyCode), ['SYP', 'USD']);
      final pounds = z.total.cashOf('SYP')!;
      expect(pounds.flow.openingMinor, 6000);
      expect(pounds.countedMinor, 5500);
      expect(pounds.differenceMinor, -500);
      final dollars = z.total.cashOf('USD')!;
      expect(dollars.flow.openingMinor, 1500);
      expect(dollars.countedMinor, 1600);
      expect(dollars.differenceMinor, 100);

      // In base: what each shift wrote down at the rate of its closing.
      final a = (await shifts.byId(first.id))!;
      final b = (await shifts.byId(second.id))!;
      expect(z.total.base, hasLength(1));
      expect(
        z.total.baseOf('SYP')!.differenceBaseMinor,
        a.differenceBaseMinor! + b.differenceBaseMinor!,
      );
      // One dollar is 13,000 pounds: 500 short and a dollar over.
      expect(z.total.baseOf('SYP')!.differenceBaseMinor, -500 + 13000);
    });
  });

  group('whose shifts — the scope, asked in the query', () {
    late TestShop shop;
    late DeviceStage stage;
    late SyncRepository local;
    late int tarek;
    late int mona;
    late int sami;

    // The shifts of 25 November 2026:
    //
    // | shift       | device | user  | opened | closed            |
    // |-------------|--------|-------|--------|-------------------|
    // | tarekMain   | main   | Tarek | 08:00  | 20:00, exact      |
    // | monaMain    | main   | Mona  | 09:00  | still open        |
    // | samiB       | B      | Sami  | 09:30  | 21:00, 100 short  |
    // | monaB       | B      | Mona  | 13:00  | still open        |
    // | tarekB      | B      | Tarek | 14:00  | 15:00, 50 over    |
    late int tarekMain;
    late int monaMain;
    late int samiB;
    late int monaB;
    late int tarekB;

    final from = DateTime(2026, 11, 25);
    final to = DateTime(2026, 11, 26);

    DateTime at(int hour, [int minute = 0]) =>
        DateTime(2026, 11, 25, hour, minute);

    ShiftRepository repo([DateTime? now]) =>
        ShiftRepository(shop.db, clock: () => now ?? at(23));

    setUp(() async {
      shop = await TestShop.open();
      stage = DeviceStage(shop.db);
      local = SyncRepository(shop.db);
      await PinRepository(SettingsRepository(shop.db)).set('1234');
      final users = UserRepository(shop.db);
      tarek = (await users.createPrimaryOwner(name: 'Tarek')).id!;
      final cashier = (await users.roles())
          .firstWhere((role) => role.presetKey == RolePreset.cashier);
      mona = (await users.createUser(
        name: 'Mona',
        roleId: cashier.id!,
        pin: '2222',
      ))
          .id!;
      sami = (await users.createUser(
        name: 'Sami',
        roleId: cashier.id!,
        pin: '5678',
      ))
          .id!;

      await local.setCurrentUser(tarek);
      tarekMain = (await repo(at(8)).open()).id;
      await repo(at(20)).close(
        tarekMain,
        counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 0)],
      );
      await local.setCurrentUser(mona);
      monaMain = (await repo(at(9)).open(openingMinor: {'SYP': 2000})).id;

      await stage.as(1, () async {
        await local.setCurrentUser(sami);
        samiB = (await repo(at(9, 30)).open(openingMinor: {'SYP': 1000})).id;
        await repo(at(21)).close(
          samiB,
          counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 900)],
        );
        await local.setCurrentUser(mona);
        monaB = (await repo(at(13)).open()).id;
        await local.setCurrentUser(tarek);
        tarekB = (await repo(at(14)).open(openingMinor: {'SYP': 500})).id;
        await repo(at(15)).close(
          tarekB,
          counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 550)],
        );
      });
      // Back on the main device, the owner signed in.
      await local.setCurrentUser(tarek);
    });
    tearDown(() => shop.close());

    Future<List<int>> ids({int? userId, int? deviceNo, bool? open}) async => [
          for (final shift in await repo().list(
            userId: userId,
            deviceNo: deviceNo,
            open: open,
          ))
            shift.id,
        ];

    test('the list: everything, one\'s own (on every device), one device\'s',
        () async {
      // Newest first by when they were opened.
      expect(await ids(), [tarekB, monaB, samiB, monaMain, tarekMain]);
      expect(await ids(userId: mona), [monaB, monaMain]);
      expect(await ids(userId: sami), [samiB]);
      expect(await ids(deviceNo: 0), [monaMain, tarekMain]);
      expect(await ids(deviceNo: 1), [tarekB, monaB, samiB]);
      expect(await ids(open: true), [monaB, monaMain]);
      expect(await ids(open: false), [tarekB, samiB, tarekMain]);
      expect(await ids(userId: tarek, open: true), isEmpty);
      // Every row says whose it is and where it was opened.
      final all = await repo().list();
      expect(all.map((shift) => shift.userName),
          ['Tarek', 'Mona', 'Sami', 'Mona', 'Tarek']);
      expect(all.map(ZReport.deviceOf), [1, 1, 1, 0, 0]);
    });

    test('one shift by its number: null for one outside the scope, exactly '
        'as for one that does not exist', () async {
      final shifts = repo();
      expect((await shifts.byId(samiB))!.id, samiB);
      expect((await shifts.byId(samiB, userId: sami))!.id, samiB);
      expect(await shifts.byId(samiB, userId: mona), isNull);
      expect((await shifts.byId(samiB, deviceNo: 1))!.id, samiB);
      expect(await shifts.byId(samiB, deviceNo: 0), isNull);
      expect(await shifts.byId(tarekMain, deviceNo: 1), isNull);
      expect((await shifts.byId(tarekMain, deviceNo: 0))!.id, tarekMain);
      expect((await shifts.byId(monaB, userId: mona))!.id, monaB);
      expect(await shifts.byId(999999), isNull);
      expect(await shifts.byId(999999, userId: mona, deviceNo: 1), isNull);
    });

    test('the Z report: of everybody, of one\'s own shifts, of one device',
        () async {
      final shifts = repo();

      final all = await shifts.zReport(from: from, to: to);
      expect(all.total.closedCount, 3);
      expect(all.total.openCount, 2);
      // 0 − 100 + 50.
      expect(all.total.cashOf('SYP')!.differenceMinor, -50);
      expect(all.devices.map((part) => part.deviceNo), [0, 1]);

      final own = await shifts.zReport(from: from, to: to, userId: tarek);
      expect(own.userId, tarek);
      expect(own.shifts.map((shift) => shift.id), [tarekB, tarekMain]);
      expect(own.total.closedCount, 2);
      expect(own.total.openCount, 0);
      expect(own.total.cashOf('SYP')!.differenceMinor, 50);
      // His shifts on both devices, each on its device's line.
      expect(own.devices.map((part) => part.deviceNo), [0, 1]);

      final samis = await shifts.zReport(from: from, to: to, userId: sami);
      expect(samis.shifts.map((shift) => shift.id), [samiB]);
      expect(samis.total.cashOf('SYP')!.differenceMinor, -100);

      // Mona has two shifts open and none closed: listed, no totals.
      final monas = await shifts.zReport(from: from, to: to, userId: mona);
      expect(monas.shifts.map((shift) => shift.id), [monaB, monaMain]);
      expect(monas.total.openCount, 2);
      expect(monas.total.closedCount, 0);
      expect(monas.total.cash, isEmpty);

      final b = await shifts.zReport(from: from, to: to, deviceNo: 1);
      expect(b.shifts.map((shift) => shift.id), [tarekB, monaB, samiB]);
      expect(b.total.closedCount, 2);
      expect(b.total.openCount, 1);
      expect(b.total.cashOf('SYP')!.differenceMinor, -50);
      expect(b.devices.map((part) => part.deviceNo), [1]);

      final main = await shifts.zReport(from: from, to: to, deviceNo: 0);
      expect(main.shifts.map((shift) => shift.id), [monaMain, tarekMain]);
      expect(main.total.cashOf('SYP')!.differenceMinor, 0);

      // Both at once: one user's shifts on one device.
      final both = await shifts.zReport(
        from: from,
        to: to,
        userId: tarek,
        deviceNo: 1,
      );
      expect(both.shifts.map((shift) => shift.id), [tarekB]);
    });

    Future<List<int>> others({int? userId, int? deviceNo}) async => [
          for (final shift in await repo().otherOpenShifts(
            userId: userId,
            deviceNo: deviceNo,
          ))
            shift.id,
        ];

    test('the other open shifts, on the main device: every open shift but '
        'one\'s own on this device', () async {
      // Tarek has no shift open: both of Mona's are "other".
      expect(await repo().current(), isNull);
      expect(await others(), [monaB, monaMain]);
      // Scope "this device only": what is open on the main device.
      expect(await others(deviceNo: 0), [monaMain]);
      expect(await others(deviceNo: 1), [monaB]);
      // Scope "own only": he has none open anywhere.
      expect(await others(userId: tarek), isEmpty);

      // Mona at the main device: her shift HERE is the one in front of her —
      // the card's first line; her shift on B is "other".
      await local.setCurrentUser(mona);
      expect((await repo().current())!.id, monaMain);
      expect(await others(), [monaB]);
      expect(await others(userId: mona), [monaB]);
      expect(await others(deviceNo: 0), isEmpty);

      // Sami opens one on the main device: Mona sees it, unless she sees
      // only her own.
      await local.setCurrentUser(sami);
      final samiMain = (await repo(at(22)).open()).id;
      await local.setCurrentUser(mona);
      expect(await others(), [samiMain, monaB]);
      expect(await others(userId: mona), [monaB]);
      expect(await others(deviceNo: 0), [samiMain]);
    });

    test('the other open shifts, on a counter: asked for its own device',
        () async {
      await stage.as(1, () async {
        // Tarek at counter B: Mona's shift there is open.
        expect(await others(deviceNo: 1), [monaB]);
        await local.setCurrentUser(mona);
        // Mona at counter B: her own is in front of her; nothing else on B.
        expect((await repo().current())!.id, monaB);
        expect(await others(deviceNo: 1), isEmpty);
        await local.setCurrentUser(tarek);
      });
    });

    test('a closed shift is never "open elsewhere"', () async {
      await repo(at(22)).close(
        monaMain,
        counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 2000)],
      );
      expect(await others(), [monaB]);
      await stage.as(1, () async {
        await local.setCurrentUser(mona);
        await repo(at(22, 30)).close(monaB, counts: const []);
        await local.setCurrentUser(tarek);
      });
      expect(await others(), isEmpty);
    });
  });

  group('a shop without users', () {
    late ThreeDeviceShop world;

    setUp(() async => world = await ThreeDeviceShop.seed());
    tearDown(() => world.close());

    test('the other open shifts are the other devices\' — the shop\'s own '
        'on this device is the one in front', () async {
      final repo = ShiftRepository(
        world.db,
        clock: () => DateTime(2026, 11, 26, 9),
      );
      // Every shift of the day before is closed.
      expect(await repo.otherOpenShifts(), isEmpty);

      final mine = (await repo.open()).id;
      late final int theirs;
      await world.stage.as(ThreeDeviceShop.b, () async {
        theirs = (await ShiftRepository(
          world.db,
          clock: () => DateTime(2026, 11, 26, 9, 30),
        ).open())
            .id;
      });

      expect((await repo.current())!.id, mine);
      final others = await repo.otherOpenShifts();
      expect(others.map((shift) => shift.id), [theirs]);
      expect(ZReport.deviceOf(others.single), ThreeDeviceShop.b);
      expect(others.single.isOpen, isTrue);
    });
  });
}
