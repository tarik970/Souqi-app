import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../domain/models/currency.dart';
import '../../l10n/generated/app_localizations.dart';
import '../profit/profit_providers.dart';
import '../profit/profit_screen.dart';
import '../profit/profit_widgets.dart';

/// PROFIT ON THE STATISTICS (app 1.2.0) — three cards, only while the profit
/// reports are on:
///
/// - the GROSS PROFIT of the period on screen, with its margin, the coverage
///   when part of the sales has no cost, and the way into the profit report;
/// - the NET PROFIT OF THIS MONTH: gross profit − expenses;
/// - NET PROFIT MONTH BY MONTH, the last twelve months as bars — a month
///   that lost money hangs below the line.
///
/// The statistics are behind "PIN to open settings, archive and statistics"
/// when that is on (`AdminLockGate` around the screen), so these figures are
/// the owner's exactly as the sales figures above them are.
class StatsProfitCards extends ConsumerWidget {
  const StatsProfitCards({super.key, required this.baseCurrency});

  final Currency baseCurrency;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!featureOn(Feature.profit)) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final figures = ref.watch(periodProfitProvider).value;
    final months = ref.watch(netProfitMonthsProvider).value ?? const [];

    String money(int minor) => formatMinor(
          minor,
          decimals: baseCurrency.decimalPlaces,
          locale: locale,
          symbol: baseCurrency.symbol.isEmpty
              ? baseCurrency.code
              : baseCurrency.symbol,
        );

    final coverage = figures?.coverageBp;
    final thisMonth = months.isEmpty ? null : months.last;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Card(
          key: const ValueKey('stats-profit'),
          margin: const EdgeInsets.symmetric(vertical: 4),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.profitGross, style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                if (figures == null)
                  const SizedBox(height: 32)
                else if (!figures.hasCost)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: Text(
                      l10n.profitNoCost,
                      key: const ValueKey('stats-profit-no-cost'),
                      style: theme.textTheme.bodyMedium,
                    ),
                  )
                else ...[
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      money(figures.grossProfitBaseMinor),
                      key: const ValueKey('stats-profit-value'),
                      maxLines: 1,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color:
                            profitColor(theme, figures.grossProfitBaseMinor),
                      ),
                    ),
                  ),
                  if (marginLine(l10n, figures, locale) case final margin?)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        margin,
                        key: const ValueKey('stats-profit-margin'),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  if (!figures.isFullyCovered && coverage != null)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ProfitNote(
                        key: const ValueKey('stats-profit-coverage'),
                        icon: Icons.pie_chart_outline,
                        text: l10n.profitCoverage(
                          coveragePercentText(l10n, coverage, locale),
                        ),
                      ),
                    ),
                ],
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    key: const ValueKey('stats-profit-open'),
                    onPressed: () =>
                        Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => const ProfitScreen(),
                    )),
                    icon: const Icon(Icons.trending_up),
                    label: Text(l10n.profitOpenReport),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (thisMonth != null)
          Card(
            key: const ValueKey('stats-net-month'),
            margin: const EdgeInsets.symmetric(vertical: 4),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.profitMonthNetTitle,
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      money(thisMonth.netBaseMinor),
                      key: const ValueKey('stats-net-month-value'),
                      maxLines: 1,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: profitColor(theme, thisMonth.netBaseMinor),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    [
                      '${l10n.profitGross}: '
                          '${money(thisMonth.figures.grossProfitBaseMinor)}',
                      '${l10n.profitExpenses}: '
                          '${money(thisMonth.expensesBaseMinor)}',
                      if (thisMonth.lossesBaseMinor case final losses?)
                        '${l10n.profitLosses}: ${money(losses)}',
                    ].join(' · '),
                    key: const ValueKey('stats-net-month-parts'),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        if (months.isNotEmpty)
          NetProfitChart(months: months, money: money),
      ],
    );
  }
}

/// NET PROFIT MONTH BY MONTH: one bar per month, the oldest at the start of
/// the line (the right, in Arabic) and this month at its end. A profit
/// stands on the line, a loss hangs below it — in another colour, and with
/// its minus sign in the figures under the chart, which name the month that
/// was tapped (this month, until one is).
///
/// Drawn with plain boxes in a `Row`: no chart library, and the direction of
/// the text turns it around by itself.
class NetProfitChart extends ConsumerStatefulWidget {
  const NetProfitChart({super.key, required this.months, required this.money});

