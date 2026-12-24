import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/features.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/providers.dart';
import '../../data/repositories/order_repository.dart';
import '../../domain/models/purchase_order.dart';

/// WHAT TO ORDER AND THE ORDERS ON THE SCREENS (app 2.0.6,
/// docs/inventory-design.md §11.2). Empty — and nothing is read — while the
/// shop does not enter what it buys.

final orderRepositoryProvider = Provider<OrderRepository>(
  (ref) => OrderRepository(ref.watch(databaseProvider).db),
);

/// How many days an order should last after it comes: what the page offers.
const List<int> orderCoverChoices = [3, 7, 14, 30];

/// What was chosen last, on this device.
final orderCoverDaysProvider = FutureProvider<int>((ref) async {
  final days = await ref
      .watch(settingsRepositoryProvider)
      .getInt(SettingsKeys.orderCoverDays, fallback: orderDefaultCoverDays);
  return days < 1 || days > 365 ? orderDefaultCoverDays : days;
});

Future<void> setOrderCoverDays(ProviderContainer container, int days) async {
  await container
      .read(settingsRepositoryProvider)
      .setString(SettingsKeys.orderCoverDays, '$days');
  container.invalidate(orderCoverDaysProvider);
}

/// Every product that is on sale and kept in stock, with what is to be
/// ordered of it.
final orderSuggestionsProvider =
    FutureProvider.autoDispose<List<OrderSuggestion>>((ref) async {
  if (!featureOn(Feature.purchases) || !featureOn(Feature.inventory)) {
    return const [];
  }
  final cover = await ref.watch(orderCoverDaysProvider.future);
  return ref.watch(orderRepositoryProvider).suggestions(
        coverDays: cover,
        packages: featureOn(Feature.packages),
      );
});

/// The suppliers something is to be ordered from.
final orderSuppliersProvider =
    FutureProvider.autoDispose<List<OrderSupplier>>((ref) async {
  final all = await ref.watch(orderSuggestionsProvider.future);
  return ref.watch(orderRepositoryProvider).suppliersOf(all);
});

typedef OrderQuery = ({OrderFilter filter, int? supplierId, int limit});

final ordersProvider = FutureProvider.autoDispose
    .family<List<PurchaseOrder>, OrderQuery>(
  (ref, query) => !featureOn(Feature.purchases)
      ? const <PurchaseOrder>[]
      : ref.watch(orderRepositoryProvider).list(
            filter: query.filter,
            supplierId: query.supplierId,
            limit: query.limit,
          ),
);

/// How many orders something is still expected of.
final openOrdersCountProvider = FutureProvider.autoDispose<int>(
  (ref) async => !featureOn(Feature.purchases)
      ? 0
      : await ref.watch(orderRepositoryProvider).openCount(),
);

final orderProvider = FutureProvider.autoDispose.family<PurchaseOrder?, int>(
  (ref, id) => ref.watch(orderRepositoryProvider).order(id),
);

final orderDeliveriesProvider = FutureProvider.autoDispose.family<
    List<({int id, int purchaseNo, String? prefix, DateTime at})>, int>(
  (ref, id) => ref.watch(orderRepositoryProvider).deliveriesOf(id),
);

/// The supplier chosen for a product; null = none is.
final productSupplierProvider = FutureProvider.autoDispose.family<int?, int>(
  (ref, id) => ref.watch(productRepositoryProvider).supplierOf(id),
);

/// AN ORDER WAS SENT, CANCELLED OR RECEIVED, or rows came from another
/// device.
void refreshOrders(ProviderContainer container) {
  container
    ..invalidate(orderSuggestionsProvider)
    ..invalidate(ordersProvider)
    ..invalidate(openOrdersCountProvider)
    ..invalidate(orderProvider)
    ..invalidate(orderDeliveriesProvider)
    ..invalidate(productSupplierProvider);
}
