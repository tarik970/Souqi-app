import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/on_open_and_resume.dart';
import '../../core/widgets/load_error_view.dart';
import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../data/repositories/archive_repository.dart';
import '../../data/repositories/stats_repository.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/pricing.dart';
import '../../l10n/generated/app_localizations.dart';
import '../daily_summary/daily_summary_screen.dart';
import '../debts/debt_stats_card.dart';
import '../products/product_groups.dart';
import '../reports/report_device.dart';
import '../security/admin_lock.dart';
import 'stats_period_bar.dart';
import 'stats_profit_cards.dart';
import 'stats_user_card.dart';
import 'stats_providers.dart';

/// Sales statistics for a period, against the period before it.
///
/// Every amount is in the BASE currency, taken from the figures each invoice
/// stored at the time of the sale. Today's exchange rate never moves last
/// month's total.
class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  /// The periods statistics offer. "All" is left out: a total with nothing
  /// to compare it against is not a statistic.
  static const List<ArchivePeriod> periods = statsPeriods;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final report = ref.watch(statsReportProvider);

    // Behind the PIN when "PIN to open settings, archive and statistics" is
    // on (see AdminLockGate); with it off the gate is not there at all.
    return AdminLockGate(
      title: l10n.navStats,
      permission: Permission.viewStatistics,
      child: Scaffold(
      appBar: AppBar(
        // "Today" follows the day: see refreshRelativePeriod.
        title: OnOpenAndResume(
          action: () =>
              ref.read(statsPeriodProvider.notifier).refreshRelativePeriod(),
          child: Text(l10n.navStats),
        ),
        // Today's summary (1.2.0); nothing while its feature is off.
        actions: const [DailySummaryAction()],
      ),
      body: Column(
        children: [
          const StatsPeriodBar(),
          // SEVERAL DEVICES (app 1.4.1): the main device chooses whose
          // figures; a client is told these are its own. Nothing at all on
          // a device that is on its own.
          const ReportDeviceBar(area: ReportArea.stats),
          Expanded(
            child: report.when(
              data: (data) => _Report(report: data),
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, stack) => LoadErrorView(e, stack),
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _Report extends ConsumerWidget {
  const _Report({required this.report});

  final StatsReport report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);
    final base = report.baseCurrency;
    final showByCurrency = ref.watch(currencyBreakdownProvider);
    // The best products, of one group when one is chosen (2.0.1).
    final group = ref.watch(statsGroupProvider);
    final ofGroup = ref.watch(statsGroupProductsProvider).value;

    String money(int minor) => formatMinor(
          minor,
          decimals: base.decimalPlaces,
          locale: locale,
          symbol: base.symbol.isEmpty ? base.code : base.symbol,
        );
    String count(int value) =>
        formatMinor(value, decimals: 0, locale: locale);

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              StatsPeriodHeader(
                range: report.period.range,
                baseCurrencyCode: base.code,
              ),
              // ARCHIVED DAYS (app 1.2.0): invoices that were exported to an
              // archive file and removed are still in the figures below —
              // the database kept their sums per day — but no longer in the
              // tables of products and customers.
              if (report.current.includesArchived)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    key: const ValueKey('stats-archived-note'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.inventory_2_outlined,
                        size: 16,
                        color: theme.colorScheme.outline,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.profitStatsArchivedNote,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              // ONE DEVICE's figures of a period with archived days: what
              // is kept of those days is the whole shop's — left out.
              if (report.current.archivedLeftOut)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: ReportArchivedLeftOutNote(),
                ),
            ],
          ),
        ),
        // NET SALES = sales − returns, the returns counted on the day they
        // were made. Without any return the two are the same number and the
        // card keeps its old name. Voided invoices are in neither.
        _StatCard(
          keyName: 'stats-total',
          label: report.hasReturns ? l10n.statsNetSales : l10n.statsTotalSales,
          value: money(report.current.netBaseMinor),
          comparison: report.netComparison,
          format: money,
          emphasize: true,
        ),
        // SALES EXCLUDING TAX — only for a shop that shows the tax on its
        // invoices (Settings → Invoice → Legal & tax): what the sales of
        // the period are worth without it, and the tax itself.
        if (report.hasTax) ...[
          _StatCard(
            keyName: 'stats-ex-tax',
            label: l10n.statsSalesExTax(l10n.taxNameDefault),
            value: money(report.current.netExTaxBaseMinor),
            comparison: report.netExTaxComparison,
            format: money,
          ),
          _StatCard(
            keyName: 'stats-tax',
            label: l10n.statsTaxTotal(l10n.taxNameDefault),
            value: money(report.current.taxBaseMinor),
            comparison: report.taxComparison,
            format: money,
          ),
        ],
        if (report.hasReturns) ...[
          _StatCard(
            keyName: 'stats-gross',
            label: l10n.statsSalesBeforeReturns,
            value: money(report.current.totalBaseMinor),
            comparison: report.totalComparison,
            format: money,
          ),
          _StatCard(
            keyName: 'stats-returns',
            label: l10n.statsReturnsCount(count(report.current.returnCount)),
            value: money(report.current.returnsBaseMinor),
            comparison: report.returnsComparison,
            format: money,
          ),
        ],
        _StatCard(
          keyName: 'stats-count',
          label: l10n.statsInvoiceCount,
          value: count(report.current.invoiceCount),
          comparison: report.countComparison,
          format: count,
        ),
        _StatCard(
          keyName: 'stats-average',
          label: l10n.statsAverageInvoice,
          value: money(report.current.averageBaseMinor),
          comparison: report.averageComparison,
          format: money,
        ),
        _StatCard(
          keyName: 'stats-discounts',
          label: l10n.statsTotalDiscounts,
          value: money(report.current.discountBaseMinor),
          comparison: report.discountComparison,
          format: money,
        ),
        // PROFIT (app 1.2.0), while the profit reports are on: the gross
        // profit of the period, this month's net profit and the months of
        // the last year. Nothing at all for a shop that never switched
        // them on.
        StatsProfitCards(baseCurrency: base),
        // Cards sold: counted from the codes themselves, so the figures
        // are still here after the invoices of the period were deleted.
        if (featureOn(Feature.vouchers) && report.cardSales.isNotEmpty)
          _RowsCard(
            keyName: 'stats-cards',
            title: l10n.statsCardsSold,
            rows: [
              for (final card in report.cardSales)
                (
                  title: card.name,
                  subtitle: [
                    l10n.cardsCount(card.count, count(card.count)),
                    if (card.hasProfit)
                      card.profitIsPartial
                          ? l10n.statsCardsProfitPartial(
                              money(card.profitBaseMinor),
                              count(card.costKnownCount),
                            )
                          : l10n.statsCardsProfit(money(card.profitBaseMinor)),
                  ].join(' · '),
                  trailing: money(card.revenueBaseMinor),
                ),
            ],
          ),
        if (report.current.invoiceCount == 0)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(l10n.statsNoData, textAlign: TextAlign.center),
          )
        else ...[
          ProductGroupBar(
            selected: group,
            onSelected: ref.read(statsGroupProvider.notifier).set,
            padding: const EdgeInsets.symmetric(vertical: 4),
          ),
          _ProductTable(
            keyName: 'stats-top-sales',
            title: l10n.statsTopBySales,
            rows: group == null
                ? report.topBySales
                : ofGroup?.bySales ?? const [],
            trailing: (p) =>
                l10n.statsSalesCount(p.salesCount, count(p.salesCount)),
          ),
          _ProductTable(
            keyName: 'stats-top-amount',
            title: l10n.statsTopByAmount,
            rows: group == null
                ? report.topByAmount
                : ofGroup?.byAmount ?? const [],
            trailing: (p) => money(p.amountBaseMinor),
          ),
          // Renewals and customers: only when the feature is on AND the
          // period has any — a grocery shop's statistics stay as they were.
          if (featureOn(Feature.accounts) && report.renewals.count > 0)
            _RowsCard(
              keyName: 'stats-renewals',
              title: l10n.statsRenewals,
              rows: [
                (
                  title: l10n.statsInvoicesCount(
                    report.renewals.count,
                    count(report.renewals.count),
                  ),
                  subtitle: null,
                  trailing: money(report.renewals.totalBaseMinor),
                ),
              ],
            ),
          if (featureOn(Feature.accounts) && report.topPackages.isNotEmpty)
            _RowsCard(
              keyName: 'stats-top-packages',
              title: l10n.statsTopPackages,
              rows: [
                for (final package in report.topPackages)
                  (
                    title: package.name,
                    subtitle: l10n.statsSalesCount(
                      package.salesCount,
                      count(package.salesCount),
                    ),
                    trailing: money(package.amountBaseMinor),
                  ),
              ],
            ),
          if (featureOn(Feature.customers) && report.topCustomers.isNotEmpty)
            _RowsCard(
              keyName: 'stats-top-customers',
              title: l10n.statsTopCustomers,
              rows: [
                for (final customer in report.topCustomers)
                  (
                    title: customer.name,
                    subtitle: l10n.statsInvoicesCount(
                      customer.invoiceCount,
                      count(customer.invoiceCount),
                    ),
                    trailing: money(customer.totalBaseMinor),
                  ),
              ],
            ),
          SwitchListTile(
            key: const ValueKey('stats-by-currency-switch'),
            title: Text(l10n.statsShowByCurrency),
            value: showByCurrency,
            onChanged: (_) =>
                ref.read(currencyBreakdownProvider.notifier).toggle(),
          ),
          if (showByCurrency) _CurrencyBreakdown(rows: report.byCurrency),
        ],
        // PER USER (app 1.3.0): sales, returns, discounts, voids and — with
        // shifts — over/short for each user. Nothing in a shop without
        // users. There whether or not anything was sold: a void or a return
        // of an older sale is somebody's too.
        StatsUserCard(
          baseCurrency: base,
          includesArchived: report.current.includesArchived,
        ),
        // The debt ledger's figures: there whether or not anything was sold
        // in the period — a payment is not a sale.
        const DebtStatsCard(),
      ],
    );
  }
}

