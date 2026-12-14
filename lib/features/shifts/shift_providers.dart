import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/providers.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/shift.dart';
import '../../domain/models/shift_z_report.dart';
import '../../domain/models/voucher.dart';
import '../reports/report_device.dart';
import '../security/audit_providers.dart';
import '../users/user_session.dart';

/// SHIFTS & THE CASH DRAWER (app 1.3.0): what the screens read.
///
/// Nothing here is watched by anything while `featureOn(Feature.shifts)` is
/// false — every widget of the feature checks that first — so a shop that
/// never switches shifts on runs none of these queries.

/// The open shift of whoever is signed in on this device, with what moved
/// in it so far; null = no shift is open.
///
/// Read again whenever a shift is opened or closed, cash is moved
/// ([refreshShiftData]) or another user signs in.
final currentShiftProvider = FutureProvider<Shift?>((ref) async {
  if (!featureOn(Feature.shifts)) return null;
  // Another user: another shift.
  ref.watch(userSessionProvider.select((session) => session.currentId));
  return ref.watch(shiftRepositoryProvider).current();
});

/// WHOSE SHIFTS WHOEVER IS SIGNED IN MAY SEE (app 1.4.5) — the role's scope
/// for shifts (`UserSession.listScope(ScopeArea.shifts)`) as the repository
/// asks it. It narrows the list, the home card's "other open shifts", a
/// shift opened by its number and the Z reports, always IN THE QUERY.
///
/// (Until 1.4.4 the permission to manage shifts decided this. That
/// permission still decides what one may DO to another's shift: close it,
/// see its expected cash under blind close, correct it once closed.)
class ShiftReach {
  const ShiftReach({this.userId, this.deviceNo});

  /// A shop without users, an Owner, a role that sees every shift.
  static const ShiftReach all = ShiftReach();

  /// Only this user's shifts, on whatever device; null = anybody's.
  final int? userId;

  /// Only the shifts opened on this device; null = any device's.
  final int? deviceNo;

  bool get isAll => userId == null && deviceNo == null;

  @override
  bool operator ==(Object other) =>
      other is ShiftReach &&
      other.userId == userId &&
      other.deviceNo == deviceNo;

  @override
  int get hashCode => Object.hash(userId, deviceNo);
}

/// Follows the session: a role changed on the main device takes hold on a
/// running counter (`applyShopChangesLive`), and everything that watches
/// this reads again.
final shiftReachProvider = Provider<ShiftReach>((ref) {
  final scope = ref.watch(listScopeProvider(ScopeArea.shifts));
  return ShiftReach(
    userId: scope.userId,
    // On a device that never paired "this device" is everything there is:
    // nothing is narrowed, and the query stays what it was.
    deviceNo: scope.thisDeviceOnly && DeviceGate.isPaired
        ? DeviceGate.deviceNo
        : null,
  );
});

/// WHICH DEVICE'S SHIFTS THE LIST AND THE Z REPORT COVER: what the scope
/// says first; then, on the MAIN DEVICE, the device its user chose (all of
/// them unless one was chosen); a COUNTER shows its own — every device's
/// shifts are on the main device, a counter's copy of the others' may be
/// hours old; a device on its own has no devices to tell apart (null).
final shiftDeviceProvider = Provider<int?>((ref) {
  final reach = ref.watch(shiftReachProvider);
  if (reach.deviceNo != null) return reach.deviceNo;
  // The main device, a user who sees only their own shifts: wherever they
  // worked — never the device somebody else chose before them.
  if (DeviceGate.isHub && reach.userId != null) return null;
  return ref.watch(reportDeviceProvider(ReportArea.shifts));
});

/// One shift with everything about it (an open one: live figures) — null
/// also for a shift whoever is signed in may not see ([ShiftReach]).
final shiftByIdProvider =
    FutureProvider.autoDispose.family<Shift?, int>((ref, id) async {
  // A cash movement or an adjustment: read again.
  ref.watch(shiftRevisionProvider);
  final reach = ref.watch(shiftReachProvider);
  return ref
      .watch(shiftRepositoryProvider)
      .byId(id, userId: reach.userId, deviceNo: reach.deviceNo);
});

