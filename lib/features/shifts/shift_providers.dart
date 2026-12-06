import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/features.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/providers.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/shift.dart';
import '../../domain/models/voucher.dart';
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

/// One shift with everything about it (an open one: live figures).
final shiftByIdProvider =
    FutureProvider.autoDispose.family<Shift?, int>((ref, id) async {
  // A cash movement or an adjustment: read again.
  ref.watch(shiftRevisionProvider);
  return ref.watch(shiftRepositoryProvider).byId(id);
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
