import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/average_costs.dart';
import 'package:souqi/data/repositories/order_repository.dart';
import 'package:souqi/data/repositories/product_group_repository.dart';
import 'package:souqi/data/repositories/product_merge_repository.dart';
import 'package:souqi/data/repositories/purchase_repository.dart';
import 'package:souqi/data/repositories/purchase_switch.dart';
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/data/repositories/stock_ledger.dart';
import 'package:souqi/data/repositories/supplier_merge_repository.dart';
import 'package:souqi/data/repositories/supplier_repository.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/hub_change.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/data/sync/sync_applier.dart';
import 'package:souqi/data/sync/sync_outbox.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_reader.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/product_group.dart';
import 'package:souqi/domain/models/purchase.dart';
import 'package:souqi/domain/models/purchase_order.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'ops_14d.dart';
import 'order_sim.dart';
import 'purchase_sim.dart';
import 'simulator.dart';
import 'stock_sim.dart';

/// PURCHASES ON SEVERAL DEVICES (app 2.0.1, docs/inventory-design.md §5.2,
/// §8, §9.3): deliveries are received anywhere, with or without the main
/// device; one that the main device has is corrected with its yes; the same
/// delivery and the same supplier written down twice are asked about; what
/// is owed and what a product costs come out the same everywhere.
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;
  late SimShop shop;
  late SimDevice two;
  late SimDevice three;
  late String tea;
  late String sugar;
  late String ahmad;
  late SupplierBook book;

  setUp(() async {
    sim = await Sim.open();
    shop = SimShop(sim);
    book = SupplierBook();
    tea = await shop.product(sim.hub, 'Tea');
    sugar = await shop.product(sim.hub, 'Sugar');
    two = await sim.join('Counter 2');
    three = await sim.join('Counter 3');
    await SimPurchases.switchOn(sim.hub);
    ahmad = await SimPurchases.supplier(sim.hub, 'Ahmad');
    for (final client in [two, three]) {
      await sim.sync(client);
    }
  });
  tearDown(() => sim.close());

  Future<void> laws(String when) async {
    for (final device in [sim.hub, ...sim.clients]) {
      await book.note(device);
    }
    for (var pass = 0; pass < 3; pass++) {
      for (final device in sim.clients) {
        final result = await sim.sync(device);
        expect(result.refused, isNull, reason: device.name);
        expect(result.stuck, isEmpty, reason: device.name);
      }
    }
    await SimStock.expectSameShop(sim.hub, sim.clients, when: when);
    await SimStock.expectGoodsLaw(sim.hub, sim.clients, when: when);
    await SimPurchases.expectPurchaseLaw(sim.hub, sim.clients, when: when);
    await book.expectOnMain(sim.hub, when: when);
  }

  Future<int> owed(SimDevice device, [String? supplier]) async =>
      (await SimPurchases.balances(device.db))[
          '${supplier ?? ahmad} SYP'] ??
      0;

  Future<double?> average(SimDevice device, String product) async {
    final kept = await AverageCosts.of(
      device.db,
      await SimPurchases.idOf(device, 'products', product),
    );
    return kept.averageE6 == null ? null : kept.averageE6! / 1000000;
  }

  Future<void> voidIt(SimDevice device, String uuid) async =>
      PurchaseRepository(device.db).voidPurchase(
        await SimPurchases.idOf(device, 'purchases', uuid),
        reason: 'twice',
      );

  Future<List<AuditEntry>> waiting(AuditAction action) async => [
        for (final line in await ReviewList(sim.hub.db).items())
          if (line.action == action.db) line,
      ];

  test('two counters receive while nobody can be reached: goods, debt and '
      'average add up everywhere, and the numbers are the devices\' own',
      () async {
    final noon = DateTime.now().subtract(const Duration(hours: 2));
    await SimPurchases.receive(two, ahmad, {tea: 10}, price: 100, at: noon);
    await SimPurchases.receive(
      three,
      ahmad,
      {tea: 30, sugar: 5},
      price: 200,
      paid: 2000,
      at: noon.add(const Duration(minutes: 1)),
    );
    await SupplierRepository(two.db).pay(
      supplierId: await SimPurchases.idOf(two, 'suppliers', ahmad),
      amountMinor: 400,
      currencyCode: 'SYP',
    );
    await laws('both are up');
    for (final device in [sim.hub, two, three]) {
      expect(await SimStock.of(device, tea), 40, reason: device.name);
      expect(await average(device, tea), 175, reason: device.name);
      // 1,000 + 7,000 − 2,000 − 400.
      expect(await owed(device), 5600, reason: device.name);
    }
    final numbers = {
      for (final row in await sim.hub.db.query('purchases'))
        row['purchase_no'],
    };
    expect(numbers, hasLength(2));
  });

  test('the sales a counter makes after a delivery arrived cost the average; '
      'those made before keep what they were saved with', () async {
    await SimPurchases.receive(sim.hub, ahmad, {tea: 10}, price: 100);
    await laws('the first delivery');
    final before = await shop.sell(two, {tea: 1});
    await SimPurchases.receive(sim.hub, ahmad, {tea: 9}, price: 200);
    await laws('the second');
    final after = await shop.sell(two, {tea: 1});
    await laws('sold again');
    Future<Object?> cost(String uuid) async => (await sim.hub.db.rawQuery(
          'SELECT t.cost_unit_minor FROM invoice_items t '
          'JOIN invoices i ON i.id = t.invoice_id WHERE i.uuid = ?',
          [(await SimShop.row(sim.hub, 'invoices', uuid))!['uuid']],
        ))
            .single['cost_unit_minor'];
    expect(await cost(before.uuid), 100);
    // (9 × 100 + 9 × 200) / 18.
    expect(await cost(after.uuid), 150);
  });

  group('correcting a purchase', () {
    test('a counter voids its own freely while the main device has not seen '
        'it; afterwards only with its yes', () async {
      final own = await SimPurchases.receive(two, ahmad, {tea: 4});
      await voidIt(two, own);
      final sent = await SimPurchases.receive(two, ahmad, {tea: 5});
      await laws('one voided, one up');
      await expectLater(voidIt(two, sent), throwsA(isA<HubOnlyException>()));

      expect(await SimPurchases.claim(sim, two, sent), isNull);
      // While it is busy nobody else corrects it — the main device neither.
      expect(await SimPurchases.claim(sim, three, sent), 'held');
      await expectLater(
        voidIt(sim.hub, sent),
        throwsA(isA<HubOnlyException>()),
      );
      await voidIt(two, sent);
      await SimPurchases.end(sim, two, sent);
      await laws('voided');
      expect(await owed(three), 0);
      expect(await SimStock.of(three, tea), 0);
      // Done is done.
      expect(await SimPurchases.claim(sim, three, sent), 'done');
    });

    // Chaos 26208: the phone was lost between two batches.
    test('a void goes up in one piece: what takes the goods and the debt back '
        'rides along, however small the batch', () async {
      final uuid =
          await SimPurchases.receive(sim.hub, ahmad, {tea: 5, sugar: 2});
      await laws('received');
      expect(await SimPurchases.claim(sim, two, uuid), isNull);
      await voidIt(two, uuid);
      final batch = await SyncOutbox(two.db).read(limit: 1);
      final tables = [for (final row in batch.rows) row.table];
      expect(tables, contains('purchases'));
      expect(tables.where((t) => t == 'stock_movements'), hasLength(2));
      expect(tables, contains('supplier_transactions'));
      await SimPurchases.end(sim, two, uuid);
      await laws('voided');
      expect(await SimStock.of(sim.hub, tea), 0);
    });

    test('a claim that is not used is let go', () async {
      final uuid = await SimPurchases.receive(sim.hub, ahmad, {tea: 5});
      await laws('received');
      expect(await SimPurchases.claim(sim, two, uuid), isNull);
      await SimPurchases.end(sim, two, uuid);
      expect(await SimPurchases.claim(sim, three, uuid), isNull);
    });

    test('a counter sends goods back, and then another one: each with the '
        'main device\'s yes, never more than came', () async {
      final uuid =
          await SimPurchases.receive(sim.hub, ahmad, {tea: 5}, price: 100);
      await laws('received');
      for (final (device, pieces) in [(two, 2), (three, 3)]) {
        expect(await SimPurchases.claim(sim, device, uuid), isNull);
        final id = await SimPurchases.idOf(device, 'purchases', uuid);
        final purchases = PurchaseRepository(device.db);
        final line = (await purchases.byId(id))!.items.single.id;
        await purchases.returnGoods(id, {line: pieces * 1000});
        await SimPurchases.end(sim, device, uuid);
        await laws('${device.name} sent $pieces back');
      }
      expect(await owed(sim.hub), 0);
      expect(await SimStock.of(two, tea), 0);
    });
  });

  group('written down twice', () {
    test('the same delivery on two devices: the owner is asked once, and "it '
        'is one" voids the newcomer', () async {
      await SimPurchases.receive(two, ahmad, {tea: 5}, docNo: '77');
      await SimPurchases.receive(three, ahmad, {tea: 5}, docNo: '77');
      await laws('both are up');
      final asked = await waiting(AuditAction.syncSameDelivery);
      expect(asked, hasLength(1));
      expect(asked.single.details['supplier'], 'Ahmad');
      expect(
        await ReviewList(sim.hub.db).restore(asked.single),
        ReviewRestore.done,
      );
      await laws('it was one');
      expect(await SimStock.of(three, tea), 5);
      expect(await owed(three), 5000);
      expect(await waiting(AuditAction.syncSameDelivery), isEmpty);
    });

    test('"it is one", answered after the shop stopped keeping stock: the '
        'debt is right all the same, and the goods when it keeps stock again '
        '(app 2.0.6, chaos 29967)', () async {
      await SimPurchases.receive(two, ahmad, {tea: 5}, docNo: '77');
      await SimPurchases.receive(three, ahmad, {tea: 5}, docNo: '77');
      await laws('both are up');
      final asked = (await waiting(AuditAction.syncSameDelivery)).single;
      await StockRepository(sim.hub.db).switchOff();
      expect(
        await ReviewList(sim.hub.db).restore(asked),
        ReviewRestore.done,
      );
      await laws('it was one');
      expect(await owed(sim.hub), 5000);
      expect(await owed(three), 5000);
      expect(await SimStock.of(sim.hub, tea), 5);
      expect(await waiting(AuditAction.syncSameDelivery), isEmpty);
    });

    test('"they are two" leaves both, and is not asked again', () async {
      await SimPurchases.receive(two, ahmad, {tea: 5}, docNo: '77');
      await SimPurchases.receive(three, ahmad, {tea: 5}, docNo: '77');
      await laws('both are up');
      await ReviewList(sim.hub.db)
          .keep((await waiting(AuditAction.syncSameDelivery)).single);
      await laws('two of them');
      expect(await owed(two), 10000);
      expect(await waiting(AuditAction.syncSameDelivery), isEmpty);
    });

    test('the same supplier on two devices: "it is one" merges the newcomer '
        'into the first — purchases, debt; and it can be taken back',
        () async {
      final first =
          await SimPurchases.supplier(two, 'Said', phone: '0933 111 222');
      final again =
          await SimPurchases.supplier(three, 'Said', phone: '0933111222');
      await SimPurchases.receive(three, again, {tea: 2}, price: 100);
      await laws('both are up');
      final asked = await waiting(AuditAction.syncSameSupplier);
      expect(asked, hasLength(1));
      expect(
        await ReviewList(sim.hub.db).restore(asked.single),
        ReviewRestore.done,
      );
      await laws('it was one');
      final rows = [
        for (final uuid in [first, again])
          (await SimShop.row(two, 'suppliers', uuid))!['is_active'],
      ];
      expect(rows, [1, 0]);
      for (final device in [sim.hub, two, three]) {
        expect(await owed(device, first), 200, reason: device.name);
        expect(await owed(device, again), 0, reason: device.name);
      }
      await SupplierMergeRepository(sim.hub.db)
          .undo(await SimPurchases.idOf(sim.hub, 'suppliers', again));
      await laws('taken back');
      expect(await owed(two, first), 0);
      expect(await owed(two, again), 200);
      expect((await SimShop.row(two, 'suppliers', again))!['is_active'], 1);
    });

    test('LATE: what a counter that was away writes on a merged supplier '
        'goes on to the one that was kept', () async {
      final said = await SimPurchases.supplier(sim.hub, 'Said');
      await laws('two suppliers');
      final id = await SimPurchases.idOf(sim.hub, 'suppliers', said);
      final keep = await SimPurchases.idOf(sim.hub, 'suppliers', ahmad);
      await SupplierMergeRepository(sim.hub.db)
          .merge(keepId: keep, mergeId: id);
      // Counter 2 has not heard of it.
      final late = await SimPurchases.receive(two, said, {tea: 3}, price: 100);
      await SupplierRepository(two.db).pay(
        supplierId: await SimPurchases.idOf(two, 'suppliers', said),
        amountMinor: 100,
        currencyCode: 'SYP',
      );
      await laws('it is back');
      for (final device in [sim.hub, two, three]) {
        expect(await owed(device), 200, reason: device.name);
        expect(await owed(device, said), 0, reason: device.name);
      }
      // Voided on the main device: the debt goes back where it is now.
      await voidIt(sim.hub, late);
      await laws('voided');
      expect(await owed(two), -100);
      expect(await owed(two, said), 0);
      await SupplierMergeRepository(sim.hub.db).undo(id);
      await laws('taken back');
      expect(await owed(two), 0);
      expect(await owed(two, said), -100);
    });

    test('a counter that becomes the main device knows the merges from the '
        'log', () async {
      final said = await SimPurchases.supplier(sim.hub, 'Said');
      await laws('two suppliers');
      final old = sim.hub;
      await SupplierMergeRepository(old.db).merge(
        keepId: await SimPurchases.idOf(old, 'suppliers', ahmad),
        mergeId: await SimPurchases.idOf(old, 'suppliers', said),
      );
      await sim.sync(two);
      await SimPurchases.receive(three, said, {tea: 2}, price: 100);
      await HubChange.promote(two.db, approvedBy: 'Owner');
      sim.hub = two;
      sim.clients.remove(two);
      await HubMoves.follow(sim, three, two, sim.random, (_) {});
      await laws('the new main device');
      expect(await owed(two), 200);
      expect(await owed(two, said), 0);
      final id = await SimPurchases.idOf(two, 'suppliers', said);
      await expectLater(
        SupplierMergeRepository(two.db).undo(id),
        throwsA(isA<SupplierMergeException>()),
      );
      // The old one hands its record over: now it can be taken back.
      expect(await HubMoves.tell(sim, two, old), isTrue);
      await HubChange.retireReplaced(old.db);
      await sim.sync(old);
      await laws('the old one is back');
    });
  });

  test('a removed counter hands in a delivery and a payment: lines on the '
      'review list, the goods and the debt are right', () async {
    await SimPurchases.receive(two, ahmad, {tea: 6}, price: 100);
    await SupplierRepository(two.db).pay(
      supplierId: await SimPurchases.idOf(two, 'suppliers', ahmad),
      amountMinor: 250,
      currencyCode: 'SYP',
    );
    await book.note(two);
    await DeviceRepository(sim.hub.db)
        .revoke((await two.identity()).deviceNo, unsent: 0);
    final result = await sim.sync(two);
    expect(result.refused, SyncRefusal.revoked);
    expect(result.handedIn, isTrue);
    sim.clients.remove(two);
    await laws('handed in');
    await two.close();
    expect(await owed(three), 350);
    expect(await SimStock.of(three, tea), 6);
    final kinds = [
      for (final line in await waiting(AuditAction.syncHandedIn))
        line.details['kind'],
    ];
    expect(kinds, unorderedEquals(['purchase', 'supplier_entry']));
  });

  group('orders (app 2.0.6)', () {
    Future<String> order(SimDevice device, Map<String, int> pieces) async {
      final id = await OrderRepository(device.db).save(
        supplierId: await SimPurchases.idOf(device, 'suppliers', ahmad),
        lines: [
          for (final MapEntry(:key, :value) in pieces.entries)
            OrderLine(
              productId: await SimPurchases.idOf(device, 'products', key),
              name: 'Product',
              qtyThousandths: value * 1000,
            ),
        ],
      );
      return SimPurchases.uuidOf(device.db, 'purchase_orders', id);
    }

    Future<PurchaseOrder> read(SimDevice device, String uuid) async =>
        (await OrderRepository(device.db).order(
          await SimPurchases.idOf(device, 'purchase_orders', uuid),
        ))!;

    /// Receives [pieces] of every line that is open.
    Future<void> comes(SimDevice device, String uuid, int pieces) async {
      final draft = await OrderRepository(device.db).draftToReceive(
        await SimPurchases.idOf(device, 'purchase_orders', uuid),
        currencyCode: 'SYP',
      );
      await PurchaseRepository(device.db).receive(
        draft.copyWith(
          lines: [
            for (final line in draft.lines)
              line.copyWith(
                qtyThousandths: pieces * 1000,
                priceMinor: () => 100,
              ),
          ],
        ),
      );
    }

    test('ordered at one counter, received in parts at two others: what is '
        'still expected is the same everywhere', () async {
      final uuid = await order(two, {tea: 30, sugar: 5});
      await laws('ordered');
      await ChaosOrders.expectOrderLaw(sim.hub, sim.clients);
      // Nobody can be reached: both take a part of it in.
      await comes(three, uuid, 10);
      await comes(sim.hub, uuid, 4);
      await laws('two parts');
      await ChaosOrders.expectOrderLaw(sim.hub, sim.clients);
      for (final device in [sim.hub, two, three]) {
        final there = await read(device, uuid);
        expect(there.state, OrderState.partly, reason: device.name);
        expect(
          {for (final item in there.items) item.openThousandths},
          {16000, 0},
          reason: device.name,
        );
      }
      expect(await owed(two), 2 * 10 * 100 + 2 * 4 * 100);
    });

    test('cancelled at two devices while apart: the first word stands, and '
        'nobody is asked anything', () async {
      final uuid = await order(two, {tea: 30});
      await laws('ordered');
      for (final (device, reason) in [(two, 'late'), (sim.hub, 'dear')]) {
        expect(
          await OrderRepository(device.db).cancel(
            await SimPurchases.idOf(device, 'purchase_orders', uuid),
            reason: reason,
          ),
          isTrue,
        );
      }
      await laws('cancelled');
      for (final device in [sim.hub, two, three]) {
        final there = await read(device, uuid);
        expect(there.state, OrderState.cancelled, reason: device.name);
        expect(there.cancelReason, 'dear', reason: device.name);
        expect(await OrderRepository(device.db).orderedOpen(), isEmpty);
      }
      expect(await waiting(AuditAction.syncConflict), isEmpty);
    });

    test('received at one counter while another cancels: what came stands, '
        'the rest is cancelled', () async {
      final uuid = await order(sim.hub, {tea: 30});
      await laws('ordered');
      await comes(two, uuid, 12);
      await OrderRepository(three.db).cancel(
        await SimPurchases.idOf(three, 'purchase_orders', uuid),
      );
      await laws('both');
      await ChaosOrders.expectOrderLaw(sim.hub, sim.clients);
      expect((await read(two, uuid)).state, OrderState.restCancelled);
      expect(await SimStock.of(three, tea), 12);
    });

    test('a removed counter hands in what it ordered: a line on the review '
        'list', () async {
      final uuid = await order(two, {tea: 6});
      await book.note(two);
      await DeviceRepository(sim.hub.db)
          .revoke((await two.identity()).deviceNo, unsent: 0);
      expect((await sim.sync(two)).handedIn, isTrue);
      sim.clients.remove(two);
      await laws('handed in');
      await two.close();
      expect((await read(three, uuid)).items.single.openThousandths, 6000);
      final lines = await waiting(AuditAction.syncHandedIn);
      expect([for (final line in lines) line.details['kind']], ['order']);
    });

    test('a product merged into another takes the open lines along, also of '
        'an order made for it meanwhile — on every device', () async {
      final twin = await shop.product(sim.hub, 'sugar');
      await laws('two of one product');
      final uuid = await order(two, {twin: 6, tea: 2});
      final done = await order(three, {twin: 3});
      await laws('ordered');
      await comes(three, done, 3);
      await laws('one has come');
      // Ordered while the main device merges and cannot be reached.
      final late = await order(three, {twin: 4});
      await ProductMergeRepository(sim.hub.db).merge(
        keepId: await SimPurchases.idOf(sim.hub, 'products', sugar),
        mergeIds: [await SimPurchases.idOf(sim.hub, 'products', twin)],
      );
      await laws('merged');
      for (final device in [sim.hub, two, three]) {
        Future<List<String>> products(String order) async => [
              for (final item in (await read(device, order)).items)
                await SimPurchases.uuidOf(
                    device.db, 'products', item.productId!),
            ];
        expect(await products(uuid), [sugar, tea], reason: device.name);
        // What came stays with what it came for.
        expect(await products(done), [twin], reason: device.name);
        final open = await OrderRepository(device.db).orderedOpen();
        expect(
          open[await SimPurchases.idOf(device, 'products', sugar)],
          10000,
          reason: '${device.name}: ${await products(late)}',
        );
        expect(
          open[await SimPurchases.idOf(device, 'products', twin)],
          isNull,
          reason: device.name,
        );
      }
    });

    test('a supplier merged into another takes its orders along', () async {
      final uuid = await order(two, {tea: 6});
      await laws('ordered');
      final kept = await SimPurchases.supplier(sim.hub, 'Ahmad & Sons');
      await SupplierMergeRepository(sim.hub.db).merge(
        keepId: await SimPurchases.idOf(sim.hub, 'suppliers', kept),
        mergeId: await SimPurchases.idOf(sim.hub, 'suppliers', ahmad),
      );
      await laws('merged');
      for (final device in [sim.hub, two, three]) {
        expect(
          (await read(device, uuid)).supplierId,
          await SimPurchases.idOf(device, 'suppliers', kept),
          reason: device.name,
        );
      }
    });
  });

  test('a counter becomes the main device while the old one receives goods: '
      'nothing moves or is owed twice when it is back', () async {
    final old = sim.hub;
    final uuid =
        await SimPurchases.receive(old, ahmad, {tea: 10}, price: 100);
    await laws('received');
    await HubChange.promote(two.db, approvedBy: 'Owner');
    sim.hub = two;
    sim.clients.remove(two);
    await HubMoves.follow(sim, three, two, sim.random, (_) {});
    // Apart, both void it; and the old one receives another.
    await voidIt(two, uuid);
    await voidIt(old, uuid);
    await SimPurchases.receive(old, ahmad, {tea: 3}, price: 100);
    await book.note(old);
    expect(await HubMoves.tell(sim, two, old), isTrue);
    await HubChange.retireReplaced(old.db);
    expect((await sim.sync(old)).handedIn, isTrue);
    await laws('the old one is back');
    expect(await SimStock.of(three, tea), 3);
    expect(await owed(three), 300);
  });

  group('NOT EVERYTHING OF A PURCHASE HAS ARRIVED (chaos 27055, app 2.0.3): '
      'it is neither voided nor corrected until it has', () {
    /// Two lines, a part paid, the transport paid to somebody else: every
    /// kind of row a purchase has.
    Future<String> receiveMuch(SimDevice device) async {
      final id = await PurchaseRepository(device.db).receive(
        PurchaseDraft(
          supplierId: await SimPurchases.idOf(device, 'suppliers', ahmad),
          currencyCode: 'SYP',
          lines: [
            for (final (product, qty) in [(tea, 10), (sugar, 4)])
              PurchaseLine(
                productId: await SimPurchases.idOf(device, 'products', product),
                name: 'Product',
                qtyThousandths: qty * 1000,
                priceMinor: 100,
              ),
          ],
          transportMinor: 70,
          transportElsewhere: true,
          payment: const PurchasePayment(amountMinor: 500),
        ),
      );
      return SimPurchases.uuidOf(device.db, 'purchases', id);
    }

    Future<int> count(SimDevice device, String sql) async =>
        (await device.db.rawQuery(sql)).first.values.first! as int;

    /// The next row of the main device's log, alone, on [device]; false =
    /// there is none.
    Future<bool> oneRow(SimDevice device) async {
      final batch = await SyncReader(sim.hub.db).read(
        after: await SyncStore(device.db).readInt(SyncStore.cursor),
        limit: 1,
        forDevice: (await device.identity()).deviceNo,
      );
      if (batch.rows.isEmpty) return false;
      expect((await SyncApplier(device.db).apply(batch)).accepted, isTrue);
      return true;
    }

    Matcher waitsFor(String device) => throwsA(
          isA<PurchaseException>()
              .having((e) => e.why, 'why', PurchaseBlocker.waiting)
              .having((e) => e.name, 'name', device),
        );

    test('while its rows arrive one by one: waiting to the last of them, and '
        'the device it comes from is named', () async {
      final uuid = await receiveMuch(sim.hub);
      expect(
        await PurchaseRepository(sim.hub.db).waitingFor(
            await SimPurchases.idOf(sim.hub, 'purchases', uuid)),
        isNull,
        reason: 'the device that made it has all of it',
      );
      final name = (await two.db.query('devices',
              columns: ['name'], where: 'device_no = 0'))
          .single['name'];
      Future<bool> whole() async =>
          await count(two, 'SELECT COUNT(*) FROM purchase_items') == 2 &&
          await count(two, 'SELECT COUNT(*) FROM supplier_transactions') == 4;
      var steps = 0;
      while (await oneRow(two)) {
        if (await count(two, 'SELECT COUNT(*) FROM purchases') == 0) continue;
        final id = await SimPurchases.idOf(two, 'purchases', uuid);
        expect(
          await PurchaseRepository(two.db).waitingFor(id),
          await whole() ? isNull : name,
        );
        steps++;
      }
      expect(steps, greaterThan(6));
      expect(await whole(), isTrue);
      await laws('everything is here');
    });

    for (final (what, stop) in [
      ('only the paper', 'SELECT COUNT(*) >= 1 FROM purchases'),
      ('the paper and one line', 'SELECT COUNT(*) >= 1 FROM purchase_items'),
      ('all but the payments',
          "SELECT COUNT(*) >= 1 FROM supplier_transactions"),
    ]) {
      test('$what had arrived when the counter became the main device: '
          'refused with the name of the old one, for a counter that asks too '
          '— and allowed once the old one has handed in', () async {
        final old = sim.hub;
        final uuid = await receiveMuch(old);
        final name = (await two.db.query('devices',
                columns: ['name'], where: 'device_no = 0'))
            .single['name']! as String;
        while (await count(two, stop) == 0) {
          expect(await oneRow(two), isTrue);
        }
        await HubChange.promote(two.db, approvedBy: 'Owner');
        sim.hub = two;
        sim.clients.remove(two);
        await HubMoves.follow(sim, three, two, sim.random, (_) {});
        await sim.sync(three);

        final id = await SimPurchases.idOf(two, 'purchases', uuid);
        final purchases = PurchaseRepository(two.db);
        expect(await purchases.waitingFor(id), name);
        await expectLater(voidIt(two, uuid), waitsFor(name));
        final partial = (await purchases.byId(id))!;
        final before = await count(two, 'SELECT COUNT(*) FROM purchases');
        await expectLater(
          purchases.receive(
            PurchaseDraft(
              supplierId: await SimPurchases.idOf(two, 'suppliers', ahmad),
              currencyCode: 'SYP',
              correctsId: partial.id,
              lines: [
                PurchaseLine(
                  productId: await SimPurchases.idOf(two, 'products', tea),
                  name: 'Product',
                  qtyThousandths: 1000,
                  priceMinor: 100,
                ),
              ],
            ),
            correctionReason: 'one',
          ),
          waitsFor(name),
        );
        // Nothing was written.
        expect(await count(two, 'SELECT COUNT(*) FROM purchases'), before);
        expect((await purchases.byId(id))!.isVoided, isFalse);
        // A counter that asks is told with the yes.
        String? told;
        expect(
          await SimPurchases.claim(sim, three, uuid,
              waiting: (from) => told = from),
          isNull,
        );
        expect(told, name);
        await expectLater(voidIt(three, uuid), waitsFor(name));
        await SimPurchases.end(sim, three, uuid);

        // THE OLD MAIN DEVICE IS BACK: the rest arrives, and it can be done.
        expect(await HubMoves.tell(sim, two, old), isTrue);
        await HubChange.retireReplaced(old.db);
        expect((await sim.sync(old)).handedIn, isTrue);
        expect(await purchases.waitingFor(id), isNull);
        await laws('the rest is here');
        expect(await SimStock.of(two, tea), 10);
        expect(await owed(two), 900);
        await voidIt(two, uuid);
        await laws('voided');
        expect(await SimStock.of(three, tea), 0);
        expect(await owed(three), 0);
      });
    }

    for (final (what, stop, returned) in [
      ('only the paper', 'SELECT COUNT(*) >= 1 FROM purchases', false),
      ('the paper and one line', 'SELECT COUNT(*) >= 1 FROM purchase_items',
          false),
      ('all but the payments',
          "SELECT COUNT(*) >= 1 FROM supplier_transactions", false),
      ('all but the payments — and the old one sent goods back meanwhile —',
          "SELECT COUNT(*) >= 1 FROM supplier_transactions", true),
    ]) {
      test('VOID ANYWAY (app 2.0.4): $what had arrived, and the old main '
          'device does not come back. The new one voids it, with the name of '
          'the other in the log — and when the old one comes after all, what '
          'it still brings is taken back', () async {
        final old = sim.hub;
        final uuid = await receiveMuch(old);
        final name = (await two.db.query('devices',
                columns: ['name'], where: 'device_no = 0'))
            .single['name']! as String;
        while (await count(two, stop) == 0) {
          expect(await oneRow(two), isTrue);
        }
        await HubChange.promote(two.db, approvedBy: 'Owner');
        sim.hub = two;
        sim.clients.remove(two);
        await HubMoves.follow(sim, three, two, sim.random, (_) {});
        await sim.sync(three);
        if (returned) {
          final there = PurchaseRepository(old.db);
          final id = await SimPurchases.idOf(old, 'purchases', uuid);
          await there.returnGoods(
            id,
            {(await there.byId(id))!.items.first.id: 3000},
            cashMinor: 100,
            toDrawer: true,
          );
        }

        final id = await SimPurchases.idOf(two, 'purchases', uuid);
        final purchases = PurchaseRepository(two.db);
        // Not on a counter, and never where nothing is missing.
        final there = await SimPurchases.idOf(three, 'purchases', uuid);
        expect(await PurchaseRepository(three.db).voidableAnyway(there), isNull);
        await expectLater(
          PurchaseRepository(three.db)
              .voidPurchaseAnyway(there, reason: 'lost'),
          throwsA(isA<HubOnlyException>()),
        );
        expect(await purchases.voidableAnyway(id), name);
        // A counter that is at it stands in the way, as always.
        expect(
          await SimPurchases.claim(sim, three, uuid, waiting: (_) {}),
          isNull,
        );
        await expectLater(
          purchases.voidPurchaseAnyway(id, reason: 'lost'),
          throwsA(isA<HubOnlyException>()),
        );
        expect((await purchases.byId(id))!.isVoided, isFalse);
        await SimPurchases.end(sim, three, uuid);

        await purchases.voidPurchaseAnyway(id, reason: 'the phone is lost');
        expect((await purchases.byId(id))!.isVoided, isTrue);
        final said = (await AuditRepository(two.db).list())
            .where((line) => line.action == AuditAction.purchaseVoidAnyway.db)
            .single;
        expect(said.details['device_name'], name);
        expect(said.details['reason'], 'the phone is lost');
        await sim.sync(three);
        for (final device in [two, three]) {
          expect(await SimStock.of(device, tea), 0, reason: device.name);
          expect(await owed(device), 0, reason: device.name);
        }

        expect(await HubMoves.tell(sim, two, old), isTrue);
        await HubChange.retireReplaced(old.db);
        expect((await sim.sync(old)).handedIn, isTrue);
        await laws('the old one came back');
        expect(
          await count(two, 'SELECT COUNT(*) FROM purchase_items'),
          2,
          reason: 'its rows are kept',
        );
        for (final device in [two, three]) {
          expect(await SimStock.of(device, tea), 0, reason: device.name);
          expect(await SimStock.of(device, sugar), 0, reason: device.name);
          expect(await owed(device), 0, reason: device.name);
        }
      });
    }

    for (final (what, stop, returned) in [
      ('only the paper', 'SELECT COUNT(*) >= 1 FROM purchases', false),
      ('the paper and one line', 'SELECT COUNT(*) >= 1 FROM purchase_items',
          false),
      ('all but the payments',
          "SELECT COUNT(*) >= 1 FROM supplier_transactions", false),
      ('all but the payments — and the old one sent goods back meanwhile —',
          "SELECT COUNT(*) >= 1 FROM supplier_transactions", true),
    ]) {
      test('CORRECT ANYWAY (app 2.0.5): $what had arrived. The corrected '
          'purchase stands alone, with its own payment — also when the old '
          'main device comes after all', () async {
        final old = sim.hub;
        final uuid = await receiveMuch(old);
        while (await count(two, stop) == 0) {
          expect(await oneRow(two), isTrue);
        }
        await HubChange.promote(two.db, approvedBy: 'Owner');
        sim.hub = two;
        sim.clients.remove(two);
        await HubMoves.follow(sim, three, two, sim.random, (_) {});
        await sim.sync(three);
        if (returned) {
          final there = PurchaseRepository(old.db);
          final id = await SimPurchases.idOf(old, 'purchases', uuid);
          await there.returnGoods(
            id,
            {(await there.byId(id))!.items.first.id: 3000},
            cashMinor: 100,
            toDrawer: true,
          );
        }

        final id = await SimPurchases.idOf(two, 'purchases', uuid);
        final purchases = PurchaseRepository(two.db);
        final before = (await purchases.byId(id))!;
        final name = await purchases.voidableAnyway(id);
        // What did not arrive of the payment is on the paper.
        final begun = await purchases.draftToCorrect(before, incomplete: true);
        expect(before.paidMinor, greaterThan(0));
        expect(begun.payment!.amountMinor, before.paidMinor);
        expect(begun.payment!.fromDrawer, isFalse);
        final draft = begun.copyWith(lines: [
          PurchaseLine(
            productId: await SimPurchases.idOf(two, 'products', tea),
            name: 'Tea',
            qtyThousandths: 7000,
            priceMinor: 1000,
          ),
        ]);
        await expectLater(
          purchases.receive(draft, correctionReason: 'lost'),
          throwsA(isA<PurchaseException>()),
        );
        await expectLater(
          PurchaseRepository(three.db).receive(
            draft,
            correctionReason: 'lost',
            anyway: true,
          ),
          throwsA(isA<HubOnlyException>()),
        );
        final fixed = await purchases.receive(
          draft,
          correctionReason: 'the phone is lost',
          anyway: true,
          approvedBy: 'Owner',
        );
        expect((await purchases.byId(id))!.isVoided, isTrue);
        expect(await purchases.correctedBy(id), fixed);
        expect(await purchases.waitingFor(fixed), isNull);
        final said = (await AuditRepository(two.db).list())
            .where(
              (line) => line.action == AuditAction.purchaseCorrectAnyway.db,
            )
            .single;
        expect(said.details['device_name'], name);
        expect(said.details['reason'], 'the phone is lost');
        expect(said.details['approved_by'], 'Owner');
        final owes = 7000 - before.paidMinor;
        await sim.sync(three);
        for (final device in [two, three]) {
          expect(await SimStock.of(device, tea), 7, reason: device.name);
          expect(await owed(device), owes, reason: device.name);
        }

        expect(await HubMoves.tell(sim, two, old), isTrue);
        await HubChange.retireReplaced(old.db);
        expect((await sim.sync(old)).handedIn, isTrue);
        await laws('the old one came back');
        for (final device in [two, three]) {
          expect(await SimStock.of(device, tea), 7, reason: device.name);
          expect(await SimStock.of(device, sugar), 0, reason: device.name);
          expect(await owed(device), owes, reason: device.name);
        }
      });
    }

    test('one that is all here never waits: a product counted only since, a '
        'payment taken back by itself, a corrected one whose payment stood, '
        'one without prices', () async {
      final hub = sim.hub.db;
      final plain = await shop.product(sim.hub, 'Not counted');
      final plainId = await SimPurchases.idOf(sim.hub, 'products', plain);
      Future<void> counted(int? value) => hub.update(
            'products',
            {'track_stock': value},
            where: 'id = ?',
            whereArgs: [plainId],
          );
      await counted(0);
      await laws('a product that is not counted');
      final loose = await SimPurchases.receive(two, ahmad, {plain: 3});
      final paid =
          await SimPurchases.receive(two, ahmad, {tea: 2}, paid: 2000);
      final free = await SimPurchases.receive(two, ahmad, {tea: 1}, price: null);
      final first =
          await SimPurchases.receive(two, ahmad, {sugar: 5}, paid: 1000);
      final purchases = PurchaseRepository(two.db);
      final wrong =
          (await purchases.byId(await SimPurchases.idOf(two, 'purchases', first)))!;
      final draft = await purchases.draftToCorrect(wrong);
      final fixed = await SimPurchases.uuidOf(
        two.db,
        'purchases',
        await purchases.receive(draft, correctionReason: 'the note'),
      );
      expect(
        await count(two, 'SELECT COUNT(*) FROM supplier_transactions t '
            "WHERE t.type = 'PAYMENT' AND t.purchase_id = "
            '(SELECT MAX(id) FROM purchases)'),
        0,
        reason: 'the payment stood where it was',
      );
      await laws('sent');
      await counted(1);
      final payment = (await hub.query('supplier_transactions',
              columns: ['id'],
              where: "type = 'PAYMENT' AND purchase_id = ?",
              whereArgs: [await SimPurchases.idOf(sim.hub, 'purchases', paid)]))
          .single['id']! as int;
      await SupplierRepository(hub).reverse(payment, reason: 'not paid');
      await sim.sync(two);
      for (final device in [sim.hub, three]) {
        await sim.sync(three);
        for (final uuid in [loose, paid, free, fixed]) {
          expect(
            await PurchaseRepository(device.db).waitingFor(
                await SimPurchases.idOf(device, 'purchases', uuid)),
            isNull,
            reason: device.name,
          );
        }
      }
      for (final uuid in [loose, paid, free, fixed]) {
        await voidIt(sim.hub, uuid);
      }
      // (The law asks for the goods of every product that is counted now.)
      await counted(0);
      await laws('all of them voided');
      expect(await owed(sim.hub), 0);
    });
  });

  test('"correct the cost" on a counter counts everywhere', () async {
    await SimPurchases.receive(sim.hub, ahmad, {tea: 10}, price: 100);
    await laws('received');
    await two.db.transaction((txn) async => StockLedger.setCost(
          txn,
          productId: await _idIn(txn, tea),
          costE6: 130 * 1000000,
          currencyCode: 'SYP',
        ));
    await laws('corrected');
    expect(await average(sim.hub, tea), 130);
    expect(await average(three, tea), 130);
  });

  test('purchases switched off on the main device: no device keeps an '
      'average, and the next sale costs what the last one did', () async {
    await SimPurchases.receive(sim.hub, ahmad, {tea: 10}, price: 100);
    await laws('received');
    await PurchaseSwitch(sim.hub.db).off();
    await laws('off');
    expect(await average(two, tea), isNull);
    final row = (await SimShop.row(two, 'products', tea))!;
    expect((row['cost_minor'], row['cost_currency_code']), (100, 'SYP'));
    await expectLater(
      SimPurchases.receive(two, ahmad, {tea: 1}),
      throwsStateError,
    );
  });

  test('only the main device switches purchases', () async {
    await expectLater(
      PurchaseSwitch(two.db).off(),
      throwsA(isA<HubOnlyException>()),
    );
  });

  test('the same group made on two devices is one group, with the products '
      'of both', () async {
    final there = await ProductGroupRepository(two.db).create('Drinks');
    await ProductGroupRepository(two.db)
        .assign([await SimPurchases.idOf(two, 'products', tea)], there);
    final here = await ProductGroupRepository(three.db).create('drinks');
    await ProductGroupRepository(three.db)
        .assign([await SimPurchases.idOf(three, 'products', sugar)], here);
    await laws('both are up');
    for (final device in [sim.hub, two, three]) {
      final ProductGroup group =
          (await ProductGroupRepository(device.db).list()).single;
      expect(group.products, 2, reason: device.name);
    }
  });
}

Future<int> _idIn(DatabaseExecutor txn, String uuid) async =>
    (await txn.rawQuery(
      'SELECT id FROM products WHERE lower(hex(uuid)) = ?',
      [uuid.replaceAll('-', '').toLowerCase()],
    ))
        .single['id']! as int;
