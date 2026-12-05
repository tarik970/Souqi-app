import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/repositories/expense_repository.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/expense.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart';
import '../debts/debt_widgets.dart';
import 'expense_providers.dart';
import 'expense_text.dart';
import 'expense_widgets.dart';

/// Records an expense, or changes one.
///
/// - Neither [expense] nor [due]: a NEW expense. Needs no PIN — the seller
///   who paid the electricity man from the drawer writes it down (also from
///   the sale screen's menu).
/// - [expense]: an EDIT. Whoever opens this page has asked for the PIN
///   already (`requirePinIfSet`); the repository writes the audit line.
/// - [due]: this month's monthly expense with something to change first —
///   the amount of the bill, say. Saved as THE expense of that month, so
///   the reminder is answered.
class ExpenseFormScreen extends ConsumerStatefulWidget {
  const ExpenseFormScreen({super.key, this.expense, this.due})
      : assert(expense == null || due == null);

  final Expense? expense;
  final RecurringDue? due;

  @override
  ConsumerState<ExpenseFormScreen> createState() => _ExpenseFormScreenState();
}

class _ExpenseFormScreenState extends ConsumerState<ExpenseFormScreen> {
  // Owned by this page for its whole life.
  final _amount = TextEditingController();
  final _note = TextEditingController();

  int? _categoryId;

  /// Null = the base currency.
  String? _currencyCode;

  /// Null = today (or the day of the expense being edited).
  DateTime? _date;
  bool _fromDrawer = false;

  /// The amount is written into its field once, when the currencies (and
  /// with them its decimals) are known.
  bool _prefilled = false;

  String? _amountError;
  String? _categoryError;
  String? _currencyError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final expense = widget.expense;
    final template = widget.due?.recurring;
    if (expense != null) {
      _categoryId = expense.categoryId;
      _currencyCode = expense.currencyCode;
      _date = expense.spentAt;
      _fromDrawer = expense.fromDrawer;
      _note.text = expense.note ?? '';
    } else if (template != null) {
      _categoryId = template.categoryId;
      _currencyCode = template.currencyCode;
      _fromDrawer = template.fromDrawer;
      _note.text = template.note ?? '';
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
    final minor = widget.expense?.amountMinor ?? widget.due?.recurring.amountMinor;
    final code =
        widget.expense?.currencyCode ?? widget.due?.recurring.currencyCode;
    if (minor == null) return;
    _amount.text = minorToInputText(
      minor,
      decimals: currencies[code]?.decimalPlaces ?? 0,
    );
  }

  Future<void> _save(Currency currency, String categoryLabel) async {
    if (_saving) return;
    final l10n = AppLocalizations.of(context);
    final amount =
        AmountField.parseAmount(_amount.text, decimals: currency.decimalPlaces);
    final categoryId = _categoryId;
    setState(() {
      _amountError = amount == null ? l10n.amountInvalid : null;
      _categoryError = categoryId == null ? l10n.expenseCategoryRequired : null;
      _currencyError = null;
    });
    if (amount == null || categoryId == null) return;

    // Taken before the first await: a saved expense is shown everywhere even
    // if this page is closed meanwhile.
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final repository = container.read(expenseRepositoryProvider);
    final expense = widget.expense;
    final due = widget.due;
    final today = container.read(clockProvider)();
    final draft = ExpenseDraft(
      categoryId: categoryId,
      amountMinor: amount,
      currencyCode: currency.code,
      spentAt: expenseMoment(
        _date ?? today,
        original: expense?.spentAt,
        now: today,
      ),
      note: _note.text,
      fromDrawer: _fromDrawer,
    );
    setState(() => _saving = true);
    // true = saved; false = the currency has no rate yet (said under the
    // currency, the page stays); null = the write failed (runSave said so).
    final saved = await runSave<bool>(context, what: 'expense', () async {
      try {
        if (expense != null) {
          await repository.update(
            expense.id,
            draft,
            categoryLabel: categoryLabel,
            now: today,
          );
        } else if (due != null) {
          await repository.recordRecurring(due, draft: draft, now: today);
        } else {
          await repository.add(draft, now: today);
        }
        return true;
      } on ExpenseRateMissingException {
        return false;
      }
    });
    if (saved != true) {
      if (mounted) {
        setState(() {
          _saving = false;
          if (saved == false) {
            _currencyError = l10n.expenseRateNeeded(currency.code);
          }
        });
      }
      return;
    }
    refreshExpenseData(container);
    if (messenger.mounted) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.expenseSaved)));
    }
    if (navigator.mounted) navigator.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final title =
        widget.expense == null ? l10n.expenseAdd : l10n.expenseEditTitle;
    final base = ref.watch(baseCurrencyProvider).value;
    final all = ref.watch(expenseCategoriesProvider).value;
    final byCode = ref.watch(expenseCurrenciesProvider);
    final currencies = expenseFormCurrencies(
      ref,
      keep: widget.expense?.currencyCode ?? widget.due?.recurring.currencyCode,
    );
    if (base == null || all == null || currencies.isEmpty) {
      return Scaffold(appBar: AppBar(title: Text(title)));
    }
    _prefill(byCode);
    final categories = expenseFormCategories(all, keep: _categoryId);
    final currency = currencies.firstWhere(
      (c) => c.code == _currencyCode,
      orElse: () => base,
    );
    final picked = [
      for (final category in categories)
        if (category.id == _categoryId) category,
    ].firstOrNull;
    final categoryLabel = picked == null
        ? ''
        : expenseCategoryLabel(
            l10n,
            presetKey: picked.presetKey,
            name: picked.name,
          );
    final today = ref.watch(clockProvider)();

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        key: const ValueKey('expense-form'),
        padding: const EdgeInsets.all(16),
        children: [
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
            key: const ValueKey('expense-amount'),
            controller: _amount,
            label: l10n.amountLabel,
            currencyLabel:
                currency.symbol.isEmpty ? currency.code : currency.symbol,
            errorText: _amountError,
            autofocus: widget.expense == null && widget.due == null,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() => _amountError = null),
          ),
          if (currencies.length > 1) ...[
            const SizedBox(height: 8),
            ExpenseCurrencyChips(
              currencies: currencies,
              selectedCode: currency.code,
              errorText: _currencyError,
              onSelected: (c) => setState(() {
                _currencyCode = c.code;
                _currencyError = null;
              }),
            ),
          ],
          const SizedBox(height: 12),
          DateRow(
            key: const ValueKey('expense-date'),
            label: l10n.dateLabel,
            value: _date ?? today,
            lastDate: today,
            onChanged: (day) => setState(() => _date = day),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('expense-note'),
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
            key: const ValueKey('expense-drawer'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.expenseFromDrawer),
            subtitle: Text(l10n.expenseFromDrawerHint),
            value: _fromDrawer,
            onChanged: (value) => setState(() => _fromDrawer = value),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('expense-save'),
            onPressed:
                _saving ? null : () => _save(currency, categoryLabel),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(l10n.save),
            ),
          ),
        ],
      ),
    );
  }
}
