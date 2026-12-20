import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/document_number.dart';
import '../../core/format/region_format.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/on_open_and_resume.dart';
import '../../data/repositories/profit_repository.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/product.dart';
import '../../domain/models/profit.dart';
import '../../l10n/generated/app_localizations.dart';
import '../archive/invoice_detail_screen.dart';
import '../products/product_groups.dart';
import '../reports/report_device.dart';
import '../security/admin_lock.dart';
import '../stats/stats_period_bar.dart';
import '../stats/stats_providers.dart';
import 'profit_providers.dart';
import 'profit_widgets.dart';

/// THE PROFIT REPORT (app 1.2.0): what the shop earned in a period.
///
///     gross profit = net sales − cost of goods sold
///     net profit   = gross profit − the expenses of the period
///
/// - NET SALES are after line discounts, the pro-rata share of the invoice
///   discount and the returns, WITHOUT the tax; a voided invoice counts
///   nowhere, a return counts on the day of the return.
/// - A product WITHOUT A COST has no profit: it is listed as "cost unknown",
///   left out of every profit figure, and the COVERAGE line says how much of
///   the sales the profit speaks for.
/// - Every amount is in the BASE currency, from the figures each sale stored
///   when it was made.
///
/// FOR THE OWNER: opened from the statistics, behind the same PIN ("PIN to
/// open settings, archive and statistics") with the same session
/// ([AdminLockGate]). It shows the period the statistics show.
///
/// The catalog has no product categories; "by kind" (goods, and cards /
/// services) is the one split it has.
class ProfitScreen extends ConsumerWidget {
  const ProfitScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final section = ref.watch(profitSectionProvider);

