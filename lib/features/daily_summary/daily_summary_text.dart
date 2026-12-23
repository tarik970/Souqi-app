import '../../core/format/region_format.dart';
import '../../core/l10n/languages.dart';
import '../../core/money/money_format.dart';
import '../../core/platform/report_platform.dart';
import '../../data/repositories/daily_summary_repository.dart';
import '../../domain/models/daily_summary.dart';
import '../../l10n/generated/app_localizations.dart';
import '../activity/alert_text.dart';

/// The words of the daily summary — the notification, the text the owner
/// shares, and the pieces the screen and the paper have in common. Pure:
/// no Flutter widgets, no database, no locale data (the background engine
/// of the daily job builds the notification with it).
///
/// [language] is the APP language everywhere here: the summary speaks to
/// the owner, not to a customer.

/// An amount of [summary] as it is written: "1.250,00 ₺".
String summaryMoney(DailySummary summary, int baseMinor, String language) =>
    formatMinor(
      baseMinor,
      decimals: summary.currency.decimals,
      locale: language,
      symbol: summary.currency.label,
    );

/// Basis points as a whole percent, in the digits of [language]: "87".
String summaryPercent(int basisPoints, String language) {
  final whole = (basisPoints.abs() + 50) ~/ 100;
  return formatMinor(
    basisPoints < 0 ? -whole : whole,
    decimals: 0,
    locale: language,
  );
}

/// A count in the digits of [language].
String summaryCount(int count, String language) =>
    formatMinor(count, decimals: 0, locale: language);

/// "Today" when [summary] is of the day [now] is on, else its date.
String summaryDayLabel(
  AppLocalizations l10n,
  DailySummary summary, {
  required DateTime now,
  required String language,
}) =>
    summary.day == localDayOf(now)
        ? l10n.dailySummaryToday
        : paperDate(summary.day, language: language);

/// THE NOTIFICATION: "Today: sales X, profit Y, cash Z". The profit is left
/// out while the profit reports are off and on a day none of whose sales
/// has a cost. THE LOCK SCREEN shows only the title — the figures are the
/// shop's own business.
ReportNotice dailySummaryNotice(
  AppLocalizations l10n,
  DailySummary summary, {
  required DateTime now,
  required String language,
  required String channelName,
}) {
  final day = summaryDayLabel(l10n, summary, now: now, language: language);
  final sales = summaryMoney(summary, summary.netSalesBaseMinor, language);
  final cash = summaryMoney(summary, summary.expectedCashBaseMinor, language);
  final profit = summary.profit;
  return ReportNotice(
    slot: ReportNoticeSlot.summary,
    channelName: channelName,
    title: l10n.dailySummaryTitle,
    text: hasProfitToShow(profit)
        ? l10n.dailySummaryNoticeText(
            day,
            sales,
            summaryMoney(summary, profit!.grossProfitBaseMinor, language),
            cash,
          )
        : l10n.dailySummaryNoticeTextNoProfit(day, sales, cash),
    publicTitle: l10n.dailySummaryTitle,
  );
}

/// One "label: value" line of the summary.
typedef SummaryLine = ({String label, String value});

/// The lines of the three blocks of a summary, as the screen, the paper and
/// the shared text all show them — one place decides what is told.
class SummaryLines {
  SummaryLines(
    this.l10n,
    this.summary, {
    required this.language,
    required this.debtOn,
  });

  final AppLocalizations l10n;
  final DailySummary summary;
  final String language;

  /// The debt ledger is on (`featureOn(Feature.debt)`): its two lines are
  /// shown. Off, they are only when there is something in them.
  final bool debtOn;

  String _money(int minor) => summaryMoney(summary, minor, language);

