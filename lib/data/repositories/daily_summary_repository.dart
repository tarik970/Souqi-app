import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/activity.dart';
import '../../domain/models/daily_summary.dart';
import '../../domain/models/debt_report.dart';
import '../../domain/models/profit.dart';
import '../../domain/models/shift.dart';
import 'activity_alerts.dart';
import 'debt_repository.dart';
import 'device_scope.dart';
import 'profit_repository.dart';
import 'settings_repository.dart';
import 'shift_repository.dart';
import 'stats_repository.dart';
import 'stock_repository.dart';

/// THE DAILY SUMMARY (app 1.2.0): the figures of ONE local day — from the
/// midnight that starts it to the next — all in the BASE currency, each a
/// SQL sum over the stored snapshots. It only READS: the background engine
/// of the daily job runs it too.
///
/// WHAT EACH FIGURE IS
///
/// - SALES, RETURNS, NET SALES, INVOICES: exactly the statistics' figures
///   for the day (`StatsRepository.summary`) — invoices by their own date,
///   voided ones left out; returns by the date of the RETURN.
/// - GROSS PROFIT (only while the profit reports are on): the day's
///   `ProfitRepository.summary` — net sales without the tax less the cost of
///   what was sold, with its coverage.
/// - EXPENSES: every expense dated on the day, whatever it was paid from.
/// - NEW DEBT, PAYMENTS COLLECTED: the statistics' ledger figures for the
///   day (`DebtRepository.periodQuery`) — debits that are not opening
///   balances, and payments by any method, the cancelled ones left out.
/// - TOP PRODUCTS: the three best sellers by amount, net of returns.
///
/// EXPECTED CASH IN THE DRAWER — what the day put into the drawer:
///
///       cash sales − cash refunds − drawer expenses + cash debt payments
///       − paid to suppliers
///
/// - CASH SALES: what each sale of the day took in money — its total less
///   the part charged to the customer's account (`total − paid_minor`, at
///   the invoice's own rate, the very amount of its DEBT ledger entry). A
///   sale saved without the payment sheet (`paid_minor` NULL) was paid in
///   full. Credit a customer used is not money: it is inside the charged
///   part. A sale VOIDED THE SAME DAY took nothing; one voided on a LATER
///   day still counts here — its money was in the drawer that night — and
///   comes off the day it was voided:
/// - CASH REFUNDS: the cash part of every return dated on the day
///   (`cash_minor`, at the return's rate — never the part taken off a debt
///   or kept as credit), plus the money of every sale of an EARLIER day
///   that was voided on this day.
/// - DRAWER EXPENSES: the day's expenses marked "paid from the cash drawer".
/// - CASH DEBT PAYMENTS: PAYMENT entries of the ledger dated on the day whose
///   method is cash (or was never recorded), the reversed ones left out — a
///   reversed payment is a correction and counts nowhere, as in the
///   statistics. Transfers and "other" never reach the drawer.
///
/// - PAID TO SUPPLIERS (app 2.0.1): what was taken out of the drawer for
///   goods, on the day it was WRITTEN DOWN (a payment can be dated like the
///   supplier's paper, but the money left today), less what suppliers gave
///   back — and a payment that was cancelled comes back on the day it was.
///
/// Not in it, because the app is never told: change floats, money taken
/// out by the owner, a manual debt that was a cash loan.
///
/// THE SHIFTS OF THE DAY (app 1.3.0, only while shifts are on): who, when,
/// and each one's over/short — see `DailySummary.shifts`. The figures above
/// stay the DAY's; a shift's own are on its report.
///
/// SEVERAL DEVICES IN ONE SHOP (app 1.4.1): without a device the summary is
/// the WHOLE SHOP's as this database knows it — on the main device, every
/// device's sales, returns, expenses, payments and shifts that have reached
/// it. With `deviceNo` every figure is narrowed to what that device
/// recorded (`DeviceScope`): its drawer, its sales, its shifts.
class DailySummaryRepository {
  DailySummaryRepository(this._db);

  final Database _db;

  /// Products in the "top products" list.
  static const int topProductsLimit = 3;

  static int _ms(DateTime at) => at.toUtc().millisecondsSinceEpoch;

  static int _pow10(int exp) {
    var value = 1;
    for (var i = 0; i < exp; i++) {
      value *= 10;
    }
    return value;
  }

  /// 10^decimal_places of a document's own currency (joined in as `c`); a
  /// currency deleted since counts 0 decimals, as an unknown one is stored.
  static const String _currencyPow10 =
      'CASE COALESCE(c.decimal_places, 0) '
      'WHEN 0 THEN 1 WHEN 1 THEN 10 WHEN 2 THEN 100 WHEN 3 THEN 1000 '
      'ELSE 10000 END';

