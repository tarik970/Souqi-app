import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../core/security/code_cipher.dart';
import '../../core/sync/link.dart';
import '../../core/sync/noise_link.dart' show syncKeyFingerprint;
import '../../core/sync/pairing_code.dart';
import '../../domain/models/voucher.dart' show AuditAction;
import '../db/app_database.dart';
import '../db/sync_schema.dart';
import '../repositories/audit_repository.dart';
import '../repositories/counter_repository.dart';
import '../repositories/customer_merge_repository.dart';
import '../repositories/supplier_merge_repository.dart';
import '../repositories/sync_repository.dart';
import 'archive_mirror.dart';
import 'code_key_import.dart';
import 'code_leases.dart';
import 'device_repository.dart';
import 'field_copy.dart';
import 'hand_in.dart';
import 'reconcile.dart';
import 'review_list.dart';
import 'stock_keeper.dart';
import 'sync_protocol.dart';
import 'sync_spec.dart';
import 'sync_store.dart';

/// What the screen shows before a counter is made the main device.
class PromoteInfo {
  const PromoteInfo({
    required this.hubNo,
    required this.hubName,
    required this.copyAt,
    required this.unsent,
  });

  /// The main device this counter followed until now.
  final int hubNo;
  final String hubName;

  /// When this device last had everything of the main device (null =
  /// never): "this copy is from …".
  final DateTime? copyAt;

  /// Records this device made and the old main device never acknowledged —
  /// they stay, as the new main device's own.
  final int unsent;
}

/// What a promote did.
class PromoteResult {
  const PromoteResult({
    required this.epoch,
    required this.fromDevice,
    required this.lockedCodes,
  });

  final int epoch;
  final int fromDevice;

  /// Unsold card codes of the old main device's pool: locked until the
  /// owner imports its card key or writes them off.
  final int lockedCodes;
}

/// What the main device knows of the shop's state of a main-device change,
/// for its screens.
class HubChangeState {
  const HubChangeState({
    this.movingTo,
    this.replacedBy,
    this.lockedPool,
    this.lockedCodes = 0,
    this.handOverDue = false,
    this.keyImportOpen = false,
    this.replacedSure = false,
  });

  /// [replacedBy] said so itself (app 1.4.4): this device hands in to it
  /// and is retired; otherwise only a counter told of a newer main device,
  /// and this one waits, frozen, to learn which.
  final bool replacedSure;

  /// MAIN DEVICE: the device it is being moved to (null = no move).
  final int? movingTo;

  /// MAIN DEVICE that learned another device is the main device now.
  final int? replacedBy;

  /// MAIN DEVICE (promoted): the device whose card pool waits for its key.
  final int? lockedPool;
  final int lockedCodes;

  /// COUNTER that was the main device: its card key and pool still go to
  /// the new main device.
  final bool handOverDue;

  /// A card key import was begun and not finished.
  final bool keyImportOpen;
}

/// A counter cannot follow the main device the code shows.
enum FollowProblem {
  /// The code is of another shop.
  otherShop,

  /// The device the code shows is not one this counter knows of its shop
  /// (it must have synced with the old main device after that device was
  /// added).
  unknownDevice,

  /// A typed code carries no key: the counter cannot tell which device it
  /// is. The code must be scanned.
  typed,

  /// The code is this device's own.
  itself,
}

class FollowException implements Exception {
  const FollowException(this.problem);

  final FollowProblem problem;

  @override
  String toString() => 'FollowException(${problem.name})';
}

/// A DISTRIBUTOR'S PHONE IS NEVER MADE THE MAIN DEVICE (app 2.0.7): it holds
/// no suppliers, no costs and no other place's stock (`FieldCopy`) — the
/// shop would lose them. The owner first makes it an ordinary counter, on
/// the main device; is that one gone, another counter or a backup takes its
/// place.
class FieldPhoneException implements Exception {
  const FieldPhoneException();

  @override
  String toString() => 'FieldPhoneException';
}

/// The main device cannot be moved to that device now.
class MoveNotPossibleException implements Exception {
  const MoveNotPossibleException(this.why);

  /// 'not_hub', 'unknown', 'removed', 'busy', 'self', 'field'.
  final String why;

  @override
  String toString() => 'MoveNotPossibleException($why)';
}

/// NO CARD IS SOLD HERE RIGHT NOW: this main device is being moved to
/// another (its cards go with it), or it learned that another device is
/// the main device now. Nothing was saved.
class CardsMovingException implements Exception {
  const CardsMovingException(this.device);

  /// The name of the device the cards go to.
  final String device;

  @override
  String toString() => 'CardsMovingException($device)';
}

/// THE MAIN DEVICE CHANGES (app 1.4.3, plan §4.R): a counter is made the
/// main device because the old one is gone (PROMOTE), the main device is
/// moved to a counter while both are there (MOVE), the old main device
/// comes back and becomes a counter (DEMOTE), counters follow the new main
/// device (FOLLOW). Replacing a device by a new phone is
/// `DeviceRepository.admit(replaces:)`.
///
/// Every change of role is ONE transaction; the card key is handed over by
/// `CodeKeyImport`, which survives a crash at any point.
///
/// `sync_state` keys of this file:
/// - `moving` (main device): the device it is being moved to;
/// - `oldhub` (promoted main device): the main device it replaced, and the
///   epoch this device knew it at — told so when it can be reached
///   ([tellFormerHub]);
/// - `hubfrom` (a main device made so by a promote or a move): the epoch
///   it became the main device at — a word "I replaced you" from a device
///   that knew it only before then is an old one ([replacesMe]);
/// - `oldcur`: the position the promoted device had in the old main
///   device's log (kept for the record);
/// - `nokey` (promoted main device): the device whose card pool waits for
///   its key (import or write-off);
/// - `handover` (a demoted old main device): its card key, pool and
///   main-device state still go to the new main device;
/// - `repl:<new>` (main device): the device it replaced — the new phone
///   numbers its papers with that device's prefix;
/// - `hubepoch` (counter): the epoch of the main device it follows as it
///   was TOLD (a demote, a follow over the code, a "the main device moved")
///   — until its first reconcile with that device its own epoch says less.
///   A promote goes above it ([mainEpochKey]).
abstract final class HubChange {
  static const String movingKey = 'moving';
  static const String formerHubKey = 'oldhub';
  static const String hubFromKey = 'hubfrom';

  /// The epoch of the main device this counter follows, as it was told
  /// (seeds 5098, 1050 of `SOUQI_14D=all`): a counter that was told of a
  /// new main device and is promoted before it ever reconciled with it
  /// must not take the epoch that device has (its epoch is told, and its
  /// "I replaced you" counts — [replacesMe] — only from that epoch up).
  static const String mainEpochKey = 'hubepoch';
  static const String oldCursorKey = 'oldcur';
  static const String lockedPoolKey = 'nokey';
  static const String handOverKey = 'handover';
  static const String replacedPrefix = 'repl:';

  static String replacedKey(int deviceNo) => '$replacedPrefix$deviceNo';

  /// THE MAIN DEVICE'S OWN STATE that goes with the main device on a move
  /// (and to the new main device when the old one comes back): the review
  /// list (`rev:` — by audit line), cards released from removed devices
  /// (`rel:`), devices given no cards (`hold:`), product aliases
  /// (`alias:`), customer merges (`merged:`, `merge:`, `mergeb:`), renewal chains
  /// (`renew:`), deleted products (`pgone:`), removed and retired devices
  /// (`gone:`, `retired:`), what each device last said (`dev:` — the
  /// hand-in's audit line by uuid), replaced devices (`repl:`).
  ///
  /// NOT handed over — they describe the old main device's own log or
  /// epoch, and every device reconciles with the new one: `recon:`,
  /// `held:`, `wait:`, `claim:` and `sure:` (every device drops its claims
  /// at an epoch reconcile), `guard:`, `skew:`.
  static const List<String> handedOverPrefixes = [
    ReviewList.prefix,
    CodeLeases.releasedPrefix,
    CodeLeases.holdPrefix,
    SyncStore.aliasPrefix,
    'merged:',
    'merge:',
    // What a promoted main moved for a merge it knew only from the audit
    // log, until the old main's `merge:` record arrives: a move before
    // that must take it along, or the undo would miss it.
    'mergeb:',
    // The same for suppliers (app 2.0.5).
    SupplierMergeRepository.mergedPrefix,
    SupplierMergeRepository.recordPrefix,
    SupplierMergeRepository.rebuiltPrefix,
    'renew:',
    'pgone:',
    HandInDesk.gonePrefix,
    HandInDesk.retiredPrefix,
    SyncStore.devicePrefix,
    replacedPrefix,
    // A replaced old main device that has not handed in yet (app 1.4.4):
    // the device the main device moves to waits for it, and tells it.
    HandInDesk.formerMainPrefix,
    // An invoice a hand-in deleted that was not here yet (app 1.4.4).
    HandIn.deleteKeptPrefix,
  ];

  /// What only a main device keeps, dropped when it becomes a counter
  /// (after it was handed over).
  static const List<String> mainOnlyPrefixes = [
    ...handedOverPrefixes,
    HandInDesk.heldPrefix,
    SyncStore.waitPrefix,
    'claim:',
    'sure:',
    'guard:',
    'skew:',
    'recon:',
    ReplacedDevice.pendingPrefix,
    replacedSureKey,
  ];

  /// `replsure` (a main device that was replaced, app 1.4.4): the device
  /// that SAID, in so many words, that it is the main device now
  /// ([noteReplacedBy]) — not merely a counter that knows a newer epoch.
  /// Only then does this device hand in to it by itself ([retireReplaced]).
  static const String replacedSureKey = 'replsure';

  // ---- Reading -------------------------------------------------------------

  static Future<int?> moving(DatabaseExecutor db) async {
    final value = await SyncStore(db).read(movingKey);
    return value is int ? value : null;
  }

  static Future<HubChangeState> state(DatabaseExecutor db) async {
    final store = SyncStore(db);
    final pool = await store.read(lockedPoolKey);
    final replaced = await Reconcile.replaced(db);
    return HubChangeState(
      movingTo: await moving(db),
      replacedBy: replaced?.byDevice,
      replacedSure: replaced != null &&
          await store.read(replacedSureKey) == replaced.byDevice,
      lockedPool: pool is int ? pool : null,
      lockedCodes: pool is int ? await poolSize(db, pool) : 0,
      handOverDue: await store.read(handOverKey) != null,
      keyImportOpen: await store.read(CodeKeyImport.markerKey) != null,
    );
  }

