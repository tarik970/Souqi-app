import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/expense.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';

import 'correction_test_kit.dart';

/// A return of [qty] thousandths of line [index] of [invoice], in cash.
ReturnDraft returnOfLine(Invoice invoice, int index, int qty) => ReturnDraft(
      invoiceId: invoice.id!,
      lines: [
        ReturnLineRequest(
          invoiceItemId: invoice.items[index].id!,
          qtyThousandths: qty,
        ),
      ],
    );

/// A MONTH OF A SHOP THAT KNOWS ITS COSTS, for the tests of the profit
/// reports — small enough to work out by hand. Every amount is in pounds
/// (the base currency, no decimals).
///
/// Costs: sugar 6,000 a kilo, tea 2,500, the ADSL package 30,000; a "Bag"
/// typed into a sale is no product and has NO cost.
///
/// | when    | invoice                                  | net    | cost   |
/// |---------|------------------------------------------|--------|--------|
/// | 20 Oct  | D: 1 kg sugar                            |  8,000 |  6,000 |
/// | 10 Nov  | A (Ahmad): 2 kg sugar + 1 tea            | 19,000 | 14,500 |
/// | 10 Nov  | B: 2 tea at 2,000 (BELOW COST) + a bag   |  5,000 |  5,000 + ? |
/// | 12 Nov  | C (Ahmad, his account): ADSL             | 35,000 | 30,000 |
/// | 15 Nov  | return from A: 1 kg sugar                | −8,000 | −6,000 |
///
/// Expenses: 2,500 on 5 October, 3,000 on 5 November.
///
/// NOVEMBER: net sales 51,000 · covered 50,000 (the bag is not) · cost of
/// goods 43,500 · GROSS PROFIT 6,500 (margin 13.0 %, coverage 98 %) ·
/// expenses 3,000 · NET PROFIT 3,500.
/// OCTOBER: gross profit 2,000 · expenses 2,500 · NET −500.
class ProfitScenario {
  ProfitScenario._(this.a, this.b, this.c, this.d, this.returned);

  final Invoice a;
  final Invoice b;
  final Invoice c;
  final Invoice d;
  final InvoiceReturn returned;

  static final november = (DateTime(2026, 11), DateTime(2026, 11, 30));
  static final october = (DateTime(2026, 10), DateTime(2026, 10, 31));

  /// "Today" of the tests: the months of the chart end with November 2026.
  static final today = DateTime(2026, 11, 28, 10);

  static Future<void> setCost(TestShop shop, int productId, int cost) =>
      shop.db.update(
        'products',
        {'cost_minor': cost, 'cost_currency_code': 'SYP'},
        where: 'id = ?',
        whereArgs: [productId],
      );

  static Future<int> spend(TestShop shop, int amount, DateTime at) async {
    final expenses = ExpenseRepository(shop.db);
    final rent = (await expenses.categories()).first;
    return expenses.add(ExpenseDraft(
      categoryId: rent.id!,
      amountMinor: amount,
      currencyCode: 'SYP',
      spentAt: at,
    ));
  }

  static Future<ProfitScenario> seed(TestShop shop) async {
    await setCost(shop, shop.sugarId, 6000);
    await setCost(shop, shop.teaId, 2500);
    await setCost(shop, shop.packageId, 30000);

    final d = await shop.sell([shop.sugar()], at: DateTime(2026, 10, 20, 12));
    final a = await shop.sell(
      [shop.sugar(qty: 2000), shop.tea()],
      customer: true,
      at: DateTime(2026, 11, 10, 12),
    );
    final b = await shop.sell(
      [
        shop.tea(qty: 2000, price: 2000),
        const CartLine(
          name: 'Bag',
          unitPriceMinor: 1000,
          priceCurrencyCode: 'SYP',
          qtyThousandths: 1000,
        ),
      ],
      at: DateTime(2026, 11, 10, 15),
    );
    final c = await shop.sell(
      [shop.package()],
      withAccount: true,
      at: DateTime(2026, 11, 12, 12),
    );
    final returned = await shop.corrections.saveReturn(
      returnOfLine(a, 0, 1000),
      now: DateTime(2026, 11, 15, 10),
    );
    await spend(shop, 2500, DateTime(2026, 10, 5, 9));
    await spend(shop, 3000, DateTime(2026, 11, 5, 9));
    return ProfitScenario._(a, b, c, d, returned);
  }

  /// A day of September 2026 whose invoices were ARCHIVED: 4 invoices of
  /// 100,000 in all and a return of 5,000; 90,000 of the sales and the
  /// whole return had a cost (60,000 and 3,000).
  ///
  /// September: net sales 95,000 · covered 85,000 · cost of goods 57,000 ·
  /// gross profit 28,000.
  static Future<void> archiveSeptember(TestShop shop) async {
    final run = await shop.db.insert('archive_runs', {
      'created_at': DateTime(2026, 11, 1).millisecondsSinceEpoch,
      'range_from': DateTime(2026, 9).toUtc().millisecondsSinceEpoch,
      'range_to': DateTime(2026, 10).toUtc().millisecondsSinceEpoch,
      'label': '2026-09',
      'invoice_count': 4,
      'return_count': 1,
      'total_base_minor': 100000,
      'file_name': 'souqi-2026-09.souqi-archive',
      'completed_at': DateTime(2026, 11, 1).millisecondsSinceEpoch,
    });
    await shop.db.insert('archived_days', {
      'archive_id': run,
      'day_start': DateTime(2026, 9, 14).toUtc().millisecondsSinceEpoch,
      'invoice_count': 4,
      'total_base_minor': 100000,
      'return_count': 1,
      'returns_base_minor': 5000,
      'returns_net_base_minor': 5000,
      'covered_net_base_minor': 90000,
      'cogs_base_minor': 60000,
      'returned_net_base_minor': 5000,
      'returned_cogs_base_minor': 3000,
    });
  }
}
