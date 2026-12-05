import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/stats_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/daily_summary.dart';
import 'package:souqi/domain/models/debt_report.dart';
import 'package:souqi/domain/models/expense.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/domain/models/profit.dart';
import 'package:souqi/features/customers/customers_providers.dart';
import 'package:souqi/features/daily_summary/daily_summary_paper.dart';
import 'package:souqi/features/daily_summary/daily_summary_screen.dart';
import 'package:souqi/features/daily_summary/daily_summary_settings.dart';
import 'package:souqi/features/daily_summary/daily_summary_settings_section.dart';
import 'package:souqi/features/debts/report/report_providers.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/settings/settings_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/correction_test_kit.dart';
import 'invoice_test_utils.dart';
import 'report_test_utils.dart';
import 'turkish_test_kit.dart';

/// THE DAILY SUMMARY ON THE SMALLEST PHONE, AT THE LARGEST FONT — 360×640,
/// font scale 1.3 — in Arabic, English and Turkish, with the REAL fonts and
/// the app's theme (with the test font every letter is a square and the
/// check passes or fails for the wrong reason).
///
/// The day is as heavy as one gets: amounts in the hundreds of millions,
/// product names as long as real ones, every line of every block there (the
/// profit with its two notes, all four parts of the cash, the debts, three
/// best sellers). Nothing may overflow; what does not fit scrolls or wraps.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  const phone = Size(360, 640);
  const longSugar = {
    'ar': 'سكر أبيض ناعم مكرر كيس كبير للمطاعم والحلويات ٥٠ كغ',
    'en': 'Refined fine white sugar, large sack for restaurants, 50 kg',
    'tr': 'Rafine ince toz şeker, lokantalar için büyük çuval, 50 kg',
  };
  const longTea = {
    'ar': 'شاي أسود سيلاني فاخر علبة معدنية هدايا ٥٠٠ غ',
    'en': 'Premium black Ceylon tea, metal gift tin, 500 g',
    'tr': 'Seçkin siyah Seylan çayı, hediyelik metal kutu, 500 g',
  };
  const longTyped = {
    'ar': 'خدمة توصيل وتحميل إلى المستودع البعيد',
    'en': 'Delivery and loading to the far warehouse',
    'tr': 'Uzak depoya teslimat ve yükleme hizmeti',
  };

  late TestShop shop;
  late FakeNativeBridge bridge;
  late FakeReportPlatform platform;
  final now = DateTime(2026, 11, 25, 20);

  setUp(() async {
    shop = await TestShop.open();
    bridge = FakeNativeBridge();
    platform = FakeReportPlatform();
    FeatureGate.switchOn([Feature.profit]);
  });
  tearDown(() async {
    FeatureGate.reset();
    RegionFormats.reset();
    await shop.close();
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

  /// The heavy day, in pounds: 315,000,000 sold in two invoices (one of
  /// them Ahmad's, mostly on debt), a return, a payment, two expenses.
  Future<void> seed(WidgetTester tester, String language) async {
    await tester.runAsync(() async {
      await shop.db.update(
        'products',
        {'cost_minor': 98750000, 'cost_currency_code': 'SYP'},
        where: 'id = ?',
        whereArgs: [shop.sugarId],
      );
      CartLine line(int? productId, String name, int price, {int qty = 1000}) =>
          CartLine(
            productId: productId,
            name: name,
            unitPriceMinor: price,
            priceCurrencyCode: 'SYP',
            qtyThousandths: qty,
          );
      final a = await shop.sell(
        [
          line(shop.sugarId, longSugar[language]!, 125000000),
          line(shop.teaId, longTea[language]!, 45750000, qty: 2000),
        ],
        at: DateTime(2026, 11, 25, 10),
      );
      await shop.sell(
        [line(null, longTyped[language]!, 98500000)],
        customer: true,
        paid: 12500000,
        at: DateTime(2026, 11, 25, 11),
      );
      await shop.debts.recordPayment(
        customerId: shop.ahmad,
        amountMinor: 23250000,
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
      final category = (await expenses.categories()).first.id!;
      for (final drawer in [true, false]) {
        await expenses.add(ExpenseDraft(
          categoryId: category,
          amountMinor: 13250000,
          currencyCode: 'SYP',
          spentAt: DateTime(2026, 11, 25, 14),
          fromDrawer: drawer,
        ));
      }
    });
  }

  Future<void> pumpPhone(
    WidgetTester tester,
    Widget screen, {
    required String locale,
  }) async {
    const dpr = 2.0;
    tester.view.devicePixelRatio = dpr;
    tester.view.physicalSize = phone * dpr;
    tester.view.padding = const FakeViewPadding(top: 24 * dpr, bottom: 48 * dpr);
    tester.view.viewPadding = tester.view.padding;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          databaseProvider.overrideWithValue(shop.database),
          appLocaleProvider
              .overrideWith(() => AppLocaleNotifier(Locale(locale))),
          platformBridgeProvider.overrideWithValue(bridge),
          reportPlatformProvider.overrideWithValue(platform),
          clockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(
          locale: Locale(locale),
          theme: buildTheme(locale),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: screen,
        ),
      ),
    );
    await settle(tester, 24);
  }

  /// Nothing overflowed since the last look — and when something did, WHAT.
  void expectNoOverflow(WidgetTester tester, String what) {
    final error = tester.takeException();
    if (error == null) return;
    final culprits = <String>[];
    void visit(RenderObject node) {
      if (node.toStringShort().contains('OVERFLOWING')) {
        culprits.add(
          '${node.toStringShort()} ${node.paintBounds}: ${node.debugCreator}',
        );
      }
      node.visitChildren(visit);
    }

    visit(tester.binding.rootElement!.renderObject!);
    fail([what, error, ...culprits].join('\n'));
  }

  Finder key(String value) => find.byKey(ValueKey(value));

  /// [finder] is wholly inside the screen's width.
  void expectWithinWidth(WidgetTester tester, Finder finder, String what) {
    final rect = tester.getRect(finder);
    expect(rect.left, greaterThanOrEqualTo(0), reason: what);
    expect(rect.right, lessThanOrEqualTo(phone.width), reason: what);
  }

  /// Drags the summary to its end: every block is laid out on the way.
  /// Returns the keys of the blocks seen.
  Future<Set<String>> scrollThrough(WidgetTester tester, String what) async {
    const blocks = [
      'daily-summary-sales',
      'daily-summary-cash',
      'daily-summary-debts',
      'daily-summary-top',
    ];
    final seen = <String>{};
    void look() {
      for (final block in blocks) {
        if (key(block).evaluate().isNotEmpty) {
          seen.add(block);
          expectWithinWidth(tester, key(block), '$what: $block');
        }
      }
    }

    final list = find.descendant(
      of: key('daily-summary-body'),
      matching: find.byType(Scrollable),
    );
    look();
    for (var i = 0; i < 40; i++) {
      final position = tester.state<ScrollableState>(list.first).position;
      if (position.pixels >= position.maxScrollExtent) break;
      await tester.drag(key('daily-summary-body'), const Offset(0, -180));
      await settle(tester, 4);
      expectNoOverflow(tester, '$what, drag $i');
      look();
    }
    return seen;
  }

  for (final language in ['ar', 'en', 'tr']) {
    group(language, () {
      testWidgets('the summary of a heavy day, from top to bottom, and the '
          'share menu', (tester) async {
        await seed(tester, language);
        await pumpPhone(tester, const DailySummaryScreen(), locale: language);
        expectNoOverflow(tester, 'first frame');
        expect(key('daily-summary-body'), findsOneWidget);
        expectWithinWidth(tester, key('daily-summary-day'), 'the day');
        expectWithinWidth(
          tester,
          key('daily-summary-expected-cash'),
          'the expected cash',
        );
        // The figure is whole: one line, not cut.
        final cash = tester.getSize(key('daily-summary-expected-cash'));
        expect(cash.width, lessThanOrEqualTo(phone.width - 24 - 32));

        final seen = await scrollThrough(tester, 'heavy day');
        expect(seen, {
          'daily-summary-sales',
          'daily-summary-cash',
          'daily-summary-debts',
          'daily-summary-top',
        });
        // The longest product name is there in full (it wraps).
        expect(find.text(longSugar[language]!), findsOneWidget);

        await tester.tap(key('daily-summary-share'));
        await animated(tester);
        expect(key('daily-summary-share-text'), findsOneWidget);
        expectNoOverflow(tester, 'share menu');
        expectWithinWidth(
          tester,
          key('daily-summary-share-image'),
          'the share menu',
        );
      });

      testWidgets('a day with nothing, and the day before', (tester) async {
        await pumpPhone(tester, const DailySummaryScreen(), locale: language);
        expectNoOverflow(tester, 'empty day');
        expect(key('daily-summary-empty'), findsOneWidget);
        await scrollThrough(tester, 'empty day');
        await tester.tap(key('daily-summary-previous'));
        await settle(tester, 16);
        expectNoOverflow(tester, 'the day before');
        expectWithinWidth(tester, key('daily-summary-day'), 'the day before');
      });

      testWidgets('the settings section: off, on, and on with notifications '
          'blocked', (tester) async {
        const host = Scaffold(
          body: SingleChildScrollView(child: DailySummarySettingsSection()),
        );
        await pumpPhone(tester, host, locale: language);
        expectNoOverflow(tester, 'off');
        expect(key('setting-daily-summary'), findsOneWidget);
        expectWithinWidth(tester, key('setting-daily-summary'), 'the switch');

        platform.notifications = false;
        await tester.runAsync(
          () => SettingsRepository(shop.db)
              .setMany(const DailySummarySettings(enabled: true).toMap()),
        );
        await pumpPhone(tester, host, locale: language);
        expectNoOverflow(tester, 'on, blocked');
        for (final tile in [
          'setting-daily-summary',
          'setting-daily-summary-time',
          'setting-daily-summary-blocked',
          'setting-daily-summary-open',
        ]) {
          expect(key(tile), findsOneWidget, reason: tile);
          expectWithinWidth(tester, key(tile), tile);
        }
        // The whole section is taller than the phone here: it scrolls.
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -400),
        );
        await settle(tester, 6);
        expectNoOverflow(tester, 'on, scrolled');
      });

      testWidgets('the section inside the Settings page, turned on',
          (tester) async {
        platform.notifications = false;
        await tester.runAsync(
          () => SettingsRepository(shop.db)
              .setMany(const DailySummarySettings(enabled: true).toMap()),
        );
        await pumpPhone(tester, const SettingsScreen(), locale: language);
        expectNoOverflow(tester, 'settings, first frame');
        final list = find.byType(Scrollable).first;
        final last = key('setting-daily-summary-open');
        // Down to the section, tile by tile: the list is lazy.
        for (var i = 0; i < 120 && last.evaluate().isEmpty; i++) {
          await tester.drag(list, const Offset(0, -150), warnIfMissed: false);
          await settle(tester, 3);
          expectNoOverflow(tester, 'settings, drag $i');
        }
        expect(last, findsOneWidget);
        await tester.ensureVisible(key('setting-daily-summary'));
        await settle(tester, 4);
        expectNoOverflow(tester, 'the switch on screen');
        await tester.ensureVisible(last);
        await settle(tester, 4);
        expectNoOverflow(tester, 'the last tile on screen');
        for (final tile in [
          'setting-daily-summary-time',
          'setting-daily-summary-blocked',
          'setting-daily-summary-open',
        ]) {
          if (key(tile).evaluate().isNotEmpty) {
            expectWithinWidth(tester, key(tile), tile);
          }
        }
      });

      testWidgets('the picture that is shared: narrow paper and share width',
          (tester) async {
        const currency = ReportCurrency(code: 'SYP', symbol: 'ل.س', decimals: 0);
        ProductStat product(String name, int amount) => ProductStat(
              groupKey: 'n$name',
              name: name,
              productId: null,
              salesCount: 1,
              qtyThousandths: 1000,
              amountBaseMinor: amount,
            );
        final summary = DailySummary(
          day: DateTime(2026, 11, 25),
          currency: currency,
          invoiceCount: 128,
          salesBaseMinor: 315000000,
          returnCount: 1,
          returnsBaseMinor: 45750000,
          profit: const ProfitFigures(
            netSalesBaseMinor: 269250000,
            coveredNetBaseMinor: 125000000,
            cogsBaseMinor: 98750000,
          ),
          expenseCount: 2,
          expensesBaseMinor: 26500000,
          cashSalesBaseMinor: 229000000,
          cashRefundsBaseMinor: 45750000,
          cashExpensesBaseMinor: 13250000,
          cashPaymentsBaseMinor: 23250000,
          newDebtBaseMinor: 86000000,
          collectedBaseMinor: 23250000,
          topProducts: [
            product(longSugar[language]!, 125000000),
            product(longTyped[language]!, 98500000),
            product(longTea[language]!, 45750000),
          ],
        );
        const settings = InvoiceSettings(shopName: 'سوق النور والهدى التجاري');
        for (final width in [settings.printableDots, settings.shareDots]) {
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
                    width: width.toDouble(),
                    child: DailySummaryView(
                      summary: summary,
                      settings: settings,
                      language: language,
                      debtOn: true,
                    ),
                  ),
                ),
              ),
            ),
          );
          expectNoOverflow(tester, 'paper at $width');
          final l10n = lookupAppLocalizations(Locale(language));
          expect(find.text(l10n.dailySummaryTitle), findsOneWidget);
          expect(find.text(l10n.dailySummaryExpectedCash), findsOneWidget);
          expect(find.text(l10n.dailySummaryTopProducts), findsOneWidget);
          expect(find.text(longSugar[language]!), findsOneWidget);
          expect(
            find.text(language == 'tr' ? '25.11.2026' : '2026/11/25'),
            findsOneWidget,
          );
          // Every text of the paper is inside the paper.
          for (final element in find.byType(Text).evaluate()) {
            final box = element.renderObject! as RenderBox;
            final left = box.localToGlobal(Offset.zero).dx;
            expect(left, greaterThanOrEqualTo(0));
            expect(left + box.size.width, lessThanOrEqualTo(width + 0.5));
          }
        }
      });
    });
  }
}
