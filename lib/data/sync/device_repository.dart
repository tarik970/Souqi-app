import 'dart:math';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../domain/models/voucher.dart' show AuditAction;
import '../db/sync_schema.dart';
import '../repositories/audit_repository.dart';
import '../repositories/sync_repository.dart';
import 'code_leases.dart';
import 'correction_claims.dart';
import 'hand_in.dart';
import 'field_copy.dart';
import 'hub_change.dart'
    show HubChange, MoveNotPossibleException, ReplacedDevice;
import 'left_shop.dart';
import 'sync_protocol.dart';
import 'sync_reader.dart';
import 'sync_receiver.dart';
import 'sync_store.dart';

/// One device of the shop (a row of `devices`, with what the Hub knows of
/// its last visit).
class ShopDevice {
  const ShopDevice({
    required this.deviceNo,
    required this.installId,
    required this.name,
    required this.prefix,
    required this.isHub,
    required this.pairedAt,
    this.model = '',
    this.appVersion = '',
    this.revokedAt,
    this.lastSeenAt,
    this.pulledSeq,
    this.lastSyncAt,
    this.pendingUploads,
    this.waitingRows = 0,
    this.isField = false,
    this.locationId,
  });

  final int deviceNo;
  final String installId;
  final String name;
  final String prefix;
  final bool isHub;
  final DateTime pairedAt;
  final String model;
  final String appVersion;

  /// When the owner removed it; null = it is a device of the shop.
  final DateTime? revokedAt;

  /// HUB ONLY: when the device last connected, and how far it had pulled.
  final DateTime? lastSeenAt;
  final int? pulledSeq;

  /// HUB ONLY (app 1.4b): when the device last sent or took something;
  /// how many records it said it had NOT sent yet when it was last heard
  /// (null = it never said; what it made since it was last seen is not in
  /// this number — nobody can know that); and how many of its rows wait on
  /// the Hub for a row that has not arrived (0 unless something is wrong).
  final DateTime? lastSyncAt;
  final int? pendingUploads;
  final int waitingRows;

  /// A distributor's phone (app 2.0.7): it holds the reduced copy of the
  /// shop (`FieldCopy`).
  final bool isField;

  /// The place it sells from (app 2.0.2); null = the shop.
  final int? locationId;

  bool get isActive => revokedAt == null;
}

/// The shop's licence allows no further device.
class ShopFullException implements Exception {
  const ShopFullException(this.maxDevices);

  final int maxDevices;

  @override
  String toString() => 'ShopFullException($maxDevices)';
}

/// A device that follows this main device over its code is not taken
/// ([DeviceRepository.admitFollower]): [why] is `shop` (another shop),
/// `self` (this device's own number), `taken` (that number is another
/// device's here), or `removed` (that device was removed).
class FollowRefusedException implements Exception {
  const FollowRefusedException(this.why);

  final String why;

  @override
  String toString() => 'FollowRefusedException($why)';
}

/// This client still holds work the main device has not acknowledged.
class UnsentWorkException implements Exception {
  const UnsentWorkException(this.unsent);

  final PendingUploads unsent;

  @override
  String toString() => 'UnsentWorkException(${unsent.records} records, '
      '${unsent.lines} rows)';
}

/// The step needs a device in another role (a Hub asked to join a shop, a
/// client asked to add a device…).
class WrongDeviceRoleException implements Exception {
  const WrongDeviceRoleException(this.role);

  final DeviceRole role;

  @override
  String toString() => 'WrongDeviceRoleException(${role.name})';
}

/// THE DEVICES OF A SHOP: becoming its Hub, adding a device, removing one,
/// leaving.
///
/// A shop that never calls [becomeHub] has no row in `devices`, no shop id
/// and the role "standalone" — nothing here ever runs for it.
class DeviceRepository {
  DeviceRepository(this._db);

  final Database _db;

  /// The counter (a LOCAL table) that remembers the highest device number
  /// this phone ever gave out as a Hub — also across "stop sharing" and
  /// "start again": a number is never given twice, because a phone that
  /// once had it may still hold sales numbered with it.
  static const String nextDeviceCounter = 'next_device_no';

  // ---- Reading -----------------------------------------------------------

