import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/reports/xlsx_reader.dart';
import 'package:souqi/domain/models/purchase.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/stock/expiry_screen.dart';
import 'package:souqi/features/stock/stock_count_screen.dart';
import 'package:souqi/features/stock/stock_list_screen.dart';
import 'package:souqi/features/stock/stock_product_screen.dart';
import 'package:souqi/features/stock/stock_report_screens.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../invoice_test_utils.dart' show FakeNativeBridge;
import '../permissions/permissions_test_kit.dart' show PermShop;
import '../purchases/purchase_test_kit.dart';

/// "EXPIRES SOON" AND THE REPORTS OF STOCK AND PURCHASES ON SCREEN (app
/// 2.0.6, docs/inventory-design.md §11.3, §19.1). The numbers themselves:
/// test/data/orders_test.dart.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late BuyingShop shop;
  late Directory folder;

  setUp(() => folder = Directory.systemTemp.createTempSync('souqi-reports'));
  tearDown(() async {
    await shop.shop.close();
    folder.deleteSync(recursive: true);
  });

  final soon = DateTime.now().add(const Duration(days: 10));

  /// 12 of sugar bought at 1,000, good for ten more days; 20 of tea at 2,000
  /// without a date.
  Future<void> open(
    WidgetTester tester, {
    PermShop? users,
    List<Feature> features = const [],
  }) async {
    shop = await onDb(
      tester,
      () => BuyingShop.open(database: users?.database, features: features),
    );
    await onDb(tester, () async {
      await shop.shop.count(shop.shop.sugar, 0);
      await shop.shop.count(shop.shop.tea, 0);
      await shop.receive([
        PurchaseLine(
          productId: shop.shop.sugar,
          name: 'Sugar',
          unitName: 'piece',
          baseUnitName: 'piece',
          qtyThousandths: 12000,
          priceMinor: 1000,
          expiresAt: soon,
        ),
        shop.line(shop.shop.tea, 20, price: 2000, name: 'Tea'),
      ]);
      return true;
    });
  }

  Future<void> show(WidgetTester tester, Widget screen, {int? userId}) =>
      pumpAs(
        tester,
        shop.shop.database,
        screen,
        userId: userId,
        outputDir: folder,
      );

  Future<void> tap(WidgetTester tester, String name) =>
      reachAndTap(tester, key(name));

  /// "Export to Excel" on the page that is open; the rows of the file.
  Future<List<List<String>>> exported(WidgetTester tester) async {
    final bridge =
        appOf(tester).read(nativeBridgeProvider) as FakeNativeBridge;
    final before = bridge.shared.length;
    await tester.tap(key('report-export'));
    for (var i = 0; i < 400 && bridge.shared.length == before; i++) {
      await settle(tester, 2);
    }
    expect(bridge.shared.length, before + 1);
    final bytes = await onDb(
      tester,
      () => File(bridge.shared.last.path).readAsBytes(),
    );
    return [
      for (final row in readXlsx(bytes))
        [for (final cell in row.cells.values) cell.text],
    ];
  }

  permTest('expires soon: what is probably left opens the write-off with '
      'that quantity', (tester) async {
    await open(tester);
    final sugar = shop.shop.sugar;
    await show(tester, const StockListScreen());
    await tap(tester, 'stock-more');
    await tester.tap(key('stock-more-expiry'));
    await animated(tester);
    expect(find.byType(ExpiryScreen), findsOneWidget);
    expect(key('expiry-$sugar-0'), findsOneWidget);
    expect(find.textContaining('12 piece'), findsOneWidget);
    expect(find.textContaining('12,000'), findsOneWidget);

    final rows = await exported(tester);
    expect(rows.last.first, 'Sugar');
    expect(rows.last, contains('12'));
    expect(rows.last, contains('12000'));

    await tap(tester, 'expiry-7');
    expect(key('expiry-$sugar-0'), findsNothing);
    await tap(tester, 'expiry-30');
    await tester.tap(key('expiry-write-off-0'));
    await animated(tester);
    expect(
      tester
          .widget<EditableText>(find.descendant(
            of: key('stock-write-off-qty'),
            matching: find.byType(EditableText),
          ))
          .controller
          .text,
      '12',
    );
    await tester.enterText(key('stock-write-off-qty'), '5');
    await tap(tester, 'stock-write-off-save');
    await settle(tester);
    expect(await onDb(tester, () async => (await shop.shop.has(sugar))!), 7);
    expect(find.textContaining('7 piece'), findsOneWidget);
    final off = await onDb(tester, () => shop.shop.moves(sugar));
    expect(off.last['reason'], 'EXPIRED');
  });

  permTest('a date is given while counting, and shows on "Expires soon"',
      (tester) async {
    await open(tester);
    final oil = shop.shop.oil;
    final product = await onDb(tester, () => shop.shop.product(oil));
    await show(tester, StockProductScreen(product: product));
    await tap(tester, 'stock-product-count');
    await tester.enterText(key('stock-count-qty'), '6');
    await tester.tap(key('stock-count-expires'));
    await animated(tester);
    await tester.tap(find.text('OK'));
    await animated(tester);
    await tap(tester, 'stock-count-save');
    await settle(tester);
    final moves = await onDb(tester, () => shop.shop.moves(oil));
    expect(moves.last['expires_at'], isNotNull);
    await show(tester, const ExpiryScreen());
    expect(key('expiry-$oil-0'), findsOneWidget);
    expect(find.textContaining('6 piece'), findsOneWidget);
  });

  permTest('the list of reports, and each of them', (tester) async {
    await open(tester);
    await show(tester, const StockListScreen());
    await tap(tester, 'stock-more');
    await tester.tap(key('stock-more-reports'));
    await animated(tester);
    expect(find.byType(StockReportsScreen), findsOneWidget);

    // Bought today, never sold: slow only for what was there before.
    await tap(tester, 'report-slow');
    expect(find.byType(SlowMoversScreen), findsOneWidget);
    await tester.pageBack();
    await animated(tester);

    await tap(tester, 'report-past');
    // (The end of last month: before the shop kept stock.)
    expect(key('past-before'), findsOneWidget);
    await tester.pageBack();
    await animated(tester);

    await tap(tester, 'report-purchases');
    expect(textOf(tester, 'report-total'), contains('52,000'));
    final bought = await exported(tester);
    expect(bought.last, contains('Ahmad'));
    expect(bought.last, contains('52000'));
    await tester.pageBack();
    await animated(tester);

    await tap(tester, 'report-owed');
    expect(key('owed-line-0'), findsOneWidget);
    expect(find.textContaining('52,000'), findsWidgets);
    await tester.pageBack();
    await animated(tester);
  });

  permTest('what a product cost each time, from its own page', (tester) async {
    await open(tester);
    await onDb(
      tester,
      () => shop.receive([shop.line(shop.shop.sugar, 10, price: 1200)]),
    );
    final sugar = await onDb(tester, () => shop.shop.product(shop.shop.sugar));
    await show(tester, StockProductScreen(product: sugar));
    await tap(tester, 'stock-product-prices');
    expect(find.byType(PriceHistoryScreen), findsOneWidget);
    expect(find.textContaining('1,200'), findsWidgets);
    expect(key('prices-line-1'), findsOneWidget);
    final rows = await exported(tester);
    expect(rows.where((row) => row.contains('Ahmad')), hasLength(2));
  });

  permTest('who may not see costs sees no value, and no purchases',
      (tester) async {
    final users = await onDb(tester, PermShop.open);
    await open(tester, users: users);
    await show(tester, const ExpiryScreen(), userId: users.cashier.id);
    expect(find.textContaining('12 piece'), findsOneWidget);
    expect(find.textContaining('12,000'), findsNothing);
    final rows = await exported(tester);
    expect(rows.last, isNot(contains('12000')));
    await show(tester, const StockReportsScreen(), userId: users.cashier.id);
    await tap(tester, 'report-purchases');
    expect(key('report-total'), findsNothing);
    expect(find.textContaining('52,000'), findsNothing);
  });

  permTest('the count page keeps the date with the product it was given for',
      (tester) async {
    await open(tester);
    final oil = shop.shop.oil;
    await show(tester, const StockCountScreen());
    await tap(tester, 'count-open-$oil');
    await tester.tap(key('keypad-4'));
    await tester.pump();
    await tester.tap(key('count-expires'));
    await animated(tester);
    await tester.tap(find.text('OK'));
    await animated(tester);
    await tester.tap(key('count-save'));
    await settle(tester);
    final moves = await onDb(tester, () => shop.shop.moves(oil));
    expect(moves.single['counted_thousandths'], 4000);
    expect(moves.single['expires_at'], isNotNull);
  });
}
