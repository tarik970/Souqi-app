import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../core/sync/link.dart';
import '../db/app_database.dart';
import '../db/sync_schema.dart';
import '../repositories/sync_repository.dart';
import 'device_repository.dart';
import 'shop_copy.dart';
import 'sync_outbox.dart';
import 'sync_protocol.dart';
import 'sync_reader.dart';
import 'sync_receiver.dart';
import 'sync_store.dart';

/// What a [HubSession] needs from the app around it.
class HubHost {
  const HubHost({
    required this.appVersion,
    required this.factory,
    required this.workDir,
    required this.maxDevices,
    required this.shopName,
    required this.approve,
    this.onDevicesChanged,
    this.onReceived,
    this.now = DateTime.now,
  });

  final String appVersion;
  final DatabaseFactory factory;

  /// Where the copy of the shop for a joining device is written.
  final Future<Directory> Function() workDir;

  /// How many devices the Hub's licence allows, asked when one is added.
  final Future<int> Function() maxDevices;
  final Future<String> Function() shopName;

  /// The owner's answer to "add this device?" — on the Hub's own screen.
  final Future<bool> Function(PairRequest request) approve;

  /// A device was added, completed, or seen.
  final void Function()? onDevicesChanged;

  /// Rows of another device were written into this database (app 1.4b):
  /// what shows them must read again.
  final void Function(int deviceNo, PushResult result)? onReceived;
  final DateTime Function() now;
}

/// THE HUB'S SIDE OF ONE CONNECTION.
///
/// Two kinds of connection reach a Hub, and the transport below says which
/// (`NoiseLinkKind`): a SESSION, opened with the static key of a device the
/// Hub already knows ([peerDeviceNo] is that device), and a PAIRING link,
/// opened with the one-time secret of the QR code the Hub is showing
/// ([peerDeviceNo] is null) — on which a new device asks to be added and
/// takes its first copy of the shop.
///
/// Everything a device may ask is answered from the database; the session
/// holds no state a dropped connection could leave half-done — except the
/// ADDING of a device, which is undone when the link ends before the new
/// device has said that its copy is in place.
class HubSession {
  HubSession({
    required this.db,
    required this.link,
    required this.host,
    this.peerDeviceNo,
    this.peerAddress,
    this.onPaired,
  })  : _devices = DeviceRepository(db),
        _reader = SyncReader(db),
        _receiver = SyncReceiver(db, now: host.now);

  final Database db;
  final SyncLink link;
  final HubHost host;

  /// The device at the other end of a session; null on a pairing link.
  final int? peerDeviceNo;
  final String? peerAddress;

  /// A pairing link: the new device has said that its copy of the shop is
  /// in place — from here on it is a device of the shop, whatever becomes
  /// of this connection.
  final void Function()? onPaired;

  final DeviceRepository _devices;
  final SyncReader _reader;
  final SyncReceiver _receiver;

  bool _greeted = false;
  int? _admitted;
  bool _completed = false;
  int _notified = -1;

  /// The device this connection serves once it is known (a session's peer,
  /// or the device just added on a pairing link).
  int? get deviceNo => peerDeviceNo ?? _admitted;

  bool get isPairing => peerDeviceNo == null;

  /// Serves the link until it ends.
  Future<void> run() async {
    try {
      await for (final message in link.messages) {
        try {
          await _handle(message);
        } on SyncLinkClosed {
          break;
        } on SyncRefusedException catch (refusal) {
          await _refuse(refusal.reason, refusal.details);
          break;
        } on FormatException {
          await _refuse(SyncRefusal.protocol);
          break;
        }
      }
    } finally {
      final admitted = _admitted;
      if (admitted != null && !_completed) {
        // The new device never said its copy is in place.
        await _devices.cancelAdmission(admitted);
        host.onDevicesChanged?.call();
      }
      await link.close();
    }
  }

  /// The Hub's log has grown to [head]: tell the device (once per head).
  Future<void> notify(int head) async {
    if (!_greeted || link.isClosed || head <= _notified) return;
    _notified = head;
    try {
      await link.send(
        SyncMessage.json(SyncMessageType.notify, {'head': head}),
      );
    } on SyncLinkClosed {
      // The run loop sees the end of the link.
    }
  }

  Future<void> _refuse(
    SyncRefusal reason, [
    Map<String, Object?> details = const {},
  ]) async {
    try {
      await link.send(
        SyncMessage.json(
          isPairing && _admitted == null
              ? SyncMessageType.pairRefuse
              : SyncMessageType.refused,
          {
            'reason': reason.name,
            'app': host.appVersion,
            'schema': AppDatabase.schemaVersion,
            ...details,
          },
        ),
      );
    } on SyncLinkClosed {
      // Nobody is left to tell.
    }
  }

