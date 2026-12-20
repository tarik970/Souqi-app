import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/providers.dart';
import '../../data/repositories/stock_repository.dart';
import '../../domain/models/cart.dart';
import '../../domain/models/stock.dart';
import '../../domain/models/unit.dart';
import '../products/product_groups.dart';
import '../products/products_providers.dart';
import '../sale/sale_providers.dart';

/// STOCK ON THE SCREENS (app 2.0.0). Everything here is empty — and reads
/// nothing — while the shop does not keep stock.

final stockRepositoryProvider = Provider<StockRepository>(
  (ref) => StockRepository(ref.watch(databaseProvider).db),
);

/// Where this device sells from; null while stock is off, and on a counter
/// the place has not reached yet.
final stockPlaceProvider = FutureProvider<StockLocation?>(
  (ref) async => featureOn(Feature.inventory)
      ? await ref.watch(stockRepositoryProvider).here()
      : null,
);

/// "Other devices can count stock" (a setting of the main device, for a
/// shop without users).
final countersStockProvider = FutureProvider<bool>(
  (ref) => ref
      .watch(settingsRepositoryProvider)
      .getBool(SettingsKeys.countersStock),
);

/// "312 of 1,840 counted", and how many are low and below zero.
final stockProgressProvider = FutureProvider.autoDispose<StockProgress>((
  ref,
) async {
  final place = await ref.watch(stockPlaceProvider.future);
  if (place == null) return const StockProgress();
  return ref.watch(stockRepositoryProvider).progress(locationId: place.id);
});

/// The same of one group of products (app 2.0.1).
final stockGroupProgressProvider =
    FutureProvider.autoDispose.family<StockProgress, int>((
  ref,
  groupId,
) async {
  final place = await ref.watch(stockPlaceProvider.future);
  if (place == null) return const StockProgress();
  return ref
      .watch(stockRepositoryProvider)
      .progress(locationId: place.id, groupId: groupId);
});

/// How many products are at or under their minimum: the home screen.
final stockLowCountProvider = FutureProvider<int>((ref) async {
  final place = await ref.watch(stockPlaceProvider.future);
  if (place == null) return 0;
  return ref.watch(stockRepositoryProvider).lowCount(locationId: place.id);
});

/// What the stock list shows: [limit] products of [filter] that match
/// [query], of one group or (null) of all.
typedef StockQuery = ({
  StockFilter filter,
  String query,
  int? groupId,
  int limit,
});

final stockListProvider =
    FutureProvider.autoDispose.family<List<StockItem>, StockQuery>((
  ref,
  query,
) async {
  final place = await ref.watch(stockPlaceProvider.future);
  if (place == null) return const [];
  return ref.watch(stockRepositoryProvider).list(
        locationId: place.id,
        filter: query.filter,
        query: query.query,
        groupId: query.groupId,
        limit: query.limit,
      );
});

/// The stock of one product here; null = it is not counted at all.
final stockOfProductProvider =
    FutureProvider.autoDispose.family<StockOnHand?, int>((ref, id) async {
  final place = await ref.watch(stockPlaceProvider.future);
  if (place == null) return null;
  final found = await ref
      .watch(stockRepositoryProvider)
      .stockOf([id], locationId: place.id);
  return found[id];
});

final stockHistoryProvider = FutureProvider.autoDispose
    .family<List<StockMovement>, ({int productId, int limit})>((
  ref,
  key,
) async {
  final place = await ref.watch(stockPlaceProvider.future);
  if (place == null) return const [];
  return ref.watch(stockRepositoryProvider).history(
        productId: key.productId,
        locationId: place.id,
        limit: key.limit,
      );
});

/// The group the value of the goods is about.
final stockValueGroupProvider =
    NotifierProvider.autoDispose<ProductGroupChoice, int?>(
  ProductGroupChoice.new,
);

final stockValueProvider = FutureProvider.autoDispose<StockValueReport>((
  ref,
) async {
  final groupId = ref.watch(stockValueGroupProvider);
  final place = await ref.watch(stockPlaceProvider.future);
  if (place == null) return const StockValueReport();
  return ref
      .watch(stockRepositoryProvider)
      .value(locationId: place.id, groupId: groupId);
});

