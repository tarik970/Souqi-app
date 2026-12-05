import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/price_check/price_check_screen.dart';
import 'package:souqi/features/sale/sale_providers.dart';
import 'package:souqi/features/settings/settings_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'price_check_test_kit.dart';
import 'turkish_test_kit.dart';

/// THE PRICE CHECK ON THE SMALLEST PHONE, AT THE LARGEST FONT — 360×640,
/// font scale 1.3 — in Arabic, English and Turkish, with the REAL fonts and
/// the app's theme (with the test font every letter is a square and the
/// check passes or fails for the wrong reason).
///
/// The shop is a wholesaler at its busiest: all five price levels under
/// long names, a product with a long name, long unit names and two packages,
/// millions as prices, a customer with a long name and a special price.
/// Nothing may overflow; what does not fit scrolls.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  const phone = Size(360, 640);
  const keyboardInset = 280.0;
  const longProduct = {
    'ar': 'زيت دوار الشمس المكرر عبوة معدنية كبيرة للمطاعم والفنادق ٥ لتر',
    'en': 'Refined sunflower oil, large tin for restaurants and hotels, 5 L',
    'tr': 'Rafine ayçiçek yağı, lokanta ve oteller için büyük teneke, 5 L',
  };
  const longCustomer = 'عبد الرحمن محمد الأحمد — سوبر ماركت النور والهدى';

  late AppDatabase database;
  late PriceCheckShop shop;

  setUp(() async {
    database = await openTestDb();
    FeatureGate.switchOn([Feature.priceLevels, Feature.packages]);
  });
  tearDown(() async {
    FeatureGate.reset();
    RegionFormats.reset();
    await database.close();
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

  /// Five levels with long names, prices in the millions.
  Future<void> seed(WidgetTester tester, String language) async {
    final seeded = await tester.runAsync(() async {
      final shop = await PriceCheckShop.seed(
        database,
        oilName: longProduct[language]!,
        customerName: longCustomer,
        levels: const [
          (2, 'جملة للمحلات الصغيرة', 'Wholesale for small shops', null),
          (3, 'نص جملة للزبائن الدائمين', 'Half wholesale for regulars', -1000),
          (4, 'موزع معتمد في المحافظات', 'Authorised regional distributor', -1750),
          (5, 'سعر خاص بالمطاعم والفنادق', 'Restaurants and hotels price', 250),
        ],
        bottle: ('عبوة معدنية صغيرة', 'small metal tin'),
        carton: ('كرتونة كبيرة للتصدير', 'large export carton'),
        pack: ('شدّة بلاستيكية مغلّفة', 'shrink-wrapped pack'),
      );
      // Prices as long as they get.
      final sql = database.db;
      await sql.update('products', {'price_minor': 12500000},
          where: 'id = ?', whereArgs: [shop.oilId]);
      final pricing = PricingRepository(sql);
      await pricing.setLevelPrice(shop.oilId, 2, 11750000);
      await sql.update('product_packages', {'price_minor': 145000000},
          where: 'id = ?', whereArgs: [shop.cartonId]);
      await pricing.setCustomerPrice(
        customerId: shop.customerId,
        productId: shop.oilId,
        priceMinor: 10950000,
      );
      await pricing.setCustomerPrice(
        customerId: shop.customerId,
        productId: shop.oilId,
        packageId: shop.cartonId,
        priceMinor: 129500000,
      );
      return shop;
    });
    shop = seeded!;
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
          databaseProvider.overrideWithValue(database),
          appLocaleProvider
              .overrideWith(() => AppLocaleNotifier(Locale(locale))),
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

  Finder resultList() => find.descendant(
        of: find.byType(PriceQuoteView),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      );

  /// Drags the result to its end: every card is laid out on the way.
  Future<void> scrollThrough(WidgetTester tester, String what) async {
    final list = resultList().first;
    for (var i = 0; i < 40; i++) {
      final position = tester.state<ScrollableState>(list).position;
      if (position.pixels >= position.maxScrollExtent) break;
      await tester.drag(list, const Offset(0, -200));
      await settle(tester, 4);
      expectNoOverflow(tester, '$what, drag $i');
    }
  }

  Future<void> look(WidgetTester tester, Finder field, String text) async {
    await tester.enterText(field, text);
    await settle(tester);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(tester);
  }

  /// [finder] is wholly inside the screen's width.
  void expectWithinWidth(WidgetTester tester, Finder finder, String what) {
    final rect = tester.getRect(finder);
    expect(rect.left, greaterThanOrEqualTo(0), reason: what);
    expect(rect.right, lessThanOrEqualTo(phone.width), reason: what);
  }

  for (final language in ['ar', 'en', 'tr']) {
    group(language, () {
      testWidgets('the price check from a sale: idle, typing with the '
          'keyboard up, five levels × three units and the customer note, '
          'not found', (tester) async {
        await seed(tester, language);
        await pumpPhone(
          tester,
          const PriceCheckScreen(forSale: true),
          locale: language,
        );
        expectNoOverflow(tester, 'idle');
        final scope = ProviderScope.containerOf(
          tester.element(find.byType(PriceCheckScreen)),
        );
        scope.read(saleCustomerProvider.notifier).attach(shop.customer);
        for (var i = 0;
            i < 40 && scope.read(cartProvider).priceLevelId != 3;
            i++) {
          await settle(tester, 4);
        }

        // Typing: the keyboard takes most of the screen, the matches list
        // has what is left.
        final field = key('price-check-field');
        await tester.tap(field);
        tester.view.viewInsets = FakeViewPadding(
          bottom: keyboardInset * tester.view.devicePixelRatio,
        );
        await tester.enterText(field, 'oli');
        await settle(tester);
        expect(key('price-check-matches'), findsOneWidget);
        expectNoOverflow(tester, 'matches, keyboard up');
        await tester.enterText(field, longProduct[language]!.substring(0, 6));
        await settle(tester);
        expectNoOverflow(tester, 'the long name in the list');

        // The result, with the keyboard still up, then down.
        await look(tester, field, PriceCheckShop.oilCode);
        expect(find.byType(PriceQuoteView), findsOneWidget);
        expectNoOverflow(tester, 'result, keyboard up');
        tester.view.resetViewInsets();
        await settle(tester);
        expectNoOverflow(tester, 'result');
        expectWithinWidth(tester, key('price-check-name'), 'the name');
        expectWithinWidth(tester, key('price-check-price'), 'the price');
        expect(
          (tester.widget(key('price-check-name')) as Text).data,
          longProduct[language],
        );
        // The customer's card is on the way down.
        await tester.scrollUntilVisible(
          key('price-check-customer'),
          100,
          scrollable: resultList().first,
        );
        await settle(tester, 4);
        expectNoOverflow(tester, 'the customer note');
        expectWithinWidth(
          tester,
          key('price-check-customer-${shop.cartonId}'),
          "the customer's carton price",
        );
        await scrollThrough(tester, 'result');
        // The last card (the pack) was reached: all five levels are in it.
        final levels = await tester.runAsync(
          () => PricingRepository(database.db).levels(activeOnly: true),
        );
        expect(levels, hasLength(maxPriceLevels));
        expect(
          key('price-check-${shop.packId}-$maxPriceLevels'),
          findsOneWidget,
        );
        expectWithinWidth(
          tester,
          key('price-check-${shop.packId}-$maxPriceLevels'),
          'the last price',
        );

        // Not found, with a long text.
        await look(tester, field, '622123456789012345678901234567890');
        expect(key('price-check-not-found'), findsOneWidget);
        expectNoOverflow(tester, 'not found');
      });

      testWidgets('price checker mode: the dialog with the PIN note, the '
          'prompt, a price in large type, the PIN on the way out',
          (tester) async {
        await seed(tester, language);
        await tester.runAsync(
          () => PinRepository(SettingsRepository(database.db)).set('2580'),
        );
        await pumpPhone(tester, const PriceCheckScreen(), locale: language);
        await tester.tap(key('price-check-counter'));
        await animated(tester);
        expect(find.byType(PriceCheckerStartDialog), findsOneWidget);
        expectNoOverflow(tester, 'start dialog');
        final start = key('price-checker-start');
        expect(tester.getRect(start).bottom, lessThanOrEqualTo(phone.height));
        await tester.tap(start);
        await animated(tester);
        expect(find.byType(PriceCheckerScreen), findsOneWidget);
        expectNoOverflow(tester, 'checker, idle');
        expectWithinWidth(tester, key('price-checker-exit'), 'Exit');

        final field = find.descendant(
          of: find.byType(PriceCheckerScreen),
          matching: key('price-check-field'),
        );
        await look(tester, field, PriceCheckShop.cartonBarcode);
        expect(find.byType(PriceQuoteView), findsOneWidget);
        expectNoOverflow(tester, 'checker, a carton');
        expectWithinWidth(
          tester,
          find.descendant(
            of: find.byType(PriceCheckerScreen),
            matching: key('price-check-price'),
          ),
          'the big price',
        );
        await scrollThrough(tester, 'checker, a carton');

        await look(tester, field, '0000000000000');
        expectNoOverflow(tester, 'checker, not found');

        await tester.tap(key('price-checker-exit'));
        await animated(tester);
        expect(key('pin-entry-dialog'), findsOneWidget);
        expectNoOverflow(tester, 'the PIN dialog over the checker');
        // The result timer of the checker is cancelled with the page.
        await tester.binding.handlePopRoute();
        await animated(tester);
      });

      testWidgets('the switch in the settings and the tile on the home '
          'screen', (tester) async {
        await tester.runAsync(
          () => SettingsRepository(database.db)
              .setBool(SettingsKeys.priceCheckEnabled, true),
        );
        await pumpPhone(tester, const SettingsScreen(), locale: language);
        final tile = key('setting-price-check');
        await tester.scrollUntilVisible(
          tile,
          120,
          scrollable: find
              .byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              )
              .first,
        );
        await settle(tester, 4);
        expect(tester.widget<SwitchListTile>(tile).value, isTrue);
        expectNoOverflow(tester, 'settings');
        expectWithinWidth(tester, tile, 'the switch');

        await pumpPhone(tester, const HomeScreen(), locale: language);
        final home = key('home-nav-priceCheck');
        await tester.scrollUntilVisible(
          home,
          120,
          scrollable: find
              .byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              )
              .first,
        );
        await settle(tester, 4);
        expectNoOverflow(tester, 'home');
        expect(
          find.descendant(
            of: home,
            matching: find.text(
              lookupAppLocalizations(Locale(language)).priceCheckTitle,
            ),
          ),
          findsOneWidget,
        );
      });
    });
  }
}