  /// Unsold card codes reserved to device [deviceNo].
  static Future<int> poolSize(DatabaseExecutor db, int deviceNo) async =>
      ((await db.rawQuery(
        'SELECT COUNT(*) AS n FROM voucher_codes '
        "WHERE status = 'AVAILABLE' AND reserved_device_id = ?",
        ['$deviceNo'],
      ))
              .first['n'] as int?) ??
      0;

  /// `nokeyseen` (a main device made so by a promote or a move): the line
  /// of its log up to which [lockUnreadable] has looked at the card codes.
  static const String unreadableSeenKey = 'nokeyseen';

  /// MAIN DEVICE MADE SO BY A PROMOTE OR A MOVE: every unsold card code it
  /// owns and CANNOT READ goes into the locked pool ([lockedPoolKey]) —
  /// wherever it came from: a code a counter gives back (recall, removal,
  /// leaving) holds the old main device's ciphertext when that device's key
  /// never came here (it did not come back, and its pool was empty at the
  /// promote). Nothing sells or hands out a code of the locked pool; the
  /// owner sees how many wait, imports the old key (they sell again) or
  /// writes them off. Moving the codes is this device's own act on codes it
  /// owns (the lease rule: the owner moves them away). Looks only at codes
  /// changed since it last looked ([unreadableSeenKey]) — the whole stock
  /// once, and again when the log no longer reaches back. Returns how many
  /// it locked.
  static Future<int> lockUnreadable(Database db, CodeCipher cipher) async {
    final store = SyncStore(db);
    if (await store.read(hubFromKey) == null) return 0;
    if (await store.read(CodeKeyImport.markerKey) != null) return 0;
    final identity = await SyncRepository(db).identity();
    if (identity == null || identity.role != DeviceRole.hub) return 0;
    final sync = SyncRepository(db);
    final head = await sync.head();
    final seen = await store.read(unreadableSeenKey);
    if (seen == head) return 0;
    final whole = seen is! int || seen < await sync.floor();
    final own = '${identity.deviceNo}';
    final rows = await db.rawQuery(
      'SELECT c.id, c.code_cipher FROM voucher_codes c '
      "WHERE c.status = 'AVAILABLE' AND c.reserved_device_id = ? "
      'AND NOT ${CodeLeases.hasCipherSql}'
      '${whole ? '' : ' AND c.uuid IN (SELECT l.row_uuid FROM change_log l '
          'WHERE l.tbl = ? AND l.seq > ?)'}',
      [own, if (!whole) ...[SyncSchema.tableNo['voucher_codes'], seen]],
    );
    final unreadable = <int>[];
    for (final row in rows) {
      final blob = row['code_cipher'];
      try {
        if (blob is! Uint8List) throw const CodeUnreadableException();
        await cipher.decrypt(blob);
      } on CodeUnreadableException {
        unreadable.add(row['id']! as int);
      }
    }
    return db.transaction((txn) async {
      final store = SyncStore(txn);
      var moved = 0;
      final pool = unreadable.isEmpty ? null : await _lockPoolNo(txn, own);
      if (pool != null) {
        // (In pieces: an old SQLite takes 999 values in one statement.)
        for (var from = 0; from < unreadable.length; from += 500) {
          final piece = unreadable.skip(from).take(500).toList();
          moved += await txn.rawUpdate(
            'UPDATE voucher_codes SET reserved_device_id = ? '
            'WHERE id IN (${List.filled(piece.length, '?').join(', ')}) '
            "AND status = 'AVAILABLE' AND reserved_device_id = ?",
            ['$pool', ...piece, own],
          );
        }
        if (moved > 0) await store.write(lockedPoolKey, pool);
      }
      await store.write(unreadableSeenKey, head);
      return moved;
    });
  }

  /// The number the locked pool goes by: the one locked already, else the
  /// main device this one replaced (whose key the codes wait for).
  static Future<int?> _lockPoolNo(DatabaseExecutor db, String own) async {
    final store = SyncStore(db);
    final locked = await store.read(lockedPoolKey);
    if (locked is int) return locked;
    final former = await store.readString(formerHubKey);
    if (former != null) {
      final no = (jsonDecode(former) as Map)['no'];
      if (no is int) return no;
    }
    final promoted = await db.query(
      'audit_log',
      columns: ['details'],
      where: 'action = ?',
      whereArgs: [AuditAction.hubPromote.db],
      orderBy: 'id DESC',
      limit: 1,
    );
    if (promoted.isEmpty) return null;
    final details = promoted.first['details'];
    if (details is! String) return null;
    final from = (jsonDecode(details) as Map)['from'];
    return from is int && '$from' != own ? from : null;
  }

  static Future<String> deviceName(DatabaseExecutor db, int deviceNo) async {
    final rows = await db.query(
      'devices',
      columns: ['name'],
      where: 'device_no = ?',
      whereArgs: [deviceNo],
      limit: 1,
    );
    final name = rows.isEmpty ? null : rows.first['name'] as String?;
    return name == null || name.isEmpty ? '$deviceNo' : name;
  }

  /// COUNTER: what the owner is told before this device is made the main
  /// device. Null when it cannot be (not a counter, or removed).
  static Future<PromoteInfo?> promoteInfo(Database db) async {
    final identity = await SyncRepository(db).identity();
    if (identity == null || identity.role != DeviceRole.client) return null;
    final store = SyncStore(db);
    if (await store.read(RemovedDevice.key) != null) return null;
    final hub = await db.query(
      'devices',
      columns: ['device_no', 'name'],
      where: 'is_hub = 1',
      limit: 1,
    );
    final at = await store.readInt(SyncStore.lastSyncAt);
    return PromoteInfo(
      hubNo: hub.isEmpty ? 0 : hub.first['device_no']! as int,
      hubName: hub.isEmpty ? '' : (hub.first['name'] as String?) ?? '',
      copyAt: at == 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
      unsent: (await SyncRepository(db).pendingUploads()).shown,
    );
  }

  // ---- PROMOTE -------------------------------------------------------------

  /// THIS COUNTER BECOMES THE MAIN DEVICE — the old main device is gone
  /// (owner's PIN on this device; the screen showed how old this copy is).
  ///
  /// One transaction: role and keys of a main device; the `devices` rows say
  /// so (ordinary changes — every device learns it); a peer for every
  /// device of the shop, the old main device included (it may come back as
  /// a counter); the EPOCH goes up with `changesAfter: 0` (every line still
  /// in this device's log — its unsent work — is a line of the shop's log
  /// the others have not seen); device numbers it gives start at the next
  /// multiple of 1,000 above every number it knows (the old main device may
  /// have added devices this one never heard of); what it was correcting is
  /// let go of. Card codes: what it was handed is its own (it sells it with
  /// the secrets it holds); the old main device's pool stays locked
  /// ([lockedPoolKey]) until the owner imports the old card key or writes
  /// the cards off. Audit `HUB_PROMOTE`.
  static Future<PromoteResult> promote(
    Database db, {
    required String approvedBy,
    DateTime? now,
  }) =>
      db.transaction(
        (txn) => _promoteIn(txn, approvedBy: approvedBy, now: now),
      );

