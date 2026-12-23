import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/features/sale/new_barcode_item_dialog.dart';
import 'package:souqi/features/sale/quantity_sheet.dart';
import 'package:souqi/features/sale/sale_invoice_screen.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import '../settle.dart';

/// Barcodes on the sale screen: what a hardware scanner (a keyboard that
/// types the code and Enter) does, and the "new product with this barcode"
/// flow for one nobody knows.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late AppDatabase database;

  Future<void> settle(WidgetTester tester, [int rounds = 12]) =>
      settleRounds(tester, rounds);

  Future<T> db<T extends Object>(
    WidgetTester tester,
    Future<T> Function() action,
  ) async {
    final result = await tester.runAsync(action);
    if (result == null) throw StateError('runAsync returned no result');
    return result;
  }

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

  /// What a hardware scanner does with the search box focused.
  Future<void> scanInto(WidgetTester tester, String code) async {
    await tester.enterText(find.byKey(const ValueKey('sale-search-field')), code);
    await settle(tester);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
  }

  Future<int> insertWithBarcode(
    String name,
    String? barcode,
    int price, {
    bool active = true,
  }) =>
      database.db.insert('products', {
        'name': name,
        'name_norm': name.toLowerCase(),
        'barcode': barcode,
        'kind': 'GOODS',
        'price_minor': price,
        'currency_code': 'SYP',
        'is_active': active ? 1 : 0,
        'created_at': 0,
        'updated_at': 0,
      });

  String totalText(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const ValueKey('cart-total'))).data!;

  setUp(() async {
    database = await openTestDb();
  });

  tearDown(() async => database.close());

  testWidgets('a known barcode from a scanner goes straight into the cart, '
      'and the box is ready for the next one', (tester) async {
    await db(tester, () => insertWithBarcode('Biscuits', '6221234567890', 500));
    await pumpSale(tester);

    await scanInto(tester, '6221234567890');
    expect(find.byType(QuantitySheet), findsNothing);
    expect(totalText(tester), '500 ل.س');
    await scanInto(tester, '6221234567890');
    expect(totalText(tester), '1,000 ل.س', reason: 'two scans, two pieces');
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('sale-search-field')),
    );
    expect(field.controller!.text, isEmpty);
    expect(field.focusNode!.hasFocus, isTrue);
  });

  testWidgets('a scanner typing while the search box is NOT focused still '
      'lands in it, and Enter adds the product', (tester) async {
    await db(tester, () => insertWithBarcode('Biscuits', '78', 500));
    await pumpSale(tester);
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('sale-search-field')),
    );
    field.focusNode!.unfocus();
    await settle(tester, 2);
    expect(field.focusNode!.hasFocus, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.digit7);
    await settle(tester, 2);
    expect(field.controller!.text, '7');
    // (App 2.0.5: not focused while the keys are coming — a field that has
    // just been focused would lose the middle of a fast scan.)
    expect(field.focusNode!.hasFocus, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit9);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit8);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(totalText(tester), '500 ل.س');
    expect(field.focusNode!.hasFocus, isTrue);
  });

  testWidgets('an unknown barcode: never an item by itself — one tap makes a '
      'new product with it, created when the invoice is saved',
      (tester) async {
    await pumpSale(tester);
    await scanInto(tester, '6221234567890');

    expect(find.byType(QuantitySheet), findsNothing);
    expect(find.text('No item with code 6221234567890'), findsOneWidget);
    await settle(tester, 24); // the snack bar slides in
    await tester.tap(find.byKey(const ValueKey('code-not-found-new')));
    await settle(tester, 24);

    expect(find.byType(NewBarcodeItemDialog), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('new-barcode-name')), 'Biscuits');
    await settle(tester, 2);
    await tester.tap(find.byKey(const ValueKey('new-barcode-next')));
    await settle(tester, 24);

    // The type-to-sell sheet, price first, with the barcode attached.
    final sheet = tester.widget<QuantitySheet>(find.byType(QuantitySheet));
    expect(sheet.startAtPrice, isTrue);
    expect(sheet.line.name, 'Biscuits');
    expect(sheet.line.barcode, '6221234567890');
    expect(sheet.line.saveAsProduct, isTrue);
    for (final digit in '650'.split('')) {
      await tester.tap(find.byKey(ValueKey('keypad-$digit')));
      await tester.pump();
    }
    await settle(tester, 2);
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await settle(tester, 24);

    // Nothing in the catalog until the sale is saved.
    expect(await db(tester, () => database.db.query('products')), isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);
    expect(find.byType(SaleInvoiceScreen), findsOneWidget);

    final product = (await db(tester, () => database.db.query('products'))).single;
    expect(product['name'], 'Biscuits');
    expect(product['barcode'], '6221234567890');
    expect(product['price_minor'], 650);
  });

  /// An unknown barcode typed by a scanner, then "New product with this
  /// barcode" in the snack bar: the unknown-barcode dialog is open.
  Future<void> openUnknown(WidgetTester tester, String code) async {
    await scanInto(tester, code);
    await settle(tester, 24); // the snack bar slides in
    await tester.tap(find.byKey(const ValueKey('code-not-found-new')));
    await settle(tester, 24);
    expect(find.byType(NewBarcodeItemDialog), findsOneWidget);
  }

  Future<void> nameIt(WidgetTester tester, String name) async {
    await tester.enterText(find.byKey(const ValueKey('new-barcode-name')), name);
    await settle(tester, 2);
    await tester.tap(find.byKey(const ValueKey('new-barcode-next')));
    await settle(tester, 24);
  }

  Future<void> typePriceAndAdd(WidgetTester tester, String price) async {
    for (final digit in price.split('')) {
      await tester.tap(find.byKey(ValueKey('keypad-$digit')));
      await tester.pump();
    }
    await settle(tester, 2);
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await settle(tester, 24);
  }

  Future<void> addAsIs(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await settle(tester, 24);
  }

  Future<void> saveSale(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);
    expect(find.byType(SaleInvoiceScreen), findsOneWidget);
  }

  Future<String?> barcodeOf(WidgetTester tester, int id) async {
    final rows = await db(
      tester,
      () => database.db.query('products', where: 'id = ?', whereArgs: [id]),
    );
    return rows.single['barcode'] as String?;
  }

  testWidgets('scan unknown → name → save → scan again → FOUND, also when '
      'the second read is the EAN-13 form of a UPC-A', (tester) async {
    await pumpSale(tester);
    await openUnknown(tester, '036000291452');
    // The code is shown big, in the one form it is stored in.
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('new-barcode-code'))).data,
      '0036000291452',
    );
    await nameIt(tester, 'Cola');
    // A barcode item is always saved as a product: no "don't save".
    expect(find.byKey(const ValueKey('new-item-dont-save')), findsNothing);
    expect(find.byKey(const ValueKey('new-item-barcode-saved')), findsOneWidget);
    await typePriceAndAdd(tester, '900');
    await saveSale(tester);

    final product =
        (await db(tester, () => database.db.query('products'))).single;
    expect(product['barcode'], '0036000291452');

    // The next sale: the same packet, read the other way.
    await pumpSale(tester);
    await scanInto(tester, '0036000291452');
    expect(find.byType(NewBarcodeItemDialog), findsNothing);
    expect(find.byType(QuantitySheet), findsNothing);
    expect(totalText(tester), '900 ل.س');
    await scanInto(tester, '036000291452');
    expect(totalText(tester), '1,800 ل.س');
    expect(await db(tester, () => database.db.query('products')), hasLength(1));
  });

  testWidgets('scanned twice before the sale is saved: one more of the new '
      'item, no second question', (tester) async {
    await pumpSale(tester);
    await openUnknown(tester, '4006381333931');
    await nameIt(tester, 'Biscuits');
    await typePriceAndAdd(tester, '650');
    await scanInto(tester, '4006381333931');
    expect(find.byType(NewBarcodeItemDialog), findsNothing);
    expect(find.textContaining('No item with code'), findsNothing);
    expect(totalText(tester), '1,300 ل.س');
  });

  testWidgets('the name typed is an EXISTING product without a barcode: it '
      'gets the barcode right away and is sold', (tester) async {
    final rice = await db(tester, () => insertWithBarcode('Rice', null, 400));
    await pumpSale(tester);
    await openUnknown(tester, '96385074');
    await nameIt(tester, 'rice');

    // Saved before the sale is: the next scan finds it whatever happens.
    expect(await barcodeOf(tester, rice), '96385074');
    final sheet = tester.widget<QuantitySheet>(find.byType(QuantitySheet));
    expect(sheet.line.productId, rice);
    await addAsIs(tester);
    expect(totalText(tester), '400 ل.س');
    await saveSale(tester);
    expect(await db(tester, () => database.db.query('products')), hasLength(1));

    await pumpSale(tester);
    await scanInto(tester, '96385074');
    expect(find.byType(NewBarcodeItemDialog), findsNothing);
    expect(totalText(tester), '400 ل.س');
  });

  testWidgets('an existing product with ANOTHER barcode: Replace replaces '
      'it, Cancel keeps it', (tester) async {
    final rice =
        await db(tester, () => insertWithBarcode('Rice', '4006381333931', 400));
    await pumpSale(tester);

    await openUnknown(tester, '96385074');
    await nameIt(tester, 'Rice');
    expect(find.byKey(const ValueKey('replace-barcode-dialog')), findsOneWidget);
    expect(find.textContaining('keeping both is not possible'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('replace-barcode-cancel')));
    await settle(tester, 24);
    expect(find.byType(QuantitySheet), findsNothing);
    expect(await barcodeOf(tester, rice), '4006381333931');

    await openUnknown(tester, '96385074');
    await nameIt(tester, 'Rice');
    await tester.tap(find.byKey(const ValueKey('replace-barcode-yes')));
    await settle(tester, 24);
    expect(await barcodeOf(tester, rice), '96385074');
    await addAsIs(tester);
    expect(totalText(tester), '400 ل.س');
  });

  testWidgets('"Link to an existing product" picks it from a search and '
      'saves the barcode on it', (tester) async {
    await db(tester, () => insertWithBarcode('Tea', null, 300));
    final sugar = await db(tester, () => insertWithBarcode('Sugar', null, 700));
    await pumpSale(tester);
    await openUnknown(tester, '4006381333931');

    await tester.tap(find.byKey(const ValueKey('new-barcode-link')));
    await settle(tester, 24);
    await tester.enterText(
        find.byKey(const ValueKey('product-picker-search')), 'sug');
    await settle(tester, 12);
    expect(find.byKey(const ValueKey('product-picker-search')), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('product-picker-$sugar')));
    await settle(tester, 24);

    expect(await barcodeOf(tester, sugar), '4006381333931');
    expect(find.byType(NewBarcodeItemDialog), findsNothing);
    await addAsIs(tester);
    expect(totalText(tester), '700 ل.س');

    await scanInto(tester, '4006381333931');
    expect(totalText(tester), '1,400 ل.س');
  });

  testWidgets('a product the shop put away comes back when its barcode is '
      'scanned — never a second product that cannot get the code',
      (tester) async {
    final old = await db(
      tester,
      () => insertWithBarcode('Old cola', '0036000291452', 850, active: false),
    );
    await pumpSale(tester);
    await scanInto(tester, '036000291452');
    expect(find.byType(NewBarcodeItemDialog), findsNothing);
    expect(find.textContaining('No item with code'), findsNothing);
    expect(totalText(tester), '850 ل.س');
    final row = (await db(
      tester,
      () => database.db.query('products', where: 'id = ?', whereArgs: [old]),
    ))
        .single;
    expect(row['is_active'], 1);
  });

  testWidgets('cancelling the name adds nothing', (tester) async {
    await pumpSale(tester);
    await scanInto(tester, '123456789');
    await settle(tester, 24); // the snack bar slides in
    await tester.tap(find.byKey(const ValueKey('code-not-found-new')));
    await settle(tester, 24);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await settle(tester, 24);
    expect(find.byType(NewBarcodeItemDialog), findsNothing);
    expect(find.byType(QuantitySheet), findsNothing);
  });
}