  /// [amount] of the document aliased [doc] in base minor units, at the
  /// document's own stored rate — integers only, rounded half-up: the same
  /// arithmetic as `toBaseMinor`, so it equals what the ledger stored.
  static String _toBase(String amount, String doc, int basePow10) =>
      '(($amount) * $doc.rate_num * $basePow10 * 2 '
      '+ $doc.rate_den * ($_currencyPow10)) '
      '/ ($doc.rate_den * ($_currencyPow10) * 2)';

  /// The MONEY a sale took, in base: its total less what was charged to the
  /// customer's account.
  static String _cashOfSale(int basePow10) =>
      'i.total_base_minor - CASE '
      'WHEN i.paid_minor IS NULL OR i.paid_minor >= i.total_minor THEN 0 '
      'ELSE ${_toBase('i.total_minor - i.paid_minor', 'i', basePow10)} END';

  /// The CASH a return handed back, in base.
  static String _cashOfReturn(int basePow10) =>
      'CASE WHEN r.cash_minor >= r.refund_minor THEN r.refund_base_minor '
      'ELSE ${_toBase('r.cash_minor', 'r', basePow10)} END';

  Future<ReportCurrency> _baseCurrency() async {
    final code = await SettingsRepository(_db)
        .getString(SettingsKeys.baseCurrencyCode);
    final rows = await _db.query(
      'currencies',
      columns: ['symbol', 'decimal_places'],
      where: 'code = ?',
      whereArgs: [code],
      limit: 1,
    );
    if (rows.isEmpty) return ReportCurrency(code: code, symbol: '', decimals: 0);
    return ReportCurrency(
      code: code,
      symbol: (rows.first['symbol'] as String?) ?? '',
      decimals: (rows.first['decimal_places'] as int?) ?? 0,
    );
  }

