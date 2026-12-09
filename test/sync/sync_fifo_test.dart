import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'cust_kit.dart';
import 'sim_cards.dart';
import 'simulator.dart';

/// WHICH DEBT A PAYMENT PAYS OFF FIRST IS THE SAME ON EVERY DEVICE (app
/// 1.4.3, docs/sync-design.md §9.1): two entries of one customer dated the
/// same millisecond on two devices used to be ordered by the row id — each
/// device's own — so the same account was overdue on one device and not on
/// the other.
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;
  late SimDevice c2;
  late SimDevice c3;
  late Object customer;

  final now = DateTime.now();
  // One moment, to the millisecond, on both devices.
  final moment = now.subtract(const Duration(days: 20));
  final late = now.subtract(const Duration(days: 5));
  final notYet = now.add(const Duration(days: 25));

  setUp(() async {
    sim = await Sim.open();
    c2 = await sim.join('Counter 2');
    c3 = await sim.join('Counter 3');
    customer =
        (await uuidOf(sim.hub.db, 'customers', await newCustomer(sim.hub.db, 'Ahmad')))!;
    await settleShop(sim, [c2, c3]);
  });
  tearDown(() => sim.close());

  Future<int> idOn(Database db) async =>
      (await rowByUuid(db, 'customers', customer))!['id']! as int;

  Future<void> debt(Database db, int amount, DateTime dueAt) async {
    await DebtRepository(db).addManualDebt(
      customerId: await idOn(db),
      amountBaseMinor: amount,
      dueAt: dueAt,
      at: moment,
    );
  }

  Future<void> expectOverdueEverywhere(int overdue) async {
    for (final device in [sim.hub, c2, c3]) {
      final debts = DebtRepository(device.db);
      final one = await debts.accountSummary(await idOn(device.db), now: now);
      expect(one.balanceBaseMinor, 150, reason: device.name);
      expect(one.overdueBaseMinor, overdue, reason: device.name);
      // The list of all accounts (one pass, packed) says the same.
      final all = (await debts.debtors(now: now)).debtors.single.account;
      expect(all.overdueBaseMinor, overdue, reason: '${device.name} (list)');
      expect(all.aging.toString(), one.aging.toString(), reason: device.name);
    }
  }

  Future<void> pay(Database db, int amount) async {
    await DebtRepository(db).recordPayment(
      customerId: await idOn(db),
      amountMinor: amount,
      currencyCode: 'SYP',
      currencyDecimals: 0,
      baseCode: 'SYP',
      baseDecimals: 0,
    );
  }

  test('two devices\' debts of one moment: the main device\'s is paid off '
      'first on every device — here the late one, so nothing is overdue',
      () async {
    // Counter 2 writes its own first: on it, its row has the lower id.
    await debt(c2.db, 200, notYet);
    await debt(sim.hub.db, 100, late);
    await pay(c3.db, 150);
    await settleShop(sim, [c2, c3]);
    await expectOverdueEverywhere(0);
  });

  test('the other way round: the counter\'s late debt is the one left',
      () async {
    await debt(sim.hub.db, 200, notYet);
    await debt(c2.db, 100, late);
    await pay(c3.db, 150);
    await settleShop(sim, [c2, c3]);
    await expectOverdueEverywhere(100);
  });

  test('two counters: the lower device number first, whoever reaches the '
      'main device first', () async {
    await debt(c3.db, 100, late);
    await debt(c2.db, 200, notYet);
    await pay(sim.hub.db, 150);
    expect((await sim.sync(c3)).caughtUp, isTrue);
    await settleShop(sim, [c2, c3]);
    // Counter 2 (device 1) before Counter 3 (device 2): 200 is paid down
    // to 50, the late 100 is untouched.
    await expectOverdueEverywhere(100);
  });
}
