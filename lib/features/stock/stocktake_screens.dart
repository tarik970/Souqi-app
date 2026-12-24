import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/logging/error_log.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/hub_only_notice.dart';
import '../../core/widgets/load_error_view.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/product.dart';
import '../../domain/models/stocktake.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart';
import '../debts/debt_providers.dart' show baseMoneyProvider;
import '../invoice/invoice_text.dart';
import '../products/product_groups.dart';
import '../purchases/purchase_providers.dart';
import '../sale/sale_providers.dart';
import '../security/audit_providers.dart';
import '../sync/sync_providers.dart';
import '../sync/sync_text.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';
import 'location_providers.dart';
import 'location_screens.dart';
import 'stock_count_screen.dart';
import 'stock_dialogs.dart';
import 'stock_providers.dart';
import 'stock_text.dart';
import 'stock_widgets.dart';

/// STOCKTAKES (app 2.0.2, docs/inventory-design.md §6.4): open one, count
/// on several devices, review and apply it on the main device.

void _say(BuildContext context, String text) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// Its name, or "Stocktake of 12/22".
String stocktakeTitle(AppLocalizations l10n, Stocktake take) =>
    take.name.trim().isNotEmpty
    ? take.name.trim()
    : l10n.sttDefaultName(
        formatInvoiceDate(take.openedAt.toLocal(), locale: l10n.localeName),
      );

String stocktakeStatusText(AppLocalizations l10n, StocktakeStatus status) =>
    switch (status) {
      StocktakeStatus.open => l10n.sttStatusOpen,
      StocktakeStatus.applied => l10n.sttStatusApplied,
      StocktakeStatus.cancelled => l10n.sttStatusCancelled,
    };

String stocktakeScopeText(AppLocalizations l10n, StocktakeScope scope) =>
    switch (scope) {
      StocktakeScope.all => l10n.sttScopeAll,
      StocktakeScope.group => l10n.sttScopeGroup,
      StocktakeScope.supplier => l10n.sttScopeSupplier,
      StocktakeScope.shelf => l10n.sttScopeShelf,
      StocktakeScope.list => l10n.sttScopeList,
    };

/// Opens the stocktakes — behind `viewStock`.
Future<void> openStocktakes(BuildContext context) async {
  final navigator = Navigator.of(context);
  if (!await authorize(context, Permission.viewStock, opensAScreen: true)) {
    return;
  }
  if (!navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => const StocktakesScreen()),
  );
}

/// THE STOCKTAKES, newest first.
class StocktakesScreen extends ConsumerWidget {
  const StocktakesScreen({super.key});

  /// On any device (app 2.0.5): a counter opens one too; the main device
  /// reviews and applies it.
  Future<void> _new(BuildContext context) async {
    final navigator = Navigator.of(context);
    if (!await authorize(
      context,
      Permission.approveStocktake,
      allDevices: true,
    )) {
      return;
    }
    if (!navigator.mounted) return;
    final id = await navigator.push<int>(
      MaterialPageRoute<int>(builder: (_) => const StocktakeOpenScreen()),
    );
    if (id == null || !navigator.mounted) return;
    await navigator.push(
      MaterialPageRoute<void>(builder: (_) => StocktakeScreen(stocktakeId: id)),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final places = ref.watch(allPlacesProvider).value ?? const {};
    final list = ref.watch(stocktakeListProvider);
    final items = list.value;
    final Widget body;
    if (items == null && list.hasError) {
      body = LoadErrorView(list.error!, list.stackTrace);
    } else if (items == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (items.isEmpty) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            l10n.sttNone,
            key: const ValueKey('stocktakes-empty'),
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.colorScheme.outline),
          ),
        ),
      );
    } else {
      body = ListView(
        key: const ValueKey('stocktakes-list'),
        padding: EdgeInsets.only(
          bottom: 88 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          for (final take in items)
            ListTile(
              key: ValueKey('stocktake-${take.id}'),
              leading: Icon(
                take.isOpen ? Icons.fact_check_outlined : Icons.task_alt,
                color: take.isOpen ? theme.colorScheme.tertiary : null,
              ),
              title: Text(stocktakeTitle(l10n, take)),
              subtitle: Text(
                [
                  if (featureOn(Feature.multiLocation))
                    placeNameOf(l10n, places, take.locationId),
                  stocktakeScopeText(l10n, take.scope),
                  formatInvoiceDate(take.openedAt.toLocal(), locale: locale),
                  stocktakeStatusText(l10n, take.status),
                ].join(' · '),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => StocktakeScreen(stocktakeId: take.id),
                ),
              ),
            ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(l10n.sttTitle)),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('stocktake-new'),
        heroTag: null,
        onPressed: () => _new(context),
        icon: const Icon(Icons.add),
        label: Text(l10n.sttNew),
      ),
      body: body,
    );
  }
}

