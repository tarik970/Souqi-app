import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/sideways.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/product.dart';
import '../../domain/models/product_group.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_widgets.dart' show DebtBadge;
import '../sync/sync_providers.dart' show clientRuntimeProvider;
import '../users/authorize.dart';
import 'product_groups.dart';
import 'products_providers.dart';

/// Opens the groups — behind `manageProducts`.
Future<void> openProductGroups(BuildContext context) async {
  final navigator = Navigator.of(context);
  if (!await authorize(context, Permission.manageProducts)) return;
  if (!navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => const ProductGroupsScreen()),
  );
}

void _say(ScaffoldMessengerState messenger, String text) {
  if (!messenger.mounted) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// THE PRODUCT GROUPS (app 2.0.1): made, renamed, switched off and on — and,
/// by a tap, which products are in one.
class ProductGroupsScreen extends ConsumerWidget {
  const ProductGroupsScreen({super.key});

  Future<void> _new(BuildContext context) async {
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const ProductGroupNameDialog(),
    );
    if (name == null) return;
    final id =
        await container.read(productGroupRepositoryProvider).create(name);
    container.read(clientRuntimeProvider)?.pushNow();
    refreshProductGroups(container);
    if (!navigator.mounted) return;
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => ProductGroupMembersScreen(groupId: id, name: name),
      ),
    );
  }

  Future<void> _rename(BuildContext context, ProductGroup group) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final name = await showDialog<String>(
      context: context,
      builder: (_) => ProductGroupNameDialog(name: group.name),
    );
    if (name == null) return;
    try {
      await container
          .read(productGroupRepositoryProvider)
          .rename(group.id, name);
    } on ProductGroupTakenException catch (taken) {
      _say(messenger, l10n.grpTaken(taken.name));
      return;
    }
    container.read(clientRuntimeProvider)?.pushNow();
    refreshProductGroups(container);
  }

  Future<void> _setActive(
    BuildContext context,
    ProductGroup group,
    bool on,
  ) async {
    final container = ProviderScope.containerOf(context, listen: false);
    await container
        .read(productGroupRepositoryProvider)
        .setActive(group.id, active: on);
    container.read(clientRuntimeProvider)?.pushNow();
    refreshProductGroups(container);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.grpTitle)),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('product-group-new'),
        heroTag: null,
        onPressed: () => _new(context),
        icon: const Icon(Icons.add),
        label: Text(l10n.grpNew),
      ),
      body: ref.watch(allProductGroupsProvider).when(
            skipLoadingOnReload: true,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: LoadErrorView.new,
            data: (groups) => ListView(
              key: const ValueKey('product-groups'),
              padding: EdgeInsets.only(
                bottom: 88 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                if (groups.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      l10n.grpEmpty,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: theme.colorScheme.outline),
                    ),
                  ),
                for (final group in groups)
                  ListTile(
                    key: ValueKey('product-group-row-${group.id}'),
                    leading: const Icon(Icons.category_outlined),
                    title: Text(group.name),
                    subtitle: Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          l10n.grpProducts(
                            formatMinor(
                              group.products,
                              decimals: 0,
                              locale: locale,
                            ),
                          ),
                        ),
                        if (!group.isActive)
                          DebtBadge(l10n.grpOffBadge, alert: false),
                      ],
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ProductGroupMembersScreen(
                          groupId: group.id,
                          name: group.name,
                        ),
                      ),
                    ),
                    trailing: PopupMenuButton<void>(
                      key: ValueKey('product-group-menu-${group.id}'),
                      itemBuilder: (_) => [
                        PopupMenuItem<void>(
                          key: ValueKey('product-group-rename-${group.id}'),
                          onTap: () => _rename(context, group),
                          child: Text(l10n.grpRename),
                        ),
                        PopupMenuItem<void>(
                          key: ValueKey('product-group-active-${group.id}'),
                          onTap: () =>
                              _setActive(context, group, !group.isActive),
                          child: Text(
                            group.isActive
                                ? l10n.grpSwitchOff
                                : l10n.grpSwitchOn,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
    );
  }
}

/// WHICH PRODUCTS ARE IN A GROUP: every product with a tick — searched,
/// filtered by another group, ticked one by one or all that are shown — and
/// one Save. A product that was in another group moves.
class ProductGroupMembersScreen extends ConsumerStatefulWidget {
  const ProductGroupMembersScreen({
    super.key,
    required this.groupId,
    required this.name,
  });

  final int groupId;
  final String name;

  @override
  ConsumerState<ProductGroupMembersScreen> createState() =>
      _ProductGroupMembersScreenState();
}

class _ProductGroupMembersScreenState
    extends ConsumerState<ProductGroupMembersScreen> {
  // Owned by this page for its whole life.
  final _search = TextEditingController();
  int? _filter;
  List<Product>? _shown;
  int _request = 0;
  bool _saving = false;

  /// What was changed here: product → in this group or not.
  final _changed = <int, bool>{};

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    final request = ++_request;
    final products = await ref
        .read(productRepositoryProvider)
        .list(query: _search.text, groupId: _filter);
    if (!mounted || request != _request) return;
    setState(() => _shown = products);
  }

  bool _isIn(Product product) =>
      _changed[product.id] ?? product.groupId == widget.groupId;

  void _set(Product product, bool on) {
    if (on == (product.groupId == widget.groupId)) {
      _changed.remove(product.id);
    } else {
      _changed[product.id!] = on;
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final groups = container.read(productGroupRepositoryProvider);
    setState(() => _saving = true);
    try {
      await groups.assign(
        [
          for (final MapEntry(:key, :value) in _changed.entries)
            if (value) key,
        ],
        widget.groupId,
      );
      await groups.assign(
        [
          for (final MapEntry(:key, :value) in _changed.entries)
            if (!value) key,
        ],
        null,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    container.read(clientRuntimeProvider)?.pushNow();
    container.invalidate(productsListProvider);
    refreshProductGroups(container);
    if (navigator.mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final shown = _shown;
    final groups = {
      for (final group in ref.watch(allProductGroupsProvider).value ??
          const <ProductGroup>[])
        group.id: group.name,
    };
    final allIn = shown != null && shown.isNotEmpty && shown.every(_isIn);
    return Scaffold(
      appBar: AppBar(title: Text(widget.name)),
      body: FoldingColumn(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              key: const ValueKey('group-members-search'),
              controller: _search,
              onChanged: (_) => _read(),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: l10n.searchProductsHint,
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                isDense: true,
              ),
            ),
          ),
          ProductGroupBar(
            selected: _filter,
            onSelected: (id) {
              _filter = id;
              _read();
            },
          ),
          if (shown != null && shown.isNotEmpty)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('group-members-all'),
                onPressed: () => setState(() {
                  for (final product in shown) {
                    _set(product, !allIn);
                  }
                }),
                icon: Icon(allIn ? Icons.remove_done : Icons.done_all),
                label: Text(allIn ? l10n.grpUntickAll : l10n.grpTickAll),
              ),
            ),
          Expanded(
            child: shown == null
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    key: const ValueKey('group-members'),
                    itemCount: shown.length,
                    itemBuilder: (context, index) {
                      final product = shown[index];
                      final other = product.groupId == null ||
                              product.groupId == widget.groupId
                          ? null
                          : groups[product.groupId];
                      return CheckboxListTile(
                        key: ValueKey('group-member-${product.id}'),
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(product.name),
                        subtitle:
                            other == null ? null : Text(l10n.grpNowIn(other)),
                        value: _isIn(product),
                        onChanged: (on) =>
                            setState(() => _set(product, on ?? false)),
                      );
                    },
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('group-members-save'),
                  onPressed: _saving || _changed.isEmpty ? null : _save,
                  child: Text(l10n.save),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
