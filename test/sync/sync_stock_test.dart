import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/location_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/stock_ledger.dart';
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/transfer_repository.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/hub_change.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/data/sync/sync_outbox.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_reader.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/stock.dart';
import 'package:souqi/domain/models/transfer.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'ops_14d.dart';
import 'place_sim.dart';
import 'simulator.dart';
import 'stock_sim.dart';

/// STOCK ON SEVERAL DEVICES (app 2.0.0, docs/inventory-design.md §5, §6.2).
///
/// First of all the question everything else stands on (§5.3): THE CALCULATED
/// IDS. Two devices that write the movement of one sold line write the same
/// row — whoever was first, whatever was sent twice, whatever was cut — and
/// the stock is right everywhere.
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;
  late SimShop shop;
  late SimDevice two;
  late SimDevice three;
  late String tea;
  late String sugar;

  setUp(() async {
    sim = await Sim.open();
    shop = SimShop(sim);
    tea = await shop.product(sim.hub, 'Tea');
    sugar = await shop.product(sim.hub, 'Sugar');
    two = await sim.join('Counter 2');
    three = await sim.join('Counter 3');
  });
  tearDown(() => sim.close());

  Future<void> settleDown([List<SimDevice>? devices]) async {
    for (var pass = 0; pass < 3; pass++) {
      for (final device in devices ?? sim.clients) {
        final result = await sim.sync(device);
        expect(result.refused, isNull, reason: device.name);
        expect(result.stuck, isEmpty, reason: device.name);
      }
    }
  }

  Future<void> laws(String when) async {
    await settleDown();
    await SimStock.expectSameShop(sim.hub, sim.clients, when: when);
    await SimStock.expectGoodsLaw(sim.hub, sim.clients, when: when);
  }

  Future<List<Map<String, Object?>>> movements(
    SimDevice device, [
    String type = 'SALE',
  ]) => device.db.query(
    'stock_movements',
    where: 'type = ?',
    whereArgs: [type],
    orderBy: 'id',
  );

  Future<List<AuditEntry>> waiting(AuditAction action) async => [
    for (final line in await ReviewList(sim.hub.db).items())
      if (line.action == action.db) line,
  ];

  group('the calculated ids', () {
    test(
      'a counter that had not heard of the switch sells: the main device '
      'writes the movements, under the ids the counter would have used',
      () async {
        await SimStock.switchOn(sim.hub);
        final sale = await shop.sell(two, {tea: 3, sugar: 2});
        expect(
          await movements(two),
          isEmpty,
          reason: 'it does not know that the shop keeps stock',
        );
        await laws('the sale is up');
        for (final device in [sim.hub, two, three]) {
          expect(await SimStock.of(device, tea), -3, reason: device.name);
          expect(await SimStock.of(device, sugar), -2, reason: device.name);
          final lines = await device.db.query(
            'invoice_items',
            where:
                'invoice_id = '
                '(SELECT id FROM invoices WHERE invoice_no = ?)',
            whereArgs: [sale.invoiceNo],
          );
          expect(
            {
              for (final row in await movements(device))
                SyncSchema.uuidText(row['uuid']),
            },
            {
              for (final line in lines)
                SyncSchema.uuidText(StockIds.of(line['uuid'], StockIds.sale)),
            },
            reason: device.name,
          );
        }
        // The invoice says where its goods left from now, on every device.
        final row = await SimShop.row(two, 'invoices', sale.uuid);
        expect(row!['location_id'], isNotNull);
      },
    );

    test('THE MAIN DEVICE AND THE COUNTER BOTH WRITE THEM: one row each, and '
        'a second writing changes nothing on either', () async {
      await SimStock.switchOn(sim.hub);
      // The sale is up before the counter hears of the switch: the main
      // device writes the movements, its answer is lost…
      final sale = await shop.sell(two, {tea: 3});
      await sim.sync(
        two,
        cutHubBefore: (m) => m.type == SyncMessageType.pushAck,
      );
      expect(await movements(sim.hub), hasLength(1));
      expect(await movements(two), isEmpty);
      // …and the counter, which learns of the switch some other way, writes
      // the same movements itself.
      final since = (await StockLedger.switchedOnAt(sim.hub.db))!;
      final place = (await sim.hub.db.query('stock_locations')).single;
      await SyncRepository(two.db).paused(() async {
        await two.db.insert('stock_locations', {...place, 'id': 1});
        for (final (key, value) in [
          ('inventory_enabled', '1'),
          ('inventory_since', '$since'),
        ]) {
          await two.db.insert('settings', {
            'key': key,
            'value': value,
            'updated_at': since,
          });
        }
      });
      await two.db.transaction((txn) async {
        final ledger = (await StockLedger.open(txn))!;
        final moved = await ledger.sold(
          (await txn.query(
                'invoices',
                where: 'uuid = ?',
                whereArgs: [SyncSchema.uuidFromText(sale.uuid)],
              )).single['id']!
              as int,
          locationId: 1,
        );
        expect(moved, hasLength(1));
      });
      expect(
        SyncSchema.uuidText((await movements(two)).single['uuid']),
        SyncSchema.uuidText((await movements(sim.hub)).single['uuid']),
      );
      expect(await SimStock.of(two, tea), -3);
      await settleDown();
      for (final device in [sim.hub, two, three]) {
        expect(await movements(device), hasLength(1), reason: device.name);
        expect(await SimStock.of(device, tea), -3, reason: device.name);
      }
      await SimStock.expectGoodsLaw(sim.hub, sim.clients, when: 'both wrote');
    });

    test('the same batch twice, an answer lost, an app killed: the goods '
        'moved once', () async {
      await SimStock.switchOn(sim.hub);
      await settleDown();
      await shop.sell(two, {tea: 3});
      final batch = await sim.nextBatch(two);
      await sim.deliver(two, batch);
      await sim.deliver(two, batch);
      await two.restart();
      await sim.hub.restart();
      await sim.sync(
        two,
        cutHubBefore: (m) => m.type == SyncMessageType.pushAck,
      );
      await laws('twice');
      expect(await SimStock.of(sim.hub, tea), -3);
      expect(await movements(sim.hub), hasLength(1));
    });

    test(
      'a sale and its movements travel in one batch, whatever its size',
      () async {
        await SimStock.switchOn(sim.hub);
        await settleDown();
        two.pushLimit = 1;
        await shop.sell(two, {tea: 3, sugar: 1});
        final batch = await sim.nextBatch(two);
        final tables = [for (final row in batch.rows) row.table];
        expect(tables, contains('invoices'));
        expect(tables.where((t) => t == 'stock_movements'), hasLength(2));
        expect(tables.where((t) => t == 'invoice_items'), hasLength(2));
      },
    );

    test('A SALE VOIDED ON TWO DEVICES THAT COULD NOT SEE EACH OTHER: its '
        'goods come back once', () async {
      await SimStock.switchOn(sim.hub);
      await settleDown();
      final sale = await shop.sell(two, {tea: 3});
      await settleDown();
      for (final device in [sim.hub, two]) {
        await device.db.transaction((txn) async {
          final row = (await txn.query(
            'invoices',
            where: 'uuid = ?',
            whereArgs: [SyncSchema.uuidFromText(sale.uuid)],
          )).single;
          await txn.update(
            'invoices',
            {'voided_at': 9000000000000},
            where: 'id = ?',
            whereArgs: [row['id']],
          );
          await (await StockLedger.open(txn))!.voided(row['id']! as int);
        });
      }
      await laws('voided twice');
      expect(await movements(sim.hub, 'SALE_VOID'), hasLength(1));
      expect(await SimStock.of(three, tea), 0);
    });

    test('voided and returned through the app\'s own buttons, on other '
        'devices than the one that sold', () async {
      await SimStock.switchOn(sim.hub);
      await settleDown();
      final gone = await shop.sell(two, {tea: 3});
      final part = await shop.sell(two, {sugar: 5});
      await settleDown();
      await shop.voidSale(three, gone.uuid);
      await shop.returnOf(sim.hub, part.uuid, {0: 2});
      await laws('corrected');
      for (final device in [sim.hub, two, three]) {
        expect(await SimStock.of(device, tea), 0, reason: device.name);
        expect(await SimStock.of(device, sugar), -3, reason: device.name);
      }
    });

    test('a counter that had not heard of the switch voids and takes back: '
        'the main device writes those movements too', () async {
      final before = await shop.sell(two, {tea: 1});
      await settleDown();
      await SimStock.switchOn(sim.hub);
      // Sold and voided, sold and half returned — all before it hears.
      final voided = await shop.sell(two, {tea: 3});
      await shop.voidSale(two, voided.uuid);
      final part = await shop.sell(two, {sugar: 5});
      await shop.returnOf(two, part.uuid, {0: 2});
      expect(await two.db.query('stock_movements'), isEmpty);
      await laws('it had not heard');
      expect(await SimStock.of(two, tea), 0);
      expect(await SimStock.of(two, sugar), -3);
      // What was sold before the shop kept stock is nobody's movement — and
      // neither is its void.
      await shop.voidSale(sim.hub, before.uuid);
      await laws('an old sale voided');
      expect(await SimStock.of(two, tea), 0);
    });

    test('INVENTORY OFF: not one movement, on any device', () async {
      final sale = await shop.sell(two, {tea: 3});
      await settleDown();
      await shop.voidSale(sim.hub, sale.uuid);
      await laws('off');
      for (final device in [sim.hub, two, three]) {
        expect(await device.db.query('stock_movements'), isEmpty);
        expect(await device.db.query('stock_levels'), isEmpty);
        expect(await device.db.query('stock_locations'), isEmpty);
      }
      expect(
        (await SimShop.row(sim.hub, 'invoices', sale.uuid))!['location_id'],
        isNull,
      );
    });
  });

  group('counting (§6.2)', () {
    test('THE EXAMPLE OF THE DESIGN: a counter sells offline before and '
        'after the shelf is counted — 35 everywhere, with one correction, '
        'and it is the main device\'s', () async {
      await SimStock.switchOn(sim.hub);
      await SimStock.count(sim.hub, tea, 40);
      await settleDown();
      await shop.sell(two, {tea: 3});
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await SimStock.count(sim.hub, tea, 37);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await shop.sell(two, {tea: 2});
      expect(await SimStock.of(two, tea), 35);
      await laws('the sales are in');
      for (final device in [sim.hub, two, three]) {
        expect(await SimStock.of(device, tea), 35, reason: device.name);
      }
      final fix = (await movements(three, 'COUNT_FIX')).single;
      expect(fix['qty_thousandths'], 3000);
      expect(fix['device_id'], '0');
    });

    test(
      'a late sale of a THIRD device, a late void: still what was counted',
      () async {
        await SimStock.switchOn(sim.hub);
        await settleDown();
        final early = await shop.sell(two, {tea: 4});
        await shop.sell(three, {tea: 1});
        await Future<void>.delayed(const Duration(milliseconds: 5));
        await SimStock.count(three, tea, 10);
        await laws('counted on a counter');
        expect(await SimStock.of(two, tea), 10);
        await shop.voidSale(two, early.uuid);
        await laws('an early sale voided');
        expect(await SimStock.of(two, tea), 10);
      },
    );

    test('two people count the same product: the later count wins', () async {
      await SimStock.switchOn(sim.hub);
      await settleDown();
      await SimStock.count(two, tea, 24);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await SimStock.count(three, tea, 22);
      // The later one arrives first.
      await settleDown([three]);
      await laws('both counts');
      for (final device in [sim.hub, two, three]) {
        expect(await SimStock.of(device, tea), 22, reason: device.name);
      }
    });

    test('a write-off on a counter, cancelled on the main device', () async {
      await SimStock.switchOn(sim.hub);
      await SimStock.count(sim.hub, tea, 10);
      await settleDown();
      final repository = StockRepository(two.db);
      final product = (await SimShop.row(two, 'products', tea))!['id']! as int;
      await repository.writeOff(
        productId: product,
        locationId: await SimStock.shop(two),
        qtyThousandths: 4000,
        reason: WriteOffReason.damaged,
      );
      await laws('written off');
      expect(await SimStock.of(three, tea), 6);
      final here = (await movements(sim.hub, 'WRITE_OFF')).single;
      expect(
        await StockRepository(sim.hub.db).cancelWriteOff(here['id']! as int),
        isTrue,
      );
      await laws('cancelled');
      expect(await SimStock.of(three, tea), 10);
    });
  });

  group('what the owner is told', () {
    test('more sold than there was, where the shop forbids it: both sales '
        'stand, one line on the review list', () async {
      await SimStock.switchOn(sim.hub);
      final place = await SimStock.shop(sim.hub);
      await StockRepository(sim.hub.db).setBelowZero(place, BelowZero.forbid);
      await SimStock.count(sim.hub, tea, 1);
      await settleDown();
      await shop.sell(two, {tea: 1});
      await shop.sell(three, {tea: 1});
      await laws('the last piece twice');
      expect(await SimStock.of(sim.hub, tea), -1);
      final line = (await waiting(AuditAction.syncOversold)).single;
      expect(line.details['qty'], 1000);
      expect(line.productName, 'Tea');
      // Asked once until it is answered.
      await shop.sell(three, {tea: 1});
      await laws('a third one');
      expect(await waiting(AuditAction.syncOversold), hasLength(1));
      await ReviewList(sim.hub.db).keep(line);
      expect(await waiting(AuditAction.syncOversold), isEmpty);
    });

    test(
      'a product nobody counted is never "oversold"; with "warn" neither',
      () async {
        await SimStock.switchOn(sim.hub);
        await settleDown();
        await SimStock.count(sim.hub, tea, 1);
        await shop.sell(two, {tea: 3, sugar: 9});
        await laws('warned');
        expect(await waiting(AuditAction.syncOversold), isEmpty);
        await StockRepository(sim.hub.db)
            .setBelowZero(await SimStock.shop(sim.hub), BelowZero.forbid);
        await settleDown();
        await shop.sell(two, {sugar: 1});
        await laws('not counted');
        expect(await waiting(AuditAction.syncOversold), isEmpty);
      },
    );

    test(
      'the unit of a product changed while a counter used the old one: '
      '"count it again" — unless it was counted in the new one since',
      () async {
        Future<int> unit(String name) => sim.hub.db.insert('units', {
          'name_ar': name,
          'name_en': name,
          'is_preset': 0,
          'is_active': 1,
          'sort_order': 9,
        });
        final piece = await unit('piece');
        final kilo = await unit('kilo');
        Future<void> setUnit(int id) => sim.hub.db.update(
          'products',
          {'unit_id': id},
          where: 'uuid = ?',
          whereArgs: [SyncSchema.uuidFromText(tea)],
        );
        await setUnit(piece);
        await SimStock.switchOn(sim.hub);
        await SimStock.count(sim.hub, tea, 10);
        await settleDown();
        await SimStock.count(two, tea, 9);
        await Future<void>.delayed(const Duration(milliseconds: 5));
        await setUnit(kilo);
        await settleDown();
        final line = (await waiting(AuditAction.syncCountAgain)).single;
        expect(line.details['old_unit'], 'piece');
        expect(line.details['unit'], 'kilo');
        await ReviewList(sim.hub.db).keep(line);
        // Counted in kilos; then a count in pieces from before turns up.
        await SimStock.count(sim.hub, tea, 4);
        await settleDown([three]);
        await laws('counted again');
        expect(await waiting(AuditAction.syncCountAgain), isEmpty);
        expect(await SimStock.of(two, tea), 4);
      },
    );
  });

  group('who may', () {
    test('the switch, a place, a minimum: the main device only', () async {
      await SimStock.switchOn(sim.hub);
      await settleDown();
      final counter = StockRepository(two.db);
      final place = await SimStock.shop(two);
      await expectLater(counter.switchOff(), throwsA(isA<HubOnlyException>()));
      await expectLater(
        counter.setBelowZero(place, BelowZero.forbid),
        throwsA(isA<HubOnlyException>()),
      );
      await expectLater(
        counter.setMinimum(
          productId: 1,
          locationId: place,
          minThousandths: 1000,
        ),
        throwsA(isA<HubOnlyException>()),
      );
      await expectLater(
        counter.restIsZero(locationId: place),
        throwsA(isA<HubOnlyException>()),
      );
      await expectLater(
        two.db.insert('stock_locations', {'kind': 'WAREHOUSE'}),
        throwsA(predicate(isHubOnlyError)),
      );
    });

    test('"other devices count stock" off, in a shop without users: a '
        'counter does not count — and still sells', () async {
      await SimStock.switchOn(sim.hub);
      await StockRepository(sim.hub.db).setCountersStock(false);
      await settleDown();
      final product = (await SimShop.row(two, 'products', tea))!['id']! as int;
      await expectLater(
        StockRepository(two.db).count(
          productId: product,
          locationId: await SimStock.shop(two),
          countedThousandths: 1000,
        ),
        throwsA(isA<HubOnlyException>()),
      );
      await shop.sell(two, {tea: 1});
      await laws('it sells');
      expect(await SimStock.of(sim.hub, tea), -1);
    });
  });

  group('when the shop itself changes', () {
    test('a phone that joins later has the stock at once', () async {
      await SimStock.switchOn(sim.hub);
      await SimStock.count(sim.hub, tea, 10);
      await shop.sell(sim.hub, {tea: 4});
      final four = await sim.join('Counter 4');
      expect(await SimStock.of(four, tea), 6);
      await shop.sell(four, {tea: 1});
      await laws('it sells');
      expect(await SimStock.of(two, tea), 5);
    });

    test('a new epoch (a restore, another main device): every device '
        'compares everything and the goods moved once', () async {
      await SimStock.switchOn(sim.hub);
      await SimStock.count(sim.hub, tea, 10);
      await settleDown();
      await shop.sell(two, {tea: 2});
      await SimStock.count(three, sugar, 7);
      await sim.raiseEpoch();
      await laws('reconciled');
      expect(await SimStock.of(sim.hub, tea), 8);
      expect(await SimStock.of(two, sugar), 7);
    });

    test('THE GOODS ARRIVED BEFORE THEIR SALE (chaos 24002): they wait, the '
        'compare brings the sale — and the count they came before is put '
        'right', () async {
      await SimStock.switchOn(sim.hub);
      await settleDown();
      await shop.sell(two, {tea: 3});
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await SimStock.count(sim.hub, tea, 10);
      // A new main device that never had the sale the old one had taken:
      // the counter sends only what came after it.
      final batch = await sim.nextBatch(two);
      final goods = PushBatch(
        from: batch.from,
        upTo: batch.upTo,
        head: batch.head,
        cursor: batch.cursor,
        rows: [
          for (final row in batch.rows)
            if (row.table == 'stock_movements') row,
        ],
      );
      expect(goods.rows, hasLength(1));
      final result = await sim.deliver(two, goods);
      expect(result.applied, isTrue);
      expect(result.waiting, 1);
      // (It hears that its message was taken, and does not send it again.)
      await sim.sync(two);
      expect(await movements(sim.hub), isEmpty);
      await sim.raiseEpoch();
      await laws('reconciled');
      for (final device in [sim.hub, two, three]) {
        expect(await SimStock.of(device, tea), 10, reason: device.name);
      }
      expect(
        (await movements(sim.hub, 'COUNT_FIX')).single['qty_thousandths'],
        3000,
      );
    });

    test('a removed counter hands in its sales, its count and its write-off: '
        'each a line on the review list, the count stays right', () async {
      await SimStock.switchOn(sim.hub);
      await SimStock.count(sim.hub, tea, 20);
      await settleDown();
      await shop.sell(two, {tea: 3});
      await SimStock.count(two, sugar, 5);
      await StockRepository(two.db).writeOff(
        productId: (await SimShop.row(two, 'products', sugar))!['id']! as int,
        locationId: await SimStock.shop(two),
        qtyThousandths: 1000,
        reason: WriteOffReason.expired,
      );
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await SimStock.count(sim.hub, tea, 17);
      await DeviceRepository(sim.hub.db)
          .revoke((await two.identity()).deviceNo, unsent: 0);
      final result = await sim.sync(two);
      expect(result.refused, SyncRefusal.revoked);
      expect(result.handedIn, isTrue);
      sim.clients.remove(two);
      await laws('handed in');
      await two.close();
      expect(await SimStock.of(sim.hub, tea), 17);
      expect(await SimStock.of(sim.hub, sugar), 4);
      final kinds = [
        for (final line in await waiting(AuditAction.syncHandedIn))
          line.details['kind'],
      ];
      expect(kinds.where((k) => k == 'stock'), hasLength(2));
      expect(kinds.where((k) => k == 'sale'), hasLength(1));
    });

    test('a counter becomes the main device while the old one is away: the '
        'counts it holds are checked, and nothing moves twice when the old '
        'one is back', () async {
      await SimStock.switchOn(sim.hub);
      await SimStock.count(sim.hub, tea, 20);
      await settleDown();
      final old = sim.hub;
      await shop.sell(old, {tea: 1});
      // A count on the counter itself, dated after a sale that is still on
      // the old main device.
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await SimStock.count(two, tea, 19);
      await HubChange.promote(two.db, approvedBy: 'Owner');
      sim.hub = two;
      sim.clients.remove(two);
      await HubMoves.follow(sim, three, two, sim.random, (_) {});
      await laws('promoted');
      await shop.sell(old, {tea: 2});
      expect(await HubMoves.tell(sim, two, old), isTrue);
      await HubChange.retireReplaced(old.db);
      final result = await sim.sync(old);
      expect(result.handedIn, isTrue);
      await laws('the old one is back');
      // 19 counted after the first sale, 2 sold since.
      expect(await SimStock.of(sim.hub, tea), 17);
      expect(await SimStock.of(three, tea), 17);
      await old.close();
    });

    test('A VOID IS FINAL (chaos 21095, 21168): the new main device voided a '
        'sale, the old one gave it its place later — it stays voided, its '
        'goods stay back', () async {
      final old = sim.hub;
      final sale = await shop.sell(old, {tea: 3});
      await settleDown();
      await HubChange.promote(two.db, approvedBy: 'Owner');
      sim.hub = two;
      sim.clients.remove(two);
      await HubMoves.follow(sim, three, two, sim.random, (_) {});
      await SimStock.switchOn(two);
      await SimStock.count(two, tea, 10);
      await laws('promoted');
      await shop.voidSale(two, sale.uuid);
      await settleDown();
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await SimStock.switchOn(old);
      for (var i = 0; i < 4; i++) {
        // (The later and the more often changed copy.)
        await old.db.rawUpdate(
          'UPDATE invoices SET location_id = CASE WHEN location_id IS NULL '
          'THEN (SELECT id FROM stock_locations) END WHERE uuid = ?',
          [SyncSchema.uuidFromText(sale.uuid)],
        );
      }
      expect(await HubMoves.tell(sim, two, old), isTrue);
      await HubChange.retireReplaced(old.db);
      expect((await sim.sync(old)).handedIn, isTrue);
      await laws('the old one is back');
      for (final device in [two, three]) {
        expect(
          (await SimShop.row(device, 'invoices', sale.uuid))!['voided_at'],
          isNotNull,
          reason: device.name,
        );
      }
      await old.close();
    });

    test('VOIDED AND DELETED on the old main device, kept here (chaos '
        '21168): the goods are still out — and come back with a void made '
        'here', () async {
      await SimStock.switchOn(sim.hub);
      await SimStock.count(sim.hub, tea, 10);
      final old = sim.hub;
      final sale = await shop.sell(old, {tea: 3});
      await settleDown();
      await HubChange.promote(two.db, approvedBy: 'Owner');
      sim.hub = two;
      sim.clients.remove(two);
      await HubMoves.follow(sim, three, two, sim.random, (_) {});
      await laws('promoted');
      await shop.voidSale(old, sale.uuid);
      expect(await movements(old, 'SALE_VOID'), hasLength(1));
      await old.db.delete(
        'invoices',
        where: 'uuid = ?',
        whereArgs: [SyncSchema.uuidFromText(sale.uuid)],
      );
      expect(await HubMoves.tell(sim, two, old), isTrue);
      await HubChange.retireReplaced(old.db);
      expect((await sim.sync(old)).handedIn, isTrue);
      await laws('the old one is back');
      expect(await SimStock.of(two, tea), 7);
      await shop.voidSale(two, sale.uuid);
      await laws('voided here too');
      expect(await SimStock.of(two, tea), 10);
      expect(await SimStock.of(three, tea), 10);
      await old.close();
    });

    test('the old main device switched stock on while it was already '
        'replaced: the switch is handed in, and what the shop sold since '
        'moves its goods then', () async {
      final old = sim.hub;
      await settleDown();
      await HubChange.promote(two.db, approvedBy: 'Owner');
      sim.hub = two;
      sim.clients.remove(two);
      await HubMoves.follow(sim, three, two, sim.random, (_) {});
      await laws('promoted');
      await SimStock.switchOn(old);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await shop.sell(two, {tea: 2});
      final voided = await shop.sell(three, {tea: 4});
      await settleDown();
      await shop.voidSale(three, voided.uuid);
      await settleDown();
      expect(await movements(two), isEmpty, reason: 'nobody told it');
      expect(await HubMoves.tell(sim, two, old), isTrue);
      await HubChange.retireReplaced(old.db);
      expect((await sim.sync(old)).handedIn, isTrue);
      await laws('the old one is back');
      expect(await SimStock.of(two, tea), -2);
      expect(await movements(two, 'SALE_VOID'), hasLength(1));
      await old.close();
    });

    test(
      'a product deleted on the main device, sold on a counter: its '
      'movement waits for it, and it has its stock when it is back',
      () async {
        final rice = await shop.product(sim.hub, 'Rice', barcode: '6281234');
        await SimStock.switchOn(sim.hub);
        await settleDown();
        await shop.sell(two, {rice: 3});
        final id =
            (await SimShop.row(sim.hub, 'products', rice))!['id']! as int;
        expect(
          await ProductRepository(sim.hub.db).delete(id),
          ProductDeleteResult.deleted,
        );
        await laws('sold and deleted');
        await shop.product(sim.hub, 'Rice', barcode: '6281234');
        await ReviewList(sim.hub.db).items(); // (its sweep links the sale)
        await laws('made again');
        final levels = await SimStock.levels(sim.hub.db);
        expect(levels.values.single, startsWith('-3000 '));
      },
    );

    test(
      'a product with movements is never deleted: it is switched off',
      () async {
        await SimStock.switchOn(sim.hub);
        await SimStock.count(sim.hub, tea, 2);
        final id = (await SimShop.row(sim.hub, 'products', tea))!['id']! as int;
        expect(
          await ProductRepository(sim.hub.db).delete(id),
          ProductDeleteResult.deactivated,
        );
      },
    );
  });

  group('the first word about a transfer stands (app 2.0.5)', () {
    /// 10 of tea on the way to the van, known to every device; its uuid.
    Future<Object> sent() async {
      await SimStock.switchOn(sim.hub);
      await SimStock.count(sim.hub, tea, 20);
      final places = LocationRepository(sim.hub.db);
      await places.switchOn();
      final van = await places.add(name: 'Van', kind: StockLocation.van);
      final product =
          (await SimShop.row(sim.hub, 'products', tea))!['id']! as int;
      final id = await TransferRepository(sim.hub.db).send(
        fromId: await SimStock.shop(sim.hub),
        toId: van,
        lines: [
          TransferDraftLine(
            productId: product,
            productName: 'Tea',
            qtyThousandths: 10000,
            baseQtyThousandths: 10000,
          ),
        ],
      );
      await settleDown();
      return (await sim.hub.db.query(
        'stock_transfers',
        where: 'id = ?',
        whereArgs: [id],
      )).single['uuid']!;
    }

    Future<StockTransfer> on(SimDevice device, Object uuid) async {
      final row = (await device.db.query(
        'stock_transfers',
        where: 'uuid = ?',
        whereArgs: [uuid],
      )).single;
      return (await TransferRepository(device.db)
          .transfer(row['id']! as int))!;
    }

    Future<void> receive(SimDevice device, Object uuid, int thousandths) async {
      final there = await on(device, uuid);
      await TransferRepository(device.db).receive(there.id, {
        for (final line in there.lines) line.id: thousandths,
      });
    }

    test('RECEIVED ON TWO PHONES, AND STOCK IS SWITCHED OFF BEFORE THE '
        'PAPERS ARRIVE (chaos 29648, 29652): the second one is taken back '
        'all the same, and stays so when stock is on again', () async {
      final uuid = await sent();
      await receive(two, uuid, 10000);
      await receive(three, uuid, 9000);
      await SimStock.switchOff(sim.hub);
      await settleDown();
      Future<void> right(String when) async {
        for (final device in [sim.hub, two, three]) {
          final read = await on(device, uuid);
          expect(
            [
              for (final paper in read.receipts)
                if (paper.kind.opens && !paper.undone) paper,
            ],
            hasLength(1),
            reason: '$when: ${device.name}',
          );
          expect(read.onTheWayThousandths, 0, reason: '$when: ${device.name}');
        }
        await SimPlaces.expectPlaceLaw(sim.hub, sim.clients, when: when);
      }

      await right('off');
      expect(await waiting(AuditAction.syncTransferTwice), hasLength(1));
      await SimStock.switchOn(sim.hub);
      await settleDown();
      await right('on again');
    });

    test('a device that takes over as the main device decides what it holds '
        'undecided', () async {
      final uuid = await sent();
      await receive(two, uuid, 10000);
      await settleDown();
      // A second first word that nobody has decided about.
      final db = two.db;
      Future<int> copy(
        String table,
        Map<String, Object?> row,
        Map<String, Object?> more,
      ) => db.insert(table, {
        for (final MapEntry(:key, :value) in row.entries)
          if (!const {
            'id', 'uuid', 'row_version', 'updated_at', 'device_id', //
          }.contains(key))
            key: value,
        ...more,
      });
      final paper = (await db.query('transfer_receipts')).single;
      final item = (await db.query('transfer_receipt_items')).single;
      final again = await copy('transfer_receipts', paper, {
        'receipt_no': (paper['receipt_no']! as int) + 1,
      });
      final line = await copy('transfer_receipt_items', item, {
        'receipt_id': again,
      });
      for (final move in await db.query(
        'stock_movements',
        where: 'receipt_item_id = ?',
        whereArgs: [item['id']],
      )) {
        await copy('stock_movements', move, {'receipt_item_id': line});
      }
      expect((await on(two, uuid)).onTheWayThousandths, isNegative);
      await HubChange.promote(two.db, approvedBy: 'Owner');
      final read = await on(two, uuid);
      expect(read.onTheWayThousandths, 0);
      expect(
        [for (final paper in read.receipts) paper.undone],
        [false, true],
      );
      await SimPlaces.expectPlaceLaw(two, const [], when: 'promoted');
    });
  });

  test(
      'CUT BETWEEN A SALE AND ITS GOODS, and then the main device is lost: '
      'the counter that takes over gets the sale from the other one, and its '
      'goods leave the shelf (chaos seed 31467)', () async {
    await SimStock.switchOn(sim.hub);
    await SimStock.count(sim.hub, tea, 10);
    await SimStock.count(sim.hub, sugar, 10);
    await laws('counted');
    await shop.sell(sim.hub, {tea: 2, sugar: 1});
    // Counter 2 is away. Counter 3 gets the papers, and the line is cut
    // before the first of the movements.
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
    expect(await three.db.query('invoices'), hasLength(1));
    expect(await movements(three), isEmpty);

    final old = sim.hub;
    await HubChange.promote(two.db, approvedBy: 'Owner');
    sim.hub = two;
    sim.clients.remove(two);
    await HubMoves.followOverCode(sim, three, two);
    await laws('the new main device');
    expect(await movements(two), hasLength(2)); // (one per line)
    expect(await SimStock.of(two, tea), 8);
    expect(await SimStock.of(three, tea), 8);
    expect(await SimStock.of(three, sugar), 9);
    await old.close();
  });

  test(
      'A PRODUCT DELETED ON THE OLD MAIN DEVICE AND SOLD ON THE COUNTER THAT '
      'TOOK OVER, which never heard of the delete: the hand-in does not take '
      'the product from the sold line (chaos seed 31765)', () async {
    final rice = await shop.product(sim.hub, 'Rice');
    await SimStock.switchOn(sim.hub);
    await laws('begun');
    expect(
      await ProductRepository(sim.hub.db).delete(
        (await SimShop.idOf(sim.hub, 'products', rice))!,
      ),
      ProductDeleteResult.deleted,
    );
    await shop.sell(two, {rice: 3, tea: 1});
    // Its sale is on the main device; the delete has not come here yet.
    await sim.sync(
      two,
      cutHubBefore: (message) => message.type == SyncMessageType.rows,
    );
    expect(await sim.hub.db.query('invoices'), hasLength(1));
    final old = sim.hub;
    await HubChange.promote(two.db, approvedBy: 'Owner');
    sim.hub = two;
    sim.clients.remove(two);
    await HubMoves.followOverCode(sim, three, two);
    await laws('the new main device');
    expect(await HubMoves.tell(sim, two, old), isTrue);
    await HubChange.retireReplaced(old.db);
    expect((await sim.sync(old)).handedIn, isTrue);
    await laws('the old one is back');
    expect(await SimStock.of(two, rice), -3);
    for (final device in [two, three]) {
      final lines = await device.db.query('invoice_items');
      expect(lines, hasLength(2), reason: device.name);
      expect(
        [for (final line in lines) line['product_id']],
        everyElement(isNotNull),
        reason: device.name,
      );
    }
    await old.close();
  });
}