/// WHERE THE VALUE COMES FROM (app 2.0.1, §7.5): null — and nothing is read
/// — while the shop does not enter its purchases.
final stockCostCheckProvider =
    FutureProvider.autoDispose<StockCostCheck?>((ref) async {
  if (!featureOn(Feature.purchases)) return null;
  final groupId = ref.watch(stockValueGroupProvider);
  final place = await ref.watch(stockPlaceProvider.future);
  if (place == null) return null;
  return ref
      .watch(stockRepositoryProvider)
      .costCheck(locationId: place.id, groupId: groupId);
});

/// Whether a product's stock is kept, as its own switch says (null = by its
/// kind).
final stockTrackingProvider = FutureProvider.autoDispose.family<bool?, int>(
  (ref, id) => ref.watch(stockRepositoryProvider).trackingOf(id),
);

/// The name of a unit in the language of the screen.
String unitNameOf(WidgetRef ref, int? unitId) {
  if (unitId == null) return '';
  final units = ref.watch(unitMapProvider).value ?? const <int, Unit>{};
  return units[unitId]
          ?.nameFor(ref.watch(appLocaleProvider).languageCode) ??
      '';
}

// ---- The sale ----------------------------------------------------------------

/// A product of the cart of which more is sold than this device knows of.
class StockShortage {
  const StockShortage({
    required this.productId,
    required this.name,
    required this.unitName,
    required this.haveThousandths,
    required this.wantedThousandths,
  });

  final int productId;
  final String name;

  /// The product's own unit, as the cart has it.
  final String? unitName;
  final int haveThousandths;

  /// Everything this sale takes of it, in base units: two lines of one
  /// product (a piece and a carton) are added up.
  final int wantedThousandths;

  int get leftThousandths => haveThousandths - wantedThousandths;
}

/// WHAT [lines] TAKE MORE THAN THERE IS at [locationId], by product (design
/// §9.2). A product not counted yet is never in it, nor one whose stock is
/// not kept. One small read by key, on this device; nobody else is asked.
Future<Map<int, StockShortage>> stockShortages(
  StockRepository repository,
  List<CartLine> lines, {
  required int locationId,
}) async {
  final wanted = <int, int>{};
  final first = <int, CartLine>{};
  for (final line in lines) {
    final id = line.productId;
    if (id == null) continue;
    wanted[id] = (wanted[id] ?? 0) + line.baseQtyThousandths;
    first.putIfAbsent(id, () => line);
  }
  if (wanted.isEmpty) return const {};
  final stock = await repository.stockOf(wanted.keys, locationId: locationId);
  return {
    for (final MapEntry(key: id, value: qty) in wanted.entries)
      if (stock[id] case final have?
          when have.isCounted && qty > 0 && qty > have.qtyThousandths)
        id: StockShortage(
          productId: id,
          name: first[id]!.name,
          unitName: first[id]!.baseUnitName ?? first[id]!.unitName,
          haveThousandths: have.qtyThousandths,
          wantedThousandths: qty,
        ),
  };
}

/// THE SALE SCREEN'S NOTE. Empty — and nothing is read — while stock is off
/// or the shop wants no warning. A note on the line and nothing more: Save
/// stays one tap, unless the owner chose "Forbid".
final cartStockProvider =
    FutureProvider.autoDispose<Map<int, StockShortage>>((ref) async {
  if (!featureOn(Feature.inventory)) return const {};
  final lines = ref.watch(cartProvider.select((cart) => cart.lines));
  final place = await ref.watch(stockPlaceProvider.future);
  if (place == null || place.belowZero == BelowZero.off || lines.isEmpty) {
    return const {};
  }
  return stockShortages(
    ref.watch(stockRepositoryProvider),
    lines,
    locationId: place.id,
  );
});

/// Whether what is seen is only what THIS device knows (a counter).
bool get stockIsACopy => DeviceGate.isClient;

/// GOODS MOVED — a sale, a return, a count, or rows from another device:
/// everything that shows a number of it is read again. (Not asked of the
/// feature switch: the moment stock is switched off is one of them. What no
/// screen shows is not read by this.)
void refreshStockData(ProviderContainer container) {
  container
    ..invalidate(stockPlaceProvider)
    ..invalidate(stockProgressProvider)
    ..invalidate(stockGroupProgressProvider)
    ..invalidate(stockLowCountProvider)
    ..invalidate(stockListProvider)
    ..invalidate(stockOfProductProvider)
    ..invalidate(stockHistoryProvider)
    ..invalidate(stockValueProvider)
    ..invalidate(stockCostCheckProvider)
    ..invalidate(stockTrackingProvider)
    ..invalidate(cartStockProvider);
}
