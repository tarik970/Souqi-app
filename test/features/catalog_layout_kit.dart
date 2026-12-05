import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/currency_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/unit_repository.dart';
import 'package:souqi/domain/models/currency.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/features/currencies/currency_form_screen.dart';
import 'package:souqi/features/pricing/price_levels_screen.dart';
import 'package:souqi/features/products/bulk_price_screen.dart';
import 'package:souqi/features/products/package_edit_screen.dart';
import 'package:souqi/features/products/product_form_screen.dart';

import 'catalog_test_kit.dart';

/// The wholesale CATALOG screens on the smallest phone this app targets —
/// 360×640, the system font at 1.3, the keyboard up — in English and in
/// Arabic, with names as long as real ones get: nothing may overflow.
///
/// Registered from `layout_overflow_test.dart` (the layout matrix), which
/// owns the database: [database] hands over the one of the running test.
void catalogLayoutTests(AppDatabase Function() database) {
  group('wholesale: catalog', () {
    const phone = Size(360, 640);
    const keyboardInset = 300.0;

    const longProduct = 'زيت زيتون بكر ممتاز عبوة معدنية كبيرة للمطاعم';
    const longLevels = [
      (2, 'جملة للمحلات الصغيرة', 'Wholesale for small shops', -1000),
      (3, 'نص جملة للزبائن الدائمين', 'Half wholesale for regulars', -500),
      (4, 'موزع معتمد في المحافظات', 'Authorised regional distributor', -1750),
      (5, 'سعر خاص بالمطاعم والفنادق', 'Restaurants and hotels price', 250),
    ];

    late Product product;
    late Currency syp;
    late Currency usd;
    late List<PriceLevel> levels;
    late int pieceId;
    late int cartonId;

    setUp(() => FeatureGate.switchOn([Feature.priceLevels, Feature.packages]));
    tearDown(FeatureGate.reset);

    /// All five levels on, with long names and rules; a rounding step on
    /// both currencies; a product with long-named units, a price at every
    /// level and four packages with barcodes and prices of their own.
    Future<void> seed(WidgetTester tester) => onDb(tester, () async {
          final db = database().db;
          final pricing = PricingRepository(db);
          final currencies = CurrencyRepository(db, SettingsRepository(db));
          for (final (id, ar, en, rule) in longLevels) {
            await pricing.saveLevel(PriceLevel(
              id: id,
              nameAr: ar,
              nameEn: en,
              ruleBasisPoints: rule,
            ));
          }
          await currencies.setPriceRounding('SYP', 500);
          await currencies.setPriceRounding('USD', 50);
          final units = UnitRepository(db);
          pieceId = await units.insertCustom('قطعة صغيرة مغلّفة');
          final packageUnits = [
            await units.insertCustom('كرتونة كبيرة للتصدير'),
            await units.insertCustom('شدّة بلاستيكية'),
            await units.insertCustom('علبة هدايا فاخرة'),
            await units.insertCustom('طبلية كاملة'),
          ];
          cartonId = packageUnits.first;
          final products = ProductRepository(db);
          final id = await products.insert(Product(
            name: longProduct,
            code: '1001',
            barcode: '4006381333931',
            kind: ProductKind.goods,
            unitId: pieceId,
            priceMinor: 1250000,
            currencyCode: 'SYP',
          ));
          await pricing.setLevelPrices(id, {2: 1150000, 4: 1050000});
          await pricing.savePackages(id, [
            ProductPackage(
              productId: id,
              unitId: packageUnits[0],
              factorThousandths: 12000,
              barcode: '5901234123457',
              priceMinor: 14500000,
              levelPrices: const {2: 13500000, 3: 14000000},
            ),
            ProductPackage(
              productId: id,
              unitId: packageUnits[1],
              factorThousandths: 6500,
              barcode: '036000291452',
              roundPrice: true,
            ),
            ProductPackage(
              productId: id,
              unitId: packageUnits[2],
              factorThousandths: 2000,
              priceMinor: 2600000,
            ),
            ProductPackage(
              productId: id,
              unitId: packageUnits[3],
              factorThousandths: 480000,
              barcode: 'PALLET-ZAYT-0001-LONG',
            ),
          ]);
          product = (await products.getById(id))!;
          syp = (await currencies.getByCode('SYP'))!;
          usd = (await currencies.getByCode('USD'))!;
          levels = await pricing.levels(activeOnly: true);
          return true;
        });

    Future<void> pumpPhone(
      WidgetTester tester,
      Widget screen, {
      required String locale,
    }) async {
      await pumpCatalog(
        tester,
        database(),
        screen,
        locale: locale,
        size: phone,
        textScale: 1.3,
      );
      await settle(tester, 12);
      expect(tester.takeException(), isNull);
    }

    Future<void> keyboard(WidgetTester tester, {required bool up}) async {
      tester.view.viewInsets = up
          ? FakeViewPadding(
              bottom: keyboardInset * tester.view.devicePixelRatio,
            )
          : FakeViewPadding.zero;
      await settle(tester);
      expect(tester.takeException(), isNull);
    }

    Finder vertical() => find
        .byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        )
        .first;

    /// Drags the page to its end, checking for an overflow on the way.
    Future<void> scrollThrough(WidgetTester tester) async {
      final list = vertical();
      for (var i = 0; i < 40; i++) {
        final position = tester.state<ScrollableState>(list).position;
        if (position.pixels >= position.maxScrollExtent) break;
        await tester.drag(list, const Offset(0, -150));
        await settle(tester, 4);
        expect(tester.takeException(), isNull, reason: 'after $i drags');
      }
    }

    Future<void> to(WidgetTester tester, Finder target) async {
      await tester.scrollUntilVisible(target, 100, scrollable: vertical());
      await tester.ensureVisible(target);
      await settle(tester, 4);
      expect(tester.takeException(), isNull);
    }

    Future<void> tapOn(WidgetTester tester, Finder target) async {
      await to(tester, target);
      await tester.tap(target);
      await animated(tester);
      expect(tester.takeException(), isNull);
    }

    Finder key(String value) => find.byKey(ValueKey(value));

    /// The host has nothing to scroll: its button is simply tapped.
    Future<void> openIt(WidgetTester tester) async {
      await tester.tap(key('open-it'));
      await animated(tester);
      expect(tester.takeException(), isNull);
    }

    /// A bare screen with one button that pushes [page].
    Widget host(Widget Function() page) => Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => TextButton(
                key: const ValueKey('open-it'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    fullscreenDialog: true,
                    builder: (_) => page(),
                  ),
                ),
                child: const Text('open it'),
              ),
            ),
          ),
        );

    for (final locale in ['en', 'ar', 'tr']) {
      testWidgets(
          'the product form fits with four level prices and four packages '
          '($locale)', (tester) async {
        await seed(tester);
        await pumpPhone(
          tester,
          ProductFormScreen(product: product),
          locale: locale,
        );
        for (final id in [2, 3, 4, 5]) {
          await to(tester, key('product-level-price-$id'));
        }
        for (var i = 0; i < 4; i++) {
          await to(tester, key('package-row-$i'));
        }
        await to(tester, key('package-add-why-not'));
        await scrollThrough(tester);

        // Again from the top with the keyboard up, and the row's menu open.
        await pumpPhone(
          tester,
          ProductFormScreen(product: product),
          locale: locale,
        );
        await keyboard(tester, up: true);
        await scrollThrough(tester);
        await keyboard(tester, up: false);
        await tapOn(tester, key('package-menu-3'));
      });

      testWidgets(
          'a new product fits with the features on, before a unit is '
          'chosen ($locale)', (tester) async {
        await seed(tester);
        await pumpPhone(tester, const ProductFormScreen(), locale: locale);
        await keyboard(tester, up: true);
        await to(tester, key('package-add-why-not'));
        await scrollThrough(tester);
      });

      testWidgets('the package page fits, its menu, errors and keyboard '
          '($locale)', (tester) async {
        await seed(tester);
        final packages = await onDb(
          tester,
          () => PricingRepository(database().db).packagesOf(product.id!),
        );
        Widget page(ProductPackage? package) => PackageEditScreen(
              package: package,
              productId: product.id,
              baseUnitId: pieceId,
              // What the product form hands over: the product's own
              // barcode, as typed.
              otherBarcodes: const ['4006381333931'],
              currency: syp,
              retailMinor: product.priceMinor,
              baseLevelPrices: const {2: 1150000, 4: 1050000},
              levels: levels,
            );

        // The carton: its own price, a barcode, a price at every level.
        await pumpPhone(tester, host(() => page(packages.first)),
            locale: locale);
        await openIt(tester);
        expect(find.byType(PackageEditScreen), findsOneWidget);
        expect(key('package-example'), findsOneWidget);
        await keyboard(tester, up: true);
        for (final id in [2, 3, 4, 5]) {
          await to(tester, key('package-level-price-$id'));
        }
        await scrollThrough(tester);
        await keyboard(tester, up: false);

        // The pack: priced by the piece, rounded; then everything wrong at
        // once, so that every error line is on screen.
        await pumpPhone(tester, host(() => page(packages[1])), locale: locale);
        await openIt(tester);
        await tester.enterText(key('package-factor'), '0');
        await to(tester, key('package-barcode'));
        await tester.enterText(key('package-barcode'), '4006381333931');
        await to(tester, key('package-round'));
        await tapOn(tester, key('package-done'));
        expect(find.byType(PackageEditScreen), findsOneWidget);
        await tester.drag(vertical(), const Offset(0, 600));
        await settle(tester, 4);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('package-factor')), findsOneWidget);
        await tester.enterText(key('package-factor'), '6.5');
        await tapOn(tester, key('package-done'));
        // The barcode is the product's own: said under the field.
        expect(find.byType(PackageEditScreen), findsOneWidget);
        await keyboard(tester, up: true);
        await scrollThrough(tester);
        await keyboard(tester, up: false);

        // A new package: the unit menu with its long names, and the
        // new-unit dialog with the keyboard up.
        await pumpPhone(tester, host(() => page(null)), locale: locale);
        await openIt(tester);
        await tester.tap(key('package-unit'));
        await animated(tester);
        expect(tester.takeException(), isNull);
        // (The first item: the ones further down may be under the fold.)
        await tester.tap(find.text(locale == 'ar' ? 'كغ' : 'kg').last);
        await animated(tester);
        expect(tester.takeException(), isNull);
        await tester.tap(key('package-unit-new'));
        await animated(tester);
        expect(key('package-unit-dialog'), findsOneWidget);
        await keyboard(tester, up: true);
        await tester.enterText(
          key('package-unit-name'),
          'صندوق خشبي كبير جداً للشحن البحري',
        );
        await settle(tester, 4);
        expect(tester.takeException(), isNull);
        await keyboard(tester, up: false);
      });

      testWidgets('the price levels screen and its dialog fit ($locale)',
          (tester) async {
        await seed(tester);
        await pumpPhone(tester, const PriceLevelsScreen(), locale: locale);
        for (final id in [1, 2, 3, 4, 5]) {
          await to(tester, key('price-level-$id'));
        }
        await scrollThrough(tester);

        await tapOn(tester, key('price-level-4'));
        expect(key('price-level-dialog'), findsOneWidget);
        await keyboard(tester, up: true);
        // Everything wrong at once: the three error lines.
        await tester.enterText(key('price-level-name-ar'), '');
        await tester.enterText(key('price-level-name-en'), '');
        await tester.enterText(key('price-level-percent'), '100');
        await tester.ensureVisible(key('price-level-save'));
        await tester.tap(key('price-level-save'));
        await animated(tester);
        expect(key('price-level-dialog'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await keyboard(tester, up: false);
        await tester.ensureVisible(key('price-level-cancel'));
        await tester.tap(key('price-level-cancel'));
        await animated(tester);

        // Retail: names only.
        await tester.drag(vertical(), const Offset(0, 800));
        await settle(tester, 4);
        await tapOn(tester, key('price-level-1'));
        await keyboard(tester, up: true);
        expect(tester.takeException(), isNull);
        await keyboard(tester, up: false);
      });

      testWidgets('the currency form fits with the rounding step ($locale)',
          (tester) async {
        await seed(tester);
        await pumpPhone(
          tester,
          CurrencyFormScreen(currency: usd),
          locale: locale,
        );
        await to(tester, key('currency-price-rounding'));
        await keyboard(tester, up: true);
        await scrollThrough(tester);
        await keyboard(tester, up: false);
        await tapOn(tester, key('currency-price-rounding'));

        // A new currency, with the keyboard up.
        await pumpPhone(tester, const CurrencyFormScreen(), locale: locale);
        await keyboard(tester, up: true);
        await to(tester, key('currency-price-rounding'));
        await scrollThrough(tester);
      });

      testWidgets(
          'the bulk price change fits with five levels and package lines '
          '($locale)', (tester) async {
        await seed(tester);
        await pumpPhone(tester, const BulkPriceScreen(), locale: locale);
        for (final id in [1, 2, 3, 4, 5]) {
          expect(key('bulk-level-$id'), findsOneWidget);
        }
        // Retail with the packages' own prices.
        await to(tester, key('bulk-percent'));
        await tester.enterText(key('bulk-percent'), '7.5');
        await settle(tester, 4);
        await keyboard(tester, up: true);
        expect(tester.takeException(), isNull);
        await keyboard(tester, up: false);
        await tapOn(tester, key('bulk-preview'));
        await to(tester, key('bulk-line-${product.id}'));
        final carton = await onDb(
          tester,
          () async => (await PricingRepository(database().db)
                  .packagesOf(product.id!))
              .firstWhere((k) => k.unitId == cartonId)
              .id!,
        );
        await to(tester, key('bulk-line-${product.id}-$carton'));
        await scrollThrough(tester);

        // A level above Retail: its hint, its lines.
        await tester.drag(vertical(), const Offset(0, 3000));
        await settle(tester, 4);
        await tapOn(tester, key('bulk-level-4'));
        expect(key('bulk-level-hint'), findsOneWidget);
        await tapOn(tester, key('bulk-preview'));
        await scrollThrough(tester);
        await to(tester, key('bulk-apply'));
        await tester.tap(key('bulk-apply'));
        await animated(tester);
        expect(tester.takeException(), isNull);
        // The "last change" card, with the level's long name.
        await tester.drag(vertical(), const Offset(0, 3000));
        await settle(tester, 4);
        expect(key('bulk-last'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
