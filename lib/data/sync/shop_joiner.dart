import 'package:sqflite/sqflite.dart';

import '../../core/security/code_cipher.dart';
import '../../core/sync/noise_link.dart' show syncKeyFingerprint;
import '../backup/restore_journal.dart';
import '../db/app_database.dart';
import '../repositories/sync_repository.dart';
import 'client_session.dart';
import 'device_repository.dart';
import 'shop_copy.dart';
import 'sync_protocol.dart';

/// What joining a shop gave this device.
class JoinedShop {
  const JoinedShop({required this.database, required this.grant});

  /// This device's database of the shop, open.
  final AppDatabase database;
  final PairGrant grant;
}

/// How far a join is, for the screen.
enum JoinStep {
  /// Waiting for the owner's yes on the Hub.
  asking,

  /// The shop is arriving.
  copying,

  /// The copy is being checked and made this device's.
  checking,

  /// The device's data is being replaced.
  replacing,
}

/// THIS DEVICE JOINS A SHOP: ITS DATA IS REPLACED BY THE SHOP'S.
///
/// Decided by the owner (docs/sync-design.md, Q1): the phone's own data is
/// replaced — but only after a FULL BACKUP of it was made and shown to the
/// owner, and "Cancel" keeps everything. So:
/// - the backup is the caller's first step, before this is ever called
///   ([join] takes the backup's file name and writes it into the shop's
///   audit log: the record of where this phone's old data went);
/// - until the swap, nothing of this device's data is touched: the Hub's
///   copy is received, checked and prepared as a second file next to the
///   live database;
/// - the swap is the same journaled, crash-safe exchange of files a restore
///   uses (`RestoreJournal`): at every moment one of the two complete
///   databases is there, and a failure puts the old one back;
/// - only after the swap is the Hub told that the device is in.
class ShopJoiner {
  ShopJoiner({required this.factory, required this.keys});

  final DatabaseFactory factory;

  /// The phone's Keystore: the swap keeps this device's own card-code key
  /// (the Hub's key never leaves the Hub in this version — a client holds
  /// the shop's card codes as rows it cannot read).
  final SecretKeyStore keys;

  /// Throws `SyncRefusedException` / `SyncLinkClosed` / `ShopCopyException`
  /// with this device's data untouched and [live] still open, or
  /// `RestoreFailedException` (carrying the old database, reopened) when
  /// the swap itself failed and was undone.
  ///
  /// [closeLive] closes the live database (other code holds it). [fault]
  /// breaks the join at a named step, for tests. [expectHubKeyId]: the key
  /// id a scanned code carries (`PairingOffer.hubKeyFingerprint`).
  Future<JoinedShop> join({
    required AppDatabase live,
    required Future<void> Function() closeLive,
    required JoinSession session,
    required PairRequest request,
    required String hubAddress,
    required String backupName,
    List<int>? expectHubKeyId,
    void Function(JoinStep step)? onStep,
    void Function(int received, int total)? onProgress,
    void Function(String step)? fault,
  }) async {
    if (live.path == inMemoryDatabasePath) {
      throw StateError('an in-memory database cannot be replaced');
    }
    if (backupName.trim().isEmpty) {
      throw ArgumentError.value(backupName, 'backupName', 'join needs a backup');
    }
    final own = await SyncRepository(live.db).identity();
    if (own == null || own.role != DeviceRole.standalone) {
      throw WrongDeviceRoleException(own?.role ?? DeviceRole.standalone);
    }
    final journal = RestoreJournal(dbPath: live.path, keys: keys);
    final staged = journal.stagedPath;
    await RestoreJournal.deleteDatabaseFiles(staged);
    final PairGrant grant;
    try {
      onStep?.call(JoinStep.asking);
      grant = await session.request(request);
      // The code that was scanned names the Hub's key: a device that
      // answers with another one is not the Hub the owner showed.
      if (expectHubKeyId != null &&
          !_sameBytes(syncKeyFingerprint(grant.hubKey), expectHubKeyId)) {
        throw const SyncRefusedException(SyncRefusal.notHub);
      }
      fault?.call('granted');
      onStep?.call(JoinStep.copying);
      final copy = await session.fetchCopy(staged, onProgress: onProgress);
      fault?.call('copied');
      onStep?.call(JoinStep.checking);
      await ShopCopy.prepare(
        copy,
        factory: factory,
        grant: grant,
        own: own,
        ownSettings: await DeviceRepository.ownSettingRows(live.db),
        hubAddress: hubAddress,
        backupName: backupName,
      );
      fault?.call('prepared');
    } on Object {
      await RestoreJournal.deleteDatabaseFiles(staged);
      await session.close();
      rethrow;
    }
    onStep?.call(JoinStep.replacing);
    final AppDatabase joined;
    try {
      joined = await journal.swap<AppDatabase>(
        // This device's own key stays what it is.
        newKeys: await keys.read(CodeCipher.keyName),
        close: closeLive,
        open: () => AppDatabase.open(factory: factory, path: live.path),
        closeOpened: (db) => db.close(),
        fault: fault,
      );
    } on Object {
      await session.close();
      rethrow;
    }
    // The device is in its shop. If this last word is lost, the Hub undoes
    // the adding and refuses the device at its first connection — which
    // the device shows as "removed from the shop"; its old data is in the
    // backup either way.
    await session.done();
    return JoinedShop(database: joined, grant: grant);
  }

  static bool _sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
