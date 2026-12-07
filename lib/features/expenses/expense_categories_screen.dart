import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/hub_only_notice.dart';
import '../../config/device_gate.dart';
import '../../core/providers.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/repositories/expense_repository.dart';
import '../../domain/models/expense.dart';
import '../../l10n/generated/app_localizations.dart';
import 'expense_dialogs.dart';
import 'expense_providers.dart';
import 'expense_text.dart';

/// The expense categories: the five built-in ones and the shop's own.
///
/// - Add one, rename any (a built-in one renamed to nothing gets its
///   translated name back).
/// - Hide one from the form with its switch: the expenses recorded under it
///   keep it, and it can be shown again.
/// - Delete one only while nothing uses it — a category with expenses is
///   hidden instead, never taken from under them.
class ExpenseCategoriesScreen extends ConsumerWidget {
  const ExpenseCategoriesScreen({super.key});

  static String _label(AppLocalizations l10n, ExpenseCategory category) =>
      expenseCategoryLabel(
        l10n,
        presetKey: category.presetKey,
        name: category.name,
      );

  /// The names of every category but [except], lower-cased.
  static Set<String> _taken(
    AppLocalizations l10n,
    List<ExpenseCategory> all, {
    int? except,
  }) =>
      {
        for (final category in all)
          if (category.id != except) _label(l10n, category).toLowerCase(),
      };

  Future<void> _add(BuildContext context, List<ExpenseCategory> all) async {
    final l10n = AppLocalizations.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final name = await showDialog<String>(
      context: context,
      builder: (_) => ExpenseCategoryNameDialog(
        title: l10n.expenseCategoryAdd,
        takenNames: _taken(l10n, all),
      ),
    );
    if (name == null || name.isEmpty || !context.mounted) return;
    final saved = await runSave<int>(
      context,
      what: 'expense category',
      () => container.read(expenseRepositoryProvider).addCategory(name),
    );
    if (saved != null) refreshExpenseData(container);
  }

  Future<void> _rename(
    BuildContext context,
    ExpenseCategory category,
    List<ExpenseCategory> all,
  ) async {
    final l10n = AppLocalizations.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final name = await showDialog<String>(
      context: context,
      builder: (_) => ExpenseCategoryNameDialog(
        title: l10n.expenseCategoryRename,
        initialName: category.name ?? '',
        presetName: expensePresetLabel(l10n, category.presetKey),
        takenNames: _taken(l10n, all, except: category.id),
      ),
    );
    if (name == null || !context.mounted) return;
    final saved = await runSave<bool>(context, what: 'expense category',
        () async {
      await container
          .read(expenseRepositoryProvider)
          .renameCategory(category.id!, name);
      return true;
    });
    if (saved != null) refreshExpenseData(container);
  }

  Future<void> _setActive(
    BuildContext context,
    ExpenseCategory category,
    bool active,
  ) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final saved = await runSave<bool>(context, what: 'expense category',
        () async {
      await container
          .read(expenseRepositoryProvider)
          .setCategoryActive(category.id!, active);
      return true;
    });
    if (saved != null) refreshExpenseData(container);
  }

  Future<void> _delete(BuildContext context, ExpenseCategory category) async {
    final l10n = AppLocalizations.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final repository = container.read(expenseRepositoryProvider);
    final label = _label(l10n, category);

    Future<void> offerHide() async {
      if (!context.mounted) return;
      final hide = await showDialog<bool>(
        context: context,
        builder: (_) => ExpenseConfirmDialog(
          key: const ValueKey('expense-category-in-use'),
          title: l10n.expenseCategoryInUseTitle,
          message: l10n.expenseCategoryInUseMessage,
          confirmLabel: l10n.expenseCategoryHide,
        ),
      );
      if (hide != true) return;
      await repository.setCategoryActive(category.id!, false);
      refreshExpenseData(container);
    }

    if (await repository.categoryInUse(category.id!)) return offerHide();
    if (!context.mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ExpenseConfirmDialog(
        title: l10n.expenseCategoryDeleteTitle(label),
        confirmLabel: l10n.delete,
      ),
    );
    if (confirmed != true) return;
    try {
      await repository.deleteCategory(category.id!);
      refreshExpenseData(container);
    } on ExpenseCategoryInUseException {
      // An expense was recorded under it while the question was open.
      await offerHide();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final categories = ref.watch(expenseCategoriesProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.expenseCategoriesTitle)),
      // (Not on a client of a shop: the main device's list — read here,
      // under the banner, with nothing to switch, rename or delete.)
      floatingActionButton: categories.hasValue && !DeviceGate.isClient
          ? FloatingActionButton.extended(
              key: const ValueKey('expense-category-add'),
              onPressed: () => _add(context, categories.requireValue),
              icon: const Icon(Icons.add),
              label: Text(l10n.expenseCategoryAdd),
            )
          : null,
      body: HubOnlyBody(
        child: categories.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) => LoadErrorView(error, stack),
        data: (all) => ListView(
          key: const ValueKey('expense-categories'),
          // Room for the button over the last row.
          padding: const EdgeInsets.only(bottom: 96),
          children: [
            for (final category in all)
              ListTile(
                key: ValueKey('expense-category-row-${category.id}'),
                title: Text(_label(l10n, category)),
                subtitle: Text(category.isActive
                    ? l10n.expenseCategoryShown
                    : l10n.expenseCategoryHidden),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Switch(
                      key: ValueKey('expense-category-active-${category.id}'),
                      value: category.isActive,
                      onChanged: DeviceGate.isClient
                          ? null
                          : (value) => _setActive(context, category, value),
                    ),
                    PopupMenuButton<void>(
                      key: ValueKey('expense-category-menu-${category.id}'),
                      enabled: !DeviceGate.isClient,
                      itemBuilder: (_) => [
                        PopupMenuItem<void>(
                          key: const ValueKey('expense-category-rename'),
                          onTap: () => _rename(context, category, all),
                          child: Text(l10n.expenseCategoryRename),
                        ),
                        PopupMenuItem<void>(
                          key: const ValueKey('expense-category-delete'),
                          onTap: () => _delete(context, category),
                          child: Text(l10n.delete),
                        ),
                      ],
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
