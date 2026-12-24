import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/widgets/hardware_keys.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/features/price_check/price_check_screen.dart';
import 'package:souqi/features/purchases/order_edit_screen.dart';
import 'package:souqi/features/returns/return_items_screen.dart';
import 'package:souqi/features/sale/discount_sheet.dart';
import 'package:souqi/features/sale/quantity_sheet.dart';
import 'package:souqi/features/sale/sale_providers.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/features/stock/stock_count_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/correction_test_kit.dart';
import 'purchases/purchase_test_kit.dart';

/// A KEYBOARD ON THE PHONE, AND A SCANNER IN KEYBOARD MODE (app 2.0.5): every
/// screen with a number pad takes digits, the decimal separator, Backspace
/// and Enter from it, and a scanner's code is never taken for a number.
void main() {
  setUpAll(sqfliteFfiInit);

  var now = Duration.zero;
  setUp(() {
    now = Duration.zero;
    debugKeyTime = (_) => now;
  });
  tearDown(() => debugKeyTime = null);

  const keys = {
    '.': LogicalKeyboardKey.period,
    ',': LogicalKeyboardKey.comma,
    '\b': LogicalKeyboardKey.backspace,
    '\n': LogicalKeyboardKey.enter,
    '0': LogicalKeyboardKey.digit0,
    '1': LogicalKeyboardKey.digit1,
    '2': LogicalKeyboardKey.digit2,
    '3': LogicalKeyboardKey.digit3,
    '4': LogicalKeyboardKey.digit4,
    '5': LogicalKeyboardKey.digit5,
    '6': LogicalKeyboardKey.digit6,
    '7': LogicalKeyboardKey.digit7,
    '8': LogicalKeyboardKey.digit8,
    '9': LogicalKeyboardKey.digit9,
  };

  /// [text] key by key, each [gap] after the one before.
  Future<void> press(WidgetTester tester, String text, Duration gap) async {
    for (final character in text.split('')) {
      now += gap;
      await tester.sendKeyEvent(keys[character]!);
    }
    await animated(tester);
  }

  Future<void> person(WidgetTester tester, String text) =>
      press(tester, text, const Duration(milliseconds: 220));
  Future<void> scanner(WidgetTester tester, String code) async {
    now += const Duration(seconds: 1);
    await press(tester, '$code\n', const Duration(milliseconds: 8));
  }

  group('a scanner or a person', () {
    ScanBurst typed(String text, int gapMs) {
      final burst = ScanBurst();
      var at = Duration.zero;
      for (final character in text.split('')) {
        burst.add(character, at);
        at += Duration(milliseconds: gapMs);
      }
      return burst;
    }

    test('six keys as fast as no hand, or four faster still, and Enter', () {
      Duration end(int count, int gapMs) =>
          Duration(milliseconds: count * gapMs);
      expect(typed('6291000000017', 8).endedBy(end(13, 8)), '6291000000017');
      expect(typed('AB1234', 40).endedBy(end(6, 40)), 'AB1234');
      expect(typed('1234', 10).endedBy(end(4, 10)), '1234');
      // A fast typist; a short number; a pause before Enter.
      expect(typed('125000', 110).endedBy(end(6, 110)), isNull);
      expect(typed('12', 10).endedBy(end(2, 10)), isNull);
      expect(
        typed('6291000000017', 8).endedBy(const Duration(seconds: 2)),
        isNull,
      );
    });

    test('a new run begins after a pause', () {
      final burst = ScanBurst()
        ..add('5', Duration.zero)
        ..add('1', const Duration(seconds: 1))
        ..add('2', const Duration(milliseconds: 1010));
      expect(burst.text, '12');
    });
  });

  group('the sale', () {
    late StockShop shop;
    tearDown(() async => shop.close());

    Future<void> open(WidgetTester tester) async {
      shop = await onDb(tester, () => StockShop.open(on: false));
      await onDb(tester, () async {
        for (final (id, code) in [
          (shop.sugar, '6291000000017'),
          (shop.tea, '6291000000024'),
        ]) {
          await shop.db.update(
            'products',
            {'barcode': code, 'is_favorite': 1},
            where: 'id = ?',
            whereArgs: [id],
          );
        }
        return true;
      });
      await pumpAs(tester, shop.database, const SaleScreen());
    }

    List<(String, int)> cart(WidgetTester tester) => [
          for (final line in appOf(tester).read(cartProvider).lines)
            (line.name, line.qtyThousandths),
        ];

    permTest('A SCANNER SELLS WITHOUT ANYBODY TAPPING A FIELD — one code '
        'after the other', (tester) async {
      await open(tester);
      expect(
        tester
            .widget<TextField>(key('sale-search-field'))
            .focusNode!
            .hasFocus,
        isFalse,
      );
      await scanner(tester, '6291000000017');
      expect(cart(tester), [('Sugar', 1000)]);
      FocusManager.instance.primaryFocus?.unfocus();
      await settle(tester);
      await scanner(tester, '6291000000024');
      expect(cart(tester), [('Sugar', 1000), ('Tea', 1000)]);
    });

    permTest('the quantity sheet: digits, the separator, Backspace, Enter = '
        'Add', (tester) async {
      await open(tester);
      await tester.tap(find.text('Sugar'));
      await animated(tester);
      await person(tester, '2.57');
      expect(textOf(tester, 'qty-value'), '2.57');
      await person(tester, '\b');
      expect(textOf(tester, 'qty-value'), '2.5');
      await person(tester, '\n');
      expect(find.byType(QuantitySheet), findsNothing);
      expect(cart(tester), [('Sugar', 2500)]);
    });

    permTest('a comma is a separator too; Enter adds nothing while the '
        'quantity is empty', (tester) async {
      await open(tester);
      await tester.tap(find.text('Sugar'));
      await animated(tester);
      await person(tester, '\b\n');
      expect(find.byType(QuantitySheet), findsOneWidget);
      expect(cart(tester), isEmpty);
      await person(tester, '1,5\n');
      expect(cart(tester), [('Sugar', 1500)]);
    });

    permTest('SCANNED WITH THE SHEET OPEN: the line is taken with the '
        'quantity it had, the code is the next product', (tester) async {
      await open(tester);
      await tester.tap(find.text('Sugar'));
      await animated(tester);
      await person(tester, '3');
      await scanner(tester, '6291000000024');
      await animated(tester);
      expect(find.byType(QuantitySheet), findsNothing);
      expect(cart(tester), [('Sugar', 3000), ('Tea', 1000)]);
    });
  });

  permTest('fields on the phone\'s own keyboard: Enter is their button — the '
      'discount, a quick item', (tester) async {
    final shop = await onDb(tester, () => StockShop.open(on: false));
    addTearDown(shop.close);
    await onDb(
      tester,
      () => shop.db.update('products', {'is_favorite': 1}),
    );
    await pumpAs(tester, shop.database, const SaleScreen());
    await tester.tap(find.text('Sugar'));
    await animated(tester);
    await person(tester, '\n');

    // A discount that cannot be read stays open; "2,5" percent is a number.
    await tester.tap(find.text('Invoice discount'));
    await animated(tester);
    await tester.tap(find.text('Percent'));
    await settle(tester);
    final field = find.descendant(
      of: find.byType(DiscountSheet),
      matching: find.byType(TextField),
    );
    await tester.enterText(field, '250');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await animated(tester);
    expect(find.byType(DiscountSheet), findsOneWidget);
    await tester.enterText(field, '2,5');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await animated(tester);
    expect(find.byType(DiscountSheet), findsNothing);
    expect(appOf(tester).read(cartProvider).discount?.value, 250);

    await tester.tap(find.byType(PopupMenuButton<void>));
    await animated(tester);
    await tester.tap(find.text('Quick item'));
    await animated(tester);
    await tester.enterText(find.byType(TextFormField).at(0), 'Rope');
    await tester.enterText(find.byType(TextFormField).at(1), '3');
    await tester.enterText(find.byType(TextFormField).at(2), '2,5');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await animated(tester);
    final line = appOf(tester).read(cartProvider).lines.last;
    expect((line.name, line.qtyThousandths), ('Rope', 2500));
  });

  permTest('counting: digits and Enter save; a scan saves what is on the page '
      'and is the next product', (tester) async {
    final shop = await onDb(tester, StockShop.open);
    addTearDown(shop.close);
    await onDb(
      tester,
      () => shop.db.update(
        'products',
        {'barcode': '6291000000024'},
        where: 'id = ?',
        whereArgs: [shop.tea],
      ),
    );
    await pumpAs(tester, shop.database, const StockCountScreen());
    await tester.tap(key('count-open-${shop.oil}'));
    await animated(tester);
    await person(tester, '15.55\b');
    expect(textOf(tester, 'count-value'), '15.5 piece');
    await person(tester, '\n');
    expect(await tester.runAsync(() => shop.has(shop.oil)), 15.5);

    await tester.tap(key('count-open-${shop.sugar}'));
    await animated(tester);
    await person(tester, '8');
    await scanner(tester, '6291000000024');
    expect(await tester.runAsync(() => shop.has(shop.sugar)), 8);
    expect(textOf(tester, 'count-product'), 'Tea');
    expect(textOf(tester, 'count-value'), '–');

    // With nothing on the page a scanner finds the product by itself.
    await tester.tap(key('count-drop'));
    await animated(tester);
    await scanner(tester, '6291000000024');
    expect(textOf(tester, 'count-product'), 'Tea');
  });

  permTest('an order (2.0.6): scanned without tapping a field, and again it is '
      'the line it has', (tester) async {
    final shop = await onDb(tester, () => BuyingShop.open());
    addTearDown(shop.shop.close);
    final tea = shop.shop.tea;
    await onDb(
      tester,
      () => shop.shop.db.update(
        'products',
        {'barcode': '6291000000024'},
        where: 'id = ?',
        whereArgs: [tea],
      ),
    );
    await pumpAs(
      tester,
      shop.shop.database,
      const OrderEditScreen(suggest: false),
    );
    await scanner(tester, '6291000000024');
    expect(key('order-qty-dialog'), findsOneWidget);
    await tester.enterText(key('order-qty'), '4');
    await tester.tap(key('order-qty-ok'));
    await animated(tester);
    expect(key('order-line-$tea'), findsOneWidget);
    await scanner(tester, '6291000000024');
    expect(key('order-qty-remove'), findsOneWidget);
    await tester.tap(key('order-qty-ok'));
    await animated(tester);
    expect(key('order-line-$tea'), findsOneWidget);
  });

  testWidgets('a return: digits, the separator, Backspace; Enter goes on; a '
      'scan changes nothing', (tester) async {
    final shop = (await tester.runAsync(TestShop.open))!;
    addTearDown(() => tester.runAsync(shop.close));
    final Invoice sale =
        (await tester.runAsync(() => shop.sell([shop.sugar(qty: 3000)])))!;
    await pumpAs(
      tester,
      shop.database,
      ReturnItemsScreen(invoiceId: sale.id!),
    );
    await person(tester, '1.55\b');
    expect(textOf(tester, 'return-qty-0'), '1.5');
    await scanner(tester, '6291000000024');
    expect(textOf(tester, 'return-qty-0'), '1.5');
    expect(key('return-confirm-dialog'), findsNothing);
    await person(tester, '\n');
    expect(key('return-confirm-dialog'), findsOneWidget);
    await unpump(tester);
  });

  permTest('the price check: scanned without tapping a field', (tester) async {
    final shop = await onDb(tester, () => StockShop.open(on: false));
    addTearDown(shop.close);
    await onDb(
      tester,
      () => shop.db.update(
        'products',
        {'barcode': '6291000000024'},
        where: 'id = ?',
        whereArgs: [shop.tea],
      ),
    );
    await pumpAs(tester, shop.database, const PriceCheckScreen());
    await scanner(tester, '6291000000024');
    expect(find.text('Tea'), findsWidgets);
  });
}
