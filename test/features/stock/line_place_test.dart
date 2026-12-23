import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/data/repositories/location_repository.dart';
import 'package:souqi/domain/models/stock.dart';
import 'package:souqi/features/archive/invoice_detail_screen.dart';
import 'package:souqi/features/sale/quantity_sheet.dart';
import 'package:souqi/features/sale/sale_providers.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'stock_test_kit.dart';

/// "FROM: STORE" ON ONE LINE OF A SALE (app 2.0.5): chosen in the quantity
/// sheet, said on the line, saved with it — and nothing of it in a shop with
/// one place.
void main() {
  setUpAll(sqfliteFfiInit);
  late StockShop shop;
  late int store;
  tearDown(() async => shop.close());

  Future<void> open(WidgetTester tester, {bool several = true}) async {
    shop = await onDb(tester, StockShop.open);
    await onDb(tester, () async {
      await shop.db.update('products', {'is_favorite': 1});
      await shop.count(shop.sugar, 10);
      if (!several) return true;
      final places = LocationRepository(shop.db);
      await places.switchOn();
      store = await places.add(name: 'Store', kind: StockLocation.warehouse);
      await shop.stock.count(
        productId: shop.sugar,
        locationId: store,
        countedThousandths: 3000,
      );
      return true;
    });
    if (several) FeatureGate.switchOn([Feature.inventory, Feature.multiLocation]);
    await pumpAs(tester, shop.database, const SaleScreen());
  }

  Future<void> add(WidgetTester tester, {bool fromStore = false}) async {
    await tester.tap(find.text('Sugar').first);
    await animated(tester);
    if (fromStore) {
      await tester.tap(key('line-take-from'));
      await animated(tester);
      await tester.tap(key('line-take-from-$store'));
      await animated(tester);
    }
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await animated(tester);
  }

  permTest('one place: no chip in the sheet', (tester) async {
    await open(tester, several: false);
    await tester.tap(find.text('Sugar').first);
    await animated(tester);
    expect(find.byType(QuantitySheet), findsOneWidget);
    expect(key('line-take-from'), findsNothing);
  });

  permTest('two lines of one product from two places; saved so, and said on '
      'the invoice', (tester) async {
    await open(tester);
    await add(tester);
    await add(tester, fromStore: true);
    final lines = appOf(tester).read(cartProvider).lines;
    expect([for (final line in lines) line.locationId], [null, store]);
    expect(key('cart-line-from-${lines.first.id}'), findsNothing);
    expect(textOf(tester, 'cart-line-from-${lines.last.id}'), 'From: Store');
    await tester.tap(key('sale-save'));
    await animated(tester);
    expect(await onDb(tester, () async => (await shop.has(shop.sugar))!), 9);
    final left = await onDb(
      tester,
      () async => (await shop.stock.stockOf([shop.sugar], locationId: store))[
          shop.sugar]!,
    );
    expect(left.qtyThousandths, 2000);

    final id = await onDb(tester, () async =>
        (await shop.db.query('invoices')).single['id']! as int);
    await pumpAs(tester, shop.database, InvoiceDetailScreen(invoiceId: id));
    await animated(tester);
    expect(textOf(tester, 'invoice-from-$store'), 'From Store: Sugar');
  });

  permTest('each place has its own rule: only the line from the store is '
      'refused where the store does not go below zero', (tester) async {
    await open(tester);
    await onDb(tester, () async {
      await shop.stock.setBelowZero(store, BelowZero.forbid);
      return true;
    });
    final product = await onDb(tester, () => shop.product(shop.sugar));
    appOf(tester)
        .read(cartProvider.notifier)
        .add(lineOf(product, pieces: 50));
    await settle(tester);
    await tester.tap(key('sale-save'));
    await animated(tester);
    expect(await onDb(tester, shop.sales), 1, reason: 'the shop only warns');

    await pumpAs(tester, shop.database, const SaleScreen());
    appOf(tester).read(cartProvider.notifier)
      ..add(lineOf(product))
      ..add(lineOf(product, pieces: 4).copyWith(locationId: () => store));
    await settle(tester);
    final last = appOf(tester).read(cartProvider).lines.last;
    expect(key('cart-line-stock-${last.id}'), findsOneWidget);
    await tester.tap(key('sale-save'));
    await animated(tester);
    expect(find.textContaining('Sugar: 3 piece in stock'), findsOneWidget);
    expect(await onDb(tester, shop.sales), 1);

  });
}
