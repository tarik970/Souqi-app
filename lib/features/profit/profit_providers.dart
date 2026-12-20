import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/features.dart';
import '../../core/providers.dart';
import '../../core/utils/date_ranges.dart';
import '../../data/repositories/profit_repository.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/expense.dart';
import '../../domain/models/profit.dart';
import '../archive/archive_providers.dart';
import '../products/product_groups.dart';
import '../reports/report_device.dart';
import '../returns/returns_providers.dart';
import '../stats/stats_providers.dart';

/// PROFIT REPORTS (app 1.2.0) — what the Profit screen, the profit cards of
/// the statistics and the profit tile of an invoice read.
///
/// ONE PERIOD with the statistics ([statsPeriodProvider]): the Profit screen
/// opens on the period the statistics were showing, and a period picked on
/// either is the period of both.
///
/// Every provider here is `autoDispose` — a report is read again each time
/// its screen opens — and follows the sales statistics ([_followSales]): a
/// sale, a return or a void that refreshes them refreshes these too.

/// Makes the provider that calls it run again whenever the statistics
/// report is read again (the sale screen, a return, a void, a card void
/// all invalidate it) — without waiting for it and without sharing its
/// fate. The reports here are only alive under the statistics screen, whose
/// report is loaded by the time anything can be sold or returned.
void _followSales(Ref ref) {
  ref.listen(statsReportProvider, (previous, next) {
    // The statistics started reading again: so does this report.
    if (next.isLoading && previous != null && !previous.isLoading) {
      ref.invalidateSelf();
    }
  });
}

/// One row of "profit by day / by month".
class ProfitBucket {
  const ProfitBucket({required this.range, required this.figures});

  final DateRange range;
  final ProfitFigures figures;
}

/// How long a period can be and still be told day by day; a longer one is
/// told month by month.
const int profitDailyBucketDays = 31;

/// The pieces a period is told in: its calendar days when it is at most
/// [profitDailyBucketDays] long, otherwise its calendar months (the first
/// and the last cut to the period).
({List<DateRange> ranges, bool monthly}) profitBuckets(DateRange period) {
  final days = <DateRange>[];
  var day = startOfDay(period.from);
  while (day.isBefore(period.to) && days.length <= profitDailyBucketDays) {
    final next = startOfNextDay(day);
    days.add(DateRange(
      day.isBefore(period.from) ? period.from : day,
      next.isAfter(period.to) ? period.to : next,
    ));
    day = next;
  }
  if (days.length <= profitDailyBucketDays) {
    return (ranges: days, monthly: false);
  }
  final months = <DateRange>[];
  var month = startOfMonth(period.from);
  while (month.isBefore(period.to)) {
    final next = DateTime(month.year, month.month + 1);
    months.add(DateRange(
      month.isBefore(period.from) ? period.from : month,
      next.isAfter(period.to) ? period.to : next,
    ));
    month = next;
  }
  return (ranges: months, monthly: true);
}

/// The [count] calendar months that end with the month of [now], the oldest
/// first — the months of the net-profit chart.
List<DateRange> lastMonths(DateTime now, {int count = 12}) => [
      for (var back = count - 1; back >= 0; back--)
        DateRange(
          DateTime(now.year, now.month - back),
          DateTime(now.year, now.month - back + 1),
        ),
    ];

/// The headline of the Profit screen and what its overview lists.
class ProfitReport {
  const ProfitReport({
    required this.period,
    required this.baseCurrency,
    required this.figures,
    required this.expenses,
    required this.buckets,
    required this.monthlyBuckets,
    required this.byKind,
    required this.mostProfitable,
    this.lossesBaseMinor,
  });

  final StatsPeriod period;

  /// Every amount is in this currency's minor units.
  final Currency baseCurrency;

  /// Net sales, the part of them with a cost, and that cost.
  final ProfitFigures figures;

  /// What was spent in the period.
  final ExpenseTotals expenses;

  /// Goods written off or missing in the period, at their cost (app 2.0.1);
  /// null while the shop does not enter its purchases.
  final int? lossesBaseMinor;

  /// NET PROFIT = gross profit − the expenses − the losses of the period.
  int get netProfitBaseMinor =>
      figures.netProfitBaseMinor(expenses.totalBaseMinor) -
      (lossesBaseMinor ?? 0);

  /// The days (or months, [monthlyBuckets]) of the period that sold
  /// something, in order.
  final List<ProfitBucket> buckets;
  final bool monthlyBuckets;