  /// Sales, returns, net sales, invoices and the profit. The notes of the
  /// profit ([margin], [coverage]) belong right under it, [expenses] after
  /// them.
  List<SummaryLine> get sales {
    final s = summary;
    final profit = s.profit;
    return [
      (label: l10n.dailySummarySales, value: _money(s.salesBaseMinor)),
      if (s.returnCount > 0 || s.returnsBaseMinor != 0)
        (label: l10n.dailySummaryReturns, value: _money(s.returnsBaseMinor)),
      (label: l10n.dailySummaryNetSales, value: _money(s.netSalesBaseMinor)),
      (
        label: l10n.dailySummaryInvoices,
        value: summaryCount(s.invoiceCount, language),
      ),
      if (profit != null)
        (
          label: l10n.dailySummaryGrossProfit,
          value: profit.hasCost
              ? _money(profit.grossProfitBaseMinor)
              : l10n.dailySummaryProfitUnknown,
        ),
    ];
  }

  /// The day's expenses: always while the profit reports are on, otherwise
  /// only on a day that has some.
  SummaryLine? get expenses {
    final s = summary;
    if (s.profit == null && s.expenseCount == 0) return null;
    return (
      label: l10n.dailySummaryExpenses,
      value: _money(s.expensesBaseMinor),
    );
  }

  /// "Margin 25%", or null without a profit.
  String? get margin {
    final bp = summary.profit?.marginBp;
    if (!hasProfitToShow(summary.profit) || bp == null) return null;
    return l10n.dailySummaryMargin(summaryPercent(bp, language));
  }

  /// "Profit covers 87% of sales" — only when it does not cover all of
  /// them.
  String? get coverage {
    final profit = summary.profit;
    if (!hasProfitToShow(profit) || profit!.isFullyCovered) return null;
    final bp = profit.coverageBp;
    if (bp == null) return null;
    return l10n.dailySummaryProfitCoverage(summaryPercent(bp, language));
  }

  /// The headline of the cash block.
  SummaryLine get expectedCash => (
        label: l10n.dailySummaryExpectedCash,
        value: _money(summary.expectedCashBaseMinor),
      );

  /// What the expected cash is made of; a part that is zero is left out
  /// (but for the cash sales, the one a day always has).
  List<SummaryLine> get cashParts {
    final s = summary;
    return [
      (label: l10n.dailySummaryCashSales, value: _money(s.cashSalesBaseMinor)),
      if (s.cashPaymentsBaseMinor != 0)
        (
          label: l10n.dailySummaryCashPayments,
          value: _money(s.cashPaymentsBaseMinor),
        ),
      if (s.cashRefundsBaseMinor != 0)
        (
          label: l10n.dailySummaryCashRefunds,
          value: _money(-s.cashRefundsBaseMinor),
        ),
      if (s.cashExpensesBaseMinor != 0)
        (
          label: l10n.dailySummaryCashExpenses,
          value: _money(-s.cashExpensesBaseMinor),
        ),
      // Paid to suppliers out of the drawer (app 2.0.1).
      if (s.cashSuppliersBaseMinor != 0)
        (
          label: l10n.shiftCashSuppliers,
          value: _money(-s.cashSuppliersBaseMinor),
        ),
    ];
  }

  /// New debt and payments collected.
  List<SummaryLine> get debts {
    final s = summary;
    if (!debtOn && s.newDebtBaseMinor == 0 && s.collectedBaseMinor == 0) {
      return const [];
    }
    return [
      (label: l10n.dailySummaryNewDebt, value: _money(s.newDebtBaseMinor)),
      (label: l10n.dailySummaryCollected, value: _money(s.collectedBaseMinor)),
    ];
  }

  /// "Over 500", "Short 500" or "Exact" — a shift's difference, in base.
  String _difference(int minor) => minor == 0
      ? l10n.shiftExact
      : minor > 0
          ? l10n.shiftOver(_money(minor))
          : l10n.shiftShort(_money(-minor));