  final List<MonthNetProfit> months;
  final String Function(int) money;

  /// The height the bars share.
  static const double barsHeight = 112;

  @override
  ConsumerState<NetProfitChart> createState() => _NetProfitChartState();
}

class _NetProfitChartState extends ConsumerState<NetProfitChart> {
  /// The month that was tapped; null = the last one.
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final months = widget.months;
    final selected =
        (_selected ?? months.length - 1).clamp(0, months.length - 1);

    // The line sits where the tallest profit and the deepest loss leave it:
    // on the floor of the chart while no month lost money.
    var top = 0;
    var bottom = 0;
    for (final month in months) {
      final net = month.netBaseMinor;
      if (net > top) top = net;
      if (-net > bottom) bottom = -net;
    }
    final span = top + bottom;
    const height = NetProfitChart.barsHeight;
    final above = span == 0 ? height : height * top / span;

    double barHeight(int net) {
      if (net == 0 || span == 0) return 0;
      final exact = height * net.abs() / span;
      // A month with a small figure is still a bar one can see and tap.
      return exact < 2 ? 2 : exact;
    }

    final month = months[selected];
    return Card(
      key: const ValueKey('stats-net-chart'),
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.profitChartTitle, style: theme.textTheme.titleSmall),
            Text(
              l10n.profitChartHint,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: height + 1,
              child: Stack(
                children: [
                  // The line of zero.
                  PositionedDirectional(
                    start: 0,
                    end: 0,
                    top: above,
                    child: Container(
                      key: const ValueKey('stats-net-axis'),
                      height: 1,
                      color: theme.colorScheme.outline,
                    ),
                  ),
                  Positioned.fill(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < months.length; i++)
                          Expanded(
                            child: _Bar(
                              index: i,
                              selected: i == selected,
                              net: months[i].netBaseMinor,
                              above: above,
                              height: barHeight(months[i].netBaseMinor),
                              label: '${DateFormat.yMMM(locale).format(months[i].month)}: '
                                  '${widget.money(months[i].netBaseMinor)}',
                              onTap: () => setState(() => _selected = i),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            // The month of each bar, as its number.
            Row(
              children: [
                for (var i = 0; i < months.length; i++)
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        formatMinor(
                          months[i].month.month,
                          decimals: 0,
                          locale: locale,
                        ),
                        maxLines: 1,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: i == selected ? FontWeight.bold : null,
                          color: i == selected
                              ? theme.colorScheme.onSurface
                              : theme.colorScheme.outline,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const Divider(height: 20),
            Text(
              DateFormat.yMMMM(locale).format(month.month),
              key: const ValueKey('stats-net-chart-month'),
              style: theme.textTheme.titleSmall,
            ),
            ProfitFigureRow(
              label: l10n.profitGross,
              value: widget.money(month.figures.grossProfitBaseMinor),
            ),
            ProfitFigureRow(
              label: l10n.profitExpenses,
              value: widget.money(month.expensesBaseMinor),
            ),
            if (month.lossesBaseMinor case final losses?)
              ProfitFigureRow(
                label: l10n.profitLosses,
                value: widget.money(losses),
                valueKey: const ValueKey('stats-net-chart-losses'),
              ),
            ProfitFigureRow(
              label: l10n.profitNet,
              value: widget.money(month.netBaseMinor),
              color: profitColor(theme, month.netBaseMinor),
              valueKey: const ValueKey('stats-net-chart-value'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.index,
    required this.selected,
    required this.net,
    required this.above,
    required this.height,
    required this.label,
    required this.onTap,
  });

  final int index;
  final bool selected;
  final int net;

  /// Where the line of zero is, from the top of the chart.
  final double above;
  final double height;

  /// What a screen reader says of the bar: its month and its figure.
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loss = net < 0;
    final color = loss ? theme.colorScheme.error : theme.colorScheme.primary;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        key: ValueKey('stats-net-month-$index'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Stack(
          children: [
            if (height > 0)
              Positioned(
                left: 3,
                right: 3,
                // A profit stands on the line; a loss hangs from it.
                top: loss ? above + 1 : above - height,
                height: height,
                child: Container(
                  key: ValueKey('stats-net-bar-$index'),
                  decoration: BoxDecoration(
                    color: selected ? color : color.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(loss ? 0 : 3),
                      bottom: Radius.circular(loss ? 3 : 0),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
