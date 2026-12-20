import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../data/repositories/product_repository.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/product.dart';
import '../../domain/models/unit.dart';
import 'product_groups.dart';

class ProductsFilter {
  const ProductsFilter({
    this.query = '',
    this.kind,
    this.showInactive = false,
    this.groupId,
  });

  final String query;
  final ProductKind? kind;
  final bool showInactive;

  /// One group only (app 2.0.1); [ProductRepository.withoutGroup] = the
  /// products in none; null = all.
  final int? groupId;

  ProductsFilter copyWith({
    String? query,
    ProductKind? Function()? kind,
    bool? showInactive,
    int? Function()? groupId,
  }) {
    return ProductsFilter(
      query: query ?? this.query,
      kind: kind != null ? kind() : this.kind,
      showInactive: showInactive ?? this.showInactive,
      groupId: groupId != null ? groupId() : this.groupId,
    );
  }
}

class ProductsFilterNotifier extends Notifier<ProductsFilter> {
  @override
  ProductsFilter build() => const ProductsFilter();

  void setQuery(String query) => state = state.copyWith(query: query);

  void setKind(ProductKind? kind) => state = state.copyWith(kind: () => kind);

  void setShowInactive(bool show) => state = state.copyWith(showInactive: show);

  void setGroup(int? groupId) =>
      state = state.copyWith(groupId: () => groupId);
}

final productsFilterProvider =
    NotifierProvider<ProductsFilterNotifier, ProductsFilter>(
        ProductsFilterNotifier.new);

/// The chosen group while the shop still has it. The filter outlives the
/// screen: a group that was switched off since narrows nothing any more.
final productsGroupProvider = FutureProvider<int?>((ref) async {
  final chosen =
      ref.watch(productsFilterProvider.select((filter) => filter.groupId));
  if (chosen == null) return null;
  final groups = await ref.watch(productGroupsProvider.future);
  if (groups.isEmpty) return null;
  return chosen == ProductRepository.withoutGroup ||
          groups.any((group) => group.id == chosen)
      ? chosen
      : null;
});

final productsListProvider = FutureProvider<List<Product>>((ref) async {
  final filter = ref.watch(productsFilterProvider);
  final products = ref.watch(productRepositoryProvider);
  return products.list(
    query: filter.query,
    kind: filter.kind,
    includeInactive: filter.showInactive,
    groupId: filter.groupId == null
        ? null
        : await ref.watch(productsGroupProvider.future),
  );
});

final unitMapProvider = FutureProvider<Map<int, Unit>>((ref) async {
  final units = await ref.watch(unitsProvider.future);
  return {for (final u in units) u.id!: u};
});

final currencyMapProvider = FutureProvider<Map<String, Currency>>((ref) async {
  final currencies = await ref.watch(currenciesProvider.future);
  return {for (final c in currencies) c.code: c};
});
