import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/utils/date_ranges.dart';
import '../../core/widgets/fit_one_line.dart';
import '../../core/widgets/load_error_view.dart';
import '../../data/repositories/archive_repository.dart' show ArchivePeriod;
import '../../data/repositories/debt_repository.dart';
import '../../data/repositories/list_filter.dart';
import '../../domain/models/debt.dart';
import '../../domain/models/permission.dart' show ScopeArea;
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart';
import '../reports/list_filter_bar.dart';
import '../users/user_session.dart';
import 'debt_actions.dart';
import 'debt_providers.dart';
import 'debt_text.dart';
import 'debt_widgets.dart';
import 'opening_balances_screen.dart' show localizeCount;

/// THE SHOP'S PAYMENTS (app 1.4.6): what every customer paid on their
/// account, newest first — today's by default, another period by the chips,
/// one device (on the main device) and one user by the bar — and what it
/// comes to. Opened from the debts.
///
/// Behind the debts' own door ([DebtLockGate]) and narrowed by the
/// "payments" scope of whoever is signed in: a cashier who sees only their
/// own payments sees those here, and the total is of what is listed. Tapping
/// one opens the entry (its receipt, reversing it), like in the account.
class PaymentsScreen extends ConsumerStatefulWidget {
  const PaymentsScreen({super.key});

  @override
  ConsumerState<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends ConsumerState<PaymentsScreen> {
  static const int _page = DebtRepository.ledgerPageSize;

  ArchivePeriod _period = ArchivePeriod.today;

  /// The dates of [ArchivePeriod.custom]; the others are resolved when the
  /// screen is drawn (one left open over midnight moves on).
  DateRange? _custom;
  ListFilter _who = ListFilter.none;
  int _limit = _page;

  /// The rows on screen stay while a longer list or another filter loads.
  ShopPayments? _shown;

  static String _label(AppLocalizations l10n, ArchivePeriod period) =>
      switch (period) {
        ArchivePeriod.all => l10n.periodAll,
        ArchivePeriod.today => l10n.periodToday,
        ArchivePeriod.yesterday => l10n.periodYesterday,
        ArchivePeriod.thisWeek => l10n.periodThisWeek,
        ArchivePeriod.thisMonth => l10n.periodThisMonth,
        ArchivePeriod.custom => l10n.periodCustom,
      };

  Future<void> _choose(ArchivePeriod period) async {
    if (period != ArchivePeriod.custom) {
      setState(() {
        _period = period;
        _limit = _page;
      });
      return;
    }
    final now = ref.read(clockProvider)();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 1),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _period = period;
      _custom = customRange(picked.start, picked.end);
      _limit = _page;
    });
  }

  Future<void> _open(ShopPayment payment) async {
    final line = await ref.read(debtRepositoryProvider).lineById(
          payment.entry.id,
          names: ref.read(multiUserProvider),
        );
    if (line != null && mounted) await showEntrySheet(context, line);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.fixPaymentsTitle)),
      // (Built only once the debts are open: nothing is read behind the
      // lock.)
      body: DebtLockGate(child: Builder(builder: _body)),
    );
  }

  Widget _body(BuildContext context) {
    return Consumer(builder: (context, ref, _) {
      final l10n = AppLocalizations.of(context);
      final theme = Theme.of(context);
      final locale = ref.watch(appLocaleProvider).languageCode;
      final money = ref.watch(baseMoneyProvider);
      final range = _period == ArchivePeriod.custom
          ? _custom
          : resolvePeriod(_period, now: ref.watch(clockProvider)());
      final loaded = ref.watch(
        shopPaymentsProvider((range: range, who: _who, limit: _limit)),
      );
      if (loaded.value case final value?) _shown = value;
      if (loaded.hasError && !loaded.isLoading) {
        return LoadErrorView(loaded.error!, loaded.stackTrace);
      }
      final data = _shown;

      // Everything scrolls together: on a phone held sideways the filters
      // alone would fill the screen.
      final head = <Widget>[
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(
            children: [
              for (final period in ArchivePeriod.values) ...[
                if (period != ArchivePeriod.values.first)
                  const SizedBox(width: 8),
                ChoiceChip(
                  key: ValueKey('payments-period-${period.name}'),
                  label: Text(_label(l10n, period)),
                  selected: _period == period,
                  onSelected: (_) => _choose(period),
                ),
              ],
            ],
          ),
        ),
        if (_period == ArchivePeriod.custom && range != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text(
              l10n.periodRangeLabel(
                formatDay(range.from, locale),
                formatDay(
                  range.to.subtract(const Duration(days: 1)),
                  locale,
                ),
              ),
              key: const ValueKey('payments-range'),
              style: theme.textTheme.bodySmall,
            ),
          ),
        ListFilterBar(
          area: ScopeArea.payments,
          table: 'debt_transactions',
          value: _who,
          onChanged: (who) => setState(() {
            _who = who;
            _limit = _page;
          }),
        ),
        if (data != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.fixPaymentsTotal, style: theme.textTheme.bodySmall),
                FitOneLine(
                  style: theme.textTheme.headlineSmall,
                  child: Text(
                    money(data.totalBaseMinor),
                    key: const ValueKey('payments-total'),
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
                Text(
                  l10n.fixPaymentsCount(
                    data.count,
                    localizeCount(data.count, locale),
                  ),
                  key: const ValueKey('payments-count'),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        const Divider(height: 1),
      ];
      final rows = data?.rows ?? const <ShopPayment>[];
      return ListView.builder(
        key: const ValueKey('payments-list'),
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: head.length + rows.length + 1,
        itemBuilder: (context, index) {
          if (index < head.length) return head[index];
          final at = index - head.length;
          if (at < rows.length) {
            return _PaymentTile(
              payment: rows[at],
              onTap: () => _open(rows[at]),
            );
          }
          if (data == null) return const SizedBox.shrink();
          if (rows.isEmpty) {
            return Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                l10n.fixPaymentsEmpty,
                key: const ValueKey('payments-empty'),
                textAlign: TextAlign.center,
              ),
            );
          }
          if (!data.hasMore) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.all(12),
            child: OutlinedButton(
              key: const ValueKey('payments-more'),
              onPressed: () => setState(() => _limit += _page),
              child: Text(l10n.loadMore),
            ),
          );
        },
      );
    });
  }
}

