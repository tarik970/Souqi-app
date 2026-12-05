import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/data/repositories/daily_summary_repository.dart';
import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/daily_summary.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/expense.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/profit.dart';
import 'package:souqi/domain/models/tax.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';

/// THE DAILY SUMMARY against a day worked out by hand.
///
/// The shop: pounds (SYP, no decimals) are the base, a dollar is 13,000.
/// THE TAX IS ON: every price includes 20 %. Costs: sugar 6,000 a kilo, tea
/// 2,500; a "Bag" and a "Pen" typed into a sale have no cost.
///
/// THE DAY is 25 November 2026.
///
/// | when        | what                                           | sale   | cash in |
/// |-------------|------------------------------------------------|--------|---------|
/// | 24th 12:00  | Y1: 1 kg sugar, cash (VOIDED on the 25th)       |   —    |    —    |
/// | 24th 13:00  | Y3: 1 tea, Ahmad, all on debt                   |   —    |    —    |
/// | 24th 23:59  | Ahmad pays 1,000 · a drawer expense of 700      |   —    |    —    |
/// | 25th 00:00  | A: 2 kg sugar + a bag 1,200 + a pen 600, cash   | 25,800 | 25,800  |
/// | 25th 11:00  | B: Ahmad, 1 kg sugar + 2 tea, 10,000 paid       | 24,000 | 10,000  |
/// | 25th 12:00  | C: Ahmad, 1 kg sugar at $1.50, $1.00 paid       | 19,500 | 13,000  |
/// | 25th 12:30  | V: 1 tea, cash, voided at 12:40                 |   —    |    —    |
/// | 25th 13:00  | Ahmad pays 5,000 in cash                        |        |  5,000  |
/// | 25th 13:10  | Ahmad pays 2,000 by transfer                    |        |    —    |
/// | 25th 13:20  | Ahmad pays 3,000 in cash — REVERSED             |        |    —    |
/// | 25th 14:00  | Y1 of yesterday is voided                       |        | −12,000 |
/// | 25th 15:00  | return from A: 1 kg sugar, for cash             |−12,000 | −12,000 |
/// | 25th 16:00  | return from B: 1 tea, taken off Ahmad's debt    | −6,000 |    —    |
/// | 25th 17:00  | expense 1,500 from the drawer                   |        |  −1,500 |
/// | 25th 17:30  | expense 40,000 paid by the bank                 |        |    —    |
/// | 26th 00:00  | 1 tea, cash · return of ½ kg from A · payment   |   —    |    —    |
/// |             | of 800 · a drawer expense of 900                |        |         |
///
/// SALES 69,300 in 3 invoices · RETURNS 18,000 in 2 · NET SALES 51,300.
/// CASH SALES 48,800 · CASH REFUNDS 24,000 · DRAWER EXPENSES 1,500 · CASH
/// DEBT PAYMENTS 5,000 → EXPECTED CASH 28,300.
/// EXPENSES 41,500 in 2. NEW DEBT 20,500 (14,000 of B and $0.50 = 6,500 of
/// C). COLLECTED 7,000 (the cash and the transfer).
/// TOP: sugar 43,500 (24,000 + 12,000 + 19,500 − 12,000), tea 6,000
/// (12,000 − 6,000), the bag 1,200 — the pen (600) is the fourth.
///
/// PROFIT, without the tax (a sixth of every amount): net sales
/// 57,750 − 15,000 = 42,750; with a cost 56,250 − 15,000 = 41,250; cost of
/// goods (12,000 + 11,000 + 6,000) − (6,000 + 2,500) = 20,500; GROSS PROFIT
/// 20,750 — margin 50.30 %, covering 96.49 % of the sales.
void main() {
  setUpAll(sqfliteFfiInit);

  late TestShop shop;
  late DailySummaryRepository summaries;
  late ExpenseRepository expenses;

  setUp(() async {
    shop = await TestShop.open();
    summaries = DailySummaryRepository(shop.db);
    expenses = ExpenseRepository(shop.db);
  });
  tearDown(() => shop.close());

  const tax = TaxConfig(enabled: true, defaultRateBp: 2000);
  final yesterday = DateTime(2026, 11, 24);
  final day = DateTime(2026, 11, 25);
  final tomorrow = DateTime(2026, 11, 26);
  DateTime at(int hour, [int minute = 0]) =>
      DateTime(2026, 11, 25, hour, minute);

  CartLine sugar({int qty = 1000}) => shop.sugar(qty: qty, price: 12000);
  CartLine tea({int qty = 1000}) => shop.tea(qty: qty, price: 6000);
  CartLine typed(String name, int price) => CartLine(
        name: name,
        unitPriceMinor: price,
        priceCurrencyCode: 'SYP',
        qtyThousandths: 1000,
      );

  Future<DebtEntry> pay(
    int amount,
    DateTime when, {
    PaymentMethod method = PaymentMethod.cash,
  }) =>
      shop.debts.recordPayment(
        customerId: shop.ahmad,
        amountMinor: amount,
        currencyCode: 'SYP',
        currencyDecimals: 0,
        baseCode: 'SYP',
        baseDecimals: 0,
        method: method,
        at: when,
      );

  Future<int> spend(int amount, DateTime when, {required bool drawer}) async {
    final category = (await expenses.categories()).first;
    return expenses.add(ExpenseDraft(
      categoryId: category.id!,
      amountMinor: amount,
      currencyCode: 'SYP',
      spentAt: when,
      fromDrawer: drawer,
    ));
  }

  Future<InvoiceReturn> giveBack(
    Invoice invoice,
    int line,
    int qty,
    DateTime when, {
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
        now: when,
      );

  /// The table above. Returns invoice A (for what a test adds to it).
  Future<Invoice> seedDay() async {
    Future<void> cost(int productId, int amount) => shop.db.update(
          'products',
          {'cost_minor': amount, 'cost_currency_code': 'SYP'},
          where: 'id = ?',
          whereArgs: [productId],
        );
    await cost(shop.sugarId, 6000);
    await cost(shop.teaId, 2500);

    // Yesterday.
    final y1 = await shop.sell([sugar()], tax: tax, at: DateTime(2026, 11, 24, 12));
    await shop.sell(
      [tea()],
      customer: true,
      paid: 0,
      tax: tax,
      at: DateTime(2026, 11, 24, 13),
    );
    await pay(1000, DateTime(2026, 11, 24, 23, 59, 59));
    await spend(700, DateTime(2026, 11, 24, 23, 59, 59), drawer: true);

    // The day. A is made at the very first moment of it.
    final a = await shop.sell(
      [sugar(qty: 2000), typed('Bag', 1200), typed('Pen', 600)],
      tax: tax,
      at: day,
    );
    final b = await shop.sell(
      [sugar(), tea(qty: 2000)],
      customer: true,
      paid: 10000,
      tax: tax,
      at: at(11),
    );
    await shop.sell(
      [shop.sugar(price: 150, currency: 'USD')],
      customer: true,
      paid: 100,
      currency: 'USD',
      tax: tax,
      at: at(12),
    );
    final v = await shop.sell([tea()], tax: tax, at: at(12, 30));
    await shop.corrections
        .voidInvoice(v.id!, reason: 'wrong item', now: at(12, 40));

    await pay(5000, at(13));
    await pay(2000, at(13, 10), method: PaymentMethod.transfer);
    final mistaken = await pay(3000, at(13, 20));
    await shop.debts.reverse(mistaken.id, reason: 'typed twice');

    await shop.corrections
        .voidInvoice(y1.id!, reason: 'came back', now: at(14));
    await giveBack(a, 0, 1000, at(15));
    await giveBack(b, 1, 1000, at(16), method: RefundMethod.debt);

    await spend(1500, at(17), drawer: true);
    await spend(40000, at(17, 30), drawer: false);

    // Tomorrow, from its very first moment.
    await shop.sell([tea()], tax: tax, at: tomorrow);
    await giveBack(a, 0, 500, DateTime(2026, 11, 26, 9));
    await pay(800, DateTime(2026, 11, 26, 9));
    await spend(900, DateTime(2026, 11, 26, 9), drawer: true);
    return a;
  }

  test('the scenario is the one of the table', () async {
    await seedDay();
    // The dollar sale: $1.50 at 13,000 with $0.50 on Ahmad's account.
    final c = (await shop.db.query('invoices',
            where: 'currency_code = ?', whereArgs: ['USD']))
        .single;
    expect(c['total_minor'], 150);
    expect(c['paid_minor'], 100);
    expect(c['total_base_minor'], 19500);
    expect(c['tax_base_minor'], 3250);
    // The return onto the debt handed no cash back.
    final returns = await shop.db.query('invoice_returns', orderBy: 'id');
    expect([for (final r in returns) r['cash_minor']], [12000, 0, 6000]);
    expect([for (final r in returns) r['debt_minor']], [0, 6000, 0]);
    // What the ledger wrote for the two sales on debt of the day.
    final debts = await shop.db.query(
      'debt_transactions',
      where: "type = 'DEBT' AND created_at >= ?",
      whereArgs: [day.toUtc().millisecondsSinceEpoch],
      orderBy: 'id',
    );
    expect([for (final d in debts) d['amount_base_minor']], [14000, 6500]);
  });

  test('every figure of the day, the tax on and the profit on', () async {
    await seedDay();
    final s = await summaries.forDay(at(20), withProfit: true);

    expect(s.day, day);
    expect(s.currency.code, 'SYP');
    expect(s.currency.decimals, 0);
    expect(s.isEmpty, isFalse);

    expect(s.invoiceCount, 3);
    expect(s.salesBaseMinor, 69300);
    expect(s.returnCount, 2);
    expect(s.returnsBaseMinor, 18000);
    expect(s.netSalesBaseMinor, 51300);

    expect(s.expenseCount, 2);
    expect(s.expensesBaseMinor, 41500);

    expect(s.cashSalesBaseMinor, 48800);
    expect(s.cashRefundsBaseMinor, 24000);
    expect(s.cashExpensesBaseMinor, 1500);
    expect(s.cashPaymentsBaseMinor, 5000);
    // cash sales − cash refunds − drawer expenses + cash debt payments
    expect(s.expectedCashBaseMinor, 48800 - 24000 - 1500 + 5000);
    expect(s.expectedCashBaseMinor, 28300);

    expect(s.newDebtBaseMinor, 20500);
    expect(s.collectedBaseMinor, 7000);

    expect(
      [for (final p in s.topProducts) (p.name, p.amountBaseMinor)],
      [('Sugar', 43500), ('Tea', 6000), ('Bag', 1200)],
    );

    expect(
      s.profit,
      const ProfitFigures(
        netSalesBaseMinor: 42750,
        coveredNetBaseMinor: 41250,
        cogsBaseMinor: 20500,
      ),
    );
    expect(s.profit!.grossProfitBaseMinor, 20750);
    expect(s.profit!.marginBp, 5030);
    expect(s.profit!.coverageBp, 9649);
    expect(hasProfitToShow(s.profit), isTrue);
  });

  test('with the profit reports off there is no profit, the rest is the same',
      () async {
    await seedDay();
    final s = await summaries.forDay(day, withProfit: false);
    expect(s.profit, isNull);
    expect(hasProfitToShow(s.profit), isFalse);
    expect(s.salesBaseMinor, 69300);
    expect(s.expectedCashBaseMinor, 28300);
  });

  test('yesterday and tomorrow have their own figures', () async {
    await seedDay();
    final before = await summaries.forDay(yesterday, withProfit: false);
    // Y1 was voided a day later: it is no sale of the 24th any more, but
    // its money WAS in the drawer that night.
    expect(before.invoiceCount, 1);
    expect(before.salesBaseMinor, 6000);
    expect(before.cashSalesBaseMinor, 12000);
    expect(before.cashRefundsBaseMinor, 0);
    expect(before.cashPaymentsBaseMinor, 1000);
    expect(before.cashExpensesBaseMinor, 700);
    expect(before.expectedCashBaseMinor, 12000 - 700 + 1000);
    expect(before.newDebtBaseMinor, 6000);
    expect(before.collectedBaseMinor, 1000);

    final after = await summaries.forDay(tomorrow, withProfit: false);
    expect(after.invoiceCount, 1);
    expect(after.salesBaseMinor, 6000);
    expect(after.returnCount, 1);
    expect(after.returnsBaseMinor, 6000);
    expect(after.cashSalesBaseMinor, 6000);
    expect(after.cashRefundsBaseMinor, 6000);
    expect(after.cashExpensesBaseMinor, 900);
    expect(after.cashPaymentsBaseMinor, 800);
    expect(after.expectedCashBaseMinor, 6000 - 6000 - 900 + 800);
    expect(after.newDebtBaseMinor, 0);
  });

  test('a sale voided on a later day stays in its own day\'s cash and comes '
      'off the day it was voided', () async {
    await seedDay();
    final late = await shop.sell([tea()], tax: tax, at: at(18));
    var s = await summaries.forDay(day, withProfit: false);
    expect(s.invoiceCount, 4);
    expect(s.cashSalesBaseMinor, 48800 + 6000);

    await shop.corrections.voidInvoice(
      late.id!,
      reason: 'changed their mind',
      now: DateTime(2026, 11, 26, 10),
    );
    s = await summaries.forDay(day, withProfit: false);
    expect(s.invoiceCount, 3, reason: 'no sale of the day any more');
    expect(s.salesBaseMinor, 69300);
    expect(s.cashSalesBaseMinor, 48800 + 6000,
        reason: 'the drawer of that night had it');
    final next = await summaries.forDay(tomorrow, withProfit: false);
    expect(next.cashRefundsBaseMinor, 6000 + 6000,
        reason: 'the return of the 26th and the money of the voided sale');
  });

  test('a sale on debt voided the next day takes back only what was paid',
      () async {
    await seedDay();
    // 24,000 with 10,000 paid, like B.
    final sale = await shop.sell(
      [sugar(qty: 2000)],
      customer: true,
      paid: 10000,
      tax: tax,
      at: at(19),
    );
    await shop.corrections
        .voidInvoice(sale.id!, reason: 'x', now: DateTime(2026, 11, 26, 11));
    final s = await summaries.forDay(day, withProfit: false);
    expect(s.cashSalesBaseMinor, 48800 + 10000);
    expect(s.newDebtBaseMinor, 20500,
        reason: 'its debt entry was cancelled with it');
    final next = await summaries.forDay(tomorrow, withProfit: false);
    expect(next.cashRefundsBaseMinor, 6000 + 10000);
  });

  test('a payment in dollars counts at the rate it was taken at', () async {
    await seedDay();
    await shop.debts.recordPayment(
      customerId: shop.ahmad,
      amountMinor: 50,
      currencyCode: 'USD',
      currencyDecimals: 2,
      rate: const RateFraction(13000, 1),
      baseCode: 'SYP',
      baseDecimals: 0,
      at: at(19),
    );
    final s = await summaries.forDay(day, withProfit: false);
    expect(s.cashPaymentsBaseMinor, 5000 + 6500);
    expect(s.collectedBaseMinor, 7000 + 6500);
  });

  test('a manual debt is new debt and no cash', () async {
    await seedDay();
    await shop.debts.addManualDebt(
      customerId: shop.ahmad,
      amountBaseMinor: 4000,
      at: at(19),
    );
    final s = await summaries.forDay(day, withProfit: false);
    expect(s.newDebtBaseMinor, 24500);
    expect(s.expectedCashBaseMinor, 28300);
  });

  test('a day on which nothing happened is empty', () async {
    await seedDay();
    final s = await summaries.forDay(DateTime(2026, 11, 20), withProfit: true);
    expect(s.isEmpty, isTrue);
    expect(s.day, DateTime(2026, 11, 20));
    expect(s.salesBaseMinor, 0);
    expect(s.expectedCashBaseMinor, 0);
    expect(s.topProducts, isEmpty);
    expect(hasProfitToShow(s.profit), isFalse);
  });

  test('the moment asked for only names its day', () async {
    await seedDay();
    final morning = await summaries.forDay(at(0, 1), withProfit: false);
    final night = await summaries.forDay(
      DateTime(2026, 11, 25, 23, 59, 59),
      withProfit: false,
    );
    expect(morning.day, day);
    expect(night.day, day);
    expect(morning.expectedCashBaseMinor, night.expectedCashBaseMinor);
    expect(localDayOf(DateTime(2026, 11, 25, 23, 59, 59)), day);
  });
}
