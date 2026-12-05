import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/money/money_format.dart';
import 'package:souqi/core/platform/report_platform.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/domain/models/expense.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/features/customers/customers_providers.dart';
import 'package:souqi/features/daily_summary/daily_summary_screen.dart';
import 'package:souqi/features/daily_summary/daily_summary_settings.dart';
import 'package:souqi/features/daily_summary/daily_summary_settings_section.dart';
import 'package:souqi/features/debts/report/report_launch.dart';
import 'package:souqi/features/debts/report/report_providers.dart';
import 'package:souqi/features/debts/report/report_settings.dart';
import 'package:souqi/features/invoice/invoice_output.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/settings/settings_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/correction_test_kit.dart';
import 'invoice_test_utils.dart';
import 'report_test_utils.dart';

/// THE DAILY SUMMARY ON SCREEN: the summary page (its figures, the day
/// before and after, sharing as text and as a picture, the PIN in front of
/// it, opening it from the notification) and its section of the settings
/// (on/off with the PIN and the audit log, the shared time, "Open today's
/// summary", hidden without the license feature and in demo mode).
///
/// The shop, in pounds; sugar costs 6,000 a kilo, tea has no cost:
/// - 24 November: 1 tea for 3,000 in cash.
/// - 25 November (TODAY, it is 20:00): A — 2 kg sugar and 2 tea for 22,000
///   in cash; B — Ahmad, 1 kg sugar for 8,000 with 3,000 paid; Ahmad pays
///   2,000 in cash; 1 tea of A comes back for 3,000 in cash; 1,000 leaves
///   the drawer for an expense.
///
/// Sales 30,000 · returns 3,000 · net 27,000 · 2 invoices · expenses 1,000.
/// Cash: 25,000 − 3,000 − 1,000 + 2,000 = 23,000. New debt 5,000, collected
/// 2,000. Top: sugar 24,000, tea 3,000. Profit: 24,000 of the 27,000 has a
/// cost of 18,000 → 6,000 (margin 25 %, covering 89 %).
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late TestShop shop;
  late FakeNativeBridge bridge;
  late FakeReportPlatform platform;
  late Directory outputDir;
  late DateTime now;
  late String label;
  var demo = false;

  String m(int minor) =>
      formatMinor(minor, decimals: 0, locale: 'en', symbol: label);

  setUp(() async {
    shop = await TestShop.open();
    bridge = FakeNativeBridge();
    platform = FakeReportPlatform();
    outputDir = await Directory.systemTemp.createTemp('souqi-summary-ui-');
    now = DateTime(2026, 11, 25, 20);
    demo = false;
    final symbol = (await shop.db.query('currencies',
            columns: ['symbol'], where: 'code = ?', whereArgs: ['SYP']))
        .single['symbol'] as String?;
    label = symbol == null || symbol.isEmpty ? 'SYP' : symbol;

    await shop.db.update(
      'products',
      {'cost_minor': 6000, 'cost_currency_code': 'SYP'},
      where: 'id = ?',
      whereArgs: [shop.sugarId],
    );
    await shop.sell([shop.tea()], at: DateTime(2026, 11, 24, 12));
    final a = await shop.sell(
      [shop.sugar(qty: 2000), shop.tea(qty: 2000)],
      at: DateTime(2026, 11, 25, 10),
    );
    await shop.sell(
      [shop.sugar()],
      customer: true,
      paid: 3000,
      at: DateTime(2026, 11, 25, 11),
    );
    await shop.debts.recordPayment(
      customerId: shop.ahmad,
      amountMinor: 2000,
      currencyCode: 'SYP',
      currencyDecimals: 0,
      baseCode: 'SYP',
      baseDecimals: 0,
      at: DateTime(2026, 11, 25, 12),
    );
    await shop.corrections.saveReturn(
      ReturnDraft(
        invoiceId: a.id!,
        lines: [
          ReturnLineRequest(
            invoiceItemId: a.items[1].id!,
            qtyThousandths: 1000,
          ),
        ],
      ),
      now: DateTime(2026, 11, 25, 13),
    );
    final expenses = ExpenseRepository(shop.db);
    await expenses.add(ExpenseDraft(
      categoryId: (await expenses.categories()).first.id!,
      amountMinor: 1000,
      currencyCode: 'SYP',
      spentAt: DateTime(2026, 11, 25, 14),
      fromDrawer: true,
    ));
  });

  tearDown(() async {
    FeatureGate.reset();
    RegionFormats.reset();
    await shop.close();
    if (outputDir.existsSync()) await outputDir.delete(recursive: true);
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

  Future<void> store(WidgetTester tester, Map<String, String> values) =>
      db(tester, () async {
        await SettingsRepository(shop.db).setMany(values);
        return true;
      });

  Future<void> setPin(WidgetTester tester) => db(tester, () async {
        await PinRepository(SettingsRepository(shop.db)).set('2580');
        return true;
      });

  Future<Map<String, String>> stored(WidgetTester tester) =>
      db(tester, () => SettingsRepository(shop.db).getAll());

  Future<List<String>> audit(WidgetTester tester) => db(tester, () async {
        final rows = await shop.db.query('audit_log', orderBy: 'id');
        return [
          for (final row in rows)
            if ((row['action'] as String).startsWith('DAILY_SUMMARY'))
              row['action'] as String,
        ];
      });

  List<Override> overrides(String locale) => [
        databaseProvider.overrideWithValue(shop.database),
        appLocaleProvider.overrideWith(() => AppLocaleNotifier(Locale(locale))),
        platformBridgeProvider.overrideWithValue(bridge),
        reportPlatformProvider.overrideWithValue(platform),
        outputDirectoryProvider.overrideWithValue(() async => outputDir),
        clockProvider.overrideWithValue(() => now),
        demoModeProvider.overrideWithValue(demo),
      ];

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    String locale = 'en',
  }) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(600, 1500) * 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: overrides(locale),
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
    await settle(tester, 20);
  }

  Finder key(String value) => find.byKey(ValueKey(value));

  Finder inside(String block, String text) =>
      find.descendant(of: key(block), matching: find.text(text));

  /// "label … value" on one line of [block].
  void expectLine(String block, String name, String value) {
    final row = find.ancestor(
      of: inside(block, name),
      matching: find.byType(Row),
    );
    expect(row, findsOneWidget, reason: '$name in $block');
    expect(
      find.descendant(of: row, matching: find.text(value)),
      findsOneWidget,
      reason: '$name should read $value',
    );
  }

  String dayLabel(WidgetTester tester) =>
      tester.widget<Text>(key('daily-summary-day')).data!;

  String expectedCash(WidgetTester tester) =>
      tester.widget<Text>(key('daily-summary-expected-cash')).data!;

  Widget host(Future<void> Function(BuildContext context) action) => Scaffold(
        appBar: AppBar(actions: const [DailySummaryAction()]),
        body: Center(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => action(context),
              child: const Text('go'),
            ),
          ),
        ),
      );

  Future<void> enterPin(WidgetTester tester) async {
    await tester.enterText(key('pin-entry-field'), '2580');
    await tester.tap(key('pin-entry-ok'));
    await animated(tester);
  }

  group('the summary page', () {
    testWidgets('today\'s figures, block by block', (tester) async {
      await pump(tester, const DailySummaryScreen());
      expect(dayLabel(tester), startsWith('Today · '));
      expect(key('daily-summary-empty'), findsNothing);

      expectLine('daily-summary-sales', 'Sales', m(30000));
      expectLine('daily-summary-sales', 'Returns', m(3000));
      expectLine('daily-summary-sales', 'Net sales', m(27000));
      expectLine('daily-summary-sales', 'Invoices', '2');
      expectLine('daily-summary-sales', 'Expenses', m(1000));
      // The profit reports are off: not a word about profit.
      expect(find.text('Gross profit'), findsNothing);
      expect(find.textContaining('Margin'), findsNothing);

      expect(expectedCash(tester), m(23000));
      expect(inside('daily-summary-cash', 'Expected cash in drawer'),
          findsOneWidget);
      expectLine('daily-summary-cash', 'Cash sales', m(25000));
      expectLine('daily-summary-cash', 'Debt payments in cash', m(2000));
      expectLine('daily-summary-cash', 'Cash refunds', m(-3000));
      expectLine('daily-summary-cash', 'Expenses from the drawer', m(-1000));

      expectLine('daily-summary-debts', 'New debt', m(5000));
      expectLine('daily-summary-debts', 'Payments collected', m(2000));

      expect(inside('daily-summary-top', 'Top products'), findsOneWidget);
      expectLine('daily-summary-top', 'Sugar', m(24000));
      expectLine('daily-summary-top', 'Tea', m(3000));
      expect(tester.takeException(), isNull);
    });

    testWidgets('with the profit reports on: the profit, its margin and what '
        'it covers', (tester) async {
      FeatureGate.switchOn([Feature.profit]);
      await pump(tester, const DailySummaryScreen());
      expectLine('daily-summary-sales', 'Gross profit', m(6000));
      expect(inside('daily-summary-sales', 'Margin 25%'), findsOneWidget);
      expect(
        inside('daily-summary-sales', 'Profit covers 89% of sales'),
        findsOneWidget,
      );
    });

    testWidgets('without the debt ledger its block is not there',
        (tester) async {
      FeatureGate.applyWithout([Feature.debt]);
      // A day with nothing in the ledger.
      now = DateTime(2026, 11, 24, 20);
      await pump(tester, const DailySummaryScreen());
      expect(expectedCash(tester), m(3000));
      expect(key('daily-summary-debts'), findsNothing);
    });

    testWidgets('the day before and the day after', (tester) async {
      await pump(tester, const DailySummaryScreen());
      // Tomorrow has no summary yet.
      expect(
        tester.widget<IconButton>(key('daily-summary-next')).onPressed,
        isNull,
      );

      await tester.tap(key('daily-summary-previous'));
      await settle(tester, 20);
      expect(dayLabel(tester), isNot(contains('Today')));
      expect(dayLabel(tester), contains('24'));
      expectLine('daily-summary-sales', 'Sales', m(3000));
      expectLine('daily-summary-sales', 'Invoices', '1');
      expect(expectedCash(tester), m(3000));
      expectLine('daily-summary-top', 'Tea', m(3000));

      // A day on which nothing happened says so, with zeros under it.
      await tester.tap(key('daily-summary-previous'));
      await settle(tester, 20);
      expect(key('daily-summary-empty'), findsOneWidget);
      expect(find.text('No sales on this day'), findsOneWidget);
      expect(expectedCash(tester), m(0));
      expect(key('daily-summary-top'), findsNothing);

      await tester.tap(key('daily-summary-next'));
      await settle(tester, 20);
      await tester.tap(key('daily-summary-next'));
      await settle(tester, 20);
      expect(dayLabel(tester), startsWith('Today · '));
      expect(expectedCash(tester), m(23000));
      expect(
        tester.widget<IconButton>(key('daily-summary-next')).onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('"Share as text" hands the summary to the share sheet — and '
        'sends nothing by itself', (tester) async {
      await store(tester, {SettingsKeys.shopName: 'Al Noor'});
      await pump(tester, const DailySummaryScreen());
      expect(bridge.sharedTexts, isEmpty);

      await tester.tap(key('daily-summary-share'));
      await animated(tester);
      await tester.tap(key('daily-summary-share-text'));
      await until(tester, () => bridge.sharedTexts.isNotEmpty);

      final shared = bridge.sharedTexts.single;
      expect(shared.package, isNull, reason: 'the owner picks the app');
      final lines = shared.text.split('\n');
      expect(lines.first, 'Al Noor — Daily summary');
      expect(lines[1], '2026/11/25');
      expect(lines, contains('Sales: ${m(30000)}'));
      expect(lines, contains('Net sales: ${m(27000)}'));
      expect(lines, contains('Expected cash in drawer: ${m(23000)}'));
      expect(lines, contains('New debt: ${m(5000)}'));
      expect(lines, contains('1. Sugar — ${m(24000)}'));
      // Nothing else left the app.
      expect(bridge.shared, isEmpty);
      expect(bridge.whatsAppSends, isEmpty);
      expect(bridge.chats, isEmpty);
    });

    testWidgets('"Share as image" renders the summary and hands the picture '
        'to the share sheet', (tester) async {
      await pump(tester, const DailySummaryScreen());
      await tester.tap(key('daily-summary-share'));
      await animated(tester);
      await tester.tap(key('daily-summary-share-image'));
      await until(tester, () => bridge.shared.isNotEmpty);

      final shared = bridge.shared.single;
      expect(shared.mimeType, 'image/png');
      expect(shared.path, endsWith('summary-20261125.png'));
      expect(File(shared.path).lengthSync(), greaterThan(1000));
      expect(shared.text, contains('2026/11/25'));
      expect(bridge.whatsAppSends, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('sharing the day shown, not always today', (tester) async {
      await pump(tester, const DailySummaryScreen());
      await tester.tap(key('daily-summary-previous'));
      await settle(tester, 20);
      await tester.tap(key('daily-summary-share'));
      await animated(tester);
      await tester.tap(key('daily-summary-share-text'));
      await until(tester, () => bridge.sharedTexts.isNotEmpty);
      final lines = bridge.sharedTexts.single.text.split('\n');
      expect(lines[1], '2026/11/24');
      expect(lines, contains('Sales: ${m(3000)}'));
    });

    testWidgets('in Turkish and in Arabic it speaks the app language',
        (tester) async {
      await pump(tester, const DailySummaryScreen(), locale: 'tr');
      expect(find.text('Günlük özet'), findsOneWidget);
      expect(dayLabel(tester), 'Bugün · 25.11.2026');
      expect(inside('daily-summary-cash', 'Kasada beklenen nakit'),
          findsOneWidget);
      expect(inside('daily-summary-sales', 'Net satış'), findsOneWidget);

      await pump(tester, const DailySummaryScreen(), locale: 'ar');
      expect(find.text('الملخص اليومي'), findsOneWidget);
      expect(dayLabel(tester), startsWith('اليوم · '));
      expect(inside('daily-summary-cash', 'النقد المتوقع في الصندوق'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the ways in', () {
    testWidgets('with "PIN to open settings, archive and statistics" on, the '
        'summary is behind the PIN', (tester) async {
      await setPin(tester);
      await store(tester, {SettingsKeys.adminRequirePin: '1'});
      await pump(tester, host(openDailySummary));

      await tester.tap(find.text('go'));
      await animated(tester);
      expect(key('pin-entry-dialog'), findsOneWidget);
      expect(find.byType(DailySummaryScreen), findsNothing);
      // Backed out: nothing is shown.
      await tester.tap(find.text('Cancel'));
      await animated(tester);
      expect(find.byType(DailySummaryScreen), findsNothing);

      await tester.tap(find.text('go'));
      await animated(tester);
      await enterPin(tester);
      await settle(tester, 20);
      expect(find.byType(DailySummaryScreen), findsOneWidget);
      expect(expectedCash(tester), m(23000));
    });

    testWidgets('without that setting it opens at once', (tester) async {
      await setPin(tester);
      await pump(tester, host(openDailySummary));
      await tester.tap(find.text('go'));
      await animated(tester);
      expect(key('pin-entry-dialog'), findsNothing);
      expect(find.byType(DailySummaryScreen), findsOneWidget);
    });

    testWidgets('the app-bar button opens today\'s summary', (tester) async {
      await pump(tester, host((_) async {}));
      await tester.tap(key('daily-summary-open'));
      await animated(tester);
      expect(find.byType(DailySummaryScreen), findsOneWidget);
      expect(dayLabel(tester), startsWith('Today · '));
    });

    testWidgets('a tap on the notification opens the day it told — last '
        'night\'s, the next morning', (tester) async {
      now = DateTime(2026, 11, 26, 8);
      await pump(
        tester,
        host((context) =>
            handleReportLaunch(context, ReportLaunchAction.openSummary)),
      );
      await tester.tap(find.text('go'));
      await animated(tester);
      await settle(tester, 20);
      expect(find.byType(DailySummaryScreen), findsOneWidget);
      expect(dayLabel(tester), isNot(contains('Today')));
      expect(dayLabel(tester), contains('25'));
      expect(expectedCash(tester), m(23000));
      // Today is one tap away.
      await tester.tap(key('daily-summary-next'));
      await settle(tester, 20);
      expect(dayLabel(tester), startsWith('Today · '));
      expect(key('daily-summary-empty'), findsOneWidget);
    });

    testWidgets('a tap on the notification in the evening opens today',
        (tester) async {
      now = DateTime(2026, 11, 25, 22, 1);
      await pump(
        tester,
        host((context) =>
            handleReportLaunch(context, ReportLaunchAction.openSummary)),
      );
      await tester.tap(find.text('go'));
      await animated(tester);
      await settle(tester, 20);
      expect(dayLabel(tester), startsWith('Today · '));
    });

    testWidgets('the notification\'s tap asks for the PIN too',
        (tester) async {
      await setPin(tester);
      await store(tester, {SettingsKeys.adminRequirePin: '1'});
      await pump(
        tester,
        host((context) =>
            handleReportLaunch(context, ReportLaunchAction.openSummary)),
      );
      await tester.tap(find.text('go'));
      await animated(tester);
      expect(key('pin-entry-dialog'), findsOneWidget);
      expect(find.byType(DailySummaryScreen), findsNothing);
      await enterPin(tester);
      await settle(tester, 20);
      expect(find.byType(DailySummaryScreen), findsOneWidget);
    });

    testWidgets('a license without the daily summary: no button, no page — '
        'not even from an old notification', (tester) async {
      FeatureGate.applyWithout([Feature.dailySummary]);
      await pump(tester, host(openDailySummary));
      expect(key('daily-summary-open'), findsNothing);
      await tester.tap(find.text('go'));
      await animated(tester);
      expect(find.byType(DailySummaryScreen), findsNothing);

      await pump(
        tester,
        host((context) =>
            handleReportLaunch(context, ReportLaunchAction.openSummary)),
      );
      await tester.tap(find.text('go'));
      await animated(tester);
      expect(find.byType(DailySummaryScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('the section of the settings', () {
    const section = Scaffold(
      body: SingleChildScrollView(child: DailySummarySettingsSection()),
    );
    final toggle = key('setting-daily-summary');

    bool isOn(WidgetTester tester) =>
        tester.widget<SwitchListTile>(toggle).value;

    testWidgets('off until the owner turns it on', (tester) async {
      await pump(tester, section);
      expect(key('setting-daily-summary-section'), findsOneWidget);
      expect(isOn(tester), isFalse);
      expect(find.text('Daily summary notification'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
      expect(key('setting-daily-summary-time'), findsNothing);
      // The summary itself needs no notification.
      expect(key('setting-daily-summary-open'), findsOneWidget);
      expect(platform.schedules, isEmpty);
    });

    testWidgets('turning it on: saved, planned at the shared time, the '
        'permission asked, logged', (tester) async {
      await pump(tester, section);
      await tester.tap(toggle);
      await until(tester, () => platform.schedules.isNotEmpty);

      final settings = DailySummarySettings.fromMap(await stored(tester));
      expect(settings.enabled, isTrue);
      expect(settings.enabledAt!.isAtSameMomentAs(now), isTrue);
      expect(platform.schedules.single, (minute: 22 * 60, replace: true));
      expect(bridge.notificationRequests, 1);
      expect(await audit(tester), ['DAILY_SUMMARY_ON']);

      await settle(tester, 12);
      expect(isOn(tester), isTrue);
      expect(find.text('Every day at 10:00 PM: sales and cash'),
          findsOneWidget);
      expect(key('setting-daily-summary-time'), findsOneWidget);
      expect(
        find.text('The lock screen shows only the title. Nothing is sent '
            'anywhere.'),
        findsOneWidget,
      );
      // Exempt from battery optimization already: nothing more is asked.
      expect(key('debt-report-battery-dialog'), findsNothing);
      // The debt report itself was not turned on by it.
      expect(DebtReportSettings.fromMap(await stored(tester)).enabled, isFalse);
    });

    testWidgets('with the profit reports on the setting says so',
        (tester) async {
      FeatureGate.switchOn([Feature.profit]);
      await store(tester, const DailySummarySettings(enabled: true).toMap());
      await pump(tester, section);
      expect(find.text('Every day at 10:00 PM: sales, profit and cash'),
          findsOneWidget);
    });

    testWidgets('with a PIN set, turning it on asks for it', (tester) async {
      await setPin(tester);
      await pump(tester, section);

      await tester.tap(toggle);
      await animated(tester);
      expect(key('pin-entry-dialog'), findsOneWidget);
      expect(
        find.text('The summary shows the shop\'s sales, profit and cash. '
            'Enter the PIN.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await animated(tester);
      expect(isOn(tester), isFalse);
      expect(platform.schedules, isEmpty);
      expect(await audit(tester), isEmpty);
      expect(
        DailySummarySettings.fromMap(await stored(tester)).enabled,
        isFalse,
      );

      await tester.tap(toggle);
      await animated(tester);
      await enterPin(tester);
      await until(tester, () => platform.schedules.isNotEmpty);
      expect(
        DailySummarySettings.fromMap(await stored(tester)).enabled,
        isTrue,
      );
      expect(await audit(tester), ['DAILY_SUMMARY_ON']);
    });

    testWidgets('a phone that may stop the app in the background: the '
        'battery question', (tester) async {
      platform.batteryExempt = false;
      await pump(tester, section);
      await tester.tap(toggle);
      await until(
        tester,
        () => key('debt-report-battery-dialog').evaluate().isNotEmpty,
      );
      await animated(tester);
      await tester.tap(key('debt-report-battery-ok'));
      await animated(tester);
      expect(bridge.batteryRequests, 1);
      expect(key('debt-report-battery-dialog'), findsNothing);
      expect(isOn(tester), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('turning it off: logged, and the run is dropped when nothing '
        'else needs it', (tester) async {
      await store(tester, const DailySummarySettings(enabled: true).toMap());
      await pump(tester, section);
      expect(isOn(tester), isTrue);

      await tester.tap(toggle);
      await until(tester, () => platform.cancels > 0);
      expect(
        DailySummarySettings.fromMap(await stored(tester)).enabled,
        isFalse,
      );
      expect(platform.schedules, isEmpty);
      expect(await audit(tester), ['DAILY_SUMMARY_OFF']);
      await settle(tester, 12);
      expect(isOn(tester), isFalse);
      // No PIN is asked to turn it OFF.
      expect(key('pin-entry-dialog'), findsNothing);
    });

    testWidgets('turning it off keeps the run while the debt report is on',
        (tester) async {
      await store(tester, {
        ...const DebtReportSettings(enabled: true).toMap(),
        ...const DailySummarySettings(enabled: true).toMap(),
      });
      await pump(tester, section);
      await tester.tap(toggle);
      await until(tester, () => platform.schedules.isNotEmpty);
      expect(platform.cancels, 0);
      expect(platform.schedules.single, (minute: 22 * 60, replace: true));
    });

    testWidgets('the time is the one time of the daily job', (tester) async {
      await store(tester, const DailySummarySettings(enabled: true).toMap());
      await pump(tester, section);
      expect(find.text('10:00 PM'), findsOneWidget);
      expect(
        find.text('One time for the summary, the daily debt report and the '
            'automatic backup.'),
        findsOneWidget,
      );

      await tester.tap(key('setting-daily-summary-time'));
      await animated(tester);
      expect(find.byType(TimePickerDialog), findsOneWidget);
      // Typed, not dialled: 9:30 (PM stays).
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await animated(tester);
      final fields = find.descendant(
        of: find.byType(TimePickerDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), '9');
      await tester.enterText(fields.at(1), '30');
      await tester.tap(find.text('OK'));
      await until(tester, () => platform.schedules.isNotEmpty);

      expect(
        DebtReportSettings.fromMap(await stored(tester)).minuteOfDay,
        21 * 60 + 30,
      );
      expect(platform.schedules.single,
          (minute: 21 * 60 + 30, replace: true));
      await settle(tester, 12);
      expect(find.text('9:30 PM'), findsOneWidget);
      expect(find.text('Every day at 9:30 PM: sales and cash'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('backing out of the time picker changes nothing',
        (tester) async {
      await store(tester, const DailySummarySettings(enabled: true).toMap());
      await pump(tester, section);
      await tester.tap(key('setting-daily-summary-time'));
      await animated(tester);
      await tester.tap(find.text('Cancel'));
      await animated(tester);
      expect(platform.schedules, isEmpty);
      expect(
        DebtReportSettings.fromMap(await stored(tester)).minuteOfDay,
        22 * 60,
      );
    });

    testWidgets('notifications blocked: it says so and offers to allow them',
        (tester) async {
      platform.notifications = false;
      await store(tester, const DailySummarySettings(enabled: true).toMap());
      await pump(tester, section);
      expect(key('setting-daily-summary-blocked'), findsOneWidget);
      await tester.tap(find.descendant(
        of: key('setting-daily-summary-blocked'),
        matching: find.byType(TextButton),
      ));
      platform.notifications = true;
      await until(tester, () => bridge.notificationRequests == 1);
      await settle(tester, 12);
      expect(key('setting-daily-summary-blocked'), findsNothing);
    });

    testWidgets('"Open today\'s summary" opens it', (tester) async {
      await pump(tester, section);
      await tester.tap(key('setting-daily-summary-open'));
      await animated(tester);
      await settle(tester, 20);
      expect(find.byType(DailySummaryScreen), findsOneWidget);
      expect(expectedCash(tester), m(23000));
    });

    testWidgets('a license without the daily summary: nothing at all',
        (tester) async {
      FeatureGate.applyWithout([Feature.dailySummary]);
      await pump(tester, section);
      expect(key('setting-daily-summary-section'), findsNothing);
      expect(toggle, findsNothing);
      expect(key('setting-daily-summary-open'), findsNothing);
      expect(find.text('Daily summary'), findsNothing);
    });

    testWidgets('demo mode: nothing at all', (tester) async {
      demo = true;
      await pump(tester, section);
      expect(key('setting-daily-summary-section'), findsNothing);
      expect(toggle, findsNothing);
    });

    testWidgets('in the Settings page it comes after the debt settings — and '
        'not at all without the license feature', (tester) async {
      Future<bool> scrollTo(Finder finder) async {
        final list = find.byType(Scrollable).first;
        for (var i = 0; i < 60 && finder.evaluate().isEmpty; i++) {
          await tester.drag(list, const Offset(0, -300), warnIfMissed: false);
          await settle(tester, 3);
        }
        return finder.evaluate().isNotEmpty;
      }

      await pump(tester, const SettingsScreen());
      expect(await scrollTo(key('setting-daily-summary')), isTrue);
      await tester.ensureVisible(key('setting-daily-summary-open'));
      await settle(tester, 4);
      expect(find.text('Open today\'s summary'), findsOneWidget);

      FeatureGate.applyWithout([Feature.dailySummary]);
      await pump(tester, const SettingsScreen());
      // The last tile of the page: everything above it has been built.
      expect(await scrollTo(find.text('About Souqi')), isTrue);
      expect(key('setting-daily-summary-section'), findsNothing);
      expect(key('setting-daily-summary'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
