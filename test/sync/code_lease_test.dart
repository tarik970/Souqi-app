import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/voucher_repository.dart';
import 'package:souqi/data/sync/code_leases.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sim_cards.dart';
import 'simulator.dart';

/// CARD CODES ON SEVERAL DEVICES: LEASED BLOCKS (app 1.4.2), against the
/// simulator — real database files, the app's own sessions, the app's own
/// sale.
///
/// What must hold, whatever is cut, late, restarted or lost: a code belongs
/// to exactly one device at any moment; a card is never handed to two
/// customers; a sale on a client asks the network nothing; and every code
/// the shop loaded is accounted for.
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

  Future<void> setSize(int size) =>
      SettingsRepository(hub()).setInt(SettingsKeys.codeLeaseSize, size);

  Future<void> everybody([List<SimDevice>? devices]) =>
      settleShop(sim, devices ?? [c2, c3]);

  Future<List<String>> audit(AuditAction action) async => [
        for (final row in await hub().query(
          'audit_log',
          where: 'action = ?',
          whereArgs: [action.db],
          orderBy: 'id',
        ))
          '${row['details']}',
      ];

  /// Every code the shop loaded is somewhere, once.
  Future<void> expectAllAccountedFor() async {
    final census = await cards.census();
    expect(
      census.values.fold<int>(0, (sum, n) => sum + n),
      cards.loaded.length,
      reason: 'every loaded code is in the books once: $census',
    );
  }

  group('a block of codes', () {
    test('is handed to each device at its sync, and sold offline', () async {
      await cards.load(card, 60);
      expect(await cards.canSell(c2, card), 0, reason: 'nothing before a sync');
      await everybody();
      expect(await cards.canSell(c2, card), 10);
      expect(await cards.canSell(c3, card), 10);
      expect(await cards.canSell(sim.hub, card), 40);
      expect(await cards.census(), {
        'pool': 40,
        'device:${await no(c2)}': 10,
        'device:${await no(c3)}': 10,
      });
      await cards.expectOneOwner([sim.hub, c2, c3]);

      // No connection at all: the sale is the device's own.
      final sold = await cards.sell(c2, card, qty: 3);
      expect(sold, hasLength(3));
      expect(await cards.canSell(c2, card), 7);
      // The Hub does not know yet — and cannot sell those three either.
      expect((await cards.census())['sold'], isNull);
      await cards.expectOneOwner([sim.hub, c2, c3]);

      await everybody();
      expect((await cards.census())['sold'], 3);
      expect(await cards.soldOnTheBooks(), sold.toSet());
      cards.expectNeverTwice();
      await expectAllAccountedFor();
      // The sale is the device's in the reports: its invoice's number.
      final byDevice = await leases().perDevice();
      expect(
        byDevice.firstWhere((d) => d.name == 'Counter 2').sold,
        3,
      );
      expect(byDevice.firstWhere((d) => d.isHub).sold, 0);
    });

    test('is refilled when the device holds fewer than half', () async {
      await cards.load(card, 100);
      await everybody();
      // Six of ten left: nothing is handed over.
      await cards.sell(c2, card, qty: 4);
      await everybody();
      expect(await cards.canSell(c2, card), 6);
      // Four left: back to ten.
      await cards.sell(c2, card, qty: 2);
      await everybody();
      expect(await cards.canSell(c2, card), 10);
      cards.expectNeverTwice();
      await expectAllAccountedFor();
    });

    test('has the size the shop chose; 0 hands out nothing', () async {
      await setSize(4);
      await cards.load(card, 150);
      await everybody();
      expect(await cards.canSell(c2, card), 4);
      await setSize(0);
      await cards.sell(c2, card, qty: 4);
      await everybody();
      expect(await cards.canSell(c2, card), 0);
      expect(await cards.trySell(c2, card), 0, reason: 'nothing to sell');
      await setSize(25);
      await everybody();
      expect(await cards.canSell(c2, card), 25);
    });

    test('a sale that wants more cards than the device holds sells nothing',
        () async {
      await setSize(3);
      await cards.load(card, 30);
      await everybody();
      final invoices = (await c2.db.query('invoices')).length;
      await expectLater(
        cards.sell(c2, card, qty: 4),
        throwsA(isA<InsufficientCodeStockException>()),
      );
      expect((await c2.db.query('invoices')).length, invoices);
      expect(await cards.canSell(c2, card), 3);
      expect(cards.handedOut, isEmpty);
    });

    test('a counter updated from app 1.4.1 — which let it write no card '
        'code at all — sells its block from its first start on 1.4.2',
        () async {
      await cards.load(card, 40);
      // What 1.4.1 left in its `local_state`: card codes are read-only.
      final old = SyncSchema.clientReadOnlyMask |
          (1 << SyncSchema.tableNo['voucher_codes']!);
      await c2.db.update('local_state', {'ro_mask': old}, where: 'id = 1');
      // The app starts (`AppStart.load`): this version's rules are in force
      // before anything is sold or synced.
      await SyncRepository(c2.db).adoptVersion();
      expect(
        (await c2.db.query('local_state')).single['ro_mask'],
        SyncSchema.clientReadOnlyMask,
      );
      await everybody();
      expect(await cards.canSell(c2, card), 10);
      final sold = await cards.sell(c2, card, qty: 3);
      await everybody();
      expect(await cards.soldOnTheBooks(), sold.toSet());
      cards.expectNeverTwice();
      await expectAllAccountedFor();
    });

    test('a device cannot sell a code that is not its own — the database '
        'says no', () async {
      await cards.load(card, 30);
      await everybody();
      // A code of the Hub's pool, as Counter 2 holds its row.
      final foreign = (await c2.db.rawQuery(
        "SELECT id FROM voucher_codes WHERE status = 'AVAILABLE' "
        'AND reserved_device_id = ? LIMIT 1',
        ['${await no(sim.hub)}'],
      ))
          .single['id'];
      await expectLater(
        c2.db.update(
          'voucher_codes',
          {'status': 'SOLD', 'sold_at': 1},
          where: 'id = ?',
          whereArgs: [foreign],
        ),
        throwsA(
          isA<DatabaseException>().having(
            (e) => '$e',
            'text',
            contains(SyncSchema.codeNotOwnedError),
          ),
        ),
      );
      // And a client loads no codes.
      await expectLater(
        VoucherRepository(c2.db, c2.cipher).voidExpired(
          productId: (await SimCards.idOf(c2, card))!,
          reason: 'x',
        ),
        throwsA(isA<HubOnlyException>()),
      );
    });

    test('a device holds only the secrets of its own codes', () async {
      await cards.load(card, 30);
      await everybody();
      final mine = await SyncStore(c2.db).countPrefix(CodeLeases.cipherPrefix);
      expect(mine, 10);
      // What Counter 2 can read is what it may sell, and nothing else.
      expect(await cards.sellable(c2), hasLength(10));
      final rows = await c2.db.rawQuery(
        'SELECT c.code_cipher FROM voucher_codes c '
        "WHERE c.reserved_device_id != ?",
        ['${await no(c2)}'],
      );
      expect(rows, hasLength(20));
      for (final row in rows) {
        // The Hub's ciphertext means nothing to this device's key.
        await expectLater(
          c2.cipher.decrypt(row['code_cipher']! as List<int>),
          throwsA(anything),
        );
      }
      // Its own ciphertexts are not the Hub's bytes either.
      final own = await SyncStore(c2.db).readPrefix(CodeLeases.cipherPrefix);
      final hubBytes = {
        for (final row in await hub().query('voucher_codes'))
          '${row['code_cipher']}',
      };
      for (final value in own.values) {
        expect(hubBytes.contains('$value'), isFalse);
      }
    });
  });

  group('the shop is short of cards', () {
    test('each device gets its share, the rest stays with the main device',
        () async {
      await cards.load(card, 7);
      await everybody();
      // Three devices, seven cards: two each, the odd one stays.
      expect(await cards.canSell(c2, card), 2);
      expect(await cards.canSell(c3, card), 2);
      expect(await cards.canSell(sim.hub, card), 3);
    });

    test('two devices selling the last codes: every card once, then "no '
        'cards on this device"', () async {
      await cards.load(card, 9);
      await everybody();
      // Both counters and the main device sell until they have none — at
      // the same time, nobody connected to anybody.
      var sold = 0;
      for (var round = 0; round < 6; round++) {
        for (final device in [c2, c3, sim.hub]) {
          sold += await cards.trySell(device, card);
        }
      }
      expect(sold, 9, reason: 'every card was sold, and only once');
      cards.expectNeverTwice();
      expect(cards.handedOut.keys.toSet(), cards.loaded);
      for (final device in [c2, c3, sim.hub]) {
        expect(await cards.trySell(device, card), 0);
      }
      await everybody();
      expect(await cards.census(), {'sold': 9});
      expect(await cards.soldOnTheBooks(), cards.loaded);
      await expectAllAccountedFor();
    });

    test('the last card of the shop is sold once, whoever is quicker',
        () async {
      await setSize(1);
      await cards.load(card, 1);
      await everybody();
      // One card, three devices: it stays with the main device.
      expect(await cards.trySell(c2, card), 0);
      expect(await cards.trySell(c3, card), 0);
      expect(await cards.trySell(sim.hub, card), 1);
      expect(await cards.trySell(sim.hub, card), 0);
      await everybody();
      cards.expectNeverTwice();
      expect(await cards.census(), {'sold': 1});
    });
  });

  group('giving codes back', () {
    test('the owner takes a device\'s cards back, and gives it cards again',
        () async {
      await cards.load(card, 40);
      await everybody();
      await cards.sell(c2, card, qty: 2);
      await leases().setHold(await no(c2), on: true);
      // Not reached yet: the codes are still the device's.
      expect(await cards.canSell(c2, card), 8);
      expect(await cards.census(), containsPair('device:${await no(c2)}', 10));
      await everybody();
      expect(await cards.canSell(c2, card), 0);
      expect(
        await SyncStore(c2.db).countPrefix(CodeLeases.cipherPrefix),
        // The two it sold stay readable here: their invoice is reprinted.
        2,
      );
      final census = await cards.census();
      expect(census['device:${await no(c2)}'], isNull);
      expect(census['sold'], 2);
      expect(census['pool'], 28);
      // Held: no more are handed over, sync after sync.
      await everybody();
      expect(await cards.canSell(c2, card), 0);
      expect((await leases().perDevice()).firstWhere((d) => d.name == 'Counter 2').held, isTrue);
      // The other device is not touched by any of this.
      expect(await cards.canSell(c3, card), 10);

      await leases().setHold(await no(c2), on: false);
      await everybody();
      expect(await cards.canSell(c2, card), 10);
      cards.expectNeverTwice();
      await expectAllAccountedFor();
      expect(await audit(AuditAction.codeLeaseRecall), hasLength(2));
      expect(await audit(AuditAction.codeLeaseReturn), hasLength(1));
    });

    test('a device that is about to leave asks for it itself, gives '
        'everything back, and may stay after all — but it never undoes the '
        'owner\'s decision', () async {
      await cards.load(card, 40);
      await everybody();
      final device = await no(c2);
      await cards.sell(c2, card, qty: 3);
      // What `ClientRuntime.returnCodes` does, over one connection.
      expect(await sim.ask(c2, 'hold', {'on': 1}), containsPair('ok', 1));
      expect(await CodeLeases.isHeld(hub(), device), isTrue);
      await CodeLeases(c2.db).giveBack();
      await everybody();
      expect(await cards.canSell(c2, card), 0);
      var census = await cards.census();
      expect(census['device:$device'], isNull);
      expect(census['sold'], 3);
      expect(census['pool'], 27);
      // Held while it leaves: sync after sync it is handed nothing.
      await everybody();
      expect(await cards.canSell(c2, card), 0);

      // It did not leave after all (`keepCodes`): cards again.
      expect(await sim.ask(c2, 'hold', {'on': 0}), containsPair('ok', 1));
      expect(await CodeLeases.isHeld(hub(), device), isFalse);
      await everybody();
      expect(await cards.canSell(c2, card), 10);

      // The OWNER took its cards back: "I am staying" from the device does
      // not give them to it again.
      await leases().setHold(device, on: true);
      await everybody();
      expect(await cards.canSell(c2, card), 0);
      await sim.ask(c2, 'hold', {'on': 0});
      expect(await CodeLeases.isHeld(hub(), device), isTrue);
      await everybody();
      expect(await cards.canSell(c2, card), 0);
      census = await cards.census();
      expect(census['device:$device'], isNull);
      cards.expectNeverTwice();
      await cards.expectOneOwner([sim.hub, c2, c3]);
      await expectAllAccountedFor();
    });

    test('a return whose message is lost leaves the codes with the device — '
        'nobody sells them — until it arrives', () async {
      await cards.load(card, 30);
      await everybody();
      await leases().setHold(await no(c2), on: true);
      // The device hears the request and gives the codes back in its own
      // database; the upload of that never reaches the Hub.
      await sim.sync(c2, cutHubBefore: (m) => m.type == SyncMessageType.pushAck);
      expect(await cards.canSell(c2, card), 0, reason: 'given back here');
      await cards.expectOneOwner([sim.hub, c2, c3]);
      // Whether or not the Hub took the batch, nobody can sell a code twice.
      await everybody();
      expect((await cards.census())['device:${await no(c2)}'], isNull);
      await cards.expectOneOwner([sim.hub, c2, c3]);
      await expectAllAccountedFor();
    });

    test('expired codes go back by themselves', () async {
      await cards.load(card, 30);
      await everybody();
      expect(await cards.canSell(c2, card), 10);
      // The provider's cards run out: the batch is given an expiry in the
      // past (on the Hub, where batches are kept).
      final batch = (await hub().query('voucher_batches')).single['id']! as int;
      await VoucherRepository(hub(), sim.hub.cipher).setBatchExpiry(
        batch,
        DateTime.now().subtract(const Duration(days: 1)),
      );
      await everybody();
      expect(await cards.canSell(c2, card), 0);
      await everybody();
      expect(await cards.census(), {'pool': 30});
      await expectAllAccountedFor();
    });
  });

  group('removing a device', () {
    test('one that is reached gives its codes back first: nothing is frozen',
        () async {
      await cards.load(card, 40);
      await everybody();
      await cards.sell(c2, card, qty: 1);
      final device = await no(c2);
      // What the Devices page does for a connected device: ask for the
      // codes, let it sync, then remove it.
      await leases().setHold(device, on: true);
      await everybody();
      expect(await CodeLeases.heldBy(hub(), device), 0);
      await DeviceRepository(hub()).revoke(device);
      expect(await CodeLeases.frozenWith(hub(), device), 0);
      expect(await ReviewList(hub()).count(), 0);
      expect(await cards.census(), {
        'pool': 29,
        'sold': 1,
        'device:${await no(c3)}': 10,
      });
      await expectAllAccountedFor();
    });

    test('a LOST device: its codes are frozen until the owner decides',
        () async {
      await cards.load(card, 40);
      await everybody();
      final device = await no(c2);
      await DeviceRepository(hub()).revoke(device);
      expect(await CodeLeases.frozenWith(hub(), device), 10);
      expect(await cards.census(), {
        'pool': 20,
        'frozen:$device': 10,
        'device:${await no(c3)}': 10,
      });
      // Nobody sells a frozen code: the Hub sells its own twenty and stops.
      for (var i = 0; i < 20; i++) {
        expect(await cards.trySell(sim.hub, card), 1);
      }
      expect(await cards.trySell(sim.hub, card), 0);
      // The owner finds the question in the review list.
      final review = ReviewList(hub());
      final items = await review.items();
      expect(items, hasLength(1));
      expect(items.single.action, AuditAction.codeLeaseFrozen.db);
      expect(items.single.details['count'], 10);
      expect(ReviewList.canRestore(items.single), isTrue);

      // "Keep them frozen": a line in the audit log, nothing moves.
      await review.keep(items.single, approvedBy: 'Owner');
      expect(await review.count(), 0);
      expect(await CodeLeases.frozenWith(hub(), device), 10);
      expect(await audit(AuditAction.codeLeaseKeep), hasLength(1));
      expect(await audit(AuditAction.reviewDecision), hasLength(1));

      // Later, from the card stock: "they are the main device's again".
      expect(await leases().releaseFrozen(device, approvedBy: 'Owner'), 10);
      expect(await CodeLeases.frozenWith(hub(), device), 0);
      expect(await cards.canSell(sim.hub, card), 10);
      expect(await audit(AuditAction.codeLeaseRelease), hasLength(1));
      await settleShop(sim, [c3]);
      await expectAllAccountedFor();
    });

    test('the lost device comes back: what it sold is uploaded, the rest '
        'stays frozen', () async {
      await cards.load(card, 40);
      await everybody();
      final device = await no(c2);
      await DeviceRepository(hub()).revoke(device);
      // The phone is not broken, only away: it goes on selling.
      final sold = await cards.sell(c2, card, qty: 4);
      expect(await CodeLeases.frozenWith(hub(), device), 10);
      // It finds the shop's Wi-Fi again. It hands in its sale (app 1.4.3) —
      // the cards ride on their invoice — and is refused from then on.
      final result = await sim.sync(c2);
      expect(result.refused, SyncRefusal.revoked);
      expect(result.handedIn, isTrue);
      expect(await CodeLeases.frozenWith(hub(), device), 6);
      expect(await cards.soldOnTheBooks(), sold.toSet());
      final handedIn = await audit(AuditAction.syncHandedIn);
      expect(handedIn, hasLength(1));
      expect(handedIn.single, contains('"cards":4'));
      // Refused at every later attempt; written once.
      await sim.sync(c2);
      expect(await audit(AuditAction.syncHandedIn), hasLength(1));
      expect(await audit(AuditAction.codeLateSale), isEmpty);
      expect((await cards.census())['sold'], 4);
      // The sale is the lost device's in the reports.
      expect(
        (await leases().perDevice()).firstWhere((d) => d.deviceNo == device).sold,
        4,
      );
      // The owner releases the six that are left: they are sold once.
      await leases().releaseFrozen(device);
      await settleShop(sim, [c3]);
      cards.expectNeverTwice();
      await cards.expectOneOwner([sim.hub, c3]);
      await expectAllAccountedFor();
    });

    test('released too early: a code sold twice is found and shown', () async {
      await setSize(2);
      await cards.load(card, 6);
      await everybody();
      final device = await no(c2);
      await DeviceRepository(hub()).revoke(device);
      // The owner believes the phone is gone and releases its two codes…
      await leases().releaseFrozen(device);
      // …the Hub sells everything it has, the two included…
      while (await cards.trySell(sim.hub, card) == 1) {}
      // …and the phone had sold one of them.
      await cards.sell(c2, card);
      expect(cards.soldTwice, hasLength(1));
      final result = await sim.sync(c2);
      expect(result.refused, SyncRefusal.revoked);
      final twice = await audit(AuditAction.codeSoldTwice);
      expect(twice, hasLength(1));
      final items = await ReviewList(hub()).items();
      expect(
        items.map((item) => item.action),
        contains(AuditAction.codeSoldTwice.db),
      );
      // Told again, noted once.
      await sim.sync(c2);
      expect(await audit(AuditAction.codeSoldTwice), hasLength(1));
    });

    test('released too early, sold here, brought back and taken as USED — and '
        'the phone had sold it too: that is a card sold twice as well (chaos '
        'seed 3025)', () async {
      await setSize(2);
      await cards.load(card, 6);
      await everybody();
      final device = await no(c2);
      await DeviceRepository(hub()).revoke(device);
      await leases().releaseFrozen(device);
      while (await cards.trySell(sim.hub, card) == 1) {}
      // Every sale made here is voided, its card taken as used.
      for (final sale in [...cards.sales.values]) {
        await cards.takeBack(sim.hub, sale, voidIt: true, toShelf: false);
      }
      expect((await cards.census())['void'], isPositive);
      await cards.sell(c2, card);
      expect(cards.soldTwice, hasLength(1));

      expect((await sim.sync(c2)).refused, SyncRefusal.revoked);
      expect(await audit(AuditAction.codeSoldTwice), hasLength(1));
      expect(
        (await ReviewList(hub()).items()).map((item) => item.action),
        contains(AuditAction.codeSoldTwice.db),
      );
      // The card stays used: it is nobody's to sell again.
      expect(await cards.trySell(sim.hub, card), 0);
      await sim.sync(c2);
      expect(await audit(AuditAction.codeSoldTwice), hasLength(1),
          reason: 'told again, noted once');
    });

    test('released, and the phone comes back before the code is sold again: '
        'not sold twice', () async {
      await setSize(2);
      await cards.load(card, 6);
      await everybody();
      final device = await no(c2);
      await DeviceRepository(hub()).revoke(device);
      await leases().releaseFrozen(device);
      final sold = await cards.sell(c2, card, qty: 2);
      await sim.sync(c2);
      // The Hub knows now: those two are gone, although they were back in
      // its pool.
      expect(await cards.soldOnTheBooks(), sold.toSet());
      while (await cards.trySell(sim.hub, card) == 1) {}
      cards.expectNeverTwice();
      await settleShop(sim, [c3]);
      while (await cards.trySell(c3, card) == 1) {}
      cards.expectNeverTwice();
    });

    test('removed in the middle of a hand-over: the codes it never received '
        'are frozen too, none is lost', () async {
      await cards.load(card, 40);
      // The Hub hands Counter 2 its block; the rows never arrive.
      await sim.sync(c2, cutHubBefore: (m) => m.type == SyncMessageType.rows);
      final device = await no(c2);
      expect(await CodeLeases.heldBy(hub(), device), 10);
      expect(await cards.canSell(c2, card), 0, reason: 'it never heard');
      await DeviceRepository(hub()).revoke(device);
      expect(await CodeLeases.frozenWith(hub(), device), 10);
      await expectAllAccountedFor();
      await cards.expectOneOwner([sim.hub, c2, c3]);
    });

    test('removed after it got the rows but before the secrets: it sells '
        'nothing', () async {
      await cards.load(card, 40);
      await sim.sync(c2, cutHubBefore: (m) => m.type == SyncMessageType.answer);
      expect(await cards.canSell(c2, card), 0, reason: 'no secret, no sale');
      expect(await cards.trySell(c2, card), 0);
      await DeviceRepository(hub()).revoke(await no(c2));
      final refused = await sim.sync(c2);
      expect(refused.refused, SyncRefusal.revoked);
      // Nothing to hand in: it is retired at once (app 1.4.3), and a removed
      // device's database takes no sale at all.
      expect(refused.handedIn, isTrue);
      await expectLater(
          cards.trySell(c2, card), throwsA(isA<DatabaseException>()));
      cards.expectNeverTwice();
      await expectAllAccountedFor();
    });

    test('the same phone is added again: what was frozen stays frozen',
        () async {
      await cards.load(card, 40);
      await everybody();
      final device = await no(c2);
      await DeviceRepository(hub()).revoke(device);
      expect(await CodeLeases.frozenWith(hub(), device), 10);
      // A new phone joins: it is handed codes of the pool, not the frozen
      // ones.
      final c4 = await sim.join('Counter 4');
      await settleShop(sim, [c3, c4]);
      expect(await CodeLeases.frozenWith(hub(), device), 10);
      expect(await cards.canSell(c4, card), 10);
      await cards.expectOneOwner([sim.hub, c2, c3, c4]);
      await expectAllAccountedFor();
    });

    test('A RELEASED CODE IS NEVER HANDED OUT AGAIN: it is sold on the main '
        'device only, however empty the other devices run', () async {
      await setSize(4);
      await cards.load(card, 12);
      await everybody();
      final device = await no(c2);
      final other = await no(c3);
      await DeviceRepository(hub()).revoke(device);
      expect(await leases().releaseFrozen(device), 4);
      // The four that were Counter 2's, by the Hub's own note.
      final released = (await SyncStore(hub()).readPrefix(
        CodeLeases.releasedPrefix,
      ))
          .keys
          .map((key) => key.substring(CodeLeases.releasedPrefix.length))
          .toSet();
      expect(released, hasLength(4));

      Future<Set<String>> heldByOther() async => {
            for (final row in await hub().query(
              'voucher_codes',
              columns: ['uuid'],
              where: 'reserved_device_id = ?',
              whereArgs: ['$other'],
            ))
              SyncSchema.uuidText(row['uuid']).replaceAll('-', ''),
          };

      // Counter 3 sells block after block. It gets the four codes that
      // never left the main device — and then nothing, although the main
      // device still has four.
      var sold = 0;
      for (var round = 0; round < 4; round++) {
        while (await cards.trySell(c3, card) == 1) {
          sold++;
        }
        await settleShop(sim, [c3]);
        expect(
          (await heldByOther()).intersection(released),
          isEmpty,
          reason: 'a released code went to another device (round $round)',
        );
      }
      expect(sold, 8);
      expect(await cards.canSell(c3, card), 0);
      expect(await cards.canSell(sim.hub, card), 4);
      // The lost phone had sold one of them: it meets the main device's own
      // sale there, where it is seen — not on Counter 3.
      await cards.sell(c2, card);
      while (await cards.trySell(sim.hub, card) == 1) {}
      await sim.sync(c2);
      expect(cards.soldTwice.length, lessThanOrEqualTo(1));
      for (final sales in cards.soldTwice.values) {
        expect(
          sales.join(' '),
          isNot(contains('Counter 3')),
          reason: 'a double sale never involves a third device',
        );
      }
      await expectAllAccountedFor();
    });
  });

  group('whatever is cut or restarted', () {
    test('the secrets are cut off: the device sells nothing until it has '
        'them', () async {
      await cards.load(card, 40);
      final cut = await sim.sync(
        c2,
        cutHubBefore: (m) => m.type == SyncMessageType.answer,
      );
      expect(cut.cut, isTrue);
      // It owns ten codes by the books and can sell none: no secret.
      expect(await CodeLeases.heldBy(hub(), await no(c2)), 10);
      expect(await cards.canSell(c2, card), 0);
      await sim.sync(c2);
      expect(await cards.canSell(c2, card), 10);
      await cards.sell(c2, card, qty: 10);
      cards.expectNeverTwice();
    });

    test('the main device restarts in the middle of a hand-over', () async {
      await cards.load(card, 40);
      await sim.sync(c2, cutHubBefore: (m) => m.type == SyncMessageType.rows);
      await sim.hub.restart();
      await sim.sync(c3, cutAfter: 2);
      await sim.hub.restart();
      await everybody();
      expect(await cards.canSell(c2, card), 10);
      expect(await cards.canSell(c3, card), 10);
      expect(await cards.canSell(sim.hub, card), 20);
      await cards.expectOneOwner([sim.hub, c2, c3]);
      await expectAllAccountedFor();
    });

    test('a device restarts with its block: it still sells it', () async {
      await cards.load(card, 40);
      await everybody();
      await c2.restart();
      expect(await cards.canSell(c2, card), 10);
      await cards.sell(c2, card, qty: 10);
      await c2.restart();
      await everybody();
      expect((await cards.census())['sold'], 10);
      cards.expectNeverTwice();
    });

    test('A CARD THAT CAME BEFORE ITS LINE, and the main device deletes '
        'the invoice before it comes (lease chaos seed 29135): the card waits '
        'for nothing', () async {
      await cards.load(card, 40);
      await everybody();
      final sold = await cards.sell(sim.hub, card, qty: 2);
      // The line is written once more after its cards (its cost, a product
      // merge): a row travels at its newest entry, so the cards go first.
      await hub().rawUpdate(
        'UPDATE invoice_items SET cost_unit_minor = 4000, '
        "cost_currency_code = 'SYP'",
      );
      // Row by row, until a card is here and its line is not.
      c2.batchLimit = 1;
      Future<bool> cardWaits() async => [
            for (final row in await SyncStore(c2.db).pending())
              SyncSchema.tableOf(row['t']! as int),
          ].contains('voucher_codes');
      for (var i = 0; i < 40 && !await cardWaits(); i++) {
        var came = 0;
        await sim.sync(
          c2,
          cutHubBefore: (m) => m.type == SyncMessageType.rows && ++came > 1,
        );
      }
      expect(await cardWaits(), isTrue, reason: 'the case this is about');
      await hub().delete('invoices');
      c2.batchLimit = 7;
      // (`settleShop`: nothing is stuck, and every row is the main device's.)
      await everybody();
      expect(await SyncStore(c2.db).pendingCount(), 0);
      final codes = await c2.db.query(
        'voucher_codes',
        where: "status = 'SOLD'",
      );
      expect(codes, hasLength(sold.length));
      for (final code in codes) {
        expect(code['invoice_id'], isNull);
        expect(code['invoice_item_id'], isNull);
      }
      cards.expectNeverTwice();
      await cards.expectOneOwner([sim.hub, c2, c3]);
    });

    test('a sale whose upload is cut again and again arrives once', () async {
      await cards.load(card, 40);
      await everybody();
      final sold = await cards.sell(c2, card, qty: 5);
      for (var i = 1; i < 6; i++) {
        await sim.sync(c2, cutClientAfter: i);
        await sim.sync(c2, cutAfter: i);
      }
      await everybody();
      expect(await cards.soldOnTheBooks(), sold.toSet());
      expect((await cards.census())['sold'], 5);
      // The invoice and its cards are together on the Hub.
      final onHub = await hub().rawQuery(
        'SELECT COUNT(*) AS n FROM voucher_codes c '
        'JOIN invoices i ON i.id = c.invoice_id '
        "WHERE c.status = 'SOLD' AND i.invoice_no >= ?",
        [SyncSchema.numberSpan],
      );
      expect(onHub.single['n'], 5);
    });

    test('refill under load: sales and syncs through cut connections',
        () async {
      await setSize(6);
      await cards.load(card, 150);
      var sold = 0;
      for (var round = 0; round < 25; round++) {
        for (final device in [c2, c3]) {
          sold += await cards.trySell(device, card, qty: 1 + round % 3);
          if (round % 2 == 0) await sim.syncThroughCuts(device);
        }
        sold += await cards.trySell(sim.hub, card);
        await cards.expectOneOwner([sim.hub, c2, c3]);
      }
      await settleShop(sim, [c2, c3], cuts: true);
      cards.expectNeverTwice();
      expect(sold, cards.handedOut.length);
      expect(sold, greaterThan(60), reason: 'the counters were kept stocked');
      expect(await cards.soldOnTheBooks(), cards.handedOut.keys.toSet());
      await expectAllAccountedFor();
    });
  });

  group('the main device and codes that are elsewhere', () {
    test('does not void or delete a code another device holds', () async {
      await cards.load(card, 30);
      await everybody();
      final leased = (await hub().rawQuery(
        "SELECT id, batch_id FROM voucher_codes WHERE status = 'AVAILABLE' "
        'AND reserved_device_id = ? LIMIT 1',
        ['${await no(c2)}'],
      ))
          .single;
      final vouchers = VoucherRepository(hub(), sim.hub.cipher);
      await expectLater(
        vouchers.voidCode(leased['id']! as int, reason: 'x'),
        throwsA(isA<CodeElsewhereException>()),
      );
      await expectLater(
        vouchers.deleteUnsoldBatch(leased['batch_id']! as int),
        throwsA(isA<CodeElsewhereException>()),
      );
      // Its own it voids as always.
      final own = (await hub().rawQuery(
        "SELECT id FROM voucher_codes WHERE status = 'AVAILABLE' "
        'AND reserved_device_id = ? LIMIT 1',
        ['${await no(sim.hub)}'],
      ))
          .single['id']! as int;
      expect(await vouchers.voidCode(own, reason: 'damaged'), isTrue);
    });

    test('a card sold on a device and returned to stock on the main device '
        'is the main device\'s — the device does not sell it again', () async {
      await setSize(3);
      await cards.load(card, 12);
      await everybody();
      final sold = await cards.sell(c2, card);
      await everybody();
      final code = (await hub().rawQuery(
        "SELECT id FROM voucher_codes WHERE status = 'SOLD'",
      ))
          .single['id']! as int;
      await VoucherRepository(hub(), sim.hub.cipher)
          .returnToStock(code, reason: 'sold by mistake');
      // The customer handed the card back unused: it is stock again.
      cards.handedOut.remove(sold.single);
      await everybody();
      expect(await cards.sellable(c2), isNot(contains(sold.single)));
      expect(await cards.sellable(sim.hub), contains(sold.single));
      await cards.expectOneOwner([sim.hub, c2, c3]);
      await expectAllAccountedFor();
    });

    test('per-device counts: leased, sold, free', () async {
      await cards.load(card, 40);
      await everybody();
      await cards.sell(c2, card, qty: 3);
      await cards.sell(sim.hub, card, qty: 2);
      await everybody();
      final counts = {
        for (final device in await leases().perDevice())
          device.name: (device.leased, device.sold, device.free, device.frozen),
      };
      expect(counts['Main'], (20, 2, 18, 0));
      expect(counts['Counter 2'], (10, 3, 7, 0));
      expect(counts['Counter 3'], (10, 0, 10, 0));
      await DeviceRepository(hub()).revoke(await no(c3));
      final after = {
        for (final device in await leases().perDevice())
          device.name: (device.removed, device.free, device.frozen),
      };
      expect(after['Counter 3'], (true, 0, 10));
    });

    test('stops sharing: every unsold code is its own again', () async {
      await cards.load(card, 30);
      await everybody();
      expect(await DeviceRepository(hub()).codesElsewhere(), 20);
      await DeviceRepository(hub()).stopBeingHub();
      expect(await cards.canSell(sim.hub, card), 30);
    });
  });

  group('the books disagree (it must never happen — and if it does)', () {
    /// The Hub's row of one code Counter 2 holds is given to [owner],
    /// behind everybody's back.
    Future<int> meddle(String owner) async {
      final code = (await hub().rawQuery(
        "SELECT id FROM voucher_codes WHERE status = 'AVAILABLE' "
        'AND reserved_device_id = ? ORDER BY expiry_at IS NULL, expiry_at, '
        'batch_id, id LIMIT 1',
        ['${await no(c2)}'],
      ))
          .single['id']! as int;
      await hub().update('local_state', {'paused': 1}, where: 'id = 1');
      await hub().update(
        'voucher_codes',
        {'reserved_device_id': owner},
        where: 'id = ?',
        whereArgs: [code],
      );
      await hub().update('local_state', {'paused': 0}, where: 'id = 1');
      return code;
    }

    test('a sale of a code the Hub thinks is its own and unsold is taken',
        () async {
      await setSize(1);
      await cards.load(card, 6);
      await everybody();
      final code = await meddle('${await no(sim.hub)}');
      // No new block at the next sync — else the Hub would hand the very
      // same code to Counter 2 again, and nothing would disagree.
      await setSize(0);
      final sold = await cards.sell(c2, card);
      await everybody();
      final row = (await hub().query(
        'voucher_codes',
        where: 'id = ?',
        whereArgs: [code],
      ))
          .single;
      expect(row['status'], 'SOLD');
      expect(row['reserved_device_id'], '${await no(c2)}');
      expect(await cards.soldOnTheBooks(), sold.toSet());
      expect(await audit(AuditAction.codeLateSale), hasLength(1));
      cards.expectNeverTwice();
    });

    test('a code sold on two devices: the first sale stands on the books, '
        'the owner is told', () async {
      await setSize(1);
      await cards.load(card, 6);
      await everybody();
      final code = await meddle('${await no(sim.hub)}');
      // The Hub sells "its" code; Counter 2 sells the same one.
      await hub().update(
        'voucher_codes',
        {'status': 'SOLD', 'sold_at': 5, 'sold_invoice_no': 77},
        where: 'id = ?',
        whereArgs: [code],
      );
      await cards.sell(c2, card);
      await everybody();
      final row = (await hub().query(
        'voucher_codes',
        where: 'id = ?',
        whereArgs: [code],
      ))
          .single;
      expect(row['sold_invoice_no'], 77, reason: 'the Hub\'s row stands');
      expect(await audit(AuditAction.codeSoldTwice), hasLength(1));
      final items = await ReviewList(hub()).items();
      expect(items.single.action, AuditAction.codeSoldTwice.db);
      expect(items.single.details['device'], await no(c2));
      expect(ReviewList.canRestore(items.single), isFalse);
      await ReviewList(hub()).keep(items.single);
      expect(await ReviewList(hub()).count(), 0);
    });
  });
}
