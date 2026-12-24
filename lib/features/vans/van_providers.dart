import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/providers.dart';
import '../../data/repositories/van_repository.dart';
import '../../domain/models/daily_summary.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/stock.dart';
import '../../domain/models/van.dart';
import '../customers/customers_providers.dart' show clockProvider;
import '../daily_summary/daily_summary_providers.dart';
import '../stock/location_providers.dart';
import '../stock/stock_providers.dart';
import '../users/user_session.dart';

/// VANS ON THE SCREENS (app 2.0.7, docs/inventory-design.md §16). Everything
/// here is empty — and reads nothing — while the shop has one place, and a
/// shop without a van sees nothing of it.

final vanRepositoryProvider = Provider<VanRepository>(
  (ref) => VanRepository(ref.watch(databaseProvider).db),
);

/// Whether the shop has a van that is in use.
final anyVanProvider = FutureProvider<bool>((ref) async {
  final places = await ref.watch(stockPlacesProvider.future);
  return places.any((place) => place.kind == StockLocation.van);
});

/// THE VAN THIS DEVICE SELLS FROM; null = it sells from another place.
final ownVanProvider = FutureProvider<StockLocation?>((ref) async {
  if (!featureOn(Feature.multiLocation)) return null;
  final here = await ref.watch(stockPlaceProvider.future);
  return here?.kind == StockLocation.van ? here : null;
});

/// Whether whoever is signed in sees "Vans": the stock of every place, on a
/// device that holds it, in a shop that has a van.
final seesVansProvider = Provider<bool>((ref) {
  if (!featureOn(Feature.multiLocation) || DeviceGate.isField) return false;
  final allowed = ref.watch(
    userSessionProvider.select((s) => s.allows(Permission.viewStock)),
  );
  return allowed &&
      ref.watch(seesAllPlacesProvider) &&
      (ref.watch(anyVanProvider).value ?? false);
});

/// Every van with its phone, its last contact and what waits.
final vansProvider = FutureProvider.autoDispose<List<Van>>((ref) async {
  if (!featureOn(Feature.multiLocation)) return const [];
  return ref.watch(vanRepositoryProvider).vans();
});

/// How far back the figures of a van go.
enum VanPeriod { today, week, month }

({DateTime from, DateTime to}) vanPeriod(VanPeriod period, DateTime now) {
  final days = switch (period) {
    VanPeriod.today => 1,
    VanPeriod.week => 7,
    VanPeriod.month => 30,
  };
  // Local midnights, not "24 hours": the clocks change.
  return (
    from: DateTime(now.year, now.month, now.day + 1 - days),
    to: DateTime(now.year, now.month, now.day + 1),
  );
}

final vanFiguresProvider = FutureProvider.autoDispose
    .family<VanFigures, ({int vanId, VanPeriod period})>((ref, key) async {
  final range = vanPeriod(key.period, ref.watch(clockProvider)());
  final costs = costsOn &&
      ref.watch(
        userSessionProvider.select((s) => s.allows(Permission.viewCostProfit)),
      );
  return ref.watch(vanRepositoryProvider).figures(
        key.vanId,
        from: range.from,
        to: range.to,
        withProfit: costs,
      );
});

/// THE CASH A DEVICE TOOK TODAY (null = the whole of a shop with one
/// device): the parts and the sum, as in the daily summary.
final vanCashProvider =
    FutureProvider.autoDispose.family<DailySummary, int?>(
  (ref, deviceNo) => ref.watch(dailySummaryRepositoryProvider).forDay(
        ref.watch(clockProvider)(),
        withProfit: false,
        deviceNo: deviceNo,
      ),
);

/// The goods of the van today: "End of day".
final vanDayProvider =
    FutureProvider.autoDispose.family<List<VanDayLine>, int>((ref, vanId) {
  final range = vanPeriod(VanPeriod.today, ref.watch(clockProvider)());
  return ref
      .watch(vanRepositoryProvider)
      .day(vanId, from: range.from, to: range.to);
});

/// The loads (ids of transfers) that wait to be received in the van this
/// device sells from, the oldest first. Empty on every other device.
final ownLoadsProvider = FutureProvider<List<int>>((ref) async {
  final van = await ref.watch(ownVanProvider.future);
  if (van == null) return const [];
  return [
    for (final transfer
        in await ref.watch(transferRepositoryProvider).unreceived())
      if (transfer.toId == van.id) transfer.id,
  ];
});

/// GOODS MOVED or a sale was made: what the van screens show is read again.
void refreshVanData(ProviderContainer container) {
  container
    ..invalidate(anyVanProvider)
    ..invalidate(ownVanProvider)
    ..invalidate(vansProvider)
    ..invalidate(vanFiguresProvider)
    ..invalidate(vanCashProvider)
    ..invalidate(vanDayProvider)
    ..invalidate(ownLoadsProvider);
}
