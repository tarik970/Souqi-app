import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/providers.dart';
import '../../core/utils/date_ranges.dart';
import '../../core/widgets/fit_one_line.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/save_guard.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/expense.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart';
import '../debts/debt_providers.dart';
import '../debts/debt_widgets.dart';
import '../security/admin_lock.dart';
import '../security/pin_dialogs.dart';
import 'expense_categories_screen.dart';
import 'expense_dialogs.dart';
import 'expense_form_screen.dart';
import 'expense_providers.dart';
import 'expense_reminder.dart';
import 'expense_text.dart';
import 'recurring_expenses_screen.dart';

/// EXPENSES (app 1.2.0): what the shop paid in a period — a month by
/// default — its total, the total per category, and the list.
///
/// One of the owner's screens: behind the PIN when "PIN to open settings,
/// archive and statistics" is on ([AdminLockGate]), like the statistics its
/// figures go into.
///
/// NO SILENT DELETES: editing and deleting an expense ask for the PIN when
/// one is set, and both are written to the audit log by the repository.
/// Recording a new one asks for nothing.
class ExpensesScreen extends ConsumerStatefulWidget {
  const ExpensesScreen({super.key});

  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> {
  /// Null = the current month, whatever "current" is when the screen is
  /// drawn (a screen left open over midnight of the 31st moves on).
  DateRange? _range;

  /// False = [_range] is a range the owner picked, not a calendar month.
  bool _isMonth = true;

  DateRange _currentMonth() =>
      expenseMonthRange(ref.read(clockProvider)());

  void _stepMonth(DateRange shown, int by) => setState(() {
        final from = shown.from;
        _range = expenseMonthRange(DateTime(from.year, from.month + by));
        _isMonth = true;
        if (_range == _currentMonth()) _range = null;
      });

  Future<void> _pickRange() async {
    final now = ref.read(clockProvider)();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year, now.month, now.day),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _range = customRange(picked.start, picked.end);
      _isMonth = false;
    });
  }

  void _push(Widget page) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => page));

  Future<void> _edit(Expense expense) async {
    final l10n = AppLocalizations.of(context);
    if (!await requirePinIfSet(context, reason: l10n.expensePinReasonEdit, permission: Permission.expenses)) {
      return;
    }
    if (!mounted) return;
    _push(ExpenseFormScreen(expense: expense));
  }

  Future<void> _delete(Expense expense, String label, String amount) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final repository = container.read(expenseRepositoryProvider);
    if (!await requirePinIfSet(context, reason: l10n.expensePinReasonDelete, permission: Permission.expenses)) {
      return;
    }
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ExpenseConfirmDialog(
        key: const ValueKey('expense-delete-dialog'),
        title: l10n.expenseDeleteTitle,
        message: l10n.expenseDeleteMessage(label, amount),
        confirmLabel: l10n.delete,
      ),
    );
    if (confirmed != true || !mounted) return;
    final done = await runSave<bool>(context, what: 'delete expense', () async {
      await repository.delete(expense.id, categoryLabel: label);
      return true;
    });
    if (done == null) return;
    refreshExpenseData(container);
    if (!messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.expenseDeleted)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final current = expenseMonthRange(ref.watch(clockProvider)());
    final range = _range ?? current;
    final isCurrent = _isMonth && range == current;
    final report = ref.watch(expenseReportProvider(range));
    final rtl = Directionality.of(context) == TextDirection.rtl;

    final label = _isMonth
        ? DateFormat.yMMMM(locale).format(range.from)
        : '${formatDay(range.from, locale)} – '
            '${formatDay(range.to.subtract(const Duration(days: 1)), locale)}';

    return AdminLockGate(
      title: l10n.expensesTitle,
      permission: Permission.expenses,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.expensesTitle),
          actions: [
            PopupMenuButton<void>(
              key: const ValueKey('expenses-menu'),
              itemBuilder: (_) => [
                PopupMenuItem<void>(
                  key: const ValueKey('expenses-menu-categories'),
                  onTap: () => _push(const ExpenseCategoriesScreen()),
                  child: Text(l10n.expenseCategoriesTitle),
                ),
                PopupMenuItem<void>(
                  key: const ValueKey('expenses-menu-recurring'),
                  onTap: () => _push(const RecurringExpensesScreen()),
                  child: Text(l10n.expenseRecurringTitle),
                ),
              ],
            ),
          ],
        ),
        // Expenses are written on the Hub; a client of a shop shows them.
        floatingActionButton: DeviceGate.isClient ? null : FloatingActionButton.extended(
          key: const ValueKey('expense-add'),
          onPressed: () => _push(const ExpenseFormScreen()),
          icon: const Icon(Icons.add),
          label: Text(l10n.expenseAdd),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey('expenses-prev'),
                    tooltip: l10n.expensePrevMonth,
                    icon: Icon(rtl ? Icons.chevron_right : Icons.chevron_left),
                    onPressed: () => _stepMonth(range, -1),
                  ),
                  Expanded(
                    child: FitOneLine(
                      alignment: Alignment.center,
                      style: Theme.of(context).textTheme.titleMedium,
                      child: Text(
                        label,
                        key: const ValueKey('expenses-period'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('expenses-next'),
                    tooltip: l10n.expenseNextMonth,
                    icon: Icon(rtl ? Icons.chevron_left : Icons.chevron_right),
                    // Nothing was spent in a month that has not begun.
                    onPressed: !range.from.isBefore(current.from)
                        ? null
                        : () => _stepMonth(range, 1),
                  ),
                  IconButton(
                    key: const ValueKey('expenses-dates'),
                    tooltip: l10n.expenseChooseDates,
                    icon: const Icon(Icons.date_range),
                    onPressed: _pickRange,
                  ),
                ],
              ),
            ),
            if (!isCurrent)
              TextButton(
                key: const ValueKey('expenses-this-month'),
                onPressed: () => setState(() {
                  _range = null;
                  _isMonth = true;
                }),
                child: Text(l10n.expenseThisMonth),
              ),
            Expanded(
              child: report.when(
                loading: () =>
                    const Center(child: CircularProgressIndicator()),
                error: (error, stack) => LoadErrorView(error, stack),
                data: (report) => _ReportList(
                  report: report,
                  onEdit: _edit,
                  onDelete: _delete,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReportList extends ConsumerWidget {
  const _ReportList({
    required this.report,
    required this.onEdit,
    required this.onDelete,
  });

  final ExpenseReport report;
  final ValueChanged<Expense> onEdit;
  final void Function(Expense expense, String label, String amount) onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final money = ref.watch(baseMoneyProvider);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final currencies = ref.watch(expenseCurrenciesProvider);
    final totals = report.totals;

    return ListView(
      key: const ValueKey('expenses-list'),
      // Room for the button over the last row.
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
      children: [
        const ExpenseDueCard(),
        const SizedBox(height: 8),
        Card(
          key: const ValueKey('expenses-total-card'),
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.expenseTotalLabel, style: theme.textTheme.bodySmall),
                FitOneLine(
                  style: theme.textTheme.headlineSmall,
                  child: Text(
                    money(totals.totalBaseMinor),
                    key: const ValueKey('expenses-total'),
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
                if (totals.drawerBaseMinor > 0)
                  Text(
                    l10n.expenseDrawerTotal(money(totals.drawerBaseMinor)),
                    key: const ValueKey('expenses-drawer-total'),
                    style: theme.textTheme.bodyMedium,
                  ),
                if (report.byCategory.isNotEmpty) ...[
                  const Divider(height: 24),
                  Text(l10n.expenseByCategory,
                      style: theme.textTheme.bodySmall),
                  for (final row in report.byCategory)
                    Padding(
                      key: ValueKey('expenses-category-${row.categoryId}'),
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              expenseCategoryLabel(
                                l10n,
                                presetKey: row.presetKey,
                                name: row.name,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(money(row.totalBaseMinor)),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
        if (report.expenses.isEmpty)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              l10n.expenseNoneInPeriod,
              key: const ValueKey('expenses-empty'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
          ),
        for (final expense in report.expenses)
          _ExpenseRow(
            expense: expense,
            currencies: currencies,
            locale: locale,
            baseCode: money.code,
            baseText: money(expense.amountBaseMinor),
            onEdit: onEdit,
            onDelete: onDelete,
          ),
      ],
    );
  }
}

class _ExpenseRow extends StatelessWidget {
  const _ExpenseRow({
    required this.expense,
    required this.currencies,
    required this.locale,
    required this.baseCode,
    required this.baseText,
    required this.onEdit,
    required this.onDelete,
  });

  final Expense expense;
  final Map<String, Currency> currencies;
  final String locale;
  final String baseCode;

  /// The amount in the base currency, written out.
  final String baseText;
  final ValueChanged<Expense> onEdit;
  final void Function(Expense expense, String label, String amount) onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final label = expenseCategoryLabel(
      l10n,
      presetKey: expense.categoryPresetKey,
      name: expense.categoryName,
    );
    final amount = expenseAmountText(
      expense.amountMinor,
      expense.currencyCode,
      currencies,
      locale,
    );
    final foreign = expense.currencyCode != baseCode;
    final note = expense.note;

    return InkWell(
      key: ValueKey('expense-row-${expense.id}'),
      onTap: () => onEdit(expense),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(4, 8, 0, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: theme.textTheme.titleMedium),
                  Text(
                    formatDay(expense.spentAt, locale),
                    style: theme.textTheme.bodySmall,
                  ),
                  if (note != null)
                    Text(
                      note,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                  if (expense.fromDrawer)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.point_of_sale,
                            size: 16,
                            color: theme.colorScheme.outline,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              l10n.expenseDrawerMark,
                              key: ValueKey('expense-drawer-mark-${expense.id}'),
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            // The amount keeps its digits: it is scaled down, never cut.
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(amount, style: theme.textTheme.titleMedium),
                  ),
                  if (foreign)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(baseText, style: theme.textTheme.bodySmall),
                    ),
                ],
              ),
            ),
            PopupMenuButton<void>(
              key: ValueKey('expense-menu-${expense.id}'),
              itemBuilder: (_) => [
                PopupMenuItem<void>(
                  key: const ValueKey('expense-menu-edit'),
                  onTap: () => onEdit(expense),
                  child: Text(l10n.edit),
                ),
                PopupMenuItem<void>(
                  key: const ValueKey('expense-menu-delete'),
                  onTap: () => onDelete(expense, label, amount),
                  child: Text(l10n.delete),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
