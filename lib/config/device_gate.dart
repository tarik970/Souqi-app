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

  /// A client: a copy of the shop that sells, takes debt payments, records
  /// expenses and keeps its own shifts (since app 1.4.1); what only the
  /// main device changes is greyed on its screens (`HubOnly`).
  static bool get isClient => role == DeviceRole.client;

  /// The device that holds the shop's truth.
  static bool get isHub => role == DeviceRole.hub;

  /// Part of a shop with several devices (its Hub or a client).
  static bool get isPaired => role.isPaired;

  /// A DISTRIBUTOR'S PHONE (app 2.0.7, `FieldCopy`): a client that holds no
  /// costs, no suppliers and no other place's stock. The figures it does
  /// not have are not shown as 0: their pages are not there
  /// ([costsOn] in features.dart), and nobody's PIN opens them.
  static bool isField = false;

  /// What the device's own database says about having been removed from its
  /// shop (app 1.4.3; `RemovedDevice.isRemoved`): set at every start, and
  /// by `removedStatusProvider` when the sync learns of it. Ask
  /// [isRemoved].
  static bool removed = false;

  /// A client that the main device removed: it reads, prints and backs up,
  /// and changes nothing of the shop any more — its refusals say "this
  /// phone was removed", not "changed on the main device only".
  static bool get isRemoved => isClient && removed;

  /// …and it had been the MAIN DEVICE, replaced by a promote (app 1.4.4):
  /// its refusals say "this phone was replaced as the main device". Set
  /// with [removed].
  static bool formerMain = false;
  static bool get isFormerMain => isRemoved && formerMain;

  /// Puts in force what the opened database says this device is
  /// (`SyncRepository.identity`; null = a file that is no device's live
  /// database: standalone). On every app start, on every start-over, and
  /// when a demo — its own standalone device — is entered or left.
  static void apply(DeviceIdentity? identity) {
    role = identity?.role ?? DeviceRole.standalone;
    deviceNo = identity?.deviceNo ?? 0;
    isField = isClient && (identity?.field ?? false);
    // (Whether it was removed is read from the database after this.)
    removed = false;
    formerMain = false;
    // What a distributor's phone does not have (purchases, costs): every
    // `featureOn` and `costsOn` follows. (An ordinary client has it all.)
    FeatureGate.applyDevice(field: isField);
  }

  /// This client became a distributor's phone, or stopped being one, while
  /// the app runs; everything else about it stays.
  static void applyKind({required bool field}) {
    isField = isClient && field;
    FeatureGate.applyDevice(field: isField);
  }

  /// Back to a standalone device (tests).
  static void reset() => apply(null);
}
