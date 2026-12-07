import 'package:sqflite/sqflite.dart';

import '../../../data/repositories/sync_repository.dart';

/// WHICH OF THE DAILY JOB'S OUTPUTS THIS DEVICE MAKES (app 1.4.1), in a shop
/// with several devices:
///
/// - THE DAILY DEBT REPORT AND THE DAILY SUMMARY are made on the main device
///   only — it has the whole shop's figures. A client makes neither, by
///   schedule, as a catch-up or by hand.
/// - THE AUTOMATIC BACKUP of a client runs exactly as it is set up WHILE the
///   device holds work the main device has not acknowledged — that backup is
///   the only second copy of those sales. With everything acknowledged it no
///   longer runs: the main device's backup covers the shop
///   ([backupHandedOver]). Unsent work at a later due time and it runs again.
///
/// On the main device and on a device on its own nothing is different.
///
/// It is read FROM THE DATABASE at the moment of the run ([read]), never from
/// what a screen believes: a run planned before the device joined a shop
/// does nothing after it, and the device's own switches — which are never
/// touched by any of this — count again as they were the day it leaves.
class DeviceJobs {
  const DeviceJobs({
    this.role = DeviceRole.standalone,
    this.pending = PendingUploads.none,
  });

  /// A device on its own: everything it has switched on runs.
  static const DeviceJobs standalone = DeviceJobs();

  final DeviceRole role;

  /// CLIENT: what it has made and the main device has not acknowledged.
  final PendingUploads pending;

  bool get isClient => role == DeviceRole.client;

  /// The daily debt report and the daily summary may be made here.
  bool get shopReports => !isClient;

  /// The automatic backup may run here now.
  bool get backup => !isClient || !pending.isEmpty;

  /// CLIENT: everything it made is on the main device — its automatic backup
  /// stands still.
  bool get backupHandedOver => isClient && pending.isEmpty;

  /// What the database says now. It only reads.
  static Future<DeviceJobs> read(DatabaseExecutor db) async {
    final sync = SyncRepository(db);
    final role = await sync.role();
    if (role != DeviceRole.client) return DeviceJobs(role: role);
    return DeviceJobs(role: role, pending: await sync.pendingUploads());
  }

  /// [read] for the job itself: a database that cannot say what the device
  /// is must not cost the shop tonight's backup — it runs as it always did.
  static Future<DeviceJobs> readOrStandalone(DatabaseExecutor db) async {
    try {
      return await read(db);
    } on Object {
      return standalone;
    }
  }
}