/// THE OTHER OPEN SHIFTS (app 1.4.5), for the home card: the shifts that
/// are open and are not the one in front of whoever is signed in — on the
/// MAIN DEVICE every other device's (and the other users' on this one), on
/// a COUNTER the other users' on this counter. Always empty on a device
/// that never paired: its home screen is what it always was.
///
/// Narrowed by the role's scope; read again whenever a shift arrives from
/// another device or changes here ([refreshShiftData]).
final otherOpenShiftsProvider = FutureProvider<List<Shift>>((ref) async {
  if (!featureOn(Feature.shifts) || !DeviceGate.isPaired) return const [];
  ref
    ..watch(shiftRevisionProvider)
    // Another user: another "own shift", another scope.
    ..watch(userSessionProvider.select((session) => session.currentId));
  final reach = ref.watch(shiftReachProvider);
  return ref.watch(shiftRepositoryProvider).otherOpenShifts(
        userId: reach.userId,
        deviceNo: DeviceGate.isClient ? DeviceGate.deviceNo : reach.deviceNo,
      );
});

/// What a Z report is asked for.
class ZQuery {
  const ZQuery({
    required this.from,
    required this.to,
    this.userId,
    this.deviceNo,
  });

  /// About when a shift was OPENED: inclusive / exclusive.
  final DateTime from;
  final DateTime to;

  /// Null = everyone's (0 = the shifts without a user).
  final int? userId;

  /// Null = every device's.
  final int? deviceNo;

  @override
  bool operator ==(Object other) =>
      other is ZQuery &&
      other.from == from &&
      other.to == to &&
      other.userId == userId &&
      other.deviceNo == deviceNo;

  @override
  int get hashCode => Object.hash(from, to, userId, deviceNo);
}

/// The Z report of a period (see `ZReport`); read again when a shift is
/// closed, corrected or arrives from another device.
final shiftZReportProvider =
    FutureProvider.autoDispose.family<ZReport, ZQuery>((ref, query) async {
  ref.watch(shiftRevisionProvider);
  return ref.watch(shiftRepositoryProvider).zReport(
        from: query.from,
        to: query.to,
        userId: query.userId,
        deviceNo: query.deviceNo,
      );
});

class _Revision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

/// Goes up whenever anything about a shift changed.
final shiftRevisionProvider = NotifierProvider<_Revision, int>(_Revision.new);

/// A shift was opened or closed, cash moved, or a closed shift corrected:
/// every screen that shows one reads again. Takes the container, so a sheet
/// that was closed while it saved still refreshes what is behind it.
void refreshShiftData(ProviderContainer container) {
  container
    ..invalidate(currentShiftProvider)
    ..invalidate(auditLogProvider);
  container.read(shiftRevisionProvider.notifier).bump();
  container.read(noShiftAcceptedProvider.notifier).reset();
}

/// The FIGURES of a shift changed and no shift was opened or closed — cash
/// in or out, or a correction, that arrived from another device: what shows
/// a shift reads again. The seller's answer to "sell without a shift" is
/// left alone (see [refreshShiftData], which also forgets it).
void refreshShiftFigures(ProviderContainer container) {
  container.invalidate(currentShiftProvider);
  container.read(shiftRevisionProvider.notifier).bump();
}

/// The seller chose "Sell without a shift" (rule PROMPT): not asked again
/// until a shift is opened or closed, or somebody else signs in.
class NoShiftAcceptedNotifier extends Notifier<bool> {
  @override
  bool build() {
    ref.watch(userSessionProvider.select((session) => session.currentId));
    return false;
  }

  void accept() => state = true;

  void reset() => state = false;
}

final noShiftAcceptedProvider =
    NotifierProvider<NoShiftAcceptedNotifier, bool>(
  NoShiftAcceptedNotifier.new,
);

/// The shop's choices about shifts (Settings → Shifts).
class ShiftSettings {
  const ShiftSettings({
    this.blindClose = false,
    this.noShiftRule = NoShiftRule.prompt,
    this.denominations = defaultDenominations,
  });

  /// The expected cash is not shown until the count is confirmed.
  final bool blindClose;

  /// What happens to a sale with no shift open.
  final NoShiftRule noShiftRule;

  /// Currency code → the notes and coins offered when it is counted.
  final Map<String, List<int>> denominations;

  /// The faces of [currencyCode], largest first; empty = counted as one
  /// amount.
  List<int> facesOf(String currencyCode) =>
      denominations[currencyCode] ?? const [];

  static ShiftSettings fromMap(Map<String, String> stored) => ShiftSettings(
        blindClose: stored[SettingsKeys.shiftBlindClose] == '1',
        noShiftRule:
            NoShiftRule.fromDb(stored[SettingsKeys.shiftNoShiftRule]),
        denominations:
            decodeDenominations(stored[SettingsKeys.cashDenominations]),
      );
}

