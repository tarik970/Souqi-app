import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/features/sale/quantity_sheet.dart';
import 'package:souqi/features/sale/sale_providers.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';

/// WHOLESALE on the sale screen: the price-level chip, re-pricing when the
/// level or the customer changes (lines priced by hand keep their price),
/// the package chips of the quantity sheet, package barcodes, and a new
/// item typed at a level — and, first of all, that none of it shows while
/// the features are off.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late AppDatabase database;
  late int sugar;
  late int tea;
  late int piece;
  late int carton;
  late int cartonPackage;
  late int ahmad;

  /// The carton's own barcode, and the sugar's.
  const cartonBarcode = '5901234123457';
  const sugarBarcode = '6221234567890';

  Future<void> settle(WidgetTester tester, [int rounds = 12]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    await tester.pump();
  }

  /// The bottom sheet slides in over 250 ms.
  Future<void> sheetSettled(WidgetTester tester) => settle(tester, 24);

  Future<T> db<T extends Object>(
    WidgetTester tester,
    Future<T> Function() action,
  ) async {
    final result = await tester.runAsync(action);
    if (result == null) throw StateError('runAsync returned no result');
    return result;
  }

  Future<int> favorite(String name, int price, {int? unitId, String? barcode}) =>
      database.db.insert('products', {
        'name': name,
        'name_norm': name.toLowerCase(),
        'barcode': barcode,
        'kind': 'GOODS',
        'unit_id': unitId,
        'price_minor': price,
        'currency_code': 'SYP',
        'is_favorite': 1,
        'is_active': 1,
        'created_at': 0,
        'updated_at': 0,
      });

  Future<int> unit(String ar, String en) => database.db.insert('units', {
        'name_ar': ar,
        'name_en': en,
        'is_preset': 0,
        'is_active': 1,
        'sort_order': 90,
      });

  /// A wholesaler's catalog: sugar by the piece at 1,000 (850 wholesale)
  /// with a carton of 12 that has its own barcode, tea at 500 (400
  /// wholesale), and Ahmad — a wholesale customer whose sugar is 790.
  setUp(() async {
    database = await openTestDb();
    piece = await unit('قطعة', 'pc');
    carton = await unit('كرتونة', 'carton');
    sugar = await favorite('Sugar', 1000, unitId: piece, barcode: sugarBarcode);
    tea = await favorite('Tea', 500);
    final pricing = PricingRepository(database.db);
    await pricing.setLevelPrice(sugar, 2, 850);
    await pricing.setLevelPrice(tea, 2, 400);
    cartonPackage = (await pricing.savePackages(sugar, [
      ProductPackage(
        productId: sugar,
        unitId: carton,
        factorThousandths: 12000,
        barcode: cartonBarcode,
      ),
    ]))
        .single
        .id!;
    ahmad = await CustomerRepository(database.db).insert(
      const Customer(
        name: 'Ahmad',
        priceLevelId: 2,
        address: 'Damascus, Mazzeh',
      ),
    );
    await pricing.setCustomerPrice(
      customerId: ahmad,
      productId: sugar,
      priceMinor: 790,
    );
  });

  tearDown(() async {
    FeatureGate.reset();
    await database.close();
  });

  Future<void> pumpSale(WidgetTester tester) async {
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
  }

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(SaleScreen)));

  String totalText(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const ValueKey('cart-total'))).data!;

  /// What the price field of the open sheet shows.
  Finder sheetPrice(String text) => find.descendant(
        of: find.byKey(const ValueKey('price-field')),
        matching: find.text(text),
      );

  Finder levelChip(String name) => find.descendant(
        of: find.byKey(const ValueKey('sale-level-chip')),
        matching: find.text(name),
      );

  String hintOf(WidgetTester tester, int lineId) => tester
      .widget<Text>(find.byKey(ValueKey('cart-line-hint-$lineId')))
      .data!;

  String detailOf(WidgetTester tester, int lineId) => tester
      .widget<Text>(find.byKey(ValueKey('cart-line-detail-$lineId')))
      .data!;

  /// Opens [name] from the favorites bar: its quantity sheet.
  Future<void> open(WidgetTester tester, String name) async {
    await tester.tap(find.widgetWithText(FilledButton, name));
    await sheetSettled(tester);
    expect(find.byType(QuantitySheet), findsOneWidget);
  }

  Future<void> add(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await sheetSettled(tester);
    expect(find.byType(QuantitySheet), findsNothing);
  }

  Future<void> tapKeys(WidgetTester tester, String digits) async {
    for (final digit in digits.split('')) {
      await tester.tap(find.byKey(ValueKey('keypad-$digit')));
      await tester.pump();
    }
    await settle(tester, 2);
  }

  /// Types a price over the one the open sheet shows.
  Future<void> typePrice(WidgetTester tester, String digits) async {
    await tester.tap(find.byKey(const ValueKey('price-field')));
    await tester.pump();
    await tapKeys(tester, digits);
  }

  Future<void> chooseLevel(WidgetTester tester, int levelId) async {
    await tester.tap(find.byKey(const ValueKey('sale-level-chip')));
    await sheetSettled(tester);
    await tester.tap(find.byKey(ValueKey('sale-level-$levelId')));
    await sheetSettled(tester);
  }

  /// What a hardware scanner does with the search box focused.
  Future<void> scan(WidgetTester tester, String code) async {
    await tester.enterText(
        find.byKey(const ValueKey('sale-search-field')), code);
    await settle(tester);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('sale-save')));
    await settle(tester, 24);
  }

  Future<Map<String, Object?>> lastInvoice(WidgetTester tester) => db(
      tester,
      () async =>
          (await database.db.query('invoices', orderBy: 'id DESC', limit: 1))
              .single);

  Future<List<Map<String, Object?>>> itemsOf(WidgetTester tester, Object? id) =>
      db(
        tester,
        () => database.db.query('invoice_items',
            where: 'invoice_id = ?', whereArgs: [id], orderBy: 'sort_order'),
      );

  testWidgets('with the features OFF the sale is the sale it always was: no '
      'level chip, the shop\'s unit chips, the product\'s own price, a '
      'package barcode nobody knows, nothing new on the invoice',
      (tester) async {
    await pumpSale(tester);
    expect(find.byKey(const ValueKey('sale-level-chip')), findsNothing);

    await open(tester, 'Sugar');
    expect(find.byKey(const ValueKey('package-chip-base')), findsNothing);
    expect(find.byKey(ValueKey('package-chip-$cartonPackage')), findsNothing);
    expect(find.byKey(ValueKey('unit-chip-$piece')), findsOneWidget);
    expect(find.byKey(ValueKey('unit-chip-$carton')), findsOneWidget);
    expect(sheetPrice('1,000'), findsOneWidget);
    await add(tester);
    expect(totalText(tester), '1,000 ل.س');

    // A wholesale customer changes nothing either.
    containerOf(tester).read(saleCustomerProvider.notifier).attach(
          SaleCustomer(customerId: ahmad, name: 'Ahmad', priceLevelId: 2),
        );
    await settle(tester);
    expect(totalText(tester), '1,000 ل.س');
    expect(containerOf(tester).read(cartProvider).priceLevelId, isNull);
    expect(find.byKey(const ValueKey('cart-line-hint-1')), findsNothing);

    // The carton's barcode is not a product's: unknown, as before.
    await scan(tester, cartonBarcode);
    expect(totalText(tester), '1,000 ل.س');
    expect(find.byKey(const ValueKey('code-not-found-new')), findsOneWidget);
    ScaffoldMessenger.of(tester.element(find.byType(SaleScreen)))
        .removeCurrentSnackBar();
    await settle(tester);

    await save(tester);
    final invoice = await lastInvoice(tester);
    expect(invoice['total_minor'], 1000);
    expect(invoice['price_level_id'], isNull);
    expect(invoice['price_level_name'], isNull);
    final item = (await itemsOf(tester, invoice['id'])).single;
    expect(item['price_source'], isNull);
    expect(item['package_id'], isNull);
    expect(item['base_qty_thousandths'], isNull);
  });

  group('price levels', () {
    setUp(() => FeatureGate.switchOn([Feature.priceLevels, Feature.packages]));

    testWidgets('the favorites and the search rows show the price a tap '
        'sells at: the level\'s, then the customer\'s special price, and '
        'Retail again without them', (tester) async {
      await pumpSale(tester);
      String favorite(int id) => tester
          .widget<Text>(find.byKey(ValueKey('favorite-price-$id')))
          .data!;
      Future<String> searchRow(String typed, int id) async {
        await tester.enterText(
            find.byKey(const ValueKey('sale-search-field')), typed);
        await settle(tester);
        final text = tester
            .widget<Text>(find.byKey(ValueKey('search-row-detail-$id')))
            .data!;
        await tester.enterText(
            find.byKey(const ValueKey('sale-search-field')), '');
        await settle(tester);
        return text;
      }

      expect(favorite(sugar), '1,000 ل.س');
      expect(favorite(tea), '500 ل.س');

      await chooseLevel(tester, 2);
      await settle(tester);
      expect(favorite(sugar), '850 ل.س');
      expect(favorite(tea), '400 ل.س');
      expect(await searchRow('Tea', tea), '400 ل.س');
      // What the tap then puts in the cart is that price.
      await open(tester, 'Tea');
      expect(sheetPrice('400'), findsOneWidget);
      await add(tester);

      // Ahmad: Wholesale, and his own price for sugar.
      final container = containerOf(tester);
      container.read(saleCustomerProvider.notifier).attach(
            SaleCustomer(customerId: ahmad, name: 'Ahmad', priceLevelId: 2),
          );
      await settle(tester);
      expect(favorite(sugar), '790 ل.س');
      expect(favorite(tea), '400 ل.س');
      expect(await searchRow('Sug', sugar), startsWith('790 ل.س'));

      // Removed: Retail again.
      container.read(saleCustomerProvider.notifier).clear();
      await settle(tester);
      expect(container.read(cartProvider).priceLevelId, isNull);
      expect(favorite(sugar), '1,000 ل.س');
      expect(favorite(tea), '500 ل.س');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the chip beside the customer: choosing Wholesale re-prices '
        'the cart, except the line the seller priced by hand — which is '
        'marked, and saved as that level\'s price', (tester) async {
      await pumpSale(tester);
      expect(levelChip('Retail'), findsOneWidget);

      await open(tester, 'Sugar');
      await add(tester);
      await open(tester, 'Tea');
      expect(sheetPrice('500'), findsOneWidget);
      await typePrice(tester, '450');
      await add(tester);
      expect(totalText(tester), '1,450 ل.س');
      expect(find.byKey(const ValueKey('cart-line-hint-1')), findsNothing);
      expect(hintOf(tester, 2), startsWith('Manual price'));

      await chooseLevel(tester, 2);
      expect(levelChip('Wholesale'), findsOneWidget);
      // Sugar 850 (its wholesale price); tea stays at the typed 450.
      expect(totalText(tester), '1,300 ل.س');
      expect(detailOf(tester, 1), '1 × 850 ل.س');
      expect(detailOf(tester, 2), '1 × 450 ل.س');
      expect(hintOf(tester, 2), startsWith('Manual price'));

      // Back to Retail and to Wholesale again: the same answer.
      await chooseLevel(tester, 1);
      expect(levelChip('Retail'), findsOneWidget);
      expect(totalText(tester), '1,450 ل.س');
      await chooseLevel(tester, 2);
      expect(totalText(tester), '1,300 ل.س');

      // A product added now comes in at the level's price.
      await open(tester, 'Tea');
      expect(sheetPrice('400'), findsOneWidget);
      await add(tester);
      expect(totalText(tester), '1,700 ل.س');

      await save(tester);
      final invoice = await lastInvoice(tester);
      expect(invoice['total_minor'], 1700);
      expect(invoice['price_level_id'], 2);
      // By name, in the invoice's language (Arabic by default).
      expect(invoice['price_level_name'], 'جملة');
      final items = await itemsOf(tester, invoice['id']);
      expect(
        [for (final item in items) (item['unit_price_minor'], item['price_source'])],
        [(850, 'LEVEL'), (450, 'MANUAL'), (400, 'LEVEL')],
      );
      // "Remember the last price": the tea's WHOLESALE price is 450 now —
      // its Retail price is what it was.
      final pricing = PricingRepository(database.db);
      expect(await db(tester, () => pricing.levelPricesOf(tea)), {2: 450});
      final teaRow = await db(
          tester,
          () async => (await database.db
                  .query('products', where: 'id = ?', whereArgs: [tea]))
              .single);
      expect(teaRow['price_minor'], 500);
      // The next sale starts at Retail again.
      expect(containerOf(tester).read(cartProvider).priceLevelId, isNull);
    });

    testWidgets('attaching a customer switches the level and brings their '
        'special prices; a line priced by hand keeps its price; removing '
        'the customer is Retail again', (tester) async {
      await pumpSale(tester);
      await open(tester, 'Sugar');
      await add(tester);
      await open(tester, 'Tea');
      await add(tester);
      // A second tea line at a typed price.
      await open(tester, 'Tea');
      await typePrice(tester, '475');
      await add(tester);
      expect(totalText(tester), '1,975 ل.س');

      final customers = containerOf(tester).read(saleCustomerProvider.notifier);
      customers.attach(SaleCustomer(
        customerId: ahmad,
        name: 'Ahmad',
        priceLevelId: 2,
        address: 'Damascus, Mazzeh',
      ));
      await settle(tester);
      expect(levelChip('Wholesale'), findsOneWidget);
      // Sugar at Ahmad's 790, tea at wholesale 400, the typed 475 as typed.
      expect(totalText(tester), '1,665 ل.س');
      expect(hintOf(tester, 1), 'Special price');
      expect(find.byKey(const ValueKey('cart-line-hint-2')), findsNothing);
      expect(hintOf(tester, 3), startsWith('Manual price'));

      // The chip can still say otherwise: Retail, with Ahmad attached —
      // his special price stays his.
      await chooseLevel(tester, 1);
      expect(totalText(tester), '1,765 ل.س');
      await chooseLevel(tester, 2);
      expect(totalText(tester), '1,665 ل.س');

      // A product opened now shows his price.
      await open(tester, 'Sugar');
      expect(sheetPrice('790'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel'));
      await sheetSettled(tester);

      customers.clear();
      await settle(tester);
      expect(levelChip('Retail'), findsOneWidget);
      expect(totalText(tester), '1,975 ل.س');
      expect(find.byKey(const ValueKey('cart-line-hint-1')), findsNothing);
      expect(hintOf(tester, 3), startsWith('Manual price'));

      // Attached again and saved: the invoice says whose price was whose.
      customers.attach(SaleCustomer(
        customerId: ahmad,
        name: 'Ahmad',
        priceLevelId: 2,
        address: 'Damascus, Mazzeh',
      ));
      await settle(tester);
      await save(tester);
      final invoice = await lastInvoice(tester);
      expect(invoice['customer_id'], ahmad);
      expect(invoice['customer_address'], 'Damascus, Mazzeh');
      expect(invoice['price_level_id'], 2);
      expect(
        [
          for (final item in await itemsOf(tester, invoice['id']))
            (item['unit_price_minor'], item['price_source'])
        ],
        [(790, 'SPECIAL'), (400, 'LEVEL'), (475, 'MANUAL')],
      );
      // His special price was not touched by the sale.
      final special = await db(
          tester,
          () async => (await database.db.query('customer_prices')).single);
      expect(special['price_minor'], 790);
    });

    testWidgets('a customer with no level of their own leaves the level '
        'where it is; one picked while the sale is being saved does not '
        're-price it', (tester) async {
      await pumpSale(tester);
      await open(tester, 'Sugar');
      await add(tester);
      await chooseLevel(tester, 2);
      expect(totalText(tester), '850 ل.س');

      final customers = containerOf(tester).read(saleCustomerProvider.notifier);
      customers.attach(const SaleCustomer(customerId: 999, name: 'Walk-in'));
      await settle(tester);
      expect(levelChip('Wholesale'), findsOneWidget);
      expect(totalText(tester), '850 ل.س');

      // Ahmad, picked in the payment sheet: the total that was agreed.
      customers.attach(
        SaleCustomer(customerId: ahmad, name: 'Ahmad', priceLevelId: 2),
        reprice: false,
      );
      await settle(tester);
      expect(totalText(tester), '850 ل.س');
    });

    testWidgets('a new item typed at Wholesale is priced at Wholesale — '
        'and at Retail too only when ticked', (tester) async {
      await pumpSale(tester);

      // At Retail there is nothing to ask.
      await scan(tester, 'Olive oil');
      await sheetSettled(tester);
      expect(find.byKey(const ValueKey('new-item-also-retail')), findsNothing);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel'));
      await sheetSettled(tester);

      await chooseLevel(tester, 2);
      await scan(tester, 'Olive oil');
      await sheetSettled(tester);
      expect(find.byKey(const ValueKey('new-item-also-retail')), findsOneWidget);
      expect(
        find.textContaining('Price is for «Wholesale»'),
        findsOneWidget,
      );
      await tapKeys(tester, '4500');
      await add(tester);

      await scan(tester, 'Ghee');
      await sheetSettled(tester);
      await tapKeys(tester, '9000');
      await tester.tap(find.byKey(const ValueKey('new-item-also-retail')));
      await tester.pump();
      // "Don't save" takes the question away: nothing would be saved.
      await tester.tap(find.byKey(const ValueKey('new-item-dont-save')));
      await tester.pump();
      expect(find.byKey(const ValueKey('new-item-also-retail')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('new-item-dont-save')));
      await tester.pump();
      await add(tester);
      expect(totalText(tester), '13,500 ل.س');

      await save(tester);
      final rows = await db(
          tester,
          () => database.db.query('products',
              where: "name IN ('Olive oil', 'Ghee')", orderBy: 'name'));
      final ghee = rows[0];
      final oil = rows[1];
      expect(oil['price_minor'], 0, reason: 'no Retail price yet');
      expect(ghee['price_minor'], 9000);
      final pricing = PricingRepository(database.db);
      expect(await db(tester, () => pricing.levelPricesOf(oil['id']! as int)),
          {2: 4500});
      expect(await db(tester, () => pricing.levelPricesOf(ghee['id']! as int)),
          {2: 9000});
    });
  });

  group('packages', () {
    setUp(() => FeatureGate.switchOn([Feature.priceLevels, Feature.packages]));

    testWidgets('the sheet of a product with packages offers ITS units; '
        'picking the carton prices the line by the carton, and the invoice '
        'keeps the package and the base quantity', (tester) async {
      await pumpSale(tester);
      await open(tester, 'Sugar');
      // The base unit and the carton — not every unit of the shop.
      expect(find.byKey(const ValueKey('package-chip-base')), findsOneWidget);
      expect(find.byKey(ValueKey('package-chip-$cartonPackage')), findsOneWidget);
      expect(find.byKey(ValueKey('unit-chip-$piece')), findsNothing);
      expect(find.text('carton × 12'), findsOneWidget);
      expect(sheetPrice('1,000'), findsOneWidget);
      expect(find.byKey(const ValueKey('package-equals')), findsNothing);

      await tester.tap(find.byKey(ValueKey('package-chip-$cartonPackage')));
      await settle(tester, 2);
      expect(sheetPrice('12,000'), findsOneWidget);
      // 2 cartons.
      await tester.tap(find.byKey(const ValueKey('qty-preset-2000')));
      await settle(tester, 2);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('package-equals'))).data,
        '2 carton = 24 pc',
      );
      await add(tester);
      expect(totalText(tester), '24,000 ل.س');
      expect(detailOf(tester, 1), '2 × 12,000 ل.س = 24 pc');
      // Not "changed by the seller": it is the carton's price.
      expect(find.byKey(const ValueKey('cart-line-hint-1')), findsNothing);

      // A piece of the same sugar is a line of its own.
      await open(tester, 'Sugar');
      await add(tester);
      expect(totalText(tester), '25,000 ل.س');
      expect(detailOf(tester, 2), '1 × 1,000 ل.س');

      // Wholesale: the carton follows the piece (850 × 12).
      await chooseLevel(tester, 2);
      expect(totalText(tester), '21,250 ل.س');
      expect(detailOf(tester, 1), '2 × 10,200 ل.س = 24 pc');

      // Editing the carton line: back to pieces, at the piece's price.
      await tester.tap(find.byKey(const ValueKey('cart-line-detail-1')));
      await sheetSettled(tester);
      expect(sheetPrice('10,200'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('package-chip-base')));
      await settle(tester, 2);
      expect(sheetPrice('850'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('package-chip-$cartonPackage')));
      await settle(tester, 2);
      expect(sheetPrice('10,200'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Update'));
      await sheetSettled(tester);
      expect(totalText(tester), '21,250 ل.س');

      await save(tester);
      final invoice = await lastInvoice(tester);
      expect(invoice['total_minor'], 21250);
      final items = await itemsOf(tester, invoice['id']);
      expect(items[0]['unit_name'], 'carton');
      expect(items[0]['qty_thousandths'], 2000);
      expect(items[0]['unit_price_minor'], 10200);
      expect(items[0]['package_id'], cartonPackage);
      expect(items[0]['package_factor_thousandths'], 12000);
      expect(items[0]['base_qty_thousandths'], 24000);
      expect(items[0]['base_unit_name'], 'pc');
      expect(items[0]['price_source'], 'LEVEL');
      expect(items[1]['unit_name'], 'pc');
      expect(items[1]['package_id'], isNull);
      expect(items[1]['base_qty_thousandths'], isNull);
      // Nothing was "remembered": no price was typed.
      final packages = await db(
          tester, () => PricingRepository(database.db).packagesOf(sugar));
      expect(packages.single.priceMinor, isNull);
      expect(packages.single.levelPrices, isEmpty);
    });

    testWidgets('scanning the carton\'s barcode adds one CARTON, at once; '
        'the product\'s own barcode still adds a piece', (tester) async {
      await pumpSale(tester);
      await scan(tester, cartonBarcode);
      expect(find.byType(QuantitySheet), findsNothing);
      expect(totalText(tester), '12,000 ل.س');
      expect(detailOf(tester, 1), '1 × 12,000 ل.س = 12 pc');
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('sale-search-field')),
      );
      expect(field.controller!.text, isEmpty);
      expect(field.focusNode!.hasFocus, isTrue);

      // Again — spelled the way another scanner reports an EAN-13 (as a
      // GTIN-14): the same carton, one line.
      await scan(tester, '0$cartonBarcode');
      expect(totalText(tester), '24,000 ل.س');
      expect(detailOf(tester, 1), '2 × 12,000 ل.س = 24 pc');

      await scan(tester, sugarBarcode);
      expect(totalText(tester), '25,000 ل.س');
      expect(detailOf(tester, 2), '1 × 1,000 ل.س');

      // At Wholesale a scanned carton comes in at the level's price.
      await chooseLevel(tester, 2);
      await scan(tester, cartonBarcode);
      expect(detailOf(tester, 1), '3 × 10,200 ل.س = 36 pc');
      expect(totalText(tester), '31,450 ل.س');
    });

    testWidgets('a carton of a product the shop put away brings it back',
        (tester) async {
      await db(
          tester,
          () => database.db.update('products', {'is_active': 0},
              where: 'id = ?', whereArgs: [sugar]));
      await pumpSale(tester);
      await scan(tester, cartonBarcode);
      expect(totalText(tester), '12,000 ل.س');
      final row = await db(
          tester,
          () async => (await database.db
                  .query('products', where: 'id = ?', whereArgs: [sugar]))
              .single);
      expect(row['is_active'], 1);
    });

    testWidgets('packages without price levels: the chips and the barcode '
        'work, there is no level chip, and the invoice records no level',
        (tester) async {
      FeatureGate.reset();
      FeatureGate.switchOn([Feature.packages]);
      await pumpSale(tester);
      expect(find.byKey(const ValueKey('sale-level-chip')), findsNothing);
      await scan(tester, cartonBarcode);
      expect(totalText(tester), '12,000 ل.س');
      // A wholesale customer does not move the prices: levels are off.
      containerOf(tester).read(saleCustomerProvider.notifier).attach(
            SaleCustomer(customerId: ahmad, name: 'Ahmad', priceLevelId: 2),
          );
      await settle(tester);
      expect(totalText(tester), '12,000 ل.س');
      await save(tester);
      final invoice = await lastInvoice(tester);
      expect(invoice['price_level_id'], isNull);
      final item = (await itemsOf(tester, invoice['id'])).single;
      expect(item['price_source'], isNull);
      expect(item['package_id'], cartonPackage);
      expect(item['base_qty_thousandths'], 12000);
    });
  });
}
