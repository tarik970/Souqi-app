import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/format/region_format.dart';
import '../../core/utils/date_ranges.dart';
import '../../data/repositories/archive_repository.dart';
import '../../l10n/generated/app_localizations.dart';
import 'stats_providers.dart';

/// The periods the statistics offer. "All" is left out: a total with nothing
/// to compare it against is not a statistic.
const List<ArchivePeriod> statsPeriods = [
  ArchivePeriod.today,
  ArchivePeriod.thisWeek,
  ArchivePeriod.thisMonth,
  ArchivePeriod.custom,
];

/// The row of period chips over the statistics — and over the profit
/// report, which shows the same period ([statsPeriodProvider]).
class StatsPeriodBar extends ConsumerWidget {
  const StatsPeriodBar({super.key, this.keyPrefix = 'stats-period'});

  /// The chips are keyed `<keyPrefix>-<period name>`.
  final String keyPrefix;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final period = ref.watch(statsPeriodProvider);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(
        children: [
          for (final value in statsPeriods) ...[
            if (value != statsPeriods.first) const SizedBox(width: 8),
            ChoiceChip(
              key: ValueKey('$keyPrefix-${value.name}'),
              label: Text(_periodLabel(l10n, value)),
              selected: period.preset == value,
              onSelected: (_) => _select(context, ref, value),
            ),
          ],
        ],
      ),
    );
  }

  static String _periodLabel(AppLocalizations l10n, ArchivePeriod period) =>
      switch (period) {
        ArchivePeriod.all => l10n.periodAll,
        ArchivePeriod.today => l10n.periodToday,
        ArchivePeriod.yesterday => l10n.periodYesterday,
        ArchivePeriod.thisWeek => l10n.periodThisWeek,
        ArchivePeriod.thisMonth => l10n.periodThisMonth,
        ArchivePeriod.custom => l10n.periodCustom,
      };

  Future<void> _select(
    BuildContext context,
    WidgetRef ref,
    ArchivePeriod value,
  ) async {
    if (value != ArchivePeriod.custom) {
      ref.read(statsPeriodProvider.notifier).setPreset(value);
      return;
    }
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 1, now.month, now.day),
    );
    if (picked == null || !context.mounted) return;
    ref
        .read(statsPeriodProvider.notifier)
        .setCustomRange(picked.start, picked.end);
  }
}

/// "01/12/2026 — 05/12/2026" and "All amounts in SYP…": what the figures
/// under it are of, and in which currency.
class StatsPeriodHeader extends ConsumerWidget {
  const StatsPeriodHeader({
    super.key,
    required this.range,
    required this.baseCurrencyCode,
  });

  final DateRange range;
  final String baseCurrencyCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final dates = shortDateFormat(ref.watch(appLocaleProvider).languageCode);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.periodRangeLabel(
            dates.format(range.from),
            // The range's end is exclusive; the label names the last day
            // that is actually included.
            dates.format(range.to.subtract(const Duration(days: 1))),
          ),
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 2),
        Text(
          l10n.statsBaseCurrencyNote(baseCurrencyCode),
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.outline),
        ),
      ],
    );
  }
}