  static Future<PromoteResult> _promoteIn(
    Transaction txn, {
    required String approvedBy,
    DateTime? now,
    Map<String, Object?>? handOver,
  }) async {
    final identity = (await SyncRepository(txn).identity())!;
    if (identity.role != DeviceRole.client) {
      throw WrongDeviceRoleException(identity.role);
    }
    final store = SyncStore(txn);
    if (await store.read(RemovedDevice.key) != null) {
      throw const WrongDeviceRoleException(DeviceRole.client);
    }
    if (await FieldPhone.holdsLess(txn)) throw const FieldPhoneException();
    final own = identity.deviceNo;
    final hubRows = await txn.query(
      'devices',
      columns: ['device_no', 'name', 'public_key'],
      where: 'is_hub = 1',
      limit: 1,
    );
    final oldNo = hubRows.isEmpty ? null : hubRows.first['device_no'] as int?;
    final oldName = hubRows.isEmpty ? '' : (hubRows.first['name'] as String?) ?? '';
    final oldKey = hubRows.isEmpty ? null : hubRows.first['public_key'];
    final copyAt = await store.readInt(SyncStore.lastSyncAt);
    final cursor = await store.readInt(SyncStore.cursor);
    final address = await store.readString(SyncStore.hubAddress);
    final at = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    // The main device's epoch as this device was told it — more than its
    // own when it never reconciled with that device ([mainEpochKey]).
    final toldEpoch = await store.readInt(mainEpochKey);
    final knew = toldEpoch > identity.epoch ? toldEpoch : identity.epoch;
    await store.write(mainEpochKey, null);

    // A counter's keys go.
    for (final key in const [
      SyncStore.cursor,
      SyncStore.hubKey,
      SyncStore.hubAddress,
      SyncStore.hubName,
      SyncStore.pushed,
      SyncStore.problem,
      SyncStore.hubLiveAt,
      SyncStore.rulesVersion,
      SyncStore.lastPushAt,
    ]) {
      await store.write(key, null);
    }
    // WHAT IT HAD RECEIVED AND COULD NOT WRITE YET (app 2.0.0, chaos 22061:
    // the lines of a sale whose own row was still to come when the connection
    // was cut): the old main device believes this device has them. They wait
    // on, for its hand-in, and get in with what they wait for.
    final unplaced = await store.pending();
    await store.deletePrefix(SyncStore.pendingPrefix);
    // What it was correcting is let go of (`claim:` on a counter is a claim
    // it holds; on a main device the holder of one).
    await store.deletePrefix('claim:');
    await store.write(oldCursorKey, cursor);
    if (oldNo != null && oldKey is Uint8List) {
      await store.write(
        formerHubKey,
        jsonEncode({
          'no': oldNo,
          'key': base64Encode(oldKey),
          'address': ?address,
          'name': oldName,
          // The epoch it was the main device at, as this device knew it.
          'epoch': knew,
        }),
      );
    }

    // The role first: a main device writes every table.
    await txn.update(
      'local_state',
      {
        'role': DeviceRole.hub.db,
        'ro_mask': 0,
        'clock_offset_ms': 0,
      },
      where: 'id = 1',
    );
    // This device is the main device, and no other one is — every row that
    // says otherwise changes (stamped: every device learns it).
    await txn.rawUpdate(
      'UPDATE devices SET is_hub = CASE WHEN device_no = ? THEN 1 ELSE 0 END',
      [own],
    );
    await ArchiveMirror.takeOver(txn);
    // Customer merges, rebuilt from the audit log (app 1.4.3).
    await CustomerMergeRepository.rebuild(txn);
    // Supplier merges likewise (app 2.0.5).
    await SupplierMergeRepository.rebuild(txn);
    // THE OLD MAIN DEVICE IS NO DEVICE OF THE SHOP ANY MORE (app 1.4.4):
    // when it comes back it hands in, once, what it has that this one
    // lacks, and is retired — like a removed device ([HandInDesk.replaced],
    // below). No seat, no peer, no reconcile waited for. (A MOVE is not
    // this: the old main device becomes a counter by itself.)
    final replacing =
        handOver == null && oldNo != null && oldNo != own ? oldNo : null;
    if (replacing != null) {
      await txn.rawUpdate(
        'UPDATE devices SET revoked_at = ? '
        'WHERE device_no = ? AND revoked_at IS NULL',
        [at, replacing],
      );
    }

    if (replacing != null) {
      for (final (n, json) in unplaced.indexed) {
        if (json['d'] == 1) continue;
        await txn.insert('sync_state', {
          'key': '${SyncStore.waitKeyPrefix(replacing)}'
              '${n.toString().padLeft(9, '0')}:${json['t']}:${json['u']}',
          'value': jsonEncode(json),
        });
      }
    }

    // A peer for every device of the shop: without one no device can open
    // a session with this one.
    await txn.delete('sync_peers');
    final floor = await SyncRepository(txn).floor();
    final peerKeys = <int, Uint8List>{};
    final told = handOver?['peers'];
    if (told is Map) {
      for (final MapEntry(:key, :value) in told.entries) {
        final no = int.tryParse('$key');
        if (no != null && value is String) peerKeys[no] = base64Decode(value);
      }
    }
    for (final row in await txn.query(
      'devices',
      columns: ['device_no', 'public_key', 'app_version', 'schema_version'],
      where: 'revoked_at IS NULL AND device_no != ?',
      whereArgs: [own],
    )) {
      final no = row['device_no']! as int;
      final key = peerKeys[no] ?? row['public_key'];
      if (key is! Uint8List || key.length != 32) continue;
      await txn.insert('sync_peers', {
        'device_no': no,
        'public_key': key,
        'pulled_seq': floor,
        'app_version': row['app_version'],
        'schema_version': row['schema_version'],
      });
    }

    // Above every epoch it knows of: never the one of the main device it
    // replaces (that one could not tell who is newer).
    final epoch =
        await Reconcile.raiseEpoch(txn, above: knew, changesAfter: 0);
    await store.write(hubFromKey, epoch);
    if (replacing != null) {
      await HandInDesk.replaced(
        txn,
        replacing,
        by: own,
        position: cursor,
        // The epoch of the log [cursor] is a position in: this device's
        // own, before it went up.
        logEpoch: identity.epoch,
        knew: knew,
        address: address,
      );
    }

    // The numbers it gives to new devices.
    final top = ((await txn.rawQuery('SELECT MAX(device_no) AS n FROM devices'))
            .first['n'] as int?) ??
        own;
    var next = (top ~/ 1000 + 1) * 1000;
    final given = handOver?['next_device'];
    if (handOver != null) {
      // A MOVE: the old main device's own count is the truth.
      next = given is int && given > top ? given : top + 1;
    }
    final updated = await txn.rawUpdate(
      'UPDATE counters SET value = ? WHERE name = ? AND value < ?',
      [next, DeviceRepository.nextDeviceCounter, next],
    );
    if (updated == 0 &&
        (await txn.query(
          'counters',
          where: 'name = ?',
          whereArgs: [DeviceRepository.nextDeviceCounter],
        ))
            .isEmpty) {
      await txn.insert(
        'counters',
        {'name': DeviceRepository.nextDeviceCounter, 'value': next},
      );
    }

    var locked = 0;
    if (handOver != null) {
      await _takeDeletes(txn, handOver['gone'], own);
      await _applyState(txn, handOver);
    } else if (oldNo != null) {
      locked = await poolSize(txn, oldNo);
      if (locked > 0) await store.write(lockedPoolKey, oldNo);
    }
    // From here on this device's word about the counts of the stock counts.
    await StockKeeper.settleAll(txn);
    await AuditRepository(txn).log(
      handOver == null ? AuditAction.hubPromote : AuditAction.hubMove,
      entityType: 'device',
      details: {
        'from': oldNo,
        'device_name': oldName,
        'epoch': epoch,
        if (handOver == null && copyAt > 0) 'copy_at': copyAt,
        if (locked > 0) 'codes': locked,
        if (handOver != null) 'took_over': 1,
        // The old main device hands in when it comes back (app 1.4.4).
        if (replacing != null) 'handin': 1,
        'approved_by': approvedBy,
        'at': at,
      },
    );
    return PromoteResult(
      epoch: epoch,
      fromDevice: oldNo ?? 0,
      lockedCodes: locked,
    );
  }

  // ---- FOLLOW (a counter, by the new main device's code) --------------------

  /// THIS COUNTER FOLLOWS THE MAIN DEVICE WHOSE CODE WAS SCANNED — a device
  /// of the same shop it knows (it was made the main device while this one
  /// was away). Nothing of this device's data changes, its number stays: no
  /// backup, no copy. The code's key fingerprint says which device it is;
  /// from now on this device opens its sessions with that device's key, at
  /// the code's address. Its next greeting reconciles (the epoch).
  ///
  /// NOT THE APP'S WAY: by this phone's list alone it cannot tell whether
  /// the new main device knows THIS one (if not, every greeting is refused
  /// `unknownDevice`). The app always follows over the code's link
  /// ([followOver], `ClientRuntime.followByCode`). Kept for the tests, as
  /// the short way for a counter both sides know.
  ///
  /// Returns the device number it follows now. Throws [FollowException].
  static Future<int> follow(Database db, PairingOffer offer) =>
      db.transaction((txn) async {
        final identity = (await SyncRepository(txn).identity())!;
        if (identity.role != DeviceRole.client) {
          throw WrongDeviceRoleException(identity.role);
        }
        final fingerprint = offer.hubKeyFingerprint;
        final shopPrefix = offer.shopIdPrefix;
        if (fingerprint == null || shopPrefix == null) {
          throw const FollowException(FollowProblem.typed);
        }
        final shop = identity.shopId;
        if (shop == null || !_same(shop.sublist(0, shopPrefix.length), shopPrefix)) {
          throw const FollowException(FollowProblem.otherShop);
        }
        for (final row in await txn.query(
          'devices',
          columns: ['device_no', 'name', 'public_key'],
          where: 'public_key IS NOT NULL',
        )) {
          final key = row['public_key'];
          if (key is! Uint8List || key.length != 32) continue;
          if (!_same(syncKeyFingerprint(key), fingerprint)) continue;
          final no = row['device_no']! as int;
          if (no == identity.deviceNo) {
            throw const FollowException(FollowProblem.itself);
          }
          await _pin(
            txn,
            no: no,
            key: key,
            name: (row['name'] as String?) ?? '',
            address: '${offer.addresses.first}:${offer.port}',
          );
          await AuditRepository(txn).log(
            AuditAction.hubMove,
            entityType: 'device',
            details: {
              'to': no,
              'device_name': row['name'],
              'follow': 1,
            },
          );
          return no;
        }
        throw const FollowException(FollowProblem.unknownDevice);
      });

  /// COUNTER: FOLLOWS THE NEW MAIN DEVICE OVER ITS ONE-TIME CODE (app
  /// 1.4.3) — what works whether or not the two have heard of each other:
  /// the new main device may have been made the main device before this
  /// device's last sync (this device does not know it), or this device may
  /// have been added after the new main device's last sync (it does not
  /// know this device). Over the code's pairing link ([ask]: the request,
  /// the main device's answer) this device says who it is in the shop —
  /// its number, its row, its key, name and prefix ([FollowClaim]); the
  /// owner says yes there by name; the answer carries the main device's
  /// key, which must be the one the code shows. Then the key and the code's
  /// address are pinned here, as [follow] does. Nothing else changes: data,
  /// number, unsent work stay; the next greeting reconciles.
  ///
  /// Returns the main device's name. Throws [FollowException] (and what
  /// the link throws: `SyncRefusedException`, `SyncLinkClosed`).
  static Future<String> followOver(
    Database db,
    PairingOffer offer, {
    required Uint8List publicKey,
    required String appVersion,
    required Future<PairGrant> Function(PairRequest request) ask,
    String model = '',
  }) async {
    final identity = (await SyncRepository(db).identity())!;
    if (identity.role != DeviceRole.client) {
      throw WrongDeviceRoleException(identity.role);
    }
    final fingerprint = offer.hubKeyFingerprint;
    final shopPrefix = offer.shopIdPrefix;
    if (fingerprint == null || shopPrefix == null) {
      throw const FollowException(FollowProblem.typed);
    }
    final shop = identity.shopId;
    if (shop == null ||
        !_same(shop.sublist(0, shopPrefix.length), shopPrefix)) {
      throw const FollowException(FollowProblem.otherShop);
    }
    if (_same(syncKeyFingerprint(publicKey), fingerprint)) {
      throw const FollowException(FollowProblem.itself);
    }
    final own = await db.query(
      'devices',
      columns: ['uuid'],
      where: 'device_no = ?',
      whereArgs: [identity.deviceNo],
      limit: 1,
    );
    final rowUuid = own.isEmpty ? null : own.first['uuid'];
    if (rowUuid is! Uint8List) {
      throw const FollowException(FollowProblem.unknownDevice);
    }
    final grant = await ask(
      PairRequest(
        installId: identity.deviceId,
        name: identity.deviceName,
        publicKey: publicKey,
        appVersion: appVersion,
        schemaVersion: AppDatabase.schemaVersion,
        model: model,
        follow: FollowClaim(
          deviceNo: identity.deviceNo,
          rowUuid: rowUuid,
          prefix: identity.numberPrefix,
          shopId: shop,
        ),
      ),
    );
    if (!_same(grant.shopId, shop) ||
        grant.deviceNo != identity.deviceNo ||
        grant.hubKey.length != 32 ||
        !_same(syncKeyFingerprint(grant.hubKey), fingerprint)) {
      throw const FollowException(FollowProblem.otherShop);
    }
    await db.transaction((txn) async {
      final rows = await txn.query(
        'devices',
        columns: ['device_no'],
        where: 'public_key = ?',
        whereArgs: [grant.hubKey],
        limit: 1,
      );
      final no = rows.isEmpty
          ? await _heardOf(txn, grant)
          : rows.first['device_no']! as int;
      await _pin(
        txn,
        no: no ?? -1,
        key: grant.hubKey,
        name: grant.hubName,
        address: '${offer.addresses.first}:${offer.port}',
        epoch: grant.epoch,
      );
      await AuditRepository(txn).log(
        AuditAction.hubMove,
        entityType: 'device',
        details: {
          'to': ?no,
          'device_name': grant.hubName,
          'follow': 1,
          'over_code': 1,
        },
      );
    });
    return grant.hubName;
  }

