import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/repositories/expense_repository.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/expense.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart';
import 'expense_form_screen.dart';
import 'expense_providers.dart';
import 'expense_text.dart';

/// THE REMINDER of the monthly expenses: "Rent — 500,000 is due this month"
/// with one tap to record it, and a way to change the amount first.
///
/// The app records NOTHING by itself: the card stays until each expense was
/// recorded for the month (or its template was paused or deleted). Nothing
/// at all is drawn while nothing is due.
///
/// [compact] — the home screen of a shop that keeps its figures behind the
/// PIN: only how many are due and a way in ([onOpen], which asks for the
/// PIN); no amount is shown and nothing can be recorded from there.
class ExpenseDueCard extends ConsumerStatefulWidget {
  const ExpenseDueCard({super.key, this.compact = false, this.onOpen});

  final bool compact;

  /// Opens the Expenses screen; null on that screen itself.
  final VoidCallback? onOpen;

  @override
  ConsumerState<ExpenseDueCard> createState() => _ExpenseDueCardState();
}

class _ExpenseDueCardState extends ConsumerState<ExpenseDueCard> {
  /// The recurring expenses being recorded right now: a second tap while
  /// the first is still writing does nothing.
  final Set<int> _recording = {};

  Future<void> _record(RecurringDue due, String label) async {
    final id = due.recurring.id!;
    if (_recording.contains(id)) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final repository = container.read(expenseRepositoryProvider);
    final now = container.read(clockProvider)();
    setState(() => _recording.add(id));
    // true = recorded (or it was already); false = its currency has no rate.
    final recorded =
        await runSave<bool>(context, what: 'monthly expense', () async {
      try {
        await repository.recordRecurring(due, now: now);
        return true;
      } on ExpenseRateMissingException {
        return false;
      }
    });
    if (mounted) setState(() => _recording.remove(id));
    if (recorded == null) return;
    refreshExpenseData(container);
    if (!messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(recorded
            ? l10n.expenseDueRecorded(label)
            : l10n.expenseRateNeeded(due.recurring.currencyCode)),
      ));
  }

  void _change(RecurringDue due) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ExpenseFormScreen(due: due),
        ),
      );

  @override
  Widget build(BuildContext context) {
    // The monthly expenses are the main device's list, and reminding to
    // record one is its job: two devices reminded of the same rent would
    // record it twice. A client of a shop shows no reminder.
    if (DeviceGate.isClient) return const SizedBox.shrink();
    final dues = ref.watch(dueRecurringProvider).value ?? const [];
    if (dues.isEmpty) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final currencies = ref.watch(expenseCurrenciesProvider);
    final onOpen = widget.onOpen;

    final Widget header = Row(
      children: [
        Icon(Icons.event_repeat, color: theme.colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            widget.compact
                ? l10n.expenseDueCount(
                    formatMinor(dues.length, decimals: 0, locale: locale),
                  )
                : l10n.expenseDueTitle,
            style: theme.textTheme.titleMedium,
          ),
        ),
        if (onOpen != null)
          TextButton(
            key: const ValueKey('expense-due-open'),
            onPressed: onOpen,
            child: Text(l10n.expenseDueOpen),
          ),
      ],
    );

    return Card(
      key: const ValueKey('expense-due-card'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header,
            if (!widget.compact)
              for (final due in dues) _line(l10n, theme, due, locale, currencies),
          ],
        ),
      ),
    );
  }

  Widget _line(
    AppLocalizations l10n,
    ThemeData theme,
    RecurringDue due,
    String locale,
    Map<String, Currency> currencies,
  ) {
    final recurring = due.recurring;
    final label = expenseCategoryLabel(
      l10n,
      presetKey: recurring.categoryPresetKey,
      name: recurring.categoryName,
    );
    final amount = expenseAmountText(
      recurring.amountMinor,
      recurring.currencyCode,
      currencies,
      locale,
    );
    final note = recurring.note;
    final busy = _recording.contains(recurring.id);
    return Padding(
      key: ValueKey('expense-due-${recurring.id}'),
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.expenseDueLine(label, amount)),
          if (note != null)
            Text(
              note,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Wrap(
              spacing: 8,
              alignment: WrapAlignment.end,
              children: [
                TextButton(
                  key: ValueKey('expense-due-change-${recurring.id}'),
                  onPressed: busy ? null : () => _change(due),
                  child: Text(l10n.expenseDueChange),
                ),
                FilledButton.tonal(
                  key: ValueKey('expense-due-record-${recurring.id}'),
                  onPressed: busy ? null : () => _record(due, label),
                  child: Text(l10n.expenseDueRecord),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