// ---- Opening ------------------------------------------------------------------

/// "NEW STOCKTAKE": where, what (everything, a group, a supplier's goods, a
/// shelf, a list), whether the people counting see the number there should
/// be. Pops the id.
class StocktakeOpenScreen extends ConsumerStatefulWidget {
  const StocktakeOpenScreen({super.key});

  @override
  ConsumerState<StocktakeOpenScreen> createState() =>
      _StocktakeOpenScreenState();
}

class _StocktakeOpenScreenState extends ConsumerState<StocktakeOpenScreen> {
  // Owned by this page for its whole life.
  final _name = TextEditingController();
  final _shelf = TextEditingController();
  final _search = TextEditingController();

  int? _place;
  StocktakeScope _scope = StocktakeScope.all;
  final Set<int> _groups = {};
  final Set<int> _suppliers = {};
  final Map<int, String> _products = {};
  List<Product> _matches = const [];
  int _request = 0;
  bool _hide = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final container = ProviderScope.containerOf(context, listen: false);
    container.read(stockPlaceProvider.future).then((here) {
      if (mounted && _place == null && here != null) {
        setState(() => _place = here.id);
      }
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _shelf.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _typed(String raw) async {
    final request = ++_request;
    if (cleanSaleQuery(raw).isEmpty) {
      setState(() => _matches = const []);
      return;
    }
    final results = await searchForSale(
      ref.read(productRepositoryProvider),
      raw,
    );
    if (!mounted || request != _request) return;
    setState(() => _matches = results.products);
  }

  bool get _ready =>
      _place != null &&
      switch (_scope) {
        StocktakeScope.all => true,
        StocktakeScope.group => _groups.isNotEmpty,
        StocktakeScope.supplier => _suppliers.isNotEmpty,
        StocktakeScope.shelf => _shelf.text.trim().isNotEmpty,
        StocktakeScope.list => _products.isNotEmpty,
      };

  Future<void> _save() async {
    final place = _place;
    if (place == null || !_ready) return;
    final l10n = AppLocalizations.of(context);
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final takes = container.read(stocktakeRepositoryProvider);
    setState(() => _saving = true);
    try {
      final part = switch (_scope) {
        StocktakeScope.group => await takes.uuidsOf('product_groups', _groups),
        StocktakeScope.supplier => await takes.uuidsOf('suppliers', _suppliers),
        StocktakeScope.list => await takes.uuidsOf('products', _products.keys),
        _ => const <String>[],
      };
      final id = await takes.open(
        name: _name.text,
        locationId: place,
        scope: _scope,
        part: part,
        shelf: _shelf.text,
        hideExpected: _hide,
      );
      container.read(clientRuntimeProvider)?.pushNow();
      refreshPlaceData(container);
      navigator.pop(id);
    } on Object catch (error, stack) {
      if (mounted) setState(() => _saving = false);
      if (isDeviceRefusal(error)) {
        if (mounted) _say(context, deviceRefusalText(l10n, error));
      } else {
        reportError(error, stack, context: 'stocktake open');
        if (mounted) _say(context, l10n.saveFailedGeneric);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scopes = [
      StocktakeScope.all,
      if ((ref.watch(productGroupsProvider).value ?? const []).isNotEmpty)
        StocktakeScope.group,
      if (featureOn(Feature.purchases)) StocktakeScope.supplier,
      StocktakeScope.shelf,
      StocktakeScope.list,
    ];
    final Widget part = switch (_scope) {
      StocktakeScope.all => const SizedBox.shrink(),
      StocktakeScope.group => Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final group
              in ref.watch(productGroupsProvider).value ?? const [])
            FilterChip(
              key: ValueKey('stocktake-group-${group.id}'),
              label: Text(group.name),
              selected: _groups.contains(group.id),
              onSelected: (on) => setState(
                () => on ? _groups.add(group.id) : _groups.remove(group.id),
              ),
            ),
        ],
      ),
      StocktakeScope.supplier => Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final account
              in ref
                      .watch(
                        suppliersProvider((query: '', withInactive: false)),
                      )
                      .value ??
                  const [])
            if (!account.supplier.isCash)
              FilterChip(
                key: ValueKey('stocktake-supplier-${account.supplier.id}'),
                label: Text(account.supplier.name),
                selected: _suppliers.contains(account.supplier.id),
                onSelected: (on) => setState(
                  () => on
                      ? _suppliers.add(account.supplier.id)
                      : _suppliers.remove(account.supplier.id),
                ),
              ),
        ],
      ),
      StocktakeScope.shelf => TextField(
        key: const ValueKey('stocktake-shelf'),
        controller: _shelf,
        maxLength: 40,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: l10n.sttShelf,
          helperText: l10n.sttShelfHint,
          helperMaxLines: 3,
        ),
      ),
      StocktakeScope.list => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('stocktake-search'),
            controller: _search,
            onChanged: _typed,
            decoration: InputDecoration(
              hintText: l10n.searchProductsHint,
              prefixIcon: const Icon(Icons.search),
              isDense: true,
            ),
          ),
          for (final product in _matches.take(8))
            ListTile(
              key: ValueKey('stocktake-match-${product.id}'),
              dense: true,
              leading: const Icon(Icons.add),
              title: Text(product.name),
              onTap: () => setState(() {
                _products[product.id!] = product.name;
                _matches = const [];
                _search.clear();
              }),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final MapEntry(key: id, value: name) in _products.entries)
                InputChip(
                  key: ValueKey('stocktake-product-$id'),
                  label: Text(name),
                  onDeleted: () => setState(() => _products.remove(id)),
                ),
            ],
          ),
        ],
      ),
    };
    return Scaffold(
      appBar: AppBar(title: Text(l10n.sttNew)),
      body: ListView(
        key: const ValueKey('stocktake-open'),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        children: [
          TextField(
            key: const ValueKey('stocktake-name'),
            controller: _name,
            maxLength: 60,
            decoration: InputDecoration(
              labelText: l10n.sttName,
              hintText: l10n.sttNameHint,
            ),
          ),
          if (featureOn(Feature.multiLocation)) ...[
            PlaceDropdown(
              key: const ValueKey('stocktake-place'),
              known: true,
              label: l10n.sttPlace,
              value: _place,
              onChanged: (id) => setState(() => _place = id),
            ),
            const SizedBox(height: 12),
          ],
          Text(l10n.sttWhat, style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final scope in scopes)
                ChoiceChip(
                  key: ValueKey('stocktake-scope-${scope.name}'),
                  label: Text(stocktakeScopeText(l10n, scope)),
                  selected: _scope == scope,
                  onSelected: (_) => setState(() => _scope = scope),
                ),
            ],
          ),
          const SizedBox(height: 8),
          part,
          SwitchListTile(
            key: const ValueKey('stocktake-hide'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.sttHide),
            subtitle: Text(l10n.sttHideHint),
            value: _hide,
            onChanged: (on) => setState(() => _hide = on),
          ),
          if (DeviceGate.isClient)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                l10n.sttOpenHere,
                key: const ValueKey('stocktake-open-here'),
                style: theme.textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const ValueKey('stocktake-open-save'),
            onPressed: _saving || !_ready ? null : _save,
            icon: const Icon(Icons.play_arrow),
            label: Text(l10n.sttStart),
          ),
        ],
      ),
    );
  }
}

