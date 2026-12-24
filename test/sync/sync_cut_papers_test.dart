import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/data/repositories/location_repository.dart';
import 'package:souqi/data/repositories/purchase_repository.dart';
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/data/repositories/transfer_repository.dart';
import 'package:souqi/data/sync/cut_papers.dart';
import 'package:souqi/data/sync/hub_change.dart';
import 'package:souqi/data/sync/sync_reader.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/stock.dart';
import 'package:souqi/domain/models/transfer.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'ops_14d.dart';
import 'place_sim.dart';
import 'purchase_sim.dart';
import 'simulator.dart';
import 'stock_sim.dart';

/// CUT BETWEEN A PAPER AND ITS GOODS (app 2.0.7, `CutPapers`): a counter got
/// the paper, the connection was cut before what it moved — and the main
/// device is lost before it could say the rest. Whoever takes over, the
/// shelf is as the old main device had it (chaos 31467, 31500).
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;
  late SimShop shop;
  late SimDevice two;
  late SimDevice three;
  late String tea;
  late String sugar;
  late String supplier;
  late int van;

  setUp(() async {
    sim = await Sim.open();
    shop = SimShop(sim);
    tea = await shop.product(sim.hub, 'Tea');
    sugar = await shop.product(sim.hub, 'Sugar');
    await SimStock.switchOn(sim.hub);
    await SimPurchases.switchOn(sim.hub);
    final places = LocationRepository(sim.hub.db);
    await places.switchOn();
    van = await places.add(name: 'Van', kind: StockLocation.van);
    supplier = await SimPurchases.supplier(sim.hub, 'Supplier');
    await SimPurchases.receive(sim.hub, supplier, {tea: 10, sugar: 10},
        price: 500);
    two = await sim.join('Counter 2');
    three = await sim.join('Counter 3');
  });
  tearDown(() => sim.close());

  Future<void> settleDown() async {
    for (var pass = 0; pass < 3; pass++) {
      for (final device in sim.clients) {
        final result = await sim.sync(device);
        expect(result.refused, isNull, reason: device.name);
        expect(result.stuck, isEmpty, reason: device.name);
      }
    }
  }

  Future<int> idOf(String table, String uuid) async =>
      (await SimShop.idOf(sim.hub, table, uuid))!;

  Future<int> send() async => TransferRepository(sim.hub.db).send(
        fromId: await SimStock.shop(sim.hub),
        toId: van,
        lines: [
          for (final (uuid, qty) in [(tea, 4000), (sugar, 1000)])
            TransferDraftLine(
              productId: await idOf('products', uuid),
              productName: 'Product',
              qtyThousandths: qty,
              baseQtyThousandths: qty,
            ),
        ],
      );

  Future<void> receive(int id) async {
    final transfers = TransferRepository(sim.hub.db);
    final transfer = (await transfers.transfer(id))!;
    // One piece of the first line did not arrive.
    await transfers.receive(id, {
      for (final (i, line) in transfer.lines.indexed)
        line.id: line.baseQtyThousandths - (i == 0 ? 1000 : 0),
    });
  }

  /// What was done before everybody was in step, and what the line was cut in.
  final papers = <String, (Future<Object?> Function(), Future<void> Function(Object?))>{
    'a sale': (
      () async => null,
      (_) async => shop.sell(sim.hub, {tea: 2, sugar: 1}),
    ),
    'the void of a sale': (
      () async => (await shop.sell(sim.hub, {tea: 2, sugar: 1})).uuid,
      (sale) => shop.voidSale(sim.hub, sale! as String),
    ),
    'a delivery': (
      () async => null,
      (_) async => SimPurchases.receive(sim.hub, supplier, {tea: 5, sugar: 3},
          price: 900),
    ),
    'the void of a delivery': (
      () async =>
          SimPurchases.receive(sim.hub, supplier, {tea: 5}, price: 900),
      (delivery) async => PurchaseRepository(sim.hub.db).voidPurchase(
            await idOf('purchases', delivery! as String),
            reason: 'twice',
          ),
    ),
    'a transfer that was sent': (() async => null, (_) => send()),
    'a transfer that was received': (send, (id) => receive(id! as int)),
  };

  for (final MapEntry(key: what, value: (before, cutIn)) in papers.entries) {
    for (final itself in [true, false]) {
      test(
          'CUT IN ${what.toUpperCase()}, and the main device is lost: '
          '${itself ? 'the counter it was cut on' : 'another counter'} takes '
          'over', () async {
        final made = await before();
        await settleDown();
        expect(await SyncStore(three.db).read(CutPapers.key), isNull);
        await cutIn(made);
        three.batchLimit = 1;
        final cut = await sim.sync(
          three,
          cutHubBefore: (message) =>
              message.type == SyncMessageType.rows &&
              SyncBatch.fromJson(message.json)
                  .rows
                  .any((row) => row.table == 'stock_movements'),
        );
        expect(cut.cut, isTrue);
        expect(await SyncStore(three.db).read(CutPapers.key), isNotNull);
        final wanted = await SimStock.levels(sim.hub.db);
        final averages = await SimStock.averages(sim.hub.db);
        expect(await SimStock.levels(three.db), isNot(wanted));

        final old = sim.hub;
        final (main, other) = itself ? (three, two) : (two, three);
        await HubChange.promote(main.db, approvedBy: 'Owner');
        sim.hub = main;
        sim.clients.remove(main);
        await HubMoves.followOverCode(sim, other, main);
        await settleDown();
        expect(await SimStock.levels(main.db), wanted);
        expect(await SimStock.averages(main.db), averages);
        await SimStock.expectSameShop(main, [other], when: what);
        await SimStock.expectGoodsLaw(main, [other], when: what);
        await SimPlaces.expectPlaceLaw(main, [other], when: what);
        for (final device in [main, other]) {
          expect(await SyncStore(device.db).read(CutPapers.key), isNull);
        }
        // The old one comes back: nothing moves twice.
        expect(await HubMoves.tell(sim, main, old), isTrue);
        await HubChange.retireReplaced(old.db);
        expect((await sim.sync(old)).handedIn, isTrue);
        await settleDown();
        expect(await SimStock.levels(main.db), wanted);
        await SimStock.expectSameShop(main, [other], when: '$what, back');
        await old.close();
      });
    }
  }

  test(
      'NEVER OF OLDER PAPERS: what the shop did not count when it was sold '
      'moves nothing, whoever takes over', () async {
    final stock = StockRepository(sim.hub.db);
    final id = await idOf('products', sugar);
    await stock.setTracking(id, tracked: false);
    await shop.sell(sim.hub, {sugar: 6});
    await stock.setTracking(id, tracked: true);
    await settleDown();
    await shop.sell(sim.hub, {tea: 1});
    three.batchLimit = 1;
    await sim.sync(
      three,
      cutHubBefore: (message) =>
          message.type == SyncMessageType.rows &&
          SyncBatch.fromJson(message.json)
              .rows
              .any((row) => row.table == 'stock_movements'),
    );
    final wanted = await SimStock.levels(sim.hub.db);
    final old = sim.hub;
    await HubChange.promote(three.db, approvedBy: 'Owner');
    sim.hub = three;
    sim.clients.remove(three);
    await HubMoves.followOverCode(sim, two, three);
    await settleDown();
    expect(await SimStock.levels(three.db), wanted);
    expect(await SimStock.of(three, sugar), 10);
    expect(await SimStock.of(three, tea), 9);
    await old.close();
  });
}