  /// Goods, and cards / services.
  final List<ProfitRow> byKind;

  /// The products with a cost, the biggest gross profit first.
  final List<ProfitRow> mostProfitable;
}

/// Rows of the "most profitable products" table.
const int mostProfitableLimit = 5;

final profitReportProvider =
    FutureProvider.autoDispose<ProfitReport>((ref) async {
  _followSales(ref);
  final period = ref.watch(statsPeriodProvider);
  final base = await ref.watch(baseCurrencyProvider.future);
  final profit = ref.watch(profitRepositoryProvider);
  final expenses = ref.watch(expenseRepositoryProvider);
  final range = period.range;
  final pieces = profitBuckets(range);
  // The same device as the statistics, whose period this screen shares.
  final device = ref.watch(reportDeviceProvider(ReportArea.stats));

  final results = await Future.wait<Object>([
    profit.summary(from: range.from, to: range.to, deviceNo: device),
    expenses.totals(from: range.from, to: range.to, deviceNo: device),
    profit.series(
      [for (final piece in pieces.ranges) (from: piece.from, to: piece.to)],
      deviceNo: device,
    ),
    profit.byKind(from: range.from, to: range.to, deviceNo: device),
    profit.byProduct(
      from: range.from,
      to: range.to,
      limit: mostProfitableLimit,
      costKnownOnly: true,
      deviceNo: device,
    ),
    // With purchases off the report is what it was.
    featureOn(Feature.purchases)
        ? profit.losses([(from: range.from, to: range.to)], deviceNo: device)
        : Future.value(const <int>[]),
  ]);
  final series = results[2] as List<ProfitFigures>;
  return ProfitReport(
    period: period,
    baseCurrency: base,
    figures: results[0] as ProfitFigures,
    expenses: results[1] as ExpenseTotals,
    buckets: [
      for (var i = 0; i < series.length; i++)
        // A day nothing was sold or returned on is no row.
        if (series[i].netSalesBaseMinor != 0 || series[i].hasCost)
          ProfitBucket(range: pieces.ranges[i], figures: series[i]),
    ],
    monthlyBuckets: pieces.monthly,
    byKind: results[3] as List<ProfitRow>,
    mostProfitable: results[4] as List<ProfitRow>,
    lossesBaseMinor: (results[5] as List<int>).firstOrNull,
  );
});

/// The section of the Profit screen that is open.
enum ProfitSection { overview, products, customers, belowCost }

class ProfitSectionNotifier extends Notifier<ProfitSection> {
  @override
  ProfitSection build() => ProfitSection.overview;

  void set(ProfitSection section) => state = section;
}

final profitSectionProvider =
    NotifierProvider.autoDispose<ProfitSectionNotifier, ProfitSection>(
  ProfitSectionNotifier.new,
);

/// How the tables of products and customers are ordered.
class ProfitRankingNotifier extends Notifier<ProfitRanking> {
  @override
  ProfitRanking build() => ProfitRanking.profit;

  void set(ProfitRanking ranking) => state = ranking;
}

final profitRankingProvider =
    NotifierProvider.autoDispose<ProfitRankingNotifier, ProfitRanking>(
  ProfitRankingNotifier.new,
);

/// Rows a table of the Profit screen shows at most.
const int profitTableLimit = 100;

/// The group of products the table is about.
final profitGroupProvider =
    NotifierProvider.autoDispose<ProductGroupChoice, int?>(
  ProductGroupChoice.new,
);

/// Profit per product of the period — every product sold, "cost unknown"
/// ones too — in the chosen order.
final profitProductsProvider =
    FutureProvider.autoDispose<List<ProfitRow>>((ref) {
  _followSales(ref);
  final range = ref.watch(statsPeriodProvider).range;
  return ref.watch(profitRepositoryProvider).byProduct(
        from: range.from,
        to: range.to,
        ranking: ref.watch(profitRankingProvider),
        limit: profitTableLimit,
        groupId: ref.watch(profitGroupProvider),
        deviceNo: ref.watch(reportDeviceProvider(ReportArea.stats)),
      );
});

/// Profit per customer of the period, in the chosen order.
final profitCustomersProvider =
    FutureProvider.autoDispose<List<ProfitRow>>((ref) {
  _followSales(ref);
  final range = ref.watch(statsPeriodProvider).range;
  return ref.watch(profitRepositoryProvider).byCustomer(
        from: range.from,
        to: range.to,
        ranking: ref.watch(profitRankingProvider),
        limit: profitTableLimit,
        deviceNo: ref.watch(reportDeviceProvider(ReportArea.stats)),
      );
});