    return AdminLockGate(
      title: l10n.profitTitle,
      permission: Permission.viewCostProfit,
      child: Scaffold(
        appBar: AppBar(
          // "Today" follows the day, as on the statistics.
          title: OnOpenAndResume(
            action: () =>
                ref.read(statsPeriodProvider.notifier).refreshRelativePeriod(),
            child: Text(l10n.profitTitle),
          ),
        ),
        body: Column(
          children: [
            const StatsPeriodBar(keyPrefix: 'profit-period'),
            // The same device as the statistics (app 1.4.1): chosen on the
            // main device, a client's own on a client.
            const ReportDeviceBar(
              area: ReportArea.stats,
              padding: EdgeInsets.fromLTRB(12, 4, 12, 0),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
              child: Row(
                children: [
                  for (final value in ProfitSection.values) ...[
                    if (value != ProfitSection.values.first)
                      const SizedBox(width: 8),
                    ChoiceChip(
                      key: ValueKey('profit-section-${value.name}'),
                      label: Text(_sectionLabel(l10n, value)),
                      selected: section == value,
                      onSelected: (_) =>
                          ref.read(profitSectionProvider.notifier).set(value),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: switch (section) {
                ProfitSection.overview => const _Overview(),
                ProfitSection.products => Column(
                    children: [
                      ProductGroupBar(
                        selected: ref.watch(profitGroupProvider),
                        onSelected: ref.read(profitGroupProvider.notifier).set,
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                      ),
                      Expanded(
                        child: _Table(
                          keyName: 'profit-products',
                          rows: ref.watch(profitProductsProvider),
                        ),
                      ),
                    ],
                  ),
                ProfitSection.customers => _Table(
                    keyName: 'profit-customers',
                    rows: ref.watch(profitCustomersProvider),
                  ),
                ProfitSection.belowCost => const _BelowCost(),
              },
            ),
          ],
        ),
      ),
    );
  }

  static String _sectionLabel(AppLocalizations l10n, ProfitSection section) =>
      switch (section) {
        ProfitSection.overview => l10n.profitSectionOverview,
        ProfitSection.products => l10n.profitSectionProducts,
        ProfitSection.customers => l10n.profitSectionCustomers,
        ProfitSection.belowCost => l10n.profitSectionBelowCost,
      };
}

/// Formats base-currency amounts for the screen.
String Function(int) _moneyOf(Currency? base, String locale) =>
    (minor) => formatMinor(
          minor,
          decimals: base?.decimalPlaces ?? 0,
          locale: locale,
          symbol: base == null
              ? ''
              : (base.symbol.isEmpty ? base.code : base.symbol),
        );

/// The facts under a row's name and what stands at its end, for a product,
/// a customer, a kind, a day or a month.
({String facts, String trailing, Color? color, bool muted}) _rowParts(
  BuildContext context,
  ProfitFigures figures,
  String Function(int) money,
  String locale,
) {
  final l10n = AppLocalizations.of(context);
  final theme = Theme.of(context);
  final sales = l10n.profitRowSales(money(figures.netSalesBaseMinor));
  if (!figures.hasCost) {
    // Nothing of it has a cost: no profit is made up for it.
    return (
      facts: sales,
      trailing: l10n.profitCostUnknown,
      color: null,
      muted: true,
    );
  }
  final coverage = figures.coverageBp;
  return (
    facts: [
      sales,
      l10n.profitRowCost(money(figures.cogsBaseMinor)),
      ?marginLine(l10n, figures, locale),
      // A cost entered part way through the period, or on some of its
      // lines only.
      if (!figures.isFullyCovered && coverage != null)
        l10n.profitRowCovers(coveragePercentText(l10n, coverage, locale)),
    ].join(' · '),
    trailing: money(figures.grossProfitBaseMinor),
    color: profitColor(theme, figures.grossProfitBaseMinor),
    muted: false,
  );
}

class _FiguresRow extends ConsumerWidget {
  const _FiguresRow({
    super.key,
    required this.title,
    required this.figures,
    required this.money,
  });

  final String title;
  final ProfitFigures figures;
  final String Function(int) money;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(appLocaleProvider).languageCode;
    final parts = _rowParts(context, figures, money, locale);
    return ProfitTableRow(
      title: title,
      facts: parts.facts,
      trailing: parts.trailing,
      trailingColor: parts.color,
      trailingMuted: parts.muted,
    );
  }
}

class _Overview extends ConsumerWidget {
  const _Overview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final report = ref.watch(profitReportProvider);

    return report.when(
      skipLoadingOnReload: true,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, stack) => LoadErrorView(e, stack),
      data: (data) {
        final money = _moneyOf(data.baseCurrency, locale);
        final figures = data.figures;
        final coverage = figures.coverageBp;
        final net = data.netProfitBaseMinor;
        final days = shortDateFormat(locale);
        final months = DateFormat.yMMM(locale);
        return ListView(
          key: const ValueKey('profit-overview'),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: StatsPeriodHeader(
                range: data.period.range,
                baseCurrencyCode: data.baseCurrency.code,
              ),
            ),
            Card(
              key: const ValueKey('profit-headline'),
              margin: const EdgeInsets.symmetric(vertical: 4),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ProfitFigureRow(
                      label: l10n.profitNetSales,
                      hint: l10n.profitNetSalesHint,
                      value: money(figures.netSalesBaseMinor),
                      valueKey: const ValueKey('profit-net-sales'),
                    ),
                    if (figures.hasCost) ...[
                      ProfitFigureRow(
                        label: l10n.profitCogs,
                        value: money(figures.cogsBaseMinor),
                        valueKey: const ValueKey('profit-cogs'),
                      ),
                      ProfitFigureRow(
                        label: l10n.profitGross,
                        hint: marginLine(l10n, figures, locale),
                        value: money(figures.grossProfitBaseMinor),
                        big: true,
                        color:
                            profitColor(theme, figures.grossProfitBaseMinor),
                        valueKey: const ValueKey('profit-gross'),
                      ),
                    ],
                    ProfitFigureRow(
                      label: l10n.profitExpenses,
                      value: money(data.expenses.totalBaseMinor),
                      valueKey: const ValueKey('profit-expenses'),
                    ),
                    if (data.lossesBaseMinor case final losses?)
                      ProfitFigureRow(
                        label: l10n.profitLosses,
                        hint: l10n.profitLossesHint,
                        value: money(losses),
                        valueKey: const ValueKey('profit-losses'),
                      ),
                    const Divider(height: 16),
                    ProfitFigureRow(
                      label: l10n.profitNet,
                      hint: data.lossesBaseMinor == null
                          ? l10n.profitNetHint
                          : l10n.profitNetHintLosses,
                      value: money(net),
                      big: true,
                      color: profitColor(theme, net),
                      valueKey: const ValueKey('profit-net'),
                    ),
                    if (!figures.hasCost)
                      ProfitNote(
                        key: const ValueKey('profit-no-cost'),
                        icon: Icons.info_outline,
                        text: l10n.profitNoCost,
                      )
                    else if (!figures.isFullyCovered && coverage != null)
                      ProfitNote(
                        key: const ValueKey('profit-coverage'),
                        icon: Icons.pie_chart_outline,
                        text: l10n.profitCoverage(
                          coveragePercentText(l10n, coverage, locale),
                        ),
                      ),
                    if (figures.includesArchived)
                      ProfitNote(
                        key: const ValueKey('profit-archived'),
                        icon: Icons.inventory_2_outlined,
                        text: l10n.profitArchivedNote,
                      ),
                    if (figures.archivedLeftOut)
                      ProfitNote(
                        key: const ValueKey('report-archived-left-out'),
                        icon: Icons.inventory_2_outlined,
                        text: l10n.reportDeviceArchivedNote,
                      ),
                  ],
                ),
              ),
            ),
            if (data.buckets.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(l10n.statsNoData, textAlign: TextAlign.center),
              )
            else
              ProfitCard(
                key: const ValueKey('profit-buckets'),
                title:
                    data.monthlyBuckets ? l10n.profitByMonth : l10n.profitByDay,
                children: [
                  for (final bucket in data.buckets)
                    _FiguresRow(
                      key: ValueKey(
                        'profit-bucket-'
                        '${bucket.range.from.year}-${bucket.range.from.month}'
                        '-${bucket.range.from.day}',
                      ),
                      title: (data.monthlyBuckets ? months : days)
                          .format(bucket.range.from),
                      figures: bucket.figures,
                      money: money,
                    ),
                ],
              ),
            if (data.byKind.isNotEmpty)
              ProfitCard(
                key: const ValueKey('profit-by-kind'),
                title: l10n.profitByKind,
                children: [
                  for (final row in data.byKind)
                    _FiguresRow(
                      key: ValueKey('profit-kind-${row.groupKey}'),
                      title: row.groupKey == ProductKind.service.db
                          ? l10n.kindService
                          : l10n.kindGoods,
                      figures: row.figures,
                      money: money,
                    ),
                ],
              ),
            if (data.mostProfitable.isNotEmpty)
              ProfitCard(
                key: const ValueKey('profit-most-profitable'),
                title: l10n.profitMostProfitable,
                children: [
                  for (final row in data.mostProfitable)
                    _FiguresRow(
                      key: ValueKey('profit-top-${row.groupKey}'),
                      title: row.name,
                      figures: row.figures,
                      money: money,
                    ),
                ],
              ),
          ],
        );
      },
    );
  }
}

