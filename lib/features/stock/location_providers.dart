import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/providers.dart';
import '../../data/repositories/location_repository.dart';
import '../../data/repositories/place_reports.dart';
import '../../data/repositories/stocktake_repository.dart';
import '../../data/repositories/transfer_repository.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/stock.dart';
import '../../domain/models/stocktake.dart';
import '../../domain/models/transfer.dart';
import '../../l10n/generated/app_localizations.dart';
import '../users/user_session.dart';
import 'stock_providers.dart';

/// SEVERAL PLACES ON THE SCREENS (app 2.0.2, docs/inventory-design.md §3,
/// §6.4, §10). Everything here is empty — and reads nothing — while the
/// shop has one place.

final locationRepositoryProvider = Provider<LocationRepository>(
  (ref) => LocationRepository(ref.watch(databaseProvider).db),
);

final transferRepositoryProvider = Provider<TransferRepository>(
  (ref) => TransferRepository(ref.watch(databaseProvider).db),
);

final stocktakeRepositoryProvider = Provider<StocktakeRepository>(
  (ref) => StocktakeRepository(ref.watch(databaseProvider).db),
);

final placeReportsProvider = Provider<PlaceReports>(
  (ref) => PlaceReports(ref.watch(databaseProvider).db),
);

/// The places a person can choose (switched-off ones left out), the shop
/// first. Empty while the shop has one place.
final stockPlacesProvider = FutureProvider<List<StockLocation>>((ref) async {
  if (!featureOn(Feature.multiLocation)) return const [];
  return ref.watch(locationRepositoryProvider).places();
});

/// The places whose stock this device can show, count and send from: every
/// place — on a distributor's phone (app 2.0.7) its own, the only one whose
/// numbers it holds.
final knownPlacesProvider = FutureProvider<List<StockLocation>>((ref) async {
  final places = await ref.watch(stockPlacesProvider.future);
  if (!DeviceGate.isField) return places;
  final here = await ref.watch(stockPlaceProvider.future);
  return [
    for (final place in places)
      if (place.id == here?.id) place,
  ];
});

/// Every place, switched-off ones too, and "on the way": for names.
final allPlacesProvider = FutureProvider<Map<int, StockLocation>>((ref) async {
  if (!featureOn(Feature.inventory)) return const {};
  return {
    for (final place in await ref.watch(stockRepositoryProvider).locations())
      place.id: place,
  };
});

/// The name of a place in the language of the screen.
String placeName(AppLocalizations l10n, StockLocation? place) {
  if (place == null) return l10n.locUnknown;
  if (place.isTransit) return l10n.locOnTheWay;
  if (place.isShop && place.name.trim().isEmpty) return l10n.locShop;
  return place.name.trim();
}

/// The name of the place with id [id], from [places] (as [allPlacesProvider]
/// has them).
String placeNameOf(
  AppLocalizations l10n,
  Map<int, StockLocation> places,
  int? id,
) =>
    placeName(l10n, id == null ? null : places[id]);

/// Whether the person on this device sees every place, or only this
/// device's own (the list scope `stock`, §15).
final seesAllPlacesProvider = Provider<bool>(
  (ref) =>
      ref.watch(
        userSessionProvider.select((s) => s.scopeOf(ScopeArea.stock)),
      ) ==
      DataScope.all,
);

// ---- Transfers ---------------------------------------------------------------

/// Which transfers the list shows.
typedef TransferQuery = ({bool open, int limit});

final transferListProvider = FutureProvider.autoDispose
    .family<List<TransferSummary>, TransferQuery>((ref, query) async {
  if (!featureOn(Feature.multiLocation)) return const [];
  final all = ref.watch(seesAllPlacesProvider);
  final here = all ? null : await ref.watch(stockPlaceProvider.future);
  return ref.watch(transferRepositoryProvider).list(
        open: query.open,
        locationId: here?.id,
        limit: query.limit,
      );
});

final transferProvider =
    FutureProvider.autoDispose.family<StockTransfer?, int>(
  (ref, id) => ref.watch(transferRepositoryProvider).transfer(id),
);

/// How many transfers wait to be received where this device sells from
/// (the main device: anywhere).
final transfersWaitingProvider = FutureProvider<int>((ref) async {
  if (!featureOn(Feature.multiLocation)) return 0;
  final here =
      DeviceGate.isClient ? await ref.watch(stockPlaceProvider.future) : null;
  return ref.watch(transferRepositoryProvider).waitingAt(here?.id);
});

/// "NOT RECEIVED FOR 3 DAYS": the main device's home page (§10).
final forgottenTransfersProvider =
    FutureProvider<List<TransferSummary>>((ref) async {
  if (!featureOn(Feature.multiLocation) || DeviceGate.isClient) {
    return const [];
  }
  return ref.watch(transferRepositoryProvider).forgotten();
});

// ---- Stocktakes ----------------------------------------------------------------

final stocktakeListProvider =
    FutureProvider.autoDispose<List<Stocktake>>((ref) async {
  if (!featureOn(Feature.multiLocation)) return const [];
  return ref.watch(stocktakeRepositoryProvider).list();
});

final stocktakeProvider = FutureProvider.autoDispose.family<Stocktake?, int>(
  (ref, id) => ref.watch(stocktakeRepositoryProvider).stocktake(id),
);

final stocktakeReviewProvider =
    FutureProvider.autoDispose.family<StocktakeReview, int>(
  (ref, id) => ref.watch(stocktakeRepositoryProvider).review(id),
);

/// The lines of a stocktake counted ON THIS DEVICE, newest first.
final stocktakeMyLinesProvider =
    FutureProvider.autoDispose.family<List<StocktakeLine>, int>(
  (ref, id) =>
      ref.watch(stocktakeRepositoryProvider).lines(id, here: true),
);

/// GOODS MOVED between places, or a stocktake changed: everything of
/// several places is read again.
void refreshPlaceData(ProviderContainer container) {
  container
    ..invalidate(stockPlacesProvider)
    ..invalidate(knownPlacesProvider)
    ..invalidate(allPlacesProvider)
    ..invalidate(transferListProvider)
    ..invalidate(transferProvider)
    ..invalidate(transfersWaitingProvider)
    ..invalidate(forgottenTransfersProvider)
    ..invalidate(stocktakeListProvider)
    ..invalidate(stocktakeProvider)
    ..invalidate(stocktakeReviewProvider)
    ..invalidate(stocktakeMyLinesProvider);
}

/// LOW HERE, THERE ELSEWHERE (§11.1): for the products of the stock list
/// that are low, the places that still have them — "Warehouse: 96 → move
/// 24" — before anything is bought. Empty with one place.
final stockElsewhereProvider = FutureProvider.autoDispose
    .family<Map<int, List<StockElsewhere>>, StockQuery>((ref, query) async {
  if (!featureOn(Feature.multiLocation)) return const {};
  final place = await ref.watch(stockViewPlaceProvider.future);
  if (place == null) return const {};
  final items = await ref.watch(stockListProvider(query).future);
  final low = {
    for (final item in items)
      if (item.stock.isLow) item.product.id!: item.stock,
  };
  if (low.isEmpty) return const {};
  return ref
      .watch(placeReportsProvider)
      .elsewhere(low, locationId: place.id);
});
