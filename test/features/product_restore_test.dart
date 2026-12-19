import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/features/products/product_form_screen.dart';
import 'package:souqi/features/products/products_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'catalog_test_kit.dart';

/// A PRODUCT THAT IS SWITCHED OFF — by its owner, or because it was deleted
/// and had been sold — COMES BACK WITH ONE TAP (app 1.4.6): from the
/// products list, from its own page, and from a new product that was given
/// its barcode.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late AppDatabase database;
  late ProductRepository products;
  const barcode = '4006381333931';

  Finder key(String value) => find.byKey(ValueKey(value));

  setUp(() async {
    database = await openTestDb();
    products = ProductRepository(database.db);
    FeatureGate.reset();
  });
  tearDown(() async {
    FeatureGate.reset();
    await database.close();
  });

  Future<int> tea(WidgetTester tester, {bool active = false}) =>
      onDb(tester, () async {
        final id = await products.insert(const Product(
          name: 'Tea',
          barcode: barcode,
          kind: ProductKind.service,
          priceMinor: 1000,
          currencyCode: 'SYP',
        ));
        if (!active) await products.setActive(id, false);
        return id;
      });

  Future<bool> onSale(WidgetTester tester, int id) =>
      onDb(tester, () async => (await products.getById(id))!.isActive);

  testWidgets('the products list: "Re-enable" on the row, and it is on sale',
      (tester) async {
    final id = await tea(tester);
    final rice = await onDb(
      tester,
      () => products.insert(const Product(
        name: 'Rice',
        kind: ProductKind.service,
        priceMinor: 2000,
        currencyCode: 'SYP',
      )),
    );
    await pumpCatalog(tester, database, const ProductsScreen());
    // Switched-off products are shown on request, as ever.
    await tester.tap(find.descendant(
      of: find.byType(AppBar),
      matching: find.byType(PopupMenuButton<void>),
    ));
    await animated(tester);
    await tester.tap(find.byType(CheckedPopupMenuItem<void>));
    await animated(tester);
    expect(key('product-enable-$rice'), findsNothing);
    await tester.tap(key('product-enable-$id'));
    await animated(tester);
    expect(await onSale(tester, id), isTrue);
    expect(key('product-enable-$id'), findsNothing);
    expect(find.text('«Tea» is on sale again.'), findsOneWidget);
  });

  testWidgets('its own page says it is off and puts it back', (tester) async {
    final id = await tea(tester);
    final product = await onDb(
      tester,
      () async => (await products.getById(id))!,
    );
    await pumpCatalog(tester, database, ProductFormScreen(product: product));
    expect(key('product-off-banner'), findsOneWidget);
    await tester.tap(key('product-enable'));
    await animated(tester);
    expect(await onSale(tester, id), isTrue);
    expect(key('product-off-banner'), findsNothing);
  });

  /// A new product with the barcode of "Tea", saved.
  Future<void> newWithItsBarcode(WidgetTester tester, String locale) async {
    await pumpCatalog(
      tester,
      database,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            key: const ValueKey('new'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ProductFormScreen(),
              ),
            ),
            child: const Text('new'),
          ),
        ),
      ),
      locale: locale,
    );
    await tester.tap(key('new'));
    await animated(tester);
    final l10n = lookupAppLocalizations(Locale(locale));
    await tester.enterText(
      find.widgetWithText(TextFormField, l10n.productName),
      'Green tea',
    );
    await tester.enterText(key('product-barcode'), barcode);
    // A card or service: no unit to choose.
    await tester.tap(find.text(l10n.kindService));
    await settle(tester, 4);
    await tester.enterText(
      find.widgetWithText(TextFormField, l10n.productPrice),
      '1500',
    );
    await settle(tester, 4);
    await tester.tap(find.text(l10n.save).last);
    await animated(tester);
  }

  for (final locale in const ['en', 'ar', 'tr']) {
    testWidgets('a new product with the barcode of a switched-off one: whose '
        'it is, by name, and "Restore it" in one tap ($locale)',
        (tester) async {
      final l10n = lookupAppLocalizations(Locale(locale));
      final id = await tea(tester);
      await newWithItsBarcode(tester, locale);
      await reach(tester, key('product-barcode-restore'));
      expect(find.text(l10n.fixBarcodeOfInactive('Tea')), findsOneWidget);
      expect(l10n.fixBarcodeOfInactive('Tea'), contains('«Tea»'));
      expect(await onSale(tester, id), isFalse);

      await tester.tap(key('product-barcode-restore'));
      await animated(tester);
      expect(await onSale(tester, id), isTrue);
      // The product that was typed IS that product: the form is closed and
      // no second one was made.
      expect(find.byType(ProductFormScreen), findsNothing);
      expect(
        await onDb(tester, () => database.db.query('products')),
        hasLength(1),
      );
    });
  }

  testWidgets('the barcode of a product ON sale: named, nothing to restore',
      (tester) async {
    await tea(tester, active: true);
    await newWithItsBarcode(tester, 'en');
    await reach(tester, key('product-barcode'));
    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(find.text(l10n.packageBarcodeTaken('Tea')), findsOneWidget);
    expect(key('product-barcode-restore'), findsNothing);
  });
}