  /// A MAIN DEVICE THIS COUNTER NEVER HEARD OF (it joined after this one's
  /// last sync) is put on its list as it stands on its own ([PairGrant.hub]),
  /// before anything else of the shop arrives: made the main device in turn
  /// before that, this counter would not know which device it replaced, and
  /// never tell it (chaos 32194). Its number; null = the answer says nothing
  /// this list can hold (the list comes with the reconcile, as always).
  static Future<int?> _heardOf(Transaction txn, PairGrant grant) async {
    final json = grant.hub;
    if (json == null) return null;
    final row = WireRow.fromJson(json);
    final no = row.values['device_no'];
    if (row.table != 'devices' || no is! int) return null;
    final key = row.values['public_key'];
    if (key is! Uint8List || !_same(key, grant.hubKey)) return null;
    final known = await txn.rawQuery(
      'SELECT 1 FROM devices WHERE uuid = ? OR device_no = ? '
      'OR install_id = ? LIMIT 1',
      [row.uuid, no, row.values['install_id']],
    );
    if (known.isNotEmpty) return null;
    final columns = {
      for (final column in await txn.rawQuery('PRAGMA table_info(devices)'))
        column['name']! as String,
    };
    // (With the triggers standing still, as [followsInList]: a counter writes
    // no list of its own.)
    await txn.update('local_state', {'paused': 1}, where: 'id = 1');
    await txn.insert('devices', {
      for (final MapEntry(key: column, :value) in row.values.entries)
        if (columns.contains(column)) column: value,
      'uuid': row.uuid,
      'is_hub': 0,
    });
    await txn.update('local_state', {'paused': 0}, where: 'id = 1');
    return no;
  }

  /// COUNTER: the main device said over this device's own session that it
  /// moved to another device ([details] of its refusal: `to`, `address`).
  /// This device follows that device from now on — it knows its key from
  /// the shop's list. False when [details] say nothing of the kind, or name
  /// a device this one does not know.
  static Future<bool> followTold(
    Database db,
    Map<String, Object?> details,
  ) async {
    final to = details['to'];
    if (to is! int) return false;
    return db.transaction((txn) async {
      final identity = await SyncRepository(txn).identity();
      if (identity == null ||
          identity.role != DeviceRole.client ||
          to == identity.deviceNo) {
        return false;
      }
      final rows = await txn.query(
        'devices',
        columns: ['name', 'public_key'],
        where: 'device_no = ? AND revoked_at IS NULL',
        whereArgs: [to],
        limit: 1,
      );
      final key = rows.isEmpty ? null : rows.first['public_key'];
      if (key is! Uint8List || key.length != 32) return false;
      final address = details['address'];
      await _pin(
        txn,
        no: to,
        key: key,
        name: (rows.first['name'] as String?) ?? '',
        address: address is String && address.isNotEmpty ? address : null,
        epoch: details['epoch'],
      );
      await AuditRepository(txn).log(
        AuditAction.hubMove,
        entityType: 'device',
        details: {
          'to': to,
          'device_name': rows.first['name'],
          'follow': 1,
          'told': 1,
        },
      );
      return true;
    });
  }

  static Future<void> _pin(
    Transaction txn, {
    required int no,
    required Uint8List key,
    required String name,
    String? address,
    Object? epoch,
  }) async {
    final store = SyncStore(txn);
    // ANOTHER MAIN DEVICE MAY HAVE THE EPOCH THIS ONE IS AT (chaos 21021):
    // it was promoted without having heard that the old one had gone up
    // too. Its log is another log all the same, so this device goes below
    // it — as a demoted main device does ([demote]) — and reconciles.
    final before = await store.readBytes(SyncStore.hubKey);
    final own = (await SyncRepository(txn).identity())!.epoch;
    if (epoch is int &&
        epoch <= own &&
        !(before != null && _same(before, key))) {
      await txn.update(
        'local_state',
        {'epoch': epoch > 0 ? epoch - 1 : 0},
        where: 'id = 1',
      );
    }
    await store.write(SyncStore.hubKey, key);
    await store.write(SyncStore.hubName, name);
    if (address != null) await store.write(SyncStore.hubAddress, address);
    await store.write(SyncStore.problem, null);
    if (epoch is int && epoch > await store.readInt(mainEpochKey)) {
      await store.write(mainEpochKey, epoch);
    }
    await followsInList(txn, no);
  }

  /// A COUNTER'S LIST SAYS WHICH DEVICE IT FOLLOWS (seed 1050 of
  /// `SOUQI_14D=all`): [hubNo] is the main device, no other one (none, for
  /// -1: a main device the list does not hold yet) — written with the
  /// triggers standing still, as a counter writes no list of its own. The
  /// main device's list says the same (its promote changed every row that
  /// said otherwise, stamped), and its rows come down at the reconcile.
  /// Left as it was, the list of a counter that followed a device and then
  /// another one could keep a row the second never changed — the same
  /// stamps, another `is_hub`, which no reconcile sees: a promote of that
  /// counter would name the wrong device as the one it replaced.
  static Future<void> followsInList(Transaction txn, int hubNo) async {
    await txn.update('local_state', {'paused': 1}, where: 'id = 1');
    await txn.rawUpdate(
      'UPDATE devices SET is_hub = CASE WHEN device_no = ? THEN 1 ELSE 0 END '
      'WHERE is_hub IS NOT (CASE WHEN device_no = ? THEN 1 ELSE 0 END)',
      [hubNo, hubNo],
    );
    await txn.update('local_state', {'paused': 0}, where: 'id = 1');
  }

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  // ---- DEMOTE (the old main device becomes a counter) ---------------------