  static String _clock(DateTime moment) {
    final local = moment.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(local.hour)}:${two(local.minute)}';
  }

  /// THE SHIFTS OF THE DAY (nothing while shifts are off): "Shift 12 ·
  /// Ahmad · 09:05–17:30" → its over/short, or "Open now".
  List<SummaryLine> get shifts => [
        for (final shift in summary.shifts)
          (
            label: [
              l10n.shiftNumber(localizeDigitShapes(shift.displayNo, language)),
              if ((shift.userName ?? '').trim().isNotEmpty)
                shift.userName!.trim(),
              localizeDigitShapes(
                shift.closedAt == null
                    ? _clock(shift.openedAt)
                    : '${_clock(shift.openedAt)}–${_clock(shift.closedAt!)}',
                language,
              ),
            ].join(' · '),
            value: shift.adjustedDifferenceBaseMinor == null
                ? l10n.shiftDailyOpenNow
                : _difference(shift.adjustedDifferenceBaseMinor!),
          ),
      ];

  /// The day's over/short, all closed shifts together; null while none of
  /// the day's shifts is closed.
  SummaryLine? get shiftsTotal {
    final total = summary.shiftsDifferenceBaseMinor;
    if (total == null) return null;
    return (label: l10n.shiftTotalDifference, value: _difference(total));
  }

  /// "Products low in stock" → how many (app 2.0.0); null while none is, and
  /// in a shop that keeps no stock.
  SummaryLine? get lowStock => summary.lowStockCount == 0
      ? null
      : (
          label: l10n.stkSummaryLow,
          value: summaryCount(summary.lowStockCount, language),
        );

  /// THE ALERTS OF THE DAY (app 2.0.4): "3 voids by Ahmad", "Cash short by
  /// 5,000 by Sami on B".
  List<String> get alerts => [
        for (final alert in summary.alerts)
          capitalizeFirst(
            activityAlertText(l10n, alert, locale: language, money: _money),
            language,
          ),
      ];

  /// "Sugar" → its amount, the best seller first.
  List<SummaryLine> get topProducts => [
        for (final product in summary.topProducts)
          (label: product.name, value: _money(product.amountBaseMinor)),
      ];
}

/// THE SUMMARY AS TEXT, for the share sheet (WhatsApp): the shop, the date
/// and every line of the screen. The owner sends it; the app never does.
///
/// [deviceLine] (app 1.4.1): "Device: B · Counter 2" for the summary of ONE
/// device (`reportDeviceLineProvider`) — whoever receives it must not take
/// one counter's day for the shop's. Null for the whole shop's.
String dailySummaryText(
  AppLocalizations l10n,
  DailySummary summary, {
  required String language,
  required bool debtOn,
  String shopName = '',
  String? deviceLine,
}) {
  final lines = SummaryLines(l10n, summary, language: language, debtOn: debtOn);
  String line(SummaryLine l) => '${l.label}: ${l.value}';
  final shop = shopName.trim();
  final expenses = lines.expenses;
  final out = <String>[
    shop.isEmpty ? l10n.dailySummaryTitle : '$shop — ${l10n.dailySummaryTitle}',
    paperDate(summary.day, language: language),
    ?deviceLine,
    '',
    ...lines.sales.map(line),
    ?lines.margin,
    ?lines.coverage,
    if (expenses != null) line(expenses),
    '',
    line(lines.expectedCash),
    ...lines.cashParts.map(line),
  ];
  final debts = lines.debts;
  if (debts.isNotEmpty) {
    out
      ..add('')
      ..addAll(debts.map(line));
  }
  final shifts = lines.shifts;
  if (shifts.isNotEmpty) {
    out
      ..add('')
      ..add('${l10n.shiftsTitle}:')
      ..addAll(shifts.map(line));
    if (lines.shiftsTotal case final total?) out.add(line(total));
  }
  final alerts = lines.alerts;
  if (alerts.isNotEmpty) {
    out
      ..add('')
      ..add('${l10n.actAlertsTitle}:')
      ..addAll(alerts.map((alert) => '• $alert'));
  }
  final top = lines.topProducts;
  if (top.isNotEmpty) {
    out
      ..add('')
      ..add('${l10n.dailySummaryTopProducts}:');
    for (var i = 0; i < top.length; i++) {
      out.add('${summaryCount(i + 1, language)}. ${top[i].label} — '
          '${top[i].value}');
    }
  }
  if (lines.lowStock case final low?) {
    out
      ..add('')
      ..add(line(low));
  }
  return out.join('\n');
}
