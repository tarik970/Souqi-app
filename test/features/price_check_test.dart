import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/price_check/price_check_screen.dart';
import 'package:souqi/features/price_check/price_lookup.dart';
import 'package:souqi/features/sale/sale_providers.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/features/settings/settings_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'catalog_test_kit.dart';
import 'price_check_test_kit.dart';

/// PRICE CHECK (app 1.2.0): scan or type a product and see its prices — at
/// every level, by every package, for the sale's customer. Free, off until
/// the shop turns it on, and NOTHING IS SOLD: not a row is written.
///
/// The shop and its price table are in price_check_test_kit.dart.
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late PriceCheckShop shop;

  setUp(() async {
    database = await openTestDb();
    FeatureGate.switchOn([Feature.priceLevels, Feature.packages]);
  });
  tearDown(() async {
    FeatureGate.reset();
    await database.close();
  });

  ProviderContainer container() {
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(database)],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<PriceLookup> lookUp(String raw) => lookUpPrice(
        products: ProductRepository(database.db),
        pricing: PricingRepository(database.db),
        raw: raw,
      );

  group('the prices', () {
    setUp(() async => shop = await PriceCheckShop.seed(database));

    test('every level and every package — the numbers of the table, and '
        'the very numbers the sale puts on a line', () async {
      final scope = container();
      final quote = await buildPriceQuote(
        scope,
        product: shop.oil,
        languageCode: 'en',
      );
      expect(quote.currencyCode, 'SYP');
      expect([for (final level in quote.levels) level.id], [1, 2, 3]);
      expect(
        [for (final level in quote.levels) level.nameFor('en')],
        ['Retail', 'Wholesale', 'Half wholesale'],
      );
      expect(
        [for (final unit in quote.units) unit.packageId],
        [null, shop.cartonId, shop.packId],
      );
      expect(
        [for (final unit in quote.units) unit.unitName],
        ['bottle', 'carton', 'pack'],
      );
      expect(
        [for (final unit in quote.units) unit.factorThousandths],
        [null, 12000, 6000],
      );
      for (final MapEntry(key: level, value: (bottle, carton, pack))
          in PriceCheckShop.prices.entries) {
        expect(quote.units[0].priceByLevel[level], bottle, reason: 'L$level');
        expect(quote.units[1].priceByLevel[level], carton, reason: 'L$level');
        expect(quote.units[2].priceByLevel[level], pack, reason: 'L$level');
      }
      // The big price: Retail, of the product's own unit.
      expect(quote.headlineMinor, 1250);
      expect(quote.headlineUnit.packageId, isNull);
      expect(quote.customer, isNull);
      expect(quote.hasTable, isTrue);

      // THE SALE'S OWN NUMBERS: a line of this product, at each level and by
      // each package, as the sale screen prices it.
      final pricing = (await PricingRepository(database.db)
          .pricingFor(shop.oilId))!;
      final levels = await PricingRepository(database.db).levelMap();
      for (final level in quote.levels) {
        for (final unit in quote.units) {
          final line = pricedCartLine(
            cartLineForProduct(shop.oil),
            pricing: pricing,
            levels: levels,
            levelId: level.id,
            package: pricing.packageById(unit.packageId),
          );
          expect(
            unit.priceByLevel[level.id],
            line.unitPriceMinor,
            reason: 'level ${level.id}, package ${unit.packageId}',
          );
        }
      }
    });

    test('the barcode of a carton: the carton is the big price', () async {
      final found = await lookUp(PriceCheckShop.cartonBarcode);
      expect(found, isA<PriceLookupFound>());
      found as PriceLookupFound;
      expect(found.product.id, shop.oilId);
      expect(found.packageId, shop.cartonId);
      final quote = await buildPriceQuote(
        container(),
        product: found.product,
        packageId: found.packageId,
        languageCode: 'en',
      );
      expect(quote.scannedPackageId, shop.cartonId);
      expect(quote.headlineUnit.unitName, 'carton');
      expect(quote.headlineMinor, 14000);
    });

    test('a product in dollars: its price in dollars, and "≈" in the base '
        'currency at the rate of the sale', () async {
      final charger =
          (await ProductRepository(database.db).getById(shop.chargerId))!;
      final quote = await buildPriceQuote(
        container(),
        product: charger,
        languageCode: 'en',
      );
      expect(quote.currencyCode, 'USD');
      expect(quote.currency!.decimalPlaces, 2);
      expect(quote.headlineMinor, 250);
      // 2.50 USD × 13,000.
      expect(quote.approx.single.currency.code, 'SYP');
      expect(quote.approx.single.amountMinor, 32500);
      // One unit, one level worth telling apart? No: three levels, so the
      // table is there; the product has no packages.
      expect(quote.units, hasLength(1));
      // A product in the base currency has no "≈" of its own currency.
      final oil = await buildPriceQuote(
        container(),
        product: shop.oil,
        languageCode: 'en',
      );
      expect(oil.approx, isEmpty);
    });

    test('the customer of the sale: their level, and their special price '
        'before it — what a tap would put in the cart', () async {
      final scope = container();
      scope.read(saleCustomerProvider.notifier).attach(shop.customer);
      // Attaching moves the sale to the customer's level.
      await repriceSale(scope, levelId: 3);
      expect(scope.read(cartProvider).priceLevelId, 3);

      final quote = await buildPriceQuote(
        scope,
        product: shop.oil,
        languageCode: 'en',
        forSale: true,
      );
      final customer = quote.customer!;
      expect(customer.name, PriceCheckShop.customerName);
      expect(customer.level!.id, 3);
      // Bottle: the special price. Carton: no special price, so level 3.
      // Pack: priced from the bottle, so from the special price.
      expect(customer.priceOf(null)!.priceMinor, 1000);
      expect(customer.priceOf(null)!.isSpecial, isTrue);
      expect(customer.priceOf(shop.cartonId)!.priceMinor, 12600);
      expect(customer.priceOf(shop.cartonId)!.isSpecial, isFalse);
      expect(customer.priceOf(shop.packId)!.priceMinor, 6000);
      expect(customer.priceOf(shop.packId)!.isSpecial, isTrue);
      // The table of the shop's prices is not theirs: no special price in it.
      expect(quote.units[0].priceByLevel[3], 1150);

      // The sale agrees, unit by unit.
      final priced = (await salePricingFor(scope, shop.oilId))!;
      for (final unit in quote.units) {
        final line = pricedCartLine(
          cartLineForProduct(shop.oil),
          pricing: priced.pricing,
          levels: priced.levels,
          levelId: scope.read(cartProvider).priceLevelId,
          package: priced.pricing.packageById(unit.packageId),
        );
        expect(
          customer.priceOf(unit.packageId)!.priceMinor,
          line.unitPriceMinor,
          reason: 'package ${unit.packageId}',
        );
      }

      // Not opened from the sale (the home tile): nobody's note.
      final plain = await buildPriceQuote(
        scope,
        product: shop.oil,
        languageCode: 'en',
      );
      expect(plain.customer, isNull);
    });

    test('price levels off: Retail only; packages off: no packages, and a '
        "carton's barcode finds nothing; both off: the product's price",
        () async {
      FeatureGate.reset();
      FeatureGate.switchOn([Feature.packages]);
      var quote = await buildPriceQuote(
        container(),
        product: shop.oil,
        languageCode: 'en',
      );
      expect([for (final level in quote.levels) level.id], [1]);
      expect(
        [for (final unit in quote.units) unit.retailMinor],
        [1250, 14000, 7500],
      );
      expect(quote.hasTable, isTrue);

      FeatureGate.reset();
      FeatureGate.switchOn([Feature.priceLevels]);
      quote = await buildPriceQuote(
        container(),
        product: shop.oil,
        languageCode: 'en',
      );
      expect([for (final level in quote.levels) level.id], [1, 2, 3]);
      expect(quote.units, hasLength(1));
      expect(await lookUp(PriceCheckShop.cartonBarcode),
          isA<PriceLookupNotFound>());

      FeatureGate.reset();
      quote = await buildPriceQuote(
        container(),
        product: shop.oil,
        languageCode: 'en',
      );
      expect(quote.levels, hasLength(1));
      expect(quote.units, hasLength(1));
      expect(quote.headlineMinor, 1250);
      expect(quote.hasTable, isFalse);
      // A customer changes nothing then, as in the sale.
      final scope = container();
      scope.read(saleCustomerProvider.notifier).attach(shop.customer);
      quote = await buildPriceQuote(
        scope,
        product: shop.oil,
        languageCode: 'en',
        forSale: true,
      );
      expect(quote.customer, isNull);
      expect(quote.headlineMinor, 1250);
    });
  });

  group('what a scan or a typed text finds', () {
    setUp(() async => shop = await PriceCheckShop.seed(database));

    test('a code, a barcode in any spelling, a name however it is spelled, '
        'a put-away product, a list, nothing', () async {
      Future<int?> found(String raw) async {
        final result = await lookUp(raw);
        return result is PriceLookupFound ? result.product.id : null;
      }

      expect(await found(PriceCheckShop.oilCode), shop.oilId);
      expect(await found(' ${PriceCheckShop.oilBarcode}\n'), shop.oilId);
      expect(await found('sunflower OIL 1 l'), shop.oilId);
      expect(await found('Sunflower'), shop.oilId, reason: 'the only match');
      expect(await found(PriceCheckShop.chargerCode), shop.chargerId);
      // The put-away product: found by its barcode (UPC-A, or the same
      // code as an EAN-13), shown, and still put away.
      expect(await found(PriceCheckShop.teaBarcode), shop.teaId);
      expect(await found('0${PriceCheckShop.teaBarcode}'), shop.teaId);
      expect(
        (await ProductRepository(database.db).getById(shop.teaId))!.isActive,
        isFalse,
      );

      final several = await lookUp('oli');
      expect(several, isA<PriceLookupMatches>());
      expect(
        {for (final p in (several as PriceLookupMatches).products) p.name},
        {'Olive oil 500 ml', 'Olive soap'},
      );

      final none = await lookUp('  6221234567890 ');
      expect(none, isA<PriceLookupNotFound>());
      expect((none as PriceLookupNotFound).query, '6221234567890');
      expect(await lookUp('   '), isA<PriceLookupNotFound>());
    });

    test('NOTHING IS WRITTEN: not one row of one table changes', () async {
      final before = await dumpDatabase(database);
      final scope = container();
      scope.read(saleCustomerProvider.notifier).attach(shop.customer);
      await repriceSale(scope, levelId: 3);
      for (final raw in [
        PriceCheckShop.oilCode,
        PriceCheckShop.oilBarcode,
        PriceCheckShop.cartonBarcode,
        PriceCheckShop.teaBarcode,
        PriceCheckShop.chargerCode,
        'oli',
        '6221234567890',
      ]) {
        final result = await lookUp(raw);
        if (result is PriceLookupFound) {
          await buildPriceQuote(
            scope,
            product: result.product,
            packageId: result.packageId,
            languageCode: 'ar',
            forSale: true,
          );
        }
      }
      expect(await dumpDatabase(database), before);
      // No sale was started either.
      expect(scope.read(cartProvider).lines, isEmpty);
    });
  });

  group('the screen', () {
    Future<void> seed(WidgetTester tester) async =>
        shop = await onDb(tester, () => PriceCheckShop.seed(database));

    Future<void> type(WidgetTester tester, String text) async {
      await tester.enterText(
        find.byKey(const ValueKey('price-check-field')),
        text,
      );
      await settle(tester);
    }

    Future<void> enter(WidgetTester tester, String text) async {
      await type(tester, text);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await settle(tester);
    }

    String text(Key key) =>
        (find.byKey(key).evaluate().single.widget as Text).data!;

    Future<void> until(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 60 && !done(); i++) {
        await settle(tester, 4);
      }
      expect(done(), isTrue);
    }

    testWidgets('type a name: the matches, a tap, the name and the price '
        'big, every level and package under it; then a code and Enter',
        (tester) async {
      await seed(tester);
      await pumpCatalog(tester, database, const PriceCheckScreen());
      expect(find.byKey(const ValueKey('price-check-idle')), findsOneWidget);
      expect(find.text('Scan a product to see its price'), findsOneWidget);
      expect(find.text('Nothing is sold from this screen.'), findsOneWidget);

      await type(tester, 'oil');
      expect(find.byKey(const ValueKey('price-check-matches')), findsOneWidget);
      expect(find.text(PriceCheckShop.oilName), findsOneWidget);
      expect(find.text('Olive oil 500 ml'), findsOneWidget);
      // The rows tell the price already.
      expect(find.text('1,250 ل.س'), findsOneWidget);

      await tester.tap(find.byKey(ValueKey('price-check-match-${shop.oilId}')));
      await settle(tester);
      expect(text(const ValueKey('price-check-name')), PriceCheckShop.oilName);
      expect(text(const ValueKey('price-check-price')), '1,250 ل.س');
      expect(text(const ValueKey('price-check-unit')), 'bottle');
      // The box is empty again: ready for the next one.
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('price-check-field')))
            .controller!
            .text,
        isEmpty,
      );
      // The table: a card per unit, a row per level.
      expect(find.text('carton = 12 bottle'), findsOneWidget);
      expect(find.text('pack = 6 bottle'), findsOneWidget);
      expect(find.text('Half wholesale'), findsNWidgets(3));
      for (final MapEntry(key: level, value: (bottle, carton, pack))
          in PriceCheckShop.prices.entries) {
        String shown(int minor) {
          final digits = '$minor';
          final head = digits.substring(0, digits.length - 3);
          return '$head,${digits.substring(digits.length - 3)} ل.س';
        }

        expect(text(ValueKey('price-check-0-$level')), shown(bottle));
        expect(
          text(ValueKey('price-check-${shop.cartonId}-$level')),
          shown(carton),
        );
        expect(
          text(ValueKey('price-check-${shop.packId}-$level')),
          shown(pack),
        );
      }
      expect(find.byKey(const ValueKey('price-check-customer')), findsNothing);

      // A code and Enter: straight to the product, in its own currency,
      // with the base currency under it.
      await enter(tester, PriceCheckShop.chargerCode);
      expect(text(const ValueKey('price-check-name')),
          PriceCheckShop.chargerName);
      expect(text(const ValueKey('price-check-price')), r'2.50 $');
      expect(text(const ValueKey('price-check-approx-SYP')), '≈ 32,500 ل.س');
    });

    testWidgets('a hardware scanner types the code and Enter, wherever the '
        'focus is: a carton, a put-away product, an unknown code',
        (tester) async {
      await seed(tester);
      await pumpCatalog(tester, database, const PriceCheckScreen());

      Future<void> scan(String code) async {
        for (final digit in code.split('')) {
          await tester.sendKeyDownEvent(
            LogicalKeyboardKey(0x30 + int.parse(digit)),
            character: digit,
          );
          await tester.sendKeyUpEvent(
            LogicalKeyboardKey(0x30 + int.parse(digit)),
          );
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(tester);
      }

      await scan(PriceCheckShop.cartonBarcode);
      expect(text(const ValueKey('price-check-name')), PriceCheckShop.oilName);
      expect(text(const ValueKey('price-check-unit')), 'carton = 12 bottle');
      expect(text(const ValueKey('price-check-price')), '14,000 ل.س');

      await scan(PriceCheckShop.teaBarcode);
      expect(text(const ValueKey('price-check-name')), PriceCheckShop.teaName);
      expect(text(const ValueKey('price-check-price')), '900 ل.س');
      expect(find.byKey(const ValueKey('price-check-inactive')), findsOneWidget);
      // One price, one unit: no table.
      expect(find.byKey(const ValueKey('price-check-table')), findsNothing);

      await scan('6221234567890');
      expect(
          find.byKey(const ValueKey('price-check-not-found')), findsOneWidget);
      expect(find.text('No product found for 6221234567890'), findsOneWidget);
      // …and the next scan works.
      await scan(PriceCheckShop.oilBarcode);
      expect(text(const ValueKey('price-check-price')), '1,250 ل.س');

      // Showing a put-away product did not bring it back.
      final tea = await onDb(
        tester,
        () async =>
            (await ProductRepository(database.db).getById(shop.teaId))!,
      );
      expect(tea.isActive, isFalse);
    });

    testWidgets('a grocery (no levels, no packages): the name, the price, '
        'nothing else', (tester) async {
      FeatureGate.reset();
      await seed(tester);
      await pumpCatalog(tester, database, const PriceCheckScreen());
      await enter(tester, PriceCheckShop.oilCode);
      expect(text(const ValueKey('price-check-price')), '1,250 ل.س');
      expect(find.byKey(const ValueKey('price-check-table')), findsNothing);
      expect(find.text('Wholesale'), findsNothing);
      expect(find.textContaining('carton'), findsNothing);
    });

    testWidgets('from the sale, with a customer on it: their level and '
        'their special price — and the sale is exactly what it was',
        (tester) async {
      await seed(tester);
      await onDb(
        tester,
        () async {
          await SettingsRepository(database.db)
              .setBool(SettingsKeys.priceCheckEnabled, true);
          return true;
        },
      );
      final before = await onDb(tester, () => dumpDatabase(database));
      await pumpCatalog(tester, database, const SaleScreen());
      final scope =
          ProviderScope.containerOf(tester.element(find.byType(SaleScreen)));
      scope.read(saleCustomerProvider.notifier).attach(shop.customer);
      await until(tester, () => scope.read(cartProvider).priceLevelId == 3);

      await tester.tap(find.byType(PopupMenuButton<void>));
      await animated(tester);
      await tester.tap(find.byKey(const ValueKey('sale-menu-price-check')));
      await animated(tester);
      expect(find.byType(PriceCheckScreen), findsOneWidget);

      await enter(tester, PriceCheckShop.oilBarcode);
      expect(text(const ValueKey('price-check-price')), '1,250 ل.س');
      expect(find.byKey(const ValueKey('price-check-customer')), findsOneWidget);
      expect(find.text('Price for ${PriceCheckShop.customerName}'),
          findsOneWidget);
      expect(find.text('Price level: Half wholesale'), findsOneWidget);
      expect(text(const ValueKey('price-check-customer-0')), '1,000 ل.س');
      expect(find.byKey(const ValueKey('price-check-special-0')), findsOneWidget);
      expect(
        text(ValueKey('price-check-customer-${shop.cartonId}')),
        '12,600 ل.س',
      );
      expect(
        find.byKey(ValueKey('price-check-special-${shop.cartonId}')),
        findsNothing,
      );
      expect(
        text(ValueKey('price-check-customer-${shop.packId}')),
        '6,000 ل.س',
      );

      // NOTHING WAS SOLD: the cart is empty, the customer is still on the
      // sale, and the database is what it was.
      await tester.pageBack();
      await animated(tester);
      expect(find.byType(PriceCheckScreen), findsNothing);
      expect(scope.read(cartProvider).lines, isEmpty);
      expect(scope.read(saleCustomerProvider)?.customerId, shop.customerId);
      expect(await onDb(tester, () => dumpDatabase(database)), before);
    });
  });

  group('off until the shop turns it on', () {
    testWidgets('off: no home tile, no item in the sale menu', (tester) async {
      await pumpCatalog(tester, database, const HomeScreen());
      expect(find.byKey(const ValueKey('home-nav-products')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-nav-priceCheck')), findsNothing);

      await pumpCatalog(tester, database, const SaleScreen());
      await tester.tap(find.byType(PopupMenuButton<void>));
      await animated(tester);
      expect(find.text('Quick item'), findsOneWidget);
      expect(find.byKey(const ValueKey('sale-menu-price-check')), findsNothing);
      expect(find.text('Price check'), findsNothing);
    });

    testWidgets('the switch in the settings: stored, and the home tile is '
        'there — right after Products — and opens the price check',
        (tester) async {
      await pumpCatalog(tester, database, const SettingsScreen());
      final tile = find.byKey(const ValueKey('setting-price-check'));
      await reach(tester, tile);
      expect(tester.widget<SwitchListTile>(tile).value, isFalse);
      await tester.tap(tile);
      await settle(tester);
      expect(tester.widget<SwitchListTile>(tile).value, isTrue);
      expect(
        await onDb(
          tester,
          () => SettingsRepository(database.db)
              .getString(SettingsKeys.priceCheckEnabled),
        ),
        '1',
      );

      await pumpCatalog(tester, database, const HomeScreen());
      final tiles = [
        for (final card in tester.widgetList<Card>(
          find.descendant(
            of: find.byKey(const ValueKey('home-tiles')),
            matching: find.byType(Card),
          ),
        ))
          '${(card.key as ValueKey).value}',
      ];
      expect(
        tiles.indexOf('home-nav-priceCheck'),
        tiles.indexOf('home-nav-products') + 1,
        reason: '$tiles',
      );
      await tester.tap(find.byKey(const ValueKey('home-nav-priceCheck')));
      await animated(tester);
      expect(find.byType(PriceCheckScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('price-check-customer')), findsNothing);
    });
  });

  group('price checker mode (a counter device)', () {
    const pin = '2580';
    final checker = find.byType(PriceCheckerScreen);
    final pinDialog = find.byKey(const ValueKey('pin-entry-dialog'));

    Future<void> until(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 80 && !done(); i++) {
        await settle(tester, 4);
      }
      expect(done(), isTrue);
    }

    Future<void> start(WidgetTester tester, {bool withPin = false}) async {
      shop = await onDb(tester, () => PriceCheckShop.seed(database));
      if (withPin) {
        await onDb(tester, () async {
          await PinRepository(SettingsRepository(database.db)).set(pin);
          return true;
        });
      }
      await pumpCatalog(tester, database, const PriceCheckScreen());
      await tester.tap(find.byKey(const ValueKey('price-check-counter')));
      await animated(tester);
      expect(find.byType(PriceCheckerStartDialog), findsOneWidget);
      expect(
        find.text('Leaving asks for the PIN.'),
        withPin ? findsOneWidget : findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('price-checker-start')));
      await animated(tester);
      expect(checker, findsOneWidget);
    }

    testWidgets('Cancel in the dialog starts nothing', (tester) async {
      await pumpCatalog(tester, database, const PriceCheckScreen());
      await tester.tap(find.byKey(const ValueKey('price-check-counter')));
      await animated(tester);
      await tester.tap(find.text('Cancel'));
      await animated(tester);
      expect(checker, findsNothing);
      expect(find.byType(PriceCheckScreen), findsOneWidget);
    });

    testWidgets('back does nothing; a price shows big and goes away by '
        'itself; without a PIN, Exit leaves at once', (tester) async {
      await start(tester);
      expect(find.text('Scan the barcode to see the price'), findsOneWidget);
      // No way to anything else of the app: no app bar, no back button.
      expect(
        find.descendant(of: checker, matching: find.byType(AppBar)),
        findsNothing,
      );
      expect(find.byType(BackButton), findsNothing);

      // The Android back button, twice.
      await tester.binding.handlePopRoute();
      await animated(tester);
      await tester.binding.handlePopRoute();
      await animated(tester);
      expect(checker, findsOneWidget);

      final field = find.descendant(
        of: checker,
        matching: find.byKey(const ValueKey('price-check-field')),
      );
      await tester.enterText(field, PriceCheckShop.oilBarcode);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await settle(tester);
      expect(find.text(PriceCheckShop.oilName), findsOneWidget);
      expect(find.text('1,250 ل.س'), findsWidgets);
      // Back still does nothing with a price on the screen.
      await tester.binding.handlePopRoute();
      await animated(tester);
      expect(checker, findsOneWidget);

      // The next customer starts from "Scan the barcode".
      await tester.pump(PriceCheckerScreen.resetAfter);
      await settle(tester);
      expect(find.text(PriceCheckShop.oilName), findsNothing);
      expect(find.text('Scan the barcode to see the price'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('price-checker-exit')));
      await animated(tester);
      expect(pinDialog, findsNothing);
      expect(checker, findsNothing);
      expect(find.byType(PriceCheckScreen), findsOneWidget);
    });

    testWidgets('with a PIN: Exit asks for it — cancelled or wrong, the '
        'checker stays; right, it leaves', (tester) async {
      await start(tester, withPin: true);

      // Cancelled.
      await tester.tap(find.byKey(const ValueKey('price-checker-exit')));
      await animated(tester);
      expect(pinDialog, findsOneWidget);
      expect(
        find.text('Enter the PIN to leave the price checker.'),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await animated(tester);
      expect(pinDialog, findsNothing);
      expect(checker, findsOneWidget);

      // Wrong.
      await tester.tap(find.byKey(const ValueKey('price-checker-exit')));
      await animated(tester);
      await tester.enterText(
        find.byKey(const ValueKey('pin-entry-field')),
        '0000',
      );
      await tester.tap(find.byKey(const ValueKey('pin-entry-ok')));
      await until(
        tester,
        () => find.textContaining('Wrong').evaluate().isNotEmpty,
      );
      expect(pinDialog, findsOneWidget);
      expect(checker, findsOneWidget);

      // Right.
      await tester.enterText(
        find.byKey(const ValueKey('pin-entry-field')),
        pin,
      );
      await tester.tap(find.byKey(const ValueKey('pin-entry-ok')));
      await until(tester, () => pinDialog.evaluate().isEmpty);
      await animated(tester);
      expect(checker, findsNothing);
      expect(find.byType(PriceCheckScreen), findsOneWidget);
    });
  });

  group('in Arabic, English and Turkish', () {
    for (final language in ['ar', 'en', 'tr']) {
      testWidgets('$language: the screen, a price with every level, the '
          'customer note, not found, the checker', (tester) async {
        final l10n = lookupAppLocalizations(Locale(language));
        shop = await onDb(tester, () => PriceCheckShop.seed(database));
        await pumpCatalog(
          tester,
          database,
          const PriceCheckScreen(forSale: true),
          locale: language,
        );
        final scope = ProviderScope.containerOf(
          tester.element(find.byType(PriceCheckScreen)),
        );
        scope.read(saleCustomerProvider.notifier).attach(shop.customer);
        for (var i = 0;
            i < 40 && scope.read(cartProvider).priceLevelId != 3;
            i++) {
          await settle(tester, 4);
        }

        expect(find.text(l10n.priceCheckTitle), findsOneWidget);
        expect(find.text(l10n.priceCheckIdle), findsOneWidget);
        expect(find.text(l10n.priceCheckIdleHint), findsOneWidget);
        expect(find.text(l10n.priceCheckSearchHint), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey('price-check-field')),
          PriceCheckShop.oilCode,
        );
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await settle(tester);
        expect(find.text(PriceCheckShop.oilName), findsOneWidget);
        // The level names are the shop's, in its language.
        final levels = await onDb(
          tester,
          () => PricingRepository(database.db).levels(activeOnly: true),
        );
        for (final level in levels) {
          expect(find.text(level.nameFor(language)), findsNWidgets(3));
        }
        expect(
          find.text(l10n.priceCheckCustomerPrice(PriceCheckShop.customerName)),
          findsOneWidget,
        );
        expect(
          find.text(l10n.priceCheckCustomerLevel(
            levels.firstWhere((level) => level.id == 3).nameFor(language),
          )),
          findsOneWidget,
        );
        expect(find.text(l10n.cartSpecialPrice), findsNWidgets(2));
        // No message was left untranslated or unfilled.
        for (final widget in tester.widgetList<Text>(find.byType(Text))) {
          expect(widget.data ?? '', isNot(contains('{')));
        }

        await tester.enterText(
          find.byKey(const ValueKey('price-check-field')),
          '999000',
        );
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await settle(tester);
        expect(
          find.byKey(const ValueKey('price-check-not-found')),
          findsOneWidget,
        );
        expect(find.textContaining('999000'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('price-check-counter')));
        await animated(tester);
        expect(find.text(l10n.priceCheckCounterMode), findsOneWidget);
        expect(find.text(l10n.priceCheckCounterStartMessage), findsOneWidget);
        await tester.tap(find.text(l10n.priceCheckCounterStart));
        await animated(tester);
        expect(find.text(l10n.priceCheckCounterPrompt), findsOneWidget);
        expect(find.text(l10n.priceCheckCounterExit), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('price-checker-exit')));
        await animated(tester);
        expect(find.byType(PriceCheckerScreen), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