  /// THIS MAIN DEVICE BECOMES A COUNTER OF [newHubNo] — it was told that
  /// device is the main device now (one tap of the owner's), or it moved
  /// there itself. One transaction: role and keys of a counter (the new
  /// main device's key from the shop's list, its [address] when known),
  /// the epoch STRICTLY LOWER than the new main device's (left as it is when
  /// it is; set just below it when this device's epoch went up on its own —
  /// a restore while it was away: the next greeting must reconcile, and the
  /// reconcile carries every row this device holds that the new main device
  /// lacks), its `change_log` EMPTIED (as the main device it held every
  /// device's lines; they must not go up as this counter's work), its
  /// numbers bounded by its block again.
  ///
  /// [handOver]: its card key, pool and main-device state go to the new
  /// main device after the reconcile (a device that comes back; a MOVE
  /// handed them over already). Audit `HUB_MOVE` (`demoted`).
  static Future<void> demote(
    Database db, {
    required int newHubNo,
    String? address,
    bool handOver = true,
    String approvedBy = '',
  }) =>
      db.transaction((txn) async {
        final identity = (await SyncRepository(txn).identity())!;
        if (identity.role != DeviceRole.hub) {
          throw WrongDeviceRoleException(identity.role);
        }
        final rows = await txn.query(
          'devices',
          columns: ['name', 'public_key'],
          where: 'device_no = ?',
          whereArgs: [newHubNo],
          limit: 1,
        );
        final key = rows.isEmpty ? null : rows.first['public_key'];
        if (key is! Uint8List || key.length != 32) {
          throw const MoveNotPossibleException('unknown');
        }
        final name = (rows.first['name'] as String?) ?? '';
        final store = SyncStore(txn);
        // The new main device's epoch, as it said it: this device goes
        // below it, whatever its own did while it was apart.
        final replaced = await Reconcile.replaced(txn);
        final theirs = replaced?.byDevice == newHubNo ? replaced?.epoch : null;
        await txn.update(
          'local_state',
          {
            'role': DeviceRole.client.db,
            'ro_mask': SyncSchema.clientReadOnlyMask,
            'clock_offset_ms': 0,
            'paused': 1,
            if (theirs != null && theirs <= identity.epoch)
              'epoch': theirs > 0 ? theirs - 1 : 0,
          },
          where: 'id = 1',
        );
        // What the new main device's list says already (it comes down with
        // the reconcile) — written here with the triggers standing still.
        await txn.rawUpdate(
          'UPDATE devices SET is_hub = CASE WHEN device_no = ? THEN 1 '
          'ELSE 0 END',
          [newHubNo],
        );
        await txn.delete('change_log');
        await txn.delete('sync_peers');
        await txn.update('local_state', {'paused': 0}, where: 'id = 1');
        await store.write(movingKey, null);
        await store.write(formerHubKey, null);
        await store.write(hubFromKey, null);
        await store.write(unreadableSeenKey, null);
        await store.write(lockedPoolKey, null);
        await store.write(newHubAddressKey, null);
        // The new main device's epoch, until this device has reconciled
        // with it ([mainEpochKey]).
        await store.write(mainEpochKey, theirs);
        if (handOver) {
          await store.write(handOverKey, 1);
          // The main-device state waits for the hand-over; the rest goes.
          for (final prefix in mainOnlyPrefixes) {
            if (!handedOverPrefixes.contains(prefix)) {
              await store.deletePrefix(prefix);
            }
          }
        } else {
          for (final prefix in mainOnlyPrefixes) {
            await store.deletePrefix(prefix);
          }
        }
        await store.write(SyncStore.hubKey, key);
        await store.write(SyncStore.hubName, name);
        if (address != null) await store.write(SyncStore.hubAddress, address);
        await store.write(SyncStore.cursor, 0);
        await store.write(SyncStore.pushed, 0);
        await store.write(SyncStore.problem, null);
        await store.write(SyncStore.rulesVersion, SyncRepository.clientRules);
        final base = identity.deviceNo * SyncSchema.numberSpan;
        await txn.rawUpdate(
          'UPDATE counters SET block_end = ? WHERE name IN ('
          '${[
            for (final (name, _, _) in CounterRepository.documents) "'$name'",
          ].join(', ')})',
          [base + SyncSchema.numberSpan - 1],
        );
        await AuditRepository(txn).log(
          AuditAction.hubMove,
          entityType: 'device',
          details: {
            'to': newHubNo,
            'device_name': name,
            'demoted': 1,
            if (approvedBy.isNotEmpty) 'approved_by': approvedBy,
          },
        );
      });

  // ---- MOVE ----------------------------------------------------------------

  /// MAIN DEVICE: THE OWNER MOVES THE MAIN DEVICE TO [target] (Owner PIN;
  /// the target is connected). From now on this device takes no work from
  /// other devices and sells no card ([checkCards]); the target is told at
  /// its next answer, takes everything, asks for the hand-over and makes
  /// itself the main device. Audit `HUB_MOVE` (`started`).
  static Future<void> startMove(
    Database db,
    int target, {
    required String approvedBy,
  }) =>
      db.transaction((txn) async {
        final identity = (await SyncRepository(txn).identity())!;
        if (identity.role != DeviceRole.hub) {
          throw const MoveNotPossibleException('not_hub');
        }
        if (target == identity.deviceNo) {
          throw const MoveNotPossibleException('self');
        }
        final rows = await txn.query(
          'devices',
          columns: ['name', 'revoked_at', 'field_copy'],
          where: 'device_no = ? AND is_hub = 0',
          whereArgs: [target],
          limit: 1,
        );
        if (rows.isEmpty) throw const MoveNotPossibleException('unknown');
        if (rows.first['revoked_at'] != null) {
          throw const MoveNotPossibleException('removed');
        }
        // (Also one that was a field phone a moment ago and has not got
        // everything yet.)
        if (rows.first['field_copy'] == 1 ||
            await FieldCopy.given(txn, target) != FieldCopy.wholeShop) {
          throw const MoveNotPossibleException('field');
        }
        if (await Reconcile.replaced(txn) != null) {
          throw const MoveNotPossibleException('busy');
        }
        await SyncStore(txn).write(movingKey, target);
        await AuditRepository(txn).log(
          AuditAction.hubMove,
          entityType: 'device',
          details: {
            'to': target,
            'device_name': rows.first['name'],
            'started': 1,
            'approved_by': approvedBy,
          },
        );
      });

  /// MAIN DEVICE: the move is off ([cancelled] by the owner, or the target
  /// turned up again still a counter). It takes work again.
  static Future<void> cancelMove(
    DatabaseExecutor db, {
    String approvedBy = '',
  }) async {
    final target = await moving(db);
    if (target == null) return;
    await SyncStore(db).write(movingKey, null);
    await AuditRepository(db).log(
      AuditAction.hubMove,
      entityType: 'device',
      details: {
        'to': target,
        'device_name': await deviceName(db, target),
        'cancelled': 1,
        if (approvedBy.isNotEmpty) 'approved_by': approvedBy,
      },
    );
  }

  /// No card is sold or handed out on this main device while it is being
  /// moved, or once it knows it was replaced (its pool goes to the new main
  /// device). Throws [CardsMovingException]. One key read otherwise.
  static Future<void> checkCards(DatabaseExecutor db) async {
    final rows = await db.rawQuery(
      'SELECT key, value FROM sync_state WHERE key IN (?, ?)',
      [movingKey, Reconcile.replacedByKey],
    );
    if (rows.isEmpty) return;
    final role = await db.query(
      'local_state',
      columns: ['role'],
      where: 'id = 1',
      limit: 1,
    );
    if (role.isEmpty || role.first['role'] != DeviceRole.hub.db) return;
    final to = rows.first['value'];
    throw CardsMovingException(
      to is int ? await deviceName(db, to) : '',
    );
  }

  /// MAIN DEVICE: what goes to the device that takes over — on a move to
  /// [forDevice] (the answer to its `handover` question), or from a demoted
  /// old main device to the new one (`givekey`). The card key (the whole
  /// Keystore entry), the device number of the pool, the main-device state
  /// ([handedOverPrefixes]; review lines and hand-in lines by their audit
  /// uuid), the peers' keys and the next device number.
  ///
  /// [deletes] (a move): what was deleted here and not every device has
  /// heard of yet ([_deletesToHandOver]).
  static Future<Map<String, Object?>> handOverPayload(
    Database db,
    CodeCipher cipher, {
    String approvedBy = '',
    bool deletes = false,
  }) async {
    final identity = (await SyncRepository(db).identity())!;
    final store = SyncStore(db);
    final key = await cipher.store.read(CodeCipher.keyName);
    final state = <String, Object?>{};
    final review = <String>[];
    for (final prefix in handedOverPrefixes) {
      for (final MapEntry(key: name, :value)
          in (await store.readPrefix(prefix)).entries) {
        if (prefix == ReviewList.prefix) {
          final id = int.tryParse(name.substring(prefix.length));
          final uuid = id == null ? null : await _auditUuid(db, id);
          if (uuid != null) review.add(uuid);
          continue;
        }
        if (name.endsWith(HandInDesk.sinceName) && value is int) {
          final uuid = await _auditUuid(db, value);
          if (uuid != null) state[name] = {'audit': uuid};
          continue;
        }
        state[name] = value is Uint8List ? {'b': base64Encode(value)} : value;
      }
    }
    final next = await db.query(
      'counters',
      columns: ['value'],
      where: 'name = ?',
      whereArgs: [DeviceRepository.nextDeviceCounter],
      limit: 1,
    );
    return {
      'ok': 1,
      'key': ?key,
      'pool': identity.deviceNo,
      'epoch': identity.epoch,
      'state': state,
      'review': review,
      'peers': {
        for (final row in await db.query(
          'devices',
          columns: ['device_no', 'public_key'],
          where: 'public_key IS NOT NULL',
        ))
          if (row['public_key'] case final Uint8List bytes)
            '${row['device_no']}': base64Encode(bytes),
      },
      if (next.isNotEmpty) 'next_device': next.first['value'],
      if (approvedBy.isNotEmpty) 'approved_by': approvedBy,
      if (deletes) 'gone': await _deletesToHandOver(db),
    };
  }

  /// At most this many deletes go with a move, the newest first (one is 20
  /// bytes; the answer must fit a message). Beyond it a deleted row comes
  /// back with a counter that still holds it, as after a promote.
  static const int maxDeletesHandedOver = 15000;

  /// THE DELETES SOMEBODY HAS NOT HEARD OF GO WITH A MOVE (chaos seed 3060
  /// of `SOUQI_14D=all`). The device that takes over carried the deletes
  /// out like every counter and kept no note of them; a counter that was
  /// away still holds the rows, and its epoch reconcile — which deletes
  /// nothing — brought them back for the whole shop: an invoice the owner
  /// had deleted was there again, its debt with it, and nobody was told.
  /// With the tombstones the new main device answers such a row as the old
  /// one would have: the delete stands and is said again (`_Receive
  /// ._upsert`). (A PROMOTE has nobody to ask: there the row comes back,
  /// the safe direction.)
  ///
  /// Table number → its rows, each uuid (16 bytes) and version (4). Not the
  /// tables whose rows are known by a key (prices by level…): another row
  /// may stand under that key. An older app does not read this and does
  /// what it did: no change of the protocol.
  static Future<Map<String, String>> _deletesToHandOver(
    DatabaseExecutor db,
  ) async {
    final tables = [
      for (final MapEntry(key: name, value: number) in SyncSchema.tableNo.entries)
        if (SyncSpec.keyOf(name) == null) number,
    ];
    final rows = await db.rawQuery(
      'SELECT tbl, row_uuid, row_version FROM deleted_rows '
      'WHERE tbl IN (${tables.join(', ')}) '
      'ORDER BY deleted_at DESC LIMIT $maxDeletesHandedOver',
    );
    final packed = <int, BytesBuilder>{};
    for (final row in rows) {
      final uuid = row['row_uuid'];
      if (uuid is! Uint8List || uuid.length != 16) continue;
      final version = ByteData(4)
        ..setUint32(0, (row['row_version'] as int?) ?? 1);
      (packed[row['tbl']! as int] ??= BytesBuilder(copy: false))
        ..add(uuid)
        ..add(version.buffer.asUint8List());
    }
    return {
      for (final MapEntry(key: table, value: bytes) in packed.entries)
        '$table': base64Encode(bytes.takeBytes()),
    };
  }

  /// The new main device after a move: [deletes] of the old one
  /// ([_deletesToHandOver]) stand here as its own — the tombstone, and a
  /// line in the log, which keeps it until every device has heard of it
  /// (`SyncRepository.compact`). Never for a row this device holds.
  static Future<void> _takeDeletes(
    DatabaseExecutor txn,
    Object? deletes,
    int own,
  ) async {
    if (deletes is! Map) return;
    for (final MapEntry(key: name, value: table) in SyncSchema.tableNo.entries) {
      final text = deletes['$table'];
      if (text is! String || SyncSpec.keyOf(name) != null) continue;
      final bytes = base64Decode(text);
      for (var i = 0; i + 20 <= bytes.length; i += 20) {
        final uuid = Uint8List.fromList(bytes.sublist(i, i + 16));
        final version = ByteData.sublistView(bytes, i + 16, i + 20).getUint32(0);
        // (`rawUpdate`: how many were written — the table has no rowid.)
        final taken = await txn.rawUpdate(
          'INSERT OR IGNORE INTO deleted_rows (tbl, row_uuid, row_version, '
          'deleted_at, device_no, deleted_by_user_id, natural_key) '
          'SELECT ?, ?, ?, ${SyncSchema.shopNowSql}, ?, NULL, NULL '
          'WHERE NOT EXISTS (SELECT 1 FROM "$name" WHERE uuid = ?)',
          [table, uuid, version, own, uuid],
        );
        if (taken == 0) continue;
        await txn.rawInsert(
          'INSERT INTO change_log (tbl, row_uuid, op, at, device_no) '
          'VALUES (?, ?, ?, ${SyncSchema.shopNowSql}, ?)',
          [table, uuid, SyncSchema.opDelete, own],
        );
      }
    }
  }

  static Future<String?> _auditUuid(DatabaseExecutor db, int id) async {
    final rows = await db.query(
      'audit_log',
      columns: ['uuid'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : SyncSchema.uuidText(rows.first['uuid']);
  }

  static Future<int?> _auditId(DatabaseExecutor db, Object? uuid) async {
    if (uuid is! String) return null;
    final bytes = SyncSchema.uuidFromText(uuid);
    if (bytes == null) return null;
    final rows = await db.query(
      'audit_log',
      columns: ['id'],
      where: 'uuid = ?',
      whereArgs: [bytes],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['id'] as int?;
  }

  /// Writes the main-device state of a [handOverPayload] — never over
  /// what this device has itself.
  static Future<void> _applyState(
    DatabaseExecutor txn,
    Map<String, Object?> payload, {
    int? formerMain,
  }) async {
    final store = SyncStore(txn);
    final state = payload['state'];
    // A REPLACED OLD MAIN DEVICE'S state (app 1.4.4) is of a time apart:
    // what it says of a device that is a device of the shop HERE (its
    // hand-in, its holds, what it last said), or of itself, is not taken.
    final active = formerMain == null
        ? const <int>{}
        : {
            formerMain,
            for (final row in await txn.rawQuery(
              'SELECT device_no FROM devices WHERE revoked_at IS NULL',
            ))
              row['device_no']! as int,
          };
    if (state is Map) {
      for (final MapEntry(key: name, :value) in state.entries) {
        final key = '$name';
        if (!handedOverPrefixes.any(key.startsWith)) continue;
        if (formerMain != null && active.contains(_deviceOfKey(key))) {
          continue;
        }
        if (await store.read(key) != null) continue;
        Object? stored = value;
        if (value is Map && value['b'] is String) {
          stored = base64Decode(value['b']! as String);
        } else if (value is Map && value.containsKey('audit')) {
          stored = await _auditId(txn, value['audit']);
        } else if (value is! int && value is! String) {
          stored = null;
        }
        if (stored != null) await store.write(key, stored);
      }
    }
    final review = payload['review'];
    if (review is List) {
      for (final uuid in review) {
        final id = await _auditId(txn, uuid);
        if (id == null) continue;
        final key = '${ReviewList.prefix}${id.toString().padLeft(12, '0')}';
        if (await store.read(key) == null) await store.write(key, 1);
      }
    }
    // Merges arrive after what was written on their customers (app 1.4.3).
    await CustomerMergeRepository.sweep(txn);
    await SupplierMergeRepository.sweep(txn);
    // EVERY HAND-IN STILL OPEN holds this device's log from here on (app
    // 1.4.4): what it deletes from now on must still be here when that
    // device hands in (`HandInDesk.holding`).
    final head = await SyncRepository(txn).head();
    for (final key in (await store.readPrefix(HandInDesk.gonePrefix)).keys) {
      final no = int.tryParse(key.substring(HandInDesk.gonePrefix.length));
      if (no == null || active.contains(no)) continue;
      if (await store.read(HandInDesk.retiredKey(no)) != null) continue;
      if (await store.read(HandInDesk.heldKey(no)) == null) {
        await store.write(HandInDesk.heldKey(no), head);
      }
    }
  }

  /// The device a key of the main-device state is about (`gone:7`,
  /// `dev:7:…`, `hold:7`…); null for a key about no device.
  static int? _deviceOfKey(String key) {
    for (final prefix in const [
      HandInDesk.gonePrefix,
      HandInDesk.retiredPrefix,
      HandInDesk.heldPrefix,
      HandInDesk.formerMainPrefix,
      CodeLeases.holdPrefix,
      SyncStore.devicePrefix,
    ]) {
      if (!key.startsWith(prefix)) continue;
      final rest = key.substring(prefix.length);
      final end = rest.indexOf(':');
      return int.tryParse(end < 0 ? rest : rest.substring(0, end));
    }
    return null;
  }

  /// THE TARGET OF A MOVE TAKES OVER, with the old main device's answer to
  /// its `handover` question: the card key is staged in the Keystore FIRST
  /// (`CodeKeyImport.stage` — a crash after this loses nothing), then ONE
  /// transaction makes this device the main device of the next epoch with
  /// the old one's state, and the key import finishes (codes of this
  /// device's own encrypted again; the old pool becomes this device's).
  /// Returns the new epoch.
  static Future<int> takeOver(
    Database db,
    CodeCipher cipher,
    Map<String, Object?> answer, {
    DateTime? now,
  }) async {
    final key = answer['key'];
    final pool = answer['pool'];
    if (pool is! int) throw const MoveNotPossibleException('unknown');
    final import = CodeKeyImport(db, cipher);
    if (key is String) await import.stage(base64Decode(key));
    final result = await db.transaction((txn) async {
      final promoted = await _promoteIn(
        txn,
        approvedBy: '${answer['approved_by'] ?? ''}',
        now: now,
        handOver: answer,
      );
      if (key is String) {
        await SyncStore(txn).write(
          CodeKeyImport.markerKey,
          jsonEncode({'pool': pool, 'via': 'move'}),
        );
      }
      return promoted;
    });
    if (key is String) await import.resume();
    return result.epoch;
  }

  /// COUNTER (a demoted old main device): its card key, pool and state
  /// reached the new main device. What only a main device keeps goes.
  static Future<void> handedOver(Database db) => db.transaction((txn) async {
        final store = SyncStore(txn);
        await store.write(handOverKey, null);
        // Its pool is the new main device's now: written by the owner it
        // moves away from (the lease rule, `CodeLeases`) — an ordinary
        // change of its own, as a counter gives cards back.
        final identity = await SyncRepository(txn).identity();
        final hub = await txn.query(
          'devices',
          columns: ['device_no'],
          where: 'is_hub = 1',
          limit: 1,
        );
        if (identity != null && hub.isNotEmpty) {
          // (Not what the new main device has handed it since, as to any
          // counter: those it holds its own secrets of.)
          await txn.rawUpdate(
            'UPDATE voucher_codes SET reserved_device_id = ? '
            "WHERE status = 'AVAILABLE' AND reserved_device_id = ? "
            'AND NOT EXISTS (SELECT 1 FROM sync_state ls WHERE ls.key = '
            "'${CodeLeases.cipherPrefix}' || lower(hex(voucher_codes.uuid)))",
            ['${hub.first['device_no']}', '${identity.deviceNo}'],
          );
        }
        for (final prefix in mainOnlyPrefixes) {
          await store.deletePrefix(prefix);
        }
      });

  /// MAIN DEVICE: a demoted old main device ([deviceNo]) hands over its card
  /// key, pool and state ([payload], its `givekey` question). The key is
  /// imported when its pool is still locked here; the state is taken where
  /// this device has none of its own. The answer.
  static Future<Map<String, Object?>> receiveHandOver(
    Database db,
    CodeCipher? cipher,
    int deviceNo,
    Map<String, Object?> payload,
  ) async {
    if (payload['pool'] != deviceNo) return const {'ok': 0, 'why': 'pool'};
    // A replaced old main device that hands in (app 1.4.4) — not a
    // demoted one: its word about devices of the shop is not taken.
    final formerMain = await HandInDesk.formerMain(db, deviceNo) != null;
    await db.transaction(
      (txn) => _applyState(
        txn,
        payload,
        formerMain: formerMain ? deviceNo : null,
      ),
    );
    final key = payload['key'];
    final locked = await SyncStore(db).read(lockedPoolKey);
    // ITS KEY IS TAKEN whenever it is not this device's key already — not
    // only for a pool that was locked here: the old main device may have
    // loaded cards while it was away (under that key), or its pool was
    // empty when this device was promoted, and the cards it gives up next
    // must be cards this device can read. (It is the device's own key,
    // over its own authenticated session: not checked against its pool —
    // the pool may hold cards this device handed it since.) The import
    // encrypts again what this device's key read: nothing becomes
    // unreadable.
    if (cipher != null && key is String) {
      final current = await cipher.store.read(CodeCipher.keyName);
      if (locked == deviceNo || current != key) {
        try {
          await CodeKeyImport(db, cipher).run(
            base64Decode(key),
            pool: deviceNo,
            approvedBy: '',
            via: 'device',
            check: false,
          );
        } on WrongCardKeyException {
          return const {'ok': 0, 'why': 'key'};
        }
      }
    }
    final store = SyncStore(db);
    final former = await store.readString(formerHubKey);
    if (former != null && (jsonDecode(former) as Map)['no'] == deviceNo) {
      await store.write(formerHubKey, null);
    }
    return const {'ok': 1};
  }

  /// `newhub` (a replaced main device): where the device that replaced it
  /// was reached ("ip:port") — the demote takes it as the address of its
  /// main device.
  static const String newHubAddressKey = 'newhub';

  /// The port this device listens on as a main device.
  static Future<int> listenPort(DatabaseExecutor db) =>
      SyncStore(db).readInt(SyncStore.hubPort, orElse: defaultSyncPort);

  /// A REPLACED MAIN DEVICE (not moved) BECOMES WHAT HANDS IN (app 1.4.4)
  /// — by itself, the moment the device that replaced it has SAID so
  /// ([replacedSureKey]; a counter that merely knows a newer epoch is not
  /// enough: it waits, frozen). No way back to a counter of the shop:
  /// it hands in, once, what it has that the new main device lacks, hands
  /// over its card key, pool and state, and is retired ([RemovedDevice]);
  /// to use the phone again it joins the shop as a new device.
  ///
  /// ONE transaction: role of a counter that was REMOVED (every table
  /// shut — reading, printing and sharing stay), the new main device's key
  /// from the shop's list and where it was reached ([newHubAddressKey]),
  /// and ITS LOG TURNED INTO THE OUTBOX OF WHAT THE NEW MAIN DEVICE MAY
  /// LACK: the lines up to what that device had pulled of it go, and so do
  /// that device's own (`RemovedDevice.strikeLines` says why not
  /// "acknowledged"); the new main device's answer to the hand-in's
  /// greeting may strike more. Every other line stays — this device's own
  /// work since, and what OTHER counters uploaded to it since (the new
  /// main device keeps the stamps of a row it never had: equal stamps stay
  /// equal rows). Audit `HUB_MOVE` (`replaced`). False when it is not that
  /// (not replaced, a move — [finishMove] —, nobody sure, an unknown key).
  static Future<bool> retireReplaced(Database db) =>
      db.transaction((txn) async {
        final identity = (await SyncRepository(txn).identity())!;
        if (identity.role != DeviceRole.hub) return false;
        final replaced = await Reconcile.replaced(txn);
        if (replaced == null) return false;
        final by = replaced.byDevice;
        final store = SyncStore(txn);
        if (await moving(txn) == by) return false;
        if (await store.read(replacedSureKey) != by) return false;
        final rows = await txn.query(
          'devices',
          columns: ['name', 'public_key'],
          where: 'device_no = ?',
          whereArgs: [by],
          limit: 1,
        );
        final key = rows.isEmpty ? null : rows.first['public_key'];
        if (key is! Uint8List || key.length != 32) return false;
        final name = (rows.first['name'] as String?) ?? '';
        final peer = await txn.query(
          'sync_peers',
          columns: ['pulled_seq'],
          where: 'device_no = ?',
          whereArgs: [by],
          limit: 1,
        );
        final had = peer.isEmpty ? 0 : (peer.first['pulled_seq'] as int?) ?? 0;
        // The line of the log that says what became of this device — it is
        // handed in with the rest (the database is shut already: opened for
        // this one line).
        await txn.update('local_state', {'ro_mask': 0}, where: 'id = 1');
        await AuditRepository(txn).log(
          AuditAction.hubMove,
          entityType: 'device',
          details: {'to': by, 'device_name': name, 'replaced': 1},
        );
        await txn.update(
          'local_state',
          {
            'role': DeviceRole.client.db,
            'ro_mask': RemovedDevice.readOnlyMask,
            'clock_offset_ms': 0,
            'paused': 1,
          },
          where: 'id = 1',
        );
        // What the new main device's list says (with the triggers standing
        // still: nothing of this goes up).
        await txn.rawUpdate(
          'UPDATE devices SET is_hub = CASE WHEN device_no = ? THEN 1 '
          'ELSE 0 END',
          [by],
        );
        await txn.rawDelete(
          'DELETE FROM change_log WHERE seq <= ? OR device_no = ?',
          [had, by],
        );
        // A ROLE it gave a user while apart goes with that user, AHEAD of
        // it: the new main device may have deleted it meanwhile (nobody had
        // it there), only the role's row brings it back (`_Receive`, chaos
        // seed 5063) — its own line may be one the new main device had
        // pulled — and a user whose role is gone there would be dropped.
        // Both travel at a fresh line, the role's first.
        final users = SyncSchema.tableNo['users'];
        final roles = SyncSchema.tableNo['roles'];
        final sent = await txn.rawQuery(
          'SELECT u.uuid AS user, r.uuid AS role FROM users u '
          'JOIN roles r ON r.id = u.role_id '
          'WHERE EXISTS (SELECT 1 FROM change_log c WHERE c.tbl = ? '
          'AND c.row_uuid = u.uuid)',
          [users],
        );
        final fresh = <(int?, Object?)>[
          for (final role in {for (final r in sent) SyncSchema.uuidText(r['role'])})
            (roles, SyncSchema.uuidFromText(role)),
          for (final r in sent) (users, r['user']),
        ];
        for (final (tbl, uuid) in fresh) {
          await txn.rawInsert(
            'INSERT INTO change_log (tbl, row_uuid, op, at, device_no) '
            'VALUES (?, ?, ?, ${SyncSchema.shopNowSql}, ?)',
            [tbl, uuid, SyncSchema.opInsert, identity.deviceNo],
          );
        }
        // EVERY INVOICE IT DELETED goes up as deleted once more — also one
        // the new main device had pulled the delete of: a counter that
        // never heard of it may have brought it back there since (an epoch
        // reconcile deletes nothing, and a counter keeps no tombstone). The
        // new main device keeps such an invoice and puts it on the review
        // list with the returns that went with the delete (`HandIn`); one
        // it does not hold is written down for when it comes.
        // (The greeting of the hand-in may strike more of the log than was
        // struck here, and then says these again too: `strikeLines`.)
        await RemovedDevice.sayInvoiceDeletesAgain(txn);
        await txn.delete('sync_peers');
        await txn.update('local_state', {'paused': 0}, where: 'id = 1');
        final address = await store.readString(newHubAddressKey);
        for (final gone in const [
          movingKey,
          formerHubKey,
          hubFromKey,
          unreadableSeenKey,
          lockedPoolKey,
          newHubAddressKey,
          mainEpochKey,
          SyncStore.hubLiveAt,
        ]) {
          await store.write(gone, null);
        }
        // The main-device state waits for the hand-over; the rest goes.
        for (final prefix in mainOnlyPrefixes) {
          if (!handedOverPrefixes.contains(prefix)) {
            await store.deletePrefix(prefix);
          }
        }
        await store.write(handOverKey, 1);
        await store.write(SyncStore.hubKey, key);
        await store.write(SyncStore.hubName, name);
        await store.write(SyncStore.hubAddress, address);
        await store.write(SyncStore.cursor, 0);
        await store.write(SyncStore.pushed, had);
        await store.write(SyncStore.problem, null);
        await store.write(SyncStore.rulesVersion, SyncRepository.clientRules);
        await store.write(
          RemovedDevice.formerMainKey,
          jsonEncode({'by': by, 'name': name}),
        );
        await RemovedDevice.freezeIn(txn, recount: true);
        return true;
      });

  /// A REPLACED OLD MAIN DEVICE (app 1.4.4, frozen, handing in): its card
  /// key, pool and state reached the new main device. What only a main
  /// device keeps goes — its database is shut, so its codes stay as they
  /// are here (the new main device took the pool).
  static Future<void> handedOverRetired(Database db) =>
      db.transaction((txn) async {
        final store = SyncStore(txn);
        await store.write(handOverKey, null);
        for (final prefix in mainOnlyPrefixes) {
          await store.deletePrefix(prefix);
        }
      });

  static Future<void> noteNewHub(
    DatabaseExecutor db,
    String? address,
    Object? port,
  ) async {
    if (address == null || address.isEmpty) return;
    await SyncStore(db).write(
      newHubAddressKey,
      '$address:${port is int ? port : defaultSyncPort}',
    );
  }

  /// MAIN DEVICE being moved to [device]: that device says it is the main
  /// device now, at [epoch]. From here on this device is replaced
  /// ([Reconcile.replaced]) — the caller tells its connected devices to
  /// follow, and makes this device a counter.
  static Future<Map<String, Object?>> moved(
    Database db,
    int device,
    Object? epoch, {
    String? address,
    Object? port,
  }) =>
      db.transaction((txn) async {
        final identity = (await SyncRepository(txn).identity())!;
        if (identity.role != DeviceRole.hub ||
            await moving(txn) != device ||
            epoch is! int ||
            epoch <= identity.epoch) {
          return const {'ok': 0, 'why': 'moving'};
        }
        final store = SyncStore(txn);
        await store.write(Reconcile.replacedKey, epoch);
        await store.write(Reconcile.replacedByKey, device);
        await noteNewHub(txn, address, port);
        return const {'ok': 1};
      });

  /// COUNTER: the main device it follows said [epoch] (its greeting) — kept
  /// for a promote before the two have reconciled ([mainEpochKey]; chaos
  /// seed 3089 of `SOUQI_14D=all`). Without it the promoted device took the
  /// epoch the main device already had: its "I replaced you" was taken for
  /// an old word there, and the shop had two main devices.
  static Future<void> noteMainEpoch(DatabaseExecutor db, int epoch) async {
    final store = SyncStore(db);
    if (epoch > await store.readInt(mainEpochKey)) {
      await store.write(mainEpochKey, epoch);
    }
  }

  /// What a replaced main device says when it refuses a device: the epoch
  /// it knows of — and, when it MOVED (the device that replaced it is the
  /// one it was being moved to), that device (`to`) and where it was
  /// reached (`address`): a device told so over its own session follows it
  /// ([followTold]).
  static Future<Map<String, Object?>> refusalDetails(
    DatabaseExecutor db,
    int ownEpoch,
  ) async {
    final replaced = await Reconcile.replaced(db);
    final details = <String, Object?>{'epoch': replaced?.epoch ?? ownEpoch};
    if (replaced != null && await moving(db) == replaced.byDevice) {
      details['to'] = replaced.byDevice;
      final address = await SyncStore(db).readString(newHubAddressKey);
      if (address != null) details['address'] = address;
    }
    return details;
  }

  /// A REPLACED MAIN DEVICE THAT MOVED: it becomes a counter of the device
  /// it moved to by itself (the owner said so when he started the move).
  /// False when it did not move (the owner decides — [demote]).
  static Future<bool> finishMove(Database db) async {
    final replaced = await Reconcile.replaced(db);
    if (replaced == null || await moving(db) != replaced.byDevice) return false;
    await demote(
      db,
      newHubNo: replaced.byDevice,
      address: await SyncStore(db).readString(newHubAddressKey),
      handOver: false,
    );
    return true;
  }

  /// MAIN DEVICE: whether [device]'s greeting ([hello], over its own
  /// authenticated session) is a main device of this shop saying "I
  /// replaced you" ([tellFormerHub]) — NOT a comparison of epochs (this
  /// device's may have gone up on its own while it was away: a restore,
  /// once or more; the promoted device's is then equal or lower).
  ///
  /// Not an old word replayed: the claim says the epoch the device knew
  /// this one at, and it counts only when that is not below the epoch this
  /// device became the main device at ([hubFromKey]) — a device that was
  /// replaced, came back as a counter and was made the main device again
  /// since is not taken back by a promote from before.
  static Future<bool> replacesMe(
    DatabaseExecutor db,
    Map<String, Object?> hello,
    int ownDeviceNo,
  ) async {
    if (hello['hub'] != 1) return false;
    final claim = hello['replaces'];
    if (claim is! Map || claim['no'] != ownDeviceNo) return false;
    final knew = claim['epoch'];
    if (knew is! int) return false;
    return knew >= await SyncStore(db).readInt(hubFromKey);
  }

  /// MAIN DEVICE told by [device] that it replaced this one ([replacesMe]):
  /// from now on this device is replaced ([Reconcile.replaced]) — at the
  /// epoch [device] said ([epoch]) — and where it listens is kept for the
  /// demote.
  static Future<void> noteReplacedBy(
    Database db,
    int device,
    Object? epoch, {
    String? address,
    Object? port,
  }) =>
      db.transaction((txn) async {
        final identity = (await SyncRepository(txn).identity())!;
        final store = SyncStore(txn);
        await store.write(
          Reconcile.replacedKey,
          epoch is int ? epoch : identity.epoch + 1,
        );
        await store.write(Reconcile.replacedByKey, device);
        await noteNewHub(txn, address, port);
        // It said so itself (app 1.4.4): this device hands in to it.
        await store.write(replacedSureKey, device);
        // NOT A MOVE: from this moment nothing new enters this device's
        // log — it hands in what it has, and is retired.
        if (await moving(txn) != device) await RemovedDevice.freezeIn(txn);
      });

  // ---- Telling the old main device ---------------------------------------

  /// The old main devices this main device tells that it is the main
  /// device now: the one it replaced (`oldhub`) until it has reconciled
  /// with this device or — a promote, app 1.4.4 — handed in and was
  /// retired; and every replaced old main device whose hand-in is still
  /// open here (it came with a move: `HandInDesk.formerMainKey`). Each
  /// with its key, where it was reached and the epoch the word "I replaced
  /// you" names.
  static Future<List<({int no, Uint8List key, String? address, int? epoch})>>
      formerHubs(Database db) async {
    final out =
        <int, ({int no, Uint8List key, String? address, int? epoch})>{};
    final text = await SyncStore(db).readString(formerHubKey);
    if (text != null) {
      final json = (jsonDecode(text) as Map).cast<String, Object?>();
      final no = json['no'];
      final key = json['key'];
      if (no is int && key is String) {
        if ((await Reconcile.awaited(db)).contains(no) ||
            await HandInDesk.position(db, no) != null) {
          final epoch = json['epoch'];
          out[no] = (
            no: no,
            key: base64Decode(key),
            address: json['address'] as String?,
            epoch: epoch is int ? epoch : null,
          );
        } else {
          await SyncStore(db).write(formerHubKey, null);
        }
      }
    }
    for (final former in await HandInDesk.formerMainsWaiting(db)) {
      if (out.containsKey(former.deviceNo)) continue;
      final rows = await db.query(
        'devices',
        columns: ['public_key'],
        where: 'device_no = ?',
        whereArgs: [former.deviceNo],
        limit: 1,
      );
      final key = rows.isEmpty ? null : rows.first['public_key'];
      if (key is! Uint8List || key.length != 32) continue;
      out[former.deviceNo] = (
        no: former.deviceNo,
        key: key,
        address: former.address,
        epoch: former.knew,
      );
    }
    return out.values.toList();
  }

  /// THIS DEVICE TELLS ITS FORMER MAIN DEVICE THAT IT IS THE MAIN DEVICE
  /// NOW, over [link] (a session opened with the old main device's key):
  /// it greets it as the counter the old main device knows, with its epoch
  /// and, IN SO MANY WORDS, "I replaced you, device N, that I knew at epoch
  /// E" (`replaces`) — the old main device yields to that whatever the two
  /// epochs are (its own may have gone up on its own while it was away: a
  /// restore; [replacesMe]). It refuses the greeting (`stale`) and has
  /// learned that it was replaced. True when it was refused so.
  ///
  /// [to]: the old main device told (app 1.4.4: one this device's list of
  /// [formerHubs] names) — the claim is what this device keeps of it; null
  /// = the one it replaced itself (`oldhub`).
  static Future<bool> tellFormerHub(
    SyncLink link,
    Database db, {
    required String appVersion,
    int? port,
    int? to,
  }) async {
    final identity = (await SyncRepository(db).identity())!;
    final former = await SyncStore(db).readString(formerHubKey);
    var said = former == null
        ? null
        : (jsonDecode(former) as Map).cast<String, Object?>();
    if (to != null && said?['no'] != to) {
      final kept = await HandInDesk.formerMain(db, to);
      said = kept == null ? null : {'no': to, 'epoch': kept.knew};
    }
    try {
      await link.send(
        SyncMessage.json(SyncMessageType.hello, {
          'v': SyncProtocol.version,
          'shop': SyncSchema.uuidText(identity.shopId),
          'no': identity.deviceNo,
          'install': identity.deviceId,
          'name': identity.deviceName,
          'prefix': identity.numberPrefix,
          'app': appVersion,
          'schema': AppDatabase.schemaVersion,
          'epoch': identity.epoch,
          'cursor': 0,
          'pushed': 0,
          'pending': 0,
          'sold': const <String>[],
          'claims': const <String>[],
          // This device is a main device, and where it listens.
          'hub': 1,
          'port': ?port,
          if (said != null && said['no'] is int && said['epoch'] is int)
            'replaces': {'no': said['no'], 'epoch': said['epoch']},
        }),
      );
      await for (final message in link.messages) {
        if (message.type == SyncMessageType.refused) {
          return message.json['reason'] == SyncRefusal.stale.name;
        }
        if (message.type == SyncMessageType.helloOk) {
          await link.send(SyncMessage.empty(SyncMessageType.bye));
          return false;
        }
      }
      return false;
    } on SyncLinkClosed {
      return false;
    } finally {
      await link.close();
    }
  }
}

/// A DEVICE THAT A NEW PHONE REPLACES (app 1.4.3, "Replace with a new
/// phone"): the new phone gets a NEW device number (the old one's sales stay
/// the old one's), the old one's name and number prefix (`repl:<new>` = the
/// old number: the prefix check lets the two share it), and its paper
/// numbers go on 1,000 above the old device's last known number in every
/// series ([starts], carried by the grant). The old device stays in the
/// list, removed — it can still hand in. Audit `DEVICE_REPLACE`.
class ReplacedDevice {
  const ReplacedDevice._({
    required this.deviceNo,
    required this.name,
    required this.prefix,
    required this.active,
    required this.starts,
    required this.field,
    required this.locationId,
  });

  final int deviceNo;
  final String name;
  final String prefix;
  final bool active;

  /// What kind of device it is, and where it sells from: the new phone is
  /// the same (app 2.0.7).
  final bool field;
  final int? locationId;

  /// Counter name → the first number of the new phone's series.
  final Map<String, int> starts;

  /// How far above the old device's last known number the new one starts.
  static const int gap = 1000;

  static const List<(String, String, String)> series =
      CounterRepository.documents;

  /// Device [deviceNo] as it is in the shop's list; null when there is no
  /// such device (or it is the main device).
  static Future<ReplacedDevice?> find(
    DatabaseExecutor txn,
    int deviceNo,
  ) async {
    final rows = await txn.query(
      'devices',
      columns: ['name', 'prefix', 'revoked_at', 'field_copy', 'location_id'],
      where: 'device_no = ? AND is_hub = 0',
      whereArgs: [deviceNo],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final base = deviceNo * SyncSchema.numberSpan;
    final top = base + SyncSchema.numberSpan - 1;
    final starts = <String, int>{};
    for (final (name, table, column) in series) {
      final used = await txn.rawQuery(
        'SELECT MAX("$column") AS n FROM "$table" '
        'WHERE "$column" BETWEEN ? AND ?',
        [base, top],
      );
      final last = used.first['n'] as int?;
      starts[name] = (last == null ? 0 : last - base) + gap;
    }
    return ReplacedDevice._(
      deviceNo: deviceNo,
      name: (rows.first['name'] as String?) ?? '',
      prefix: (rows.first['prefix'] as String?) ?? '',
      active: rows.first['revoked_at'] == null,
      starts: starts,
      field: rows.first['field_copy'] == 1,
      locationId: rows.first['location_id'] as int?,
    );
  }

  /// A replacement admitted and not completed yet (by the new phone's
  /// number): what its completion needs.
  static const String pendingPrefix = 'replpend:';

  static String pendingKey(int deviceNo) => '$pendingPrefix$deviceNo';

  /// The new phone [deviceNo] is admitted in place of [old] (inside the
  /// adding's transaction): it may share [old]'s prefix from now on. [old]
  /// itself is left as it is until the new phone has its copy ([complete]);
  /// an adding that never completes is [forget]-ten.
  static Future<void> note(
    Transaction txn,
    int deviceNo,
    ReplacedDevice old,
  ) async {
    final store = SyncStore(txn);
    await store.write(HubChange.replacedKey(deviceNo), old.deviceNo);
    await store.write(
      pendingKey(deviceNo),
      jsonEncode({
        'old': old.deviceNo,
        'name': old.name,
        'prefix': old.prefix,
        'starts': old.starts[CounterRepository.invoiceNo],
      }),
    );
  }

  /// The new phone [deviceNo] has its copy: the replacement is done —
  /// audited (`DEVICE_REPLACE`). Returns the replaced device's number (the
  /// caller removes it in the same transaction); null when [deviceNo]
  /// replaces nobody.
  static Future<int?> complete(Transaction txn, int deviceNo) async {
    final store = SyncStore(txn);
    final text = await store.readString(pendingKey(deviceNo));
    if (text == null) return null;
    await store.write(pendingKey(deviceNo), null);
    final json = (jsonDecode(text) as Map).cast<String, Object?>();
    final old = json['old'];
    if (old is! int) return null;
    final prefix = json['prefix'];
    await AuditRepository(txn).log(
      AuditAction.deviceReplace,
      entityType: 'device',
      details: {
        'device_no': deviceNo,
        'replaced': old,
        'device_name': json['name'],
        if (prefix is String && prefix.isNotEmpty) 'number_prefix': prefix,
        'starts': json['starts'],
      },
    );
    return old;
  }

  /// The adding of [deviceNo] was never completed: it replaces nobody.
  static Future<void> forget(Transaction txn, int deviceNo) async {
    final store = SyncStore(txn);
    await store.write(HubChange.replacedKey(deviceNo), null);
    await store.write(pendingKey(deviceNo), null);
  }

  /// MAIN DEVICE: the devices [deviceNo] replaced (it may share their
  /// prefix).
  static Future<Set<int>> replacedBy(
    DatabaseExecutor db,
    int deviceNo,
  ) async {
    final value = await SyncStore(db).read(HubChange.replacedKey(deviceNo));
    return value is int ? {value} : const {};
  }
}
