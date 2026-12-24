import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/hub_only_notice.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/sideways.dart';
import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../data/repositories/product_repository.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/product.dart';
import '../../domain/models/unit.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../domain/models/permission.dart';
import '../users/authorize.dart';
import '../vouchers/voucher_providers.dart';
import 'bulk_cost_screen.dart';
import 'bulk_price_screen.dart';
import 'import_screen.dart';
import 'merge_duplicates_screen.dart';
import 'product_enable.dart';
import 'product_form_screen.dart';
import 'product_groups.dart';
import 'product_groups_screen.dart';
import 'products_providers.dart';

enum _KindFilter { all, goods, services }

class ProductsScreen extends ConsumerWidget {
  const ProductsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final filter = ref.watch(productsFilterProvider);
    final products = ref.watch(productsListProvider);

    final kindFilter = switch (filter.kind) {
      null => _KindFilter.all,
      ProductKind.goods => _KindFilter.goods,
      ProductKind.service => _KindFilter.services,
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.navProducts),
        actions: [
          PopupMenuButton<void>(
            itemBuilder: (context) => [
              CheckedPopupMenuItem<void>(
                checked: filter.showInactive,
                child: Text(l10n.showInactive),
                onTap: () => ref
                    .read(productsFilterProvider.notifier)
                    .setShowInactive(!filter.showInactive),
              ),
              // The bulk tools and the merge rewrite the whole catalog:
              // the main device's, greyed on a client of a shop.
              PopupMenuItem<void>(
                key: const ValueKey('products-bulk-price'),
                enabled: !DeviceGate.isClient,
                child: HubOnlyMenuLabel(l10n.bulkTitle),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const BulkPriceScreen(),
                  ),
                ),
              ),
              // Profit (1.2.0): the costs, by one percentage. Not there at
              // all while the feature is off.
              if (featureOn(Feature.profit))
                PopupMenuItem<void>(
                  key: const ValueKey('products-bulk-cost'),
                  enabled: !DeviceGate.isClient,
                  child: HubOnlyMenuLabel(l10n.costBulkTitle),
                  onTap: () => openBulkCost(Navigator.of(context)),
                ),
              // Groups (2.0.1): for a shop that keeps stock.
              if (featureOn(Feature.inventory))
                PopupMenuItem<void>(
                  key: const ValueKey('products-groups'),
                  child: Text(l10n.grpTitle),
                  onTap: () => openProductGroups(context),
                ),
              // Products from an Excel file (2.0.6), with what there is of
              // them.
              if (featureOn(Feature.inventory))
                PopupMenuItem<void>(
                  key: const ValueKey('products-import'),
                  enabled: !DeviceGate.isClient,
                  child: HubOnlyMenuLabel(l10n.impTitle),
                  onTap: () => openProductImport(context),
                ),
              PopupMenuItem<void>(
                key: const ValueKey('products-merge-duplicates'),
                enabled: !DeviceGate.isClient,
                child: HubOnlyMenuLabel(l10n.mergeDuplicatesTitle),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const MergeDuplicatesScreen(),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      // (A column upright; on a phone held sideways the search box and the
      // filter fold away with the first drag: see [FoldingColumn].)
      body: FoldingColumn(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            // Starts with the text the list is still filtered by (the
            // filter outlives the screen), never empty over a narrowed list.
            child: TextFormField(
              initialValue: ref.read(productsFilterProvider).query,
              decoration: InputDecoration(
                hintText: l10n.searchProductsHint,
                prefixIcon: const Icon(Icons.search),
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                isDense: true,
              ),
              onChanged:
                  ref.read(productsFilterProvider.notifier).setQuery,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SegmentedButton<_KindFilter>(
              segments: [
                ButtonSegment(
                    value: _KindFilter.all, label: Text(l10n.filterAll)),
                ButtonSegment(
                    value: _KindFilter.goods, label: Text(l10n.filterGoods)),
                ButtonSegment(
                    value: _KindFilter.services,
                    label: Text(l10n.filterServices)),
              ],
              selected: {kindFilter},
              onSelectionChanged: (selection) {
                ref.read(productsFilterProvider.notifier).setKind(
                      switch (selection.first) {
                        _KindFilter.all => null,
                        _KindFilter.goods => ProductKind.goods,
                        _KindFilter.services => ProductKind.service,
                      },
                    );
              },
            ),
          ),
          ProductGroupBar(
            selected: ref.watch(productsGroupProvider).value,
            onSelected: ref.read(productsFilterProvider.notifier).setGroup,
          ),
          Expanded(
            child: products.when(
              data: (items) => items.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Opacity(
                            opacity: 0.5,
                            child: Image.asset(
                              'assets/branding/souqi_mark.png',
                              height: 80,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(l10n.noProducts),
                        ],
                      ),
                    )
                  : ListView.builder(
                      // A PHONE HELD SIDEWAYS (app 1.4.5): room under the
                      // last product for "Add product" — the button lay
                      // over its star and its menu, and the list could not
                      // be scrolled any further. (Upright the list is as it
                      // was.)
                      padding: isSidewaysPhone(context)
                          ? EdgeInsets.only(
                              bottom:
                                  88 + MediaQuery.paddingOf(context).bottom,
                            )
                          : null,
                      itemCount: items.length,
                      itemBuilder: (context, index) =>
                          _ProductTile(product: items[index]),
                    ),
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, stack) => LoadErrorView(e, stack),
            ),
          ),
        ],
      ),
      // (A client of a shop adds products too, since 1.4.1.)
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => _openForm(context),
        icon: const Icon(Icons.add),
        label: Text(l10n.addProduct),
      ),
    );
  }

  static void _openForm(BuildContext context, [Product? product]) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ProductFormScreen(product: product)),
    );
  }
}

