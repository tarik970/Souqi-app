import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/hub_only_notice.dart';
import '../../config/device_gate.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/save_guard.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/expense.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart';
import '../debts/debt_widgets.dart';
import 'expense_dialogs.dart';
import 'expense_providers.dart';
import 'expense_text.dart';
import 'expense_widgets.dart';

/// The MONTHLY EXPENSES the shop wants to be reminded of — rent on the 1st,
/// salaries on the 28th. Each is a template: once its day has come the app
/// shows a reminder with one tap to record it. Nothing is recorded by the
/// app itself, and pausing or deleting one touches no recorded expense.
class RecurringExpensesScreen extends ConsumerWidget {
  const RecurringExpensesScreen({super.key});

  void _open(BuildContext context, [RecurringExpense? recurring]) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RecurringExpenseFormScreen(recurring: recurring),
        ),
      );

  Future<void> _delete(BuildContext context, RecurringExpense recurring) async {
    final l10n = AppLocalizations.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ExpenseConfirmDialog(
        title: l10n.expenseRecurringDeleteTitle,
        message: l10n.expenseRecurringDeleteMessage,
        confirmLabel: l10n.delete,
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final done = await runSave<bool>(context, what: 'monthly expense',
        () async {
      await container
          .read(expenseRepositoryProvider)
          .deleteRecurring(recurring.id!);
      return true;
    });
    if (done != null) refreshExpenseData(container);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final currencies = ref.watch(expenseCurrenciesProvider);
    final recurring = ref.watch(recurringExpensesProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.expenseRecurringTitle)),
      // (Not on a client of a shop: the main device's list — a row opens
      // read-only, under the banner.)
      floatingActionButton: DeviceGate.isClient ? null : FloatingActionButton.extended(
        key: const ValueKey('expense-recurring-add'),
        onPressed: () => _open(context),
        icon: const Icon(Icons.add),
        label: Text(l10n.expenseRecurringAdd),
      ),
      body: HubOnlyBody(
        child: recurring.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) => LoadErrorView(error, stack),
        data: (all) => all.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    l10n.expenseRecurringEmpty,
                    key: const ValueKey('expense-recurring-empty'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge,
                  ),
                ),
              )
            : ListView(
                key: const ValueKey('expense-recurring-list'),
                // Room for the button over the last row.
                padding: const EdgeInsets.only(bottom: 96),
                children: [
                  for (final item in all)
                    ListTile(
                      key: ValueKey('expense-recurring-row-${item.id}'),
                      onTap: () => _open(context, item),
                      title: Text(expenseCategoryLabel(
                        l10n,
                        presetKey: item.categoryPresetKey,
                        name: item.categoryName,
                      )),
                      subtitle: Text([
                        l10n.expenseRecurringLine(
                          formatMinor(
                            item.dayOfMonth,
                            decimals: 0,
                            locale: locale,
                          ),
                          expenseAmountText(
                            item.amountMinor,
                            item.currencyCode,
                            currencies,
                            locale,
                          ),
                        ),
                        if (item.note != null) item.note!,
                        if (!item.isActive) l10n.expenseRecurringPaused,
                      ].join('\n')),
                      trailing: PopupMenuButton<void>(
                        key: ValueKey('expense-recurring-menu-${item.id}'),
                        enabled: !DeviceGate.isClient,
                        itemBuilder: (_) => [
                          PopupMenuItem<void>(
                            onTap: () => _open(context, item),
                            child: Text(l10n.edit),
                          ),
                          PopupMenuItem<void>(
                            key: const ValueKey('expense-recurring-delete'),
                            onTap: () => _delete(context, item),
                            child: Text(l10n.delete),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
        ),
      ),
    );
  }
}

/// Adds or changes one monthly expense.
class RecurringExpenseFormScreen extends ConsumerStatefulWidget {
  const RecurringExpenseFormScreen({super.key, this.recurring});

  final RecurringExpense? recurring;

  @override
  ConsumerState<RecurringExpenseFormScreen> createState() =>
      _RecurringExpenseFormScreenState();
}

class _RecurringExpenseFormScreenState
    extends ConsumerState<RecurringExpenseFormScreen> {
  // Owned by this page for its whole life.
  final _amount = TextEditingController();
  final _note = TextEditingController();

  int? _categoryId;

  /// Null = the base currency.
  String? _currencyCode;
  int _day = 1;
  bool _fromDrawer = false;
  bool _active = true;
  bool _prefilled = false;

  String? _amountError;
  String? _categoryError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final recurring = widget.recurring;
    if (recurring != null) {
      _categoryId = recurring.categoryId;
      _currencyCode = recurring.currencyCode;
      _day = recurring.dayOfMonth;
      _fromDrawer = recurring.fromDrawer;
      _active = recurring.isActive;
      _note.text = recurring.note ?? '';
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _prefill(Map<String, Currency> currencies) {
    if (_prefilled) return;
    _prefilled = true;
    final recurring = widget.recurring;
    if (recurring == null) return;
    _amount.text = minorToInputText(
      recurring.amountMinor,
      decimals: currencies[recurring.currencyCode]?.decimalPlaces ?? 0,
    );
  }

  Future<void> _save(Currency currency) async {
    if (_saving) return;
    final l10n = AppLocalizations.of(context);
    final amount =
        AmountField.parseAmount(_amount.text, decimals: currency.decimalPlaces);
    final categoryId = _categoryId;
    setState(() {
      _amountError = amount == null ? l10n.amountInvalid : null;
      _categoryError = categoryId == null ? l10n.expenseCategoryRequired : null;
    });
    if (amount == null || categoryId == null) return;

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final repository = container.read(expenseRepositoryProvider);
    final existing = widget.recurring;
    setState(() => _saving = true);
    final saved = await runSave<int>(
      context,
      what: 'monthly expense',
      () => repository.saveRecurring(RecurringExpense(
        id: existing?.id,
        categoryId: categoryId,
        amountMinor: amount,
        currencyCode: currency.code,
        note: _note.text,
        fromDrawer: _fromDrawer,
        dayOfMonth: _day,
        isActive: _active,
        // Due from the month it is created in — never for a month before
        // it existed.
        startMonth: existing?.startMonth ??
            expenseMonthKey(container.read(clockProvider)()),
      )),
    );
    if (saved == null) {
      if (mounted) setState(() => _saving = false);
      return;
    }
    refreshExpenseData(container);
    if (messenger.mounted) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.expenseRecurringSaved)));
    }
    if (navigator.mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final title = widget.recurring == null
        ? l10n.expenseRecurringAdd
        : l10n.expenseRecurringEdit;
    final base = ref.watch(baseCurrencyProvider).value;
    final all = ref.watch(expenseCategoriesProvider).value;
    final byCode = ref.watch(expenseCurrenciesProvider);
    final currencies =
        expenseFormCurrencies(ref, keep: widget.recurring?.currencyCode);
    if (base == null || all == null || currencies.isEmpty) {
      return Scaffold(appBar: AppBar(title: Text(title)));
    }
    _prefill(byCode);
    final categories = expenseFormCategories(all, keep: _categoryId);
    final currency = currencies.firstWhere(
      (c) => c.code == _currencyCode,
      orElse: () => base,
    );

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        key: const ValueKey('expense-recurring-form'),
        padding: const EdgeInsets.all(16),
        // On a client of a shop: read-only, under the banner, no Save.
        children: hubOnlyChildren([
          ExpenseCategoryChips(
            categories: categories,
            selectedId: _categoryId,
            errorText: _categoryError,
            onSelected: (id) => setState(() {
              _categoryId = id;
              _categoryError = null;
            }),
          ),
          const SizedBox(height: 16),
          AmountField(
            key: const ValueKey('expense-recurring-amount'),
            controller: _amount,
            label: l10n.amountLabel,
            currencyLabel:
                currency.symbol.isEmpty ? currency.code : currency.symbol,
            errorText: _amountError,
            autofocus: widget.recurring == null && !DeviceGate.isClient,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() => _amountError = null),
          ),
          if (currencies.length > 1) ...[
            const SizedBox(height: 8),
            ExpenseCurrencyChips(
              currencies: currencies,
              selectedCode: currency.code,
              onSelected: (c) => setState(() => _currencyCode = c.code),
            ),
          ],
          const SizedBox(height: 16),
          DropdownButtonFormField<int>(
            key: const ValueKey('expense-recurring-day'),
            initialValue: _day,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: l10n.expenseRecurringDayLabel,
              helperText: l10n.expenseRecurringDayHint,
              helperMaxLines: 3,
              border: const OutlineInputBorder(),
            ),
            items: [
              for (var day = 1; day <= 31; day++)
                DropdownMenuItem<int>(
                  value: day,
                  child: Text(formatMinor(day, decimals: 0, locale: locale)),
                ),
            ],
            onChanged: (day) => setState(() => _day = day ?? _day),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('expense-recurring-note'),
            controller: _note,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: l10n.noteOptional,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 4),
          SwitchListTile(
            key: const ValueKey('expense-recurring-drawer'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.expenseFromDrawer),
            value: _fromDrawer,
            onChanged: (value) => setState(() => _fromDrawer = value),
          ),
          SwitchListTile(
            key: const ValueKey('expense-recurring-active'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.expenseRecurringActive),
            value: _active,
            onChanged: (value) => setState(() => _active = value),
          ),
          if (!DeviceGate.isClient) ...[
            const SizedBox(height: 16),
            FilledButton(
              key: const ValueKey('expense-recurring-save'),
              onPressed: _saving ? null : () => _save(currency),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(l10n.save),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}