class ShiftSettingsNotifier extends AsyncNotifier<ShiftSettings> {
  @override
  Future<ShiftSettings> build() async => ShiftSettings.fromMap(
        await ref.watch(settingsRepositoryProvider).getAll(),
      );

  Future<void> _write(
    ShiftSettings next,
    String key,
    String value,
    Map<String, Object?> details,
  ) async {
    state = AsyncData(next);
    await ref.read(settingsRepositoryProvider).setString(key, value);
    // How the drawer is counted is the owner's business: what changed is
    // written down.
    await ref.read(auditRepositoryProvider).log(
          AuditAction.shiftSettings,
          entityType: 'settings',
          details: details,
        );
    ref.invalidate(auditLogProvider);
  }

  Future<void> setBlindClose(bool on) async {
    final current = await future;
    if (current.blindClose == on) return;
    await _write(
      ShiftSettings(
        blindClose: on,
        noShiftRule: current.noShiftRule,
        denominations: current.denominations,
      ),
      SettingsKeys.shiftBlindClose,
      on ? '1' : '0',
      {'blind_close': on},
    );
  }

  Future<void> setNoShiftRule(NoShiftRule rule) async {
    final current = await future;
    if (current.noShiftRule == rule) return;
    await _write(
      ShiftSettings(
        blindClose: current.blindClose,
        noShiftRule: rule,
        denominations: current.denominations,
      ),
      SettingsKeys.shiftNoShiftRule,
      rule.db,
      {'no_shift_rule': rule.db},
    );
  }

  /// The faces of one currency (minor units); stored largest first, each
  /// once. An empty list = that currency is counted as one amount.
  Future<void> setFaces(String currencyCode, List<int> faces) async {
    final current = await future;
    final clean = {
      for (final face in faces)
        if (face > 0) face,
    }.toList()
      ..sort((a, b) => b.compareTo(a));
    final next = {...current.denominations, currencyCode: clean};
    await _write(
      ShiftSettings(
        blindClose: current.blindClose,
        noShiftRule: current.noShiftRule,
        denominations: next,
      ),
      SettingsKeys.cashDenominations,
      encodeDenominations(next),
      {'denominations': currencyCode},
    );
  }

  /// Back to the built-in lists.
  Future<void> resetDenominations() async {
    final current = await future;
    await _write(
      ShiftSettings(
        blindClose: current.blindClose,
        noShiftRule: current.noShiftRule,
      ),
      SettingsKeys.cashDenominations,
      '',
      {'denominations': 'default'},
    );
  }
}

final shiftSettingsProvider =
    AsyncNotifierProvider<ShiftSettingsNotifier, ShiftSettings>(
  ShiftSettingsNotifier.new,
);

/// The currencies a drawer can hold: the base currency first, then every
/// other active one that has a rate (only the base while the shop sells in
/// one currency). A currency whose rate was never entered cannot be sold in,
/// and money in it could not be valued: it is not offered.
final shiftCurrenciesProvider = FutureProvider<List<Currency>>((ref) async {
  final all = await ref.watch(currenciesProvider.future);
  final base = await ref.watch(baseCurrencyProvider.future);
  return [
    base,
    if (featureOn(Feature.multiCurrency))
      for (final currency in all)
        if (currency.isActive &&
            currency.code != base.code &&
            currency.rateUpdatedAt != null)
          currency,
  ];
});

/// Every currency by code — an old shift may hold one that is switched off
/// today.
final shiftCurrencyTableProvider = Provider<Map<String, Currency>>((ref) {
  final all = ref.watch(currenciesProvider).value ?? const <Currency>[];
  return {for (final currency in all) currency.code: currency};
});

/// What a shift list is asking for.
class ShiftFilter {
  const ShiftFilter({this.from, this.to, this.userId, this.open});

  /// About when a shift was OPENED: inclusive / exclusive.
  final DateTime? from;
  final DateTime? to;

  /// Null = everyone; 0 = the shifts without a user.
  final int? userId;

  /// Null = both.
  final bool? open;

  @override
  bool operator ==(Object other) =>
      other is ShiftFilter &&
      other.from == from &&
      other.to == to &&
      other.userId == userId &&
      other.open == open;

  @override
  int get hashCode => Object.hash(from, to, userId, open);
}
