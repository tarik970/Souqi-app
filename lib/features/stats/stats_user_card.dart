import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../data/repositories/user_report_repository.dart';
import '../../domain/models/currency.dart';
import '../../l10n/generated/app_localizations.dart';
import '../reports/report_device.dart';
import 'stats_providers.dart';

final userReportRepositoryProvider = Provider<UserReportRepository>(
  (ref) => UserReportRepository(ref.watch(databaseProvider).db),
);

/// The users' figures of the period on the statistics screen — or null in a
/// shop WITHOUT USERS (no licence for them, or nobody was ever added): such
/// a shop's statistics are exactly what they were before app 1.3.0, and not
/// one query more than "is there a user?" is asked.
///
/// Its own provider beside the sales report, like the debt figures. It
/// follows that report: whatever makes the statistics load again (a sale, a
/// void, another period) makes this load again.
final userReportProvider = FutureProvider<UserReport?>((ref) async {
  if (!featureOn(Feature.users)) return null;
  final repository = ref.watch(userReportRepositoryProvider);
  final range = ref.watch(statsPeriodProvider).range;
  final baseCurrency = ref.watch(baseCurrencyProvider.future);
  final sales = ref.watch(statsReportProvider.future);
  final withShifts = featureOn(Feature.shifts);
  final device = ref.watch(reportDeviceProvider(ReportArea.stats));
  if (!await repository.shopHasUsers()) return null;
  // After the sales report, not beside it: its nine queries are the ones
  // the page is waiting for. A report that failed says so itself.
  await sales.then<void>((_) {}, onError: (Object _) {});
  final base = await baseCurrency;
  return repository.report(
    from: range.from,
    to: range.to,
    baseDecimals: base.decimalPlaces,
    withShifts: withShifts,
    deviceNo: device,
  );
});

/// PER USER (app 1.3.0): what each user sold, returned, discounted and
/// voided in the period on screen — and, while shifts are used, how their
/// closed shifts came out. Nothing at all in a shop without users.
///
/// It is part of the statistics screen, so it is behind the same gate: the
/// permission "view statistics" (or the shop PIN, in a shop without users).
class StatsUserCard extends ConsumerWidget {
  const StatsUserCard({
    super.key,
    required this.baseCurrency,
    this.includesArchived = false,
  });

  final Currency baseCurrency;

  /// Part of the period was archived: its invoices are in the totals above
  /// and in nobody's line here.
  final bool includesArchived;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!featureOn(Feature.users)) return const SizedBox.shrink();
    final report = ref.watch(userReportProvider).value;
    if (report == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;

    String money(int minor) => formatMinor(
          minor,
          decimals: baseCurrency.decimalPlaces,
          locale: locale,
          symbol: baseCurrency.symbol.isEmpty
              ? baseCurrency.code
              : baseCurrency.symbol,
        );
    String count(int value) => formatMinor(value, decimals: 0, locale: locale);

    return Card(
      key: const ValueKey('stats-users'),
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.userReportTitle, style: theme.textTheme.titleSmall),
            if (includesArchived)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  l10n.userReportArchivedNote,
                  key: const ValueKey('stats-users-archived'),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ),
            if (report.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  l10n.userReportEmpty,
                  key: const ValueKey('stats-users-empty'),
                  style: theme.textTheme.bodyMedium,
                ),
              )
            else
              for (final (index, row) in report.rows.indexed) ...[
                if (index > 0) const Divider(height: 16),
                if (index == 0) const SizedBox(height: 8),
                _UserRow(
                  row: row,
                  withShifts: report.withShifts,
                  money: money,
                  count: count,
                ),
              ],
          ],
        ),
      ),
    );
  }
}

class _UserRow extends StatelessWidget {
  const _UserRow({
    required this.row,
    required this.withShifts,
    required this.money,
    required this.count,
  });

  final UserFigures row;
  final bool withShifts;
  final String Function(int) money;
  final String Function(int) count;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final id = row.userId == null ? 'none' : '${row.userId}';
    final small = theme.textTheme.bodySmall;

    // How the user's shifts came out: over and short are two figures, never
    // one netted against the other.
    final shifts = [
      l10n.userReportShifts(row.shiftCount, count(row.shiftCount)),
      if (row.overBaseMinor > 0) l10n.userReportOver(money(row.overBaseMinor)),
      if (row.shortBaseMinor < 0)
        l10n.userReportShort(money(-row.shortBaseMinor)),
      if (row.overBaseMinor == 0 && row.shortBaseMinor == 0)
        l10n.userReportBalanced,
    ].join(' · ');

    return Column(
      key: ValueKey('stats-user-$id'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                row.userName ?? l10n.userReportNoUser,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  // The line nobody signed: said, not hidden — and not a
                  // name.
                  fontStyle: row.userId == null ? FontStyle.italic : null,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  money(row.salesBaseMinor),
                  key: ValueKey('stats-user-$id-sales'),
                  maxLines: 1,
                  style: theme.textTheme.bodyLarge
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
        Text(
          l10n.statsInvoicesCount(row.invoiceCount, count(row.invoiceCount)),
          key: ValueKey('stats-user-$id-count'),
          style: small,
        ),
        if (row.returnCount > 0)
          Text(
            l10n.userReportReturns(
              count(row.returnCount),
              money(row.returnsBaseMinor),
            ),
            key: ValueKey('stats-user-$id-returns'),
            style: small,
          ),
        if (row.discountCount > 0)
          Text(
            l10n.userReportDiscounts(
              count(row.discountCount),
              money(row.discountBaseMinor),
            ),
            key: ValueKey('stats-user-$id-discounts'),
            style: small,
          ),
        if (row.voidCount > 0)
          Text(
            l10n.userReportVoids(
              count(row.voidCount),
              money(row.voidsBaseMinor),
            ),
            key: ValueKey('stats-user-$id-voids'),
            style: small,
          ),
        if (withShifts && row.shiftCount > 0)
          Text(
            shifts,
            key: ValueKey('stats-user-$id-shifts'),
            style: small,
          ),
      ],
    );
  }
}