/// The table of products or of customers, with its order.
class _Table extends ConsumerWidget {
  const _Table({required this.keyName, required this.rows});

  final String keyName;
  final AsyncValue<List<ProfitRow>> rows;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final ranking = ref.watch(profitRankingProvider);
    final money = _moneyOf(ref.watch(baseCurrencyProvider).value, locale);

    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
          child: Row(
            children: [
              for (final value in ProfitRanking.values) ...[
                if (value != ProfitRanking.values.first)
                  const SizedBox(width: 8),
                FilterChip(
                  key: ValueKey('profit-sort-${value.name}'),
                  label: Text(switch (value) {
                    ProfitRanking.profit => l10n.profitSortProfit,
                    ProfitRanking.margin => l10n.profitSortMargin,
                    ProfitRanking.sales => l10n.profitSortSales,
                  }),
                  selected: ranking == value,
                  onSelected: (_) =>
                      ref.read(profitRankingProvider.notifier).set(value),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: rows.when(
            skipLoadingOnReload: true,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, stack) => LoadErrorView(e, stack),
            data: (data) => data.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child:
                          Text(l10n.statsNoData, textAlign: TextAlign.center),
                    ),
                  )
                : ListView.builder(
                    key: ValueKey(keyName),
                    padding: const EdgeInsets.only(top: 4, bottom: 24),
                    itemCount: data.length,
                    itemBuilder: (context, index) => _FiguresRow(
                      key: ValueKey('$keyName-${data[index].groupKey}'),
                      title: data[index].name,
                      figures: data[index].figures,
                      money: money,
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

/// SOLD BELOW COST: the lines that earned less than they cost. A tap opens
/// the invoice.
class _BelowCost extends ConsumerWidget {
  const _BelowCost();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final money = _moneyOf(ref.watch(baseCurrencyProvider).value, locale);
    final lines = ref.watch(profitBelowCostProvider);
    final dates = shortDateFormat(locale);

    return lines.when(
      skipLoadingOnReload: true,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, stack) => LoadErrorView(e, stack),
      data: (data) => ListView.builder(
        key: const ValueKey('profit-below-cost'),
        padding: const EdgeInsets.only(top: 4, bottom: 24),
        itemCount: data.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                data.isEmpty
                    ? l10n.profitNoBelowCost
                    : l10n.profitBelowCostHint,
                key: ValueKey(
                  data.isEmpty ? 'profit-below-none' : 'profit-below-hint',
                ),
                style: theme.textTheme.bodySmall,
              ),
            );
          }
          final line = data[index - 1];
          final quantity = [
            formatQuantity(line.qtyThousandths, locale: locale),
            ?line.unitName,
          ].join(' ');
          return ProfitTableRow(
            key: ValueKey('profit-below-$index'),
            title: line.productName,
            facts: [
              l10n.invoiceNoLabel(
                documentNumber(
                  formatMinor(line.seriesNo, decimals: 0, locale: locale),
                  line.seriesPrefix,
                ),
              ),
              dates.format(line.soldAt),
              quantity,
              l10n.profitBelowEarned(money(line.netBaseMinor)),
              l10n.profitRowCost(money(line.costBaseMinor)),
            ].join(' · '),
            trailing: l10n.profitBelowLoss(money(line.lossBaseMinor)),
            trailingColor: theme.colorScheme.error,
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => InvoiceDetailScreen(invoiceId: line.invoiceId),
            )),
          );
        },
      ),
    );
  }
}
