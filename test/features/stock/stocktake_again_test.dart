import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/data/repositories/location_repository.dart';
import 'package:souqi/data/repositories/stocktake_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/features/stock/stocktake_screens.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'stock_test_kit.dart';

/// STOCKTAKES IN APP 2.0.5: a counter opens one (the main device still
/// applies it), and the review has a "Count again" button.
void main() {
  setUpAll(sqfliteFfiInit);
  late StockShop shop;
  late StocktakeRepository takes;
  late int here;
  tearDown(() async => shop.close());

  Future<void> open(WidgetTester tester) async {
    shop = await onDb(tester, StockShop.open);
    takes = StocktakeRepository(shop.db);
    here = await onDb(tester, () async {
      await shop.count(shop.sugar, 10);
      await LocationRepository(shop.db).switchOn();
      return (await shop.stock.here())!.id;
    });
    FeatureGate.switchOn([Feature.inventory, Feature.multiLocation]);
  }

  permTest('a counter opens a stocktake and counts in it; reviewing and '
      'stopping it stay on the main device', (tester) async {
    await open(tester);
    await onDb(
      tester,
      () => shop.db.update('local_state', {'role': 'C', 'device_no': 2}),
    );
    DeviceGate.role = DeviceRole.client;
    addTearDown(DeviceGate.reset);
    await pumpAs(tester, shop.database, const StocktakesScreen());
    await tester.tap(key('stocktake-new'));
    await animated(tester);
    expect(key('stocktake-open-here'), findsOneWidget);
    await tester.enterText(key('stocktake-name'), 'Shelf A');
    await tester.tap(key('stocktake-open-save'));
    await animated(tester);
    final made = await onDb(tester, takes.list);
    expect(made.single.name, 'Shelf A');
    expect(made.single.isOpen, isTrue);
    // Its page: count, but neither review nor stop.
    expect(key('stocktake-count'), findsOneWidget);
    await tester.tap(key('stocktake-review'), warnIfMissed: false);
    await animated(tester);
    expect(find.byType(StocktakeReviewScreen), findsNothing);
    await tester.tap(key('stocktake-cancel'), warnIfMissed: false);
    await animated(tester);
    expect(key('stocktake-cancel-dialog'), findsNothing);
  });

  permTest('"Count again" in the review: the new number takes the place of '
      'both devices\' lines, and the choice between them is gone',
      (tester) async {
    await open(tester);
    final id = await onDb(tester, () async {
      final id = await takes.open(name: 'Shelf', locationId: here);
      await takes.count(id, productId: shop.sugar, countedThousandths: 4000);
      await shop.db.update('local_state', {'device_no': 2});
      await takes.count(id, productId: shop.sugar, countedThousandths: 5000);
      await shop.db.update('local_state', {'device_no': 0});
      return id;
    });
    await pumpAs(
      tester,
      shop.database,
      StocktakeReviewScreen(stocktakeId: id),
    );
    await reach(tester, key('stocktake-keep-${shop.sugar}-2'));
    await tester.tap(key('stocktake-keep-${shop.sugar}-2'));
    await animated(tester);
    await reach(tester, key('stocktake-again-twice-${shop.sugar}'));
    await tester.tap(key('stocktake-again-twice-${shop.sugar}'));
    await animated(tester);
    expect(find.textContaining('9'), findsWidgets);
    await tester.enterText(key('stocktake-replace-qty'), '8');
    await tester.tap(key('stocktake-replace-save'));
    await animated(tester);
    await settle(tester, 24);
    expect(key('stocktake-twice'), findsNothing);
    expect(key('stocktake-again-diff-${shop.sugar}'), findsOneWidget);
    await tester.tap(key('stocktake-apply'));
    await animated(tester);
    await tester.tap(key('stocktake-apply-yes'));
    await animated(tester);
    await settle(tester, 24);
    expect(
      (await onDb(tester, () => shop.stock.stockOf([shop.sugar], locationId: here)))[shop.sugar]!
          .qtyThousandths,
      8000,
    );
  });
}
