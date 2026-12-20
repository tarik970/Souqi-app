import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/features.dart';
import '../../core/providers.dart';
import '../../core/utils/date_ranges.dart';
import '../../data/repositories/archive_repository.dart';
import '../../data/repositories/stats_repository.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/debt.dart';
import '../products/product_groups.dart';
import '../reports/report_device.dart';

/// The period the statistics screen is showing: a preset, or a custom range.
class StatsPeriod {
  const StatsPeriod({required this.preset, required this.range});

  final ArchivePeriod preset;
  final DateRange range;

  @override
  bool operator ==(Object other) =>
      other is StatsPeriod && other.preset == preset && other.range == range;

  @override
  int get hashCode => Object.hash(preset, range);
}

class StatsPeriodNotifier extends Notifier<StatsPeriod> {
  @override
  StatsPeriod build() => StatsPeriod(
        preset: ArchivePeriod.today,
        range: resolvePeriod(ArchivePeriod.today)!,
      );

  /// [ArchivePeriod.all] and [ArchivePeriod.custom] have no preset dates;
  /// statistics always need a period, so they are ignored here — a custom
  /// range arrives through [setCustomRange].
  void setPreset(ArchivePeriod preset, {DateTime? now}) {
    final range = resolvePeriod(preset, now: now);
    if (range == null) return;
    state = StatsPeriod(preset: preset, range: range);
  }

  /// "Today" chosen yesterday must not stay yesterday: called when the
  /// statistics open and when the app comes back to the front.
  void refreshRelativePeriod({DateTime? now}) {
    final range = resolvePeriod(state.preset, now: now);
    if (range == null || range == state.range) return;
    state = StatsPeriod(preset: state.preset, range: range);
  }

  void setCustomRange(DateTime first, DateTime last) => state = StatsPeriod(
        preset: ArchivePeriod.custom,
        range: customRange(first, last),
      );
}

final statsPeriodProvider =
    NotifierProvider<StatsPeriodNotifier, StatsPeriod>(
  StatsPeriodNotifier.new,
);

/// Whether the breakdown of sales by invoice currency is expanded. Off by
/// default: a single-currency shop never needs it.
class CurrencyBreakdownNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;
}

final currencyBreakdownProvider =
    NotifierProvider<CurrencyBreakdownNotifier, bool>(
  CurrencyBreakdownNotifier.new,
);

/// Everything the statistics screen draws, for one period.
class StatsReport {
  const StatsReport({
    required this.period,
    required this.baseCurrency,
    required this.current,
    required this.previous,
    required this.topBySales,
    required this.topByAmount,
    required this.byCurrency,
    this.renewals = const RenewalStats(count: 0, totalBaseMinor: 0),
    this.topPackages = const [],
    this.topCustomers = const [],
    this.cardSales = const [],
  });

  final StatsPeriod period;

  /// Every amount in this report is in this currency's minor units.
  final Currency baseCurrency;

  final PeriodStats current;

  /// The equal-length period immediately before [current].
  final PeriodStats previous;

  final List<ProductStat> topBySales;
  final List<ProductStat> topByAmount;
  final List<CurrencyTotal> byCurrency;

  /// Renewals of customer accounts in the period (zero when the accounts
  /// feature is off).
  final RenewalStats renewals;

  /// The packages those renewals sold, by number of sales.
  final List<ProductStat> topPackages;

  /// Sales per customer, the biggest first (empty when customers are off).
  final List<CustomerStat> topCustomers;

  /// Prepaid cards sold per product, with the profit where the cost is
  /// known (empty when card stock is off).
  final List<CardSaleStat> cardSales;

  Comparison get totalComparison => Comparison(
        current: current.totalBaseMinor,
        previous: previous.totalBaseMinor,
      );

  /// Something was returned in the period or in the one before it: the
  /// headline figure is then NET sales, with the returns as their own
  /// figure beside it.
  bool get hasReturns => current.returnCount > 0 || previous.returnCount > 0;

  /// Sales less the returns DATED in the period.
  Comparison get netComparison => Comparison(
        current: current.netBaseMinor,
        previous: previous.netBaseMinor,
      );

  /// The period, or the one before it, sold something with tax in it: the
  /// screen then shows net sales without the tax too.
  bool get hasTax =>
      current.taxBaseMinor != 0 || previous.taxBaseMinor != 0;

  /// Net sales without the tax (KDV / VAT).
  Comparison get netExTaxComparison => Comparison(
        current: current.netExTaxBaseMinor,
        previous: previous.netExTaxBaseMinor,
      );

  Comparison get taxComparison => Comparison(
        current: current.taxBaseMinor,
        previous: previous.taxBaseMinor,
      );

  Comparison get returnsComparison => Comparison(
        current: current.returnsBaseMinor,
        previous: previous.returnsBaseMinor,
      );

  Comparison get countComparison => Comparison(
        current: current.invoiceCount,
        previous: previous.invoiceCount,
      );

  Comparison get averageComparison => Comparison(
        current: current.averageBaseMinor,
        previous: previous.averageBaseMinor,
      );

  Comparison get discountComparison => Comparison(
        current: current.discountBaseMinor,
        previous: previous.discountBaseMinor,
      );
}

