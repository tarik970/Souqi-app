/// WHAT THIS DEVICE IS IN ITS SHOP, as every build reads it (app 1.4.0) —
/// the same pattern as `FeatureGate` in features.dart: a static that is set
/// when the app starts (or starts over) and asked everywhere without a
/// `ref`.
///
/// It is only the switchboard of what is SHOWN and offered. What a client
/// may not write is refused by the repositories (`HubOnlyException`) and,
/// under them, by the database itself (`local_state.ro_mask`) — both read
/// the role from the database, never from here. Code that runs in the
/// background engine reads the database too (`SyncRepository.role`): this
/// gate is not set there.
library;

import '../data/repositories/sync_repository.dart';
import 'features.dart';

abstract final class DeviceGate {
  /// Standalone until [apply] says otherwise: every shop that never paired,
  /// and every test that does not care.
  static DeviceRole role = DeviceRole.standalone;

  /// The device's number in its shop (0 = the first device / the Hub).
  static int deviceNo = 0;

  /// A client: a read copy of the shop plus its own cash sales (1.4a).
  static bool get isClient => role == DeviceRole.client;

  /// The device that holds the shop's truth.
  static bool get isHub => role == DeviceRole.hub;

  /// Part of a shop with several devices (its Hub or a client).
  static bool get isPaired => role.isPaired;

  /// Puts in force what the opened database says this device is
  /// (`SyncRepository.identity`; null = a file that is no device's live
  /// database: standalone). On every app start, on every start-over, and
  /// when a demo — its own standalone device — is entered or left.
  static void apply(DeviceIdentity? identity) {
    role = identity?.role ?? DeviceRole.standalone;
    deviceNo = identity?.deviceNo ?? 0;
    // The features a client does not have (cash-drawer shifts): every
    // `featureOn` follows.
    FeatureGate.applyDevice(client: isClient);
  }

  /// Back to a standalone device (tests).
  static void reset() => apply(null);
}
