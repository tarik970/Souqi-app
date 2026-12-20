import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/utils/shop_clock.dart';
import 'package:souqi/data/repositories/daily_summary_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/domain/models/stock.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/products/product_form_screen.dart';
import 'package:souqi/features/settings/storage_providers.dart';
import 'package:souqi/features/stock/stock_count_screen.dart';
import 'package:souqi/features/stock/stock_list_screen.dart';
import 'package:souqi/features/stock/stock_product_screen.dart';
import 'package:souqi/features/stock/stock_settings.dart';
import 'package:souqi/features/stock/stock_value_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'stock_test_kit.dart';

/// THE STOCK SCREENS (app 2.0.0), over a real database: the switch in the
/// settings, the list, a product's page with its history, counting, the
/// value, and what the home screen says.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late StockShop shop;

  tearDown(() => shop.close());

  Widget page(Widget body) =>
      Scaffold(body: SingleChildScrollView(child: body));

  Future<num> has(WidgetTester tester, int id) =>
      onDb(tester, () async => (await shop.has(id)) ?? -999);

  group('Settings → Stock', () {
    permTest('switched on: the shop has a place, nothing is counted; the '
        'choices show; switched off asks first', (tester) async {
      shop = await onDb(tester, () => StockShop.open(on: false));
      await pumpAs(tester, shop.database, page(const StockSettingsSection()));
      expect(key('setting-stock'), findsOneWidget);
      expect(key('setting-stock-below-zero'), findsNothing);
      expect(key('setting-stock-rest-zero'), findsNothing);

      await tester.tap(key('setting-stock'));
      await animated(tester);
      expect(FeatureGate.isOn(Feature.inventory), isTrue);
      final places = await onDb(tester, shop.stock.locations);
      expect(places.single.belowZero, BelowZero.warn);
      shop.place = places.single.id;
      expect(await has(tester, shop.sugar), -999, reason: 'not counted yet');

      // (The app starts over here; the section alone is drawn again.)
      await pumpAs(tester, shop.database, page(const StockSettingsSection()));
      expect(key('setting-stock-below-zero'), findsOneWidget);
      // One phone has no other devices to say anything about.
      expect(key('setting-stock-counters'), findsNothing);

      // Kept: nothing happened.
      await tester.tap(key('setting-stock'));
      await animated(tester);
      expect(key('stock-off-dialog'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await animated(tester);
      expect(FeatureGate.isOn(Feature.inventory), isTrue);

      await tester.tap(key('setting-stock'));
      await animated(tester);
      await tester.tap(key('stock-off-yes'));
      await animated(tester);
      expect(FeatureGate.isOn(Feature.inventory), isFalse);
    });

    permTest('"Forbid" is stored and says what it cannot promise',
        (tester) async {
      shop = await onDb(tester, StockShop.open);
      await pumpAs(tester, shop.database, page(const StockSettingsSection()));
      expect(key('setting-stock-forbid-note'), findsNothing);
      await tester.tap(key('setting-stock-below-zero'));
      await animated(tester);
      await tester.tap(find.text('Forbid').last);
      await animated(tester);
      expect(key('setting-stock-forbid-note'), findsOneWidget);
      final place = await onDb(tester, () async => (await shop.stock.here())!);
      expect(place.belowZero, BelowZero.forbid);
    });

    permTest('"Everything not counted is 0": only what is not counted, after '
        'a question', (tester) async {
      shop = await onDb(tester, StockShop.open);
      await onDb(tester, () async {
        await shop.count(shop.sugar, 7);
        return true;
      });
      await pumpAs(tester, shop.database, page(const StockSettingsSection()));
      await tester.tap(key('setting-stock-rest-zero'));
      await animated(tester);
      expect(key('stock-rest-zero-dialog'), findsOneWidget);
      expect(find.textContaining('Products not counted yet: 2'), findsOneWidget);
      await tester.tap(key('stock-rest-zero-yes'));
      await animated(tester);
      expect(await has(tester, shop.sugar), 7);
      expect(await has(tester, shop.tea), 0);
      expect(await has(tester, shop.oil), 0);
    });
  });

  group('the stock list', () {
    permTest('"–" until it is counted; the filters and how far the count is',
        (tester) async {
      shop = await onDb(tester, StockShop.open);
      await onDb(tester, () async {
        await shop.count(shop.sugar, 12);
        await shop.count(shop.tea, 2);
        await shop.stock.setMinimum(
          productId: shop.tea,
          locationId: shop.place,
          minThousandths: 5000,
        );
        return true;
      });
      await pumpAs(tester, shop.database, const StockListScreen());
      expect(textOf(tester, 'stock-qty-${shop.sugar}'), '12 piece');
      expect(textOf(tester, 'stock-qty-${shop.oil}'), '–');
      expect(find.text('2 of 3 counted'), findsOneWidget);
      expect(find.text('Low (1)'), findsOneWidget);
      expect(find.text('Not counted (1)'), findsOneWidget);
      // Nothing is below zero: no chip for it.
      expect(key('stock-filter-belowZero'), findsNothing);
      // The value needs costs.
      expect(key('stock-value'), findsNothing);

      await tester.tap(key('stock-filter-low'));
      await settle(tester);
      expect(key('stock-row-${shop.tea}'), findsOneWidget);
      expect(key('stock-row-${shop.sugar}'), findsNothing);
      await tester.tap(key('stock-filter-notCounted'));
      await settle(tester);
      expect(key('stock-row-${shop.oil}'), findsOneWidget);
      expect(key('stock-row-${shop.tea}'), findsNothing);

      await tester.tap(key('stock-filter-all'));
      await tester.enterText(key('stock-search'), 'sug');
      await settle(tester);
      expect(key('stock-row-${shop.sugar}'), findsOneWidget);
      expect(key('stock-row-${shop.oil}'), findsNothing);
    });

    permTest('a service and a card sold from codes are not on it',
        (tester) async {
      shop = await onDb(tester, StockShop.open);
      await onDb(tester, () async {
        await shop.db.update('products', {'kind': 'SERVICE', 'unit_id': null},
            where: 'id = ?', whereArgs: [shop.tea]);
        await shop.stock.setTracking(shop.oil, tracked: false);
        return true;
      });
      await pumpAs(tester, shop.database, const StockListScreen());
      expect(key('stock-row-${shop.sugar}'), findsOneWidget);
      expect(key('stock-row-${shop.tea}'), findsNothing);
      expect(key('stock-row-${shop.oil}'), findsNothing);
    });
  });

  group("a product's page", () {
    permTest('count, write off with a reason, take it back, a minimum — and '
        'the history says each of them', (tester) async {
      shop = await onDb(tester, StockShop.open);
      final sugar = await onDb(tester, () => shop.product(shop.sugar));
      await pumpAs(tester, shop.database, StockProductScreen(product: sugar));
      expect(textOf(tester, 'stock-product-qty'), '–');
      expect(key('stock-history-empty'), findsOneWidget);

      await tester.tap(key('stock-product-count'));
      await animated(tester);
      await tester.enterText(key('stock-count-qty'), 'x');
      await tester.tap(key('stock-count-save'));
      await settle(tester);
      expect(find.text('Enter a number'), findsOneWidget);
      await tester.enterText(key('stock-count-qty'), '20');
      await tester.tap(key('stock-count-save'));
      await animated(tester);
      expect(textOf(tester, 'stock-product-qty'), '20 piece');
      expect(find.text('First count'), findsOneWidget);

      await tester.tap(key('stock-product-write-off'));
      await animated(tester);
      await tester.enterText(key('stock-write-off-qty'), '3');
      await tester.tap(key('stock-reason-expired'));
      await settle(tester);
      await tester.tap(key('stock-write-off-save'));
      await animated(tester);
      expect(textOf(tester, 'stock-product-qty'), '17 piece');
      expect(find.textContaining('Expired'), findsOneWidget);

      final off = await onDb(
        tester,
        () async => (await shop.moves(shop.sugar)).last['id']! as int,
      );
      await tester.tap(key('stock-move-menu-$off'));
      await animated(tester);
      await tester.tap(key('stock-move-cancel-$off'));
      await animated(tester);
      await tester.tap(key('stock-cancel-write-off-yes'));
      await animated(tester);
      expect(textOf(tester, 'stock-product-qty'), '20 piece');
      expect(find.textContaining('Cancelled'), findsOneWidget);

      await tester.tap(key('stock-product-minimum'));
      await animated(tester);
      await tester.enterText(key('stock-minimum-qty'), '25');
      await tester.tap(key('stock-minimum-save'));
      await animated(tester);
      expect(find.text('25 piece'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('counting', () {
    Future<void> digits(WidgetTester tester, String text) async {
      for (final digit in text.split('')) {
        await tester.tap(key('keypad-$digit'));
        await settle(tester, 2);
      }
    }

    Future<void> scanned(WidgetTester tester, String code) async {
      await tester.enterText(key('count-search'), code);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await animated(tester);
    }

    Future<void> barcodes(WidgetTester tester) => onDb(tester, () async {
          for (final (id, code) in [
            (shop.sugar, '6291000000017'),
            (shop.tea, '6291000000024'),
          ]) {
            await shop.db.update('products', {'barcode': code},
                where: 'id = ?', whereArgs: [id]);
          }
          return true;
        });

    permTest('from the list of what is not counted: type, save, the next one',
        (tester) async {
      shop = await onDb(tester, StockShop.open);
      await pumpAs(tester, shop.database, const StockCountScreen());
      await tester.tap(key('count-open-${shop.oil}'));
      await animated(tester);
      expect(textOf(tester, 'count-product'), 'Oil');
      await digits(tester, '15');
      expect(textOf(tester, 'count-value'), '15 piece');
      await tester.tap(key('count-save'));
      await animated(tester);
      expect(await has(tester, shop.oil), 15);
      expect(key('count-done-${shop.oil}'), findsOneWidget);
      expect(key('count-open-${shop.oil}'), findsNothing);
      expect(find.text('1 of 3 counted'), findsOneWidget);
    });

    permTest('THE NEXT SCAN SAVES what is on the page; counted before: add '
        'or replace', (tester) async {
      shop = await onDb(tester, StockShop.open);
      await barcodes(tester);
      await pumpAs(tester, shop.database, const StockCountScreen());
      await scanned(tester, '6291000000017');
      expect(textOf(tester, 'count-product'), 'Sugar');
      await digits(tester, '8');
      await scanned(tester, '6291000000024');
      expect(await has(tester, shop.sugar), 8);
      expect(textOf(tester, 'count-product'), 'Tea');
      await digits(tester, '3');

      // The sugar again: the second shelf.
      await scanned(tester, '6291000000017');
      expect(await has(tester, shop.tea), 3);
      expect(key('already-counted-dialog'), findsOneWidget);
      await tester.tap(key('already-counted-add'));
      await animated(tester);
      await digits(tester, '5');
      await tester.tap(key('count-save'));
      await animated(tester);
      expect(await has(tester, shop.sugar), 13);

      await scanned(tester, '6291000000017');
      await tester.tap(key('already-counted-replace'));
      await animated(tester);
      await digits(tester, '9');
      await tester.tap(key('count-save'));
      await animated(tester);
      expect(await has(tester, shop.sugar), 9);
    });

    permTest('"+1 per scan" counts the scans of one product', (tester) async {
      shop = await onDb(tester, StockShop.open);
      await barcodes(tester);
      await pumpAs(tester, shop.database, const StockCountScreen());
      await tester.tap(find.text('+1 per scan'));
      await settle(tester);
      for (var i = 0; i < 3; i++) {
        await scanned(tester, '6291000000017');
      }
      expect(textOf(tester, 'count-value'), '3 piece');
      await scanned(tester, '6291000000024');
      expect(await has(tester, shop.sugar), 3);
      expect(textOf(tester, 'count-value'), '1 piece');
    });

    permTest('LEAVING THE PAGE counts what was typed', (tester) async {
      shop = await onDb(tester, StockShop.open);
      await pumpAs(
        tester,
        shop.database,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const StockCountScreen()),
            ),
            child: const Text('open it'),
          ),
        ),
      );
      await tester.tap(find.text('open it'));
      await animated(tester);
      await tester.tap(key('count-open-${shop.tea}'));
      await animated(tester);
      await digits(tester, '4');
      await tester.tap(find.byType(BackButton));
      await animated(tester);
      expect(find.byType(StockCountScreen), findsNothing);
      expect(await has(tester, shop.tea), 4);
    });
  });

  group('the value of the stock', () {
    permTest('at cost; without a cost apart; below zero apart and not '
        'subtracted', (tester) async {
      shop = await onDb(
          tester, () => StockShop.open(features: const [Feature.profit]));
      await onDb(tester, () async {
        for (final (id, cost) in [(shop.sugar, 750), (shop.tea, 100)]) {
          await shop.db.update(
            'products',
            {'cost_minor': cost, 'cost_currency_code': 'SYP'},
            where: 'id = ?',
            whereArgs: [id],
          );
        }
        await shop.count(shop.sugar, 10);
        await shop.count(shop.oil, 4);
        await shop.count(shop.tea, 0);
        await shop.db.rawUpdate(
          'UPDATE stock_levels SET qty_thousandths = -3000 '
          'WHERE product_id = ?',
          [shop.tea],
        );
        return true;
      });
      await pumpAs(tester, shop.database, const StockValueScreen());
      expect(textOf(tester, 'stock-value-total'), contains('7,500'));
      expect(find.textContaining('not in the total: 1'), findsOneWidget);
      expect(key('stock-value-below'), findsOneWidget);
    });
  });

  group('the home screen', () {
    permTest('off: no tile and no card', (tester) async {
      shop = await onDb(tester, () => StockShop.open(on: false));
      await pumpAs(tester, shop.database, const HomeScreen());
      expect(find.byIcon(Icons.warehouse_outlined), findsNothing);
      expect(key('home-low-stock'), findsNothing);
    });

    permTest('on: the tile; the card only while something is low',
        (tester) async {
      shop = await onDb(tester, StockShop.open);
      await pumpAs(tester, shop.database, const HomeScreen());
      expect(find.byIcon(Icons.warehouse_outlined), findsOneWidget);
      expect(key('home-low-stock'), findsNothing, reason: 'nothing counted');

      await onDb(tester, () async {
        await shop.count(shop.sugar, 0);
        return true;
      });
      await pumpAs(tester, shop.database, const HomeScreen());
      expect(find.text('Low stock: 1'), findsOneWidget);
      await tester.tap(key('home-low-stock'));
      await animated(tester);
      expect(find.byType(StockListScreen), findsOneWidget);
      expect(key('stock-row-${shop.sugar}'), findsOneWidget);
      expect(key('stock-row-${shop.tea}'), findsNothing);
    });
  });

  group('the product form', () {
    final save = find.widgetWithText(FilledButton, 'Save');

    Future<void> open(WidgetTester tester, int id) async {
      final product = await onDb(tester, () => shop.product(id));
      await pumpAs(
        tester,
        shop.database,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ProductFormScreen(product: product),
                ),
              ),
              child: const Text('open it'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open it'));
      await animated(tester);
    }

    permTest('off: no switch', (tester) async {
      shop = await onDb(tester, () => StockShop.open(on: false));
      await open(tester, shop.sugar);
      expect(key('product-track-stock'), findsNothing);
      expect(key('product-stock-page'), findsNothing);
    });

    permTest('"Keep the stock of this product" is stored only when it is not '
        'what its kind does', (tester) async {
      shop = await onDb(tester, StockShop.open);
      Future<Object?> stored() => onDb(
            tester,
            () async => '${(await shop.db.query('products', where: 'id = ?', whereArgs: [shop.sugar])).single['track_stock']}',
          );
      await open(tester, shop.sugar);
      await reachAndTap(tester, key('product-track-stock'));
      await reachAndTap(tester, save);
      expect(await stored(), '0');
      await open(tester, shop.sugar);
      await reachAndTap(tester, key('product-track-stock'));
      await reachAndTap(tester, save);
      expect(await stored(), 'null');
    });

    permTest('ANOTHER UNIT of a counted product: counted again at once',
        (tester) async {
      shop = await onDb(tester, StockShop.open);
      await onDb(tester, () async {
        await shop.count(shop.sugar, 240);
        return true;
      });
      await open(tester, shop.sugar);
      await reachAndTap(tester, find.byType(DropdownButtonFormField<int>));
      await tester.tap(find.text('box').last);
      await animated(tester);
      await reachAndTap(tester, save);
      expect(key('stock-count-dialog'), findsOneWidget);
      expect(find.textContaining('The stock was 240 piece'), findsOneWidget);
      await tester.enterText(key('stock-count-qty'), '20');
      await tester.tap(key('stock-count-save'));
      await animated(tester);
      expect(find.byType(ProductFormScreen), findsNothing);
      expect(await has(tester, shop.sugar), 20);
    });
  });

  test('the daily summary: how many are low, today only, and 0 when not asked',
      () async {
    shop = await StockShop.open();
    await shop.count(shop.sugar, 0);
    final summaries = DailySummaryRepository(shop.db);
    final today = ShopClock.now();
    Future<int> low(DateTime day, {required bool withStock}) async =>
        (await summaries.forDay(day, withProfit: false, withStock: withStock))
            .lowStockCount;
    expect(await low(today, withStock: true), 1);
    expect(await low(today, withStock: false), 0);
    expect(
      await low(today.subtract(const Duration(days: 1)), withStock: true),
      0,
    );
  });

  permTest('THE DAILY CHECK puts a wrong number right, once a day',
      (tester) async {
    shop = await onDb(tester, StockShop.open);
    await onDb(tester, () async {
      await shop.count(shop.sugar, 10);
      await shop.db
          .rawUpdate('UPDATE stock_levels SET qty_thousandths = 99000');
      return true;
    });
    final container =
        await pumpAs(tester, shop.database, const SizedBox.shrink());
    final housekeeping = container.read(housekeepingProvider.notifier);
    final first = await onDb(
        tester, () async => (await housekeeping.checkStockDaily())!);
    expect(first.wrong, 1);
    expect(await has(tester, shop.sugar), 10);
    await onDb(tester, () async {
      expect(await housekeeping.checkStockDaily(), isNull);
      expect(
        await SettingsRepository(shop.db).getInt(SettingsKeys.stockCheckedAt),
        greaterThan(0),
      );
      return true;
    });
  });
}
