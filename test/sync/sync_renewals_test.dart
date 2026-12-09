import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/core/utils/due_dates.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/invoice_correction_repository.dart';
import 'package:souqi/data/sync/renewal_chain.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'cust_kit.dart';
import 'ops_14d.dart' show ShopBooks;
import 'sim_cards.dart';
import 'simulator.dart';

/// ACCOUNTS AND RENEWALS ON EVERY DEVICE (app 1.4.3), against the
/// simulator: a counter makes an account and renews it with nobody on the
/// line; two devices that renew the same account while apart never lose a
/// payment — both sales stand, the account is extended once per payment,
/// and the owner reads of it on the review list.
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;
  late SimDevice c2;
  late SimDevice c3;
  late Object customer;
  late Object account;

  // The dates the account had before anybody renewed it.
  final now = DateTime.now();
  final before = (
    last: now.subtract(const Duration(days: 40)),
    due: nextDueAfter(now.subtract(const Duration(days: 40)), 30),
  );
  // Three renewals, in the order of their dates.
  final t0 = now.subtract(const Duration(hours: 3));
  final t1 = now.subtract(const Duration(hours: 2));
  final t2 = now.subtract(const Duration(hours: 1));

  int ms(DateTime at) => at.toUtc().millisecondsSinceEpoch;

  /// What the sale itself writes: due one period after the day of the sale.
  int plain(DateTime at) => ms(nextDueAfter(at, 30));

  /// What a renewal made without knowing of the one before it adds: one
  /// more period after the day the account was already paid until.
  int extended(DateTime at, int dueBefore) {
    final from = DateTime.fromMillisecondsSinceEpoch(dueBefore, isUtc: true);
    return ms(nextDueAfter(from.isAfter(at) ? from : at, 30));
  }

  Database hub() => sim.hub.db;

  Future<void> settle([List<SimDevice>? devices]) =>
      settleShop(sim, devices ?? [c2, c3]);

  Future<Map<String, Object?>> accountOn(Database db) async =>
      (await rowByUuid(db, 'customer_accounts', account))!;

  Future<Map<String, Object?>> invoiceOn(Database db, Object? uuid) async =>
      (await rowByUuid(db, 'invoices', uuid))!;

  Future<Object?> renew(Database db, DateTime at) async {
    final saved = await sellTo(db, accountUuid: account, at: at);
    return uuidOf(db, 'invoices', saved.id!);
  }

  Future<void> expectAccountEverywhere(int last, int? due) async {
    for (final db in [hub(), c2.db, c3.db]) {
      final row = await accountOn(db);
      expect(row['last_renewal_at'], last);
      expect(row['next_due_at'], due);
    }
  }

  setUp(() async {
    sim = await Sim.open();
    c2 = await sim.join('Counter 2');
    c3 = await sim.join('Counter 3');
    await insertProduct(hub(), name: 'ADSL 4 Mbps', kind: 'SERVICE');
    await insertProduct(hub(), name: 'Sugar');
    final customerId = await newCustomer(hub(), 'Ahmad', phone: '0944123456');
    final accountId = await newAccount(
      hub(),
      customerId,
      lastRenewalAt: before.last,
      nextDueAt: before.due,
    );
    customer = (await uuidOf(hub(), 'customers', customerId))!;
    account = (await uuidOf(hub(), 'customer_accounts', accountId))!;
    await settle();
  });
  tearDown(() => sim.close());

  group('accounts and renewals on a counter', () {
    test('a counter makes an account, changes it and renews it with nobody '
        'on the line — the sale does not wait, and every device has it all '
        'afterwards', () async {
      final ahmad = (await rowByUuid(c2.db, 'customers', customer))!;
      final id = await newAccount(c2.db, ahmad['id']! as int, number: '7788');
      final repo = CustomerRepository(c2.db);
      final made = (await repo.getAccount(id))!;
      await repo.updateAccount(CustomerAccount(
        id: made.id,
        customerId: made.customerId,
        accountNumber: made.accountNumber,
        provider: 'Syriatel',
        renewalDays: 30,
      ));
      final own = (await uuidOf(c2.db, 'customer_accounts', id))!;
      final saved = await sellTo(c2.db, accountUuid: own, at: t1);
      expect(saved.id, isNotNull);

      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        final row = (await rowByUuid(db, 'customer_accounts', own))!;
        expect(row['provider'], 'Syriatel');
        expect(row['last_renewal_at'], ms(t1));
        expect(row['next_due_at'], plain(t1));
      }
      expect(await auditNotes(hub(), 'SYNC_DOUBLE_RENEWAL'), isEmpty);
      expect(await reviewKinds(hub()), isEmpty);
    });

    test('a counter renews an account of the shop while apart: the dates '
        'reach the main device and the other counter, and a void there '
        'afterwards puts the old dates back', () async {
      final invoice = await renew(c2.db, t1);
      expect((await accountOn(c2.db))['next_due_at'], plain(t1));
      await settle();
      await expectAccountEverywhere(ms(t1), plain(t1));
      expect(await reviewKinds(hub()), isEmpty);

      await InvoiceCorrectionRepository(hub()).voidInvoice(
        (await invoiceOn(hub(), invoice))['id']! as int,
        reason: 'by mistake',
      );
      await settle();
      await expectAccountEverywhere(ms(before.last), ms(before.due));
    });

    test('an account switched off on a counter is switched off everywhere',
        () async {
      final id = (await accountOn(c3.db))['id']! as int;
      await CustomerRepository(c3.db).setAccountActive(id, false);
      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        expect((await accountOn(db))['is_active'], 0);
      }
    });
  });

  group('two devices renew the same account while apart', () {
    test('both sales stand, the account is paid for twice, the later sale '
        'remembers the dates the first one left, and the owner is told '
        'once', () async {
      final first = await renew(hub(), t0);
      final second = await renew(c2.db, t1);
      await settle();

      final due = extended(t1, plain(t0));
      await expectAccountEverywhere(ms(t1), due);
      for (final db in [hub(), c2.db, c3.db]) {
        final a = await invoiceOn(db, first);
        final b = await invoiceOn(db, second);
        expect(a['voided_at'], isNull);
        expect(b['voided_at'], isNull);
        expect(a['prev_last_renewal_at'], ms(before.last));
        expect(a['prev_next_due_at'], ms(before.due));
        expect(b['prev_last_renewal_at'], ms(t0));
        expect(b['prev_next_due_at'], plain(t0));
      }

      final said = await auditNotes(hub(), 'SYNC_DOUBLE_RENEWAL');
      expect(said, hasLength(1));
      final details = said.single['details']! as Map;
      expect(details['account'], '0011-2233');
      expect(details['customer'], 'Ahmad');
      expect(details['invoice_no'], (await invoiceOn(hub(), first))['invoice_no']);
      expect(
        details['other_invoice_no'],
        (await invoiceOn(hub(), second))['invoice_no'],
      );
      expect(details['due'], due);
      expect(details['device'], 1);
      // The one thing on the review list: not also "two devices changed
      // the same account".
      expect(await reviewKinds(hub()), ['SYNC_DOUBLE_RENEWAL']);
      expect(await auditNotes(hub(), 'SYNC_CONFLICT'), isEmpty);

      // Nothing happens a second time.
      await settle();
      await sim.hub.restart();
      await settle();
      expect(await auditNotes(hub(), 'SYNC_DOUBLE_RENEWAL'), hasLength(1));
      await expectAccountEverywhere(ms(t1), due);

      // The owner has seen it: it leaves the list.
      final item = (await ReviewList(hub()).items()).single;
      expect(ReviewList.canRestore(item), isFalse);
      await ReviewList(hub()).keep(item);
      expect(await reviewKinds(hub()), isEmpty);
    });

    test('two counters, the later sale reaching the main device first',
        () async {
      final first = await renew(c2.db, t0);
      final second = await renew(c3.db, t1);
      expect((await sim.sync(c3)).caughtUp, isTrue);
      expect((await accountOn(hub()))['next_due_at'], plain(t1));
      await settle();

      final due = extended(t1, plain(t0));
      await expectAccountEverywhere(ms(t1), due);
      for (final db in [hub(), c2.db, c3.db]) {
        expect(
          (await invoiceOn(db, first))['prev_last_renewal_at'],
          ms(before.last),
        );
        expect((await invoiceOn(db, second))['prev_last_renewal_at'], ms(t0));
        expect((await invoiceOn(db, second))['prev_next_due_at'], plain(t0));
      }
      expect(await auditNotes(hub(), 'SYNC_DOUBLE_RENEWAL'), hasLength(1));
      expect(await reviewKinds(hub()), ['SYNC_DOUBLE_RENEWAL']);
    });

    test('three devices: three payments, three periods', () async {
      final a = await renew(hub(), t0);
      final b = await renew(c2.db, t1);
      final c = await renew(c3.db, t2);
      await settle();

      final afterB = extended(t1, plain(t0));
      final afterC = extended(t2, afterB);
      await expectAccountEverywhere(ms(t2), afterC);
      for (final db in [hub(), c2.db, c3.db]) {
        expect((await invoiceOn(db, a))['prev_next_due_at'], ms(before.due));
        expect((await invoiceOn(db, b))['prev_next_due_at'], plain(t0));
        expect((await invoiceOn(db, c))['prev_last_renewal_at'], ms(t1));
        expect((await invoiceOn(db, c))['prev_next_due_at'], afterB);
      }
      expect(await auditNotes(hub(), 'SYNC_DOUBLE_RENEWAL'), hasLength(2));
      expect(await auditNotes(hub(), 'SYNC_CONFLICT'), isEmpty);
    });

    test('an account without a period: both sales stand, the account has '
        'no due date, the owner is still told', () async {
      final id = (await accountOn(hub()))['id']! as int;
      await hub().update(
        'customer_accounts',
        {'renewal_days': null},
        where: 'id = ?',
        whereArgs: [id],
      );
      await settle();
      await renew(hub(), t0);
      await renew(c2.db, t1);
      await settle();
      await expectAccountEverywhere(ms(t1), null);
      final said = await auditNotes(hub(), 'SYNC_DOUBLE_RENEWAL');
      expect(said, hasLength(1));
      expect((said.single['details']! as Map)['due'], isNull);
    });

    test('a device that renews twice in a row is not a double renewal',
        () async {
      await renew(c2.db, t0);
      await renew(c2.db, t1);
      await settle();
      await expectAccountEverywhere(ms(t1), plain(t1));
      expect(await auditNotes(hub(), 'SYNC_DOUBLE_RENEWAL'), isEmpty);
      expect(await reviewKinds(hub()), isEmpty);
    });
  });

  group('one of the two is voided afterwards', () {
    late Object? first;
    late Object? second;

    setUp(() async {
      first = await renew(hub(), t0);
      second = await renew(c2.db, t1);
      await settle();
    });

    Future<void> voidOn(Database db, Object? uuid) async {
      await InvoiceCorrectionRepository(db).voidInvoice(
        (await rowByUuid(db, 'invoices', uuid))!['id']! as int,
        reason: 'paid twice',
      );
    }

    test('the later one: the account is where the first one left it',
        () async {
      await voidOn(hub(), second);
      await settle();
      await expectAccountEverywhere(ms(t0), plain(t0));
    });

    test('the first one: the extra period goes, the account is where the '
        'later sale alone would have left it — and voiding that one too '
        'gives the dates from before both', () async {
      await voidOn(hub(), first);
      await settle();
      await expectAccountEverywhere(ms(t1), plain(t1));
      for (final db in [hub(), c2.db, c3.db]) {
        final row = await invoiceOn(db, second);
        expect(row['prev_last_renewal_at'], ms(before.last));
        expect(row['prev_next_due_at'], ms(before.due));
      }
      await voidOn(hub(), second);
      await settle();
      await expectAccountEverywhere(ms(before.last), ms(before.due));
    });

    test('both, the later one first', () async {
      await voidOn(hub(), second);
      await voidOn(hub(), first);
      await settle();
      await expectAccountEverywhere(ms(before.last), ms(before.due));
    });
  });

  // Two stories the random days of `sync_chaos_test.dart` found (app 1.4.3):
  // at rest the standing renewals of an account are ONE chain on every
  // device, and the account stands where its last one left it.
  group('the chain holds at rest', () {
    Future<void> expectChainEverywhere() async {
      for (final db in [hub(), c2.db, c3.db]) {
        await ShopBooks.expectRenewalChains(db, when: '$db');
      }
    }

    test('a counter that never heard its blind renewal was settled voids it '
        'as its own: its stale dates lose to the main device\'s chain',
        () async {
      final a = await renew(hub(), t0);
      final b = await renew(c2.db, t1);
      // The main device takes B (and moves its dates); the answer is lost,
      // so B is still the counter's alone as far as it knows.
      await sim.sync(
        c2,
        cutHubBefore: (m) => m.type == SyncMessageType.pushAck,
      );
      expect((await invoiceOn(hub(), b))['prev_last_renewal_at'], ms(t0));
      final c = await renew(hub(), t2);
      await InvoiceCorrectionRepository(c2.db).voidInvoice(
        (await invoiceOn(c2.db, b))['id']! as int,
        reason: 'by mistake',
      );
      // On the counter: the dates from before anybody renewed.
      expect((await accountOn(c2.db))['last_renewal_at'], ms(before.last));
      await settle();

      // A and C stand; C was made knowing B, which is gone: it follows A.
      await expectAccountEverywhere(ms(t2), plain(t2));
      for (final db in [hub(), c2.db, c3.db]) {
        expect((await invoiceOn(db, a))['prev_last_renewal_at'],
            ms(before.last));
        expect((await invoiceOn(db, c))['prev_last_renewal_at'], ms(t0));
        expect((await invoiceOn(db, c))['prev_next_due_at'], plain(t0));
      }
      await expectChainEverywhere();
    });

    test('a renewal made knowing only the first, after a blind one was '
        'settled into the chain: it is blind too — three payments, three '
        'periods, no two renewals with the same dates before', () async {
      final a = await renew(hub(), t0);
      expect((await sim.sync(c3)).caughtUp, isTrue);
      final b = await renew(c2.db, t1);
      expect((await sim.sync(c2)).caughtUp, isTrue);
      // Counter 3 knows A only: it stores A's dates as "before" — what B
      // carries now too.
      final c = await renew(c3.db, t2);
      await settle();

      final afterB = extended(t1, plain(t0));
      final afterC = extended(t2, afterB);
      await expectAccountEverywhere(ms(t2), afterC);
      for (final db in [hub(), c2.db, c3.db]) {
        expect((await invoiceOn(db, a))['prev_next_due_at'], ms(before.due));
        expect((await invoiceOn(db, b))['prev_last_renewal_at'], ms(t0));
        expect((await invoiceOn(db, c))['prev_last_renewal_at'], ms(t1));
        expect((await invoiceOn(db, c))['prev_next_due_at'], afterB);
      }
      expect(await auditNotes(hub(), 'SYNC_DOUBLE_RENEWAL'), hasLength(2));
      await expectChainEverywhere();

      // Nothing more on a second pass.
      await sim.hub.restart();
      await settle();
      expect(await auditNotes(hub(), 'SYNC_DOUBLE_RENEWAL'), hasLength(2));
      await expectAccountEverywhere(ms(t2), afterC);
    });

    test('a counter whose clock ran behind renews after the main device: '
        'its sale is dated earlier but follows the one it knew', () async {
      final a = await renew(hub(), t1);
      expect((await sim.sync(c2)).caughtUp, isTrue);
      // Made after A, knowing A — dated before it.
      final b = await renew(c2.db, t0);
      expect((await invoiceOn(c2.db, b))['prev_last_renewal_at'], ms(t1));
      await settle();
      await expectAccountEverywhere(ms(t0), plain(t0));
      expect((await invoiceOn(hub(), a))['prev_last_renewal_at'],
          ms(before.last));
      expect(await auditNotes(hub(), 'SYNC_DOUBLE_RENEWAL'), isEmpty);
      await expectChainEverywhere();
    });

    test('(chaos seed 5124) two counters whose clocks ran behind, one more '
        'than the other, renew one after the other, each knowing the one '
        'before: four renewals, one chain, in the order they were made',
        () async {
      final a = await renew(hub(), t2);
      expect((await sim.sync(c2)).caughtUp, isTrue);
      final b = await renew(c2.db, t1);
      expect((await sim.sync(c2)).caughtUp, isTrue);
      expect((await sim.sync(c3)).caughtUp, isTrue);
      final tLater = t0.add(const Duration(minutes: 1));
      final c = await renew(c3.db, t0);
      final d = await renew(c3.db, tLater);
      expect((await invoiceOn(c3.db, d))['prev_last_renewal_at'], ms(t0));
      await settle();

      await expectAccountEverywhere(ms(tLater), plain(tLater));
      for (final db in [hub(), c2.db, c3.db]) {
        expect((await invoiceOn(db, a))['prev_last_renewal_at'],
            ms(before.last));
        expect((await invoiceOn(db, b))['prev_last_renewal_at'], ms(t2));
        expect((await invoiceOn(db, c))['prev_last_renewal_at'], ms(t1));
        expect((await invoiceOn(db, d))['prev_last_renewal_at'], ms(t0));
      }
      expect(await auditNotes(hub(), 'SYNC_DOUBLE_RENEWAL'), isEmpty);
      await expectChainEverywhere();
    });

    test('renewals left pointing at each other in a circle (two main '
        'devices each put them in its order): one chain again, nobody '
        'first twice', () async {
      final a = await renew(hub(), t0);
      final b = await renew(hub(), t1);
      final c = await renew(hub(), t2);
      // As if another main device had put C before A.
      await hub().update(
        'invoices',
        {'prev_last_renewal_at': ms(t2), 'prev_next_due_at': plain(t2)},
        where: 'uuid = ?',
        whereArgs: [a],
      );
      final accountId = (await accountOn(hub()))['id']! as int;
      await RenewalChain.settle(hub(), accountId);
      await settle();

      await expectAccountEverywhere(ms(t2), plain(t2));
      for (final db in [hub(), c2.db, c3.db]) {
        expect((await invoiceOn(db, b))['prev_last_renewal_at'], ms(t0));
        expect((await invoiceOn(db, c))['prev_last_renewal_at'], ms(t1));
      }
      await expectChainEverywhere();
      // A second pass changes nothing.
      final was = await invoiceOn(hub(), a);
      await RenewalChain.settle(hub(), accountId);
      expect(await invoiceOn(hub(), a), was);
    });
  });

  group('whatever the order the rows are uploaded in', () {
    Future<void> expectSettled(Object? first, Object? second) async {
      final due = extended(t1, plain(t0));
      await expectAccountEverywhere(ms(t1), due);
      for (final db in [hub(), c2.db, c3.db]) {
        expect((await invoiceOn(db, second))['prev_last_renewal_at'], ms(t0));
        expect((await invoiceOn(db, second))['prev_next_due_at'], plain(t0));
      }
      expect(await auditNotes(hub(), 'SYNC_DOUBLE_RENEWAL'), hasLength(1));
      // Nothing is left on the list that would put one sale's dates back
      // over the other's.
      expect(await reviewKinds(hub()), ['SYNC_DOUBLE_RENEWAL']);
    }

    test('the sale arrives in a batch before the account row', () async {
      final first = await renew(hub(), t0);
      final second = await renew(c2.db, t1);
      c2.pushLimit = 1;
      await settle();
      await expectSettled(first, second);
    });

    test('the account row arrives in a batch before the sale', () async {
      final first = await renew(hub(), t0);
      // The counter changed the account first (its own line of the log),
      // then renewed it: the account goes up ahead of the invoice.
      final id = (await accountOn(c2.db))['id']! as int;
      await CustomerRepository(c2.db).setDefaultPackage(id, null);
      await c2.db.update(
        'customer_accounts',
        {'provider': 'Syriatel'},
        where: 'id = ?',
        whereArgs: [id],
      );
      final second = await renew(c2.db, t1);
      c2.pushLimit = 1;
      await settle();
      await expectSettled(first, second);
      expect((await accountOn(hub()))['provider'], 'Syriatel');
    });

    test('the main device\'s own sale is the later one', () async {
      final second = await renew(c2.db, t0);
      final first = await renew(hub(), t1);
      await settle();
      final due = extended(t1, plain(t0));
      await expectAccountEverywhere(ms(t1), due);
      for (final db in [hub(), c2.db, c3.db]) {
        expect(
          (await invoiceOn(db, second))['prev_last_renewal_at'],
          ms(before.last),
        );
        expect((await invoiceOn(db, first))['prev_last_renewal_at'], ms(t0));
        expect((await invoiceOn(db, first))['prev_next_due_at'], plain(t0));
      }
      expect(await auditNotes(hub(), 'SYNC_DOUBLE_RENEWAL'), hasLength(1));
    });
  });
}
