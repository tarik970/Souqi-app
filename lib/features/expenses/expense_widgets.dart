import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/providers.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/expense.dart';
import '../../l10n/generated/app_localizations.dart';
import 'expense_text.dart';

/// The category of an expense, as chips in a Wrap: the five presets and the
/// shop's own fit a small phone at a large font without a menu to open.
class ExpenseCategoryChips extends StatelessWidget {
  const ExpenseCategoryChips({
    super.key,
    required this.categories,
    required this.selectedId,
    required this.onSelected,
    this.errorText,
  });

  final List<ExpenseCategory> categories;
  final int? selectedId;
  final ValueChanged<int> onSelected;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.expenseCategoryLabel, style: theme.textTheme.bodySmall),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final category in categories)
              ChoiceChip(
                key: ValueKey('expense-category-${category.id}'),
                label: Text(expenseCategoryLabel(
                  l10n,
                  presetKey: category.presetKey,
                  name: category.name,
                )),
                selected: category.id == selectedId,
                onSelected: (_) => onSelected(category.id!),
              ),
          ],
        ),
        if (errorText != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              errorText!,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.error),
            ),
          ),
      ],
    );
  }
}

/// The currency of an expense — shown only when the shop has more than one.
class ExpenseCurrencyChips extends StatelessWidget {
  const ExpenseCurrencyChips({
    super.key,
    required this.currencies,
    required this.selectedCode,
    required this.onSelected,
    this.errorText,
  });

  final List<Currency> currencies;
  final String selectedCode;
  final ValueChanged<Currency> onSelected;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.paymentCurrencyLabel, style: theme.textTheme.bodySmall),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final currency in currencies)
              ChoiceChip(
                key: ValueKey('expense-currency-${currency.code}'),
                label: Text(currency.code),
                selected: currency.code == selectedCode,
                onSelected: (_) => onSelected(currency),
              ),
          ],
        ),
        if (errorText != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              errorText!,
              key: const ValueKey('expense-currency-error'),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.error),
            ),
          ),
      ],
    );
  }
}

/// The currencies an expense form offers: the base currency first, then the
/// other active ones while the shop works with several — and [keep], the
/// currency of what is being edited, whatever became of it since.
List<Currency> expenseFormCurrencies(WidgetRef ref, {String? keep}) {
  final all = ref.watch(currenciesProvider).value ?? const <Currency>[];
  final base = ref.watch(baseCurrencyProvider).value;
  if (base == null) return const [];
  final many = featureOn(Feature.multiCurrency);
  return [
    base,
    for (final currency in all)
      if (currency.code != base.code &&
          ((many && currency.isActive) || currency.code == keep))
        currency,
  ];
}

/// The categories a form offers: the active ones, and [keep] — the category
/// of what is being edited — even when it was hidden since.
List<ExpenseCategory> expenseFormCategories(
  List<ExpenseCategory> all, {
  int? keep,
}) =>
    [
      for (final category in all)
        if (category.isActive || category.id == keep) category,
    ];

/// The picked day at this time of day (so the expenses of one day keep the
/// order they were typed in) — or [original] itself while its day was not
/// changed.
DateTime expenseMoment(DateTime day, {DateTime? original, DateTime? now}) {
  final local = original?.toLocal();
  if (local != null &&
      local.year == day.year &&
      local.month == day.month &&
      local.day == day.day) {
    return local;
  }
  final clock = now ?? DateTime.now();
  return DateTime(
    day.year,
    day.month,
    day.day,
    clock.hour,
    clock.minute,
    clock.second,
    clock.millisecond,
  );
}
