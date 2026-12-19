import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/daily_summary_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/features/daily_summary/daily_summary_paper.dart';
import 'package:souqi/features/daily_summary/daily_summary_screen.dart';
import 'package:souqi/features/daily_summary/daily_summary_text.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/settings/settings_screen.dart';
import 'package:souqi/features/shifts/shift_detail_screen.dart';
import 'package:souqi/features/shifts/shift_list_screen.dart';
import 'package:souqi/features/shifts/shift_providers.dart';
import 'package:souqi/features/shifts/shift_screen.dart';
import 'package:souqi/features/shifts/shift_settings.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/db_test_utils.dart';
import 'shifts_test_kit.dart';

/// AROUND THE SHIFT (app 1.3.0): the list of shifts and its filters, the
/// settings (the switch, blind close, the rule, the notes and coins), the
/// home screen's card and the day's shifts on the daily summary — and that
/// none of it is anywhere while shifts are off.
void main() {
  setUpAll(sqfliteFfiInit);
  tearDown(FeatureGate.reset);

  /// A shift opened at [from] and — with [counted] — closed at [to].
  Future<Shift> seedShift(
    AppDatabase database, {
    required DateTime from,
    DateTime? to,
    int floatMinor = 1000,
    int? counted,
  }) async {
    var now = from;
    final repository = shiftsAt(database, () => now);
    final shift = await repository.open(openingMinor: {'SYP': floatMinor});
    if (counted == null) return shift;
    now = to ?? from.add(const Duration(hours: 8));
    return repository.close(
      shift.id,
      counts: [ShiftCount(currencyCode: 'SYP', countedMinor: counted)],
    );
  }

  group('the list of shifts', () {
    late AppDatabase database;
    setUp(() async {
      database = await openTestDb();
      FeatureGate.switchOn([Feature.shifts]);
    });
    tearDown(() => database.close());

    List<int> shownIds(WidgetTester tester) => [
          for (final element in find
              .byWidgetPredicate(
                (widget) =>
                    widget.key is ValueKey<String> &&
                    (widget.key! as ValueKey<String>)
                        .value
                        .startsWith('shift-row-') &&
                    !(widget.key! as ValueKey<String>)
                        .value
                        .startsWith('shift-row-state-') &&
                    !(widget.key! as ValueKey<String>)
                        .value
                        .startsWith('shift-row-z-'),
              )
              .evaluate())
            int.parse(
              (element.widget.key! as ValueKey<String>)
                  .value
                  .substring('shift-row-'.length),
            ),
        ];

    Future<void> pick(WidgetTester tester, String chip) async {
      await tester.ensureVisible(key(chip));
      await tester.tap(key(chip));
      await settle(tester, 16);
    }

    shiftTest('newest first; by period and by state; a row opens the shift',
        (tester) async {
      late Shift lastMonth;
      late Shift earlier;
      late Shift morning;
      late Shift open;
      await tester.runAsync(() async {
        lastMonth = await seedShift(
          database,
          from: DateTime(2026, 11, 10, 9),
          counted: 1000,
        );
        earlier = await seedShift(
          database,
          from: DateTime(2026, 12, 2, 9),
          counted: 1250,
        );
        morning = await seedShift(
          database,
          from: DateTime(2026, 12, 5, 7),
          to: DateTime(2026, 12, 5, 10),
          counted: 600,
        );
        open = await seedShift(database, from: DateTime(2026, 12, 5, 10, 5));
      });
      await pumpShifts(tester, database, const ShiftListScreen());
      await until(
        tester,
        () => key('shift-list').evaluate().isNotEmpty,
        what: 'the list',
      );
      expect(
        shownIds(tester),
        [open.id, morning.id, earlier.id, lastMonth.id],
      );
      // Open, short, over, exact.
      expect(textOf(tester, 'shift-row-state-${open.id}'), 'Open');
      expect(
        textOf(tester, 'shift-row-state-${morning.id}'),
        startsWith('Short'),
      );
      expect(
        textOf(tester, 'shift-row-state-${earlier.id}'),
        startsWith('Over'),
      );
      expect(textOf(tester, 'shift-row-state-${lastMonth.id}'), 'Exact');
      // A shop without users: nobody to choose.
      expect(key('shift-filter-user'), findsNothing);

      await pick(tester, 'shift-period-today');
      expect(shownIds(tester), [open.id, morning.id]);
      await pick(tester, 'shift-period-thisMonth');
      expect(shownIds(tester), [open.id, morning.id, earlier.id]);

      await pick(tester, 'shift-status-open');
      expect(shownIds(tester), [open.id]);
      await pick(tester, 'shift-status-closed');
      expect(shownIds(tester), [morning.id, earlier.id]);
      await pick(tester, 'shift-period-all');
      expect(shownIds(tester), [morning.id, earlier.id, lastMonth.id]);
      await pick(tester, 'shift-status-all');
      expect(shownIds(tester), hasLength(4));

      await tester.tap(key('shift-row-${earlier.id}'));
      await animated(tester);
      await until(
        tester,
        () => key('shift-detail').evaluate().isNotEmpty,
        what: 'the shift',
      );
      expect(find.byType(ShiftDetailScreen), findsOneWidget);
      expect(textOf(tester, 'shift-detail-title'), 'Shift 2 · Shop');
    });

    shiftTest('a closed shift has its "Z report" button, an open one has not; '
        'it opens the report of that shift at once', (tester) async {
      late Shift closed;
      late Shift open;
      await tester.runAsync(() async {
        closed = await seedShift(
          database,
          from: DateTime(2026, 12, 5, 7),
          to: DateTime(2026, 12, 5, 10),
          counted: 990,
        );
        open = await seedShift(database, from: DateTime(2026, 12, 5, 10, 30));
      });
      await pumpShifts(tester, database, const ShiftListScreen());
      expect(key('shift-row-z-${open.id}'), findsNothing);
      // One device: nothing about devices.
      expect(key('shift-z-per-device'), findsNothing);
      expect(key('shift-z-shop'), findsNothing);
      await tester.tap(key('shift-row-z-${closed.id}'));
      await settle(tester, 40);
      expect(find.byType(ShiftReportScreen), findsOneWidget);
      expect(key('shift-report-title'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // And at the top of the shift's own page.
      await pumpShifts(tester, database, ShiftDetailScreen(shiftId: closed.id));
      await tester.tap(key('shift-detail-z'));
      await settle(tester, 40);
      expect(find.byType(ShiftReportScreen), findsOneWidget);
    });

    shiftTest('nothing to show says so', (tester) async {
      await pumpShifts(tester, database, const ShiftListScreen());
      await until(
        tester,
        () => key('shift-list-empty').evaluate().isNotEmpty,
        what: 'the empty list',
      );
      expect(find.text('No shifts here'), findsOneWidget);
    });

    shiftTest('a page at a time: "Show more" continues below the last one',
        (tester) async {
      const total = ShiftRepository.pageSize + 5;
      await tester.runAsync(() async {
        for (var i = 0; i < total; i++) {
          await seedShift(
            database,
            from: DateTime(2026, 12, 1, 8).add(Duration(minutes: i)),
            counted: 1000,
          );
        }
      });
      await pumpShifts(tester, database, const ShiftListScreen());
      await until(
        tester,
        () => key('shift-list').evaluate().isNotEmpty,
        what: 'the list',
      );
      // The newest is on top, the oldest not loaded yet.
      expect(key('shift-row-$total'), findsOneWidget);
      final list = find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      );
      await tester.scrollUntilVisible(
        key('shift-list-more'),
        2000,
        scrollable: list.first,
        maxScrolls: 200,
      );
      await tester.tap(key('shift-list-more'));
      await settle(tester, 20);
      await tester.scrollUntilVisible(
        key('shift-row-1'),
        2000,
        scrollable: list.first,
        maxScrolls: 200,
      );
      expect(key('shift-row-1'), findsOneWidget);
      expect(key('shift-list-more'), findsNothing);
    });
  });

  group('the list in a shop with users', () {
    late PermShop shop;
    late Shift owners;
    late Shift cashiers;
    setUp(() async {
      shop = await PermShop.open();
      FeatureGate.switchOn([Feature.shifts]);
      final sync = SyncRepository(shop.database.db);
      await sync.setCurrentUser(shop.owner.id);
      owners = await seedShift(
        shop.database,
        from: DateTime(2026, 12, 5, 8),
        counted: 1000,
      );
      await sync.setCurrentUser(shop.cashier.id);
      cashiers = await seedShift(
        shop.database,
        from: DateTime(2026, 12, 5, 9),
        counted: 900,
      );
    });
    tearDown(() => shop.close());

    shiftTest('a manager sees everyone\'s and can pick whose', (tester) async {
      await pumpShifts(
        tester,
        shop.database,
        const ShiftListScreen(),
        userId: shop.manager.id,
      );
      await until(
        tester,
        () => key('shift-list').evaluate().isNotEmpty,
        what: 'the list',
      );
      expect(key('shift-row-${owners.id}'), findsOneWidget);
      expect(key('shift-row-${cashiers.id}'), findsOneWidget);
      expect(find.textContaining('· Sami'), findsOneWidget);

      await tester.tap(key('shift-filter-user'));
      await animated(tester);
      await tester.tap(find.text('Sami').last);
      await animated(tester);
      await settle(tester, 12);
      expect(key('shift-row-${cashiers.id}'), findsOneWidget);
      expect(key('shift-row-${owners.id}'), findsNothing);

      await tester.tap(key('shift-filter-user'));
      await animated(tester);
      await tester.tap(find.text('Everyone').last);
      await animated(tester);
      await settle(tester, 12);
      expect(key('shift-row-${owners.id}'), findsOneWidget);
    });

    shiftTest('a cashier sees only their own, with nobody to pick',
        (tester) async {
      await pumpShifts(
        tester,
        shop.database,
        const ShiftListScreen(),
        userId: shop.cashier.id,
      );
      await until(
        tester,
        () => key('shift-list').evaluate().isNotEmpty,
        what: 'the list',
      );
      expect(key('shift-filter-user'), findsNothing);
      expect(key('shift-row-${cashiers.id}'), findsOneWidget);
      expect(key('shift-row-${owners.id}'), findsNothing);
    });
  });

  group('settings', () {
    late AppDatabase database;
    setUp(() async => database = await openTestDb());
    tearDown(() => database.close());

    Widget section() => Scaffold(
          body: ListView(children: const [ShiftSettingsSection()]),
        );

    Future<Map<String, String>> stored(WidgetTester tester) => onDb(
          tester,
          () => SettingsRepository(database.db).getAll(),
        );

    bool switchOf(WidgetTester tester, String keyName) =>
        tester.widget<SwitchListTile>(key(keyName)).value;

    shiftTest('"Use shifts" is the only thing there until it is on; then '
        'blind close, the rule and the notes — each change in the audit log',
        (tester) async {
      await pumpShifts(tester, database, section());
      expect(key('setting-shifts'), findsOneWidget);
      expect(switchOf(tester, 'setting-shifts'), isFalse);
      expect(key('setting-shift-blind'), findsNothing);
      expect(key('setting-shift-no-shift'), findsNothing);
      expect(key('setting-shift-denominations'), findsNothing);
      expect(featureOn(Feature.shifts), isFalse);

      await tester.tap(key('setting-shifts'));
      await until(
        tester,
        () => key('setting-shift-blind').evaluate().isNotEmpty,
        what: 'the settings of shifts',
      );
      expect(featureOn(Feature.shifts), isTrue);
      expect(switchOf(tester, 'setting-shifts'), isTrue);
      expect((await stored(tester))[SettingsKeys.shiftsEnabled], '1');

      // Blind close.
      expect(switchOf(tester, 'setting-shift-blind'), isFalse);
      await tester.tap(key('setting-shift-blind'));
      await until(
        tester,
        () => switchOf(tester, 'setting-shift-blind'),
        what: 'blind close on',
      );
      expect((await stored(tester))[SettingsKeys.shiftBlindClose], '1');

      // The rule: ask (the default) → forbid.
      NoShiftRule? chosen() => tester
          .widget<DropdownButton<NoShiftRule>>(key('setting-shift-no-shift'))
          .value;
      expect(chosen(), NoShiftRule.prompt);
      await tester.tap(key('setting-shift-no-shift'));
      await animated(tester);
      await tester.tap(find.text('Do not allow the sale').last);
      await animated(tester);
      await until(
        tester,
        () => chosen() == NoShiftRule.forbid,
        what: 'the rule',
      );
      await settle(tester, 12);
      final after = await stored(tester);
      expect(after[SettingsKeys.shiftNoShiftRule], 'FORBID');

      final audit = await onDb(
        tester,
        () => database.db.query(
          'audit_log',
          where: "action = 'SHIFT_SETTINGS'",
          orderBy: 'id',
        ),
      );
      expect(
        [
          for (final row in audit)
            jsonDecode(row['details']! as String) as Map,
        ],
        [
          {'blind_close': true},
          {'no_shift_rule': 'FORBID'},
        ],
      );
    });

    shiftTest('it cannot be switched off while a shift is open',
        (tester) async {
      FeatureGate.switchOn([Feature.shifts]);
      await tester.runAsync(() async {
        await SettingsRepository(database.db)
            .setBool(SettingsKeys.shiftsEnabled, true);
        await ShiftRepository(database.db).open();
      });
      await pumpShifts(tester, database, section());
      expect(switchOf(tester, 'setting-shifts'), isTrue);
      await tester.tap(key('setting-shifts'));
      await settle(tester, 20);
      expect(find.text('Close the open shift first'), findsOneWidget);
      expect(featureOn(Feature.shifts), isTrue);
      expect(switchOf(tester, 'setting-shifts'), isTrue);

      // Closed: now it goes off, and everything under it with it.
      await tester.runAsync(() async {
        final repository = ShiftRepository(database.db);
        await repository.close((await repository.currentId())!, counts: const []);
      });
      await tester.tap(key('setting-shifts'));
      await until(
        tester,
        () => key('setting-shift-blind').evaluate().isEmpty,
        what: 'the settings to go',
      );
      expect(featureOn(Feature.shifts), isFalse);
      expect((await stored(tester))[SettingsKeys.shiftsEnabled], '0');
      // Nothing was deleted.
      expect(await onDb(tester, () => allShifts(database)), hasLength(1));
    });

    shiftTest('a license without shifts: not even the header — and the '
        'settings screen has the section where the license has it',
        (tester) async {
      Future<void> pumpSettings() async {
        await pumpShifts(
          tester,
          database,
          const SettingsScreen(),
          size: const Size(600, 7000),
        );
        await settle(tester, 20);
      }

      FeatureGate.applyWithout([Feature.shifts]);
      await pumpSettings();
      expect(key('setting-shifts-section'), findsNothing);
      expect(key('setting-shifts'), findsNothing);

      FeatureGate.reset();
      await pumpSettings();
      expect(key('setting-shifts'), findsOneWidget);
      expect(key('setting-shift-blind'), findsNothing);
    });

    shiftTest('notes and coins: the built-in lists, one removed, one added, '
        'what is refused, and back to the defaults', (tester) async {
      FeatureGate.switchOn([Feature.shifts]);
      await tester.runAsync(() => rateDollar(database));
      final container = await pumpShifts(
        tester,
        database,
        const ShiftDenominationsScreen(),
      );
      await until(
        tester,
        () => key('denominations-SYP').evaluate().isNotEmpty,
        what: 'the lists',
      );
      expect(key('denominations-USD'), findsOneWidget);
      for (final face in defaultDenominations['SYP']!) {
        expect(key('denomination-SYP-$face'), findsOneWidget);
      }
      // A dollar note is written as money: 100.00, not 10000.
      expect(
        find.descendant(
          of: key('denomination-USD-10000'),
          matching: find.text('100.00'),
        ),
        findsOneWidget,
      );

      // The 50-pound coin goes.
      await tester.ensureVisible(key('denomination-SYP-50'));
      await tester.tap(
        find.descendant(
          of: key('denomination-SYP-50'),
          matching: find.byType(Icon),
        ).last,
      );
      await until(
        tester,
        () => key('denomination-SYP-50').evaluate().isEmpty,
        what: 'the coin to go',
      );

      // A 25,000 note comes: empty and a repeat are refused.
      await tester.ensureVisible(key('denomination-add-SYP'));
      await tester.tap(key('denomination-add-SYP'));
      await animated(tester);
      expect(key('add-denomination-dialog'), findsOneWidget);
      await tester.tap(key('add-denomination-ok'));
      await settle(tester, 4);
      expect(find.text('Enter a value greater than zero'), findsOneWidget);
      await tester.enterText(key('add-denomination-value'), '5000');
      await tester.tap(key('add-denomination-ok'));
      await settle(tester, 4);
      expect(find.text('Already in the list'), findsOneWidget);
      await tester.enterText(key('add-denomination-value'), '25000');
      await tester.tap(key('add-denomination-ok'));
      await animated(tester);
      await until(
        tester,
        () => key('denomination-SYP-25000').evaluate().isNotEmpty,
        what: 'the new note',
      );

      final settings = await onDb(
        tester,
        () => container.read(shiftSettingsProvider.future),
      );
      expect(
        settings.facesOf('SYP'),
        [25000, 5000, 2000, 1000, 500, 200, 100],
      );
      expect(settings.facesOf('USD'), defaultDenominations['USD']);
      expect(
        decodeDenominations(
          (await onDb(
            tester,
            () => SettingsRepository(database.db).getAll(),
          ))[SettingsKeys.cashDenominations],
        )['SYP'],
        [25000, 5000, 2000, 1000, 500, 200, 100],
      );

      // The dollar typed with cents is a coin.
      await tester.ensureVisible(key('denomination-add-USD'));
      await tester.tap(key('denomination-add-USD'));
      await animated(tester);
      await tester.enterText(key('add-denomination-value'), '0.50');
      await tester.tap(key('add-denomination-ok'));
      await animated(tester);
      await until(
        tester,
        () => key('denomination-USD-50').evaluate().isNotEmpty,
        what: 'the half dollar',
      );

      await tester.tap(key('denominations-reset'));
      await until(
        tester,
        () => key('denomination-SYP-50').evaluate().isNotEmpty,
        what: 'the defaults',
      );
      expect(key('denomination-SYP-25000'), findsNothing);
      expect(key('denomination-USD-50'), findsNothing);
    });
  });

  group('the home screen', () {
    late AppDatabase database;
    setUp(() async => database = await openTestDb());
    tearDown(() => database.close());

    shiftTest('shifts off: no card. On: "No shift open", then the open '
        'shift — and a tap opens it', (tester) async {
      await pumpShifts(tester, database, const HomeScreen());
      await settle(tester, 12);
      expect(key('home-idle'), findsOneWidget);
      expect(key('home-shift'), findsNothing);

      FeatureGate.switchOn([Feature.shifts]);
      await pumpShifts(tester, database, const HomeScreen());
      await settle(tester, 12);
      expect(key('home-shift'), findsOneWidget);
      expect(textOf(tester, 'home-shift-state'), 'No shift open');

      await tester.runAsync(
        () => shiftsAt(database, () => DateTime(2026, 12, 5, 9, 5)).open(),
      );
      await pumpShifts(tester, database, const HomeScreen());
      await until(
        tester,
        () => textOf(tester, 'home-shift-state') != 'No shift open',
        what: 'the open shift',
      );
      expect(textOf(tester, 'home-shift-state'), 'Open since 09:05');
      expect(find.text('Shift 1'), findsOneWidget);

      await tester.tap(key('home-shift'));
      await animated(tester);
      expect(find.byType(ShiftScreen), findsOneWidget);
    });
  });

  group('the daily summary', () {
    late AppDatabase database;
    setUp(() async => database = await openTestDb());
    tearDown(() => database.close());

    Future<void> seedDay() async {
      await seedShift(
        database,
        from: DateTime(2026, 12, 5, 7),
        to: DateTime(2026, 12, 5, 9, 30),
        counted: 700,
      );
      await seedShift(database, from: DateTime(2026, 12, 5, 9, 45));
    }

    shiftTest('the day\'s shifts with their over / short and the day\'s total; '
        'nothing of it while shifts are off', (tester) async {
      await tester.runAsync(seedDay);
      await pumpShifts(tester, database, const DailySummaryScreen());
      await until(
        tester,
        () => key('daily-summary-body').evaluate().isNotEmpty,
        what: 'the summary',
      );
      expect(key('daily-summary-shifts'), findsNothing);
      expect(find.textContaining('Shift 1'), findsNothing);

      FeatureGate.switchOn([Feature.shifts]);
      await pumpShifts(tester, database, const DailySummaryScreen());
      await until(
        tester,
        () => key('daily-summary-shifts').evaluate().isNotEmpty,
        what: 'the shifts of the day',
      );
      final block = allTextOf(tester, 'daily-summary-shifts');
      expect(block, contains('Shifts'));
      expect(block, contains('Shift 1 · 07:00–09:30'));
      expect(block, contains('Short 300'));
      expect(block, contains('Shift 2 · 09:45'));
      expect(block, contains('still open'));
      expect(block, contains('Total over / short'));
      // A day that only had shifts is not "no sales today, nothing to show".
      expect(key('daily-summary-empty'), findsNothing);

      // The day before had none.
      await tester.tap(key('daily-summary-previous'));
      await until(
        tester,
        () => key('daily-summary-empty').evaluate().isNotEmpty,
        what: 'yesterday',
      );
      expect(key('daily-summary-shifts'), findsNothing);
    });

    shiftTest('the shared text and the picture carry the same lines',
        (tester) async {
      final summary = await onDb(tester, () async {
        await seedDay();
        return DailySummaryRepository(database.db).forDay(
          DateTime(2026, 12, 5),
          withProfit: false,
          withShifts: true,
        );
      });
      final l10n = textsOf('en');
      final text = dailySummaryText(
        l10n,
        summary,
        language: 'en',
        debtOn: true,
      );
      expect(
        text,
        contains('\n\nShifts:\nShift 1 · 07:00–09:30: Short 300'),
      );
      expect(
        text,
        contains(
          '\nShift 2 · 09:45: still open\nTotal over / short: Short 300',
        ),
      );
      final without = dailySummaryText(
        l10n,
        await onDb(
          tester,
          () => DailySummaryRepository(database.db)
              .forDay(DateTime(2026, 12, 5), withProfit: false),
        ),
        language: 'en',
        debtOn: true,
      );
      expect(without, isNot(contains('Shift')));

      const settings = InvoiceSettings(language: 'en', shopName: 'Hope Store');
      tester.view.physicalSize = const Size(1400, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SingleChildScrollView(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: settings.printableDots.toDouble(),
                child: DailySummaryView(
                  summary: summary,
                  settings: settings,
                  language: 'en',
                  debtOn: true,
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Shifts'), findsOneWidget);
      expect(find.text('Shift 1 · 07:00–09:30'), findsOneWidget);
      expect(find.text('still open'), findsOneWidget);
      expect(find.text('Total over / short'), findsOneWidget);
    });
  });
}
