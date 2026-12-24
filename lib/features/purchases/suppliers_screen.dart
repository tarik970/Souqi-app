import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/sideways.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/supplier.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_providers.dart' show baseMoneyProvider;
import '../debts/debt_widgets.dart' show DebtBadge;
import '../users/user_session.dart';
import 'purchase_providers.dart';
import 'purchase_text.dart';
import 'supplier_account_screen.dart';
import 'supplier_form_screen.dart';

/// THE SUPPLIERS (app 2.0.1, docs/inventory-design.md §8.1, §8.4): by name,
/// the built-in "cash purchase" first, each with what the shop owes them —
/// one amount per currency, never added up into one.
///
/// With [pick] it is the picker of a delivery: a tap pops the [Supplier],
/// and "New supplier" takes the name that was typed.
class SuppliersScreen extends ConsumerStatefulWidget {
  const SuppliersScreen({
    super.key,
    this.pick = false,
    this.mergeOf,
    this.withoutCash = false,
  });

  final bool pick;

  /// Picking whom something is ordered from (app 2.0.6): "Cash purchase" is
  /// nobody to order from.
  final bool withoutCash;

  /// Picking whom this supplier is merged into (app 2.0.5): neither itself
  /// nor the built-in one, and nobody new.
  final int? mergeOf;

  @override
  ConsumerState<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends ConsumerState<SuppliersScreen> {
  // Owned by this page for its whole life.
  final _search = TextEditingController();
  String _query = '';
  bool _all = false;
  List<SupplierAccount>? _shown;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _new() async {
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final id = await openSupplierForm(context, name: _query.trim());
    if (id == null || !navigator.mounted) return;
    if (widget.pick) {
      final made = await container.read(supplierRepositoryProvider).byId(id);
      if (made != null && navigator.mounted) navigator.pop(made);
      return;
    }
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => SupplierAccountScreen(supplierId: id),
      ),
    );
  }

  void _open(Supplier supplier) {
    if (widget.pick) {
      Navigator.of(context).pop(supplier);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SupplierAccountScreen(supplierId: supplier.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final money = ref.watch(anyMoneyProvider);
    final base = ref.watch(baseMoneyProvider);
    final book = ref.watch(currencyBookProvider).value;
    // What is owed is for whoever may pay a supplier (§15).
    final balances = ref.watch(
      userSessionProvider
          .select((session) => session.allows(Permission.paySuppliers)),
    );
    final list = ref.watch(
      suppliersProvider((query: _query, withInactive: _all && !widget.pick)),
    );
    final accounts = _shown = list.value ?? _shown;
    final owed = balances && !widget.pick
        ? ref.watch(owedToSuppliersProvider).value ?? const <MoneyOf>[]
        : const <MoneyOf>[];
    // "About", and only where there is something to add up.
    final about = owed.length > 1 ? book?.about(owed) : null;

    final Widget body;
    if (accounts == null && list.hasError) {
      body = LoadErrorView(list.error!, list.stackTrace);
    } else if (accounts == null) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = ListView(
        key: const ValueKey('suppliers-list'),
        padding: EdgeInsets.only(
          bottom: 88 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          for (final account in accounts)
            if (!(widget.withoutCash && account.supplier.isCash) &&
                (widget.mergeOf == null ||
                    account.supplier.id != widget.mergeOf &&
                        !account.supplier.isCash))
              ListTile(
                key: ValueKey('supplier-${account.supplier.id}'),
                enabled: account.supplier.isActive || !widget.pick,
                leading: Icon(
                  account.supplier.isCash
                      ? Icons.storefront_outlined
                      : Icons.local_shipping_outlined,
                ),
                title: Text(supplierName(l10n, account.supplier)),
                subtitle: _facts(l10n, theme, account, money, balances),
                trailing: widget.pick ? null : const Icon(Icons.chevron_right),
                onTap: () => _open(account.supplier),
              ),
          if (accounts.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                l10n.purNoSuppliers,
                key: const ValueKey('suppliers-empty'),
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.colorScheme.outline),
              ),
            ),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.mergeOf != null
              ? l10n.purMergePick
              : widget.pick
                  ? l10n.purPickSupplier
                  : l10n.purSuppliers,
        ),
      ),
      floatingActionButton: widget.mergeOf != null
          ? null
          : FloatingActionButton.extended(
              key: const ValueKey('supplier-new'),
              heroTag: null,
              onPressed: _new,
              icon: const Icon(Icons.add),
              label: Text(l10n.purNewSupplier),
            ),
      body: FoldingColumn(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              key: const ValueKey('suppliers-search'),
              controller: _search,
              textInputAction: TextInputAction.search,
              onChanged: (text) => setState(() => _query = text),
              decoration: InputDecoration(
                hintText: l10n.purSearchSupplier,
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                isDense: true,
              ),
            ),
          ),
          if (owed.isNotEmpty)
            Padding(
              key: const ValueKey('suppliers-owed'),
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.purWeOwe(owed.map(money.of).join(' + ')),
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  if (about != null)
                    Text(
                      l10n.purAbout(base(about)),
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          if (!widget.pick)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: FilterChip(
                  key: const ValueKey('suppliers-all'),
                  label: Text(l10n.purShowInactive),
                  selected: _all,
                  onSelected: (on) => setState(() => _all = on),
                ),
              ),
            ),
          Expanded(child: body),
        ],
      ),
    );
  }

  Widget? _facts(
    AppLocalizations l10n,
    ThemeData theme,
    SupplierAccount account,
    AnyMoney money,
    bool balances,
  ) {
    final phone = account.supplier.phone ?? '';
    final lines = [
      if (balances)
        for (final balance in account.balances)
          Text(
            owedInWords(l10n, balance, money),
            style: TextStyle(
              color: balance.minor > 0
                  ? theme.colorScheme.error
                  : theme.colorScheme.primary,
            ),
          ),
      if (phone.isNotEmpty && account.supplier.isActive)
        Text(phone, textDirection: TextDirection.ltr),
    ];
    final badges = [
      if (balances && account.overdue.isNotEmpty) DebtBadge(l10n.overdueBadge),
      if (!account.supplier.isActive)
        DebtBadge(l10n.purSwitchedOff, alert: false),
    ];
    if (lines.isEmpty && badges.isEmpty) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ...lines,
        if (badges.isNotEmpty) Wrap(spacing: 6, children: badges),
      ],
    );
  }
}