/// One headline figure with its comparison against the previous period.
class _StatCard extends ConsumerWidget {
  const _StatCard({
    required this.keyName,
    required this.label,
    required this.value,
    required this.comparison,
    required this.format,
    this.emphasize = false,
  });

  final String keyName;
  final String label;
  final String value;
  final Comparison comparison;

  /// Formats the previous period's figure the same way as [value].
  final String Function(int) format;

  final bool emphasize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);

    final percent = comparison.percent;
    // The direction is carried by an icon AND by words. Colour is only ever
    // the third signal: a thermal-printed page, a grey-scale screen or a
    // colour-blind reader must all still get it.
    final (icon, trend) = switch (comparison.direction) {
      TrendDirection.up => (
          Icons.arrow_upward,
          percent == null
              ? l10n.statsTrendNew
              : l10n.statsTrendUp(_percentText(percent, locale)),
        ),
      TrendDirection.down => (
          Icons.arrow_downward,
          percent == null
              ? l10n.statsTrendGone
              : l10n.statsTrendDown(_percentText(percent, locale)),
        ),
      TrendDirection.flat => (Icons.remove, l10n.statsTrendFlat),
    };

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
              value,
              key: ValueKey('$keyName-value'),
              style: (emphasize
                      ? theme.textTheme.headlineMedium
                      : theme.textTheme.headlineSmall)
                  ?.copyWith(
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(icon, size: 16, color: theme.colorScheme.outline),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '$trend · ${l10n.statsPreviousValue(format(comparison.previous))}',
                    key: ValueKey('$keyName-trend'),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// One decimal place, localized ("12.5", "١٢٫٥").
  static String _percentText(double percent, String locale) => formatMinor(
        (percent.abs() * 10).round(),
        decimals: 1,
        locale: locale,
      );
}