/// The lines of the period that were sold below their cost.
final profitBelowCostProvider =
    FutureProvider.autoDispose<List<BelowCostLine>>((ref) {
  _followSales(ref);
  final range = ref.watch(statsPeriodProvider).range;
  return ref.watch(profitRepositoryProvider).belowCost(
        from: range.from,
        to: range.to,
        deviceNo: ref.watch(reportDeviceProvider(ReportArea.stats)),
      );
});

/// THE STATISTICS SCREEN: the profit figures of the period it shows. Null
/// while the profit reports are off — a flag that is off reads nothing.
final periodProfitProvider =
    FutureProvider.autoDispose<ProfitFigures?>((ref) async {
  if (!featureOn(Feature.profit)) return null;
  _followSales(ref);
  final range = ref.watch(statsPeriodProvider).range;
  return ref.watch(profitRepositoryProvider).summary(
        from: range.from,
        to: range.to,
        deviceNo: ref.watch(reportDeviceProvider(ReportArea.stats)),
      );
});

/// One month of the net-profit chart.
class MonthNetProfit {
  const MonthNetProfit({
    required this.month,
    required this.figures,
    required this.expensesBaseMinor,
    this.lossesBaseMinor,
  });

  /// The first day of the month.
  final DateTime month;
  final ProfitFigures figures;
  final int expensesBaseMinor;

  /// Goods written off or missing (app 2.0.1); null while the shop does not
  /// enter its purchases.
  final int? lossesBaseMinor;

  /// Gross profit − expenses − losses. Negative in a month that lost money.
  int get netBaseMinor =>
      figures.netProfitBaseMinor(expensesBaseMinor) - (lossesBaseMinor ?? 0);

  /// Nothing sold with a cost, nothing spent and nothing lost: no bar.
  bool get isEmpty =>
      !figures.hasCost &&
      expensesBaseMinor == 0 &&
      (lossesBaseMinor ?? 0) == 0;
}

/// Months the net-profit chart shows.
const int netProfitChartMonths = 12;

/// "Now" for the months of the chart — a provider so a test can stand in
/// any month.
final profitClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// THE STATISTICS SCREEN: gross profit, expenses and net profit of each of
/// the last twelve months, the oldest first — the last one is this month.
/// Empty while the profit reports are off.
final netProfitMonthsProvider =
    FutureProvider.autoDispose<List<MonthNetProfit>>((ref) async {
  if (!featureOn(Feature.profit)) return const [];
  _followSales(ref);
  final months =
      lastMonths(ref.watch(profitClockProvider)(), count: netProfitChartMonths);
  final profit = ref.watch(profitRepositoryProvider);
  final expenses = ref.watch(expenseRepositoryProvider);
  final device = ref.watch(reportDeviceProvider(ReportArea.stats));
  final results = await Future.wait<Object>([
    profit.series(
      [for (final month in months) (from: month.from, to: month.to)],
      deviceNo: device,
    ),
    Future.wait([
      for (final month in months)
        expenses.totals(from: month.from, to: month.to, deviceNo: device),
    ]),
    featureOn(Feature.purchases)
        ? profit.losses(
            [for (final month in months) (from: month.from, to: month.to)],
            deviceNo: device,
          )
        : Future.value(const <int>[]),
  ]);
  final figures = results[0] as List<ProfitFigures>;
  final spent = results[1] as List<ExpenseTotals>;
  final lost = results[2] as List<int>;
  return [
    for (var i = 0; i < months.length; i++)
      MonthNetProfit(
        month: months[i].from,
        figures: figures[i],
        expensesBaseMinor: spent[i].totalBaseMinor,
        lossesBaseMinor: lost.isEmpty ? null : lost[i],
      ),
  ];
});

/// The profit of one invoice, net of what was returned from it. Read again
/// after a return from it or its void (both reload the invoice).
final invoiceProfitProvider =
    FutureProvider.autoDispose.family<InvoiceProfit, int>((ref, invoiceId) {
  ref
    ..watch(archivedInvoiceProvider(invoiceId))
    ..watch(invoiceReturnsProvider(invoiceId));
  return ref.watch(profitRepositoryProvider).ofInvoice(invoiceId);
});
