import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/domain/models/stock.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/products/product_form_screen.dart';
import 'package:souqi/features/returns/return_items_screen.dart';
import 'package:souqi/features/sale/sale_providers.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/features/stock/stock_count_screen.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/domain/models/purchase_order.dart';
import 'package:souqi/domain/models/unit.dart';
import 'package:souqi/features/products/import_screen.dart';
import 'package:souqi/features/purchases/order_edit_screen.dart';
import 'package:souqi/features/stock/stock_dialogs.dart';
import 'package:souqi/features/stock/stock_list_screen.dart';
import 'package:souqi/features/stock/stock_product_screen.dart';
import 'package:souqi/features/stock/stock_settings.dart';
import 'package:souqi/features/stock/stock_value_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../landscape/landscape_seed.dart';
import '../turkish_test_kit.dart' show loadAppFonts;
import 'stock_test_kit.dart';

/// THE STOCK SCREENS ON THE SMALLEST PHONE (app 2.0.0): 360×640 at font
/// scale 1.3 with the REAL fonts and the app's theme, in Arabic, English and
/// Turkish, over long names and numbers in the hundred thousands — nothing
/// may overflow. (Sideways: test/features/landscape.)
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  late StockShop shop;

  tearDown(() async {
    RegionFormats.reset();
    await shop.close();
  });

  /// [busyStock], as a [StockShop].
  Future<void> seed(WidgetTester tester) async {
    shop = await onDb(
      tester,
      () => StockShop.open(on: false, features: const [Feature.profit]),
    );
    await onDb(tester, () async {
      await shop.db.delete('products');
      await shop.db.rawDelete(
        "DELETE FROM sqlite_sequence WHERE name = 'products'",
      );
      await busyStock(shop.database);
      shop.place = (await shop.stock.here())!.id;
      return true;
    });
    FeatureGate.switchOn([Feature.inventory, Feature.profit]);
  }

  Finder vertical() => find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      );

  Future<void> look(
    WidgetTester tester,
    Widget screen,
    String locale, {
    Future<void> Function()? ready,
  }) async {
    await pumpAs(
      tester,
      shop.database,
      screen,
      locale: locale,
      size: const Size(360, 640),
      textScale: 1.3,
      realTheme: true,
    );
    await settle(tester, 12);
    expect(tester.takeException(), isNull, reason: 'first frame, $locale');
    await ready?.call();
    expect(tester.takeException(), isNull, reason: 'ready, $locale');
    if (vertical().evaluate().isEmpty) return;
    for (var i = 0; i < 40; i++) {
      final position =
          tester.state<ScrollableState>(vertical().first).position;
      if (position.pixels >= position.maxScrollExtent) break;
      await tester.drag(vertical().first, const Offset(0, -200));
      await settle(tester, 3);
      expect(tester.takeException(), isNull, reason: '$locale, drag $i');
    }
  }

  for (final locale in ['ar', 'en', 'tr']) {
    group(locale, () {
      for (final (name, build) in <(String, Widget Function())>[
        ('the list', () => const StockListScreen()),
        ('a product', () => StockProductScreen(product: sidewaysStockProduct)),
        ('counting', () => const StockCountScreen()),
        ('the value', () => const StockValueScreen()),
        ('home', () => const HomeScreen()),
        (
          'the settings',
          () => const Scaffold(
                body: SingleChildScrollView(child: StockSettingsSection()),
              ),
        ),
        ('the product form',
            () => ProductFormScreen(product: sidewaysStockProduct)),
      ]) {
        permTest(name, (tester) async {
          await seed(tester);
          await onDb(tester, () async {
            await shop.belowZero(BelowZero.forbid);
            return true;
          });
          await look(tester, build(), locale);
        });
      }

      permTest('counting, a product on the page', (tester) async {
        await seed(tester);
        await look(
          tester,
          const StockCountScreen(),
          locale,
          ready: () async {
            await tester.tap(key('count-open-6'));
            await animated(tester);
            for (final digit in '123456789'.split('')) {
              await tester.tap(key('keypad-$digit'));
              await settle(tester, 2);
            }
            expect(key('count-save').hitTestable(), findsOneWidget);
          },
        );
      });

      permTest('the sale: the note on a line', (tester) async {
        await seed(tester);
        final product = await onDb(tester, () => shop.product(3));
        await look(
          tester,
          const SaleScreen(),
          locale,
          ready: () async {
            appOf(tester)
                .read(cartProvider.notifier)
                .add(lineOf(product, pieces: 999999));
            await settle(tester);
          },
        );
      });

      permTest('the return: shelf or damaged', (tester) async {
        await seed(tester);
        await look(
          tester,
          const ReturnItemsScreen(invoiceId: 1),
          locale,
          ready: () async {
            await tester.tap(key('return-all'));
            await settle(tester);
            expect(key('return-shelf-0'), findsOneWidget);
          },
        );
      });

      permTest('the dialogs', (tester) async {
        await seed(tester);
        const long = 'زيت دوار الشمس المستورد 5 لتر — عبوة اقتصادية كبيرة';
        for (final dialog in <Widget>[
          const StockCountDialog(
            name: long,
            unitName: 'كرتونة كبيرة',
            nowThousandths: 123456789,
          ),
          const WriteOffDialog(name: long, unitName: 'كرتونة كبيرة'),
          const StockMinimumDialog(
            name: long,
            unitName: 'كرتونة كبيرة',
            minThousandths: 123456789,
          ),
          const AlreadyCountedDialog(name: long, qty: '123,456.789 كرتونة'),
          const StockCostDialog(
            name: long,
            currencyCode: 'SYP',
            decimals: 2,
            costMinor: 123456789,
          ),
          const StockRolesDialog(),
          const StockSwitchOffDialog(),
          const StockRestZeroDialog(count: '123,456'),
          const CancelWriteOffDialog(qty: '123,456.789 كرتونة'),
          // App 2.0.6: from "Expires soon", with fill-up-to, orders, Excel.
          const WriteOffDialog(
            name: long,
            unitName: 'كرتونة كبيرة',
            qtyThousandths: 123456789,
            reason: WriteOffReason.expired,
            places: [
              (id: 1, name: 'المحل', have: '123,456.789 كرتونة'),
              (id: 2, name: 'المستودع خلف سوق الهال', have: '9 كرتونة'),
            ],
          ),
          const StockMinimumDialog(
            name: long,
            unitName: 'كرتونة كبيرة',
            minThousandths: 123456789,
            fillToThousandths: 987654321,
            withFill: true,
          ),
          const OrderQtyDialog(
            line: OrderLine(
              productId: 1,
              name: long,
              baseUnitName: 'قطعة',
              packageId: 1,
              qtyThousandths: 123456789,
            ),
            packages: [
              ProductPackage(
                id: 1,
                productId: 1,
                unitId: 1,
                factorThousandths: 1234567,
              ),
            ],
            units: {
              1: Unit(id: 1, nameAr: 'كرتونة كبيرة جداً', nameEn: 'Big carton'),
            },
            isNew: false,
          ),
          const OrderDiscardDialog(),
          const ImportSureDialog(count: 12345, forgets: true),
          const ImportUndoDialog(),
        ]) {
          await look(tester, Scaffold(body: dialog), locale);
        }
      });
    });
  }
}
