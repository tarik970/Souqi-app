import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/features/archive/invoice_detail_screen.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/profit/profit_providers.dart';
import 'package:souqi/features/profit/profit_screen.dart';
import 'package:souqi/features/stats/stats_providers.dart';
import 'package:souqi/features/stats/stats_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/correction_test_kit.dart';
import '../data/profit_test_kit.dart';
import 'invoice_test_utils.dart';
import 'stats_test_utils.dart';
import 'turkish_test_kit.dart';

/// THE PROFIT REPORTS ON A SMALL PHONE (app 1.2.0): 360×640 with the text
/// at 1.3×, the app's own fonts and theme, in Arabic, English and Turkish —
/// with names as long as real ones and amounts in the billions (a shop that
/// counts in pounds has them). Nothing may overflow, on the first frame or
/// on the way down each page.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  const phone = Size(360, 640);

  const longSugar = 'سكر أبيض ناعم مكرر فاخر — كيس خمسين كيلو للمطاعم والمعامل';
  const longTea = 'Seylan siyah çayı, tomurcuk, 1000 gramlık teneke kutuda';
  const longTyped = 'Hand-typed delivery and packaging service for the order';
  const longCustomer =
      'Abdurrahman Süleymanoğlu ve Ortakları Toptan Gıda Ticaret Ltd. Şti.';

  late TestShop shop;

  setUp(() async => shop = await TestShop.open());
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

  /// A sale of [lines] to the customer with the long name.
  Future<Invoice> sellLong(List<CartLine> lines, DateTime at) {
    var cart = const Cart();
    for (final line in lines) {
      cart = cart.add(line);
    }
    return shop.invoices.save(
      Invoice.fromCart(
        cart: cart,
        ctx: shop.ctx,
        createdAt: at.toUtc(),
        customerId: shop.ahmad,
        customerName: longCustomer,
        customerPhone: '0944 111 222',
      ),
      payment: null,
    );
  }

  /// Two months of a wholesaler: billions, long names, a line below cost, a
  /// line without a cost, a return, and an October that lost money. Returns
  /// the November invoice with all of that in it.
  Future<Invoice> seed(WidgetTester tester) => db(tester, () async {
        await ProfitScenario.setCost(shop, shop.sugarId, 1100000000);
        await ProfitScenario.setCost(shop, shop.teaId, 2600000000);
        await ProfitScenario.setCost(shop, shop.packageId, 30000);

        CartLine sugar(int qty) => CartLine(
              productId: shop.sugarId,
              name: longSugar,
              unitName: 'kg',
              unitPriceMinor: 1250000000,
              priceCurrencyCode: 'SYP',
              qtyThousandths: qty,
            );
        CartLine tea() => CartLine(
              productId: shop.teaId,
              name: longTea,
              unitPriceMinor: 2000000000,
              priceCurrencyCode: 'SYP',
              qtyThousandths: 1000,
            );

        await sellLong([sugar(1000)], DateTime(2026, 10, 20, 12));
        final big = await sellLong(
          [
            sugar(3000),
            tea(),
            const CartLine(
              name: longTyped,
              unitPriceMinor: 987654321,
              priceCurrencyCode: 'SYP',
              qtyThousandths: 1000,
            ),
          ],
          DateTime(2026, 11, 10, 12),
        );
        await shop.sell([shop.package()],
            withAccount: true, at: DateTime(2026, 11, 12, 12));
        await sellLong([sugar(2000)], DateTime(2026, 11, 20, 9));
        await shop.corrections.saveReturn(
          returnOfLine(big, 0, 1000),
          now: DateTime(2026, 11, 15, 10),
        );
        await ProfitScenario.spend(shop, 1987654321, DateTime(2026, 10, 5, 9));
        await ProfitScenario.spend(shop, 123456789, DateTime(2026, 11, 5, 9));
        return big;
      });

  Future<void> pumpPhone(
    WidgetTester tester,
    Widget screen, {
    required String locale,
  }) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = phone * tester.view.devicePixelRatio;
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
          nativeBridgeProvider.overrideWithValue(FakeNativeBridge()),
          secretKeyStoreProvider.overrideWithValue(shop.keyStore),
          profitClockProvider.overrideWithValue(() => ProfitScenario.today),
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
    expect(tester.takeException(), isNull, reason: 'first frame, $locale');
  }

  Finder key(String name) => find.byKey(ValueKey(name));

  bool there(String name) => key(name).evaluate().isNotEmpty;

  /// The page's own list — the last vertical one (the chips above it scroll
  /// sideways).
  Finder verticalList() => find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      );

  /// Drags the page to its end: a lazy list only lays out what it reaches.
  Future<void> scrollThrough(WidgetTester tester, String what) async {
    expect(tester.takeException(), isNull, reason: '$what, before scrolling');
    if (verticalList().evaluate().isEmpty) return;
    final list = verticalList().first;
    for (var i = 0; i < 60; i++) {
      final position = tester.state<ScrollableState>(list).position;
      if (position.pixels >= position.maxScrollExtent) break;
      await tester.drag(list, const Offset(0, -200));
      await settle(tester, 4);
      expect(tester.takeException(), isNull, reason: '$what, drag $i');
    }
  }

  /// Brings the widget keyed [name] on screen from wherever the page is:
  /// back to the top, then down until the lazy list has built it — waiting
  /// for the database on the way (a card that left the screen reads its
  /// figures again when it comes back).
  Future<void> reach(WidgetTester tester, String name) async {
    final list = verticalList().first;
    await tester.drag(list, const Offset(0, 20000));
    await settle(tester, 4);
    for (var i = 0; i < 120 && !there(name); i++) {
      await tester.drag(list, const Offset(0, -100));
      await settle(tester, 6);
    }
    expect(there(name), isTrue, reason: '$name was never built');
    await tester.ensureVisible(key(name));
    await settle(tester, 4);
  }

  Future<void> tapKey(WidgetTester tester, String name) async {
    await tester.ensureVisible(key(name));
    await settle(tester, 2);
    await tester.tap(key(name));
    await animated(tester);
  }

  Future<void> show(
    WidgetTester tester,
    Type screen,
    (DateTime, DateTime) period,
  ) async {
    ProviderScope.containerOf(tester.element(find.byType(screen)))
        .read(statsPeriodProvider.notifier)
        .setCustomRange(period.$1, period.$2);
    await settle(tester, 24);
  }

  /// The overview of the Profit screen has read the period it shows, and
  /// the page is back at its top (a new period keeps the place the list was
  /// scrolled to).
  Future<void> overviewLoaded(WidgetTester tester) async {
    final container =
        ProviderScope.containerOf(tester.element(find.byType(ProfitScreen)));
    await until(
      tester,
      () =>
          there('profit-overview') &&
          !container.read(profitReportProvider).isLoading &&
          !container.read(statsReportProvider).isLoading,
    );
    await tester.drag(verticalList().first, const Offset(0, 20000));
    await settle(tester, 4);
    expect(there('profit-headline'), isTrue);
  }

  for (final language in ['ar', 'en', 'tr']) {
    group(language, () {
      testWidgets('the statistics with the profit cards and the chart',
          (tester) async {
        await seed(tester);
        FeatureGate.switchOn([Feature.profit]);
        await pumpPhone(tester, const StatsScreen(), locale: language);
        await statsLoaded(tester);
        await show(tester, StatsScreen, ProfitScenario.november);
        await statsLoaded(tester);
        await scrollThrough(tester, 'statistics');

        // The cards were really there, with their billions.
        await reach(tester, 'stats-profit-value');
        await reach(tester, 'stats-net-month-value');
        await reach(tester, 'stats-net-chart-value');
        expect(tester.takeException(), isNull);

        // The month that lost money, told under the chart.
        await tapKey(tester, 'stats-net-month-10');
        expect(there('stats-net-bar-10'), isTrue);
        await scrollThrough(tester, 'the chart with October chosen');
        expect(tester.takeException(), isNull);
      });

      testWidgets('the profit screen, section by section', (tester) async {
        await seed(tester);
        FeatureGate.switchOn([Feature.profit]);
        await pumpPhone(tester, const ProfitScreen(), locale: language);
        await show(tester, ProfitScreen, ProfitScenario.november);
        await overviewLoaded(tester);
        expect(there('profit-coverage'), isTrue);
        await scrollThrough(tester, 'overview by day');
        expect(
          find.byKey(const ValueKey('profit-most-profitable')),
          findsOneWidget,
        );

        // Two months: told month by month.
        await show(
          tester,
          ProfitScreen,
          (DateTime(2026, 10), DateTime(2026, 11, 30)),
        );
        await overviewLoaded(tester);
        await scrollThrough(tester, 'overview by month');

        await tapKey(tester, 'profit-section-products');
        await until(tester, () => there('profit-products'));
        expect(there('profit-products-p${shop.sugarId}'), isTrue);
        await scrollThrough(tester, 'products');
        for (final order in ['margin', 'sales', 'profit']) {
          await tapKey(tester, 'profit-sort-$order');
          await settle(tester, 12);
          expect(tester.takeException(), isNull, reason: 'by $order');
        }

        await tapKey(tester, 'profit-section-customers');
        await until(tester, () => there('profit-customers'));
        expect(there('profit-customers-c${shop.ahmad}'), isTrue);
        await scrollThrough(tester, 'customers');

        await tapKey(tester, 'profit-section-belowCost');
        await until(tester, () => there('profit-below-hint'));
        expect(there('profit-below-1'), isTrue);
        await scrollThrough(tester, 'below cost');

        // A period without anything.
        await tapKey(tester, 'profit-section-overview');
        await show(
          tester,
          ProfitScreen,
          (DateTime(2026, 8), DateTime(2026, 8, 31)),
        );
        await overviewLoaded(tester);
        await scrollThrough(tester, 'an empty period');
        await tapKey(tester, 'profit-section-belowCost');
        await until(tester, () => there('profit-below-none'));
        expect(tester.takeException(), isNull);
      });

      testWidgets('the profit of an invoice', (tester) async {
        final big = await seed(tester);
        FeatureGate.switchOn([Feature.profit]);
        await pumpPhone(
          tester,
          InvoiceDetailScreen(invoiceId: big.id!),
          locale: language,
        );
        await until(tester, () => there('archive-invoice-total'));
        await reach(tester, 'invoice-profit-show');
        expect(tester.takeException(), isNull);
        await tapKey(tester, 'invoice-profit-show');
        await until(tester, () => there('invoice-profit-gross'));
        await reach(tester, 'invoice-profit-unknown-lines');
        await reach(tester, 'invoice-profit-after-returns');
        expect(tester.takeException(), isNull);
        await scrollThrough(tester, 'invoice with its profit');
      });
    });
  }
}
