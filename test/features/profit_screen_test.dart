import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/money/money_format.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/features/archive/invoice_detail_screen.dart';
import 'package:souqi/features/invoice/invoice_output.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/profit/profit_providers.dart';
import 'package:souqi/features/profit/profit_screen.dart';
import 'package:souqi/features/security/admin_lock.dart';
import 'package:souqi/features/stats/stats_providers.dart';
import 'package:souqi/features/stats/stats_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/correction_test_kit.dart';
import '../data/db_test_utils.dart';
import '../data/profit_test_kit.dart';
import 'invoice_test_utils.dart';
import 'stats_test_utils.dart';

/// THE PROFIT REPORTS ON THE SCREENS (app 1.2.0): the cards and the chart
/// of the statistics, the Profit screen with its four sections, and the
/// profit tile of an invoice — against the month worked out by hand in
/// profit_test_kit.dart, behind the admin PIN, and in the three languages.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  const pin = '2580';

  late TestShop shop;
  late Directory outputDir;

  setUp(() async {
    shop = await TestShop.open();
    outputDir = await Directory.systemTemp.createTemp('souqi_profit_test');
  });
  tearDown(() async {
    FeatureGate.reset();
    RegionFormats.reset();
    await shop.close();
    if (outputDir.existsSync()) outputDir.deleteSync(recursive: true);
  });

  Future<void> settle(WidgetTester tester, [int rounds = 12]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    await tester.pump();
  }

  Future<void> animated(WidgetTester tester) async {
    await settle(tester, 28);
    for (var i = 0; i < 20 && tester.binding.transientCallbackCount > 0; i++) {
      await settle(tester, 4);
    }
  }

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 1500 && !done(); i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(done(), isTrue, reason: 'timed out waiting');
    await settle(tester, 3);
  }

  Future<T> db<T extends Object>(
    WidgetTester tester,
    Future<T> Function() action,
  ) async {
    final result = await tester.runAsync(action);
    if (result == null) throw StateError('runAsync returned no result');
    return result;
  }

  Future<void> profitOn() async => FeatureGate.switchOn([Feature.profit]);

  Future<ProfitScenario> seed(WidgetTester tester) =>
      db(tester, () => ProfitScenario.seed(shop));

  Future<void> adminLockOn(WidgetTester tester) => db(tester, () async {
        final settings = SettingsRepository(shop.db);
        await PinRepository(settings).set(pin);
        await settings.setString(SettingsKeys.adminRequirePin, '1');
        return true;
      });

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    String locale = 'en',
  }) async {
    // A phone-shaped viewport, 600×1300 logical pixels.
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          databaseProvider.overrideWithValue(shop.database),
          appLocaleProvider
              .overrideWith(() => AppLocaleNotifier(Locale(locale))),
          nativeBridgeProvider.overrideWithValue(FakeNativeBridge()),
          secretKeyStoreProvider.overrideWithValue(shop.keyStore),
          outputDirectoryProvider.overrideWithValue(() async => outputDir),
          // "Today" is 28 November 2026: the chart ends with that month.
          profitClockProvider.overrideWithValue(() => ProfitScenario.today),
        ],
        child: MaterialApp(
          locale: Locale(locale),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: home,
        ),
      ),
    );
    await settle(tester);
  }

  Finder key(String name) => find.byKey(ValueKey(name));

  bool there(String name) => key(name).evaluate().isNotEmpty;

  String textOf(WidgetTester tester, String name) =>
      tester.widget<Text>(key(name)).data!;

  /// Every text under the widget keyed [name], in one string.
  String textsIn(WidgetTester tester, String name) => tester
      .widgetList<Text>(
        find.descendant(of: key(name), matching: find.byType(Text)),
      )
      .map((text) => text.data ?? '')
      .join(' | ');

  Finder verticalList() => find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      );

  Future<void> reach(WidgetTester tester, String name) async {
    await tester.scrollUntilVisible(
      key(name),
      150,
      scrollable: verticalList().first,
    );
    await tester.ensureVisible(key(name));
    await settle(tester, 4);
  }

  Future<void> tapKey(WidgetTester tester, String name) async {
    await tester.ensureVisible(key(name));
    await settle(tester, 2);
    await tester.tap(key(name));
    await animated(tester);
  }

  ProviderContainer containerOf(WidgetTester tester, Type screen) =>
      ProviderScope.containerOf(tester.element(find.byType(screen)));

  /// Puts [period] (first day, last day) on the screen of type [screen].
  Future<void> show(
    WidgetTester tester,
    Type screen,
    (DateTime, DateTime) period,
  ) async {
    containerOf(tester, screen)
        .read(statsPeriodProvider.notifier)
        .setCustomRange(period.$1, period.$2);
    await settle(tester, 24);
  }

  /// The statistics with the profit cards loaded, showing [period].
  Future<void> openStats(
    WidgetTester tester, {
    (DateTime, DateTime)? period,
    String locale = 'en',
  }) async {
    await pump(tester, const StatsScreen(), locale: locale);
    await statsLoaded(tester);
    await show(tester, StatsScreen, period ?? ProfitScenario.november);
    await statsLoaded(tester);
    await until(tester, () => there('stats-net-chart'));
  }

  /// The Profit screen with its overview loaded, showing [period].
  Future<void> openProfit(
    WidgetTester tester, {
    (DateTime, DateTime)? period,
    String locale = 'en',
  }) async {
    await pump(tester, const ProfitScreen(), locale: locale);
    await show(tester, ProfitScreen, period ?? ProfitScenario.november);
    await until(tester, () => there('profit-headline'));
    // The statistics the reports follow have finished too.
    final container = containerOf(tester, ProfitScreen);
    await until(tester, () => !container.read(statsReportProvider).isLoading);
  }

  final pinDialog = find.byKey(const ValueKey('pin-entry-dialog'));

  Future<void> enterPin(WidgetTester tester) async {
    expect(pinDialog, findsOneWidget);
    await tester.enterText(key('pin-entry-field'), pin);
    await tester.tap(key('pin-entry-ok'));
    await until(tester, () => pinDialog.evaluate().isEmpty);
    await animated(tester);
  }

  group('the statistics', () {
    testWidgets('reports off (every shop until it switches them on): no '
        'card, no chart, and nothing is read for them', (tester) async {
      await seed(tester);
      await pump(tester, const StatsScreen());
      await statsLoaded(tester);
      await show(tester, StatsScreen, ProfitScenario.november);
      await statsLoaded(tester);

      for (final name in ['stats-profit', 'stats-net-month', 'stats-net-chart']) {
        expect(find.byKey(ValueKey(name), skipOffstage: false), findsNothing,
            reason: name);
      }
      final container = containerOf(tester, StatsScreen);
      expect(container.read(periodProfitProvider.exists), isFalse);
      expect(container.read(netProfitMonthsProvider.exists), isFalse);
      // The sales figures are what they were.
      expect(textOf(tester, 'stats-total-value'), contains('51,000'));
    });

    testWidgets('reports on: the gross profit of the period with its margin '
        'and coverage, and this month\'s net profit', (tester) async {
      await seed(tester);
      await profitOn();
      await openStats(tester);

      await reach(tester, 'stats-profit');
      expect(textOf(tester, 'stats-profit-value'), contains('6,500'));
      expect(textOf(tester, 'stats-profit-margin'), 'Margin 13.0%');
      expect(
        textsIn(tester, 'stats-profit-coverage'),
        contains('Profit covers 98% of sales'),
      );
      expect(there('stats-profit-no-cost'), isFalse);

      await reach(tester, 'stats-net-month');
      // November: 6,500 − 3,000.
      expect(textOf(tester, 'stats-net-month-value'), contains('3,500'));
      expect(textOf(tester, 'stats-net-month-parts'), contains('6,500'));
      expect(textOf(tester, 'stats-net-month-parts'), contains('3,000'));

      // Another period changes the first card, never "this month".
      await show(tester, StatsScreen, ProfitScenario.october);
      await statsLoaded(tester);
      await reach(tester, 'stats-profit');
      expect(textOf(tester, 'stats-profit-value'), contains('2,000'));
      expect(there('stats-profit-coverage'), isFalse,
          reason: 'everything sold in October has a cost');
      await reach(tester, 'stats-net-month');
      expect(textOf(tester, 'stats-net-month-value'), contains('3,500'));
    });

    testWidgets('the chart: a profit stands on the line, a loss hangs below '
        'it; a tap names the month and its figures', (tester) async {
      await seed(tester);
      await profitOn();
      await openStats(tester);
      await reach(tester, 'stats-net-chart-value');

      final axis = tester.getRect(key('stats-net-axis'));
      final november = tester.getRect(key('stats-net-bar-11'));
      final october = tester.getRect(key('stats-net-bar-10'));
      expect(november.bottom, lessThanOrEqualTo(axis.top + 0.01));
      expect(october.top, greaterThanOrEqualTo(axis.bottom - 0.01));
      // 3,500 against 500: the bars are to scale.
      expect(november.height / october.height, closeTo(7, 0.2));
      // Twelve months, and no bar for a month without figures.
      for (var i = 0; i < 12; i++) {
        expect(key('stats-net-month-$i'), findsOneWidget);
      }
      for (var i = 0; i < 10; i++) {
        expect(key('stats-net-bar-$i'), findsNothing);
      }
      // Left to right in English: the oldest month first.
      expect(
        tester.getCenter(key('stats-net-month-0')).dx,
        lessThan(tester.getCenter(key('stats-net-month-11')).dx),
      );

      // This month is the one told until another is tapped.
      expect(textOf(tester, 'stats-net-chart-month'), 'November 2026');
      expect(textOf(tester, 'stats-net-chart-value'), contains('3,500'));

      await tapKey(tester, 'stats-net-month-10');
      expect(textOf(tester, 'stats-net-chart-month'), 'October 2026');
      // A loss carries its minus sign — colour is never the only signal.
      expect(textOf(tester, 'stats-net-chart-value'), contains('-500'));
      expect(textsIn(tester, 'stats-net-chart'), contains('2,500'));
    });

    testWidgets('in Arabic the months run from the right', (tester) async {
      await seed(tester);
      await profitOn();
      await openStats(tester, locale: 'ar');
      await reach(tester, 'stats-net-chart-value');
      expect(
        tester.getCenter(key('stats-net-month-0')).dx,
        greaterThan(tester.getCenter(key('stats-net-month-11')).dx),
      );
      final axis = tester.getRect(key('stats-net-axis'));
      expect(tester.getRect(key('stats-net-bar-10')).top,
          greaterThanOrEqualTo(axis.bottom - 0.01));
    });

    testWidgets('no cost anywhere: the card says what to do, and invents no '
        'profit', (tester) async {
      await db(tester, () async {
        await shop.sell([shop.sugar()], at: DateTime(2026, 11, 10, 12));
        return true;
      });
      await profitOn();
      await openStats(tester);
      await reach(tester, 'stats-profit');
      expect(there('stats-profit-no-cost'), isTrue);
      expect(there('stats-profit-value'), isFalse);
      expect(there('stats-profit-margin'), isFalse);
      expect(there('stats-profit-open'), isTrue);
    });

    testWidgets('"Profit report" opens the report on the same period',
        (tester) async {
      await seed(tester);
      await profitOn();
      await openStats(tester);
      await reach(tester, 'stats-profit-open');
      await tapKey(tester, 'stats-profit-open');
      await until(tester, () => there('profit-headline'));
      expect(find.byType(ProfitScreen), findsOneWidget);
      expect(textOf(tester, 'profit-gross'), contains('6,500'));
      expect(textOf(tester, 'profit-net'), contains('3,500'));
    });

    testWidgets('archived days are in the figures and the screen says so',
        (tester) async {
      await seed(tester);
      await db(tester, () async {
        await ProfitScenario.archiveSeptember(shop);
        return true;
      });
      await profitOn();
      await openStats(
        tester,
        period: (DateTime(2026, 9), DateTime(2026, 9, 30)),
      );
      expect(there('stats-archived-note'), isTrue);
      expect(
        textsIn(tester, 'stats-archived-note'),
        contains('Includes archived days'),
      );
      // 100,000 sold, 5,000 returned.
      expect(textOf(tester, 'stats-total-value'), contains('95,000'));
      await reach(tester, 'stats-profit');
      expect(textOf(tester, 'stats-profit-value'), contains('28,000'));

      await tester.drag(verticalList().first, const Offset(0, 5000));
      await show(tester, StatsScreen, ProfitScenario.november);
      await statsLoaded(tester);
      expect(there('stats-archived-note'), isFalse);
    });
  });

  group('the profit screen', () {
    testWidgets('the overview: net sales, cost, gross profit, expenses, net '
        'profit, coverage; the days, the kinds, the most profitable',
        (tester) async {
      await seed(tester);
      await profitOn();
      await openProfit(tester);

      expect(textOf(tester, 'profit-net-sales'), contains('51,000'));
      expect(textOf(tester, 'profit-cogs'), contains('43,500'));
      expect(textOf(tester, 'profit-gross'), contains('6,500'));
      expect(textOf(tester, 'profit-expenses'), contains('3,000'));
      expect(textOf(tester, 'profit-net'), contains('3,500'));
      expect(textsIn(tester, 'profit-headline'), contains('Margin 13.0%'));
      expect(
        textsIn(tester, 'profit-coverage'),
        'Profit covers 98% of sales. Items without a cost are left out.',
      );
      expect(there('profit-no-cost'), isFalse);
      expect(there('profit-archived'), isFalse);

      // Three days did something; the day of the return lost 2,000.
      expect(textsIn(tester, 'profit-buckets'), startsWith('By day'));
      expect(textsIn(tester, 'profit-bucket-2026-11-10'), contains('3,500'));
      expect(textsIn(tester, 'profit-bucket-2026-11-12'), contains('5,000'));
      expect(textsIn(tester, 'profit-bucket-2026-11-15'), contains('-2,000'));
      expect(there('profit-bucket-2026-11-11'), isFalse);

      await reach(tester, 'profit-kind-GOODS');
      expect(textsIn(tester, 'profit-kind-GOODS'), startsWith('Goods'));
      expect(textsIn(tester, 'profit-kind-GOODS'), contains('1,500'));
      expect(textsIn(tester, 'profit-kind-GOODS'),
          contains('profit covers 93% of its sales'));
      expect(textsIn(tester, 'profit-kind-SERVICE'),
          startsWith('Card / service'));
      expect(textsIn(tester, 'profit-kind-SERVICE'), contains('5,000'));

      await reach(tester, 'profit-top-p${shop.teaId}');
      final top = textsIn(tester, 'profit-most-profitable');
      expect(top.indexOf('ADSL'), lessThan(top.indexOf('Sugar')));
      expect(top.indexOf('Sugar'), lessThan(top.indexOf('Tea')));
      expect(top, isNot(contains('Bag')));
    });

    testWidgets('products: every product sold, "cost unknown" marked and '
        'last; the order follows the chip', (tester) async {
      await seed(tester);
      await profitOn();
      await openProfit(tester);
      await tapKey(tester, 'profit-section-products');
      await until(tester, () => there('profit-products'));

      List<double> tops() => [
            for (final row in [
              'p${shop.packageId}',
              'p${shop.sugarId}',
              'p${shop.teaId}',
              'nbag',
            ])
              tester.getTopLeft(key('profit-products-$row')).dy,
          ];
      // ADSL 5,000 · sugar 2,000 · tea −500 · the bag.
      var order = tops();
      expect(order, orderedEquals([...order]..sort()));
      expect(textsIn(tester, 'profit-products-p${shop.sugarId}'),
          'Sugar | Sales 8,000 ل.س · Cost 6,000 ل.س · Margin 25.0% | 2,000 ل.س');
      expect(textsIn(tester, 'profit-products-p${shop.teaId}'),
          contains('-500'));
      expect(textsIn(tester, 'profit-products-nbag'),
          'Bag | Sales 1,000 ل.س | Cost unknown');

      // By margin: sugar 25 % is ahead of ADSL 14.3 %.
      await tapKey(tester, 'profit-sort-margin');
      await settle(tester, 12);
      order = tops();
      expect(order[1], lessThan(order[0]));
      expect(order[0], lessThan(order[2]));
      expect(order[2], lessThan(order[3]));
    });

    testWidgets('customers, and what was sold below cost — a tap opens the '
        'invoice', (tester) async {
      final scenario = await seed(tester);
      await profitOn();
      await openProfit(tester);

      await tapKey(tester, 'profit-section-customers');
      await until(tester, () => there('profit-customers'));
      expect(
        textsIn(tester, 'profit-customers-c${shop.ahmad}'),
        'Ahmad | Sales 46,000 ل.س · Cost 38,500 ل.س · Margin 16.3% | 7,500 ل.س',
      );

      await tapKey(tester, 'profit-section-belowCost');
      await until(tester, () => there('profit-below-hint'));
      final line = textsIn(tester, 'profit-below-1');
      expect(line, startsWith('Tea'));
      expect(line, contains('Invoice no. ${scenario.b.invoiceNo}'));
      expect(line, contains('Earned 4,000'));
      expect(line, contains('Cost 5,000'));
      expect(line, endsWith('Loss 1,000 ل.س'));
      expect(there('profit-below-2'), isFalse);

      await tapKey(tester, 'profit-below-1');
      await until(tester, () => there('archive-invoice-total'));
      expect(find.byType(InvoiceDetailScreen), findsOneWidget);
      expect(textOf(tester, 'archive-invoice-total'), contains('5,000'));
    });

    testWidgets('a period nothing was sold in, and a shop without costs',
        (tester) async {
      await db(tester, () async {
        await shop.sell([shop.sugar()], at: DateTime(2026, 11, 10, 12));
        await ProfitScenario.spend(shop, 3000, DateTime(2026, 11, 5));
        return true;
      });
      await profitOn();
      await openProfit(tester);
      // Sales, no cost: no gross profit is shown, and the expenses still
      // count.
      expect(textOf(tester, 'profit-net-sales'), contains('8,000'));
      expect(there('profit-gross'), isFalse);
      expect(there('profit-cogs'), isFalse);
      expect(there('profit-no-cost'), isTrue);
      expect(there('profit-coverage'), isFalse);
      expect(textOf(tester, 'profit-net'), contains('-3,000'));

      await tapKey(tester, 'profit-section-belowCost');
      await until(tester, () => there('profit-below-none'));
      expect(
        textOf(tester, 'profit-below-none'),
        'Nothing was sold below its cost in this period.',
      );

      await tapKey(tester, 'profit-section-overview');
      await show(tester, ProfitScreen, (DateTime(2026, 8), DateTime(2026, 8, 31)));
      await until(tester, () => there('profit-headline'));
      expect(find.text('No sales in this period'), findsOneWidget);
      expect(there('profit-buckets'), isFalse);
    });

    testWidgets('behind "PIN to open settings, archive and statistics": '
        'locked until the PIN, and nothing is read before it',
        (tester) async {
      await seed(tester);
      await adminLockOn(tester);
      await profitOn();
      await pump(tester, const ProfitScreen());
      await settle(tester, 12);

      expect(there('admin-locked'), isTrue);
      expect(find.byKey(const ValueKey('profit-headline'), skipOffstage: false),
          findsNothing);
      final container = containerOf(tester, ProfitScreen);
      expect(container.read(profitReportProvider.exists), isFalse);

      await tester.tap(key('admin-unlock'));
      await animated(tester);
      await enterPin(tester);
      await show(tester, ProfitScreen, ProfitScenario.november);
      await until(tester, () => there('profit-headline'));
      expect(textOf(tester, 'profit-gross'), contains('6,500'));

      // The session locks: the figures are gone from the screen.
      container.read(adminUnlockedProvider.notifier).lock();
      await settle(tester, 6);
      expect(there('admin-locked'), isTrue);
      expect(key('profit-gross'), findsNothing);
      await until(tester, () => !container.read(statsReportProvider).isLoading);
    });
  });

  group('the profit of an invoice', () {
    Future<void> openInvoice(WidgetTester tester, int invoiceId) async {
      await pump(tester, InvoiceDetailScreen(invoiceId: invoiceId));
      await until(tester, () => there('archive-invoice-total'));
    }

    Future<void> showProfit(WidgetTester tester) async {
      await reach(tester, 'invoice-profit-show');
      await tapKey(tester, 'invoice-profit-show');
    }

    testWidgets('reports off: the invoice has no profit tile',
        (tester) async {
      final scenario = await seed(tester);
      await openInvoice(tester, scenario.a.id!);
      expect(find.byKey(const ValueKey('invoice-profit'), skipOffstage: false),
          findsNothing);
      expect(
        find.byKey(const ValueKey('invoice-profit-show'), skipOffstage: false),
        findsNothing,
      );
    });

    testWidgets('collapsed until asked for; then net sales, cost, profit and '
        'margin, net of what was returned', (tester) async {
      final scenario = await seed(tester);
      await profitOn();
      await openInvoice(tester, scenario.a.id!);

      await reach(tester, 'invoice-profit-show');
      expect(find.text('Show profit'), findsOneWidget);
      expect(there('invoice-profit-gross'), isFalse);
      expect(
        ProviderScope.containerOf(tester.element(key('invoice-profit')))
            .read(invoiceProfitProvider(scenario.a.id!).exists),
        isFalse,
        reason: 'nothing is read while it is collapsed',
      );

      await showProfit(tester);
      await until(tester, () => there('invoice-profit-gross'));
      expect(pinDialog, findsNothing);
      // 19,000 at a cost of 14,500, less the kilo of sugar that came back.
      expect(textOf(tester, 'invoice-profit-net-sales'), contains('11,000'));
      expect(textOf(tester, 'invoice-profit-cost'), contains('8,500'));
      expect(textOf(tester, 'invoice-profit-gross'), contains('2,500'));
      expect(textsIn(tester, 'invoice-profit'), contains('Margin 22.7%'));
      expect(
        textsIn(tester, 'invoice-profit-after-returns'),
        'After what was returned from it.',
      );
      expect(there('invoice-profit-unknown-lines'), isFalse);

      await tapKey(tester, 'invoice-profit-hide');
      expect(there('invoice-profit-gross'), isFalse);
      expect(there('invoice-profit-show'), isTrue);
    });

    testWidgets('a loss, and a line without a cost beside lines with one',
        (tester) async {
      final scenario = await seed(tester);
      await profitOn();
      await openInvoice(tester, scenario.b.id!);
      await showProfit(tester);
      await until(tester, () => there('invoice-profit-gross'));
      expect(textOf(tester, 'invoice-profit-net-sales'), contains('5,000'));
      expect(textOf(tester, 'invoice-profit-gross'), contains('-1,000'));
      expect(
        textsIn(tester, 'invoice-profit-unknown-lines'),
        '1 line without a cost is left out',
      );
      expect(there('invoice-profit-after-returns'), isFalse);
    });

    testWidgets('with the admin PIN on: "Show profit" asks for it; backing '
        'out shows nothing; a session that locks folds it away',
        (tester) async {
      final scenario = await seed(tester);
      await adminLockOn(tester);
      await profitOn();
      await openInvoice(tester, scenario.a.id!);

      await showProfit(tester);
      expect(pinDialog, findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await animated(tester);
      expect(there('invoice-profit-gross'), isFalse);
      expect(there('invoice-profit-show'), isTrue);

      await showProfit(tester);
      await enterPin(tester);
      await until(tester, () => there('invoice-profit-gross'));
      expect(textOf(tester, 'invoice-profit-gross'), contains('2,500'));

      ProviderScope.containerOf(tester.element(key('invoice-profit')))
          .read(adminUnlockedProvider.notifier)
          .lock();
      await settle(tester, 6);
      expect(there('invoice-profit-gross'), isFalse);
      expect(there('invoice-profit-show'), isTrue);
    });

    testWidgets('an invoice from before 1.2.0 says it has no cost data; a '
        'voided one that it made nothing', (tester) async {
      final scenario = await seed(tester);
      final old = await db(tester, () async {
        final id = await insertInvoice(shop.db, invoiceNo: 900);
        await insertInvoiceItem(shop.db, invoiceId: id, productId: shop.sugarId);
        await shop.corrections.voidInvoice(scenario.c.id!, reason: 'mistake');
        return id;
      });
      await profitOn();

      await openInvoice(tester, old);
      await showProfit(tester);
      await until(tester, () => there('invoice-profit-no-data'));
      expect(
        textOf(tester, 'invoice-profit-no-data'),
        'No cost data: this invoice was saved before profit was tracked.',
      );
      expect(there('invoice-profit-gross'), isFalse);

      await openInvoice(tester, scenario.c.id!);
      await showProfit(tester);
      await until(tester, () => there('invoice-profit-voided'));
      expect(textOf(tester, 'invoice-profit-voided'),
          'A voided invoice makes no profit.');
      expect(there('invoice-profit-gross'), isFalse);
      expect(there('invoice-profit-net-sales'), isFalse);
    });
  });

  group('in the three languages', () {
    for (final language in ['ar', 'en', 'tr']) {
      final l10n = lookupAppLocalizations(Locale(language));

      /// 6,500 the way [language] writes it.
      String number(int value) =>
          formatMinor(value, decimals: 0, locale: language);

      testWidgets('$language: the profit screen', (tester) async {
        await seed(tester);
        await profitOn();
        await openProfit(tester, locale: language);

        expect(find.text(l10n.profitTitle), findsOneWidget);
        for (final label in [
          l10n.profitSectionOverview,
          l10n.profitSectionProducts,
          l10n.profitSectionCustomers,
          l10n.profitSectionBelowCost,
          l10n.profitNetSales,
          l10n.profitNetSalesHint,
          l10n.profitCogs,
          l10n.profitGross,
          l10n.profitExpenses,
          l10n.profitNet,
          l10n.profitNetHint,
          l10n.profitByDay,
        ]) {
          expect(find.text(label), findsOneWidget, reason: label);
        }
        expect(textOf(tester, 'profit-gross'), contains(number(6500)));
        expect(textOf(tester, 'profit-net'), contains(number(3500)));
        expect(
          textsIn(tester, 'profit-coverage'),
          l10n.profitCoverage(l10n.percentValue(number(98))),
        );
        expect(
          textsIn(tester, 'profit-headline'),
          contains(l10n.profitMarginValue(
            l10n.percentValue(formatMinor(130, decimals: 1, locale: language)),
          )),
        );

        await tapKey(tester, 'profit-section-products');
        await until(tester, () => there('profit-products'));
        // (In English and Turkish the first chip reads like the title.)
        for (final (chip, label) in [
          ('profit', l10n.profitSortProfit),
          ('margin', l10n.profitSortMargin),
          ('sales', l10n.profitSortSales),
        ]) {
          expect(
            find.descendant(
              of: key('profit-sort-$chip'),
              matching: find.text(label),
            ),
            findsOneWidget,
            reason: label,
          );
        }
        expect(textsIn(tester, 'profit-products-nbag'),
            endsWith(l10n.profitCostUnknown));

        await tapKey(tester, 'profit-section-belowCost');
        await until(tester, () => there('profit-below-hint'));
        expect(textOf(tester, 'profit-below-hint'), l10n.profitBelowCostHint);
        expect(textsIn(tester, 'profit-below-1'),
            contains(l10n.profitBelowLoss('${number(1000)} ل.س')));
      });

      testWidgets('$language: the statistics cards and the invoice tile',
          (tester) async {
        final scenario = await seed(tester);
        await profitOn();
        await openStats(tester, locale: language);
        await reach(tester, 'stats-profit');
        expect(textsIn(tester, 'stats-profit'), contains(l10n.profitGross));
        expect(textsIn(tester, 'stats-profit'),
            contains(l10n.profitOpenReport));
        expect(textOf(tester, 'stats-profit-value'), contains(number(6500)));
        await reach(tester, 'stats-net-chart-value');
        final chart = textsIn(tester, 'stats-net-chart');
        expect(chart, contains(l10n.profitChartTitle));
        expect(chart, contains(l10n.profitChartHint));
        expect(chart, contains(l10n.profitNet));
        expect(textsIn(tester, 'stats-net-month'),
            contains(l10n.profitMonthNetTitle));

        await pump(
          tester,
          InvoiceDetailScreen(invoiceId: scenario.b.id!),
          locale: language,
        );
        await until(tester, () => there('archive-invoice-total'));
        await reach(tester, 'invoice-profit-show');
        expect(find.text(l10n.profitInvoiceShow), findsOneWidget);
        await tapKey(tester, 'invoice-profit-show');
        await until(tester, () => there('invoice-profit-gross'));
        expect(textsIn(tester, 'invoice-profit'),
            contains(l10n.profitInvoiceTitle));
        expect(
          textsIn(tester, 'invoice-profit-unknown-lines'),
          l10n.profitInvoiceUnknownLines(1, number(1)),
        );
        expect(textOf(tester, 'invoice-profit-gross'),
            contains(number(-1000)));
      });
    }
  });
}
