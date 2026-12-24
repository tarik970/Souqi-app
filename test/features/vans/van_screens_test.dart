import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/data/repositories/location_repository.dart';
import 'package:souqi/data/repositories/purchase_switch.dart';
import 'package:souqi/data/repositories/stock_ledger.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/transfer_repository.dart';
import 'package:souqi/domain/models/stock.dart';
import 'package:souqi/domain/models/transfer.dart';
import 'package:souqi/features/daily_summary/daily_summary_screen.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/products/product_form_screen.dart';
import 'package:souqi/features/sale/sale_providers.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/features/stats/stats_screen.dart';
import 'package:souqi/features/stock/stock_list_screen.dart';
import 'package:souqi/features/stock/transfer_screens.dart';
import 'package:souqi/features/vans/van_day_screen.dart';
import 'package:souqi/features/vans/van_screens.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../stock/stock_test_kit.dart';

/// VANS ON THE SCREENS (app 2.0.7, docs/inventory-design.md §16): the
/// owner's view and "Load van"; on the van's phone the load that waits and
/// the end of the day — and what a distributor's phone does not show.
void main() {
  setUpAll(sqfliteFfiInit);
  late StockShop shop;
  late int van;
  tearDown(() async {
    DeviceGate.reset();
    await shop.close();
  });

  /// A shop with 100 Sugar and 50 Tea at the shop and an empty van.
  /// [onVan]: this device sells from the van.
  Future<void> open(
    WidgetTester tester, {
    bool several = true,
    bool withVan = true,
    bool onVan = false,
    List<Feature> features = const [],
  }) async {
    shop = await onDb(tester, StockShop.open);
    await onDb(tester, () async {
      await shop.count(shop.sugar, 100);
      await shop.count(shop.tea, 50);
      if (!several) return true;
      final places = LocationRepository(shop.db);
      await places.switchOn();
      if (!withVan) return true;
      van = await places.add(name: 'Van 1', kind: StockLocation.van);
      await shop.stock.restIsZero(locationId: van);
      for (final (no, name) in [(0, 'Main'), (3, 'Phone of Omar')]) {
        await shop.db.insert('devices', {
          'device_no': no,
          'install_id': 'i$no',
          'paired_at': 1,
          'name': name,
        });
      }
      await places.setDeviceLocation(onVan ? 0 : 3, van);
      return true;
    });
    FeatureGate.switchOn([
      Feature.inventory,
      if (several) Feature.multiLocation,
      ...features,
    ]);
  }

  Future<int> send(Map<int, int> goods, {bool receive = false}) async {
    final transfers = TransferRepository(shop.db);
    final id = await transfers.send(
      fromId: shop.place,
      toId: van,
      lines: [
        for (final MapEntry(key: product, value: qty) in goods.entries)
          TransferDraftLine(
            productId: product,
            productName: product == shop.sugar ? 'Sugar' : 'Tea',
            qtyThousandths: qty * 1000,
            baseQtyThousandths: qty * 1000,
          ),
      ],
    );
    if (receive) {
      await transfers.receive(id, {
        for (final line in (await transfers.transfer(id))!.lines)
          line.id: line.baseQtyThousandths,
      });
    }
    return id;
  }

  Future<num?> has(int product, int place) async {
    final found =
        (await shop.stock.stockOf([product], locationId: place))[product];
    return found == null || !found.isCounted
        ? null
        : found.qtyThousandths / 1000;
  }

  Future<void> sell(WidgetTester tester, int product, int pieces) async {
    final item = await onDb(tester, () => shop.product(product));
    await pumpAs(tester, shop.database, const SaleScreen());
    appOf(tester).read(cartProvider.notifier).add(lineOf(item, pieces: pieces));
    await settle(tester);
    await tester.tap(key('sale-save'));
    await animated(tester);
  }

  permTest('one place, or no van: the home page says nothing of vans',
      (tester) async {
    await open(tester, several: false);
    await pumpAs(tester, shop.database, const HomeScreen());
    await settle(tester, 6);
    expect(key('home-nav-vans'), findsNothing);
    expect(key('home-nav-van-day'), findsNothing);
    await onDb(tester, () async {
      await LocationRepository(shop.db).switchOn();
      return true;
    });
    FeatureGate.switchOn([Feature.inventory, Feature.multiLocation]);
    await pumpAs(tester, shop.database, const HomeScreen());
    await settle(tester, 6);
    expect(key('home-nav-stock'), findsOneWidget);
    expect(key('home-nav-vans'), findsNothing);
    expect(key('home-van-load'), findsNothing);
  });

  permTest('the owner: the van with its phone, "Load van" from its last '
      'load, sent and waiting', (tester) async {
    await open(tester);
    await onDb(tester, () => send({shop.sugar: 30, shop.tea: 60}));
    await onDb(tester, () async {
      final transfers = TransferRepository(shop.db);
      final id = (await transfers.unreceived()).single.id;
      await transfers.receive(id, {
        for (final line in (await transfers.transfer(id))!.lines)
          line.id: line.baseQtyThousandths,
      });
      return true;
    });
    await pumpAs(tester, shop.database, const HomeScreen());
    await settle(tester, 6);
    expect(key('home-nav-van-day'), findsNothing);
    await reachAndTap(tester, key('home-nav-vans'));
    await animated(tester);
    expect(
      textOf(tester, 'van-contact-$van'),
      'Phone of Omar · not connected yet',
    );
    await tester.tap(key('van-load-$van'));
    await animated(tester);
    expect(key('van-fill-day'), findsNothing, reason: 'it never sold');
    await tester.tap(key('van-fill-last'));
    await animated(tester);
    expect(key('transfer-line-${shop.sugar}'), findsOneWidget);
    expect(
      textOf(tester, 'van-have-${shop.sugar}'),
      'in the van 30 · at the sender 70',
    );
    // 60 Tea are asked for and none is left (it went below zero).
    final tea = tester.widget<Text>(key('van-have-${shop.tea}'));
    expect(tea.style?.color, isNotNull);
    await tester.tap(key('transfer-save'));
    await animated(tester);
    expect(find.byType(TransferDetailScreen), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await animated(tester);
    expect(key('van-way-$van'), findsOneWidget);
  });

  permTest('one van: its sales, its profit, its losses — by who may see them',
      (tester) async {
    await open(tester, onVan: true, features: const [Feature.profit]);
    await onDb(tester, () async {
      await PurchaseSwitch(shop.db).on();
      for (final id in [shop.sugar, shop.tea]) {
        await StockLedger.setCost(shop.db,
            productId: id, costE6: 10 * 1000000, currencyCode: 'SYP');
      }
      await send({shop.sugar: 30}, receive: true);
      return true;
    });
    await sell(tester, shop.sugar, 4);
    expect(await onDb(tester, () async => (await has(shop.sugar, van))!), 26);
    await onDb(tester, () async {
      await shop.stock.writeOff(
        productId: shop.sugar,
        locationId: van,
        qtyThousandths: 2000,
        reason: WriteOffReason.damaged,
      );
      return true;
    });
    await pumpAs(tester, shop.database, VanScreen(vanId: van));
    await settle(tester, 8);
    expect(key('van-fig-sold'), findsOneWidget);
    expect(key('van-fig-profit'), findsOneWidget);
    expect(key('van-fig-net'), findsOneWidget);
    expect(
      find.descendant(
        of: key('van-fig-losses'),
        matching: find.textContaining('20'),
      ),
      findsOneWidget,
    );
    // Profit off in this shop: not a word of it.
    FeatureGate.applySwitches([Feature.inventory, Feature.multiLocation]);
    await pumpAs(tester, shop.database, VanScreen(vanId: van));
    await settle(tester, 8);
    expect(key('van-fig-sold'), findsOneWidget);
    expect(key('van-fig-profit'), findsNothing);
  });

  permTest('the van\'s phone: the load waits on the home page; the end of '
      'the day in one page', (tester) async {
    await open(tester, onVan: true);
    final load = await onDb(tester, () => send({shop.sugar: 30, shop.tea: 5}));
    await pumpAs(tester, shop.database, const HomeScreen());
    await settle(tester, 6);
    expect(key('home-van-load'), findsOneWidget);
    await tester.tap(key('home-van-load'));
    await animated(tester);
    expect(find.byType(TransferDetailScreen), findsOneWidget);
    await onDb(tester, () async {
      final transfers = TransferRepository(shop.db);
      await transfers.receive(load, {
        for (final line in (await transfers.transfer(load))!.lines)
          line.id: line.baseQtyThousandths,
      });
      return true;
    });
    await sell(tester, shop.sugar, 10);

    await pumpAs(tester, shop.database, const HomeScreen());
    await settle(tester, 6);
    expect(key('home-van-load'), findsNothing);
    await reachAndTap(tester, key('home-nav-van-day'));
    await animated(tester);
    expect(find.byType(VanDayScreen), findsOneWidget);
    expect(key('van-day-cash'), findsOneWidget);
    expect(key('van-day-line-${shop.sugar}'), findsOneWidget);
    // 20 should be there: 17 go back, 1 is damaged, 2 are missing.
    await reachAndTap(tester, key('van-day-line-${shop.sugar}'));
    await animated(tester);
    await tester.enterText(
      find.descendant(
        of: key('van-count-back'),
        matching: find.byType(TextField),
      ),
      '17',
    );
    await tester.enterText(
      find.descendant(
        of: key('van-count-damaged'),
        matching: find.byType(TextField),
      ),
      '1',
    );
    await settle(tester);
    expect(textOf(tester, 'van-count-missing'), 'missing 2 piece');
    await tester.tap(key('van-count-save'));
    await animated(tester);
    await tester.tap(key('van-day-finish'));
    await animated(tester);
    expect(key('van-day-dialog'), findsOneWidget);
    await tester.tap(key('van-day-yes'));
    await animated(tester);
    await settle(tester, 6);
    expect(key('van-day-done'), findsOneWidget);
    expect(await onDb(tester, () async => (await has(shop.sugar, van))!), 0);
    final open_ = await onDb(
      tester,
      () => TransferRepository(shop.db).unreceived(),
    );
    expect((open_.single.fromId, open_.single.toId), (van, shop.place));
    final sent = await onDb(
      tester,
      () async => (await TransferRepository(shop.db).transfer(open_.single.id))!,
    );
    expect(
      {for (final line in sent.lines) line.productId: line.baseQtyThousandths},
      {shop.sugar: 17000, shop.tea: 5000},
    );
    expect(await onDb(tester, () => shop.audit('VAN_DAY_END')), hasLength(1));
  });

  permTest('the goods stay in the van: nothing is sent', (tester) async {
    await open(tester, onVan: true);
    await onDb(tester, () => send({shop.tea: 5}, receive: true));
    await pumpAs(tester, shop.database, VanDayScreen(vanId: van));
    await settle(tester, 8);
    await tester.tap(find.text('Stays in the van'));
    await settle(tester);
    expect(find.textContaining('stays 5'), findsOneWidget);
    await tester.tap(key('van-day-finish'));
    await animated(tester);
    expect(find.text('Nothing goes back to the shop.'), findsOneWidget);
    await tester.tap(key('van-day-yes'));
    await animated(tester);
    await settle(tester, 6);
    expect(key('van-day-done'), findsOneWidget);
    expect(key('van-day-transfer'), findsNothing);
    expect(await onDb(tester, () async => (await has(shop.tea, van))!), 5);
  });

  permTest('blind close: the end of the day does not say the cash',
      (tester) async {
    await open(tester, onVan: true, features: const [Feature.shifts]);
    await onDb(tester, () async {
      await shop.db.insert(
        'settings',
        {'key': 'shift_blind_close', 'value': '1', 'updated_at': 1},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return true;
    });
    await pumpAs(tester, shop.database, VanDayScreen(vanId: van));
    await settle(tester, 8);
    expect(key('van-day-cash-hidden'), findsOneWidget);
    expect(key('van-day-cash'), findsNothing);
  });

  permTest('a distributor\'s phone: its own van, no costs, no profit, no '
      'other place', (tester) async {
    await open(tester, onVan: true, features: const [Feature.profit]);
    await onDb(tester, () async {
      await StockLedger.setCost(shop.db,
          productId: shop.sugar, costE6: 10 * 1000000, currencyCode: 'SYP');
      await send({shop.sugar: 30}, receive: true);
      await shop.db.update('local_state', {'role': 'C', 'field_copy': 1});
      return true;
    });
    DeviceGate.apply(
      await onDb(
        tester,
        () async => (await SyncRepository(shop.db).identity())!,
      ),
    );
    expect(DeviceGate.isField, isTrue);
    expect(costsOn, isFalse);
    addTearDown(() => FeatureGate.applyDevice(field: false));

    await pumpAs(tester, shop.database, const HomeScreen());
    await settle(tester, 8);
    expect(key('home-nav-van-day'), findsOneWidget);
    expect(key('home-nav-vans'), findsNothing);
    expect(key('home-nav-purchases'), findsNothing);

    await pumpAs(tester, shop.database, const StockListScreen());
    await settle(tester, 8);
    expect(find.text('Sugar'), findsWidgets);
    expect(find.textContaining('70'), findsNothing, reason: 'the shop\'s own');

    for (final page in <Widget>[
      ProductFormScreen(product: await onDb(tester, () => shop.product(shop.sugar))),
      const StatsScreen(),
      const DailySummaryScreen(),
    ]) {
      await pumpAs(tester, shop.database, page);
      await settle(tester, 8);
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Gross profit'), findsNothing);
      expect(find.textContaining('Cost'), findsNothing);
    }
  });
}