/// One payment: whose, when, its receipt number and how it was paid, who
/// took it and where; the amount at the end. A reversed one is struck
/// through and says so.
class _PaymentTile extends ConsumerWidget {
  const _PaymentTile({required this.payment, required this.onTap});

  final ShopPayment payment;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final money = ref.watch(baseMoneyProvider);
    final entry = payment.entry;
    final struck = entry.isReversed;
    final method = entry.paymentMethod;
    final who = ref.watch(whoWhereProvider).line(
          l10n,
          deviceNo: entry.deviceNo,
          userName: entry.userName,
        );
    final line = struck ? TextDecoration.lineThrough : null;
    return ListTile(
      key: ValueKey('payment-${entry.id}'),
      onTap: onTap,
      title: Text(
        payment.customerName,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(decoration: line),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              formatDay(entry.createdAt, locale),
              describeEntry(l10n, entry, locale: locale),
              if (method != null) paymentMethodLabel(l10n, method),
            ].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (who != null)
            WhoWhereLine(who, key: ValueKey('payment-who-${entry.id}')),
          if (struck) DebtBadge(l10n.entryReversed, alert: false),
        ],
      ),
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 140),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            money(entry.amountBaseMinor),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
              decoration: line,
              color: struck
                  ? theme.colorScheme.outline
                  : theme.colorScheme.primary,
            ),
          ),
        ),
      ),
    );
  }
}
