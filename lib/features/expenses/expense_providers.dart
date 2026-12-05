import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/features.dart';
import '../../core/providers.dart';
import '../../core/utils/date_ranges.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/expense.dart';
import '../customers/customers_providers.dart';

/// Everything the Expenses screen draws for one period.
class ExpenseReport {
  const ExpenseReport({
    required this.range,
    required this.totals,
    required this.byCategory,
    required this.expenses,
  });

  final DateRange range;
  final ExpenseTotals totals;
  final List<ExpenseCategoryTotal> byCategory;
  final List<Expense> expenses;
}

/// The expenses of a period: its total, the total per category and the
/// list. Thrown away by [refreshExpenseData] whenever an expense changes.
final expenseReportProvider =
    FutureProvider.autoDispose.family<ExpenseReport, DateRange>(
  (ref, range) async {
    final expenses = ref.watch(expenseRepositoryProvider);
    return ExpenseReport(
      range: range,
      totals: await expenses.totals(from: range.from, to: range.to),
      byCategory: await expenses.byCategory(from: range.from, to: range.to),
      expenses: await expenses.list(from: range.from, to: range.to),
    );
  },
);

/// Every category, the hidden ones too (the forms filter).
final expenseCategoriesProvider = FutureProvider<List<ExpenseCategory>>(
  (ref) =>
      ref.watch(expenseRepositoryProvider).categories(includeInactive: true),
);

/// The monthly recurring expenses, as the shop set them up.
final recurringExpensesProvider = FutureProvider<List<RecurringExpense>>(
  (ref) => ref.watch(expenseRepositoryProvider).recurring(),
);

/// THE REMINDER: the recurring expenses whose day has come this month and
/// that are not recorded for it yet. Empty while the profit reports are off
/// — a shop that does not use them is reminded of nothing.
final dueRecurringProvider = FutureProvider<List<RecurringDue>>((ref) {
  if (!featureOn(Feature.profit)) return const <RecurringDue>[];
  return ref
      .watch(expenseRepositoryProvider)
      .dueRecurring(now: ref.watch(clockProvider)());
});

/// The currencies by code, for writing an amount in the one it was paid in.
final expenseCurrenciesProvider = Provider<Map<String, Currency>>((ref) {
  final all = ref.watch(currenciesProvider).value ?? const <Currency>[];
  return {for (final currency in all) currency.code: currency};
});

/// An expense, a category or a recurring expense changed: every screen that
/// shows one reads again. Takes the container, so a form that was closed
/// while it saved still refreshes what is behind it.
void refreshExpenseData(ProviderContainer container) {
  container
    ..invalidate(expenseReportProvider)
    ..invalidate(expenseCategoriesProvider)
    ..invalidate(recurringExpensesProvider)
    ..invalidate(dueRecurringProvider);
}

/// The month of [day] as a period: its first day to the first of the next.
DateRange expenseMonthRange(DateTime day) {
  final local = day.toLocal();
  return DateRange(
    DateTime(local.year, local.month),
    DateTime(local.year, local.month + 1),
  );
}
