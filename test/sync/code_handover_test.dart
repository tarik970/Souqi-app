import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/sync/code_leases.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sim_cards.dart';
import 'simulator.dart';

/// CARDS HANDED TO ONE DEVICE BY HAND (app 1.4.3, `CodeLeases.handOver`),
/// against the simulator — real database files, the app's own sessions, the
/// app's own sale.
///
/// "Give Counter 2 twenty": the owner, on the main device, hands a chosen
/// number of the main device's OWN unsold cards of one product to one
/// device. They go down with the next rows like a block the main device
/// hands out by itself, and the two laws of the card stock hold as ever: a
/// code has one owner, and no card is handed to two customers.
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;
  late SimCards cards;
  late SimDevice c2;
  late SimDevice c3;
  late String card;

  setUp(() async {
    sim = await Sim.open();
    cards = SimCards(sim);
    card = await cards.product('Card 5000');
    c2 = await sim.join('Counter 2');
    c3 = await sim.join('Counter 3');
  });
  tearDown(() => sim.close());

  Database hub() => sim.hub.db;
  CodeLeases leases() => CodeLeases(hub());

  Future<int> no(SimDevice device) async => (await device.identity()).deviceNo;

  Future<int> productId() async => (await SimCards.idOf(sim.hub, card))!;

  Future<void> setSize(int size) =>
      SettingsRepository(hub()).setInt(SettingsKeys.codeLeaseSize, size);

  Future<void> everybody([List<SimDevice>? devices]) =>
      settleShop(sim, devices ?? [c2, c3]);

  Future<List<Map<String, Object?>>> handed() async => [
        for (final row in await hub().query(
          'audit_log',
          where: 'action = ?',
          whereArgs: [AuditAction.codeLeaseHand.db],
          orderBy: 'id',
        ))
          {
            ...(jsonDecode(row['details']! as String) as Map)
                .cast<String, Object?>(),
            'product_id': row['product_id'],
            'product_name': row['product_name'],
          },
      ];

  Future<void> expectAllAccountedFor() async {
    final census = await cards.census();
    expect(
      census.values.fold<int>(0, (sum, n) => sum + n),
      cards.loaded.length,
      reason: 'every loaded code is in the books once: $census',
    );
  }

  group('the owner hands a device a number of cards', () {
    test('exactly that many of the main device\'s own go to that device with '
        'its next sync, are sold there offline, and the audit log says so',
        () async {
      // Cards on the main device only: nothing is handed out by itself.
      await setSize(0);
      await cards.load(card, 50);
      await everybody();
      expect(await cards.canSell(c2, card), 0);

      final given = await leases().handOver(
        await no(c2),
        productId: await productId(),
        count: 20,
        approvedBy: 'Owner',
      );
      expect(given, 20);
      // The main device's books say so at once — it sells them no more.
      expect(await cards.census(), {
        'pool': 30,
        'device:${await no(c2)}': 20,
      });
      expect(await cards.canSell(sim.hub, card), 30);
      // The device has not been reached yet.
      expect(await cards.canSell(c2, card), 0);
      await cards.expectOneOwner([sim.hub, c2, c3]);

      await everybody();
      expect(await cards.canSell(c2, card), 20);
      expect(await cards.canSell(c3, card), 0, reason: 'nobody else\'s');
      await cards.expectOneOwner([sim.hub, c2, c3]);

      final sold = await cards.sell(c2, card, qty: 7);
      expect(await cards.canSell(c2, card), 13);
      await everybody();
      expect(await cards.soldOnTheBooks(), sold.toSet());
      // Size 0: what it sold is not filled up again.
      expect(await cards.canSell(c2, card), 13);
      cards.expectNeverTwice();
      await expectAllAccountedFor();

      final line = (await handed()).single;
      expect(line['device'], await no(c2));
      expect(line['device_name'], 'Counter 2');
      expect(line['count'], 20);
      expect(line['approved_by'], 'Owner');
      expect(line['product_id'], await productId());
      expect(line['product_name'], 'Card 5000');
      // The line travels: every device's log has it.
      for (final device in [c2, c3]) {
        expect(
          await device.db.query(
            'audit_log',
            where: 'action = ?',
            whereArgs: [AuditAction.codeLeaseHand.db],
          ),
          hasLength(1),
        );
      }
    });

    test('fewer when the main device has fewer — and it says how many',
        () async {
      await setSize(0);
      await cards.load(card, 6);
      expect(
        await leases()
            .handOver(await no(c2), productId: await productId(), count: 20),
        6,
      );
      expect((await handed()).single['count'], 6);
      expect((await handed()).single['asked'], 20);
      // Nothing left: nothing happens, and nothing is written.
      expect(
        await leases()
            .handOver(await no(c3), productId: await productId(), count: 5),
        0,
      );
      expect(await handed(), hasLength(1));
      await everybody();
      expect(await cards.canSell(c2, card), 6);
      expect(await cards.canSell(sim.hub, card), 0);
      await expectAllAccountedFor();
    });

    test('more than the block the main device hands out by itself: nothing '
        'takes the extra cards away again, and the block is refilled as ever '
        'once the device is under half of it', () async {
      await cards.load(card, 200);
      await everybody();
      expect(await cards.canSell(c2, card), 10);
      expect(
        await leases()
            .handOver(await no(c2), productId: await productId(), count: 30),
        30,
      );
      await everybody();
      expect(await cards.canSell(c2, card), 40);
      // Sync after sync, a sale in between, a restart: still its own.
      await cards.sell(c2, card, qty: 5);
      await everybody();
      await c2.restart();
      await everybody();
      expect(await cards.canSell(c2, card), 35);
      expect(await cards.census(), containsPair('device:${await no(c2)}', 35));
      // Down to four — under half of the block of ten: back to ten.
      await cards.sell(c2, card, qty: 31);
      await everybody();
      expect(await cards.canSell(c2, card), 10);
      cards.expectNeverTwice();
      await cards.expectOneOwner([sim.hub, c2, c3]);
      await expectAllAccountedFor();
    });

    test('the cards that expire first go first, and never an expired one',
        () async {
      await setSize(0);
      final now = DateTime.now().toUtc();
      final old = await cards.load(card, 3,
          expiryAt: now.subtract(const Duration(days: 1)));
      final late = await cards.load(card, 4,
          expiryAt: now.add(const Duration(days: 90)));
      final soon = await cards.load(card, 4,
          expiryAt: now.add(const Duration(days: 5)));
      expect(
        await leases()
            .handOver(await no(c2), productId: await productId(), count: 6),
        6,
      );
      await everybody();
      final mine = await cards.sellable(c2);
      expect(mine, hasLength(6));
      expect(mine.containsAll(soon), isTrue);
      expect(mine.intersection(old.toSet()), isEmpty);
      expect(mine.intersection(late.toSet()), hasLength(2));
      // Only four more can be handed over: the expired three stay.
      expect(
        await leases()
            .handOver(await no(c3), productId: await productId(), count: 9),
        2,
      );
    });

    test('a device that has never synced since it joined gets them at its '
        'first sync', () async {
      await setSize(0);
      await cards.load(card, 12);
      final c4 = await sim.join('Counter 4');
      expect(
        await leases()
            .handOver(await no(c4), productId: await productId(), count: 5),
        5,
      );
      await everybody([c2, c3, c4]);
      expect(await cards.canSell(c4, card), 5);
      expect((await cards.sell(c4, card, qty: 5)), hasLength(5));
      await everybody([c2, c3, c4]);
      cards.expectNeverTwice();
      await expectAllAccountedFor();
    });

    test('through connections cut anywhere: the cards arrive, each with its '
        'secret, and no card has two owners at any moment', () async {
      await setSize(0);
      await cards.load(card, 40);
      await everybody();
      await leases()
          .handOver(await no(c2), productId: await productId(), count: 15);
      await leases()
          .handOver(await no(c3), productId: await productId(), count: 9);
      for (var i = 0; i < 6; i++) {
        await sim.sync(c2, cutAfter: 1 + i);
        await cards.expectOneOwner([sim.hub, c2, c3]);
        await sim.sync(c3, cutClientAfter: 1 + i);
        await cards.expectOneOwner([sim.hub, c2, c3]);
        await cards.trySell(c2, card);
        await cards.trySell(c3, card);
      }
      await settleShop(sim, [c2, c3], cuts: true);
      cards.expectNeverTwice();
      await cards.expectOneOwner([sim.hub, c2, c3]);
      await expectAllAccountedFor();
      final census = await cards.census();
      expect(
        (census['sold'] ?? 0) + (census['device:${await no(c2)}'] ?? 0) +
            (census['device:${await no(c3)}'] ?? 0),
        24,
      );
      expect(census['pool'], 16);
    });
  });

  group('who is handed nothing', () {
    test('a device that was removed, a device nobody knows, the main device '
        'itself, a number that is none', () async {
      await setSize(0);
      await cards.load(card, 20);
      await everybody();
      final product = await productId();
      expect(await leases().handOver(99, productId: product, count: 5), 0);
      expect(
        await leases()
            .handOver(await no(sim.hub), productId: product, count: 5),
        0,
      );
      expect(
        await leases().handOver(await no(c2), productId: product, count: 0),
        0,
      );
      expect(
        await leases().handOver(await no(c2), productId: product, count: -3),
        0,
      );
      await DeviceRepository(hub()).revoke(await no(c3));
      expect(
        await leases().handOver(await no(c3), productId: product, count: 5),
        0,
      );
      expect(await handed(), isEmpty);
      expect(await cards.census(), {'pool': 20});
    });

    test('a counter cannot hand cards to anybody', () async {
      await setSize(0);
      await cards.load(card, 20);
      await leases()
          .handOver(await no(c2), productId: await productId(), count: 8);
      await everybody();
      final here = (await SimCards.idOf(c2, card))!;
      expect(
        await CodeLeases(c2.db)
            .handOver(await no(c3), productId: here, count: 3),
        0,
      );
      expect(
        await CodeLeases(c2.db)
            .handOver(await no(sim.hub), productId: here, count: 3),
        0,
      );
      expect(await cards.canSell(c2, card), 8);
      await everybody();
      expect(await cards.census(), {
        'pool': 12,
        'device:${await no(c2)}': 8,
      });
    });
  });

  group('with the other rules of the card stock', () {
    test('a device whose cards the owner took back is given cards again by '
        'the same act', () async {
      await cards.load(card, 60);
      await everybody();
      final device = await no(c2);
      await leases().setHold(device, on: true);
      await everybody();
      expect(await cards.canSell(c2, card), 0);
      expect(await CodeLeases.isHeld(hub(), device), isTrue);

      expect(
        await leases()
            .handOver(device, productId: await productId(), count: 3),
        3,
      );
      expect(await CodeLeases.isHeld(hub(), device), isFalse);
      expect((await handed()).single['again'], 1);
      await everybody();
      // The three by hand; and, being given cards again, its block as ever
      // (three is under half of ten).
      expect(await cards.canSell(c2, card), 10);
      await cards.sell(c2, card, qty: 2);
      await everybody();
      cards.expectNeverTwice();
      await cards.expectOneOwner([sim.hub, c2, c3]);
      await expectAllAccountedFor();
    });

    test('taken back but not reached yet: handing it cards ends the taking '
        'back — it keeps what it holds', () async {
      await cards.load(card, 60);
      await everybody();
      final device = await no(c2);
      await leases().setHold(device, on: true);
      expect(
        await leases()
            .handOver(device, productId: await productId(), count: 5),
        5,
      );
      await everybody();
      expect(await cards.canSell(c2, card), 15);
      await cards.expectOneOwner([sim.hub, c2, c3]);
    });

    test('when nothing could be handed over, a device that was taken its '
        'cards stays so', () async {
      await setSize(0);
      final device = await no(c2);
      await leases().setHold(device, on: true);
      expect(
        await leases()
            .handOver(device, productId: await productId(), count: 5),
        0,
      );
      expect(await CodeLeases.isHeld(hub(), device), isTrue);
    });

    test('cards frozen with a removed device are nobody\'s to hand over, and '
        'cards the owner released from it are sold on the main device only',
        () async {
      await setSize(4);
      await cards.load(card, 12);
      await everybody();
      // Counter 3 holds four and is removed without being reached.
      final gone = await no(c3);
      await DeviceRepository(hub()).revoke(gone);
      expect(await cards.census(), {
        'pool': 4,
        'device:${await no(c2)}': 4,
        'frozen:$gone': 4,
      });
      // Only the main device's own four can be handed over.
      expect(
        await leases()
            .handOver(await no(c2), productId: await productId(), count: 50),
        4,
      );
      expect(await cards.census(), {
        'device:${await no(c2)}': 8,
        'frozen:$gone': 4,
      });
      // Released: the main device's again — to sell itself, never to hand
      // on (the lost phone may still sell them).
      expect(await leases().releaseFrozen(gone), 4);
      expect(
        await leases()
            .handOver(await no(c2), productId: await productId(), count: 50),
        0,
      );
      expect(await cards.canSell(sim.hub, card), 4);
      await everybody([c2]);
      expect(await cards.canSell(c2, card), 8);
      await cards.expectOneOwner([sim.hub, c2]);
      expect((await sim.sync(c3)).refused, SyncRefusal.revoked);
    });

    test('a removed device comes back: what it was handed by hand and sold '
        'is known to be sold', () async {
      await setSize(0);
      await cards.load(card, 10);
      final device = await no(c2);
      await leases().handOver(device, productId: await productId(), count: 6);
      await everybody();
      final sold = await cards.sell(c2, card, qty: 2);
      await DeviceRepository(hub()).revoke(device);
      expect(await cards.census(), {'pool': 4, 'frozen:$device': 6});
      await sim.sync(c2);
      await sim.sync(c2);
      expect((await cards.census())['sold'], 2);
      expect(await cards.soldOnTheBooks(), sold.toSet());
      cards.expectNeverTwice();
    });
  });
}
