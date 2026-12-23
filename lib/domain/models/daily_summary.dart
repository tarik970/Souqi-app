import '../../data/repositories/stats_repository.dart';
import 'activity.dart';
import 'debt_report.dart';
import 'profit.dart';
import 'shift.dart';

/// THE DAILY SUMMARY (app 1.2.0): what one LOCAL day came to, all in the
/// BASE currency — the figures of the evening notification, of the summary
/// screen and of what the owner shares from it.
///
/// Built by `DailySummaryRepository`, which documents every figure.
class DailySummary {
  const DailySummary({
    required this.day,
    required this.currency,
    this.invoiceCount = 0,
    this.salesBaseMinor = 0,
    this.returnCount = 0,
    this.returnsBaseMinor = 0,
    this.profit,
    this.expenseCount = 0,
    this.expensesBaseMinor = 0,
    this.cashSalesBaseMinor = 0,
    this.cashRefundsBaseMinor = 0,
    this.cashExpensesBaseMinor = 0,
    this.cashPaymentsBaseMinor = 0,
    this.newDebtBaseMinor = 0,
    this.collectedBaseMinor = 0,
    this.topProducts = const [],
    this.shifts = const [],
    this.deviceNo,
    this.archivedLeftOut = false,
    this.lowStockCount = 0,
    this.cashSuppliersBaseMinor = 0,
    this.alerts = const [],
  });

  /// THE ALERTS OF THE DAY out of the activity log (app 2.0.4). Empty where
  /// the shop does not want them in here, and for who may not read the log.
  final List<ActivityAlert> alerts;

  /// Paid to suppliers out of the drawer on the day, less what they gave
  /// back into it (app 2.0.1): the fifth part of [expectedCashBaseMinor].
  /// Always 0 in a shop that does not enter what it buys.
  final int cashSuppliersBaseMinor;

  /// SEVERAL DEVICES IN ONE SHOP (app 1.4.1): null = the summary of the
  /// WHOLE SHOP, as this database knows it; otherwise the number of the one
  /// device whose day this is (0 = the main device) — every figure here is
  /// then only what that device recorded.
  final int? deviceNo;

  /// One device's summary of a day that was ARCHIVED: what the database
  /// keeps of such a day is one sum for the whole shop, so the day's
  /// removed invoices are not in these figures.
  final bool archivedLeftOut;

  /// STOCK (app 2.0.0): how many products are at or under their minimum NOW.
  /// Only on the summary of today — of an earlier day nobody knows — and 0
  /// in a shop that keeps no stock: the line is then not there at all.
  final int lowStockCount;

  /// The local midnight that starts the day.
  final DateTime day;

  /// The base currency every amount here is in.
  final ReportCurrency currency;

  /// Invoices of the day that were not voided.
  final int invoiceCount;

  /// What they came to (returns not taken off).
  final int salesBaseMinor;

  /// Return documents DATED on the day, and what they gave back.
  final int returnCount;
  final int returnsBaseMinor;

  /// Sales less returns.
  int get netSalesBaseMinor => salesBaseMinor - returnsBaseMinor;

  /// The day's profit figures; null while the profit reports are off (the
  /// license, or the shop's own switch).
  final ProfitFigures? profit;

  /// Expenses dated on the day, paid from anywhere.
  final int expenseCount;
  final int expensesBaseMinor;

  /// The four parts of [expectedCashBaseMinor].
  final int cashSalesBaseMinor;
  final int cashRefundsBaseMinor;
  final int cashExpensesBaseMinor;
  final int cashPaymentsBaseMinor;

  /// EXPECTED CASH IN THE DRAWER — what the day put into it:
  /// cash sales − cash refunds − expenses paid from the drawer + debt
  /// payments in cash − paid to suppliers. Negative on a day that paid out
  /// more than it took.
  int get expectedCashBaseMinor =>
      cashSalesBaseMinor -
      cashRefundsBaseMinor -
      cashExpensesBaseMinor +
      cashPaymentsBaseMinor -
      cashSuppliersBaseMinor;

  /// Debt made on the day and payments received on it (any method), the
  /// cancelled ones left out — as the statistics count them.
  final int newDebtBaseMinor;
  final int collectedBaseMinor;

  /// The three best sellers of the day, by amount.
  final List<ProductStat> topProducts;

  /// THE SHIFTS OF THE DAY (app 1.3.0), oldest first — always empty while
  /// shifts are off. A CLOSED shift belongs to the day it was closed on (the
  /// day its drawer was counted and its over/short became known), one that
  /// is still open to the day it was opened on.
  final List<Shift> shifts;

  /// The day's over (+) / short (−): the closed shifts' differences added
  /// up, their adjustments included. Null while none of them is closed.
  int? get shiftsDifferenceBaseMinor {
    int? total;
    for (final shift in shifts) {
      final difference = shift.adjustedDifferenceBaseMinor;
      if (difference != null) total = (total ?? 0) + difference;
    }
    return total;
  }

  /// Nothing at all happened on the day.
  bool get isEmpty =>
      shifts.isEmpty &&
      invoiceCount == 0 &&
      returnCount == 0 &&
      expenseCount == 0 &&
      cashRefundsBaseMinor == 0 &&
      cashPaymentsBaseMinor == 0 &&
      cashSuppliersBaseMinor == 0 &&
      newDebtBaseMinor == 0 &&
      collectedBaseMinor == 0;
}

/// The local midnight that starts the day [moment] is on.
DateTime localDayOf(DateTime moment) {
  final local = moment.toLocal();
  return DateTime(local.year, local.month, local.day);
}
