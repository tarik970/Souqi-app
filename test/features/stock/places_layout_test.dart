import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/domain/models/transfer.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/sale/sale_providers.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/features/stock/location_providers.dart';
import 'package:souqi/features/stock/location_screens.dart';
import 'package:souqi/features/stock/place_report_screen.dart';
import 'package:souqi/features/stock/stock_count_screen.dart';
import 'package:souqi/features/stock/stock_list_screen.dart';
import 'package:souqi/features/stock/stock_settings.dart';
import 'package:souqi/features/stock/stocktake_screens.dart';
import 'package:souqi/features/stock/transfer_screens.dart';
import 'package:souqi/features/vans/van_day_screen.dart';
import 'package:souqi/features/vans/van_screens.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../landscape/landscape_seed.dart';
import '../turkish_test_kit.dart' show loadAppFonts;
import 'stock_test_kit.dart';

/// THE SCREENS OF SEVERAL LOCATIONS ON THE SMALLEST PHONE (app 2.0.2):
/// 360×640 at font scale 1.3 with the REAL fonts and the app's theme, in
/// Arabic, English and Turkish, over [busyPlaces] — long names of places,
/// products and phones, numbers in the hundred thousands. Nothing may
/// overflow. (Sideways: test/features/landscape/places_sideways_test.dart.)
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
      await busyPlaces(shop.database);
      shop.place = 1;
      return true;
    });
    FeatureGate.switchOn(
      [Feature.inventory, Feature.profit, Feature.multiLocation],
    );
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
        ('places', () => const LocationsScreen()),
        ('a place', () => const LocationEditScreen(locationId: 4)),
        ('transfers waiting', () => const TransfersScreen()),
        ('all transfers', () => const TransfersScreen(open: false)),
        ('send goods', () => const TransferFormScreen(toId: 4)),
        ('a transfer received short',
            () => const TransferDetailScreen(transferId: 1)),
        ('a transfer on its way',
            () => const TransferDetailScreen(transferId: 2)),
        (
          'receive a transfer',
          () => TransferReceiveScreen(
                transfer: sidewaysTransfer!,
                kind: ReceiptKind.received,
              ),
        ),
        ('the paper of a transfer', longTransferPaperScreen),
        ('stocktakes', () => const StocktakesScreen()),
        ('a new stocktake', () => const StocktakeOpenScreen()),
        ('an open stocktake', () => const StocktakeScreen(stocktakeId: 1)),
        ('an applied stocktake',
            () => const StocktakeScreen(stocktakeId: 2)),
        ('the review', () => const StocktakeReviewScreen(stocktakeId: 1)),
        ('counting for a stocktake',
            () => StockCountScreen(stocktake: sidewaysStocktake)),
        ('stock per place', () => const PlaceReportScreen()),
        ('the stock list', () => const StockListScreen()),
        ('home', () => const HomeScreen()),
        ('the vans', () => const VansScreen()),
        ('a van', () => const VanScreen(vanId: 4)),
        ('load a van', () => const TransferFormScreen.van(vanId: 4)),
        ('the end of the day of a van', () => const VanDayScreen(vanId: 4)),
        (
          'the settings',
          () => const Scaffold(
                body: SingleChildScrollView(child: StockSettingsSection()),
              ),
        ),
      ]) {
        permTest(name, (tester) async {
          await seed(tester);
          await look(tester, build(), locale);
        });
      }

      permTest('the sale: "take from"', (tester) async {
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
            expect(key('sale-take-from'), findsOneWidget);
          },
        );
        // One line from another place (app 2.0.5): on the line, in its sheet.
        final container = appOf(tester);
        final places = await onDb(
          tester,
          () => container.read(stockPlacesProvider.future),
        );
        container.read(cartProvider.notifier).add(
              lineOf(product, pieces: 999999)
                  .copyWith(locationId: () => places.last.id),
            );
        await settle(tester);
        final line = container.read(cartProvider).lines.last;
        expect(tester.takeException(), isNull);
        await reach(tester, key('cart-line-from-${line.id}'));
        await tester.tap(key('cart-line-from-${line.id}'));
        await animated(tester);
        expect(key('line-take-from'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      permTest('the dialogs', (tester) async {
        await seed(tester);
        const long = 'زيت دوار الشمس المستورد 5 لتر — عبوة اقتصادية كبيرة';
        for (final dialog in <Widget>[
          const MultiLocationSwitchDialog(on: true),
          const MultiLocationSwitchDialog(on: false),
          const LocationDialog(),
          const LocationNameDialog(name: sidewaysStore),
          const TransferQtyDialog(
            name: long,
            unitName: 'كرتونة كبيرة',
            have: '123,456.789 كرتونة كبيرة',
          ),
          const TransferCancelDialog(),
          const VanCountDialog(count: longVanCount),
          const VanDayConfirmDialog(
            back: 123456,
            damaged: 123456,
            missing: 123456,
          ),
          const StocktakeCancelDialog(),
          const StocktakeReplaceDialog(
            name: long,
            was: '123,456.789 كرتونة كبيرة',
          ),
          const StocktakeReplaceDialog(
            name: long,
            was: '123,456.789 كرتونة كبيرة',
            unitName: 'كرتونة كبيرة',
            all: true,
          ),
          const StocktakeApplyDialog(
            count: 123456,
            products: '123,456',
            quiet: 3,
          ),
        ]) {
          await look(tester, Scaffold(body: dialog), locale);
        }
      });
    });
  }
}
