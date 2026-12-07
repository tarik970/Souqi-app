import 'package:sqflite/sqflite.dart';

import '../../domain/models/voucher.dart';
import '../repositories/audit_repository.dart';
import '../repositories/sync_repository.dart';
import '../sync/sync_store.dart';

/// A CLIENT'S AUTOMATIC BACKUP, HANDED OVER TO THE MAIN DEVICE (app 1.4.1).
///
/// A client backs itself up while it holds work the main device has not
/// acknowledged; once everything it made is there, a due automatic backup is
/// no longer made on it — the main device's backup covers the shop
/// (`DeviceJobs`, read at every run of the daily job).
///
/// THE FIRST TIME a due backup is left out for that reason is written down,
/// ONCE: the mark `SyncStore.backupHandedOver` and a line in the audit log
/// (`AuditAction.backupHandover`), in one transaction. Whether tonight's
/// backup runs is never read from the mark — it is decided from the work
/// that waits, every time: unsent work at a later due time and the backup
/// runs again, with nothing more written here.
///
/// The mark lives in `sync_state`, this device's own and never copied to
/// another: leaving the shop clears it, and the device is on its own
/// switches again.
///
/// CALLED BY THE APP ONLY. The background engine that runs the daily job at
/// night never writes the database; what it left out is decided again by
/// the app and recorded then.
class BackupHandover {
  BackupHandover(this._db);

  final Database _db;

  /// It was written down on this device (since it joined its shop).
  Future<bool> recorded() async =>
      await SyncStore(_db).readInt(SyncStore.backupHandedOver) == 1;

  /// Writes it down, unless it already is. Returns true when it was written
  /// now. Nothing on a device that is not a client, and nothing while work
  /// waits — asked again HERE, in the transaction that records it: a sale
  /// saved since the job looked is unsent work, and nothing was handed over.
  Future<bool> record() => _db.transaction((txn) async {
        final sync = SyncRepository(txn);
        if (await sync.role() != DeviceRole.client) return false;
        final store = SyncStore(txn);
        if (await store.readInt(SyncStore.backupHandedOver) == 1) return false;
        if (!(await sync.pendingUploads()).isEmpty) return false;
        await store.write(SyncStore.backupHandedOver, 1);
        await AuditRepository(txn).log(
          AuditAction.backupHandover,
          entityType: 'backup',
        );
        return true;
      });
}