  /// The summary of the local day [day] is on. [withProfit]: the profit
  /// reports are on (`featureOn(Feature.profit)`). [withShifts]: shifts are
  /// on (`featureOn(Feature.shifts)`) — the day's shifts are read too.
  /// [withStock]: the shop keeps stock (`featureOn(Feature.inventory)`) —
  /// how many products are low is read too, for today's summary.
  /// [withAlerts]: whoever it is for may see the whole activity log.
  Future<DailySummary> forDay(
    DateTime day, {
    required bool withProfit,
    bool withShifts = false,
    bool withStock = false,
    bool withAlerts = false,
    int? deviceNo,
  }) async {
    final sale = DeviceScope.number('i.invoice_no', deviceNo);
    final from = localDayOf(day);
    // The next local midnight — not "+24 hours": a day is 23 or 25 hours
    // long when the clocks change.
    final to = DateTime(from.year, from.month, from.day + 1);
    final fromMs = _ms(from);
    final toMs = _ms(to);
    final currency = await _baseCurrency();
    final pow = _pow10(currency.decimals);

    final stats = StatsRepository(_db);
    final period = await stats.summary(
      from: from,
      to: to,
      baseDecimals: currency.decimals,
      deviceNo: deviceNo,
    );
    final top = await stats.topProducts(
      from: from,
      to: to,
      baseDecimals: currency.decimals,
      ranking: ProductRanking.amount,
      limit: topProductsLimit,
      deviceNo: deviceNo,
    );

    int n(List<Map<String, Object?>> rows, String key) =>
        (rows.first[key] as int?) ?? 0;

    // Cash sales: the sales of the day that were not voided before it ended.
    final cashSales = await _db.rawQuery(
      'SELECT COALESCE(SUM(${_cashOfSale(pow)}), 0) AS cash '
      'FROM invoices i LEFT JOIN currencies c ON c.code = i.currency_code '
      'WHERE i.created_at >= ? AND i.created_at < ? '
      'AND (i.voided_at IS NULL OR i.voided_at >= ?)$sale',
      [fromMs, toMs, toMs],
    );
    // Cash refunds: the returns of the day…
    final returned = await _db.rawQuery(
      'SELECT COALESCE(SUM(${_cashOfReturn(pow)}), 0) AS cash '
      'FROM invoice_returns r '
      'LEFT JOIN currencies c ON c.code = r.currency_code '
      'WHERE r.created_at >= ? AND r.created_at < ?'
      '${DeviceScope.number('r.return_no', deviceNo)}',
      [fromMs, toMs],
    );
    // …and the sales of an earlier day voided on this one.
    final voided = await _db.rawQuery(
      'SELECT COALESCE(SUM(${_cashOfSale(pow)}), 0) AS cash '
      'FROM invoices i LEFT JOIN currencies c ON c.code = i.currency_code '
      'WHERE i.voided_at >= ? AND i.voided_at < ? AND i.created_at < ?$sale',
      [fromMs, toMs, fromMs],
    );
    final expenses = await _db.rawQuery(
      'SELECT COUNT(*) AS n, COALESCE(SUM(amount_base_minor), 0) AS total, '
      'COALESCE(SUM(CASE WHEN from_drawer = 1 THEN amount_base_minor '
      'ELSE 0 END), 0) AS drawer '
      'FROM expenses WHERE spent_at >= ? AND spent_at < ?'
      '${DeviceScope.stamp('device_id', deviceNo)}',
      [fromMs, toMs],
    );
    final cashPayments = await _db.rawQuery(
      'SELECT COALESCE(SUM(t.amount_base_minor), 0) AS cash '
      'FROM debt_transactions t '
      'WHERE t.created_at >= ? AND t.created_at < ? '
      "AND t.type = 'PAYMENT' "
      "AND (t.payment_method IS NULL OR t.payment_method = 'CASH') "
      'AND NOT EXISTS (SELECT 1 FROM debt_transactions rv '
      '  WHERE rv.reverses_id = t.id)'
      '${DeviceScope.ledger('t', deviceNo)}',
      [fromMs, toMs],
    );
    final suppliers = await _db.rawQuery(
      'SELECT COALESCE(SUM(-direction * COALESCE(amount_base_minor, 0)), 0) '
      'AS cash FROM supplier_transactions '
      'WHERE from_drawer = 1 AND created_at >= ? AND created_at < ?'
      '${DeviceScope.stamp('device_id', deviceNo)}',
      [fromMs, toMs],
    );
    final ledger = await _db.rawQuery(
      DebtRepository.periodQueryFor(deviceNo),
      [fromMs, toMs],
    );

    return DailySummary(
      day: from,
      currency: currency,
      invoiceCount: period.invoiceCount,
      salesBaseMinor: period.totalBaseMinor,
      returnCount: period.returnCount,
      returnsBaseMinor: period.returnsBaseMinor,
      profit: withProfit
          ? await ProfitRepository(_db).summary(
              from: from,
              to: to,
              deviceNo: deviceNo,
            )
          : null,
      expenseCount: n(expenses, 'n'),
      expensesBaseMinor: n(expenses, 'total'),
      cashSalesBaseMinor: n(cashSales, 'cash'),
      cashRefundsBaseMinor: n(returned, 'cash') + n(voided, 'cash'),
      cashExpensesBaseMinor: n(expenses, 'drawer'),
      cashPaymentsBaseMinor: n(cashPayments, 'cash'),
      cashSuppliersBaseMinor: n(suppliers, 'cash'),
      newDebtBaseMinor: n(ledger, 'new_debt'),
      collectedBaseMinor: n(ledger, 'collected'),
      topProducts: top,
      shifts: withShifts ? await _shiftsOf(from, to, deviceNo) : const [],
      deviceNo: deviceNo,
      archivedLeftOut: period.archivedLeftOut,
      lowStockCount:
          withStock && from == localDayOf(ShopClock.now()) ? await _low() : 0,
      alerts: withAlerts ? await _alerts(from, to, deviceNo) : const [],
    );
  }

  /// What the activity log says of the day that the owner wants to know (app
  /// 2.0.4) — nothing while the shop does not want it in here.
  Future<List<ActivityAlert>> _alerts(
    DateTime from,
    DateTime to,
    int? deviceNo,
  ) async {
    final alerts = ActivityAlerts(_db);
    final limits = await alerts.limits();
    if (!limits.inSummary) return const [];
    return alerts.between(
      from,
      to,
      limits: limits,
      reach: (userId: null, deviceNo: deviceNo),
    );
  }

  /// Where this device sells from: the products at or under their minimum.
  Future<int> _low() async {
    final stock = StockRepository(_db);
    final place = await stock.here();
    return place == null ? 0 : await stock.lowCount(locationId: place.id);
  }

  /// The shifts of the day: the ones CLOSED on it and the ones opened on it
  /// that are still open, oldest first.
  Future<List<Shift>> _shiftsOf(
    DateTime from,
    DateTime to,
    int? deviceNo,
  ) async {
    final repo = ShiftRepository(_db);
    final closed = await repo.list(
      from: from,
      to: to,
      open: false,
      byClosing: true,
      limit: 100000,
      deviceNo: deviceNo,
    );
    final open = await repo.list(
      from: from,
      to: to,
      open: true,
      deviceNo: deviceNo,
    );
    return [...closed, ...open]
      ..sort((a, b) => a.openedAt.compareTo(b.openedAt));
  }
}

/// Whether [figures] has a profit worth telling: something of the day's
/// sales has a cost.
bool hasProfitToShow(ProfitFigures? figures) =>
    figures != null && figures.hasCost;