/// The debt figures of the period on screen: outstanding now, new debt,
/// collected, collection rate, top debtors, aging. Null while the debt
/// ledger is off — a flag that is off shows nothing anywhere.
///
/// Its own provider, beside the sales report: the ledger changes without an
/// invoice (a payment), and the sales report without the ledger.
final debtStatsProvider = FutureProvider<DebtStats?>((ref) async {
  if (!featureOn(Feature.debt)) return null;
  final range = ref.watch(statsPeriodProvider).range;
  return ref.watch(debtRepositoryProvider).stats(
        from: range.from,
        to: range.to,
        now: DateTime.now(),
        // One device's new debt and payments; the balances stay the shop's.
        deviceNo: ref.watch(reportDeviceProvider(ReportArea.stats)),
      );
});

/// The group of products the two tables of the best products are about (app
/// 2.0.1).
final statsGroupProvider =
    NotifierProvider.autoDispose<ProductGroupChoice, int?>(
  ProductGroupChoice.new,
);

/// The best products of the chosen group; null = no group is chosen and the
/// report's own tables are shown.
final statsGroupProductsProvider = FutureProvider.autoDispose<
    ({List<ProductStat> bySales, List<ProductStat> byAmount})?>((ref) async {
  final groupId = ref.watch(statsGroupProvider);
  if (groupId == null) return null;
  // Read again whenever the statistics are.
  ref.listen(statsReportProvider, (previous, next) {
    if (next.isLoading && previous != null && !previous.isLoading) {
      ref.invalidateSelf();
    }
  });
  final range = ref.watch(statsPeriodProvider).range;
  final repository = ref.watch(statsRepositoryProvider);
  final device = ref.watch(reportDeviceProvider(ReportArea.stats));
  final base = await ref.watch(baseCurrencyProvider.future);
  Future<List<ProductStat>> top(ProductRanking ranking) =>
      repository.topProducts(
        from: range.from,
        to: range.to,
        baseDecimals: base.decimalPlaces,
        ranking: ranking,
        withPackaging: featureOn(Feature.packages),
        deviceNo: device,
        groupId: groupId,
      );
  final results = await Future.wait(
    [top(ProductRanking.sales), top(ProductRanking.amount)],
  );
  return (bySales: results[0], byAmount: results[1]);
});

final statsReportProvider = FutureProvider<StatsReport>((ref) async {
  final period = ref.watch(statsPeriodProvider);
  final base = await ref.watch(baseCurrencyProvider.future);
  final repository = ref.watch(statsRepositoryProvider);
  final range = period.range;
  final before = range.previous;
  // SEVERAL DEVICES (app 1.4.1): null = the whole shop; a client's own
  // number on a client; the device chosen on the main device.
  final device = ref.watch(reportDeviceProvider(ReportArea.stats));

  // Aggregate queries, all on idx_invoices_created. They are independent,
  // so they go out together. The customer and renewal ones are only asked
  // for when their feature is on: a flag that is off shows nothing anywhere.
  //
  // ONE wait for all of them. They used to be two groups, the second only
  // listened to at the very end: when the first failed (the database closed
  // under a report still loading) the second failed with nobody listening,
  // and the same failure reached the error log a second time, as an
  // unhandled one.
  final results = await Future.wait<Object>([
    repository.summary(
      from: range.from,
      to: range.to,
      baseDecimals: base.decimalPlaces,
      deviceNo: device,
    ),
    repository.summary(
      from: before.from,
      to: before.to,
      baseDecimals: base.decimalPlaces,
      deviceNo: device,
    ),
    repository.topProducts(
      from: range.from,
      to: range.to,
      baseDecimals: base.decimalPlaces,
      ranking: ProductRanking.sales,
      withPackaging: featureOn(Feature.packages),
      deviceNo: device,
    ),
    repository.topProducts(
      from: range.from,
      to: range.to,
      baseDecimals: base.decimalPlaces,
      ranking: ProductRanking.amount,
      withPackaging: featureOn(Feature.packages),
      deviceNo: device,
    ),
    repository.byCurrency(from: range.from, to: range.to, deviceNo: device),
    featureOn(Feature.accounts)
        ? repository.renewals(
            from: range.from,
            to: range.to,
            deviceNo: device,
          )
        : Future.value(const RenewalStats(count: 0, totalBaseMinor: 0)),
    featureOn(Feature.accounts)
        ? repository.topProducts(
            from: range.from,
            to: range.to,
            baseDecimals: base.decimalPlaces,
            ranking: ProductRanking.sales,
            renewalsOnly: true,
            deviceNo: device,
          )
        : Future.value(const <ProductStat>[]),
    featureOn(Feature.customers)
        ? repository.topCustomers(
            from: range.from,
            to: range.to,
            deviceNo: device,
          )
        : Future.value(const <CustomerStat>[]),
    featureOn(Feature.vouchers)
        ? repository.cardSales(
            from: range.from,
            to: range.to,
            deviceNo: device,
          )
        : Future.value(const <CardSaleStat>[]),
  ]);

  return StatsReport(
    period: period,
    baseCurrency: base,
    current: results[0] as PeriodStats,
    previous: results[1] as PeriodStats,
    topBySales: results[2] as List<ProductStat>,
    topByAmount: results[3] as List<ProductStat>,
    byCurrency: results[4] as List<CurrencyTotal>,
    renewals: results[5] as RenewalStats,
    topPackages: results[6] as List<ProductStat>,
    topCustomers: results[7] as List<CustomerStat>,
    cardSales: results[8] as List<CardSaleStat>,
  );
});
