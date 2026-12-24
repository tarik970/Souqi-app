import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/data/repositories/order_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/domain/models/purchase_order.dart';
import 'package:souqi/features/purchases/order_edit_screen.dart';
import 'package:souqi/features/purchases/order_screens.dart';
import 'package:souqi/features/purchases/purchase_form_screen.dart';
import 'package:souqi/features/purchases/purchase_paper_screens.dart';
import 'package:souqi/features/purchases/purchases_screen.dart';
import 'package:souqi/features/stock/stock_product_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../permissions/permissions_test_kit.dart' show PermShop;
import 'purchase_test_kit.dart';

/// WHAT TO ORDER AND THE ORDERS ON SCREEN (app 2.0.6,
/// docs/inventory-design.md §11.2), over a real database.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late BuyingShop shop;
  tearDown(() => shop.shop.close());

  OrderRepository orders() => OrderRepository(shop.shop.db);

  /// Sugar: 5 there, to be filled up to 60, from Ahmad, in cartons of 24.
  /// Tea: 3 there, to be filled up to 10, from nobody yet.
  Future<void> open(WidgetTester tester, {PermShop? users}) async {
    shop = await onDb(
      tester,
      () => BuyingShop.open(
        database: users?.database,
        features: const [Feature.packages],
      ),
    );
    await onDb(tester, () async {
      final stock = shop.shop;
      await stock.count(stock.sugar, 5);
      await stock.count(stock.tea, 3);
      for (final (id, fill) in [(stock.sugar, 60000), (stock.tea, 10000)]) {
        await stock.stock.setMinimum(
          productId: id,
          locationId: stock.place,
          minThousandths: 2000,
          fillToThousandths: () => fill,
        );
      }
      await ProductRepository(stock.db).setSupplier(stock.sugar, shop.ahmad);
      await PricingRepository(stock.db).savePackages(stock.sugar, [
        ProductPackage(
          productId: stock.sugar,
          unitId: stock.box,
          factorThousandths: 24000,
        ),
      ]);
      return true;
    });
  }

  Future<void> show(WidgetTester tester, Widget screen, {int? userId}) =>
      pumpAs(tester, shop.shop.database, screen, userId: userId);

  Future<void> tap(WidgetTester tester, String name) =>
      reachAndTap(tester, key(name));

  Future<List<PurchaseOrder>> all(WidgetTester tester) => onDb(
        tester,
        () async => [
          for (final order in await orders().list(filter: OrderFilter.all))
            (await orders().order(order.id))!,
        ],
      );

  permTest('the suggestion is corrected, kept, and then counts as ordered',
      (tester) async {
    await open(tester);
    final (:sugar, :tea) = (sugar: shop.shop.sugar, tea: shop.shop.tea);
    await show(tester, const PurchasesScreen());
    await tap(tester, 'purchases-what-to-order');
    expect(find.byType(WhatToOrderScreen), findsOneWidget);
    expect(key('order-from-none'), findsOneWidget);
    await tap(tester, 'order-from-${shop.ahmad}');

    // 55 are missing: three cartons of 24.
    expect(key('order-line-$sugar'), findsOneWidget);
    expect(key('order-line-$tea'), findsNothing);
    expect(find.textContaining('3 box'), findsOneWidget);
    await tap(tester, 'order-line-$sugar');
    await tester.enterText(key('order-qty'), '0');
    await tester.tap(key('order-qty-ok'));
    await animated(tester);
    expect(key('order-qty-dialog'), findsOneWidget, reason: 'nothing is not');
    await tester.enterText(key('order-qty'), '2');
    await tester.tap(key('order-qty-ok'));
    await animated(tester);

    // Something the suggestion did not name.
    await tester.enterText(key('order-search'), 'Tea');
    await settle(tester);
    await tap(tester, 'order-match-$tea');
    await tester.enterText(key('order-qty'), '4');
    await tester.tap(key('order-qty-ok'));
    await animated(tester);
    await tap(tester, 'order-save');
    expect(find.byType(OrderEditScreen), findsNothing);

    final order = (await all(tester)).single;
    expect(order.supplierId, shop.ahmad);
    expect(
      [for (final item in order.items) (item.productId, item.baseThousandths)],
      [(sugar, 48000), (tea, 4000)],
    );
    expect(order.currencyCode, isNull, reason: 'no prices unless asked for');
    // 60 − 5 − 48 ordered = 7: one carton more is still suggested.
    final again = await onDb(
      tester,
      () => orders().suggestions(coverDays: 7, only: {sugar}),
    );
    expect(again.single.orderedThousandths, 48000);
    expect(again.single.orderThousandths, 1000);
    expect(
      await onDb(tester, () => shop.shop.audit('ORDER_SEND')),
      hasLength(1),
    );
  });

  permTest('leaving a changed list asks first', (tester) async {
    await open(tester);
    await show(tester, const WhatToOrderScreen());
    await tap(tester, 'order-from-${shop.ahmad}');
    await tester.pageBack();
    await animated(tester);
    expect(find.byType(OrderEditScreen), findsNothing, reason: 'unchanged');
    await tap(tester, 'order-from-${shop.ahmad}');
    await tap(tester, 'order-line-${shop.shop.sugar}');
    await tester.tap(key('order-qty-remove'));
    await animated(tester);
    expect(key('order-empty'), findsOneWidget);
    await tester.pageBack();
    await animated(tester);
    await tester.tap(key('order-stay'));
    await animated(tester);
    expect(find.byType(OrderEditScreen), findsOneWidget);
    await tester.pageBack();
    await animated(tester);
    await tester.tap(key('order-discard'));
    await animated(tester);
    expect(find.byType(OrderEditScreen), findsNothing);
    expect(await all(tester), isEmpty);
  });

  permTest('products without a supplier: the order asks for one, then opens '
      'its paper', (tester) async {
    await open(tester);
    await show(tester, const WhatToOrderScreen());
    await tap(tester, 'order-from-none');
    expect(key('order-line-${shop.shop.tea}'), findsOneWidget);
    await tap(tester, 'order-send');
    // The list of suppliers, without the cash supplier.
    expect(find.text('Ahmad'), findsOneWidget);
    await tester.tap(find.text('Ahmad'));
    await animated(tester);
    if (find.byType(OrderEditScreen).evaluate().isNotEmpty) {
      await settle(tester, 20);
    }
    expect(find.byType(OrderPaperScreen), findsOneWidget);
    expect((await all(tester)).single.items.single.name, 'Tea');
  });

  permTest('part of it comes, the rest stays open and can be cancelled',
      (tester) async {
    await open(tester);
    final sugar = shop.shop.sugar;
    final id = await onDb(
      tester,
      () => orders().save(
        supplierId: shop.ahmad,
        lines: [
          OrderLine(
            productId: sugar,
            name: 'Sugar',
            unitName: 'piece',
            baseUnitName: 'piece',
            qtyThousandths: 30000,
          ),
        ],
      ),
    );
    await show(tester, const OrdersScreen());
    await tap(tester, 'order-row-$id');
    expect(textOf(tester, 'order-state'), 'Nothing came yet');
    await tap(tester, 'order-receive');
    expect(find.byType(PurchaseFormScreen), findsOneWidget);
    await tester.pageBack();
    await animated(tester);

    // (Receiving itself is the purchase's: purchase_screens_test.)
    await onDb(tester, () async {
      final draft = await orders().draftToReceive(id, currencyCode: 'SYP');
      await shop.purchases.receive(
        draft.copyWith(
          lines: [
            for (final line in draft.lines)
              line.copyWith(
                qtyThousandths: 10000,
                priceMinor: () => 1000,
              ),
          ],
        ),
      );
      return true;
    });
    await show(tester, OrderScreen(orderId: id));
    expect(textOf(tester, 'order-state'), 'Partly received');
    await tap(tester, 'order-cancel');
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel the rest'));
    await animated(tester);
    await settle(tester);
    expect(textOf(tester, 'order-state'), 'Rest cancelled');
    expect(key('order-receive'), findsNothing);
    expect(key('order-cancel'), findsNothing);
    final left = await onDb(tester, () => orders().orderedOpen());
    expect(left, isEmpty);
  });

  permTest('the usual supplier of a product is chosen on its page',
      (tester) async {
    await open(tester);
    final tea = await onDb(tester, () => shop.shop.product(shop.shop.tea));
    await show(tester, StockProductScreen(product: tea));
    await tap(tester, 'stock-product-supplier');
    await tester.tap(find.text('Ahmad'));
    await animated(tester);
    await settle(tester);
    expect(
      await onDb(
        tester,
        () async =>
            await ProductRepository(shop.shop.db)
                .supplierOf(shop.shop.tea) ??
            -1,
      ),
      shop.ahmad,
    );
    expect(find.text('Ahmad'), findsOneWidget);
  });

  permTest('a cashier who may not receive orders nothing', (tester) async {
    final users = await onDb(tester, PermShop.open);
    await open(tester, users: users);
    await show(tester, const PurchasesScreen(), userId: users.cashier.id);
    if (key('purchases-what-to-order').evaluate().isNotEmpty) {
      await tap(tester, 'purchases-what-to-order');
    }
    expect(find.byType(WhatToOrderScreen), findsNothing);
  });
}