class _ProductTile extends ConsumerWidget {
  const _ProductTile({required this.product});

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final units = ref.watch(unitMapProvider).value ?? const <int, Unit>{};
    final currencies =
        ref.watch(currencyMapProvider).value ?? const <String, Currency>{};
    final theme = Theme.of(context);

    final currency = currencies[product.currencyCode];
    final price = currency == null
        ? product.currencyCode
        : formatMinor(
            product.priceMinor,
            decimals: currency.decimalPlaces,
            locale: locale,
            symbol:
                currency.symbol.isEmpty ? currency.code : currency.symbol,
          );
    final unit = product.unitId == null ? null : units[product.unitId];
    final details = [
      price,
      if (unit != null) unit.nameFor(locale),
      if (product.code != null) '#${product.code}',
    ].join(' · ');

    // A product sold from code stock shows what is left of it.
    final isCard = featureOn(Feature.vouchers) &&
        product.kind == ProductKind.service &&
        product.soldFromCodeStock;
    final stock = isCard ? ref.watch(voucherAvailabilityProvider).value : null;
    final have = stock?[product.id] ?? 0;
    final threshold = product.lowStockThreshold;
    final lowStock = have == 0 || (threshold != null && have <= threshold);

    return ListTile(
      enabled: product.isActive,
      leading: Icon(product.kind == ProductKind.goods
          ? Icons.shopping_basket
          : Icons.sim_card),
      title: Row(
        children: [
          Flexible(child: Text(product.name)),
          if (!product.isActive) ...[
            const SizedBox(width: 8),
            Chip(
              label: Text(l10n.inactiveBadge),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ],
      ),
      subtitle: stock == null && product.isActive
          ? Text(details)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(details),
                if (stock != null)
                  Text(
                    have == 0
                        ? l10n.stockOut
                        : l10n.stockCount(
                            formatMinor(have, decimals: 0, locale: locale),
                          ),
                    key: ValueKey('product-stock-${product.id}'),
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: lowStock
                          ? theme.colorScheme.error
                          : theme.colorScheme.primary,
                    ),
                  ),
                // Switched off — by its owner, or because it was deleted
                // and had been sold: one tap puts it back (app 1.4.6).
                if (!product.isActive)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: FilledButton.tonalIcon(
                      key: ValueKey('product-enable-${product.id}'),
                      onPressed: () => enableProduct(
                        context,
                        id: product.id!,
                        name: product.name,
                      ),
                      icon: const Icon(Icons.restore, size: 18),
                      label: Text(l10n.fixProductEnable),
                    ),
                  ),
              ],
            ),
      onTap: () => ProductsScreen._openForm(context, product),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: Icon(
              product.isFavorite ? Icons.star : Icons.star_border,
              color: product.isFavorite ? theme.colorScheme.secondary : null,
            ),
            onPressed: () async {
              // The tile may be rebuilt away while the write runs: refresh
              // through the container, not through this tile's `ref`.
              final container =
                  ProviderScope.containerOf(context, listen: false);
              final repository = ref.read(productRepositoryProvider);
              if (!await authorize(context, Permission.manageProducts)) return;
              await repository
                  .setFavorite(product.id!, !product.isFavorite);
              container.invalidate(productsListProvider);
            },
          ),
          PopupMenuButton<void>(
            itemBuilder: (context) => [
              PopupMenuItem<void>(
                child: Text(l10n.edit),
                onTap: () => ProductsScreen._openForm(context, product),
              ),
              PopupMenuItem<void>(
                child: Text(l10n.delete),
                onTap: () => _confirmDelete(context, ref),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    // Taken before the dialog: a confirmed delete is carried out even if
    // this tile was rebuilt away meanwhile.
    final container = ProviderScope.containerOf(context, listen: false);
    final repository = ref.read(productRepositoryProvider);
    if (!await authorize(context, Permission.manageProducts)) return;
    if (!context.mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.deleteProductTitle),
        content: Text(l10n.deleteProductMessage(product.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final result = await repository.delete(product.id!);
    container.invalidate(productsListProvider);
    if (result == ProductDeleteResult.deactivated) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.productDeactivatedMessage)),
      );
    }
  }
}
