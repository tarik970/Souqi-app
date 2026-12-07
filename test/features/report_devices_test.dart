import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/sync_runtime.dart';
import 'package:souqi/features/daily_summary/daily_summary_screen.dart';
import 'package:souqi/features/debts/debtors_screen.dart';
import 'package:souqi/features/profit/profit_providers.dart';
import 'package:souqi/features/profit/profit_screen.dart';
import 'package:souqi/features/reports/report_device.dart';
import 'package:souqi/features/shifts/shift_list_screen.dart';
import 'package:souqi/features/stats/stats_providers.dart';
import 'package:souqi/features/stats/stats_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/device_reports_kit.dart';
import 'invoice_test_utils.dart';
import 'stats_test_utils.dart';
import 'sync_test_kit.dart';
import 'turkish_test_kit.dart' show loadAppFonts;

/// REPORTS ACROSS DEVICES, ON THE SCREENS (app 1.4.1) — the statistics, the
/// profit report, the daily summary, the debtors and the list of shifts, on
/// the three kinds of device:
///
/// - THE MAIN DEVICE of a shop with a second device ("Counter 2") and a
///   removed third one ("Counter 3"): one control, and each choice shows
///   that device's figures of the day worked out by hand in
///   device_reports_kit.dart;
/// - A DEVICE ON ITS OWN, and a main device nobody joined: no control, no
///   line, the figures of everything;
/// - A CLIENT (device 1): its own figures, no control, and the line that
///   says where the shop's are — except what customers owe, which is the
///   shop's as last received.
///
/// And every one of those screens still fits the smallest phone (360×640,
/// font scale 1.3, the real fonts) with the control or the line on it.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  const main = ThreeDeviceShop.main;
  const b = ThreeDeviceShop.b;
  const c = ThreeDeviceShop.c;
  final day = ThreeDeviceShop.day;

  /// "Now" on the screens: the evening of the day.
  final evening = DateTime(2026, 11, 25, 22);

  late ThreeDeviceShop world;
  late FakeNativeBridge bridge;
  late FakeSyncState state;

  setUp(() async {
    world = await ThreeDeviceShop.seed();
    bridge = FakeNativeBridge();
    state = FakeSyncState(const SyncStatus());
    FeatureGate.switchOn([Feature.profit, Feature.shifts]);
  });

  tearDown(() async {
    DeviceGate.reset();
    FeatureGate.reset();
    RegionFormats.reset();
    await state.close();
    await world.close();
  });

  /// This database becomes the main device of a shop: [second] is device 1,
  /// [third] device 2 — added, then removed.
  Future<List<ShopDevice>> asHub(
    WidgetTester tester, {
    String second = 'Counter 2',
    String third = 'Counter 3',
    bool alone = false,
  }) =>
      onDb(tester, () async {
        final database = world.shop.database;
        await makeHub(database);
        if (!alone) {
          await admit(
            database,
            pairRequest(installId: 'install-b', name: second),
          );
          await admit(
            database,
            pairRequest(installId: 'install-c', name: third),
          );
          await DeviceRepository(world.db).revoke(c);
        }
        DeviceGate.apply(await SyncRepository(world.db).identity());
        state.set(const SyncStatus(role: DeviceRole.hub));
        return DeviceRepository(world.db).devices();
      });

  /// This database becomes device 1 of a shop (it still holds the three
  /// devices' rows: what it shows of them is the test).
  Future<void> asClient(WidgetTester tester, {DateTime? lastSyncAt}) =>
      onDb(tester, () async {
        await makeClient(world.shop.database, deviceNo: b);
        DeviceGate.apply(await SyncRepository(world.db).identity());
        state.set(
          SyncStatus(role: DeviceRole.client, lastSyncAt: lastSyncAt),
        );
        return true;
      });

  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget home, {
    String locale = 'en',
    Size size = const Size(600, 1300),
    double textScale = 1.0,
    bool realTheme = false,
  }) =>
      pumpSync(
        tester,
        world.shop.database,
        home,
        locale: locale,
        size: size,
        textScale: textScale,
        realTheme: realTheme,
        bridge: bridge,
        clock: () => evening,
        overrides: [
          state.override,
          profitClockProvider.overrideWithValue(() => evening),
        ],
      );

  bool there(String name) => syncShown(name);

  /// The text of the widget keyed [name] — itself a [Text], or every text
  /// under it.
  String textOf(WidgetTester tester, String name) {
    final found = syncKey(name);
    expect(found, findsOneWidget, reason: name);
    final widget = tester.widget(found);
    if (widget is Text) return widget.data!;
    return tester
        .widgetList<Text>(
          find.descendant(of: found, matching: find.byType(Text)),
        )
        .map((text) => text.data ?? '')
        .join(' | ');
  }

  /// Whether [text] has the amount [amount] in it — the whole number: not
  /// "4,000" inside "24,000".
  bool reads(String text, String amount) =>
      RegExp('(^|[^0-9,.])${RegExp.escape(amount)}(\$|[^0-9,.])')
          .hasMatch(text);

  /// Waits until the widget keyed [name] reads the amount [amount].
  Future<void> shows(WidgetTester tester, String name, String amount) async {
    for (var i = 0; i < 1500; i++) {
      if (there(name) && reads(textOf(tester, name), amount)) break;
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(there(name), isTrue, reason: '$name is not on screen');
    expect(
      reads(textOf(tester, name), amount),
      isTrue,
      reason: '$name should read $amount, it reads ${textOf(tester, name)}',
    );
    await settle(tester, 3);
  }

  /// Right now, without waiting.
  void expectReads(WidgetTester tester, String name, String amount) => expect(
        reads(textOf(tester, name), amount),
        isTrue,
        reason: '$name should read $amount, it reads ${textOf(tester, name)}',
      );

  Finder vertical() => find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      );

  /// Back to the top of the page's list.
  Future<void> toTop(WidgetTester tester) async {
    await tester.drag(vertical().first, const Offset(0, 5000));
    await settle(tester, 4);
  }

  /// Taps the chip of [deviceNo] (null = "All devices").
  Future<void> choose(WidgetTester tester, int? deviceNo) async {
    final chip =
        syncKey(deviceNo == null ? 'report-device-all' : 'report-device-$deviceNo');
    await tester.ensureVisible(chip);
    await settle(tester, 3);
    await tester.tap(chip);
    await settle(tester, 6);
  }

  bool chosen(WidgetTester tester, int? deviceNo) => tester
      .widget<ChoiceChip>(
        syncKey(
          deviceNo == null ? 'report-device-all' : 'report-device-$deviceNo',
        ),
      )
      .selected;

  void showTheDay(ProviderContainer container) => container
      .read(statsPeriodProvider.notifier)
      .setCustomRange(day, day);

  /// The statistics of the day, loaded.
  Future<ProviderContainer> openStats(WidgetTester tester) async {
    final container = await pump(tester, const StatsScreen());
    await statsLoaded(tester);
    showTheDay(container);
    await statsLoaded(tester);
    return container;
  }

  Future<ProviderContainer> openProfit(WidgetTester tester) async {
    final container = await pump(tester, const ProfitScreen());
    showTheDay(container);
    await until(tester, () => there('profit-headline'), what: 'the profit');
    return container;
  }

  Future<ProviderContainer> openSummary(WidgetTester tester) async {
    final container = await pump(tester, DailySummaryScreen(day: day));
    await until(
      tester,
      () => there('daily-summary-expected-cash'),
      what: 'the summary',
    );
    return container;
  }

  Future<ProviderContainer> openDebtors(WidgetTester tester) async {
    final container = await pump(tester, const DebtorsScreen());
    await until(tester, () => there('debtors-total'), what: 'the debtors');
    return container;
  }

  Future<ProviderContainer> openShifts(WidgetTester tester) async {
    final container = await pump(tester, const ShiftListScreen());
    await until(tester, () => there('shift-list'), what: 'the shifts');
    return container;
  }

  /// The shifts listed, first row first.
  List<int> shiftRows(WidgetTester tester) => [
        for (final id in world.shiftIds.values)
          if (there('shift-row-$id')) id,
      ]..sort(
          (a, z) => tester
              .getTopLeft(syncKey('shift-row-$a'))
              .dy
              .compareTo(tester.getTopLeft(syncKey('shift-row-$z')).dy),
        );

  Future<String> shareText(WidgetTester tester) async {
    bridge.sharedTexts.clear();
    await tester.tap(syncKey('daily-summary-share'));
    await animated(tester);
    await tester.tap(syncKey('daily-summary-share-text'));
    await until(
      tester,
      () => bridge.sharedTexts.isNotEmpty,
      what: 'the shared text',
    );
    await animated(tester);
    return bridge.sharedTexts.single.text;
  }

  group('the main device', () {
    testWidgets('the control: all devices, the main device, each device — '
        'a removed one is still there, and says so', (tester) async {
      final devices = await asHub(tester);
      expect([for (final d in devices) d.deviceNo], [main, b, c]);
      await openStats(tester);

      final l10n = syncTexts('en');
      expect(textOf(tester, 'report-device-all'), 'All devices');
      expect(textOf(tester, 'report-device-$main'), 'Main device');
      expect(
        textOf(tester, 'report-device-$b'),
        reportDeviceLabel(l10n, devices[1]),
      );
      expect(textOf(tester, 'report-device-$b'), endsWith('Counter 2'));
      // Each device by its name AND the prefix of its numbers.
      expect(devices[1].prefix, isNotEmpty);
      expect(
        textOf(tester, 'report-device-$b'),
        startsWith('${devices[1].prefix} · '),
      );
      expect(textOf(tester, 'report-device-$c'), endsWith('Counter 3 (removed)'));
      expect(chosen(tester, null), isTrue);
      // Not a client's line.
      expect(there('report-own-device-note'), isFalse);
      expect(there('report-balances-note'), isFalse);
    });

    testWidgets('statistics: every device, then each one — the debt card '
        'keeps the shop\'s balances and says so', (tester) async {
      await asHub(tester);
      await openStats(tester);

      // Everything: net sales 46,000 in 6 invoices.
      await shows(tester, 'stats-total-value', '46,000');
      expect(textOf(tester, 'stats-count-value'), '6');
      await reach(tester, syncKey('stats-debt-rate'));
      expectReads(tester, 'stats-debt-outstanding', '13,500');
      expectReads(tester, 'stats-debt-new', '10,000');
      expectReads(tester, 'stats-debt-collected', '2,000');
      expect(there('stats-debt-device-note'), isFalse);

      for (final (deviceNo, net, count, newDebt, collected) in [
        (main, '19,000', '2', '3,000', '0'),
        (b, '16,000', '2', '0', '2,000'),
        (c, '11,000', '2', '7,000', '0'),
      ]) {
        await toTop(tester);
        await choose(tester, deviceNo);
        await statsLoaded(tester);
        expect(chosen(tester, deviceNo), isTrue);
        await shows(tester, 'stats-total-value', net);
        expect(textOf(tester, 'stats-count-value'), count, reason: '$deviceNo');

        await reach(tester, syncKey('stats-debt-collected'));
        // What happened in the period is the device's…
        await shows(tester, 'stats-debt-new', newDebt);
        await shows(tester, 'stats-debt-collected', collected);
        // …what customers owe is never split.
        expectReads(tester, 'stats-debt-outstanding', '13,500');
        expect(there('stats-debt-device-note'), isTrue);
        expect(there('stats-debt-rate'), isFalse);
        // (The as-last-received line is a client's.)
        expect(there('report-balances-note'), isFalse);
      }

      await toTop(tester);
      await choose(tester, null);
      await statsLoaded(tester);
      await shows(tester, 'stats-total-value', '46,000');
    });

    testWidgets('profit: the same choice as the statistics — gross profit '
        'and expenses of each device', (tester) async {
      await asHub(tester);
      final container = await openProfit(tester);

      await shows(tester, 'profit-net-sales', '46,000');
      await shows(tester, 'profit-gross', '11,000');
      await shows(tester, 'profit-expenses', '1,500');

      for (final (deviceNo, net, gross, expenses) in [
        (main, '19,000', '4,500', '1,000'),
        (b, '16,000', '4,000', '500'),
        (c, '11,000', '2,500', '0'),
      ]) {
        await choose(tester, deviceNo);
        await shows(tester, 'profit-net-sales', net);
        await shows(tester, 'profit-gross', gross);
        await shows(tester, 'profit-expenses', expenses);
        // One choice for the two screens of the same period.
        expect(container.read(reportDeviceProvider(ReportArea.stats)), deviceNo);
      }
      // …and none of the other screens followed.
      for (final area in [
        ReportArea.dailySummary,
        ReportArea.debtors,
        ReportArea.shifts,
      ]) {
        expect(container.read(reportDeviceProvider(area)), isNull);
      }
    });

    testWidgets('daily summary: the day of each device, and what is shared '
        'names the device', (tester) async {
      final devices = await asHub(tester);
      await openSummary(tester);

      await shows(tester, 'daily-summary-expected-cash', '37,000');
      // The whole shop's summary names no device.
      expect(await shareText(tester), isNot(contains('Device:')));

      await choose(tester, b);
      await shows(tester, 'daily-summary-expected-cash', '18,000');
      final label = reportDeviceLabel(syncTexts('en'), devices[1]);
      final shared = (await shareText(tester)).split('\n');
      expect(shared, contains('Device: $label'));
      // Right under the date, before any figure.
      expect(
        shared.indexOf('Device: $label'),
        lessThan(shared.indexWhere((line) => line.contains('16,000'))),
      );

      await choose(tester, c);
      await shows(tester, 'daily-summary-expected-cash', '4,000');
      expect(
        await shareText(tester),
        contains('Device: ${reportDeviceLabel(syncTexts('en'), devices[2])}'),
      );
      expect(devices[2].isActive, isFalse);

      await choose(tester, main);
      await shows(tester, 'daily-summary-expected-cash', '15,000');
    });

    testWidgets('debtors: narrowed to the customers a device dealt with — '
        'each with the whole balance, and the screen says so', (tester) async {
      await asHub(tester);
      await openDebtors(tester);
      final ahmad = world.shop.ahmad;

      // Everybody: Ahmad 8,000, Salma 4,000, Rami 1,500.
      await shows(tester, 'debtors-total', '13,500');
      expect(textOf(tester, 'debtors-count'), '3 customers owe');
      expect(there('report-device-debtors-note'), isFalse);

      for (final (deviceNo, customers, total) in [
        (main, [ahmad, world.salma], '12,000'),
        (b, [ahmad], '8,000'),
        (c, [ahmad, world.rami], '9,500'),
      ]) {
        await choose(tester, deviceNo);
        await shows(tester, 'debtors-total', total);
        for (final id in [ahmad, world.salma, world.rami]) {
          expect(
            there('debtor-$id'),
            customers.contains(id),
            reason: 'customer $id under device $deviceNo',
          );
        }
        // Ahmad bought on all three: under each he owes all of it.
        expectReads(tester, 'debtor-$ahmad', '8,000');
        expect(there('report-device-debtors-note'), isTrue);
        expect(
          textOf(tester, 'report-device-debtors-note'),
          contains('full balance'),
        );
      }

      await choose(tester, null);
      await shows(tester, 'debtors-total', '13,500');
      expect(there('report-device-debtors-note'), isFalse);
    });

    testWidgets('shifts: every device\'s, the newest first, each row says '
        'whose; narrowed to one device', (tester) async {
      final devices = await asHub(tester);
      await openShifts(tester);
      final l10n = syncTexts('en');
      final ids = world.shiftIds;

      // Opened at 08:00 (main), 09:00 (B), 09:30 (C).
      expect(shiftRows(tester), [ids[c], ids[b], ids[main]]);
      expect(textOf(tester, 'shift-row-device-${ids[main]}'), 'Main device');
      expect(
        textOf(tester, 'shift-row-device-${ids[b]}'),
        reportDeviceLabel(l10n, devices[1]),
      );
      expect(
        textOf(tester, 'shift-row-device-${ids[c]}'),
        endsWith('Counter 3 (removed)'),
      );

      for (final deviceNo in [b, main, c]) {
        await choose(tester, deviceNo);
        await until(
          tester,
          () => shiftRows(tester).length == 1,
          what: 'the shifts of device $deviceNo',
        );
        expect(shiftRows(tester), [ids[deviceNo]]);
      }
      await choose(tester, null);
      await until(
        tester,
        () => shiftRows(tester).length == 3,
        what: 'every shift again',
      );
    });

    testWidgets('the choice is kept while the app runs: leaving the screen '
        'and coming back finds the same device', (tester) async {
      await asHub(tester);
      final container =
          await pump(tester, SyncHost(page: DailySummaryScreen(day: day)));
      await tester.tap(syncKey('host-open'));
      await until(
        tester,
        () => there('daily-summary-expected-cash'),
        what: 'the summary',
      );
      await animated(tester);
      await choose(tester, b);
      await shows(tester, 'daily-summary-expected-cash', '18,000');

      await tester.pageBack();
      await animated(tester);
      expect(there('daily-summary-expected-cash'), isFalse);
      expect(container.read(reportDeviceProvider(ReportArea.dailySummary)), b);

      await tester.tap(syncKey('host-open'));
      await until(
        tester,
        () => there('daily-summary-expected-cash'),
        what: 'the summary again',
      );
      await animated(tester);
      expect(chosen(tester, b), isTrue);
      await shows(tester, 'daily-summary-expected-cash', '18,000');
    });
  });

  group('no other device', () {
    /// Every report screen: the whole shop's figures, and nothing of the
    /// several-devices kind on it.
    Future<void> expectPlain(WidgetTester tester) async {
      void nothingOfIt(String screen) {
        for (final name in [
          'report-device-all',
          'report-device-$main',
          'report-own-device-note',
          'report-balances-note',
          'report-device-debtors-note',
          'stats-debt-device-note',
        ]) {
          expect(there(name), isFalse, reason: '$name on $screen');
        }
        for (final area in ReportArea.values) {
          expect(
            there('report-device-bar-${area.name}'),
            isFalse,
            reason: 'the bar of ${area.name} on $screen',
          );
        }
      }

      await openStats(tester);
      await shows(tester, 'stats-total-value', '46,000');
      nothingOfIt('statistics');

      await openProfit(tester);
      await shows(tester, 'profit-gross', '11,000');
      nothingOfIt('profit');

      await openSummary(tester);
      await shows(tester, 'daily-summary-expected-cash', '37,000');
      nothingOfIt('daily summary');
      expect(await shareText(tester), isNot(contains('Device:')));

      await openDebtors(tester);
      await shows(tester, 'debtors-total', '13,500');
      nothingOfIt('debtors');

      await openShifts(tester);
      expect(shiftRows(tester), hasLength(3));
      nothingOfIt('shifts');
      for (final id in world.shiftIds.values) {
        expect(there('shift-row-device-$id'), isFalse);
      }
    }

    testWidgets('a device on its own: no control anywhere, the figures of '
        'everything', (tester) async {
      expect(DeviceGate.isPaired, isFalse);
      await expectPlain(tester);
    });

    testWidgets('a main device nobody joined: no control either',
        (tester) async {
      final devices = await asHub(tester, alone: true);
      expect(devices, hasLength(1));
      expect(DeviceGate.isHub, isTrue);
      await expectPlain(tester);
    });
  });

  group('a client', () {
    testWidgets('statistics and profit: its own figures, no control, and '
        'the line that says where the shop\'s are', (tester) async {
      await asClient(tester);
      final container = await openStats(tester);

      // Device 1 of the kit: 16,000 net in 2 invoices — not the 46,000
      // this database holds.
      await shows(tester, 'stats-total-value', '16,000');
      expect(textOf(tester, 'stats-count-value'), '2');
      expect(there('report-device-all'), isFalse);
      expect(there('report-device-bar-stats'), isFalse);
      expect(
        textOf(tester, 'report-own-device-note'),
        "This phone's figures only. The whole shop's figures are on the "
        'main device.',
      );
      for (final area in ReportArea.values) {
        expect(container.read(reportDeviceProvider(area)), b);
      }

      // The debt card: this phone's payments (2,000) and new debt (none);
      // what customers owe is the shop's, as last received — said there.
      await reach(tester, syncKey('stats-debt-collected'));
      await shows(tester, 'stats-debt-collected', '2,000');
      expectReads(tester, 'stats-debt-new', '0');
      expectReads(tester, 'stats-debt-outstanding', '13,500');
      expect(there('report-balances-note'), isTrue);
      expect(there('stats-debt-device-note'), isFalse);
      expect(there('stats-debt-rate'), isFalse);

      await openProfit(tester);
      await shows(tester, 'profit-net-sales', '16,000');
      await shows(tester, 'profit-gross', '4,000');
      expect(there('report-own-device-note'), isTrue);
      expect(there('report-device-all'), isFalse);
    });

    testWidgets('daily summary: its own day, the line, and what it shares '
        'says whose figures they are', (tester) async {
      await asClient(tester);
      await openSummary(tester);

      await shows(tester, 'daily-summary-expected-cash', '18,000');
      expect(there('report-own-device-note'), isTrue);
      expect(there('report-device-all'), isFalse);
      expect(
        (await shareText(tester)).split('\n'),
        contains(startsWith('Device: ')),
      );
    });

    testWidgets('debtors: the shop\'s balances as last received — everybody, '
        'not only its own customers — with the time of the last sync',
        (tester) async {
      await asClient(
        tester,
        lastSyncAt: evening.subtract(const Duration(minutes: 5)),
      );
      await openDebtors(tester);

      await shows(tester, 'debtors-total', '13,500');
      expect(textOf(tester, 'debtors-count'), '3 customers owe');
      for (final id in [world.shop.ahmad, world.salma, world.rami]) {
        expect(there('debtor-$id'), isTrue, reason: 'customer $id');
      }
      expect(
        textOf(tester, 'report-balances-note'),
        'Balances of the whole shop, as this phone last received them from '
        'the main device.',
      );
      expect(there('report-balances-synced'), isTrue);
      expect(textOf(tester, 'report-balances-synced'), contains('5'));
      expect(there('report-own-device-note'), isFalse);
      expect(there('report-device-all'), isFalse);
      expect(there('report-device-debtors-note'), isFalse);
    });

    testWidgets('debtors before any sync: the line, without a time',
        (tester) async {
      await asClient(tester);
      await openDebtors(tester);
      expect(there('report-balances-note'), isTrue);
      expect(there('report-balances-synced'), isFalse);
    });

    testWidgets('shifts: its own only, no device on the row, and the line',
        (tester) async {
      await asClient(tester);
      await openShifts(tester);

      expect(shiftRows(tester), [world.shiftIds[b]]);
      expect(there('shift-row-device-${world.shiftIds[b]}'), isFalse);
      expect(
        textOf(tester, 'report-own-device-note'),
        "This phone's shifts only. The shifts of every device are on the "
        'main device.',
      );
      expect(there('report-device-all'), isFalse);
    });
  });

  group('on the smallest phone (360×640, font 1.3, the real fonts)', () {
    const phone = Size(360, 640);
    const longSecond = 'الكاشير الثاني عند الباب الخلفي';
    const longThird = 'Counter by the back door, upstairs';

    Future<void> scrollThrough(WidgetTester tester, String what) async {
      if (vertical().evaluate().isEmpty) return;
      final list = vertical().first;
      for (var i = 0; i < 60; i++) {
        final position = tester.state<ScrollableState>(list).position;
        if (position.pixels >= position.maxScrollExtent) break;
        await tester.drag(list, const Offset(0, -160));
        await settle(tester, 4);
        expect(
          tester.takeException(),
          isNull,
          reason: '$what after $i drags',
        );
      }
    }

    /// The five screens, each with what tells it has loaded.
    final screens = <(String, Widget Function(), String, bool)>[
      ('statistics', () => const StatsScreen(), 'stats-total-value', true),
      ('profit', () => const ProfitScreen(), 'profit-headline', true),
      (
        'daily summary',
        () => DailySummaryScreen(day: day),
        'daily-summary-expected-cash',
        false,
      ),
      ('debtors', () => const DebtorsScreen(), 'debtors-total', false),
      ('shifts', () => const ShiftListScreen(), 'shift-list', false),
    ];

    Future<void> open(
      WidgetTester tester,
      (String, Widget Function(), String, bool) screen,
      String locale,
    ) async {
      final (name, build, loaded, period) = screen;
      final container = await pump(
        tester,
        build(),
        locale: locale,
        size: phone,
        textScale: 1.3,
        realTheme: true,
      );
      if (period) showTheDay(container);
      await until(
        tester,
        () => find
            .byKey(ValueKey(loaded), skipOffstage: false)
            .evaluate()
            .isNotEmpty,
        what: '$name in $locale',
      );
      if (name == 'statistics') await statsLoaded(tester);
      await settle(tester, 6);
      expect(tester.takeException(), isNull, reason: '$name, $locale');
    }

    for (final locale in ['ar', 'en', 'tr']) {
      testWidgets('the main device, with long device names ($locale)',
          (tester) async {
        await asHub(tester, second: longSecond, third: longThird);
        for (final screen in screens) {
          final name = screen.$1;
          await open(tester, screen, locale);
          expect(there('report-device-all'), isTrue, reason: name);

          // The row of chips is as wide as the screen and no wider: the
          // chips scroll inside it.
          final area = switch (name) {
            'daily summary' => ReportArea.dailySummary,
            'debtors' => ReportArea.debtors,
            'shifts' => ReportArea.shifts,
            _ => ReportArea.stats,
          };
          final bar = tester.getRect(syncKey('report-device-bar-${area.name}'));
          expect(bar.left, greaterThanOrEqualTo(0), reason: name);
          expect(bar.right, lessThanOrEqualTo(phone.width), reason: name);

          // The last chip — the removed device with the long name — can be
          // reached and chosen.
          await choose(tester, c);
          expect(tester.takeException(), isNull, reason: '$name, chosen');
          expect(chosen(tester, c), isTrue, reason: name);
          final chip = tester.getRect(syncKey('report-device-$c'));
          expect(chip.right, lessThanOrEqualTo(phone.width + 0.5), reason: name);
          expect(chip.left, greaterThanOrEqualTo(-0.5), reason: name);
          await settle(tester, 20);
          expect(tester.takeException(), isNull, reason: '$name, narrowed');
          if (name == 'debtors') {
            expect(there('report-device-debtors-note'), isTrue);
          }
          await scrollThrough(tester, '$name ($locale)');
        }
      });

      testWidgets('a client: the line fits ($locale)', (tester) async {
        await asClient(
          tester,
          lastSyncAt: evening.subtract(const Duration(hours: 3)),
        );
        for (final screen in screens) {
          final name = screen.$1;
          await open(tester, screen, locale);
          final note = name == 'debtors'
              ? 'report-balances-note'
              : 'report-own-device-note';
          expect(there(note), isTrue, reason: name);
          final rect = tester.getRect(syncKey(note));
          expect(rect.left, greaterThanOrEqualTo(0), reason: name);
          expect(rect.right, lessThanOrEqualTo(phone.width), reason: name);
          if (name == 'debtors') {
            expect(there('report-balances-synced'), isTrue);
          }
          await scrollThrough(tester, '$name ($locale)');
        }
      });
    }
  });
}
