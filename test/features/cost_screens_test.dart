import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/sale_costing.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/unit_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/currency.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/domain/models/profit.dart';
import 'package:souqi/domain/models/tax.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/products/bulk_cost_screen.dart';
import 'package:souqi/features/products/cost_providers.dart';
import 'package:souqi/features/products/package_edit_screen.dart';
import 'package:souqi/features/products/product_form_screen.dart';
import 'package:souqi/features/products/products_screen.dart';
import 'package:souqi/features/sale/sale_invoice_screen.dart';
import 'package:souqi/features/sale/sale_providers.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/features/settings/profit_settings.dart';
import 'package:souqi/features/settings/settings_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'catalog_test_kit.dart';
import 'invoice_test_utils.dart';

/// COST PRICES (app 1.2.0) on the real screens, over a real database: the
/// product form's cost and the package's, the "below cost" note of the sale
/// screen, Settings → Profit & expenses, and the bulk cost change — and,
/// first of all, that none of it is there while the shop has not switched
/// the profit feature on.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    // A tap that lands on nothing must fail the test, not pass it vacuously.
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late AppDatabase database;
  late ProductRepository products;
  late PricingRepository pricing;

  setUp(() async {
    database = await openTestDb();
    products = ProductRepository(database.db);
    pricing = PricingRepository(database.db);
  });
  tearDown(() async {
    FeatureGate.reset();
    await database.close();
  });

  void profitOn([List<Feature> more = const []]) =>
      FeatureGate.switchOn([Feature.profit, ...more]);

  Finder key(String value) => find.byKey(ValueKey(value));
  final saveButton = find.widgetWithText(FilledButton, 'Save');
  final priceField = find.widgetWithText(TextFormField, 'Price');
  final costField = key('product-cost');
  final pinDialog = key('pin-entry-dialog');

  String textOf(WidgetTester tester, Finder field) =>
      tester.widget<TextFormField>(field).controller!.text;

  Future<void> type(WidgetTester tester, Finder field, String text) async {
    await reach(tester, field);
    await tester.enterText(field, text);
    await settle(tester, 4);
  }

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

  Future<void> setting(WidgetTester tester, String key, bool value) =>
      tester.runAsync(
        () => SettingsRepository(database.db).setBool(key, value),
      );

  /// A PIN, and "PIN to open settings, archive and statistics" on.
  Future<void> adminPin(WidgetTester tester, {bool adminLock = true}) =>
      tester.runAsync(() async {
        final settings = SettingsRepository(database.db);
        await PinRepository(settings).set('2580');
        if (adminLock) {
          await settings.setBool(SettingsKeys.adminRequirePin, true);
        }
      });

  Future<void> enterPin(WidgetTester tester) async {
    expect(pinDialog, findsOneWidget);
    await tester.enterText(key('pin-entry-field'), '2580');
    await tester.tap(key('pin-entry-ok'));
    // Checking a PIN is slow on purpose: wait for the dialog to go.
    for (var i = 0; i < 40 && pinDialog.evaluate().isNotEmpty; i++) {
      await settle(tester, 8);
    }
    await animated(tester);
    expect(pinDialog, findsNothing);
  }

  Future<int> pieceUnit(WidgetTester tester) => onDb(
        tester,
        () async => (await UnitRepository(database.db).list())
            .firstWhere((unit) => unit.nameEn == 'piece')
            .id!,
      );

  Future<Product> product(
    WidgetTester tester, {
    String name = 'Sugar',
    int? unitId,
    int price = 1000,
    int? cost = 750,
    String costCurrency = 'SYP',
    bool favorite = false,
  }) =>
      onDb(tester, () async {
        // Goods need a unit: without one the form does not save.
        unitId ??= (await UnitRepository(database.db).list())
            .firstWhere((unit) => unit.nameEn == 'piece')
            .id;
        final id = await products.insert(Product(
          name: name,
          kind: ProductKind.goods,
          unitId: unitId,
          priceMinor: price,
          currencyCode: 'SYP',
          costMinor: cost,
          costCurrencyCode: cost == null ? null : costCurrency,
          isFavorite: favorite,
        ));
        return (await products.getById(id))!;
      });

  Future<Product> stored(WidgetTester tester, Product product) =>
      onDb(tester, () async => (await products.getById(product.id!))!);

  /// The dollar gets a rate (a fresh shop has none: it is not usable yet).
  Future<void> dollarAt(WidgetTester tester, int pounds) => tester.runAsync(
        () => database.db.update(
          'currencies',
          {
            'rate_num': pounds,
            'rate_den': 1,
            'rate_updated_at': DateTime.utc(2026).millisecondsSinceEpoch,
          },
          where: 'code = ?',
          whereArgs: ['USD'],
        ),
      );

  group('the product form', () {
    testWidgets('PROFIT OFF: no cost anywhere — and an edit CARRIES the cost '
        'the product has', (tester) async {
      final sugar = await product(tester);
      await open(tester, () => ProductFormScreen(product: sugar));
      expect(find.byType(ProductFormScreen), findsOneWidget);
      expect(costField, findsNothing);
      expect(key('product-cost-hidden'), findsNothing);
      expect(key('product-cost-currency'), findsNothing);
      expect(find.text('Cost'), findsNothing);

      // An ordinary edit: the price changes, the cost does not.
      await type(tester, priceField, '1200');
      await reachAndTap(tester, saveButton);
      expect(find.byType(ProductFormScreen), findsNothing);
      final after = await stored(tester, sugar);
      expect(after.priceMinor, 1200);
      expect(after.costMinor, 750, reason: 'a save that drops the cost');
      expect(after.costCurrencyCode, 'SYP');
      expect(tester.takeException(), isNull);
    });

    testWidgets('PROFIT ON: the cost is there as stored, says what a unit '
        'earns, and is saved as typed', (tester) async {
      profitOn();
      final sugar = await product(tester);
      await open(tester, () => ProductFormScreen(product: sugar));
      expect(costField, findsOneWidget);
      expect(textOf(tester, costField), '750');
      // 1,000 − 750 = 250, a quarter of the price.
      expect(find.textContaining('Profit per unit: 250'), findsOneWidget);
      expect(find.textContaining('25'), findsWidgets);

      // The hint follows the cost and the price as they are typed.
      await type(tester, costField, '1200');
      expect(find.text('The price is below this cost'), findsOneWidget);
      await type(tester, priceField, '1500');
      expect(find.text('The price is below this cost'), findsNothing);
      expect(find.textContaining('Profit per unit: 300'), findsOneWidget);

      // Not an amount: said under the field, nothing saved.
      await type(tester, costField, '12x');
      await reachAndTap(tester, saveButton);
      expect(find.byType(ProductFormScreen), findsOneWidget);
      expect(find.text('Enter a cost, or leave it empty'), findsOneWidget);
      expect((await stored(tester, sugar)).costMinor, 750);

      await type(tester, costField, '800');
      await reachAndTap(tester, saveButton);
      expect(find.byType(ProductFormScreen), findsNothing);
      final after = await stored(tester, sugar);
      expect(after.priceMinor, 1500);
      expect(after.costMinor, 800);
      expect(after.costCurrencyCode, 'SYP');
      expect(tester.takeException(), isNull);
    });

    testWidgets('an edit that does not touch the cost keeps it — a cost in '
        'another currency too', (tester) async {
      profitOn();
      await dollarAt(tester, 13000);
      // Bought in dollars (0.05 USD), sold in pounds.
      final sugar = await product(tester, cost: 5, costCurrency: 'USD');
      await open(tester, () => ProductFormScreen(product: sugar));
      expect(textOf(tester, costField), '0.05');
      expect(key('product-cost-currency'), findsOneWidget);
      // 0.05 USD = 650 pounds: below the price of 1,000, nothing to warn of;
      // two currencies: no "profit per unit" figure in neither.
      expect(find.text('The price is below this cost'), findsNothing);
      expect(find.textContaining('Profit per unit'), findsNothing);
      // The price drops under it: 600 < 650.
      await type(tester, priceField, '600');
      expect(find.text('The price is below this cost'), findsOneWidget);
      await type(tester, find.widgetWithText(TextFormField, 'Name'), 'Sugar 1kg');
      await reachAndTap(tester, saveButton);
      expect(find.byType(ProductFormScreen), findsNothing);
      final after = await stored(tester, sugar);
      expect(after.name, 'Sugar 1kg');
      expect(after.priceMinor, 600);
      expect(after.costMinor, 5);
      expect(after.costCurrencyCode, 'USD');
    });

    testWidgets('the cost currency is chosen beside the cost', (tester) async {
      profitOn();
      await dollarAt(tester, 13000);
      final sugar = await product(tester, cost: null);
      await open(tester, () => ProductFormScreen(product: sugar));
      expect(textOf(tester, costField), '');
      // A product that never had a cost: the price's currency.
      await type(tester, costField, '0.07');
      await reachAndTap(tester, key('product-cost-currency'));
      await tester.tap(find.text('USD').last);
      await animated(tester);
      await reachAndTap(tester, saveButton);
      expect(find.byType(ProductFormScreen), findsNothing);
      final after = await stored(tester, sugar);
      expect(after.costMinor, 7);
      expect(after.costCurrencyCode, 'USD');
      expect(after.currencyCode, 'SYP');
    });

    testWidgets('CLEARED = cost unknown (NULL), never zero; a typed zero is '
        'a cost of zero', (tester) async {
      profitOn();
      final sugar = await product(tester);
      await open(tester, () => ProductFormScreen(product: sugar));
      await type(tester, costField, '');
      expect(find.textContaining('Profit per unit'), findsNothing);
      await reachAndTap(tester, saveButton);
      expect(find.byType(ProductFormScreen), findsNothing);
      var after = await stored(tester, sugar);
      expect(after.costMinor, isNull);
      final row = await onDb(
        tester,
        () async => (await database.db.query('products',
                where: 'id = ?', whereArgs: [sugar.id]))
            .single,
      );
      expect(row['cost_minor'], isNull);
      // The sale knows nothing of a cost either.
      final cost = await onDb(
        tester,
        () => SaleCosting.costOf(database.db, sugar.id!),
      );
      expect(cost.costFor(packageId: null), isNull);

      // Given away by the supplier: 0 is a cost, and is stored as one.
      await open(tester, () => ProductFormScreen(product: after));
      expect(textOf(tester, costField), '');
      await type(tester, costField, '0');
      await reachAndTap(tester, saveButton);
      after = await stored(tester, sugar);
      expect(after.costMinor, 0);
      expect(after.costCurrencyCode, 'SYP');
    });

    testWidgets('a new product is saved with its cost', (tester) async {
      profitOn();
      await open(tester, () => const ProductFormScreen());
      await type(tester, find.widgetWithText(TextFormField, 'Name'), 'Rice');
      await reachAndTap(tester, find.byType(DropdownButtonFormField<int>));
      await tester.tap(find.text('kg').last);
      await animated(tester);
      await type(tester, priceField, '900');
      await type(tester, costField, '650');
      await reachAndTap(tester, saveButton);
      expect(find.byType(ProductFormScreen), findsNothing);
      final rice = await onDb(
        tester,
        () async => (await database.db.query('products')).single,
      );
      expect(rice['name'], 'Rice');
      expect(rice['cost_minor'], 650);
      expect(rice['cost_currency_code'], 'SYP');
    });

    testWidgets('THE ADMIN PIN hides the cost from a cashier — whose save '
        'leaves it as it was; the owner unlocks it with the PIN',
        (tester) async {
      profitOn();
      await adminPin(tester);
      final sugar = await product(tester);

      // The cashier: the cost is not on the form, only that it is hidden.
      await open(tester, () => ProductFormScreen(product: sugar));
      expect(costField, findsNothing);
      expect(find.text('750'), findsNothing);
      expect(key('product-cost-hidden'), findsOneWidget);
      expect(find.text('The cost is hidden'), findsOneWidget);
      await type(tester, priceField, '1100');
      await reachAndTap(tester, saveButton);
      expect(find.byType(ProductFormScreen), findsNothing);
      var after = await stored(tester, sugar);
      expect(after.priceMinor, 1100);
      expect(after.costMinor, 750, reason: 'a save that drops the cost');
      expect(after.costCurrencyCode, 'SYP');

      // "Show" asks for the PIN; without it nothing is shown.
      await open(tester, () => ProductFormScreen(product: after));
      await reachAndTap(tester, key('product-cost-show'));
      expect(pinDialog, findsOneWidget);
      await tester.tap(find.descendant(
        of: pinDialog,
        matching: find.text('Cancel'),
      ));
      await animated(tester);
      expect(costField, findsNothing);
      expect(key('product-cost-hidden'), findsOneWidget);

      // With it: the cost as stored, and what is typed is saved.
      await reachAndTap(tester, key('product-cost-show'));
      await enterPin(tester);
      expect(key('product-cost-hidden'), findsNothing);
      expect(textOf(tester, costField), '750');
      await type(tester, costField, '780');
      await reachAndTap(tester, saveButton);
      expect(find.byType(ProductFormScreen), findsNothing);
      after = await stored(tester, sugar);
      expect(after.costMinor, 780);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a PIN alone (no "PIN to open settings") does not hide the '
        'cost', (tester) async {
      profitOn();
      await adminPin(tester, adminLock: false);
      final sugar = await product(tester);
      await open(tester, () => ProductFormScreen(product: sugar));
      expect(key('product-cost-hidden'), findsNothing);
      expect(textOf(tester, costField), '750');
    });
  });

  group('the package page', () {
    Future<({int carton, int pack})> packageUnits(WidgetTester tester) =>
        onDb(tester, () async {
          final units = UnitRepository(database.db);
          return (
            carton: await units.insertCustom('carton'),
            pack: await units.insertCustom('pack'),
          );
        });

    Future<List<ProductPackage>> packages(WidgetTester tester, Product p) =>
        onDb(tester, () => pricing.packagesOf(p.id!));

    testWidgets('a package has a cost of its own, or counts the unit cost × '
        'what is in it — and the form carries it through every save',
        (tester) async {
      profitOn([Feature.packages]);
      final piece = await pieceUnit(tester);
      await packageUnits(tester);
      final sugar = await product(tester, unitId: piece);

      await open(tester, () => ProductFormScreen(product: sugar));
      await reachAndTap(tester, key('package-add'));
      expect(find.byType(PackageEditScreen), findsOneWidget);
      await reachAndTap(tester, key('package-unit'));
      await tester.tap(find.text('carton').last);
      await animated(tester);
      await type(tester, key('package-factor'), '12');
      // Empty: 12 × 750.
      await reach(tester, key('package-cost'));
      expect(textOf(tester, key('package-cost')), '');
      expect(find.textContaining('Empty = 9,000'), findsOneWidget);
      // Not an amount: nothing is taken.
      await type(tester, key('package-cost'), '8x');
      await reachAndTap(tester, key('package-done'));
      expect(find.byType(PackageEditScreen), findsOneWidget);
      expect(find.text('Enter a cost, or leave it empty'), findsOneWidget);
      await type(tester, key('package-cost'), '8500');
      await reachAndTap(tester, key('package-done'));
      expect(find.byType(PackageEditScreen), findsNothing);

      // A pack of 6 without a cost of its own.
      await reachAndTap(tester, key('package-add'));
      await reachAndTap(tester, key('package-unit'));
      await tester.tap(find.text('pack').last);
      await animated(tester);
      await type(tester, key('package-factor'), '6');
      await reachAndTap(tester, key('package-done'));
      await reachAndTap(tester, saveButton);
      expect(find.byType(ProductFormScreen), findsNothing);

      var saved = await packages(tester, sugar);
      expect(saved.map((k) => k.costMinor), [8500, null]);
      final cartonId = saved.first.id!;
      var cost = await onDb(tester,
          () => SaleCosting.costOf(database.db, sugar.id!, packageId: cartonId));
      expect(cost.costFor(packageId: cartonId)!.unitMinor, 8500);
      expect(cost.costFor(packageId: cartonId)!.basis, CostBasis.unit);
      cost = await onDb(
        tester,
        () => SaleCosting.costOf(database.db, sugar.id!,
            packageId: saved.last.id),
      );
      expect(cost.costFor(packageId: saved.last.id)!.unitMinor, 750);
      expect(cost.costFor(packageId: saved.last.id)!.basis, CostBasis.base);

      // Opened again: the carton's cost is there; an edit of something else
      // (its barcode) keeps it.
      var current = await stored(tester, sugar);
      await open(tester, () => ProductFormScreen(product: current));
      await reachAndTap(tester, key('package-row-0'));
      await reach(tester, key('package-cost'));
      expect(textOf(tester, key('package-cost')), '8500');
      await type(tester, key('package-barcode'), '4006381333931');
      await reachAndTap(tester, key('package-done'));
      await reachAndTap(tester, saveButton);
      saved = await packages(tester, sugar);
      expect(saved.first.id, cartonId);
      expect(saved.first.barcode, '4006381333931');
      expect(saved.first.costMinor, 8500, reason: 'a save that drops the cost');

      // The product's cost is cleared: the carton keeps its own, and the
      // currency it is in.
      current = await stored(tester, sugar);
      await open(tester, () => ProductFormScreen(product: current));
      await type(tester, costField, '');
      await reachAndTap(tester, saveButton);
      current = await stored(tester, sugar);
      expect(current.costMinor, isNull);
      expect(current.costCurrencyCode, 'SYP');
      expect((await packages(tester, sugar)).first.costMinor, 8500);

      // PROFIT OFF, packages still on: the package page has no cost field,
      // and saving the package and the product keeps the stored cost.
      FeatureGate.reset();
      FeatureGate.switchOn([Feature.packages]);
      await open(tester, () => ProductFormScreen(product: current));
      expect(costField, findsNothing);
      await reachAndTap(tester, key('package-row-0'));
      expect(find.byType(PackageEditScreen), findsOneWidget);
      expect(key('package-cost'), findsNothing);
      await type(tester, key('package-factor'), '10');
      await reachAndTap(tester, key('package-done'));
      await reachAndTap(tester, saveButton);
      expect(find.byType(ProductFormScreen), findsNothing);
      saved = await packages(tester, sugar);
      expect(saved.first.factorThousandths, 10000);
      expect(saved.first.costMinor, 8500, reason: 'a save that drops the cost');
      expect((await stored(tester, sugar)).costCurrencyCode, 'SYP');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the admin PIN hides the package cost with the product\'s; '
        'a cashier\'s edit keeps both', (tester) async {
      profitOn([Feature.packages]);
      await adminPin(tester);
      final piece = await pieceUnit(tester);
      final units = await packageUnits(tester);
      final sugar = await product(tester, unitId: piece);
      await onDb(
        tester,
        () => pricing.savePackages(sugar.id!, [
          ProductPackage(
            productId: sugar.id!,
            unitId: units.carton,
            factorThousandths: 12000,
            costMinor: 8500,
          ),
        ]),
      );
      await open(tester, () => ProductFormScreen(product: sugar));
      expect(key('product-cost-hidden'), findsOneWidget);
      await reachAndTap(tester, key('package-row-0'));
      expect(key('package-cost'), findsNothing);
      expect(find.text('8500'), findsNothing);
      await type(tester, key('package-factor'), '24');
      await reachAndTap(tester, key('package-done'));
      await reachAndTap(tester, saveButton);
      expect(find.byType(ProductFormScreen), findsNothing);
      final saved = await packages(tester, sugar);
      expect(saved.single.factorThousandths, 24000);
      expect(saved.single.costMinor, 8500);
      expect((await stored(tester, sugar)).costMinor, 750);
    });
  });

  group('below cost', () {
    const syp = Currency(
      code: 'SYP',
      nameAr: 'ليرة',
      nameEn: 'Pound',
      decimalPlaces: 0,
      rate: RateFraction.one,
    );
    final usd = Currency(
      code: 'USD',
      nameAr: 'دولار',
      nameEn: 'Dollar',
      decimalPlaces: 2,
      rate: const RateFraction(13000, 1),
      rateUpdatedAt: DateTime.utc(2026),
    );
    const usdNoRate = Currency(
      code: 'USD',
      nameAr: 'دولار',
      nameEn: 'Dollar',
      decimalPlaces: 2,
      rate: RateFraction.one,
    );
    CurrencyContext ctx({Currency? dollar, TaxConfig? tax}) =>
        CurrencyContext.of(
          [syp, dollar ?? usd],
          baseCode: 'SYP',
          tax: tax ?? TaxConfig.off,
        );

    CartLine line({
      int price = 1000,
      String currency = 'SYP',
      int? productId = 1,
      int? packageId,
      int? factor,
      int? taxRateBp,
    }) =>
        CartLine(
          productId: productId,
          name: 'Sugar',
          unitPriceMinor: price,
          priceCurrencyCode: currency,
          qtyThousandths: 3000,
          packageId: packageId,
          packageFactorThousandths: factor,
          taxRateBp: taxRateBp,
        );

    ProductCost cost(int? unit, {String? currency = 'SYP', int? package}) =>
        ProductCost(
          costMinor: unit,
          currencyCode: unit == null && package == null ? null : currency,
          packageCosts: package == null ? const {} : {7: package},
        );

    test('a line under its cost, at it, above it; unknown cost = no warning',
        () {
      bool below(CartLine l, ProductCost c, [CurrencyContext? context]) =>
          isLineBelowCost(line: l, cost: c, ctx: context ?? ctx());
      expect(below(line(price: 999), cost(1000)), isTrue);
      expect(below(line(price: 1000), cost(1000)), isFalse);
      expect(below(line(price: 1001), cost(1000)), isFalse);
      // The quantity plays no part: it is a price per unit.
      expect(below(line(price: 0), cost(0)), isFalse);
      // No cost; a typed item.
      expect(below(line(price: 1), cost(null)), isFalse);
      expect(below(line(price: 1, productId: null), cost(1000)), isFalse);
    });

    test('across currencies, exactly; no usable rate = no warning', () {
      bool below(CartLine l, ProductCost c, [CurrencyContext? context]) =>
          isLineBelowCost(line: l, cost: c, ctx: context ?? ctx());
      // Cost 0.50 USD = 6,500 pounds.
      expect(below(line(price: 6499), cost(50, currency: 'USD')), isTrue);
      expect(below(line(price: 6500), cost(50, currency: 'USD')), isFalse);
      // Priced in dollars, costed in pounds: 0.49 USD = 6,370 < 6,400.
      expect(below(line(price: 49, currency: 'USD'), cost(6400)), isTrue);
      expect(below(line(price: 50, currency: 'USD'), cost(6400)), isFalse);
      // The dollar has no rate yet: nothing is said, on either side.
      final noRate = ctx(dollar: usdNoRate);
      expect(
        below(line(price: 1), cost(50, currency: 'USD'), noRate),
        isFalse,
      );
      expect(
        below(line(price: 1, currency: 'USD'), cost(6400), noRate),
        isFalse,
      );
    });

    test('a package: its own cost, or the unit cost × what is in it', () {
      bool below(CartLine l, ProductCost c) =>
          isLineBelowCost(line: l, cost: c, ctx: ctx());
      // A carton of 12 with its own cost of 11,000.
      final own = cost(1000, package: 11000);
      expect(
        below(line(price: 10999, packageId: 7, factor: 12000), own),
        isTrue,
      );
      expect(
        below(line(price: 11000, packageId: 7, factor: 12000), own),
        isFalse,
      );
      // Without one: 12 × 1,000; a pack of 2.5 × 1,001 = 2,502.5.
      final base = cost(1000);
      expect(
        below(line(price: 11999, packageId: 8, factor: 12000), base),
        isTrue,
      );
      expect(
        below(line(price: 12000, packageId: 8, factor: 12000), base),
        isFalse,
      );
      final odd = cost(1001);
      expect(below(line(price: 2502, packageId: 8, factor: 2500), odd), isTrue);
      expect(
        below(line(price: 2503, packageId: 8, factor: 2500), odd),
        isFalse,
      );
    });

    test('prices that INCLUDE the tax are compared without it', () {
      const included = TaxConfig(enabled: true, defaultRateBp: 2000);
      const excluded = TaxConfig(
        enabled: true,
        pricesIncludeTax: false,
        defaultRateBp: 2000,
      );
      bool below(CartLine l, TaxConfig tax) => isLineBelowCost(
            line: l,
            cost: cost(1000),
            ctx: ctx(tax: tax),
          );
      // 1,199 with 20 % in it is 999.17 for the shop; 1,200 is 1,000.
      expect(below(line(price: 1199), included), isTrue);
      expect(below(line(price: 1200), included), isFalse);
      // The line's own rate (10 %): 1,099 → 999.09; 1,100 → 1,000.
      expect(below(line(price: 1099, taxRateBp: 1000), included), isTrue);
      expect(below(line(price: 1100, taxRateBp: 1000), included), isFalse);
      // Tax added on top: the price is what the shop earns.
      expect(below(line(price: 1000), excluded), isFalse);
      expect(below(line(price: 999), excluded), isTrue);
    });

    Future<ProviderContainer> pumpSale(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            databaseProvider.overrideWithValue(database),
            appLocaleProvider
                .overrideWith(() => AppLocaleNotifier(const Locale('en'))),
          ],
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: SaleScreen(),
          ),
        ),
      );
      await settle(tester);
      return ProviderScope.containerOf(
        tester.element(find.byType(SaleScreen)),
        listen: false,
      );
    }

    CartLine cartLine(Product p, {int? price}) => CartLine(
          productId: p.id,
          name: p.name,
          unitPriceMinor: price ?? p.priceMinor,
          priceCurrencyCode: 'SYP',
          qtyThousandths: 1000,
        );

    final warning = find.text('Below cost');

    testWidgets('THE SALE SCREEN: a quiet note on the line — and Save is '
        'still one tap', (tester) async {
      profitOn();
      await setting(tester, SettingsKeys.warnBelowCost, true);
      // Sugar costs 750, tea has no cost.
      final sugar = await product(tester);
      final tea = await product(tester, name: 'Tea', cost: null);
      final container = await pumpSale(tester);
      final cart = container.read(cartProvider.notifier);

      // At the list price (1,000): nothing to say.
      cart.add(cartLine(sugar));
      await settle(tester);
      expect(find.text('Sugar'), findsWidgets);
      expect(warning, findsNothing);

      // A second line of it at 700, and tea at 1: only the sugar at 700.
      cart.add(cartLine(sugar, price: 700));
      cart.add(cartLine(tea, price: 1));
      await settle(tester);
      final lines = container.read(cartProvider).lines;
      expect(lines, hasLength(3));
      expect(warning, findsOneWidget);
      expect(key('cart-line-below-cost-${lines[1].id}'), findsOneWidget);
      expect(key('cart-line-below-cost-${lines[0].id}'), findsNothing);
      expect(key('cart-line-below-cost-${lines[2].id}'), findsNothing);

      // The price is put right: the note goes.
      cart.replace(lines[1].copyWith(unitPriceMinor: 750));
      await settle(tester);
      expect(warning, findsNothing);
      cart.replace(
        container.read(cartProvider).lines[1].copyWith(unitPriceMinor: 749),
      );
      await settle(tester);
      expect(warning, findsOneWidget);

      // It never stops the sale: one tap on Save, no dialog, the invoice.
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await animated(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SaleInvoiceScreen), findsOneWidget);
      final saved = await onDb(
        tester,
        () => database.db.query('invoice_items', orderBy: 'sort_order, id'),
      );
      expect(saved, hasLength(3));
      // The line sold below its cost is saved as it was: 749 for 750.
      expect(saved[1]['net_base_minor'], 749);
      expect(saved[1]['cost_base_minor'], 750);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no note unless the owner asked for it, and none while the '
        'profit feature is off', (tester) async {
      final sugar = await product(tester);

      // Profit on, the warning off (the default).
      profitOn();
      var container = await pumpSale(tester);
      container.read(cartProvider.notifier).add(cartLine(sugar, price: 100));
      await settle(tester);
      expect(find.text('Sugar'), findsWidgets);
      expect(warning, findsNothing);

      // The warning on, the feature off.
      FeatureGate.reset();
      await setting(tester, SettingsKeys.warnBelowCost, true);
      container = await pumpSale(tester);
      container.read(cartProvider.notifier).add(cartLine(sugar, price: 100));
      await settle(tester);
      expect(find.text('Sugar'), findsWidgets);
      expect(warning, findsNothing);

      // Both on.
      profitOn();
      container = await pumpSale(tester);
      container.read(cartProvider.notifier).add(cartLine(sugar, price: 100));
      await settle(tester);
      expect(warning, findsOneWidget);
    });
  });

  group('settings: profit & expenses', () {
    late List<AppRestartNotice?> restarts;
    setUp(() => restarts = []);

    Future<void> pump(WidgetTester tester, Widget home) async {
      // Tall: the whole settings list is on screen, so a finder that finds
      // nothing means "not there", not "not scrolled to".
      tester.view.physicalSize = const Size(1200, 9000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            databaseProvider.overrideWithValue(database),
            appLocaleProvider
                .overrideWith(() => AppLocaleNotifier(const Locale('en'))),
            nativeBridgeProvider.overrideWithValue(FakeNativeBridge()),
            appRestartProvider.overrideWithValue((restartedOn, notice) async {
              expect(restartedOn, same(database));
              restarts.add(notice);
            }),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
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
      expect(tester.takeException(), isNull);
    }

    Widget alone() => Scaffold(
          body: ListView(children: const [ProfitSettingsSection()]),
        );

    bool switchOf(WidgetTester tester, String switchKey) =>
        tester.widget<SwitchListTile>(key(switchKey)).value;

    Future<bool> storedBool(WidgetTester tester, String settingKey) => onDb(
          tester,
          () => SettingsRepository(database.db).getBool(settingKey),
        );

    testWidgets('a license without the feature: nothing, not even a header',
        (tester) async {
      FeatureGate.applyWithout([Feature.profit]);
      await pump(tester, alone());
      expect(key('setting-profit-section'), findsNothing);
      expect(key('setting-profit'), findsNothing);
      expect(find.text('Profit & expenses'), findsNothing);

      await pump(tester, const SettingsScreen());
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(key('setting-profit'), findsNothing);
      expect(key('setting-warn-below-cost'), findsNothing);
      expect(find.text('Profit & expenses'), findsNothing);
    });

    testWidgets('licensed: one switch, off — switched on it is stored, put '
        'in force and the app starts over; then the warning can be chosen',
        (tester) async {
      await pump(tester, const SettingsScreen());
      expect(key('setting-profit-section'), findsOneWidget);
      expect(switchOf(tester, 'setting-profit'), isFalse);
      // Nothing else of it while it is off.
      expect(key('setting-warn-below-cost'), findsNothing);

      await tester.tap(key('setting-profit'));
      await animated(tester);
      expect(featureOn(Feature.profit), isTrue);
      expect(await storedBool(tester, SettingsKeys.profitEnabled), isTrue);
      expect(restarts, hasLength(1));
      expect(tester.takeException(), isNull);

      // The app started over: the settings as they are built now.
      await pump(tester, const SettingsScreen());
      expect(switchOf(tester, 'setting-profit'), isTrue);
      expect(switchOf(tester, 'setting-warn-below-cost'), isFalse);
      expect(find.text('Warn when selling below cost'), findsOneWidget);
      await tester.tap(key('setting-warn-below-cost'));
      await animated(tester);
      expect(switchOf(tester, 'setting-warn-below-cost'), isTrue);
      expect(await storedBool(tester, SettingsKeys.warnBelowCost), isTrue);
      // A setting of the feature, not a feature: no restart for it.
      expect(restarts, hasLength(1));
      await tester.tap(key('setting-warn-below-cost'));
      await animated(tester);
      expect(await storedBool(tester, SettingsKeys.warnBelowCost), isFalse);

      // Switched off again: stored, in force, started over — and the cost
      // of a product is still in the database.
      final sugar = await product(tester);
      await tester.tap(key('setting-profit'));
      await animated(tester);
      expect(featureOn(Feature.profit), isFalse);
      expect(await storedBool(tester, SettingsKeys.profitEnabled), isFalse);
      expect(restarts, hasLength(2));
      expect((await stored(tester, sugar)).costMinor, 750);
      await pump(tester, alone());
      expect(switchOf(tester, 'setting-profit'), isFalse);
      expect(key('setting-warn-below-cost'), findsNothing);
    });
  });

  group('bulk cost change', () {
    late Product sugar, bread, oil, tea;

    // The menu of the app bar (each row of the list has one of its own).
    final productsMenu = find.descendant(
      of: find.byType(AppBar),
      matching: find.byType(PopupMenuButton<void>),
    );

    Future<void> seed(WidgetTester tester) async {
      await dollarAt(tester, 13000);
      sugar = await product(tester, name: 'Sugar', cost: 2600);
      bread = await product(tester, name: 'Bread', cost: 1000);
      oil = await product(tester, name: 'Oil', cost: 1299, costCurrency: 'USD');
      tea = await product(tester, name: 'Tea', cost: null);
    }

    Future<int?> costOf(WidgetTester tester, Product p) async =>
        (await stored(tester, p)).costMinor;

    Future<List<Object?>> auditActions(WidgetTester tester) => onDb(
          tester,
          () async => [
            for (final row
                in await database.db.query('audit_log', orderBy: 'id'))
              row['action'],
          ],
        );

    testWidgets('PROFIT OFF: the products menu has no "Change costs"',
        (tester) async {
      await seed(tester);
      await pumpCatalog(tester, database, const ProductsScreen());
      await tester.tap(productsMenu);
      await animated(tester);
      expect(key('products-bulk-price'), findsOneWidget);
      expect(key('products-bulk-cost'), findsNothing);
      expect(find.text('Change costs'), findsNothing);
    });

    testWidgets('PROFIT ON: reached from the products menu, where the bulk '
        'price change is', (tester) async {
      profitOn();
      await seed(tester);
      await pumpCatalog(tester, database, const ProductsScreen());
      await tester.tap(productsMenu);
      await animated(tester);
      expect(key('products-bulk-price'), findsOneWidget);
      await tester.tap(key('products-bulk-cost'));
      await animated(tester);
      expect(find.byType(BulkCostScreen), findsOneWidget);
      expect(find.text('Change costs'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('behind the admin PIN when the shop set one for its settings',
        (tester) async {
      profitOn();
      await seed(tester);
      await adminPin(tester);
      await pumpCatalog(tester, database, const ProductsScreen());
      await tester.tap(productsMenu);
      await animated(tester);
      await tester.tap(key('products-bulk-cost'));
      await animated(tester);
      expect(pinDialog, findsOneWidget);
      expect(find.byType(BulkCostScreen), findsNothing);
      await tester.tap(find.descendant(
        of: pinDialog,
        matching: find.text('Cancel'),
      ));
      await animated(tester);
      expect(find.byType(BulkCostScreen), findsNothing);

      await tester.tap(productsMenu);
      await animated(tester);
      await tester.tap(key('products-bulk-cost'));
      await animated(tester);
      await enterPin(tester);
      expect(find.byType(BulkCostScreen), findsOneWidget);
    });

    testWidgets('preview, apply, undo: every cost by one percentage; the '
        'products without a cost are counted and left alone', (tester) async {
      profitOn();
      await seed(tester);
      await pumpCatalog(tester, database, const BulkCostScreen());
      expect(key('bulk-cost-last'), findsNothing);

      // Not a percentage: said under the field.
      await reachAndTap(tester, key('bulk-cost-preview'));
      expect(find.textContaining('Enter a percentage'), findsOneWidget);
      expect(key('bulk-cost-preview-count'), findsNothing);

      await type(tester, key('bulk-cost-percent'), '10');
      await reachAndTap(tester, key('bulk-cost-preview'));
      expect(find.text('Costs that change: 3 of 3'), findsOneWidget);
      expect(
        find.text('Without a cost (left as they are): 1'),
        findsOneWidget,
      );
      expect(key('bulk-cost-line-${tea.id}'), findsNothing);
      String next(Product p) =>
          tester.widget<Text>(key('bulk-cost-new-${p.id}')).data!;
      expect(next(sugar), contains('2,860'));
      expect(next(bread), contains('1,100'));
      // 12.99 USD + 10 % = 14.29, in its own currency.
      expect(next(oil), contains('14.29'));
      // Nothing is written by looking.
      expect(await costOf(tester, sugar), 2600);

      // Changing anything throws the preview away.
      await reachAndTap(tester, key('bulk-cost-round-50'));
      expect(key('bulk-cost-preview-count'), findsNothing);
      expect(key('bulk-cost-apply'), findsNothing);
      await reachAndTap(tester, key('bulk-cost-preview'));
      expect(next(sugar), contains('2,850'));

      expect(find.text('Apply to 3 costs'), findsOneWidget);
      await reachAndTap(tester, key('bulk-cost-apply'));
      expect(find.text('New costs saved: 3'), findsOneWidget);
      expect(await costOf(tester, sugar), 2850);
      expect(await costOf(tester, bread), 1100);
      expect(await costOf(tester, oil), 1450);
      expect(await costOf(tester, tea), isNull);
      // No price moved.
      expect((await stored(tester, sugar)).priceMinor, 1000);
      expect(await auditActions(tester), ['COST_BULK_CHANGE']);

      // The card of the last change, and its one step of undo.
      await tester.drag(key('bulk-cost'), const Offset(0, 3000));
      await settle(tester, 4);
      expect(key('bulk-cost-last'), findsOneWidget);
      expect(find.textContaining('costs: 3'), findsOneWidget);
      await reachAndTap(tester, key('bulk-cost-undo'));
      expect(find.text('The old costs are back: 3'), findsOneWidget);
      expect(await costOf(tester, sugar), 2600);
      expect(await costOf(tester, bread), 1000);
      expect(await costOf(tester, oil), 1299);
      expect(key('bulk-cost-last'), findsNothing);
      expect(
        await auditActions(tester),
        ['COST_BULK_CHANGE', 'COST_BULK_UNDO'],
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('one cost currency; lowering; nothing costed = said so',
        (tester) async {
      profitOn();
      await seed(tester);
      await pumpCatalog(tester, database, const BulkCostScreen());
      await reachAndTap(tester, key('bulk-cost-scope-currency'));
      await reachAndTap(tester, key('bulk-cost-currency'));
      await tester.tap(find.text('USD').last);
      await animated(tester);
      await reachAndTap(tester, find.text('Lower'));
      await type(tester, key('bulk-cost-percent'), '5');
      await reachAndTap(tester, key('bulk-cost-preview'));
      expect(find.text('Costs that change: 1 of 1'), findsOneWidget);
      // One currency: a product without a cost is not in the choice at all.
      expect(key('bulk-cost-without'), findsNothing);
      expect(find.text('Apply to 1 cost'), findsOneWidget);
      await reachAndTap(tester, key('bulk-cost-apply'));
      // 12.99 − 5 % = 12.34.
      expect(await costOf(tester, oil), 1234);
      expect(await costOf(tester, sugar), 2600);

      // A shop that has no costs yet.
      await tester.runAsync(
        () => database.db.update(
          'products',
          {'cost_minor': null, 'cost_currency_code': null},
        ),
      );
      await pumpCatalog(tester, database, const BulkCostScreen());
      await type(tester, key('bulk-cost-percent'), '10');
      await reachAndTap(tester, key('bulk-cost-preview'));
      expect(find.textContaining('No product in this choice has a cost yet'),
          findsOneWidget);
      expect(key('bulk-cost-apply'), findsNothing);
      expect(key('bulk-cost-without'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('with a PIN set: asked before the costs change and before '
        'the undo', (tester) async {
      profitOn();
      await seed(tester);
      await adminPin(tester, adminLock: false);
      await pumpCatalog(tester, database, const BulkCostScreen());
      await type(tester, key('bulk-cost-percent'), '10');
      await reachAndTap(tester, key('bulk-cost-preview'));
      await reachAndTap(tester, key('bulk-cost-apply'));
      expect(pinDialog, findsOneWidget);
      expect(
        find.text('Enter the PIN to change many costs at once.'),
        findsOneWidget,
      );
      // Without the PIN nothing changes.
      await tester.tap(find.descendant(
        of: pinDialog,
        matching: find.text('Cancel'),
      ));
      await animated(tester);
      expect(await costOf(tester, sugar), 2600);
      expect(await auditActions(tester), isEmpty);

      await reachAndTap(tester, key('bulk-cost-apply'));
      await enterPin(tester);
      expect(await costOf(tester, sugar), 2860);

      await tester.drag(key('bulk-cost'), const Offset(0, 3000));
      await settle(tester, 4);
      await reachAndTap(tester, key('bulk-cost-undo'));
      expect(pinDialog, findsOneWidget);
      await tester.tap(find.descendant(
        of: pinDialog,
        matching: find.text('Cancel'),
      ));
      await animated(tester);
      expect(await costOf(tester, sugar), 2860);
      await reachAndTap(tester, key('bulk-cost-undo'));
      await enterPin(tester);
      expect(await costOf(tester, sugar), 2600);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a package\'s own cost is a line of its own', (tester) async {
      profitOn([Feature.packages]);
      final piece = await pieceUnit(tester);
      final carton = await onDb(
        tester,
        () => UnitRepository(database.db).insertCustom('carton'),
      );
      final rice = await product(tester, name: 'Rice', unitId: piece);
      final saved = await onDb(
        tester,
        () => pricing.savePackages(rice.id!, [
          ProductPackage(
            productId: rice.id!,
            unitId: carton,
            factorThousandths: 12000,
            costMinor: 8500,
          ),
        ]),
      );
      final cartonId = saved.single.id!;
      await pumpCatalog(tester, database, const BulkCostScreen());
      await type(tester, key('bulk-cost-percent'), '20');
      await reachAndTap(tester, key('bulk-cost-preview'));
      expect(find.text('Costs that change: 2 of 2'), findsOneWidget);
      expect(find.text('Rice · carton'), findsOneWidget);
      expect(
        tester.widget<Text>(key('bulk-cost-new-${rice.id}-$cartonId')).data,
        contains('10,200'),
      );
      await reachAndTap(tester, key('bulk-cost-apply'));
      expect(await costOf(tester, rice), 900);
      final after = await onDb(tester, () => pricing.packagesOf(rice.id!));
      expect(after.single.costMinor, 10200);
    });
  });
}