  /// Every device the shop ever had, the Hub first, then by number.
  Future<List<ShopDevice>> devices() async {
    final rows = await _db.rawQuery(
      'SELECT d.*, p.last_seen_at, p.pulled_seq FROM devices d '
      'LEFT JOIN sync_peers p ON p.device_no = d.device_no '
      'ORDER BY d.is_hub DESC, d.device_no ASC',
    );
    DateTime? time(Object? ms) => ms is int
        ? DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true)
        : null;
    final store = SyncStore(_db);
    final said = await store.readPrefix(SyncStore.devicePrefix);
    final waits = <int, int>{};
    for (final key in (await store.readPrefix(SyncStore.waitPrefix)).keys) {
      final device = int.tryParse(key.split(':')[1]);
      if (device != null) waits[device] = (waits[device] ?? 0) + 1;
    }
    return [
      for (final row in rows)
        ShopDevice(
          deviceNo: row['device_no']! as int,
          installId: row['install_id']! as String,
          name: (row['name'] as String?) ?? '',
          prefix: (row['prefix'] as String?) ?? '',
          isHub: row['is_hub'] == 1,
          pairedAt: time(row['paired_at'])!,
          model: (row['model'] as String?) ?? '',
          appVersion: (row['app_version'] as String?) ?? '',
          revokedAt: time(row['revoked_at']),
          lastSeenAt: time(row['last_seen_at']),
          pulledSeq: row['pulled_seq'] as int?,
          lastSyncAt: time(
            said[SyncStore.deviceKey(
              row['device_no']! as int,
              SyncStore.deviceSyncAt,
            )],
          ),
          pendingUploads: said[SyncStore.deviceKey(
            row['device_no']! as int,
            SyncStore.devicePending,
          )] as int?,
          waitingRows: waits[row['device_no']] ?? 0,
          isField: row['field_copy'] == 1,
          locationId: row['location_id'] as int?,
        ),
    ];
  }

  /// The devices that count against the licence: the Hub and every device
  /// not removed.
  static Future<int> activeCount(DatabaseExecutor db) async =>
      ((await db.rawQuery(
        'SELECT COUNT(*) AS n FROM devices WHERE revoked_at IS NULL',
      ))
              .first['n'] as int?) ??
          0;

  // ---- The Hub -----------------------------------------------------------

  /// THIS DEVICE BECOMES THE SHOP'S MAIN DEVICE. Nothing of its data
  /// changes and its document numbers go on as they were.
  ///
  /// EVERY CARD CODE BECOMES THIS DEVICE'S: in a shop with several devices
  /// a code belongs to exactly one of them, and until codes can be handed
  /// to another device (a later version) that is the Hub. Written with the
  /// triggers standing still — no device exists yet that would have to
  /// learn of it.
  Future<void> becomeHub({
    required Uint8List publicKey,
    required String appVersion,
    String model = '',
    int? licenseId,
    DateTime? now,
    Random? random,
  }) =>
      _db.transaction((txn) async {
        final identity = (await SyncRepository(txn).identity())!;
        if (identity.role != DeviceRole.standalone) {
          throw WrongDeviceRoleException(identity.role);
        }
        final source = random ?? Random.secure();
        final shopId = Uint8List.fromList(
          List<int>.generate(16, (_) => source.nextInt(256)),
        );
        final at = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
        await txn.update(
          'local_state',
          {
            'role': DeviceRole.hub.db,
            'shop_id': shopId,
            'epoch': identity.epoch + 1,
            'ro_mask': 0,
            'clock_offset_ms': 0,
            'paused': 1,
          },
          where: 'id = 1',
        );
        await txn.rawUpdate(
          'UPDATE voucher_codes SET reserved_device_id = ? '
          'WHERE reserved_device_id IS NULL',
          ['${identity.deviceNo}'],
        );
        // Whatever an earlier shop left behind is not this shop's.
        await txn.delete('devices');
        await txn.delete('sync_peers');
        await SyncStore(txn).clear();
        await txn.update('local_state', {'paused': 0}, where: 'id = 1');
        await txn.insert('devices', {
          'device_no': identity.deviceNo,
          'install_id': identity.deviceId,
          'name': identity.deviceName,
          'prefix': identity.numberPrefix,
          'is_hub': 1,
          'public_key': publicKey,
          'model': model,
          'app_version': appVersion,
          'schema_version': await _schemaVersion(txn),
          'license_id': licenseId,
          'paired_at': at,
        });
        await _raiseNextDevice(txn, identity.deviceNo + 1);
        await AuditRepository(txn).log(
          AuditAction.deviceHub,
          entityType: 'device',
          details: {'on': 1},
        );
      });

  /// ADDS A DEVICE (the owner said yes on the Hub). Throws
  /// [ShopFullException] when the licence allows no further device.
  ///
  /// A device that was a device of this shop before (the same install)
  /// keeps its number: its earlier sales stay its own.
  ///
  /// [field] (app 2.0.7): it is a distributor's phone; null = what it was,
  /// or what the device it replaces is.
  Future<PairGrant> admit(
    PairRequest request, {
    required int maxDevices,
    required String shopName,
    DateTime? now,
    int? replaces,
    bool? field,
  }) =>
      _db.transaction((txn) async {
        final identity = (await SyncRepository(txn).identity())!;
        if (identity.role != DeviceRole.hub) {
          throw WrongDeviceRoleException(identity.role);
        }
        final at = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
        final earlier = await txn.query(
          'devices',
          where: 'install_id = ? AND is_hub = 0',
          whereArgs: [request.installId],
          limit: 1,
        );
        final returning = earlier.isNotEmpty;
        // A NEW PHONE IN PLACE OF DEVICE [replaces] (app 1.4.3): that
        // device's name and prefix, a new number (`ReplacedDevice`).
        final old = replaces == null || returning
            ? null
            : await ReplacedDevice.find(txn, replaces);
        final active = await activeCount(txn);
        final wasActive = (returning && earlier.first['revoked_at'] == null) ||
            (old != null && old.active);
        if (active - (wasActive ? 1 : 0) >= maxDevices) {
          throw ShopFullException(maxDevices);
        }
        final int deviceNo;
        final String prefix;
        final isField = field ??
            (old != null
                ? old.field
                : returning && earlier.first['field_copy'] == 1);
        final kind = {'field_copy': isField ? 1 : 0};
        if (old != null) {
          deviceNo = await _takeNextDevice(txn);
          prefix = old.prefix;
          await txn.insert('devices', {
            'device_no': deviceNo,
            'install_id': request.installId,
            'name': old.name.isEmpty ? request.name : old.name,
            'prefix': prefix,
            'is_hub': 0,
            'public_key': request.publicKey,
            'model': request.model,
            'app_version': request.appVersion,
            'schema_version': request.schemaVersion,
            'license_id': request.licenseId,
            'paired_at': at,
            ...kind,
            // It sells from where the old one did.
            'location_id': old.locationId,
          });
          // The replaced device stays as it is until the new phone has its
          // copy ([completeAdmission]).
          await ReplacedDevice.note(txn, deviceNo, old);
        } else if (returning) {
          deviceNo = earlier.first['device_no']! as int;
          prefix = (earlier.first['prefix'] as String?) ?? '';
          await txn.update(
            'devices',
            {
              'name': request.name,
              'public_key': request.publicKey,
              'model': request.model,
              'app_version': request.appVersion,
              'schema_version': request.schemaVersion,
              'license_id': request.licenseId,
              'paired_at': at,
              'revoked_at': null,
              ...kind,
            },
            where: 'device_no = ?',
            whereArgs: [deviceNo],
          );
        } else {
          deviceNo = await _takeNextDevice(txn);
          prefix = await _freePrefix(txn, deviceNo, identity.numberPrefix);
          await txn.insert('devices', {
            'device_no': deviceNo,
            'install_id': request.installId,
            'name': request.name,
            'prefix': prefix,
            'is_hub': 0,
            'public_key': request.publicKey,
            'model': request.model,
            'app_version': request.appVersion,
            'schema_version': request.schemaVersion,
            'license_id': request.licenseId,
            'paired_at': at,
            ...kind,
          });
        }
        // It starts from a new copy of the shop: nothing is kept for the
        // device it was before (app 1.4.3 — a hand-in it never finished is
        // written down as such).
        if (returning) await HandInDesk.admitted(txn, deviceNo);
        await txn.delete(
          'sync_peers',
          where: 'device_no = ?',
          whereArgs: [deviceNo],
        );
        await txn.insert('sync_peers', {
          'device_no': deviceNo,
          'public_key': request.publicKey,
          // Until it has taken its copy it needs every line there is.
          'pulled_seq': await SyncRepository(txn).floor(),
          'app_version': request.appVersion,
          'schema_version': request.schemaVersion,
        });
        await AuditRepository(txn).log(
          AuditAction.devicePair,
          entityType: 'device',
          details: {
            'device_no': deviceNo,
            'name': request.name,
            'model': request.model,
            if (isField) 'field': 1,
          },
        );
        final own = await txn.query(
          'devices',
          columns: ['public_key'],
          where: 'device_no = ?',
          whereArgs: [identity.deviceNo],
          limit: 1,
        );
        return PairGrant(
          shopId: identity.shopId!,
          deviceNo: deviceNo,
          epoch: identity.epoch,
          hubKey: own.first['public_key']! as Uint8List,
          hubName: identity.deviceName,
          shopName: shopName,
          prefix: prefix,
          starts: old?.starts,
          name: old == null || old.name.isEmpty ? null : old.name,
          field: isField,
        );
      });

  /// HUB: device [deviceNo] IS A DISTRIBUTOR'S PHONE from now on, or none
  /// any more (app 2.0.7, the owner's word). A connected one is cut off and
  /// greets again at once; it sends what it has, then forgets — or gets —
  /// the rest. Returns false when nothing changed.
  Future<bool> setField(
    int deviceNo, {
    required bool field,
    String approvedBy = '',
  }) =>
      _db.transaction((txn) async {
        final identity = (await SyncRepository(txn).identity())!;
        if (identity.role != DeviceRole.hub) {
          throw WrongDeviceRoleException(identity.role);
        }
        if (await HubChange.moving(txn) == deviceNo) {
          throw const MoveNotPossibleException('busy');
        }
        return _markField(txn, deviceNo, field: field, approvedBy: approvedBy);
      });

  /// HUB, at a greeting: the phone says that it holds the field copy, and
  /// this main device never gave it one — it became the main device with an
  /// old copy of the shop, or was put back from a backup of before. What the
  /// owner had decided stands: the phone gets no more than it had.
  Future<void> stillField(int deviceNo) => _db.transaction((txn) async {
        if (await FieldCopy.given(txn, deviceNo) != FieldCopy.wholeShop) return;
        await _markField(txn, deviceNo, field: true);
      });

  static Future<bool> _markField(
    Transaction txn,
    int deviceNo, {
    required bool field,
    String approvedBy = '',
  }) async {
    final rows = await txn.query(
      'devices',
      columns: ['name'],
      where: 'device_no = ? AND is_hub = 0 AND field_copy != ?',
      whereArgs: [deviceNo, field ? 1 : 0],
      limit: 1,
    );
    if (rows.isEmpty) return false;
    await txn.update(
      'devices',
      {'field_copy': field ? 1 : 0},
      where: 'device_no = ?',
      whereArgs: [deviceNo],
    );
    await AuditRepository(txn).log(
      AuditAction.deviceField,
      entityType: 'device',
      details: {
        'device_no': deviceNo,
        'device_name': rows.first['name'],
        'on': field ? 1 : 0,
        if (approvedBy.isNotEmpty) 'approved_by': approvedBy,
      },
    );
    return true;
  }

  /// The adding of device [deviceNo] was never completed (the connection
  /// ended before the new device said it has its copy): it is no device of
  /// the shop. Its number is not given again.
  Future<void> cancelAdmission(int deviceNo) => _db.transaction((txn) async {
        // A replacement that never completed: the old device is untouched.
        await ReplacedDevice.forget(txn, deviceNo);
        await txn.delete(
          'sync_peers',
          where: 'device_no = ?',
          whereArgs: [deviceNo],
        );
        await txn.rawUpdate(
          'UPDATE devices SET revoked_at = ? '
          'WHERE device_no = ? AND is_hub = 0 AND revoked_at IS NULL',
          [DateTime.now().toUtc().millisecondsSinceEpoch, deviceNo],
        );
      });

  /// The adding of device [deviceNo] is complete (it said its copy is in
  /// place). A NEW PHONE THAT REPLACES A DEVICE (app 1.4.3): only now is
  /// the replaced device removed — its cards frozen, its claims dropped,
  /// its hand-in kept — and `DEVICE_REPLACE` written, in one transaction.
  Future<void> completeAdmission(int deviceNo, {DateTime? now}) =>
      _db.transaction((txn) async {
        final old = await ReplacedDevice.complete(txn, deviceNo);
        if (old == null) return;
        await _revokeIn(
          txn,
          old,
          at: (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch,
        );
      });

  /// A DEVICE OF THE SHOP FOLLOWS THIS NEW MAIN DEVICE over its one-time
  /// code (app 1.4.3; the owner said yes here, by name). It may be a device
  /// this one never heard of — the old main device added it after this one
  /// last synced. It is taken AS IT IS IN THE SHOP: its number (never a new
  /// one: its papers' numbers stay its own), its `devices` row by that
  /// row's uuid (the old main device's row of it, should that come back,
  /// is the same row), its key, name and prefix. Refused when that number
  /// is another device's here, or the device was removed
  /// ([FollowRefusedException]). Its session reconciles next.
  Future<PairGrant> admitFollower(
    PairRequest request, {
    required String shopName,
    DateTime? now,
  }) =>
      _db.transaction((txn) async {
        final claim = request.follow!;
        final identity = (await SyncRepository(txn).identity())!;
        if (identity.role != DeviceRole.hub) {
          throw WrongDeviceRoleException(identity.role);
        }
        if (!_sameBytes(claim.shopId, identity.shopId!)) {
          throw const FollowRefusedException('shop');
        }
        final no = claim.deviceNo;
        if (no == identity.deviceNo) {
          throw const FollowRefusedException('self');
        }
        final at = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
        final rows = await txn.query(
          'devices',
          where: 'device_no = ?',
          whereArgs: [no],
          limit: 1,
        );
        final String prefix;
        if (rows.isNotEmpty) {
          final row = rows.first;
          if (row['revoked_at'] != null) {
            throw const FollowRefusedException('removed');
          }
          if (row['is_hub'] == 1 ||
              !_sameBytes(row['public_key']! as Uint8List, request.publicKey)) {
            throw const FollowRefusedException('taken');
          }
          prefix = (row['prefix'] as String?) ?? '';
        } else {
          // The same row under the same uuid — or none of it here at all.
          final byUuid = await txn.query(
            'devices',
            columns: ['id'],
            where: 'uuid = ?',
            whereArgs: [claim.rowUuid],
            limit: 1,
          );
          if (byUuid.isNotEmpty) throw const FollowRefusedException('taken');
          prefix = claim.prefix;
          await txn.insert('devices', {
            'uuid': claim.rowUuid,
            'device_no': no,
            'install_id': request.installId,
            'name': request.name,
            'prefix': prefix,
            'is_hub': 0,
            'public_key': request.publicKey,
            'model': request.model,
            'app_version': request.appVersion,
            'schema_version': request.schemaVersion,
            'license_id': request.licenseId,
            'paired_at': at,
          });
        }
        await txn.delete(
          'sync_peers',
          where: 'device_no = ?',
          whereArgs: [no],
        );
        await txn.insert('sync_peers', {
          'device_no': no,
          'public_key': request.publicKey,
          // What it holds is a copy of another log: its greeting reconciles.
          'pulled_seq': await SyncRepository(txn).floor(),
          'app_version': request.appVersion,
          'schema_version': request.schemaVersion,
        });
        await AuditRepository(txn).log(
          AuditAction.hubMove,
          entityType: 'device',
          details: {
            'device_no': no,
            'device_name': request.name,
            'follow': 1,
            if (rows.isEmpty) 'added': 1,
          },
        );
        final own = await txn.query(
          'devices',
          columns: ['public_key', 'uuid'],
          where: 'device_no = ?',
          whereArgs: [identity.deviceNo],
          limit: 1,
        );
        final mine = await SyncReader.rowsOf(
          txn,
          [
            {
              'tbl': SyncSchema.tableNo['devices'],
              'row_uuid': own.first['uuid'],
              'op': SyncSchema.opInsert,
            },
          ],
          {},
        );
        return PairGrant(
          shopId: identity.shopId!,
          deviceNo: no,
          epoch: identity.epoch,
          hubKey: own.first['public_key']! as Uint8List,
          hubName: identity.deviceName,
          shopName: shopName,
          prefix: prefix,
          hub: mine.values.firstOrNull?.toJson(),
        );
      });

  static bool _sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// REMOVES A DEVICE FROM THE SHOP: from now on it is no device of the
  /// shop — it is sent nothing and sells nothing for it. What it sold AND
  /// UPLOADED stays. WHAT IT HAD NOT UPLOADED IS NOT LOST (app 1.4.3): the
  /// next time it reaches the main device it hands all of it in, once, and
  /// is then retired (`hand_in.dart`). The screen still lets a device that
  /// can be reached upload everything first. How many records it had not
  /// sent ([unsent], what the device last said; null = not known) goes into
  /// the audit log when it is not 0.
  /// Returns false when there is no such active device.
  Future<bool> revoke(int deviceNo, {DateTime? now, int? unsent}) =>
      _db.transaction(
        (txn) => _revokeIn(
          txn,
          deviceNo,
          at: (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch,
          unsent: unsent,
        ),
      );

  /// [revoke] inside the caller's transaction (also a device replaced by a
  /// new phone — app 1.4.3).
  static Future<bool> _revokeIn(
    Transaction txn,
    int deviceNo, {
    required int at,
    int? unsent,
  }) async {
        final updated = await txn.rawUpdate(
          'UPDATE devices SET revoked_at = ? '
          'WHERE device_no = ? AND is_hub = 0 AND revoked_at IS NULL',
          [at, deviceNo],
        );
        // WHAT THE HAND-IN NEEDS IS KEPT (app 1.4.3, `hand_in.dart`): how
        // much of the device's log is here, and the rows of it that wait.
        if (updated != 0) await HandInDesk.removed(txn, deviceNo);
        await txn.delete(
          'sync_peers',
          where: 'device_no = ?',
          whereArgs: [deviceNo],
        );
        if (updated == 0) return false;
        final row = await txn.query(
          'devices',
          columns: ['name'],
          where: 'device_no = ?',
          whereArgs: [deviceNo],
          limit: 1,
        );
        await AuditRepository(txn).log(
          AuditAction.deviceRevoke,
          entityType: 'device',
          details: {'device_no': deviceNo, 'name': row.first['name']},
        );
        // THE CARD CODES IT HOLDS ARE FROZEN (app 1.4.2): the phone may go
        // on selling them, so nobody else does until the owner decides —
        // and whatever it was correcting is free again.
        await CodeLeases.freeze(txn, deviceNo);
        await CorrectionClaims.dropAll(txn, deviceNo);
        // NOT LOST ANY MORE (app 1.4.3): what the device has not sent comes
        // in when it connects again (the hand-in), and the rows of it that
        // wait here are kept for that day. The line says how many records
        // are still out — under the name it always had.
        final waiting = await SyncReceiver.waitingCount(txn, deviceNo);
        final lost = (unsent ?? 0) + waiting;
        if (lost > 0) {
          await AuditRepository(txn).log(
            AuditAction.deviceUnsentLost,
            entityType: 'device',
            details: {
              'device_no': deviceNo,
              'device_name': row.first['name'],
              'count': lost,
              // Not lost: it comes in when the device connects again (the
              // log reads this line so — `handInAuditTitle`).
              'handin': 1,
            },
          );
        }
        return true;
  }

  /// THE HUB STOPS SHARING: it is a shop of one device again, with all its
  /// data. Every other device is refused from now on (each keeps the copy
  /// it has and can leave the shop on its own screen).
  Future<void> stopBeingHub() => _db.transaction((txn) async {
        final identity = (await SyncRepository(txn).identity())!;
        if (identity.role != DeviceRole.hub) {
          throw WrongDeviceRoleException(identity.role);
        }
        // EVERY UNSOLD CARD CODE IS THIS DEVICE'S AGAIN (app 1.4.2) — also
        // the ones other devices hold or held: there is no shop left to
        // give them back to. (The screen says so first: a device that goes
        // on selling its codes sells them a second time.)
        final codes = ((await txn.rawQuery(
              'SELECT COUNT(*) AS n FROM voucher_codes '
              "WHERE status = 'AVAILABLE' AND reserved_device_id IS NOT ?",
              ['${identity.deviceNo}'],
            ))
                .first['n'] as int?) ??
            0;
        await _standalone(txn, codesTo: identity.deviceNo);
        await AuditRepository(txn).log(
          AuditAction.deviceHub,
          entityType: 'device',
          details: {'on': 0, if (codes > 0) 'codes': codes},
        );
      });

  /// HUB: how many unsold card codes other devices hold (or held when they
  /// were removed) — what [stopBeingHub] would take back.
  Future<int> codesElsewhere() async {
    final identity = await SyncRepository(_db).identity();
    if (identity == null || identity.role != DeviceRole.hub) return 0;
    return ((await _db.rawQuery(
          'SELECT COUNT(*) AS n FROM voucher_codes '
          "WHERE status = 'AVAILABLE' AND reserved_device_id IS NOT ?",
          ['${identity.deviceNo}'],
        ))
            .first['n'] as int?) ??
        0;
  }

  // ---- Number prefixes (app 1.4.2: the Hub gives them) ---------------------

  /// HUB, at a device's greeting: the prefix device [deviceNo] numbers its
  /// papers with from now on. The Hub's list is the truth; what the device
  /// says it uses ([reported]) is taken into the list only when no other
  /// device uses or used it (a device that comes from app 1.4.1, where
  /// each chose on its own) — otherwise the device is told the list's.
  Future<String> agreePrefix(int deviceNo, String? reported) =>
      _db.transaction((txn) async {
        final rows = await txn.query(
          'devices',
          columns: ['prefix'],
          where: 'device_no = ?',
          whereArgs: [deviceNo],
          limit: 1,
        );
        final listed =
            rows.isEmpty ? '' : (rows.first['prefix'] as String?) ?? '';
        if (reported == null || reported == listed) return listed;
        final String wanted;
        try {
          wanted = SyncRepository.normalizePrefix(reported);
        } on InvalidNumberPrefixException {
          return listed;
        }
        if (wanted == listed) return listed;
        if (await SyncRepository(txn).prefixUsedByOthers(wanted, deviceNo)) {
          return listed;
        }
        await txn.update(
          'devices',
          {'prefix': wanted},
          where: 'device_no = ?',
          whereArgs: [deviceNo],
        );
        return wanted;
      });

  /// HUB: device [deviceNo] asks to number its papers with [wanted]. Null
  /// when another device of the shop uses or used it (or it is no prefix
  /// at all); otherwise the prefix as it is now in the shop's list — the
  /// device takes it from the answer.
  Future<String?> changePrefix(int deviceNo, String wanted) =>
      _db.transaction((txn) async {
        final String prefix;
        try {
          prefix = SyncRepository.normalizePrefix(wanted);
        } on InvalidNumberPrefixException {
          return null;
        }
        final rows = await txn.query(
          'devices',
          columns: ['prefix', 'name'],
          where: 'device_no = ? AND is_hub = 0 AND revoked_at IS NULL',
          whereArgs: [deviceNo],
          limit: 1,
        );
        if (rows.isEmpty) return null;
        final before = (rows.first['prefix'] as String?) ?? '';
        if (before == prefix) return prefix;
        if (await SyncRepository(txn).prefixUsedByOthers(prefix, deviceNo)) {
          return null;
        }
        await txn.update(
          'devices',
          {'prefix': prefix},
          where: 'device_no = ?',
          whereArgs: [deviceNo],
        );
        await AuditRepository(txn).log(
          AuditAction.deviceIdentity,
          entityType: 'device',
          details: {
            'number_prefix': prefix,
            'number_prefix_before': before,
            'device_no': deviceNo,
            'name': rows.first['name'],
          },
        );
        return prefix;
      });

  // ---- A client ----------------------------------------------------------

  /// THIS DEVICE LEAVES ITS SHOP. It keeps everything it holds — the copy
  /// of the shop as it last saw it and its own sales — as a shop of one
  /// device, and goes on numbering where it was.
  ///
  /// WORK THE MAIN DEVICE HAS NOT ACKNOWLEDGED would never reach the shop
  /// once this device has left: with any, this throws
  /// [UnsentWorkException] unless [evenWithUnsent] — the owner's own
  /// decision, PIN and all, which the audit log then records with the
  /// number.
  Future<void> leaveShop({bool evenWithUnsent = false}) =>
      _db.transaction((txn) async {
        final identity = (await SyncRepository(txn).identity())!;
        if (identity.role != DeviceRole.client) {
          throw WrongDeviceRoleException(identity.role);
        }
        final unsent = await SyncRepository(txn).pendingUploads();
        if (!unsent.isEmpty && !evenWithUnsent) {
          throw UnsentWorkException(unsent);
        }
        await _standalone(txn);
        // The shop's users and its PIN stay on this phone (app 1.4.5): it
        // remembers to say so, and to offer "Reset users and PIN".
        await LeftShop.noteLeft(txn);
        if (!unsent.isEmpty) {
          await AuditRepository(txn).log(
            AuditAction.deviceUnsentLost,
            entityType: 'device',
            details: {
              'device_no': identity.deviceNo,
              'count': unsent.shown,
            },
          );
        }
        await AuditRepository(txn).log(
          AuditAction.deviceLeave,
          entityType: 'device',
          details: {'device_no': identity.deviceNo},
        );
      });

  /// HUB, at every visit of a device: what it says about itself.
  Future<void> noteVisit(
    int deviceNo, {
    String? name,
    String? prefix,
    String? appVersion,
    int? schemaVersion,
    String? address,
    DateTime? now,
  }) =>
      _db.transaction((txn) async {
        await txn.update(
          'sync_peers',
          {
            'last_seen_at':
                (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch,
            'last_address': ?address,
            'app_version': ?appVersion,
            'schema_version': ?schemaVersion,
          },
          where: 'device_no = ?',
          whereArgs: [deviceNo],
        );
        // Only what differs: the row is the shop's, and every change of it
        // travels to every device.
        final rows = await txn.query(
          'devices',
          columns: ['name', 'prefix', 'app_version', 'schema_version'],
          where: 'device_no = ?',
          whereArgs: [deviceNo],
          limit: 1,
        );
        if (rows.isEmpty) return;
        final changes = <String, Object?>{
          if (name != null && name != rows.first['name']) 'name': name,
          // The prefix the device numbers its papers with NOW (app 1.4.1):
          // what every device falls back on for a paper that carries none.
          if (prefix != null && prefix != ((rows.first['prefix'] as String?) ?? ''))
            'prefix': prefix,
          if (appVersion != null && appVersion != rows.first['app_version'])
            'app_version': appVersion,
          if (schemaVersion != null &&
              schemaVersion != rows.first['schema_version'])
            'schema_version': schemaVersion,
        };
        if (changes.isNotEmpty) {
          await txn.update(
            'devices',
            changes,
            where: 'device_no = ?',
            whereArgs: [deviceNo],
          );
        }
      });

  /// HUB: device [deviceNo] has everything up to line [seq] of the log.
  Future<void> notePulled(int deviceNo, int seq) => _db.rawUpdate(
        'UPDATE sync_peers SET pulled_seq = ? '
        'WHERE device_no = ? AND pulled_seq < ?',
        [seq, deviceNo, seq],
      );

  // ---- Inside ------------------------------------------------------------

  /// Back to a shop of one device. The rows of `devices` were this shop's
  /// and go (with the triggers standing still: nobody is left to tell).
  static Future<void> _standalone(Transaction txn, {int? codesTo}) async {
    await txn.update(
      'local_state',
      {
        'role': DeviceRole.standalone.db,
        'shop_id': null,
        'ro_mask': 0,
        // (What a distributor's phone did not hold it does not get any more
        // either: the screen says so first.)
        'field_copy': 0,
        'clock_offset_ms': 0,
        'paused': 1,
      },
      where: 'id = 1',
    );
    if (codesTo != null) {
      await txn.rawUpdate(
        'UPDATE voucher_codes SET reserved_device_id = ? '
        "WHERE status = 'AVAILABLE' AND reserved_device_id IS NOT ?",
        ['$codesTo', '$codesTo'],
      );
    }
    await txn.delete('devices');
    await txn.delete('sync_peers');
    await SyncStore(txn).clear();
    await txn.update('local_state', {'paused': 0}, where: 'id = 1');
    // The numbers this device may use are no longer bounded by its block.
    await txn.rawUpdate('UPDATE counters SET block_end = NULL');
    // Its own settings rows are its own again (they always were).
    await SyncRepository(txn).refreshLocalSettingKeys();
  }

  static Future<int> _schemaVersion(DatabaseExecutor db) async =>
      ((await db.rawQuery('PRAGMA user_version')).first.values.first as int?) ??
      0;

  static Future<void> _raiseNextDevice(DatabaseExecutor db, int next) async {
    final updated = await db.rawUpdate(
      'UPDATE counters SET value = ? WHERE name = ? AND value < ?',
      [next, nextDeviceCounter, next],
    );
    if (updated == 0) {
      await db.rawInsert(
        'INSERT OR IGNORE INTO counters (name, value) VALUES (?, ?)',
        [nextDeviceCounter, next],
      );
    }
  }

  /// The next device number: above every number this phone gave out and
  /// every number in `devices`.
  static Future<int> _takeNextDevice(DatabaseExecutor db) async {
    final stored = await db.query(
      'counters',
      columns: ['value'],
      where: 'name = ?',
      whereArgs: [nextDeviceCounter],
      limit: 1,
    );
    final top = (await db.rawQuery('SELECT MAX(device_no) AS n FROM devices'))
        .first['n'] as int?;
    var next = stored.isEmpty ? 1 : (stored.first['value'] as int?) ?? 1;
    if (top != null && top + 1 > next) next = top + 1;
    await _raiseNextDevice(db, next + 1);
    return next;
  }

  /// A number prefix no device of the shop uses: B for device 1, C for
  /// device 2… ("D7" style past the alphabet). The owner can change it on
  /// the device.
  static Future<String> _freePrefix(
    DatabaseExecutor db,
    int deviceNo,
    String hubPrefix,
  ) async {
    final used = {
      hubPrefix.toUpperCase(),
      for (final row in await db.query('devices', columns: ['prefix']))
        ((row['prefix'] as String?) ?? '').toUpperCase(),
    };
    const letters = 'BCDEFGHJKLMNPQRSTUVWXYZ';
    for (var i = deviceNo - 1; i < letters.length + deviceNo; i++) {
      final candidate = letters[i % letters.length];
      if (!used.contains(candidate)) return candidate;
    }
    final fallback = 'D$deviceNo';
    return fallback.length <= SyncRepository.maxPrefixLength &&
            !used.contains(fallback)
        ? fallback
        : '';
  }

  /// The settings rows of THIS device (device and printer scope) — what a
  /// device takes along when its data is replaced by a shop's.
  static Future<List<Map<String, Object?>>> ownSettingRows(
    DatabaseExecutor db,
  ) async {
    final keys = SettingsKeys.localKeys
        .where((key) => !SettingsKeys.notCarriedIntoAShop.contains(key))
        .toList();
    if (keys.isEmpty) return const [];
    return db.query(
      'settings',
      columns: ['key', 'value', 'updated_at'],
      where: 'key IN (${List.filled(keys.length, '?').join(', ')})',
      whereArgs: keys,
    );
  }

  /// Whether [table] may be written here — false on a client for every
  /// table the Hub owns in this version.
  static Future<bool> mayWrite(DatabaseExecutor db, String table) async {
    final rows = await db.query(
      'local_state',
      columns: ['ro_mask'],
      where: 'id = 1',
      limit: 1,
    );
    if (rows.isEmpty) return true;
    final number = SyncSchema.tableNo[table];
    if (number == null) return true;
    return (((rows.first['ro_mask'] as int?) ?? 0) >> number) & 1 == 0;
  }
}