/// "240 قطعة = 20 كرتونة": the quantity of [stat] in its base unit and — for
/// a product that has packages — as its first package. Just the number for
/// a product with no unit.
String statQuantityLine(ProductStat stat, String locale) {
  final packaging = stat.packaging;
  final base = [
    formatQuantity(stat.qtyThousandths, locale: locale),
    ?packaging?.baseUnitFor(locale),
  ].join(' ');
  final factor = packaging?.packageFactorThousandths;
  final package = packaging?.packageFor(locale);
  if (factor == null || package == null) return base;
  final packages = formatQuantity(
    packagesOfBaseQuantity(stat.qtyThousandths, factor),
    locale: locale,
  );
  return '$base = $packages $package';
}

class _ProductTable extends ConsumerWidget {
  const _ProductTable({
    required this.keyName,
    required this.title,
    required this.rows,
    required this.trailing,
  });

  final String keyName;
  final String title;
  final List<ProductStat> rows;
  final String Function(ProductStat) trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    if (rows.isEmpty) return const SizedBox.shrink();
    return Card(
      key: ValueKey(keyName),
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(title, style: theme.textTheme.titleSmall),
          ),
          for (final row in rows)
            ListTile(
              dense: true,
              title: Text(row.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              // An item that was sold without ever being saved as a product
              // is still a row here, grouped by its normalized name.
              //
              // WHOLESALE (packages on): a product says how much of it was
              // sold, in its base unit and as packages.
              subtitle: row.productId == null
                  ? Text(l10n.statsUnsavedItemBadge)
                  : row.packaging == null
                      ? null
                      : Text(
                          statQuantityLine(
                            row,
                            ref.watch(appLocaleProvider).languageCode,
                          ),
                          key: ValueKey('$keyName-qty-${row.productId}'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
              trailing: Text(
                trailing(row),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
        ],
      ),
    );
  }
}

/// A titled card of "name … amount" rows: renewals, top packages, sales per
/// customer.
class _RowsCard extends StatelessWidget {
  const _RowsCard({
    required this.keyName,
    required this.title,
    required this.rows,
  });

