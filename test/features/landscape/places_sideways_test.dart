import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/domain/models/transfer.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/stock/location_screens.dart';
import 'package:souqi/features/stock/place_report_screen.dart';
import 'package:souqi/features/stock/stock_count_screen.dart';
import 'package:souqi/features/stock/stock_list_screen.dart';
import 'package:souqi/features/stock/stock_settings.dart';
import 'package:souqi/features/stock/stocktake_screens.dart';
import 'package:souqi/features/stock/transfer_screens.dart';

import 'landscape_kit.dart';
import 'landscape_seed.dart';

/// A PHONE HELD SIDEWAYS (app 2.0.2): the screens of several locations —
/// the places, transfers, stocktakes and the report per place — over
/// [busyPlaces], in three languages on both phones. (Upright, 360×640:
/// test/features/stock/places_layout_test.dart.)
void main() {
  setUpAll(setUpSideways);

  const features = [
    Feature.inventory,
    Feature.profit,
    Feature.purchases,
    Feature.multiLocation,
  ];

  SidewaysScreen screen(String name, Widget Function() build) =>
      SidewaysScreen(name, seed: busyPlaces, features: features, build: build);

  sidewaysScreens([
    screen('places', () => const LocationsScreen()),
    screen('a place', () => const LocationEditScreen(locationId: 4)),
    screen('transfers waiting', () => const TransfersScreen()),
    screen('all transfers', () => const TransfersScreen(open: false)),
    screen('send goods', () => const TransferFormScreen(toId: 4)),
    screen('a transfer received short',
        () => const TransferDetailScreen(transferId: 1)),
    screen('a transfer on its way',
        () => const TransferDetailScreen(transferId: 2)),
    screen(
      'receive a transfer',
      () => TransferReceiveScreen(
        transfer: sidewaysTransfer!,
        kind: ReceiptKind.received,
      ),
    ),
    screen('the paper of a transfer', () => longTransferPaperScreen()),
    screen('stocktakes', () => const StocktakesScreen()),
    screen('a new stocktake', () => const StocktakeOpenScreen()),
    screen('an open stocktake', () => const StocktakeScreen(stocktakeId: 1)),
    screen('an applied stocktake',
        () => const StocktakeScreen(stocktakeId: 2)),
    screen('the review of a stocktake',
        () => const StocktakeReviewScreen(stocktakeId: 1)),
    screen('counting for a stocktake',
        () => StockCountScreen(stocktake: sidewaysStocktake)),
    screen('stock per place', () => const PlaceReportScreen()),
    screen('stock, several places', () => const StockListScreen()),
    screen('home, several places', () => const HomeScreen()),
    screen(
      'the stock settings, several places',
      () => const Scaffold(
        body: SingleChildScrollView(child: StockSettingsSection()),
      ),
    ),
  ]);
}
