import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/currency_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/unit_repository.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/features/currencies/currency_form_screen.dart';
import 'package:souqi/features/products/bulk_price_screen.dart';
import 'package:souqi/features/products/package_edit_screen.dart';
import 'package:souqi/features/products/product_form_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'catalog_test_kit.dart';

/// The CATALOG side of wholesale, through the real screens: the product
/// form's level prices and packages, the currency's rounding step and the
/// bulk price change's level selector — and, first of all, that none of it
/// is there while the features are off.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late AppDatabase database;
  late PricingRepository pricing;
  late ProductRepository products;

  // One code in its two spellings: the UPC-A and its EAN-13.
  const upcA = '036000291452';
  const ean13 = '0036000291452';
  const otherEan = '4006381333931';

  setUp(() async {
    database = await openTestDb();
    pricing = PricingRepository(database.db);
    products = ProductRepository(database.db);
  });
  tearDown(() async => database.close());

  void wholesaleOn([
    List<Feature> features = const [Feature.priceLevels, Feature.packages],
  ]) {
    FeatureGate.switchOn(features);
    addTearDown(FeatureGate.reset);
  }

  /// The preset unit "piece" and two units to name packages after.
  Future<({int piece, int carton, int pack})> units(WidgetTester tester) =>
      onDb(tester, () async {
        final repository = UnitRepository(database.db);
        final piece = (await repository.list())
            .firstWhere((unit) => unit.nameEn == 'piece')
            .id!;
        return (
          piece: piece,
          carton: await repository.insertCustom('carton'),
          pack: await repository.insertCustom('pack'),
        );
      });

  Future<Product> product(
    WidgetTester tester, {
    String name = 'Sugar',
    int? unitId,
    int price = 1000,
    String? barcode,
  }) =>
      onDb(tester, () async {
        final id = await products.insert(Product(
          name: name,
          barcode: barcode,
          kind: ProductKind.goods,
          unitId: unitId,
          priceMinor: price,
          currencyCode: 'SYP',
        ));
        return (await products.getById(id))!;
      });

  ProductPackage package(
    int productId,
    int unitId,
    int factor, {
    String? barcode,
    int? price,
    Map<int, int> levelPrices = const {},
  }) =>
      ProductPackage(
        productId: productId,
        unitId: unitId,
        factorThousandths: factor,
        barcode: barcode,
        priceMinor: price,
        levelPrices: levelPrices,
      );

  /// A bare screen with one button that pushes [page] — a form pops itself
  /// when it has saved, and needs something to pop to.
  Widget host(Widget Function() page) => Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => page()),
              ),
              child: const Text('open it'),
            ),
          ),
        ),
      );

  Future<void> open(WidgetTester tester, Widget Function() page) async {
    await pumpCatalog(tester, database, host(page));
    await tester.tap(find.text('open it'));
    await animated(tester);
  }

  Future<void> type(WidgetTester tester, Finder field, String text) async {
    await reach(tester, field);
    await tester.enterText(field, text);
    await settle(tester, 4);
  }

  /// Picks [item] in the dropdown [field].
  Future<void> choose(WidgetTester tester, Finder field, String item) async {
    await reachAndTap(tester, field);
    await tester.tap(find.text(item).last);
    await animated(tester);
  }

  Finder key(String value) => find.byKey(ValueKey(value));
  final saveButton = find.widgetWithText(FilledButton, 'Save');
  final priceField = find.widgetWithText(TextFormField, 'Price');
  final packageDone = find.byKey(const ValueKey('package-done'));

  Finder inRow(int index, String text) => find.descendant(
        of: key('package-row-$index'),
        matching: find.textContaining(text),
      );

  Future<void> rowMenu(WidgetTester tester, int index, String item) async {
    await reachAndTap(tester, key('package-menu-$index'));
    await tester.tap(find.text(item).last);
    await animated(tester);
  }

  testWidgets('FEATURES OFF: the product form, the currency form and the '
      'bulk change show nothing new — and leave what is stored alone',
      (tester) async {
    final u = await units(tester);
    final sugar = await product(tester, unitId: u.piece);
    final cartonId = await onDb(tester, () async {
      await pricing.setLevelPrice(sugar.id!, 2, 900);
      final saved = await pricing.savePackages(sugar.id!, [
        package(sugar.id!, u.carton, 12000, price: 11000, barcode: upcA),
      ]);
      return saved.single.id!;
    });

    await open(tester, () => ProductFormScreen(product: sugar));
    expect(find.byType(ProductFormScreen), findsOneWidget);
    expect(find.text('Prices by level'), findsNothing);
    expect(key('product-level-price-2'), findsNothing);
    expect(find.text('Packages'), findsNothing);
    expect(key('package-add'), findsNothing);
    expect(key('package-row-0'), findsNothing);
    // An ordinary edit: the price changes, the wholesale tables do not.
    await type(tester, priceField, '1200');
    await reachAndTap(tester, saveButton);
    expect(find.byType(ProductFormScreen), findsNothing);
    final after = await onDb(tester, () async => (
          product: (await products.getById(sugar.id!))!,
          levels: await pricing.levelPricesOf(sugar.id!),
          packages: await pricing.packagesOf(sugar.id!),
        ));
    expect(after.product.priceMinor, 1200);
    expect(after.levels, {2: 900});
    expect(after.packages.single.id, cartonId);
    expect(after.packages.single.priceMinor, 11000);
    expect(after.packages.single.barcode, ean13);

    await pumpCatalog(tester, database, const CurrencyFormScreen());
    expect(find.text('Decimal places'), findsOneWidget);
    expect(key('currency-price-rounding'), findsNothing);
    expect(find.text('Round calculated prices'), findsNothing);

    await pumpCatalog(tester, database, const BulkPriceScreen());
    expect(find.text('Which price'), findsNothing);
    expect(key('bulk-level-1'), findsNothing);
    expect(key('bulk-level-2'), findsNothing);
    await type(tester, key('bulk-percent'), '10');
    await reachAndTap(tester, key('bulk-preview'));
    expect(key('bulk-line-${sugar.id}'), findsOneWidget);
    expect(key('bulk-line-${sugar.id}-$cartonId'), findsNothing);
    expect(find.text('Apply to 1 product'), findsOneWidget);
    await reachAndTap(tester, key('bulk-apply'));
    final bulk = await onDb(tester, () async => (
          product: (await products.getById(sugar.id!))!,
          levels: await pricing.levelPricesOf(sugar.id!),
          packages: await pricing.packagesOf(sugar.id!),
        ));
    expect(bulk.product.priceMinor, 1320);
    expect(bulk.levels, {2: 900});
    expect(bulk.packages.single.priceMinor, 11000);
    expect(tester.takeException(), isNull);
  });

  testWidgets('LEVEL PRICES: one optional price per active level; the hint '
      'says what an empty one falls back to', (tester) async {
    wholesaleOn([Feature.priceLevels]);
    final u = await units(tester);
    final sugar = await product(tester, unitId: u.piece, price: 1050);
    await onDb(tester, () async {
      // Wholesale = Retail − 10 %, rounded to 50; level 3 is on, without a
      // rule; level 4 is off but once had a price.
      final levels = await pricing.levelMap();
      await pricing
          .saveLevel(levels[2]!.copyWith(ruleBasisPoints: () => -1000));
      await pricing.saveLevel(levels[3]!.copyWith(isActive: true));
      await CurrencyRepository(database.db, SettingsRepository(database.db))
          .setPriceRounding('SYP', 50);
      await pricing.setLevelPrice(sugar.id!, 3, 800);
      await pricing.setLevelPrice(sugar.id!, 4, 600);
      return true;
    });

    await open(tester, () => ProductFormScreen(product: sugar));
    expect(find.text('Prices by level'), findsOneWidget);
    expect(key('product-level-price-1'), findsNothing); // Retail IS the price
    expect(key('product-level-price-4'), findsNothing); // switched off
    expect(key('package-add'), findsNothing); // packages are off
    final wholesale = key('product-level-price-2');
    final half = key('product-level-price-3');
    expect(find.text('Wholesale price'), findsOneWidget);
    expect(find.text('Half wholesale price'), findsOneWidget);
    expect(tester.widget<TextFormField>(wholesale).controller!.text, '');
    expect(tester.widget<TextFormField>(half).controller!.text, '800');
    // 1,050 − 10 % = 945, to the nearest 50.
    expect(find.textContaining('Empty = 950'), findsOneWidget);
    expect(find.textContaining('Empty = 1,050'), findsOneWidget);
    expect(find.textContaining('Retail price'), findsOneWidget);

    // The hints follow the price as it is typed.
    await type(tester, priceField, '2000');
    expect(find.textContaining('Empty = 1,800'), findsOneWidget);
    expect(find.textContaining('Empty = 2,000'), findsOneWidget);

    // Not a price: said under the field, nothing saved.
    await type(tester, wholesale, '17x');
    await reachAndTap(tester, saveButton);
    expect(find.byType(ProductFormScreen), findsOneWidget);
    expect(find.text('Invalid price'), findsOneWidget);

    await type(tester, wholesale, '1700');
    await type(tester, half, '');
    await reachAndTap(tester, saveButton);
    expect(find.byType(ProductFormScreen), findsNothing);
    final after = await onDb(tester, () async => (
          product: (await products.getById(sugar.id!))!,
          levels: await pricing.levelPricesOf(sugar.id!),
        ));
    expect(after.product.priceMinor, 2000);
    // Level 3 was emptied; level 4 was not on the form and keeps its price.
    expect(after.levels, {2: 1700, 4: 600});
    expect(tester.takeException(), isNull);
  });

  testWidgets('PACKAGES: added with a live example, reordered, and saved '
      'with the product in one go', (tester) async {
    wholesaleOn();
    final u = await units(tester);
    final sugar = await product(tester, unitId: u.piece);

    await open(tester, () => ProductFormScreen(product: sugar));
    expect(find.text('Packages'), findsOneWidget);
    expect(key('package-row-0'), findsNothing);

    // A carton of 12 with its own price, barcode and Wholesale price.
    await reachAndTap(tester, key('package-add'));
    expect(find.byType(PackageEditScreen), findsOneWidget);
    expect(find.text('How many piece in one'), findsOneWidget);
    expect(key('package-example'), findsNothing);
    await choose(tester, key('package-unit'), 'carton');
    await type(tester, key('package-factor'), '12');
    // Unit price × quantity until told otherwise.
    expect(
      tester.widget<Text>(key('package-example')).data,
      '1 carton = 12 piece · price 12,000 ل.س',
    );
    await reachAndTap(tester, key('package-price-own'));
    await type(tester, key('package-price'), '11500');
    expect(
      tester.widget<Text>(key('package-example')).data,
      '1 carton = 12 piece · price 11,500 ل.س',
    );
    await type(tester, key('package-barcode'), upcA);
    // Its Wholesale price falls back to its own price while empty.
    expect(find.textContaining('Empty = 11,500'), findsOneWidget);
    await type(tester, key('package-level-price-2'), '10000');
    await reachAndTap(tester, packageDone);
    expect(find.byType(PackageEditScreen), findsNothing);
    expect(inRow(0, '1 carton = 12 piece · price 11,500'), findsOneWidget);
    expect(inRow(0, ean13), findsOneWidget);

    // A pack of 6.5, priced by the piece. The carton's unit is taken.
    await reachAndTap(tester, key('package-add'));
    await reachAndTap(tester, key('package-unit'));
    expect(find.text('carton'), findsNothing);
    expect(find.text('piece'), findsNothing); // the product's own unit
    await tester.tap(find.text('pack').last);
    await animated(tester);
    // Not a quantity: nothing is taken.
    await type(tester, key('package-factor'), '0');
    await reachAndTap(tester, packageDone);
    expect(find.byType(PackageEditScreen), findsOneWidget);
    expect(find.textContaining('Enter a quantity above zero'), findsOneWidget);
    await type(tester, key('package-factor'), '6.5');
    await reachAndTap(tester, packageDone);
    expect(inRow(1, '1 pack = 6.5 piece · price 6,500'), findsOneWidget);

    // The example of a package priced by the piece follows the price.
    await type(tester, priceField, '1100');
    expect(inRow(1, 'price 7,150'), findsOneWidget);
    expect(inRow(0, 'price 11,500'), findsOneWidget);

    // Reordered: the pack first.
    await rowMenu(tester, 1, 'Move up');
    expect(inRow(0, '1 pack'), findsOneWidget);
    expect(inRow(1, '1 carton'), findsOneWidget);

    // Edited: tapping a row opens it as it is.
    await reachAndTap(tester, key('package-row-1'));
    expect(
      tester.widget<TextFormField>(key('package-price')).controller!.text,
      '11500',
    );
    expect(
      tester
          .widget<TextFormField>(key('package-level-price-2'))
          .controller!
          .text,
      '10000',
    );
    await type(tester, key('package-factor'), '24');
    await reachAndTap(tester, packageDone);
    expect(inRow(1, '1 carton = 24 piece'), findsOneWidget);

    // Nothing was written yet.
    expect(
      await onDb(tester, () => pricing.packagesOf(sugar.id!)),
      isEmpty,
    );
    await reachAndTap(tester, saveButton);
    expect(find.byType(ProductFormScreen), findsNothing);
    final after = await onDb(tester, () async => (
          product: (await products.getById(sugar.id!))!,
          packages: await pricing.packagesOf(sugar.id!),
        ));
    expect(after.product.priceMinor, 1100);
    expect(after.packages.map((k) => k.unitId), [u.pack, u.carton]);
    final pack = after.packages.first;
    expect(pack.factorThousandths, 6500);
    expect(pack.priceMinor, isNull);
    expect(pack.barcode, isNull);
    final carton = after.packages.last;
    expect(carton.factorThousandths, 24000);
    expect(carton.priceMinor, 11500);
    expect(carton.barcode, ean13);
    expect(carton.levelPrices, {2: 10000});
    expect(tester.takeException(), isNull);
  });

  testWidgets('PACKAGES: four at most, removed from the menu, only for '
      'goods, and never the product\'s own unit', (tester) async {
    wholesaleOn();
    final u = await units(tester);
    final sugar = await product(tester, unitId: u.piece);
    final ids = await onDb(tester, () async {
      final repository = UnitRepository(database.db);
      final extra = [
        await repository.insertCustom('bundle'),
        await repository.insertCustom('crate'),
      ];
      final saved = await pricing.savePackages(sugar.id!, [
        package(sugar.id!, u.carton, 12000),
        package(sugar.id!, u.pack, 6000),
        package(sugar.id!, extra[0], 24000),
        package(sugar.id!, extra[1], 48000),
      ]);
      return [for (final k in saved) k.id!];
    });

    await open(tester, () => ProductFormScreen(product: sugar));
    for (var i = 0; i < 4; i++) {
      expect(key('package-row-$i'), findsOneWidget);
    }
    await reach(tester, key('package-add'));
    expect(tester.widget<TextButton>(key('package-add')).onPressed, isNull);
    expect(find.text('A product can have up to 4 packages'), findsOneWidget);

    await rowMenu(tester, 3, 'Remove package');
    expect(key('package-row-3'), findsNothing);
    expect(tester.widget<TextButton>(key('package-add')).onPressed, isNotNull);
    expect(key('package-add-why-not'), findsNothing);

    // The product's unit cannot be one a package is named after.
    await choose(tester, find.byType(DropdownButtonFormField<int>), 'carton');
    await reachAndTap(tester, saveButton);
    expect(find.byType(ProductFormScreen), findsOneWidget);
    expect(
      find.text('One of the packages below is named after this unit'),
      findsOneWidget,
    );
    expect(
      (await onDb(tester, () => pricing.packagesOf(sugar.id!)))
          .map((k) => k.id),
      ids,
    );
    await choose(tester, find.byType(DropdownButtonFormField<int>), 'piece');
    await reachAndTap(tester, saveButton);
    expect(find.byType(ProductFormScreen), findsNothing);
    expect(
      (await onDb(tester, () => pricing.packagesOf(sugar.id!)))
          .map((k) => k.id),
      ids.take(3),
    );

    // A new product: no unit yet, so no package yet; a service has none.
    await open(tester, () => const ProductFormScreen());
    await reach(tester, key('package-add'));
    expect(tester.widget<TextButton>(key('package-add')).onPressed, isNull);
    expect(
      find.text("Choose the product's unit first: a package is counted in it."),
      findsOneWidget,
    );
    await reachAndTap(tester, find.text('Card / service'));
    expect(find.text('Packages'), findsNothing);
    expect(key('package-add'), findsNothing);

    // An existing product made a service loses its packages on Save — once
    // the seller has said yes to that.
    final current = await onDb(
      tester,
      () async => (await products.getById(sugar.id!))!,
    );
    await open(tester, () => ProductFormScreen(product: current));
    expect(key('package-row-2'), findsOneWidget);
    await reachAndTap(tester, find.text('Card / service'));
    await reachAndTap(tester, saveButton);
    expect(key('packages-remove-dialog'), findsOneWidget);
    expect(find.textContaining('This product has packages (3)'), findsOneWidget);
    // "Cancel": nothing saved, the form still open, the packages kept.
    await tester.tap(find.text('Cancel'));
    await animated(tester);
    expect(key('packages-remove-dialog'), findsNothing);
    expect(find.byType(ProductFormScreen), findsOneWidget);
    expect(await onDb(tester, () => pricing.packagesOf(sugar.id!)), hasLength(3));
    expect(
      (await onDb(tester, () async => (await products.getById(sugar.id!))!))
          .kind,
      ProductKind.goods,
    );
    // Back to goods: the packages are still on the form.
    await reachAndTap(tester, find.text('Goods'));
    expect(key('package-row-2'), findsOneWidget);
    // A service after all, and yes.
    await reachAndTap(tester, find.text('Card / service'));
    await reachAndTap(tester, saveButton);
    await tester.tap(key('packages-remove-confirm'));
    await animated(tester);
    expect(find.byType(ProductFormScreen), findsNothing);
    expect(await onDb(tester, () => pricing.packagesOf(sugar.id!)), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a product whose packages the form does not show (the feature '
      'switched off since) is not made a service without asking either',
      (tester) async {
    final u = await units(tester);
    final sugar = await product(tester, unitId: u.piece);
    await onDb(
      tester,
      () => pricing.savePackages(sugar.id!, [
        package(sugar.id!, u.carton, 12000),
      ]),
    );
    // Packages OFF: no section on the form.
    await open(tester, () => ProductFormScreen(product: sugar));
    expect(key('package-add'), findsNothing);
    await reachAndTap(tester, find.text('Card / service'));
    await reachAndTap(tester, saveButton);
    expect(key('packages-remove-dialog'), findsOneWidget);
    expect(find.textContaining('This product has packages (1)'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await animated(tester);
    expect(find.byType(ProductFormScreen), findsOneWidget);
    expect(await onDb(tester, () => pricing.packagesOf(sugar.id!)), hasLength(1));

    // A product without packages becomes a service without a question.
    final tea = await product(tester, name: 'Tea', unitId: u.piece);
    await open(tester, () => ProductFormScreen(product: tea));
    await reachAndTap(tester, find.text('Card / service'));
    await reachAndTap(tester, saveButton);
    expect(key('packages-remove-dialog'), findsNothing);
    expect(
      (await onDb(tester, () async => (await products.getById(tea.id!))!))
          .kind,
      ProductKind.service,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('ONE BARCODE, ONE THING TO SELL: a package\'s barcode is '
      'checked against products, packages and the form itself',
      (tester) async {
    wholesaleOn();
    final u = await units(tester);
    final sugar = await product(tester, unitId: u.piece, barcode: otherEan);
    final tea = await product(tester, name: 'Tea', unitId: u.piece);
    await onDb(tester, () async {
      // Tea's carton carries the code as an EAN-13.
      await pricing.savePackages(tea.id!, [
        package(tea.id!, u.carton, 6000, barcode: ean13),
      ]);
      return true;
    });

    await open(tester, () => ProductFormScreen(product: sugar));
    await reachAndTap(tester, key('package-add'));
    await choose(tester, key('package-unit'), 'carton');
    await type(tester, key('package-factor'), '12');

    // Another product's package — typed in the other spelling, a UPC-A.
    await type(tester, key('package-barcode'), upcA);
    await reachAndTap(tester, packageDone);
    expect(find.byType(PackageEditScreen), findsOneWidget);
    expect(find.text('This barcode belongs to «Tea»'), findsOneWidget);

    // The product's own barcode, as it stands in the form.
    await type(tester, key('package-barcode'), otherEan);
    expect(find.text('This barcode belongs to «Tea»'), findsNothing);
    await reachAndTap(tester, packageDone);
    expect(find.byType(PackageEditScreen), findsOneWidget);
    expect(
      find.text('This barcode is already on this product or on another of '
          'its packages'),
      findsOneWidget,
    );

    // A free one is taken.
    await type(tester, key('package-barcode'), '5901234123457');
    await reachAndTap(tester, packageDone);
    expect(find.byType(PackageEditScreen), findsNothing);
    expect(inRow(0, '5901234123457'), findsOneWidget);

    // A second package cannot have the first one's.
    await reachAndTap(tester, key('package-add'));
    await choose(tester, key('package-unit'), 'pack');
    await type(tester, key('package-factor'), '6');
    await type(tester, key('package-barcode'), '5901234123457');
    await reachAndTap(tester, packageDone);
    expect(find.byType(PackageEditScreen), findsOneWidget);
    expect(find.textContaining('already on this product'), findsOneWidget);
    await type(tester, key('package-barcode'), '');
    await reachAndTap(tester, packageDone);
    expect(find.byType(PackageEditScreen), findsNothing);

    // Nor can the product take its own package's barcode…
    await type(tester, key('product-barcode'), '5901234123457');
    await reachAndTap(tester, saveButton);
    expect(find.byType(ProductFormScreen), findsOneWidget);
    expect(find.textContaining('already on this product'), findsOneWidget);
    // …or the one Tea's carton carries.
    await type(tester, key('product-barcode'), upcA);
    await reachAndTap(tester, saveButton);
    expect(find.byType(ProductFormScreen), findsOneWidget);
    // (Named since app 1.4.6.)
    expect(find.text('This barcode belongs to «Tea»'), findsOneWidget);
    expect(await onDb(tester, () => pricing.packagesOf(sugar.id!)), isEmpty);

    await type(tester, key('product-barcode'), otherEan);
    await reachAndTap(tester, saveButton);
    expect(find.byType(ProductFormScreen), findsNothing);
    final saved = await onDb(tester, () => pricing.packagesOf(sugar.id!));
    expect(saved.map((k) => k.barcode), ['5901234123457', null]);
    // The scanner finds the carton, not the product.
    final hit = await onDb(
      tester,
      () async => (await pricing.packageByBarcode('5901234123457'))!,
    );
    expect(hit.product.id, sugar.id);
    expect(hit.package.unitId, u.carton);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a NEW UNIT typed on the package page becomes a unit of the '
      'shop; an existing name is chosen, not made twice', (tester) async {
    wholesaleOn();
    final u = await units(tester);
    final sugar = await product(tester, unitId: u.piece);
    final before = await onDb(
      tester,
      () async => (await UnitRepository(database.db).list()).length,
    );

    await open(tester, () => ProductFormScreen(product: sugar));
    await reachAndTap(tester, key('package-add'));
    final unitName = key('package-unit-name');

    await reachAndTap(tester, key('package-unit-new'));
    expect(key('package-unit-dialog'), findsOneWidget);
    await tester.enterText(unitName, 'شدّة');
    await tester.tap(key('package-unit-save'));
    await animated(tester);
    expect(key('package-unit-dialog'), findsNothing);
    final all = await onDb(tester, () => UnitRepository(database.db).list());
    expect(all, hasLength(before + 1));
    expect(all.last.nameAr, 'شدّة');
    // Chosen in the dropdown.
    expect(find.text('شدّة'), findsOneWidget);
    await type(tester, key('package-factor'), '6');
    expect(
      tester.widget<Text>(key('package-example')).data,
      '1 شدّة = 6 piece · price 6,000 ل.س',
    );

    // A name the shop already has: that unit, no second one.
    await reachAndTap(tester, key('package-unit-new'));
    await tester.enterText(unitName, ' Carton ');
    await tester.tap(key('package-unit-save'));
    await animated(tester);
    expect(
      await onDb(
        tester,
        () async => (await UnitRepository(database.db).list()).length,
      ),
      before + 1,
    );
    expect(
      tester.widget<Text>(key('package-example')).data,
      '1 carton = 6 piece · price 6,000 ل.س',
    );

    // The product's own unit is not a package of it.
    await reachAndTap(tester, key('package-unit-new'));
    await tester.enterText(unitName, 'piece');
    await tester.tap(key('package-unit-save'));
    await animated(tester);
    expect(
      find.text('This product already has a package of this unit'),
      findsOneWidget,
    );
    // Cancelled: nothing changes.
    await reachAndTap(tester, key('package-unit-new'));
    await tester.tap(key('package-unit-cancel'));
    await animated(tester);

    await reachAndTap(tester, packageDone);
    expect(inRow(0, '1 carton = 6 piece'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('THE CURRENCY\'S ROUNDING STEP: offered while a wholesale '
      'feature is on, shown in the currency\'s own units, and saved',
      (tester) async {
    wholesaleOn([Feature.packages]);
    final currencies =
        CurrencyRepository(database.db, SettingsRepository(database.db));
    final usd = await onDb(
      tester,
      () async => (await currencies.getByCode('USD'))!,
    );
    expect(usd.priceRoundMinor, 1);

    await open(tester, () => CurrencyFormScreen(currency: usd));
    final rounding = key('currency-price-rounding');
    expect(find.text('Round calculated prices'), findsOneWidget);
    expect(
      find.descendant(of: rounding, matching: find.text('No rounding')),
      findsOneWidget,
    );
    // 50 minor units of a 2-decimal currency are 0.50.
    await choose(tester, rounding, 'To the nearest 0.50');
    await reachAndTap(tester, saveButton);
    expect(find.byType(CurrencyFormScreen), findsNothing);
    final saved = await onDb(
      tester,
      () async => (await currencies.getByCode('USD'))!,
    );
    expect(saved.priceRoundMinor, 50);
    expect(saved.nameEn, usd.nameEn);

    // Opened again it shows what was saved.
    await open(tester, () => CurrencyFormScreen(currency: saved));
    expect(
      find.descendant(
        of: rounding,
        matching: find.text('To the nearest 0.50'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('THE BULK CHANGE BY LEVEL: Retail by default; another level '
      'changes only the prices set for it — and undo takes it back',
      (tester) async {
    wholesaleOn();
    final u = await units(tester);
    final sugar = await product(tester, unitId: u.piece);
    final tea = await product(tester, name: 'Tea', unitId: u.piece);
    final cartonId = await onDb(tester, () async {
      await pricing.setLevelPrice(sugar.id!, 2, 900);
      final saved = await pricing.savePackages(sugar.id!, [
        package(sugar.id!, u.carton, 12000,
            price: 11000, levelPrices: {2: 10000}),
      ]);
      return saved.single.id!;
    });

    await pumpCatalog(tester, database, const BulkPriceScreen());
    expect(find.text('Which price'), findsOneWidget);
    // The active levels; level 3 is off.
    expect(tester.widget<ChoiceChip>(key('bulk-level-1')).selected, isTrue);
    expect(tester.widget<ChoiceChip>(key('bulk-level-2')).selected, isFalse);
    expect(key('bulk-level-3'), findsNothing);

    // Retail, with packages on: the carton's own price is in it.
    await type(tester, key('bulk-percent'), '10');
    await reachAndTap(tester, key('bulk-preview'));
    expect(key('bulk-line-${sugar.id}'), findsOneWidget);
    expect(key('bulk-line-${tea.id}'), findsOneWidget);
    await reach(tester, key('bulk-line-${sugar.id}-$cartonId'));
    expect(find.text('Sugar · carton'), findsOneWidget);
    expect(find.text('Apply to 3 prices'), findsOneWidget);

    // Wholesale: only what was set for Wholesale. The preview starts over.
    await reachAndTap(tester, key('bulk-level-2'));
    expect(key('bulk-apply'), findsNothing);
    expect(
      find.textContaining('Changes only the prices that were set for '
          'Wholesale'),
      findsOneWidget,
    );
    await reachAndTap(tester, key('bulk-preview'));
    expect(key('bulk-line-${tea.id}'), findsNothing);
    expect(
      tester.widget<Text>(key('bulk-new-${sugar.id}')).data,
      contains('990'),
    );
    expect(
      tester.widget<Text>(key('bulk-new-${sugar.id}-$cartonId')).data,
      contains('11,000'),
    );
    await reachAndTap(tester, find.text('Apply to 2 prices'));
    expect(find.text('New prices saved: 2'), findsOneWidget);
    var now = await onDb(tester, () async => (
          sugar: (await products.getById(sugar.id!))!.priceMinor,
          levels: await pricing.levelPricesOf(sugar.id!),
          carton: (await pricing.packagesOf(sugar.id!)).single,
        ));
    expect(now.sugar, 1000);
    expect(now.levels, {2: 990});
    expect(now.carton.priceMinor, 11000);
    expect(now.carton.levelPrices, {2: 11000});

    // The last change says which level it was, and can be undone.
    await reach(tester, key('bulk-last'));
    expect(find.textContaining('Price level: Wholesale'), findsOneWidget);
    await reachAndTap(tester, key('bulk-undo'));
    now = await onDb(tester, () async => (
          sugar: (await products.getById(sugar.id!))!.priceMinor,
          levels: await pricing.levelPricesOf(sugar.id!),
          carton: (await pricing.packagesOf(sugar.id!)).single,
        ));
    expect(now.levels, {2: 900});
    expect(now.carton.levelPrices, {2: 10000});
    expect(key('bulk-last'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