  final String keyName;
  final String title;
  final List<({String title, String? subtitle, String trailing})> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      key: ValueKey(keyName),
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(title, style: theme.textTheme.titleSmall),
          ),
          for (final row in rows)
            ListTile(
              dense: true,
              title: Text(
                row.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: row.subtitle == null ? null : Text(row.subtitle!),
              trailing: Text(
                row.trailing,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
        ],
      ),
    );
  }
}

class _CurrencyBreakdown extends ConsumerWidget {
  const _CurrencyBreakdown({required this.rows});

  final List<CurrencyTotal> rows;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);
    final currencies = ref.watch(currenciesProvider).value ?? const <Currency>[];

    return Card(
      key: const ValueKey('stats-by-currency'),
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(l10n.statsByCurrency, style: theme.textTheme.titleSmall),
          ),
          for (final row in rows)
            ListTile(
              dense: true,
              title: Text(row.currencyCode),
              subtitle: Text(
                '${l10n.statsInvoiceCount}: '
                '${formatMinor(row.invoiceCount, decimals: 0, locale: locale)}',
              ),
              trailing: Text(
                formatMinor(
                  row.totalMinor,
                  decimals: currencies
                          .where((c) => c.code == row.currencyCode)
                          .firstOrNull
                          ?.decimalPlaces ??
                      0,
                  locale: locale,
                  symbol: row.currencyCode,
                ),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
        ],
      ),
    );
  }
}