// ---- One stocktake ----------------------------------------------------------------

final _partNamesProvider = FutureProvider.autoDispose.family<List<String>, int>(
  (ref, id) async {
    final take = await ref.watch(stocktakeProvider(id).future);
    if (take == null) return const [];
    return ref.watch(stocktakeRepositoryProvider).partNames(take);
  },
);

final _sizeProvider = FutureProvider.autoDispose.family<int?, int>((
  ref,
  id,
) async {
  final take = await ref.watch(stocktakeProvider(id).future);
  if (take == null) return null;
  return ref.watch(stocktakeRepositoryProvider).size(take);
});

/// ONE STOCKTAKE: what it is about, and — while it is open — Count, and on
/// the main device Review / Cancel.
class StocktakeScreen extends ConsumerWidget {
  const StocktakeScreen({super.key, required this.stocktakeId});

  final int stocktakeId;

  Future<void> _count(BuildContext context, Stocktake take) async {
    final navigator = Navigator.of(context);
    if (!await authorize(context, Permission.countStock)) return;
    if (!navigator.mounted) return;
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => StockCountScreen(stocktake: take),
      ),
    );
  }

  Future<void> _review(BuildContext context) async {
    if (refusedOnClient(context)) return;
    final navigator = Navigator.of(context);
    if (!await authorize(context, Permission.approveStocktake)) return;
    if (!navigator.mounted) return;
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => StocktakeReviewScreen(stocktakeId: stocktakeId),
      ),
    );
  }

  Future<void> _cancel(BuildContext context) async {
    if (refusedOnClient(context)) return;
    final l10n = AppLocalizations.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    if (!await authorize(context, Permission.approveStocktake)) return;
    if (!context.mounted) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (_) => const StocktakeCancelDialog(),
    );
    if (sure != true || !context.mounted) return;
    try {
      await container.read(stocktakeRepositoryProvider).cancel(stocktakeId);
    } on Object catch (error, stack) {
      if (isDeviceRefusal(error)) {
        if (context.mounted) _say(context, deviceRefusalText(l10n, error));
      } else {
        reportError(error, stack, context: 'stocktake cancel');
        if (context.mounted) _say(context, l10n.saveFailedGeneric);
      }
    } finally {
      refreshPlaceData(container);
      container.invalidate(auditLogProvider);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final found = ref.watch(stocktakeProvider(stocktakeId));
    final take = found.value;
    if (take == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.sttTitle)),
        body: found.hasError
            ? LoadErrorView(found.error!, found.stackTrace)
            : found.isLoading
            ? const Center(child: CircularProgressIndicator())
            : Center(child: Text(l10n.ledgerEmpty)),
      );
    }
    final places = ref.watch(allPlacesProvider).value ?? const {};
    final names = ref.watch(_partNamesProvider(stocktakeId)).value ?? const [];
    final size = ref.watch(_sizeProvider(stocktakeId)).value;
    String number(int value) => formatMinor(value, decimals: 0, locale: locale);
    return Scaffold(
      appBar: AppBar(title: Text(stocktakeTitle(l10n, take))),
      body: ListView(
        key: const ValueKey('stocktake-detail'),
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Text(
            stocktakeStatusText(l10n, take.status),
            key: const ValueKey('stocktake-status'),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (featureOn(Feature.multiLocation))
            Text(l10n.sttAt(placeNameOf(l10n, places, take.locationId))),
          Text(
            [
              stocktakeScopeText(l10n, take.scope),
              if (names.isNotEmpty) names.join(', '),
            ].join(': '),
          ),
          if (size != null) Text(l10n.sttSize(size, number(size))),
          Text(l10n.sttLines(take.lineCount, number(take.lineCount))),
          Text(take.hideExpected ? l10n.sttHidden : l10n.sttShown),
          if (take.appliedAt case final at?)
            Text(
              l10n.sttClosedAt(
                formatInvoiceDateTime(at.toLocal(), locale: locale),
              ),
            ),
          const SizedBox(height: 16),
          if (take.isOpen) ...[
            FilledButton.icon(
              key: const ValueKey('stocktake-count'),
              onPressed: () => _count(context, take),
              icon: const Icon(Icons.checklist),
              label: Text(l10n.sttCount),
            ),
            const SizedBox(height: 8),
            HubOnly(
              child: OutlinedButton.icon(
                key: const ValueKey('stocktake-review'),
                onPressed: () => _review(context),
                icon: const Icon(Icons.rule),
                label: Text(l10n.sttReview),
              ),
            ),
            const SizedBox(height: 8),
            HubOnly(
              child: TextButton.icon(
                key: const ValueKey('stocktake-cancel'),
                onPressed: () => _cancel(context),
                icon: const Icon(Icons.close),
                label: Text(l10n.sttCancel),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Stop this stocktake?" — nothing it counted takes effect. Pops true.
class StocktakeCancelDialog extends StatelessWidget {
  const StocktakeCancelDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('stocktake-cancel-dialog'),
      scrollable: true,
      title: Text(l10n.sttCancelTitle),
      content: Text(l10n.sttCancelText),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('stocktake-cancel-yes'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.sttCancel),
        ),
      ],
    );
  }
}

/// "Count it again": the right number in place of a line — or, in the
/// review ([all]), of everything counted for the product. Pops the quantity
/// in thousandths (0 = it was not there).
class StocktakeReplaceDialog extends StatefulWidget {
  const StocktakeReplaceDialog({
    super.key,
    required this.name,
    required this.was,
    this.unitName = '',
    this.all = false,
  });

  final String name;

  /// What the line said, as it is read.
  final String was;
  final String unitName;
  final bool all;

  @override
  State<StocktakeReplaceDialog> createState() => _StocktakeReplaceDialogState();
}

class _StocktakeReplaceDialogState extends State<StocktakeReplaceDialog> {
  final _qty = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  void _save() {
    final qty = parseQuantityThousandths(_qty.text);
    if (qty == null || qty < 0) {
      setState(() => _error = AppLocalizations.of(context).stkQtyInvalid);
      return;
    }
    Navigator.of(context).pop(qty);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      key: const ValueKey('stocktake-replace-dialog'),
      scrollable: true,
      title: Text(l10n.sttReplaceTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.name, style: theme.textTheme.titleMedium),
          Text(
            widget.all
                ? l10n.sttAgainWas(widget.was)
                : l10n.sttReplaceWas(widget.was),
            style: TextStyle(color: theme.colorScheme.outline),
          ),
          const SizedBox(height: 12),
          StockQtyField(
            key: const ValueKey('stocktake-replace-qty'),
            controller: _qty,
            label: l10n.stkCountedLabel,
            unitName: widget.unitName,
            errorText: _error,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: _save,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('stocktake-replace-save'),
          onPressed: _save,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

// ---- The review --------------------------------------------------------------------

/// THE REVIEW on the main device (§6.4): what matches, what differs (the
/// largest value first), what two devices counted, what was sold while it
/// was counted, what nobody counted, which devices have not reported — and
/// Apply, in one transaction.
class StocktakeReviewScreen extends ConsumerStatefulWidget {
  const StocktakeReviewScreen({super.key, required this.stocktakeId});

  final int stocktakeId;

  @override
  ConsumerState<StocktakeReviewScreen> createState() =>
      _StocktakeReviewScreenState();
}

class _StocktakeReviewScreenState extends ConsumerState<StocktakeReviewScreen> {
  final Map<int, int> _keep = {};
  final Set<int> _before = {};
  bool _zero = false;
  bool _busy = false;

  /// "COUNT AGAIN" (app 2.0.5): somebody goes and looks, and the number
  /// typed here takes the place of everything counted for the product.
  Future<void> _again(StocktakeItem item) async {
    final l10n = AppLocalizations.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final locale = ref.read(appLocaleProvider).languageCode;
    final qty = await showDialog<int>(
      context: context,
      builder: (_) => StocktakeReplaceDialog(
        name: item.name,
        was: stockQty(item.countedThousandths, item.unitName, locale: locale),
        unitName: item.unitName ?? '',
        all: true,
      ),
    );
    if (qty == null || !mounted) return;
    try {
      await container.read(stocktakeRepositoryProvider).recount(
        widget.stocktakeId,
        productId: item.productId,
        countedThousandths: qty,
      );
      // What was chosen between the old lines is not a question any more.
      if (mounted) {
        setState(() {
          _keep.remove(item.productId);
          _before.remove(item.productId);
        });
      }
    } on StocktakeException {
      if (mounted) _say(context, l10n.sttClosed);
    } on Object catch (error, stack) {
      if (isDeviceRefusal(error)) {
        if (mounted) _say(context, deviceRefusalText(l10n, error));
      } else {
        reportError(error, stack, context: 'stocktake recount');
        if (mounted) _say(context, l10n.saveFailedGeneric);
      }
    } finally {
      refreshPlaceData(container);
    }
  }

  Widget _againButton(AppLocalizations l10n, StocktakeItem item, String where) =>
      TextButton.icon(
        key: ValueKey('stocktake-again-$where-${item.productId}'),
        style: TextButton.styleFrom(
          padding: const EdgeInsetsDirectional.only(end: 8),
        ),
        onPressed: _busy ? null : () => _again(item),
        icon: const Icon(Icons.replay, size: 18),
        label: Text(l10n.sttAgain),
      );

  Future<void> _apply(StocktakeReview review) async {
    final l10n = AppLocalizations.of(context);
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final locale = ref.read(appLocaleProvider).languageCode;
    final sure = await showDialog<bool>(
      context: context,
      builder: (_) => StocktakeApplyDialog(
        count: review.counted,
        products: formatMinor(review.counted, decimals: 0, locale: locale),
        quiet: review.quietDevices.length,
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final done = await container
          .read(stocktakeRepositoryProvider)
          .apply(
            widget.stocktakeId,
            choices: StocktakeChoices(
              keepDevice: Map.of(_keep),
              countedBefore: Set.of(_before),
              missingToZero: _zero,
            ),
          );
      refreshStockData(container);
      refreshPlaceData(container);
      container.invalidate(auditLogProvider);
      if (mounted) {
        _say(
          context,
          l10n.sttApplied(
            done,
            formatMinor(done, decimals: 0, locale: locale),
          ),
        );
      }
      navigator.pop();
    } on StocktakeException catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        _say(
          context,
          error.refusal == StocktakeRefusal.empty
              ? l10n.sttEmpty
              : l10n.sttClosed,
        );
      }
    } on Object catch (error, stack) {
      if (mounted) setState(() => _busy = false);
      if (isDeviceRefusal(error)) {
        if (mounted) _say(context, deviceRefusalText(l10n, error));
      } else {
        reportError(error, stack, context: 'stocktake apply');
        if (mounted) _say(context, l10n.saveFailedGeneric);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final costs =
        ref.watch(seesCostsProvider) ||
        ref.watch(allowsProvider(Permission.viewCostProfit));
    final devices = {
      for (final device in ref.watch(shopDevicesProvider).value ?? const [])
        device.deviceNo: device.name,
    };
    final money = ref.watch(baseMoneyProvider);
    final found = ref.watch(stocktakeReviewProvider(widget.stocktakeId));
    final review = found.value;
    String qty(int thousandths, String? unit) =>
        stockQty(thousandths, unit, locale: locale);
    String number(int value) => formatMinor(value, decimals: 0, locale: locale);
    String deviceName(int no) => devices[no] ?? l10n.sttDeviceNo(number(no));
    String time(DateTime at) =>
        formatInvoiceDateTime(at.toLocal(), locale: locale);
    Widget header(String text, {String? key}) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        text,
        key: key == null ? null : ValueKey(key),
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
    if (review == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.sttReview)),
        body: found.hasError
            ? LoadErrorView(found.error!, found.stackTrace)
            : const Center(child: CircularProgressIndicator()),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(l10n.sttReview)),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              key: const ValueKey('stocktake-review-list'),
              children: [
                ListTile(
                  key: const ValueKey('stocktake-matches'),
                  leading: const Icon(Icons.check_circle_outline),
                  title: Text(
                    l10n.sttMatches(
                      review.matches.length,
                      number(review.matches.length),
                    ),
                  ),
                  subtitle: costs && review.differences.isNotEmpty
                      ? Text(
                          l10n.sttTotalDifference(
                            money(review.totalDifferenceBaseMinor),
                          ),
                        )
                      : null,
                ),
                if (review.quietDevices.isNotEmpty) ...[
                  header(l10n.sttQuietDevices, key: 'stocktake-quiet'),
                  for (final device in review.quietDevices)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.wifi_off),
                      title: Text(device.name),
                      subtitle: Text(
                        syncLastSyncedText(
                          l10n,
                          device.lastHeard,
                          now: ref.watch(clockProvider)(),
                          locale: locale,
                        ),
                      ),
                    ),
                ],
                if (review.differences.isNotEmpty) ...[
                  header(
                    l10n.sttDifferences(
                      review.differences.length,
                      number(review.differences.length),
                    ),
                    key: 'stocktake-differences',
                  ),
                  // (A row of its own, not a list tile: the name, the two
                  // numbers and the value grow with the font.)
                  for (final item in review.differences)
                    Padding(
                      key: ValueKey('stocktake-diff-${item.productId}'),
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  style: theme.textTheme.bodyLarge,
                                ),
                                Text(
                                  l10n.sttDifferenceLine(
                                    qty(
                                      item.expectedThousandths,
                                      item.unitName,
                                    ),
                                    qty(item.countedThousandths, item.unitName),
                                  ),
                                  style: theme.textTheme.bodySmall,
                                ),
                                _againButton(l10n, item, 'diff'),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              StockQtyText(
                                '${item.differenceThousandths > 0 ? '+' : ''}'
                                '${qty(item.differenceThousandths, item.unitName)}',
                                color: item.differenceThousandths < 0
                                    ? theme.colorScheme.error
                                    : null,
                              ),
                              if (costs && item.valueBaseMinor != null)
                                Text(
                                  money(item.valueBaseMinor!),
                                  style: theme.textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      l10n.sttCountAgainHint,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
                if (review.twice.isNotEmpty) ...[
                  header(l10n.sttTwice, key: 'stocktake-twice'),
                  for (final item in review.twice)
                    Padding(
                      key: ValueKey('stocktake-twice-${item.productId}'),
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.name, style: theme.textTheme.bodyLarge),
                          Text(
                            l10n.sttTwiceLine(
                              [
                                for (final count in item.byDevice.values)
                                  qty(count, item.unitName),
                              ].join(' + '),
                            ),
                          ),
                          Wrap(
                            spacing: 8,
                            children: [
                              ChoiceChip(
                                key: ValueKey(
                                  'stocktake-add-${item.productId}',
                                ),
                                label: Text(l10n.sttAddThem),
                                selected: !_keep.containsKey(item.productId),
                                onSelected: (_) => setState(
                                  () => _keep.remove(item.productId),
                                ),
                              ),
                              for (final MapEntry(key: device, value: count)
                                  in item.byDevice.entries)
                                ChoiceChip(
                                  key: ValueKey(
                                    'stocktake-keep-${item.productId}-$device',
                                  ),
                                  label: Text(
                                    l10n.sttKeepOne(
                                      deviceName(device),
                                      qty(count, item.unitName),
                                    ),
                                  ),
                                  selected: _keep[item.productId] == device,
                                  onSelected: (_) => setState(
                                    () => _keep[item.productId] = device,
                                  ),
                                ),
                            ],
                          ),
                          _againButton(l10n, item, 'twice'),
                        ],
                      ),
                    ),
                ],
                if (review.soldMeanwhile.isNotEmpty) ...[
                  header(l10n.sttSoldMeanwhile, key: 'stocktake-sold'),
                  for (final item in review.soldMeanwhile)
                    Padding(
                      key: ValueKey('stocktake-sold-${item.productId}'),
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.name, style: theme.textTheme.bodyLarge),
                          Text(
                            l10n.sttSoldLine(
                              qty(
                                item.soldMeanwhileThousandths.abs(),
                                item.unitName,
                              ),
                              time(item.firstAt),
                              time(item.lastAt),
                            ),
                          ),
                          Wrap(
                            spacing: 8,
                            children: [
                              ChoiceChip(
                                key: ValueKey(
                                  'stocktake-after-${item.productId}',
                                ),
                                label: Text(l10n.sttCountedAfter),
                                selected: !_before.contains(item.productId),
                                onSelected: (_) => setState(
                                  () => _before.remove(item.productId),
                                ),
                              ),
                              ChoiceChip(
                                key: ValueKey(
                                  'stocktake-before-${item.productId}',
                                ),
                                label: Text(l10n.sttCountedBefore),
                                selected: _before.contains(item.productId),
                                onSelected: (_) =>
                                    setState(() => _before.add(item.productId)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
                if (review.missing.isNotEmpty) ...[
                  header(
                    l10n.sttMissing(
                      review.missing.length,
                      number(review.missing.length),
                    ),
                    key: 'stocktake-missing',
                  ),
                  SwitchListTile(
                    key: const ValueKey('stocktake-missing-zero'),
                    title: Text(l10n.sttMissingZero),
                    subtitle: Text(l10n.sttMissingZeroHint),
                    value: _zero,
                    onChanged: (on) => setState(() => _zero = on),
                  ),
                  for (final item in review.missing.take(100))
                    ListTile(
                      dense: true,
                      title: Text(item.name),
                      trailing: Text(
                        item.counted
                            ? qty(item.expectedThousandths, item.unitName)
                            : '–',
                      ),
                    ),
                ],
                if (review.matches.isNotEmpty) ...[
                  header(l10n.sttMatchesTitle),
                  for (final item in review.matches.take(200))
                    ListTile(
                      dense: true,
                      title: Text(item.name),
                      trailing: Text(
                        qty(item.countedThousandths, item.unitName),
                      ),
                    ),
                ],
                SizedBox(height: 16 + MediaQuery.paddingOf(context).bottom),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const ValueKey('stocktake-apply'),
                  onPressed:
                      _busy ||
                          (review.counted == 0 &&
                              !(_zero && review.missing.isNotEmpty))
                      ? null
                      : () => _apply(review),
                  icon: const Icon(Icons.done_all),
                  label: Text(l10n.sttApply),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Apply the stocktake?" — after it, it is never changed. Pops true.
class StocktakeApplyDialog extends StatelessWidget {
  const StocktakeApplyDialog({
    super.key,
    required this.count,
    required this.products,
    required this.quiet,
  });

  /// How many products are counted.
  final int count;

  /// [count] as it is read.
  final String products;

  /// Devices that have not reported.
  final int quiet;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('stocktake-apply-dialog'),
      scrollable: true,
      title: Text(l10n.sttApplyTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.sttApplyText(count, products)),
          if (quiet > 0) ...[
            const SizedBox(height: 8),
            Text(
              l10n.sttApplyQuiet,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('stocktake-apply-yes'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.sttApply),
        ),
      ],
    );
  }
}