  Future<void> _handle(SyncMessage message) async {
    switch (message.type) {
      case SyncMessageType.pairRequest:
        await _pair(PairRequest.fromJson(message.json));
      case SyncMessageType.pairDone:
        if (_admitted == null) {
          throw const SyncRefusedException(SyncRefusal.protocol);
        }
        _completed = true;
        onPaired?.call();
        host.onDevicesChanged?.call();
        await link.send(SyncMessage.empty(SyncMessageType.bye));
      case SyncMessageType.snapshotRequest:
        await _sendCopy();
      case SyncMessageType.hello:
        await _hello(message.json);
      case SyncMessageType.pull:
        await _pull(message.json);
      case SyncMessageType.push:
        await _push(message.json);
      case SyncMessageType.ping:
        await link.send(SyncMessage.empty(SyncMessageType.pong));
      case SyncMessageType.pong:
        break;
      case SyncMessageType.bye:
        await link.close();
      default:
        // A kind a newer app knows: not for this one.
        throw const SyncRefusedException(SyncRefusal.protocol);
    }
  }

  // ---- Adding a device ---------------------------------------------------

  Future<void> _pair(PairRequest request) async {
    if (!isPairing || _admitted != null) {
      throw const SyncRefusedException(SyncRefusal.protocol);
    }
    final identity = await SyncRepository(db).identity();
    if (identity == null || identity.role != DeviceRole.hub) {
      throw const SyncRefusedException(SyncRefusal.notHub);
    }
    if (request.protocol != SyncProtocol.version ||
        request.schemaVersion != AppDatabase.schemaVersion) {
      throw const SyncRefusedException(SyncRefusal.version);
    }
    final maxDevices = await host.maxDevices();
    // Asked before the owner is: no point in a question whose yes cannot
    // be kept. (Asked again inside the adding itself.)
    final returning = (await db.query(
      'devices',
      columns: ['id'],
      where: 'install_id = ? AND is_hub = 0 AND revoked_at IS NULL',
      whereArgs: [request.installId],
      limit: 1,
    ))
        .isNotEmpty;
    if (!returning && await DeviceRepository.activeCount(db) >= maxDevices) {
      throw SyncRefusedException(SyncRefusal.full, {'max': maxDevices});
    }
    if (!await host.approve(request)) {
      throw const SyncRefusedException(SyncRefusal.declined);
    }
    final PairGrant grant;
    try {
      grant = await _devices.admit(
        request,
        maxDevices: maxDevices,
        shopName: await host.shopName(),
        now: host.now(),
      );
    } on ShopFullException {
      throw SyncRefusedException(SyncRefusal.full, {'max': maxDevices});
    }
    _admitted = grant.deviceNo;
    host.onDevicesChanged?.call();
    await link.send(SyncMessage.json(SyncMessageType.pairAccept, grant.toJson()));
  }

  /// The whole shop as one file, then the line of the log it stands at.
  Future<void> _sendCopy() async {
    final device = deviceNo;
    if (device == null) throw const SyncRefusedException(SyncRefusal.protocol);
    final dir = await host.workDir();
    await dir.create(recursive: true);
    final path = p.join(dir.path, 'shop-copy-$device.db');
    try {
      final copy = await ShopCopy.make(db, path, factory: host.factory);
      // From here on the Hub keeps every line after the copy for it.
      await _devices.notePulled(device, copy.seq);
      await link.send(
        SyncMessage.json(SyncMessageType.snapshotBegin, copy.toJson()),
      );
      await for (final chunk in ShopCopy.chunks(File(path))) {
        await link.send(SyncMessage(SyncMessageType.snapshotChunk, chunk));
      }
      await link.send(SyncMessage.empty(SyncMessageType.snapshotEnd));
    } finally {
      for (final suffix in const ['', '-journal', '-wal', '-shm']) {
        final file = File('$path$suffix');
        if (await file.exists()) {
          try {
            await file.delete();
          } on FileSystemException {
            // The app's own temporary folder; swept at the next start.
          }
        }
      }
    }
  }

  // ---- A session ---------------------------------------------------------

