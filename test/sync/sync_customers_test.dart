import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/repositories/customer_merge_repository.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/hub_change.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'cust_kit.dart';
import 'ops_14d.dart' show HubMoves;
import 'sim_cards.dart';
import 'simulator.dart';

/// THE SAME CUSTOMER ON TWO DEVICES (app 1.4.3), against the simulator: two
/// devices that make the same customer while apart are asked about on the
/// owner's review list; "they are one" merges them — accounts, invoices and
/// the balance go to the one that was here, on EVERY device —, a device
/// that did not know goes on selling to the merged one and the money lands
/// on the kept one, and the merge can be taken back to the minor unit.
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;
  late SimDevice c2;
  late SimDevice c3;

  final now = DateTime.now();
  DateTime ago(int minutes) => now.subtract(Duration(minutes: minutes));

  Database hub() => sim.hub.db;
  List<Database> everywhere() => [hub(), c2.db, c3.db];

  Future<void> settle([List<SimDevice>? devices]) =>
      settleShop(sim, devices ?? [c2, c3]);

  Future<Object> customerOn(Database db, String name, {String? phone}) async =>
      (await uuidOf(db, 'customers', await newCustomer(db, name, phone: phone)))!;

  Future<int> idOf(Database db, Object uuid) async =>
      (await rowByUuid(db, 'customers', uuid))!['id']! as int;

  Future<void> pay(Database db, Object customer, int amount) async {
    await DebtRepository(db).recordPayment(
      customerId: await idOf(db, customer),
      amountMinor: amount,
      currencyCode: 'SYP',
      currencyDecimals: 0,
      baseCode: 'SYP',
      baseDecimals: 0,
    );
  }

  Future<void> expectBalances(Map<Object, int> balances, {String? when}) async {
    for (final db in everywhere()) {
      for (final MapEntry(key: customer, value: owed) in balances.entries) {
        expect(await balanceOf(db, customer), owed, reason: when);
      }
    }
  }

  Future<List<Map<String, Object?>>> twinLines() =>
      auditNotes(hub(), 'SYNC_CUSTOMER_TWIN');

  setUp(() async {
    sim = await Sim.open();
    c2 = await sim.join('Counter 2');
    c3 = await sim.join('Counter 3');
    await insertProduct(hub(), name: 'ADSL 4 Mbps', kind: 'SERVICE');
    await insertProduct(hub(), name: 'Sugar');
    await settle();
  });
  tearDown(() => sim.close());

  group('two devices make the same customer while apart', () {
    test('the same phone number, however it was typed: asked once, on the '
        'review list, nothing merged by itself', () async {
      final here = await customerOn(hub(), 'Ahmad Hasan', phone: '0944123456');
      final there = await customerOn(c2.db, 'Abu Ali', phone: '0944 123 456');
      await settle();

      final lines = await twinLines();
      expect(lines, hasLength(1));
      final details = lines.single['details']! as Map;
      expect(details['row'], uuidHex(there));
      expect(details['other'], uuidHex(here));
      expect(details['customer'], 'Abu Ali');
      expect(details['other_name'], 'Ahmad Hasan');
      expect(details['phone'], '0944 123 456');
      expect(details['by'], 'phone');
      expect(details['device'], 1);
      expect(details['device_name'], 'Counter 2');
      expect(await reviewKinds(hub()), ['SYNC_CUSTOMER_TWIN']);
      for (final db in everywhere()) {
        expect((await rowByUuid(db, 'customers', here))!['is_active'], 1);
        expect((await rowByUuid(db, 'customers', there))!['is_active'], 1);
      }

      // The counter changes its customer afterwards: not asked again.
      final id = await idOf(c2.db, there);
      await CustomerRepository(c2.db).update(
        Customer(id: id, name: 'Abu Ali Hasan', phone: '0944 123 456'),
      );
      await settle();
      expect(await twinLines(), hasLength(1));
    });

    test('the same name while neither has a phone number', () async {
      final here = await customerOn(hub(), 'Ahmad Hasan');
      final there = await customerOn(c3.db, 'ahmad  HASAN');
      await settle();
      final details = (await twinLines()).single['details']! as Map;
      expect(details['row'], uuidHex(there));
      expect(details['other'], uuidHex(here));
      expect(details['by'], 'name');
      expect(details['phone'], isNull);
      expect(details['device'], 2);
    });

    test('not the same: the name of a customer who has a phone number, the '
        'same name with another number, a customer who is switched off',
        () async {
      await customerOn(hub(), 'Samir', phone: '0933000111');
      await customerOn(c2.db, 'Samir');
      await customerOn(c3.db, 'Samir', phone: '0933000222');
      final off = await customerOn(hub(), 'Old Khaled');
      await CustomerRepository(hub()).setActive(await idOf(hub(), off), false);
      await customerOn(c2.db, 'Old Khaled');
      await settle();
      expect(await twinLines(), isEmpty);
      expect(await reviewKinds(hub()), isEmpty);
    });

    test('two counters, neither customer on the main device yet: the one '
        'that arrives second is asked about', () async {
      final first = await customerOn(c2.db, 'Khaled', phone: '0955111222');
      final second = await customerOn(c3.db, 'Khaled', phone: '0955111222');
      expect((await sim.sync(c2)).caughtUp, isTrue);
      expect(await twinLines(), isEmpty);
      await settle();
      final details = (await twinLines()).single['details']! as Map;
      expect(details['row'], uuidHex(second));
      expect(details['other'], uuidHex(first));
    });

    test('a REMOVED device hands in a customer it made: asked about like '
        'any other, and the merge takes its credit sale along', () async {
      final here = await customerOn(hub(), 'Ahmad Hasan', phone: '0944123456');
      await settle();
      final there = await customerOn(c2.db, 'Abu Ali', phone: '0944 123 456');
      await sellTo(c2.db, customerUuid: there, at: ago(20), price: 300, paid: 0);
      expect(await DeviceRepository(hub()).revoke(1, unsent: 3), isTrue);
      final result = await sim.sync(c2);
      expect(result.handedIn, isTrue, reason: '${result.refusal}');

      final details = (await twinLines()).single['details']! as Map;
      expect(details['row'], uuidHex(there));
      expect(details['other'], uuidHex(here));
      expect(details['device'], 1);
      final list = ReviewList(hub());
      final twin = (await list.items())
          .singleWhere((line) => line.action == 'SYNC_CUSTOMER_TWIN');
      expect(await list.restore(twin), ReviewRestore.done);
      await settle([c3]);
      for (final db in [hub(), c3.db]) {
        expect(await balanceOf(db, there), 0);
        expect(await balanceOf(db, here), 300);
      }
    });

    test('a device that made two customers of one name itself is not '
        'asked about them', () async {
      await customerOn(c2.db, 'Mahmoud');
      await customerOn(c2.db, 'Mahmoud');
      await settle();
      expect(await twinLines(), isEmpty);
    });

    test('"they are two people": the line leaves the list, nothing is '
        'merged, and it is not asked again', () async {
      final here = await customerOn(hub(), 'Ahmad Hasan');
      final there = await customerOn(c2.db, 'Ahmad Hasan');
      await settle();
      final list = ReviewList(hub());
      await list.keep((await list.items()).single);
      expect(await reviewKinds(hub()), isEmpty);

      await CustomerRepository(c2.db).update(Customer(
        id: await idOf(c2.db, there),
        name: 'Ahmad Hasan',
        notes: 'the tall one',
      ));
      await settle();
      expect(await twinLines(), hasLength(1));
      expect(await reviewKinds(hub()), isEmpty);
      for (final db in everywhere()) {
        expect((await rowByUuid(db, 'customers', here))!['is_active'], 1);
        expect((await rowByUuid(db, 'customers', there))!['is_active'], 1);
      }
    });
  });

  group('"they are one — merge"', () {
    late Object kept;
    late Object merged;
    late Object account;
    late Object? creditSale;

    /// Ahmad is on the main device and owes 500; Counter 2 made him again
    /// while apart (same phone): an account, a renewal paid in cash, a
    /// sale of 300 on credit.
    setUp(() async {
      kept = await customerOn(hub(), 'Ahmad Hasan', phone: '0944123456');
      await sellTo(hub(), customerUuid: kept, at: ago(50), price: 500, paid: 0);
      merged = await customerOn(c2.db, 'Abu Ali', phone: '0944 123 456');
      final accountId = await newAccount(c2.db, await idOf(c2.db, merged));
      account = (await uuidOf(c2.db, 'customer_accounts', accountId))!;
      await sellTo(c2.db, accountUuid: account, at: ago(40));
      final sale = await sellTo(
        c2.db,
        customerUuid: merged,
        at: ago(30),
        price: 300,
        paid: 0,
      );
      creditSale = await uuidOf(c2.db, 'invoices', sale.id!);
      await settle();
      await expectBalances({kept: 500, merged: 300});
    });

    Future<void> mergeFromList() async {
      final list = ReviewList(hub());
      final item = (await list.items())
          .singleWhere((line) => line.action == 'SYNC_CUSTOMER_TWIN');
      expect(ReviewList.canRestore(item), isTrue);
      expect(await list.restore(item), ReviewRestore.done);
    }

    Future<void> undo() async => CustomerMergeRepository(hub())
        .undo(await idOf(hub(), merged));

    test('one tap: the account, the invoices and the balance are the kept '
        'customer\'s on every device, the merged one owes nothing and is '
        'switched off; audited', () async {
      await mergeFromList();
      expect(await reviewKinds(hub()), isEmpty);
      await settle();

      await expectBalances({kept: 800, merged: 0});
      for (final db in everywhere()) {
        final keptId = await idOf(db, kept);
        expect((await rowByUuid(db, 'customers', merged))!['is_active'], 0);
        expect((await rowByUuid(db, 'customers', kept))!['is_active'], 1);
        expect(
          (await rowByUuid(db, 'customer_accounts', account))!['customer_id'],
          keptId,
        );
        final sale = (await rowByUuid(db, 'invoices', creditSale))!;
        expect(sale['customer_id'], keptId);
        // What the paper printed stays.
        expect(sale['customer_name'], 'Abu Ali');
        // The ledger of the merged customer is its own, and adds up to 0.
        final ledger = await db.query(
          'debt_transactions',
          where: 'customer_id = ?',
          whereArgs: [await idOf(db, merged)],
          orderBy: 'id',
        );
        expect(ledger.map((row) => row['type']), ['DEBT', 'ADJUSTMENT']);
        expect(ledger.last['direction'], -1);
        expect(ledger.last['amount_base_minor'], 300);
      }
      final said = (await auditNotes(hub(), 'CUSTOMER_MERGE')).single;
      final details = said['details']! as Map;
      expect(details['customer'], 'Ahmad Hasan');
      expect(details['other_name'], 'Abu Ali');
      expect(details['amount'], 300);
      expect(details['accounts'], 1);
      expect(details['invoices'], 2);
      final decided = (await auditNotes(hub(), 'REVIEW_DECISION')).single;
      expect((decided['details']! as Map)['decision'], 'restore');
    });

    test('a device that did not know goes on selling to the merged one: '
        'the money lands on the kept one, and nothing stays on the twin',
        () async {
      await mergeFromList();
      // Counter 2 has not heard of it.
      final late = await sellTo(
        c2.db,
        customerUuid: merged,
        at: ago(10),
        price: 200,
        paid: 0,
      );
      await pay(c2.db, merged, 50);
      expect(await balanceOf(c2.db, merged), 450);
      await settle();

      await expectBalances({kept: 950, merged: 0});
      for (final db in everywhere()) {
        expect(
          (await rowByUuid(
            db,
            'invoices',
            await uuidOf(c2.db, 'invoices', late.id!),
          ))!['customer_id'],
          await idOf(db, kept),
        );
        expect((await rowByUuid(db, 'customers', merged))!['is_active'], 0);
      }
      final lines = await auditNotes(hub(), 'CUSTOMER_MERGE');
      expect(lines, hasLength(2));
      final details = lines.last['details']! as Map;
      expect(details['late'], 1);
      expect(details['amount'], 150);
      expect(details['invoices'], 1);
    });

    test('undo gives back both customers exactly — the balances, the '
        'account, the invoices — on every device', () async {
      await mergeFromList();
      await settle();
      await undo();
      await settle();

      await expectBalances({kept: 500, merged: 300});
      for (final db in everywhere()) {
        final mergedId = await idOf(db, merged);
        expect((await rowByUuid(db, 'customers', merged))!['is_active'], 1);
        expect(
          (await rowByUuid(db, 'customer_accounts', account))!['customer_id'],
          mergedId,
        );
        expect(
          (await rowByUuid(db, 'invoices', creditSale))!['customer_id'],
          mergedId,
        );
        // Nothing was rewritten: the pair, and the pair that cancels it.
        final ledger = await db.query(
          'debt_transactions',
          where: 'customer_id = ?',
          whereArgs: [mergedId],
          orderBy: 'id',
        );
        expect(
          ledger.map((row) => row['type']),
          ['DEBT', 'ADJUSTMENT', 'REVERSAL'],
        );
      }
      final said = (await auditNotes(hub(), 'CUSTOMER_MERGE_UNDO')).single;
      expect((said['details']! as Map)['customer'], 'Abu Ali');
      expect((said['details']! as Map)['amount'], 300);
      // A second undo has nothing to take back.
      await expectLater(
        undo(),
        throwsA(isA<CustomerMergeException>().having(
          (e) => e.reason,
          'reason',
          CustomerMergeRefusal.notMerged,
        )),
      );
    });

    test('undo after late arrivals: what arrived for the merged customer '
        'is its own again too', () async {
      await mergeFromList();
      await sellTo(c2.db, customerUuid: merged, at: ago(10), price: 200, paid: 0);
      await pay(c2.db, merged, 50);
      await settle();
      await expectBalances({kept: 950, merged: 0});

      await undo();
      await settle();
      await expectBalances({kept: 500, merged: 450});
    });

    test('undo after a payment was taken from the kept customer: the '
        'payment stays the kept customer\'s, what was moved goes back, and '
        'the two still add up', () async {
      await mergeFromList();
      await settle();
      await pay(c3.db, kept, 600);
      await settle();
      await expectBalances({kept: 200, merged: 0});

      await undo();
      await settle();
      // Ahmad owed 500 and paid 600; Abu Ali owes his 300 again.
      await expectBalances({kept: -100, merged: 300});
    });

    test('merge → undo → merge', () async {
      await mergeFromList();
      await settle();
      await undo();
      await settle();
      await CustomerMergeRepository(hub()).merge(
        keepId: await idOf(hub(), kept),
        mergeId: await idOf(hub(), merged),
      );
      await settle();
      await expectBalances({kept: 800, merged: 0});
      for (final db in everywhere()) {
        expect((await rowByUuid(db, 'customers', merged))!['is_active'], 0);
        expect(
          (await rowByUuid(db, 'customer_accounts', account))!['customer_id'],
          await idOf(db, kept),
        );
      }
      await undo();
      await settle();
      await expectBalances({kept: 500, merged: 300});
    });

    test('the kept customer is merged into a third one later: what still '
        'arrives for the first goes all the way', () async {
      await mergeFromList();
      final third = await customerOn(hub(), 'Ahmad H. (old card)');
      await CustomerMergeRepository(hub()).merge(
        keepId: await idOf(hub(), third),
        mergeId: await idOf(hub(), kept),
      );
      await sellTo(c2.db, customerUuid: merged, at: ago(5), price: 70, paid: 0);
      await settle();
      await expectBalances({third: 870, kept: 0, merged: 0});
      // The first merge is taken back only after the later one.
      await expectLater(
        undo(),
        throwsA(isA<CustomerMergeException>().having(
          (e) => e.reason,
          'reason',
          CustomerMergeRefusal.keptIsMerged,
        )),
      );
    });

    test('the main device is replaced before a counter heard of the merge '
        '(chaos seed 1045): what that counter sold to the merged customer '
        'lands on the kept one once the old main device is back and hands '
        'its state over', () async {
      await mergeFromList();
      // Counter 3 has the merge; Counter 2 never hears of it.
      await settle([c3]);
      await sellTo(c2.db, customerUuid: merged, at: ago(10), price: 700, paid: 0);
      final old = sim.hub;

      // The old main device is away: Counter 2 becomes the main device.
      await HubChange.promote(c2.db, approvedBy: 'Owner');
      sim.hub = c2;
      sim.clients
        ..clear()
        ..add(c3);
      await HubChange.follow(c3.db, await HubMoves.codeOf(c2));
      await settle([c3]);

      // It comes back, is told, hands in and over, and is retired (app
      // 1.4.4).
      expect(await HubMoves.tell(sim, c2, old), isTrue);
      expect(await HubChange.retireReplaced(old.db), isTrue);
      expect((await sim.sync(old)).handedIn, isTrue);
      await settle([c3]);
      expect((await HubChange.state(old.db)).handOverDue, isFalse);

      for (final db in [c2.db, c3.db]) {
        expect(await balanceOf(db, merged), 0, reason: '$db');
        expect(await balanceOf(db, kept), 1500, reason: '$db');
      }
      // The merge can still be taken back on the new main device, exactly.
      await CustomerMergeRepository(c2.db).undo(await idOf(c2.db, merged));
      await settle([c3]);
      for (final db in [c2.db, c3.db]) {
        expect(await balanceOf(db, merged), 1000, reason: '$db');
        expect(await balanceOf(db, kept), 500, reason: '$db');
      }
    });

    test('the main device that merged is lost and a counter that heard of '
        'it is made the main device without a hand-over: the merge is '
        'rebuilt from the audit log — what the counter that never heard sold '
        'lands on the kept one —, and the old main device\'s hand-over later '
        'changes nothing twice', () async {
      await mergeFromList();
      // Counter 3 has the merge (its lines too); Counter 2 never hears of it.
      await settle([c3]);
      await sellTo(c2.db, customerUuid: merged, at: ago(10), price: 700, paid: 0);
      final old = sim.hub;

      // The old main device is lost: Counter 3 becomes the main device.
      await HubChange.promote(c3.db, approvedBy: 'Owner');
      sim.hub = c3;
      sim.clients
        ..clear()
        ..add(c2);
      await HubChange.follow(c2.db, await HubMoves.codeOf(c3));
      await settle([c2]);

      for (final db in [c3.db, c2.db]) {
        expect(await balanceOf(db, merged), 0, reason: 'rebuilt, $db');
        expect(await balanceOf(db, kept), 1500, reason: 'rebuilt, $db');
        expect((await rowByUuid(db, 'customers', merged))!['is_active'], 0);
      }
      // No undo record was made up: the merge is undone once the old main
      // device's record is here.
      final merges = CustomerMergeRepository(c3.db);
      final info = await merges.infoOf(await idOf(c3.db, kept));
      expect(info.absorbed.single.undoable, isFalse);
      await expectLater(
        merges.undo(await idOf(c3.db, merged)),
        throwsA(isA<CustomerMergeException>().having(
          (e) => e.reason,
          'reason',
          CustomerMergeRefusal.notHere,
        )),
      );
      Future<int> entries(Database db) async =>
          (await db.query('debt_transactions')).length;
      final before = await entries(c3.db);

      // It comes back, is told, hands in and over, and is retired (app
      // 1.4.4).
      expect(await HubMoves.tell(sim, c3, old), isTrue);
      expect(await HubChange.retireReplaced(old.db), isTrue);
      expect((await sim.sync(old)).handedIn, isTrue);
      await settle([c2]);
      expect((await HubChange.state(old.db)).handOverDue, isFalse);

      // Nothing changes twice.
      expect(await entries(c3.db), before);
      for (final db in [c3.db, c2.db]) {
        expect(await balanceOf(db, merged), 0, reason: 'handed over, $db');
        expect(await balanceOf(db, kept), 1500, reason: 'handed over, $db');
      }
      expect(
        (await merges.infoOf(await idOf(c3.db, kept))).absorbed.single.undoable,
        isTrue,
      );
      // And now the undo is exact: the 300 and the 700 go back.
      await merges.undo(await idOf(c3.db, merged));
      await settle([c2]);
      for (final db in [c3.db, c2.db]) {
        expect(await balanceOf(db, merged), 1000, reason: 'undone, $db');
        expect(await balanceOf(db, kept), 500, reason: 'undone, $db');
        expect((await rowByUuid(db, 'customers', merged))!['is_active'], 1);
        expect(
          (await rowByUuid(db, 'customer_accounts', account))!['customer_id'],
          await idOf(db, merged),
        );
      }
    });

    test('A COUNTER WHOSE CLOCK RAN AHEAD WHEN IT MADE THE CUSTOMER, and '
        'that never heard of the merge, follows the new main device (chaos '
        'seed 28018): the merged customer stays switched off on every '
        'device, and the owner is asked nothing about it', () async {
      // Counter 2's clock is an hour ahead: what it makes is stamped later
      // than the merge that follows.
      await c2.db.rawUpdate(
        'UPDATE local_state SET clock_offset_ms = 3600000 WHERE id = 1',
      );
      final early = await customerOn(c2.db, 'Abu Clock');
      final here = await customerOn(hub(), 'Abu Clock');
      await settle();
      // Counter 3 becomes the main device, and the owner merges the two
      // there; Counter 2 has not connected since.
      await HubChange.promote(c3.db, approvedBy: 'Owner');
      sim.hub = c3;
      sim.clients
        ..clear()
        ..add(c2);
      await CustomerMergeRepository(c3.db).merge(
        keepId: await idOf(c3.db, here),
        mergeId: await idOf(c3.db, early),
      );
      // (Not a made-up case: the old copy really is the later one.)
      expect(
        (await rowByUuid(c2.db, 'customers', early))!['updated_at']! as int,
        greaterThan(
          (await rowByUuid(c3.db, 'customers', early))!['updated_at']! as int,
        ),
      );

      await HubChange.follow(c2.db, await HubMoves.codeOf(c3));
      await settle([c2]);

      for (final db in [c3.db, c2.db]) {
        expect((await rowByUuid(db, 'customers', early))!['is_active'], 0);
        expect((await rowByUuid(db, 'customers', here))!['is_active'], 1);
      }
      expect(await auditNotes(c3.db, 'SYNC_CONFLICT'), isEmpty);
      // And taking the merge back switches it on again, everywhere.
      await CustomerMergeRepository(c3.db).undo(await idOf(c3.db, early));
      await settle([c2]);
      for (final db in [c3.db, c2.db]) {
        expect((await rowByUuid(db, 'customers', early))!['is_active'], 1);
      }
    });

    test('a counter does not merge customers', () async {
      await expectLater(
        CustomerMergeRepository(c2.db).merge(
          keepId: await idOf(c2.db, kept),
          mergeId: await idOf(c2.db, merged),
        ),
        throwsA(isA<HubOnlyException>()),
      );
      await expectLater(
        CustomerMergeRepository(c2.db).undo(await idOf(c2.db, merged)),
        throwsA(isA<HubOnlyException>()),
      );
      await settle();
      await expectBalances({kept: 500, merged: 300});
    });
  });
}
