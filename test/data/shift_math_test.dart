import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/data/repositories/daily_summary_repository.dart';
import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/expense.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';

/// SHIFTS & THE CASH DRAWER against shifts worked out by hand — through the
/// REAL repositories of sales, returns, voids, the debt ledger and the
/// expenses, so that what is tested is where their rows land.
///
/// The shop: pounds (SYP, no decimals) are the base, a dollar (two decimals)
/// is 13,000. Sugar 8,000 a kilo, tea 3,000.
///
/// THE SHIFT of the first test — floats: 5,000 pounds and $20.00.
///
/// | what                                            | pounds  | dollars |
/// |-------------------------------------------------|---------|---------|
/// | A: 2 kg sugar, cash                             | +16,000 |         |
/// | B: Ahmad, sugar + tea = 11,000, 4,000 paid      |  +4,000 |         |
/// | C: Ahmad, tea, all on his account               |    —    |         |
/// | D: sugar at $1.50, cash                         |         |  +1.50  |
/// | E: Ahmad, sugar at $1.50, $1.00 paid            |         |  +1.00  |
/// | V: tea, cash — voided in the shift              |    —    |         |
/// | Ahmad pays 5,000 in cash                        |  +5,000 |         |
/// | Ahmad pays 2,000 by transfer                    |    —    |         |
/// | Ahmad pays 3,000 in cash — reversed             |    —    |         |
/// | Ahmad pays $0.50 in cash                        |         |  +0.50  |
/// | return from A: 1 kg sugar, for cash             |  −8,000 |         |
/// | return from B: the tea, taken off Ahmad's debt  |    —    |         |
/// | expense 1,500 from the drawer                   |  −1,500 |         |
/// | expense 40,000 paid by the bank                 |    —    |         |
/// | cash in 10,000 (change) · cash out 2,000        |  +8,000 |         |
/// | cash out $5.00 (to the bank)                    |         |  −5.00  |
///
/// EXPECTED: pounds 5,000 + 20,000 − 8,000 + 5,000 − 1,500 + 10,000 − 2,000
/// = 28,500 · dollars 20.00 + 2.50 + 0.50 − 5.00 = 18.00.
/// COUNTED 28,000 and $18.10: short 500 pounds, over 10 cents = 1,300
/// pounds — the shift is 800 OVER in base.
void main() {
  setUpAll(sqfliteFfiInit);

  late TestShop shop;
  late Database db;
  late ShiftRepository shifts;
  late ExpenseRepository expenses;
  var now = DateTime(2026, 12, 5, 9);

  setUp(() async {
    shop = await TestShop.open();
    db = shop.db;
    now = DateTime(2026, 12, 5, 9);
    shifts = ShiftRepository(db, clock: () => now);
    expenses = ExpenseRepository(db);
  });
  tearDown(() => shop.close());

  const dollar = RateFraction(13000, 1);

  Future<Object?> shiftOf(String table, int id) async =>
      (await db.query(table, where: 'id = ?', whereArgs: [id]))
          .single['shift_id'];

  Future<DebtEntry> pay(
    int amount, {
    PaymentMethod method = PaymentMethod.cash,
    String currency = 'SYP',
  }) =>
      shop.debts.recordPayment(
        customerId: shop.ahmad,
        amountMinor: amount,
        currencyCode: currency,
        currencyDecimals: currency == 'USD' ? 2 : 0,
        rate: currency == 'USD' ? dollar : RateFraction.one,
        baseCode: 'SYP',
        baseDecimals: 0,
        method: method,
      );

  Future<int> spend(
    int amount, {
    required bool drawer,
    String currency = 'SYP',
  }) async {
    final category = (await expenses.categories()).first;
    return expenses.add(ExpenseDraft(
      categoryId: category.id!,
      amountMinor: amount,
      currencyCode: currency,
      spentAt: now,
      fromDrawer: drawer,
    ));
  }

  Future<InvoiceReturn> giveBack(
    Invoice invoice,
    int line, {
    int qty = 1000,
    RefundMethod method = RefundMethod.cash,
  }) =>
      shop.corrections.saveReturn(
        ReturnDraft(
          invoiceId: invoice.id!,
          method: method,
          lines: [
            ReturnLineRequest(
              invoiceItemId: invoice.items[line].id!,
              qtyThousandths: qty,
            ),
          ],
        ),
        now: now,
      );

  CashFlow flowOf(Shift shift, String code) =>
      shift.cash.firstWhere((cash) => cash.currencyCode == code).flow;

  /// The table above, in the open shift. Returns it as it stands (live).
  Future<Shift> workTheShift() async {
    final opened = await shifts.open(openingMinor: {'SYP': 5000, 'USD': 2000});
    final a = await shop.sell([shop.sugar(qty: 2000)]);
    final b = await shop.sell(
      [shop.sugar(), shop.tea()],
      customer: true,
      paid: 4000,
    );
    await shop.sell([shop.tea()], customer: true, paid: 0);
    await shop.sell(
      [shop.sugar(price: 150, currency: 'USD')],
      currency: 'USD',
    );
    await shop.sell(
      [shop.sugar(price: 150, currency: 'USD')],
      customer: true,
      paid: 100,
      currency: 'USD',
    );
    final v = await shop.sell([shop.tea()]);
    await shop.corrections.voidInvoice(v.id!, reason: 'wrong item', now: now);

    await pay(5000);
    await pay(2000, method: PaymentMethod.transfer);
    final mistaken = await pay(3000);
    await shop.debts.reverse(mistaken.id, reason: 'typed twice');
    await pay(50, currency: 'USD');

    await giveBack(a, 0);
    await giveBack(b, 1, method: RefundMethod.debt);

    await spend(1500, drawer: true);
    await spend(40000, drawer: false);

    await shifts.cashIn(
      shiftId: opened.id,
      amountMinor: 10000,
      currencyCode: 'SYP',
      reason: 'change',
    );
    await shifts.cashOut(
      shiftId: opened.id,
      amountMinor: 2000,
      currencyCode: 'SYP',
      reason: 'the owner',
    );
    await shifts.cashOut(
      shiftId: opened.id,
      amountMinor: 500,
      currencyCode: 'USD',
      reason: 'to the bank',
    );
    return (await shifts.current())!;
  }

  test('an open shift, live: every row lands in it, each currency on its own '
      'line with the right sign', () async {
    final live = await workTheShift();
    expect(live.isOpen, isTrue);
    expect(live.cash.map((c) => c.currencyCode), ['SYP', 'USD']);

    final pounds = flowOf(live, 'SYP');
    expect(pounds.openingMinor, 5000);
    expect(pounds.salesMinor, 20000, reason: 'A in full, the paid part of B');
    expect(pounds.refundsMinor, 8000, reason: 'only the return for cash');
    expect(pounds.paymentsMinor, 5000,
        reason: 'not the transfer, not the reversed one');
    expect(pounds.expensesMinor, 1500, reason: 'only the drawer expense');
    expect(pounds.cashInMinor, 10000);
    expect(pounds.cashOutMinor, 2000);
    expect(pounds.expectedMinor, 28500);

    final dollars = flowOf(live, 'USD');
    expect(dollars.openingMinor, 2000);
    expect(dollars.salesMinor, 250, reason: r'$1.50 and the paid $1.00');
    expect(dollars.paymentsMinor, 50, reason: 'in the currency it was paid in');
    expect(dollars.refundsMinor, 0);
    expect(dollars.cashOutMinor, 500);
    expect(dollars.expectedMinor, 1800);

    // Nothing is counted yet.
    expect(live.cash.every((c) => c.countedMinor == null), isTrue);
    expect(live.differenceBaseMinor, isNull);
    expect(live.summary, isNull);

    // Every kind of row carries the shift.
    for (final table in [
      'invoices',
      'invoice_returns',
      'debt_transactions',
      'expenses',
    ]) {
      final rows = await db.query(table);
      expect(rows, isNotEmpty, reason: table);
      expect(
        rows.every((row) => row['shift_id'] == live.id),
        isTrue,
        reason: table,
      );
    }
    final voided = (await db.query('invoices', where: 'voided_at IS NOT NULL'))
        .single;
    expect(voided['void_shift_id'], live.id);
  });

  test('closing: expected, counted, over / short per currency and in base, '
      'the report figures', () async {
    final live = await workTheShift();
    now = DateTime(2026, 12, 5, 17, 30);
    final closed = await shifts.close(
      live.id,
      counts: [
        ShiftCount.byDenomination(
          'SYP',
          {5000: 5, 2000: 1, 1000: 1, 500: 0},
        ),
        const ShiftCount(currencyCode: 'USD', countedMinor: 1810),
      ],
      note: '  one note was torn ',
    );
    expect(closed.isOpen, isFalse);
    expect(closed.closedAt, now.toUtc());
    expect(closed.note, 'one note was torn');
    expect(closed.blindClose, isFalse);

    final pounds = closed.cash[0];
    expect(pounds.currencyCode, 'SYP');
    expect(pounds.expectedMinor, 28500);
    expect(pounds.countedMinor, 28000);
    expect(pounds.differenceMinor, -500);
    expect(pounds.differenceBaseMinor, -500);
    expect(pounds.denominations, {5000: 5, 2000: 1, 1000: 1},
        reason: 'a face with no pieces is not written down');

    final dollars = closed.cash[1];
    expect(dollars.expectedMinor, 1800);
    expect(dollars.countedMinor, 1810);
    expect(dollars.differenceMinor, 10);
    expect(dollars.rate, dollar);
    expect(dollars.differenceBaseMinor, 1300);
    expect(dollars.denominations, isNull);

    expect(closed.differenceBaseMinor, 800);
    expect(closed.adjustedDifferenceBaseMinor, 800);

    final summary = closed.summary!;
    expect(summary.invoiceCount, 5, reason: 'the voided one is not a sale');
    expect(summary.salesBaseMinor, 16000 + 11000 + 3000 + 19500 + 19500);
    expect(summary.creditSalesBaseMinor, 7000 + 3000 + 6500);
    expect(summary.returnCount, 2);
    expect(summary.returnsBaseMinor, 8000 + 3000);
    expect(summary.voidCount, 1);
    expect(summary.voidsBaseMinor, 3000);
    expect(summary.paymentCount, 3, reason: 'cash, transfer, dollars');
    expect(summary.paymentsBaseMinor, 5000 + 2000 + 6500);
    expect(summary.expenseCount, 2);
    expect(summary.expensesBaseMinor, 41500);

    final audit = (await shop.audit('SHIFT_CLOSE')).single;
    final details = jsonDecode(audit['details']! as String) as Map;
    expect(details['difference_base'], 800);
    expect(details['difference'], {'SYP': -500, 'USD': 10});
  });

  test('a credit sale and a transfer put nothing in the drawer', () async {
    final opened = await shifts.open();
    await shop.sell([shop.tea()], customer: true, paid: 0);
    await pay(1000, method: PaymentMethod.transfer);
    await pay(500, method: PaymentMethod.other);
    final live = (await shifts.byId(opened.id))!;
    expect(live.cash.single.expectedMinor, 0);
    // Nothing expected: it closes without a count, exact.
    final closed = await shifts.close(opened.id, counts: const []);
    expect(closed.differenceBaseMinor, 0);
    expect(closed.cash.single.countedMinor, 0);
    expect(closed.summary!.creditSalesBaseMinor, 3000);
    expect(closed.summary!.paymentCount, 2);
  });

  test('a void: in the sale\'s own shift it took nothing; in another shift '
      'the money leaves THAT drawer', () async {
    // Before any shift: a sale that belongs to none.
    final early = await shop.sell([shop.tea()]);
    expect(await shiftOf('invoices', early.id!), isNull);

    final first = await shifts.open();
    final kept = await shop.sell([shop.sugar()]);
    final gone = await shop.sell([shop.tea()]);
    await shop.corrections.voidInvoice(gone.id!, reason: 'slip', now: now);
    expect(flowOf((await shifts.current())!, 'SYP').salesMinor, 8000);
    final closedFirst = await shifts.close(
      first.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 8000)],
    );
    expect(closedFirst.differenceBaseMinor, 0);

    final second = await shifts.open(openingMinor: {'SYP': 20000});
    // A sale of the first shift and one of no shift are voided now: their
    // money comes out of the second drawer.
    await shop.corrections.voidInvoice(kept.id!, reason: 'back', now: now);
    await shop.corrections.voidInvoice(early.id!, reason: 'back', now: now);
    final live = (await shifts.current())!;
    final flow = flowOf(live, 'SYP');
    expect(flow.salesMinor, 0);
    expect(flow.refundsMinor, 11000);
    expect(flow.expectedMinor, 9000);
    expect(second.id, live.id);

    // The first shift is as it was written down.
    final again = (await shifts.byId(first.id))!;
    expect(again.cash.single.flow.salesMinor, 8000);
    expect(again.cash.single.expectedMinor, 8000);
    expect(again.summary!.invoiceCount, 1);

    final closedSecond = await shifts.close(
      second.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 9000)],
    );
    expect(closedSecond.summary!.voidCount, 2);
    expect(closedSecond.summary!.voidsBaseMinor, 11000);
    expect(closedSecond.differenceBaseMinor, 0);
  });

  test('a payment reversed in a later shift stays where it was', () async {
    final first = await shifts.open();
    final payment = await pay(4000);
    await shifts.close(
      first.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 4000)],
    );
    final second = await shifts.open();
    await shop.debts.reverse(payment.id, reason: 'not his');
    expect(flowOf((await shifts.current())!, 'SYP').expectedMinor, 0);
    expect((await shifts.byId(first.id))!.cash.single.flow.paymentsMinor, 4000);
    expect(second.shiftNo, 2);
  });

  test('a drawer expense during a shift shows in that shift; one recorded '
      'with no shift open belongs to none', () async {
    final before = await spend(700, drawer: true);
    expect(await shiftOf('expenses', before), isNull);

    final opened = await shifts.open(openingMinor: {'SYP': 10000});
    final drawer = await spend(1500, drawer: true);
    final bank = await spend(9000, drawer: false);
    expect(await shiftOf('expenses', drawer), opened.id);
    expect(await shiftOf('expenses', bank), opened.id);
    final live = (await shifts.current())!;
    expect(flowOf(live, 'SYP').expensesMinor, 1500);
    expect(flowOf(live, 'SYP').expectedMinor, 8500);

    final closed = await shifts.close(
      opened.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 8500)],
    );
    expect(closed.summary!.expenseCount, 2);
    expect(closed.summary!.expensesBaseMinor, 10500);

    final after = await spend(300, drawer: true);
    expect(await shiftOf('expenses', after), isNull);
  });

  test('a currency that moved must be counted; one with nothing counts 0',
      () async {
    final opened = await shifts.open(openingMinor: {'SYP': 1000});
    await shop.sell(
      [shop.sugar(price: 150, currency: 'USD')],
      currency: 'USD',
    );
    await expectLater(
      shifts.close(
        opened.id,
        counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 1000)],
      ),
      throwsA(
        isA<CurrencyNotCountedException>()
            .having((e) => e.currencyCode, 'currency', 'USD'),
      ),
    );
    // Nothing was written by the refused closing.
    expect((await shifts.current())!.isOpen, isTrue);
    await expectLater(
      shifts.close(
        opened.id,
        counts: const [
          ShiftCount(currencyCode: 'SYP', countedMinor: -1),
          ShiftCount(currencyCode: 'USD', countedMinor: 150),
        ],
      ),
      throwsArgumentError,
    );
    final closed = await shifts.close(
      opened.id,
      counts: const [
        ShiftCount(currencyCode: 'SYP', countedMinor: 1000),
        ShiftCount(currencyCode: 'USD', countedMinor: 150),
      ],
    );
    // The dollar line was made by the closing: the shift opened without it.
    expect(closed.cash.map((c) => c.currencyCode), ['SYP', 'USD']);
    expect(closed.cash[1].flow.openingMinor, 0);
    expect(closed.differenceBaseMinor, 0);
  });

  test('blind close is written on the shift', () async {
    final opened = await shifts.open(openingMinor: {'SYP': 1000});
    final closed = await shifts.close(
      opened.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 900)],
      blind: true,
    );
    expect(closed.blindClose, isTrue);
    expect(closed.differenceBaseMinor, -100);
    final details = jsonDecode(
      (await shop.audit('SHIFT_CLOSE')).single['details']! as String,
    ) as Map;
    expect(details['blind'], isTrue);
  });

  test('a closed shift is frozen: later sales, returns and voids do not '
      'touch it, and the database refuses an edit', () async {
    final opened = await shifts.open(openingMinor: {'SYP': 5000});
    final sale = await shop.sell([shop.sugar(qty: 2000)]);
    final closed = await shifts.close(
      opened.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 21000)],
    );
    expect(closed.differenceBaseMinor, 0);

    // With no shift open: a return of that sale, and then its void.
    final back = await giveBack(sale, 0);
    expect(await shiftOf('invoice_returns', back.id), isNull);
    final other = await shop.sell([shop.tea()]);
    expect(await shiftOf('invoices', other.id!), isNull);

    final again = (await shifts.byId(opened.id))!;
    expect(again.cash.single.flow.salesMinor, 16000);
    expect(again.cash.single.flow.refundsMinor, 0);
    expect(again.cash.single.expectedMinor, 21000);
    expect(again.summary!.returnCount, 0);

    await expectLater(
      db.update('shifts', {'note': 'changed'},
          where: 'id = ?', whereArgs: [opened.id]),
      throwsA(isA<DatabaseException>()),
    );
    await expectLater(
      db.update('shift_cash', {'counted_minor': 1},
          where: 'shift_id = ?', whereArgs: [opened.id]),
      throwsA(isA<DatabaseException>()),
    );
    await expectLater(
      db.delete('shifts', where: 'id = ?', whereArgs: [opened.id]),
      throwsA(isA<DatabaseException>()),
    );
    for (final move in [shifts.cashIn, shifts.cashOut]) {
      await expectLater(
        move(
          shiftId: opened.id,
          amountMinor: 100,
          currencyCode: 'SYP',
          reason: 'late',
        ),
        throwsA(isA<ShiftClosedException>()),
      );
    }
    await expectLater(
      shifts.close(opened.id, counts: const []),
      throwsA(isA<ShiftClosedException>()),
    );
  });

  test('cash in and cash out need a reason and an amount', () async {
    final opened = await shifts.open();
    for (final move in [shifts.cashIn, shifts.cashOut]) {
      await expectLater(
        move(
          shiftId: opened.id,
          amountMinor: 100,
          currencyCode: 'SYP',
          reason: '   ',
        ),
        throwsArgumentError,
      );
      for (final amount in [0, -5]) {
        await expectLater(
          move(
            shiftId: opened.id,
            amountMinor: amount,
            currencyCode: 'SYP',
            reason: 'why',
          ),
          throwsArgumentError,
        );
      }
    }
    expect(await shop.count('cash_movements'), 0);
    final moved = await shifts.cashIn(
      shiftId: opened.id,
      amountMinor: 700,
      currencyCode: 'SYP',
      reason: '  change  ',
    );
    expect(moved.reason, 'change');
    final details = jsonDecode(
      (await shop.audit('CASH_IN')).single['details']! as String,
    ) as Map;
    expect(details['cash_amount'], 700);
    expect(details['currency'], 'SYP');
    expect(details['reason'], 'change');
  });

  test('an adjustment: only on a closed shift, beside it, at the closing '
      'rate, with who allowed it in the audit log', () async {
    await PinRepository(SettingsRepository(db)).set('1234');
    final users = UserRepository(db);
    final owner = await users.createPrimaryOwner(name: 'Tarek');
    await SyncRepository(db).setCurrentUser(owner.id);

    final opened = await shifts.open(openingMinor: {'SYP': 5000, 'USD': 1000});
    await expectLater(
      shifts.adjust(
        shiftId: opened.id,
        amountMinor: 100,
        currencyCode: 'SYP',
        reason: 'too early',
      ),
      throwsA(isA<ShiftStillOpenException>()),
    );
    await shifts.close(
      opened.id,
      counts: const [
        ShiftCount(currencyCode: 'SYP', countedMinor: 4500),
        ShiftCount(currencyCode: 'USD', countedMinor: 1000),
      ],
    );
    // The dollar is dearer tomorrow: the correction is still valued at the
    // rate the shift was closed at.
    await db.update('currencies', {'rate_num': 15000},
        where: 'code = ?', whereArgs: ['USD']);

    await shifts.adjust(
      shiftId: opened.id,
      amountMinor: 300,
      currencyCode: 'SYP',
      reason: 'a note under the tray',
      approvedByUserId: owner.id,
    );
    await shifts.adjust(
      shiftId: opened.id,
      amountMinor: -20,
      currencyCode: 'USD',
      reason: 'counted twice',
    );
    await expectLater(
      shifts.adjust(
        shiftId: opened.id,
        amountMinor: 100,
        currencyCode: 'TRY',
        reason: 'no such line',
      ),
      throwsArgumentError,
    );
    await expectLater(
      shifts.adjust(
        shiftId: opened.id,
        amountMinor: 100,
        currencyCode: 'SYP',
        reason: '',
      ),
      throwsArgumentError,
    );

    final corrected = (await shifts.byId(opened.id))!;
    // What was written at closing did not move…
    expect(corrected.differenceBaseMinor, -500);
    expect(corrected.cash[0].countedMinor, 4500);
    // …the entries stand beside it.
    expect(corrected.adjustments.map((m) => m.amountMinor), [300, -20]);
    expect(corrected.adjustmentMinor('SYP'), 300);
    expect(corrected.adjustmentMinor('USD'), -20);
    expect(corrected.adjustmentsBaseMinor, 300 - 2600);
    expect(corrected.adjustedDifferenceBaseMinor, -500 + 300 - 2600);
    expect(corrected.adjustments.first.approvedByUserId, owner.id);

    final audit = await shop.audit('SHIFT_ADJUSTMENT');
    expect(audit, hasLength(2));
    final first = jsonDecode(audit.first['details']! as String) as Map;
    expect(first['cash_amount'], 300);
    expect(first['reason'], 'a note under the tray');
    expect(first['approved_by'], 'Tarek');
    expect(audit.first['created_by_user_id'], owner.id);
    expect(audit.first['entity_id'], opened.id);
  });

  test('one open shift per user on a device; each user\'s rows land in their '
      'own shift', () async {
    await PinRepository(SettingsRepository(db)).set('1234');
    final users = UserRepository(db);
    final owner = await users.createPrimaryOwner(name: 'Tarek');
    final role = (await users.roles())
        .firstWhere((r) => r.presetKey == RolePreset.cashier);
    final cashier =
        await users.createUser(name: 'Sami', roleId: role.id!, pin: '5678');
    final sync = SyncRepository(db);

    await sync.setCurrentUser(owner.id);
    final ownerShift = await shifts.open(openingMinor: {'SYP': 1000});
    expect(ownerShift.userId, owner.id);
    expect(ownerShift.userName, 'Tarek');
    await expectLater(
      shifts.open(),
      throwsA(
        isA<ShiftAlreadyOpenException>()
            .having((e) => e.shiftId, 'shift', ownerShift.id),
      ),
    );

    // Somebody else at the same phone: no shift of theirs yet, and one of
    // their own beside the owner's.
    await sync.setCurrentUser(cashier.id);
    expect(await shifts.current(), isNull);
    final without = await shop.sell([shop.tea()]);
    expect(await shiftOf('invoices', without.id!), isNull);
    final cashierShift = await shifts.open();
    expect(cashierShift.id, isNot(ownerShift.id));
    expect(cashierShift.shiftNo, ownerShift.shiftNo + 1);
    expect(cashierShift.userName, 'Sami');
    final hers = await shop.sell([shop.sugar()]);
    expect(await shiftOf('invoices', hers.id!), cashierShift.id);
    expect((await shifts.openShifts()).map((s) => s.id),
        [cashierShift.id, ownerShift.id]);

    await sync.setCurrentUser(owner.id);
    expect((await shifts.current())!.id, ownerShift.id);
    final his = await shop.sell([shop.tea()]);
    expect(await shiftOf('invoices', his.id!), ownerShift.id);
    expect(flowOf((await shifts.current())!, 'SYP').salesMinor, 3000);

    // The owner closes the cashier's shift: closed by him, still hers.
    final closed = await shifts.close(
      cashierShift.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 8000)],
    );
    expect(closed.userId, cashier.id);
    expect(closed.closedByUserId, owner.id);
    expect(closed.closedByName, 'Tarek');

    // By user, by state.
    expect(
      (await shifts.list(userId: cashier.id)).map((s) => s.id),
      [cashierShift.id],
    );
    expect((await shifts.list(open: true)).map((s) => s.id), [ownerShift.id]);
    expect(
      (await shifts.list(open: false)).map((s) => s.id),
      [cashierShift.id],
    );
  });

  test('the list: by the day a shift was opened, newest first, in pages',
      () async {
    final ids = <int>[];
    for (var day = 1; day <= 5; day++) {
      now = DateTime(2026, 12, day, 9);
      final shift = await shifts.open();
      now = DateTime(2026, 12, day, 18);
      await shifts.close(shift.id, counts: const []);
      ids.add(shift.id);
    }
    expect((await shifts.list()).map((s) => s.id), ids.reversed);
    expect(
      (await shifts.list(
        from: DateTime(2026, 12, 2),
        to: DateTime(2026, 12, 4),
      ))
          .map((s) => s.id),
      [ids[2], ids[1]],
    );
    final page = await shifts.list(limit: 2);
    expect(page.map((s) => s.id), [ids[4], ids[3]]);
    expect(
      (await shifts.list(limit: 2, beforeId: page.last.id)).map((s) => s.id),
      [ids[2], ids[1]],
    );
  });

  test('the daily summary: the shifts of the day and their over / short — '
      'nothing while shifts are off', () async {
    final summaries = DailySummaryRepository(db);
    // Yesterday's shift, closed yesterday.
    now = DateTime(2026, 12, 4, 9);
    final old = await shifts.open(openingMinor: {'SYP': 1000});
    now = DateTime(2026, 12, 4, 20);
    await shifts.close(
      old.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 5000)],
    );
    // A night shift: opened yesterday, closed today — today's.
    now = DateTime(2026, 12, 4, 22);
    final night = await shifts.open(openingMinor: {'SYP': 1000});
    now = DateTime(2026, 12, 5, 6);
    await shifts.close(
      night.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 700)],
    );
    // Today's: 200 over, then corrected by −50.
    now = DateTime(2026, 12, 5, 8);
    final morning = await shifts.open(openingMinor: {'SYP': 1000});
    now = DateTime(2026, 12, 5, 14);
    await shifts.close(
      morning.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 1200)],
    );
    await shifts.adjust(
      shiftId: morning.id,
      amountMinor: -50,
      currencyCode: 'SYP',
      reason: 'a coin',
    );
    // And one that is open now.
    now = DateTime(2026, 12, 5, 15);
    final evening = await shifts.open();

    final today = await summaries.forDay(
      DateTime(2026, 12, 5),
      withProfit: false,
      withShifts: true,
    );
    expect(today.shifts.map((s) => s.id), [night.id, morning.id, evening.id]);
    expect(today.shiftsDifferenceBaseMinor, -300 + 200 - 50);
    expect(today.isEmpty, isFalse);

    final yesterday = await summaries.forDay(
      DateTime(2026, 12, 4),
      withProfit: false,
      withShifts: true,
    );
    expect(yesterday.shifts.map((s) => s.id), [old.id]);
    expect(yesterday.shiftsDifferenceBaseMinor, 4000);

    final quiet = await summaries.forDay(
      DateTime(2026, 12, 3),
      withProfit: false,
      withShifts: true,
    );
    expect(quiet.shifts, isEmpty);
    expect(quiet.shiftsDifferenceBaseMinor, isNull);
    expect(quiet.isEmpty, isTrue);

    // Shifts off: the summary knows nothing of them.
    final off = await summaries.forDay(DateTime(2026, 12, 5), withProfit: false);
    expect(off.shifts, isEmpty);
    expect(off.shiftsDifferenceBaseMinor, isNull);
    expect(off.isEmpty, isTrue);
  });

  test('denominations: the built-in lists, an edited list, the totals', () {
    for (final code in ['SYP', 'TRY', 'USD']) {
      final faces = defaultDenominations[code]!;
      expect(faces, isNotEmpty, reason: code);
      expect(faces, [...faces]..sort((a, b) => b.compareTo(a)), reason: code);
      expect(faces.toSet(), hasLength(faces.length), reason: code);
    }
    // Minor units: a 5,000-pound note, a 200-lira note, a 100-dollar note.
    expect(defaultDenominations['SYP']!.first, 5000);
    expect(defaultDenominations['TRY']!.first, 20000);
    expect(defaultDenominations['USD']!.first, 10000);

    expect(decodeDenominations(null), defaultDenominations);
    expect(decodeDenominations(''), defaultDenominations);
    expect(decodeDenominations('not json'), defaultDenominations);
    expect(decodeDenominations('[1, 2]'), defaultDenominations);

    final edited = {
      ...defaultDenominations,
      'SYP': [25000, 10000, 5000],
      'EUR': <int>[],
    };
    final stored = encodeDenominations(edited);
    expect(decodeDenominations(stored), edited);
    // Largest first, each once, nothing that is not a face.
    expect(
      decodeDenominations('{"SYP": [500, 5000, 500, -1, 0, "x", 1000]}'),
      {
        'SYP': [5000, 1000, 500],
      },
    );

    expect(denominationTotalMinor({5000: 3, 1000: 2, 500: 0}), 17000);
    expect(denominationTotalMinor(const {}), 0);
    expect(() => denominationTotalMinor({0: 1}), throwsArgumentError);
    expect(() => denominationTotalMinor({100: -1}), throwsArgumentError);

    final count = ShiftCount.byDenomination('USD', {10000: 1, 2000: 2, 25: 0});
    expect(count.countedMinor, 14000);
    expect(count.denominations, {10000: 1, 2000: 2});
    expect(decodeCount(encodeCount(count.denominations)), count.denominations);
    expect(encodeCount(const {}), isNull);
    expect(decodeCount('garbage'), isNull);

    expect(overShortMinor(countedMinor: 900, expectedMinor: 1000), -100);
    expect(overShortMinor(countedMinor: 1100, expectedMinor: 1000), 100);
  });
}