  Future<void> _hello(Map<String, Object?> hello) async {
    final device = peerDeviceNo;
    if (device == null) throw const SyncRefusedException(SyncRefusal.protocol);
    final identity = await SyncRepository(db).identity();
    if (identity == null || identity.role != DeviceRole.hub) {
      throw const SyncRefusedException(SyncRefusal.notHub);
    }
    if (hello['v'] != SyncProtocol.version ||
        hello['schema'] != AppDatabase.schemaVersion) {
      throw const SyncRefusedException(SyncRefusal.version);
    }
    if (hello['shop'] != SyncSchema.uuidText(identity.shopId)) {
      throw const SyncRefusedException(SyncRefusal.wrongShop);
    }
    final rows = await db.query(
      'devices',
      columns: ['revoked_at'],
      where: 'device_no = ? AND is_hub = 0',
      whereArgs: [device],
      limit: 1,
    );
    if (rows.isEmpty || hello['no'] != device) {
      throw const SyncRefusedException(SyncRefusal.unknownDevice);
    }
    if (rows.first['revoked_at'] != null) {
      throw const SyncRefusedException(SyncRefusal.revoked);
    }
    await _devices.noteVisit(
      device,
      name: hello['name'] as String?,
      prefix: hello['prefix'] as String?,
      appVersion: hello['app'] as String?,
      schemaVersion: hello['schema'] as int?,
      address: peerAddress,
      now: host.now(),
    );
    _greeted = true;
    await _notePending(device, hello['pending']);
    host.onDevicesChanged?.call();
    final sync = SyncRepository(db);
    final peer = await db.query(
      'sync_peers',
      columns: ['pushed_seq'],
      where: 'device_no = ?',
      whereArgs: [device],
      limit: 1,
    );
    await link.send(
      SyncMessage.json(SyncMessageType.helloOk, {
        'time': host.now().toUtc().millisecondsSinceEpoch,
        'head': await sync.head(),
        'floor': await sync.floor(),
        'epoch': identity.epoch,
        'name': identity.deviceName,
        'app': host.appVersion,
        // How much of the device's own log the Hub has: the device goes on
        // from there, whatever it remembers itself (the answer to its last
        // batch may never have arrived).
        'pushed': peer.isEmpty ? 0 : (peer.first['pushed_seq'] as int?) ?? 0,
      }),
    );
  }

  /// What the device says it has not sent yet.
  Future<void> _notePending(int device, Object? pending) async {
    if (pending is! int) return;
    final store = SyncStore(db);
    final key = SyncStore.deviceKey(device, SyncStore.devicePending);
    if (await store.read(key) != pending) await store.write(key, pending);
  }

  /// A batch of the device's own work.
  Future<void> _push(Map<String, Object?> push) async {
    final device = peerDeviceNo;
    if (device == null || !_greeted) {
      throw const SyncRefusedException(SyncRefusal.protocol);
    }
    // Refused (revoked) for a device removed while it was connected: what
    // it sent before stays, nothing more is taken.
    final result = await _receiver.receive(device, PushBatch.fromJson(push));
    if (result.applied) {
      host.onReceived?.call(device, result);
      host.onDevicesChanged?.call();
    }
    await link.send(
      SyncMessage.json(SyncMessageType.pushAck, {
        'to': result.to,
        'ok': result.applied ? 1 : 0,
        'waiting': result.waiting,
      }),
    );
  }

  Future<void> _pull(Map<String, Object?> pull) async {
    final device = peerDeviceNo;
    if (device == null || !_greeted) {
      throw const SyncRefusedException(SyncRefusal.protocol);
    }
    // A device removed while it was connected gets nothing more.
    final active = await db.query(
      'devices',
      columns: ['id'],
      where: 'device_no = ? AND revoked_at IS NULL',
      whereArgs: [device],
      limit: 1,
    );
    if (active.isEmpty) throw const SyncRefusedException(SyncRefusal.revoked);
    final after = pull['after']! as int;
    final limit = pull['max'] as int?;
    // "Everything after N" also says: everything up to N is in.
    await _devices.notePulled(device, after);
    await _notePending(device, pull['pending']);
    final SyncBatch batch;
    try {
      batch = await _reader.read(
        after: after,
        // Not sent back what it sent itself.
        forDevice: device,
        limit: limit == null || limit < 1 || limit > SyncReader.defaultLimit
            ? SyncReader.defaultLimit
            : limit,
      );
    } on SyncLogCutException catch (cut) {
      throw SyncRefusedException(SyncRefusal.behind, {'floor': cut.floor});
    }
    _notified = batch.head;
    await link.send(SyncMessage.json(SyncMessageType.rows, batch.toJson()));
  }
}
