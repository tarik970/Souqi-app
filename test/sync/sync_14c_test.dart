import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/correction_claims.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/data/sync/sync_outbox.dart';
import 'package:souqi/data/sync/sync_receiver.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/expense.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'sim_cards.dart';
import 'simulator.dart';

/// WHAT 1.4.2 SETTLED BESIDE THE CARD CODES, against the simulator:
/// number prefixes are the main device's to give, a ledger entry is
/// cancelled once whoever tries, an expense stays its maker's, and the
/// owner's review list.
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;
  late SimDevice c2;
  late SimDevice c3;

  setUp(() async {
    sim = await Sim.open();
    c2 = await sim.join('Counter 2');
    c3 = await sim.join('Counter 3');
  });
  tearDown(() => sim.close());

  Database hub() => sim.hub.db;

  Future<void> settle([List<SimDevice>? devices]) =>
      settleShop(sim, devices ?? [c2, c3]);

  Future<void> pause() => Future<void>.delayed(const Duration(milliseconds: 15));

  int now() => DateTime.now().toUtc().millisecondsSinceEpoch;

  Future<Map<String, Object?>?> byUuid(
    Database db,
    String table,
    Object? uuid,
  ) async {
    final rows = await db.query(table, where: 'uuid = ?', whereArgs: [uuid]);
    return rows.isEmpty ? null : rows.single;
  }

  Future<int> idOn(Database db, String table, Database from, int id) async {
    final uuid = (await from.query(table,
            columns: ['uuid'], where: 'id = ?', whereArgs: [id]))
        .single['uuid'];
    return (await byUuid(db, table, uuid))!['id']! as int;
  }

  Future<List<Map<String, Object?>>> notes(Database db, String action) async => [
        for (final row in await db.query('audit_log',
            where: 'action = ?', whereArgs: [action], orderBy: 'id'))
          {
            ...row,
            'details': row['details'] == null
                ? const <String, Object?>{}
                : (jsonDecode(row['details']! as String) as Map)
                    .cast<String, Object?>(),
          },
      ];

  Future<String> prefixOf(Database db, int deviceNo) async =>
      ((await db.query('devices', where: 'device_no = ?', whereArgs: [deviceNo]))
              .single['prefix'] as String?) ??
          '';

  /// What `ClientRuntime.changePrefix` does, over one connection.
  Future<bool> askPrefix(SimDevice device, String wanted) async {
    final answer = await sim.ask(device, 'prefix', {'prefix': wanted});
    if (answer == null || answer['ok'] != 1) return false;
    await SyncRepository(device.db)
        .setNumberPrefix(answer['prefix']! as String, granted: true);
    return true;
  }

  group('number prefixes are the main device\'s to give', () {
    test('a client does not change its prefix on its own', () async {
      final own = (await c2.identity()).numberPrefix;
      final said = (await notes(c2.db, 'DEVICE_IDENTITY')).length;
      await expectLater(
        SyncRepository(c2.db).setNumberPrefix('K'),
        throwsA(isA<PrefixNeedsHubException>()),
      );
      expect((await c2.identity()).numberPrefix, own);
      // Saving the page with the prefix it has is no change.
      await SyncRepository(c2.db).setNumberPrefix(own);
      expect(await notes(c2.db, 'DEVICE_IDENTITY'), hasLength(said));
    });

    test('it asks while connected: a free prefix is given, written into '
        'the shop\'s list and known to every device', () async {
      expect(await askPrefix(c2, 'k'), isTrue);
      expect((await c2.identity()).numberPrefix, 'K');
      expect(await prefixOf(hub(), 1), 'K');
      final said = (await notes(hub(), 'DEVICE_IDENTITY')).last;
      expect((said['details']! as Map)['number_prefix'], 'K');
      expect((said['details']! as Map)['device_no'], 1);
      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        expect(await prefixOf(db, 1), 'K');
      }
      // No prefix at all is always free.
      expect(await askPrefix(c2, ''), isTrue);
      expect((await c2.identity()).numberPrefix, '');
      expect(await prefixOf(hub(), 1), '');
    });

    test('a prefix another device uses is refused — the main device\'s '
        'own, a counter\'s, and a removed device\'s', () async {
      expect(await askPrefix(c2, 'K'), isTrue);
      await SyncRepository(hub()).setNumberPrefix('M');
      final before = (await c3.identity()).numberPrefix;

      var answer = await sim.ask(c3, 'prefix', {'prefix': 'K'});
      expect(answer, containsPair('ok', 0));
      expect(answer, containsPair('why', 'taken'));
      expect(await askPrefix(c3, 'M'), isFalse);
      expect((await c3.identity()).numberPrefix, before);
      expect(await prefixOf(hub(), 2), before);

      // Counter 2 is removed: its papers are still in the books under K.
      expect(await DeviceRepository(hub()).revoke(1), isTrue);
      answer = await sim.ask(c3, 'prefix', {'prefix': 'K'});
      expect(answer, containsPair('ok', 0));

      // And the main device does not take a counter's either.
      await expectLater(
        SyncRepository(hub()).setNumberPrefix(before.isEmpty ? 'K' : before),
        throwsA(isA<PrefixTakenException>()),
      );
      await expectLater(
        SyncRepository(hub()).setNumberPrefix('K'),
        throwsA(isA<PrefixTakenException>()),
      );
      expect((await sim.hub.identity()).numberPrefix, 'M');
    });

    test('a prefix that is on another device\'s papers is refused even '
        'when that device has moved on to another one', () async {
      final ahmad = await insertCustomer(hub());
      await settle();
      expect(await askPrefix(c2, 'K'), isTrue);
      final receipt = await DebtRepository(c2.db).recordPayment(
        customerId: await idOn(c2.db, 'customers', hub(), ahmad),
        amountMinor: 500,
        currencyCode: 'SYP',
        currencyDecimals: 0,
        baseCode: 'SYP',
        baseDecimals: 0,
      );
      expect(
        (await c2.db.query('debt_transactions',
                where: 'id = ?', whereArgs: [receipt.id]))
            .single['series_prefix'],
        'K',
      );
      expect(await askPrefix(c2, 'L'), isTrue);
      await settle();
      expect(await prefixOf(hub(), 1), 'L');

      // K-… is a paper of Counter 2: Counter 3 never numbers with K.
      expect(await askPrefix(c3, 'K'), isFalse);
      await expectLater(
        SyncRepository(hub()).setNumberPrefix('K'),
        throwsA(isA<PrefixTakenException>()),
      );
      // Counter 2 itself may go back to it: the papers are its own.
      expect(await askPrefix(c2, 'K'), isTrue);
    });

    test('two devices that each chose the same prefix on their own (app '
        '1.4.1) while apart: the first to connect keeps it, the other is '
        'given its own back — never two with one prefix', () async {
      final third = (await c3.identity()).numberPrefix;
      // What 1.4.1 let each of them do.
      await SyncRepository(c2.db).setNumberPrefix('Q', granted: true);
      await SyncRepository(c3.db).setNumberPrefix('Q', granted: true);

      expect((await sim.sync(c3)).caughtUp, isTrue);
      expect((await c3.identity()).numberPrefix, 'Q');
      expect(await prefixOf(hub(), 2), 'Q');

      expect((await sim.sync(c2)).caughtUp, isTrue);
      expect((await c2.identity()).numberPrefix, isNot('Q'),
          reason: 'the main device told it which prefix is its own');
      expect((await c2.identity()).numberPrefix, await prefixOf(hub(), 1));
      await settle();
      final all = [
        for (final row in await hub().query('devices')) row['prefix'] ?? '',
      ];
      expect(all.where((p) => p == 'Q'), hasLength(1));
      expect(all.toSet(), hasLength(all.length), reason: '$all ($third)');
    });

    test('whatever the device says at its greeting, it never gets a prefix '
        'another device has', () async {
      expect(await askPrefix(c2, 'K'), isTrue);
      // A device that says K (an old backup, a tampered phone).
      await SyncRepository(c3.db).setNumberPrefix('K', granted: true);
      final listed = await prefixOf(hub(), 2);
      expect((await sim.sync(c3)).caughtUp, isTrue);
      expect((await c3.identity()).numberPrefix, listed);
      expect(await prefixOf(hub(), 2), listed);
      expect(await prefixOf(hub(), 1), 'K');
    });
  });

  group('a ledger entry is cancelled once', () {
    late int ahmad;
    late Object? ahmadUuid;

    Future<DebtEntry> pay(SimDevice device, [int amount = 1000]) async =>
        DebtRepository(device.db).recordPayment(
          customerId: (await byUuid(device.db, 'customers', ahmadUuid))!['id']!
              as int,
          amountMinor: amount,
          currencyCode: 'SYP',
          currencyDecimals: 0,
          baseCode: 'SYP',
          baseDecimals: 0,
        );

    Future<int> balance(Database db) async => ((await db.rawQuery(
          'SELECT COALESCE(SUM(d.direction * d.amount_base_minor), 0) AS b '
          'FROM debt_transactions d JOIN customers c ON c.id = d.customer_id '
          'WHERE c.uuid = ?',
          [ahmadUuid],
        ))
            .first['b']! as int);

    /// The entry [uuid] as [device] knows it.
    Future<int> entryOn(SimDevice device, String uuid) async =>
        (await byUuid(
          device.db,
          'debt_transactions',
          SyncSchema.uuidFromText(uuid),
        ))!['id']! as int;

    /// What `ClientRuntime.claim` does, over one connection.
    Future<Map<String, Object?>?> claim(SimDevice device, String uuid) async {
      final answer = await sim.ask(
        device,
        'claim',
        {'kind': CorrectionClaims.debt, 'uuid': uuid},
        true,
      );
      if (answer != null && answer['ok'] == 1) {
        await CorrectionClaims.take(device.db, CorrectionClaims.debt, uuid);
      }
      return answer;
    }

    setUp(() async {
      ahmad = await insertCustomer(hub());
      ahmadUuid = (await hub().query('customers')).single['uuid'];
      await settle();
    });

    test('an entry the main device has is cancelled only with its yes — '
        'asked for over the connection; one it has not seen, at once',
        () async {
      final debts = DebtRepository(c2.db);
      final sent = await pay(c2);
      await settle();
      final fresh = await pay(c2);
      expect(await debts.needsClaim(fresh.id), isNull);
      await debts.reverse(fresh.id, reason: 'typed twice');

      final uuid = await debts.needsClaim(sent.id);
      expect(uuid, isNotNull);
      await expectLater(
        debts.reverse(sent.id, reason: 'x'),
        throwsA(isA<HubOnlyException>()
            .having((e) => e.reason, 'reason', HubOnlyReason.needsHub)),
      );
      expect(await claim(c2, uuid!), containsPair('ok', 1));
      // With the yes it is the device's to cancel, connected or not.
      await debts.reverse(sent.id, reason: 'wrong customer');
      expect(await CorrectionClaims.holds(c2.db, CorrectionClaims.debt, uuid),
          isFalse, reason: 'the claim has done its work');
      await settle();
      expect(await CorrectionClaims.holder(hub(), CorrectionClaims.debt, uuid),
          isNull);
      for (final db in [hub(), c2.db, c3.db]) {
        expect(await balance(db), 0);
        expect(await db.query('debt_transactions'), hasLength(4));
      }
      expect(ahmad, isPositive);
    });

    test('two devices at the same entry: the second is told who is at it, '
        'and so is the main device', () async {
      final sent = await pay(c2);
      await settle();
      final uuid = (await DebtRepository(c2.db).needsClaim(sent.id))!;
      expect(await claim(c2, uuid), containsPair('ok', 1));

      final second = await claim(c3, uuid);
      expect(second, containsPair('ok', 0));
      expect(second, containsPair('why', 'held'));
      expect(second, containsPair('by', 'Counter 2'));
      final onThree = await entryOn(c3, uuid);
      await expectLater(
        DebtRepository(c3.db).reverse(onThree, reason: 'me too'),
        throwsA(isA<HubOnlyException>()
            .having((e) => e.reason, 'reason', HubOnlyReason.needsHub)),
      );
      // The main device's own owner is told the same.
      final onHub = await entryOn(sim.hub, uuid);
      expect(await DebtRepository(hub()).clientRefusal(onHub),
          HubOnlyReason.beingCorrected);
      await expectLater(
        DebtRepository(hub()).reverse(onHub, reason: 'and me'),
        throwsA(isA<HubOnlyException>()
            .having((e) => e.reason, 'reason', HubOnlyReason.beingCorrected)),
      );

      await DebtRepository(c2.db).reverse(sent.id, reason: 'wrong customer');
      await settle();
      // Cancelled: nobody is asked twice.
      final late = await claim(c3, uuid);
      expect(late, containsPair('ok', 0));
      expect(late, containsPair('why', 'done'));
      for (final db in [hub(), c2.db, c3.db]) {
        expect(await balance(db), 0);
        expect(
          await db.query('debt_transactions', where: 'reverses_id IS NOT NULL'),
          hasLength(1),
        );
      }
    });

    test('the cashier cancels after all: the entry is free again', () async {
      final sent = await pay(c2);
      await settle();
      final uuid = (await DebtRepository(c2.db).needsClaim(sent.id))!;
      expect(await claim(c2, uuid), containsPair('ok', 1));
      // `ClientRuntime.release`.
      await CorrectionClaims.done(c2.db, CorrectionClaims.debt, uuid);
      await sim.ask(c2, 'release', {'kind': CorrectionClaims.debt, 'uuid': uuid});
      expect(await CorrectionClaims.holder(hub(), CorrectionClaims.debt, uuid),
          isNull);
      expect(await claim(c3, uuid), containsPair('ok', 1));
      await DebtRepository(c3.db)
          .reverse(await entryOn(c3, uuid), reason: 'bounced');
      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        expect(await balance(db), 0);
      }
    });

    test('a claim never outlives its device: the app is killed, the '
        '"let go" is lost, the device is removed — never a clock', () async {
      final sent = await pay(c2);
      final other = await pay(c2, 300);
      await settle();
      final uuid = (await DebtRepository(c2.db).needsClaim(sent.id))!;
      final uuid2 = (await DebtRepository(c2.db).needsClaim(other.id))!;
      expect(await claim(c2, uuid), containsPair('ok', 1));
      // The app dies with the dialog open: at its next start it holds
      // nothing, and says so in its next greeting.
      await c2.restart();
      expect(await CorrectionClaims.held(c2.db), isEmpty);
      expect(await CorrectionClaims.holder(hub(), CorrectionClaims.debt, uuid),
          1, reason: 'until the device has been heard from');
      expect((await sim.sync(c2)).caughtUp, isTrue);
      expect(await CorrectionClaims.holder(hub(), CorrectionClaims.debt, uuid),
          isNull);

      // "Let go" that never arrives: the next greeting says it.
      expect(await claim(c2, uuid2), containsPair('ok', 1));
      await CorrectionClaims.done(c2.db, CorrectionClaims.debt, uuid2);
      expect((await sim.sync(c2)).caughtUp, isTrue);
      expect(await CorrectionClaims.holder(hub(), CorrectionClaims.debt, uuid2),
          isNull);

      // A device that is removed with a claim in its hand.
      expect(await claim(c2, uuid), containsPair('ok', 1));
      expect(await DeviceRepository(hub()).revoke(1), isTrue);
      expect(await CorrectionClaims.holder(hub(), CorrectionClaims.debt, uuid),
          isNull);
      expect(await claim(c3, uuid), containsPair('ok', 1));
    });

    test('a claim that is held through a greeting stays held', () async {
      final sent = await pay(c2);
      await settle();
      final uuid = (await DebtRepository(c2.db).needsClaim(sent.id))!;
      expect(await claim(c2, uuid), containsPair('ok', 1));
      // The connection drops and comes back while the dialog is open.
      expect((await sim.sync(c2)).caughtUp, isTrue);
      expect(await CorrectionClaims.holder(hub(), CorrectionClaims.debt, uuid),
          1);
      expect(await claim(c3, uuid), containsPair('why', 'held'));
    });

    test('THE ANSWER TO AN UPLOAD IS LOST: the main device has the entry, '
        'its maker still thinks it its own and may cancel it offline — so '
        'until the maker has been heard from, nobody else is given it',
        () async {
      final made = await pay(c2);
      // It arrives; Counter 2 never hears that it did.
      await sim.deliver(c2, await sim.nextBatch(c2));
      final uuid = SyncSchema.uuidText(
        (await c2.db.query('debt_transactions',
                where: 'id = ?', whereArgs: [made.id]))
            .single['uuid'],
      );
      expect(await DebtRepository(c2.db).needsClaim(made.id), isNull,
          reason: 'its own, as far as it knows');
      expect((await sim.sync(c3)).caughtUp, isTrue);

      final refused = await claim(c3, uuid);
      expect(refused, containsPair('ok', 0));
      expect(refused, containsPair('why', 'held'));
      expect(refused, containsPair('by', 'Counter 2'));
      final onHub = await entryOn(sim.hub, uuid);
      expect(await DebtRepository(hub()).clientRefusal(onHub),
          HubOnlyReason.beingCorrected);
      await expectLater(
        DebtRepository(hub()).reverse(onHub, reason: 'x'),
        throwsA(isA<HubOnlyException>()
            .having((e) => e.reason, 'reason', HubOnlyReason.beingCorrected)),
      );
      // An older entry of Counter 2's waits with it: the main device
      // cannot know which of them the device is sure of.

      // Counter 2 does cancel it, offline, without asking anybody.
      await DebtRepository(c2.db).reverse(made.id, reason: 'typed twice');
      await settle();
      expect(await claim(c3, uuid), containsPair('why', 'done'));
      for (final device in [sim.hub, c2, c3]) {
        expect(await balance(device.db), 0, reason: device.name);
        expect(
          await device.db
              .query('debt_transactions', where: 'reverses_id IS NOT NULL'),
          hasLength(1),
          reason: device.name,
        );
      }
      expect(await notes(hub(), 'SYNC_DROPPED'), isEmpty);
    });

    test('…and once the maker has been heard from, the entry is anybody\'s '
        'to cancel — with the main device\'s yes', () async {
      final made = await pay(c2);
      await sim.deliver(c2, await sim.nextBatch(c2));
      final uuid = SyncSchema.uuidText(
        (await c2.db.query('debt_transactions',
                where: 'id = ?', whereArgs: [made.id]))
            .single['uuid'],
      );
      expect((await sim.sync(c3)).caughtUp, isTrue);
      expect(await claim(c3, uuid), containsPair('why', 'held'));

      expect((await sim.sync(c2)).caughtUp, isTrue);
      expect(await DebtRepository(c2.db).needsClaim(made.id), uuid,
          reason: 'now it knows the main device has it');
      final onHub = await entryOn(sim.hub, uuid);
      expect(await DebtRepository(hub()).clientRefusal(onHub), isNull);
      expect(await claim(c3, uuid), containsPair('ok', 1));
      await DebtRepository(c3.db)
          .reverse(await entryOn(c3, uuid), reason: 'bounced');
      await settle();
      for (final device in [sim.hub, c2, c3]) {
        expect(await balance(device.db), 0, reason: device.name);
      }
    });

    test('a removed device holds nothing back: its entries are the '
        'shop\'s to cancel', () async {
      final made = await pay(c2);
      await sim.deliver(c2, await sim.nextBatch(c2));
      final uuid = SyncSchema.uuidText(
        (await c2.db.query('debt_transactions',
                where: 'id = ?', whereArgs: [made.id]))
            .single['uuid'],
      );
      expect((await sim.sync(c3)).caughtUp, isTrue);
      expect(await claim(c3, uuid), containsPair('why', 'held'));
      expect(await DeviceRepository(hub()).revoke(1), isTrue);
      expect(
        await DebtRepository(hub())
            .clientRefusal(await entryOn(sim.hub, uuid)),
        isNull,
      );
      expect(await claim(c3, uuid), containsPair('ok', 1));
    });

    test('IF TWO REVERSALS OF ONE ENTRY EVER MEET all the same: the first '
        'stands; the second device\'s own stays there in its place — a '
        'ledger entry is never deleted — and is not sent again. Nothing '
        'waits, one reversal everywhere, every balance agrees', () async {
      final sent = await pay(c2);
      await settle();
      final uuid = (await DebtRepository(c2.db).needsClaim(sent.id))!;
      // Behind the rules' back: both believe they may.
      await CorrectionClaims.take(c2.db, CorrectionClaims.debt, uuid);
      await CorrectionClaims.take(c3.db, CorrectionClaims.debt, uuid);
      await DebtRepository(c2.db).reverse(sent.id, reason: 'mine');
      await DebtRepository(c3.db)
          .reverse(await entryOn(c3, uuid), reason: 'no, mine');

      expect((await sim.sync(c3)).caughtUp, isTrue);
      for (var round = 0; round < 3; round++) {
        final second = await sim.sync(c2);
        expect(second.caughtUp, isTrue);
        expect(second.stuck, isEmpty, reason: 'never left waiting');
        expect((await sim.sync(c3)).stuck, isEmpty);
      }
      expect(await SyncOutbox(c2.db).isEmpty, isTrue);
      expect(await SyncReceiver.waitingCount(hub(), 1), 0);
      final standing = (await hub()
              .query('debt_transactions', where: 'reverses_id IS NOT NULL'))
          .single;
      expect(standing['note'], contains('no, mine'));
      for (final device in [sim.hub, c2, c3]) {
        final reversals = await device.db
            .query('debt_transactions', where: 'reverses_id IS NOT NULL');
        expect(reversals, hasLength(1), reason: device.name);
        if (device != c2) expect(reversals.single['uuid'], standing['uuid']);
        expect(reversals.single['amount_base_minor'],
            standing['amount_base_minor']);
        expect(await balance(device.db), 0, reason: device.name);
        expect(await device.db.query('debt_transactions'), hasLength(2),
            reason: device.name);
      }
      final dropped = (await notes(hub(), 'SYNC_DROPPED'))
          .where((n) => (n['details']! as Map)['here'] != 1)
          .single;
      expect((dropped['details']! as Map)['table'], 'debt_transactions');
      expect((dropped['details']! as Map)['device_name'], 'Counter 2');
      // Counter 2 knows what became of its own.
      expect(
        (await notes(c2.db, 'SYNC_DROPPED'))
            .where((n) => (n['details']! as Map)['here'] == 1),
        isNotEmpty,
      );
      // And the shop goes on: the next entries travel as ever.
      await pay(c2, 250);
      await pay(c3, 250);
      expect((await sim.sync(c2)).stuck, isEmpty);
      expect((await sim.sync(c3)).stuck, isEmpty);
      expect((await sim.sync(c2)).stuck, isEmpty);
      for (final device in [sim.hub, c2, c3]) {
        expect(await balance(device.db), -500, reason: device.name);
      }
    });
  });

  group('an expense stays its maker\'s', () {
    late int category;

    ExpenseDraft draft(int categoryId, int amount, {String? note}) =>
        ExpenseDraft(
          categoryId: categoryId,
          amountMinor: amount,
          currencyCode: 'SYP',
          spentAt: DateTime.now(),
          note: note,
        );

    Future<int> total(Database db, int? deviceNo) async =>
        (await ExpenseRepository(db).totals(
          from: DateTime.now().subtract(const Duration(days: 1)),
          to: DateTime.now().add(const Duration(days: 1)),
          deviceNo: deviceNo,
        ))
            .totalBaseMinor;

    setUp(() async {
      category = await hub().insert(
        'expense_categories',
        {'name': 'Bread', 'created_at': now()},
      );
      await settle();
    });

    test('edited on the main device: still Counter 2\'s under the device '
        'filter, on every device; the audit log says who edited it',
        () async {
      final onTwo = await idOn(c2.db, 'expense_categories', hub(), category);
      final id = await ExpenseRepository(c2.db).add(draft(onTwo, 300));
      await settle();
      expect(await total(hub(), 1), 300);
      expect(await total(hub(), 0), 0);

      final onHub = await idOn(hub(), 'expenses', c2.db, id);
      await ExpenseRepository(hub()).update(
        onHub,
        draft(category, 450, note: 'the receipt said 450'),
        categoryLabel: 'Bread',
      );
      expect(
        (await hub().query('expenses')).single['device_id'],
        '1',
        reason: 'the stamp of the device that recorded it',
      );
      expect(await total(hub(), 1), 450);
      expect(await total(hub(), 0), 0);
      final edit = (await notes(hub(), 'EXPENSE_EDIT')).single;
      expect(edit['device_id'], '0', reason: 'who edited: the main device');
      expect((edit['details']! as Map)['recorded_on'], 1);
      expect((edit['details']! as Map)['was'], 300);

      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        final row = (await db.query('expenses')).single;
        expect(row['amount_minor'], 450);
        expect(row['note'], 'the receipt said 450');
        expect(row['device_id'], '1');
        expect(await total(db, 1), 450);
        expect(await total(db, 0), 0);
        expect(await total(db, 2), 0);
        expect(await total(db, null), 450);
      }
    });

    test('edited on another counter, and by two devices at once: still '
        'its maker\'s', () async {
      final onTwo = await idOn(c2.db, 'expense_categories', hub(), category);
      final id = await ExpenseRepository(c2.db).add(draft(onTwo, 300));
      await settle();
      final onThree = await idOn(c3.db, 'expenses', c2.db, id);
      await ExpenseRepository(c3.db).update(
        onThree,
        draft(
          await idOn(c3.db, 'expense_categories', hub(), category),
          320,
        ),
        categoryLabel: 'Bread',
      );
      expect((await c3.db.query('expenses')).single['device_id'], '1');
      final edit = (await notes(c3.db, 'EXPENSE_EDIT')).single;
      expect(edit['device_id'], '2');
      expect((edit['details']! as Map)['recorded_on'], 1);
      // Meanwhile the main device changes the note of the same expense.
      await pause();
      await ExpenseRepository(hub()).update(
        await idOn(hub(), 'expenses', c2.db, id),
        draft(category, 300, note: 'two loaves'),
        categoryLabel: 'Bread',
      );
      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        final row = (await db.query('expenses')).single;
        expect(row['device_id'], '1');
        expect(row['note'], 'two loaves');
        expect(await total(db, 1), row['amount_base_minor']);
        expect(await total(db, 0), 0);
        expect(await total(db, 2), 0);
      }
    });

    test('its own maker edits it: nothing to note', () async {
      final id = await ExpenseRepository(hub()).add(draft(category, 300));
      await ExpenseRepository(hub())
          .update(id, draft(category, 310), categoryLabel: 'Bread');
      final edit = (await notes(hub(), 'EXPENSE_EDIT')).single;
      expect((edit['details']! as Map).containsKey('recorded_on'), isFalse);
      expect((await hub().query('expenses')).single['device_id'], '0');
    });
  });

  group('the owner\'s review list', () {
    late int tea;
    late Object? teaUuid;

    ReviewList list() => ReviewList(hub());

    setUp(() async {
      tea = await insertProduct(hub(), name: 'Tea');
      teaUuid = (await hub().query('products')).single['uuid'];
      await settle();
    });

    test('a price that lost: shown with the device, kept with one tap — '
        'the decision is in every device\'s audit log', () async {
      expect(await list().count(), 0);
      await c2.db.update('products', {'price_minor': 2000},
          where: 'uuid = ?', whereArgs: [teaUuid]);
      await pause();
      await hub().update('products', {'price_minor': 3000},
          where: 'id = ?', whereArgs: [tea]);
      await settle();
      expect(await list().count(), 1);
      final item = (await list().items()).single;
      expect(item.action, AuditAction.syncConflict.db);
      expect(item.details['device'], 1);
      expect(item.details['device_name'], 'Counter 2');
      expect((item.details['lost']! as Map)['price_minor'], 2000);
      expect(ReviewList.canRestore(item), isTrue);
      // The list is the main device's: a counter has none.
      expect(await ReviewList(c2.db).count(), 0);

      await list().keep(item, approvedBy: 'Owner');
      expect(await list().count(), 0);
      expect((await hub().query('products')).single['price_minor'], 3000);
      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        final decided = (await notes(db, 'REVIEW_DECISION')).single;
        expect((decided['details']! as Map)['decision'], 'keep');
        expect((decided['details']! as Map)['about'], 'SYNC_CONFLICT');
        expect((decided['details']! as Map)['device_name'], 'Counter 2');
      }
    });

    test('a price that lost is put back with one tap, on every device',
        () async {
      await c2.db.update(
        'products',
        {'price_minor': 2000, 'name': 'Green tea', 'name_norm': 'green tea'},
        where: 'uuid = ?',
        whereArgs: [teaUuid],
      );
      await pause();
      await hub().update(
        'products',
        {'price_minor': 3000, 'name': 'Black tea', 'name_norm': 'black tea'},
        where: 'id = ?',
        whereArgs: [tea],
      );
      await settle();
      final item = (await list().items()).single;
      expect(await list().restore(item, approvedBy: 'Owner'),
          ReviewRestore.done);
      expect(await list().count(), 0);
      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        final row = (await db.query('products')).single;
        expect(row['price_minor'], 2000);
        expect(row['name'], 'Green tea');
      }
      expect(await list().count(), 0, reason: 'putting back is no conflict');
      expect(
        ((await notes(hub(), 'REVIEW_DECISION')).single['details']!
            as Map)['decision'],
        'restore',
      );
    });

    test('a conflict a counter settled itself (the main device\'s value '
        'lost there) reaches the list too', () async {
      await hub().update('products', {'cost_minor': 300},
          where: 'id = ?', whereArgs: [tea]);
      await pause();
      await c2.db.update('products', {'cost_minor': 350},
          where: 'uuid = ?', whereArgs: [teaUuid]);
      await settle();
      final items = await list().items();
      expect(items, hasLength(1));
      expect(items.single.details['device'], 1);
      expect((items.single.details['lost']! as Map)['cost_minor'], 300);
      expect(await list().restore(items.single), ReviewRestore.done);
      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        expect((await db.query('products')).single['cost_minor'], 300);
      }
    });

    test('two products with one barcode: the one that went without takes '
        'it with one tap', () async {
      await hub().update('products', {'barcode': '6280001'},
          where: 'id = ?', whereArgs: [tea]);
      final mine = await c2.db.insert('products', {
        'name': 'Counter\'s biscuit',
        'name_norm': 'counter\'s biscuit',
        'barcode': '6280001',
        'kind': 'GOODS',
        'price_minor': 500,
        'currency_code': 'SYP',
        'created_at': now(),
        'updated_at': now(),
      });
      final mineUuid = (await c2.db.query('products',
              where: 'id = ?', whereArgs: [mine]))
          .single['uuid'];
      await settle();
      expect((await byUuid(hub(), 'products', mineUuid))!['barcode'], isNull);
      final item = (await list().items()).single;
      expect(item.action, AuditAction.syncDuplicate.db);
      expect(item.details['device'], 1);
      expect(item.details['column'], 'barcode');
      expect(item.details['value'], '6280001');
      expect(await list().restore(item), ReviewRestore.done);
      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        expect((await byUuid(db, 'products', mineUuid))!['barcode'], '6280001');
        expect((await byUuid(db, 'products', teaUuid))!['barcode'], isNull);
      }
      expect(await list().count(), 0);
    });

    test('credit over the limit from two devices: shown, kept — there is '
        'nothing to put back', () async {
      final ahmad = await insertCustomer(hub());
      await hub().update('customers', {'credit_limit_base_minor': 1000},
          where: 'id = ?', whereArgs: [ahmad]);
      await settle();
      Future<void> sell(SimDevice device) => device.db.transaction((txn) async {
            await txn.rawUpdate("UPDATE counters SET value = value + 1 "
                "WHERE name = 'invoice_no'");
            final no = (await txn.query('counters',
                    where: "name = 'invoice_no'"))
                .single['value']! as int;
            final customer = (await txn.query('customers')).single['id'];
            final invoice =
                await insertInvoice(txn, invoiceNo: no, subtotalMinor: 700);
            await txn.update('invoices', {'customer_id': customer},
                where: 'id = ?', whereArgs: [invoice]);
            await txn.insert('debt_transactions', {
              'customer_id': customer,
              'type': 'DEBT',
              'direction': 1,
              'amount_base_minor': 700,
              'invoice_id': invoice,
              'invoice_no': no,
              'created_at': now(),
              'recorded_at': now(),
            });
          });
      await sell(c2);
      await sell(c3);
      await settle();
      final item = (await list().items()).single;
      expect(item.action, AuditAction.syncOverLimit.db);
      expect(item.details['customer'], 'Ahmad');
      expect(item.details['device'], isA<int>());
      expect(ReviewList.canRestore(item), isFalse);
      expect(await list().restore(item), ReviewRestore.notPossible);
      expect(await list().count(), 1);
      await list().keep(item);
      expect(await list().count(), 0);
    });

    test('a product deleted on one device and sold on another: kept, '
        'switched off, on the list — one tap puts it on sale again',
        () async {
      // Counter 3 sells tea; Counter 2 — which cannot know — deletes it.
      await c3.db.transaction((txn) async {
        await txn.rawUpdate("UPDATE counters SET value = value + 1 "
            "WHERE name = 'invoice_no'");
        final no = (await txn.query('counters', where: "name = 'invoice_no'"))
            .single['value']! as int;
        final invoice = await insertInvoice(txn, invoiceNo: no);
        await insertInvoiceItem(
          txn,
          invoiceId: invoice,
          productId: (await txn.query('products')).single['id']! as int,
        );
      });
      expect((await sim.sync(c3)).caughtUp, isTrue);
      await c2.db.delete('products', where: 'uuid = ?', whereArgs: [teaUuid]);
      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        final row = (await byUuid(db, 'products', teaUuid))!;
        expect(row['is_active'], 0, reason: 'kept, and off sale');
      }
      final item = (await list().items()).single;
      expect(item.action, AuditAction.syncProductKept.db);
      expect(item.details['device'], 1);
      expect(item.productName, 'Tea');
      expect(await list().restore(item), ReviewRestore.done);
      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        expect((await byUuid(db, 'products', teaUuid))!['is_active'], 1);
      }
      expect(await list().count(), 0);
    });

    test('a product deleted on the main device and sold on a counter '
        'meanwhile: the sale stands, the owner sees it', () async {
      await c2.db.transaction((txn) async {
        await txn.rawUpdate("UPDATE counters SET value = value + 1 "
            "WHERE name = 'invoice_no'");
        final no = (await txn.query('counters', where: "name = 'invoice_no'"))
            .single['value']! as int;
        final invoice = await insertInvoice(txn, invoiceNo: no);
        await insertInvoiceItem(
          txn,
          invoiceId: invoice,
          productId: (await txn.query('products')).single['id']! as int,
        );
      });
      await hub().delete('products', where: 'id = ?', whereArgs: [tea]);
      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        expect(await db.query('products'), isEmpty);
        expect(await db.query('invoice_items'), hasLength(1));
      }
      final item = (await list().items()).single;
      expect(item.action, AuditAction.syncSoldDeleted.db);
      expect(item.details['device'], 1);
      // Since app 1.4.3 the owner can bring the product back from here
      // (`ProductRevival`, test/sync/sync_products_test.dart).
      expect(ReviewList.canRestore(item), isTrue);
      await list().keep(item);
      expect(await list().count(), 0);
    });

    test('"sell anyway" on a counter that could not see the main device: '
        'on the list when its log arrives', () async {
      await AuditRepository(c2.db).log(
        AuditAction.hubAbsenceExtend,
        entityType: 'device',
        details: {'days': 9, 'approved_by': 'Owner'},
      );
      expect(await list().count(), 0);
      await settle();
      final item = (await list().items()).single;
      expect(item.action, AuditAction.hubAbsenceExtend.db);
      expect(item.details['device'], 1);
      expect(item.details['device_name'], 'Counter 2');
      expect(ReviewList.canRestore(item), isFalse);
      await list().keep(item);
      expect(await list().count(), 0);
      // A line that is settled does not come back with the next sync.
      await settle();
      expect(await list().count(), 0);
    });

    test('the badge counts what waits; a line whose day was deleted '
        'leaves the list', () async {
      for (final price in [2000, 2100]) {
        await c2.db.update('products', {'price_minor': price},
            where: 'uuid = ?', whereArgs: [teaUuid]);
        await pause();
        await hub().update('products', {'price_minor': price + 5},
            where: 'id = ?', whereArgs: [tea]);
        await settle();
      }
      expect(await list().count(), 2);
      final items = await list().items();
      expect(items.first.id, greaterThan(items.last.id), reason: 'newest first');
      await emptyAuditLog(hub(),
          where: 'id = ?', whereArgs: [items.last.id]);
      expect(await list().items(), hasLength(1));
      expect(await list().count(), 1);
      // The main device stops sharing: the list goes with the shop.
      await DeviceRepository(hub()).stopBeingHub();
      expect(await list().count(), 0);
    });
  });
}
