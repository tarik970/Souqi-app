import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../core/security/code_cipher.dart';
import '../../core/sync/link.dart';
import '../db/app_database.dart';
import '../db/sync_schema.dart';
import '../repositories/sync_repository.dart';
import 'code_leases.dart';
import 'correction_claims.dart';
import 'device_repository.dart';
import 'diagnostics.dart';
import 'field_copy.dart';
import 'hand_in.dart';
import 'hub_change.dart';
import 'payment_intents.dart';
import 'reconcile.dart';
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
    this.codeCipher,
    this.onReplaced,
    this.now = DateTime.now,
  });

  /// THIS MAIN DEVICE LEARNED THAT ANOTHER DEVICE IS THE MAIN DEVICE NOW
  /// (app 1.4.3, `hub_change.dart`): told so by that device (a higher
  /// epoch), or the device it was being moved to has taken over.
  final void Function()? onReplaced;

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

  /// The key the Hub's card codes are encrypted with (app 1.4.2): a device
  /// that was handed codes asks for their secrets, and only the Hub can
  /// read them. Null: this Hub hands out no secrets (no code is sold on
  /// another device).
  final CodeCipher? codeCipher;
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
    this.replaces,
    this.field,
  })  : _devices = DeviceRepository(db),
        _reader = SyncReader(db),
        _leases = CodeLeases(db),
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

  /// A pairing link whose new phone REPLACES this device (app 1.4.3,
  /// "Replace with a new phone"): `DeviceRepository.admit(replaces:)`.
  final int? replaces;

  /// A pairing link: whether the owner added the phone as a distributor's
  /// (asked once they have said yes).
  final bool? Function()? field;

  final DeviceRepository _devices;
  final SyncReader _reader;
  final CodeLeases _leases;
  final SyncReceiver _receiver;

  /// EPOCH + RECONCILE (app 1.4.3, `reconcile.dart`): whether the device at
  /// the other end must compare everything it holds with this device before
  /// it follows the log again, and that comparison while it runs.
  late final ReconcileHub _recon =
      ReconcileHub(db: db, receiver: _receiver, now: host.now);

  /// The line of the Hub's log up to which this session has looked whether
  /// the device needs card codes ([_topUp]).
  int _leasesSeenAt = -1;

  /// Whether the device was held (asked to give its cards back) when this
  /// session last looked: "cards again" is no row of any table, so it is
  /// seen here — on a connection that stays open for hours, too.
  bool? _wasHeld;

  bool _greeted = false;

  /// THE ANSWER TO THE GREETING HAS LEFT (app 1.4.5). [_greeted] is set
  /// while that answer is still being made (prefix, card codes to hand out —
  /// several database round trips, and the card key); a device waits for
  /// `helloOk` and nothing else, so "there is news" ([notify]) said in
  /// between made it hang up and connect again. News waits for this.
  bool _greetingSent = false;

  /// This connection is the HAND-IN of a removed device (app 1.4.3,
  /// `hand_in.dart`): its own work comes up and nothing else happens — no
  /// prefix, no cards, no rows down, no question but "retire".
  bool _handIn = false;

  /// …of a replaced old main device (app 1.4.4): it also hands over its
  /// card key and state (`givekey`).
  bool _formerMain = false;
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

  /// The Hub's log has grown to [head]: tell the device (once per head) —
  /// never before the answer to its greeting: that answer carries the head
  /// as it is then, and the device pulls up to whatever the log has grown
  /// to by its first pull, so nothing said too early is missed.
  Future<void> notify(int head) async {
    if (!_greetingSent || link.isClosed || head <= _notified) return;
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
            // Since app 1.4.3: which of the two is the older one is told by
            // this, not guessed from the app's version.
            'v': SyncProtocol.version,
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
        // (A phone that replaces a device: that device is removed now.)
        await _devices.completeAdmission(_admitted!);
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
      case SyncMessageType.ask:
        await _ask(message.json);
      case SyncMessageType.recon:
        await _reconcile(message.json);
      case SyncMessageType.ping:
        await link.send(SyncMessage.empty(SyncMessageType.pong));
      case SyncMessageType.pong:
        break;
      case SyncMessageType.echo:
        // "Are you there?" (the connection check, app 1.4.3): answered with
        // this device's clock, to a device that was greeted — to anybody
        // else it is said to nobody.
        if (_greeted) {
          await link.send(SyncEchoes.answerTo(message.json, host.now()));
        }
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
    if (request.follow != null) return _follow(request);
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
    // (A phone that replaces a device takes that device's place — asked
    // inside the adding.)
    if (!returning &&
        replaces == null &&
        await DeviceRepository.activeCount(db) >= maxDevices) {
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
        replaces: replaces,
        field: field?.call(),
      );
    } on ShopFullException {
      throw SyncRefusedException(SyncRefusal.full, {'max': maxDevices});
    }
    _admitted = grant.deviceNo;
    host.onDevicesChanged?.call();
    await link.send(SyncMessage.json(SyncMessageType.pairAccept, grant.toJson()));
  }

  /// A DEVICE OF THE SHOP FOLLOWS THIS NEW MAIN DEVICE over its code (app
  /// 1.4.3): the code's secret proved the phone is here; the owner says yes
  /// by name, as for a new device. It keeps its number, row and data — no
  /// copy is sent; its next greeting reconciles. Refused when the number is
  /// another device's here, or the device was removed.
  Future<void> _follow(PairRequest request) async {
    if (!await host.approve(request)) {
      throw const SyncRefusedException(SyncRefusal.declined);
    }
    final PairGrant grant;
    try {
      grant = await _devices.admitFollower(
        request,
        shopName: await host.shopName(),
        now: host.now(),
      );
    } on FollowRefusedException catch (refused) {
      throw SyncRefusedException(
        refused.why == 'shop' ? SyncRefusal.wrongShop : SyncRefusal.declined,
        {'follow': refused.why},
      );
    }
    _admitted = grant.deviceNo;
    // Nothing to undo when the link ends now: it is a device of the shop.
    _completed = true;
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
      final copy = await ShopCopy.make(
        db,
        path,
        factory: host.factory,
        forDevice: device,
      );
      // From here on the Hub keeps every line after the copy for it.
      await _devices.notePulled(device, copy.seq);
      await FieldCopy.gave(db, device, copy.view);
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
      // Which app it has is kept for the Devices page: "«Counter 2» needs
      // the update" (the device is known by its key, whatever it says).
      await SyncSkew.noteRefused(db, device, hello, now: host.now());
      host.onDevicesChanged?.call();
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
    // THE MAIN DEVICE CHANGES (app 1.4.3, `hub_change.dart`). One that knows
    // it was replaced serves nobody (a device it was moving to is named:
    // the device follows it); one being moved greets every device but takes
    // no work from any but the target (`_holdWhileMoving`: the connection
    // stays open, so the device is told where to go when the move is done)
    // — and the target greeting it again STILL A COUNTER ends the move.
    // (The target greeting it as the new main device — a higher epoch — is
    // the reconcile's to see, below.)
    final helloEpoch = hello['epoch'];
    // "I REPLACED YOU" said in so many words by a device of this shop (a
    // promote or a move) — whatever the two epochs: this one's may have
    // gone up on its own while it was away (a restore). Heard also when
    // this device knew already that it was replaced (app 1.4.4: a counter
    // of a newer epoch told it first) — now it knows by whom, for sure.
    final replacesMe = rows.first['revoked_at'] == null &&
        await HubChange.replacesMe(db, hello, identity.deviceNo);
    final replaced = await Reconcile.replaced(db);
    if (replaced != null && !replacesMe) {
      throw SyncRefusedException(
        SyncRefusal.stale,
        await HubChange.refusalDetails(db, identity.epoch),
      );
    }
    final moving = await HubChange.moving(db);
    final higher =
        replacesMe || helloEpoch is int && helloEpoch > identity.epoch;
    if (moving != null && !higher && moving == device) {
      await HubChange.cancelMove(db);
      host.onDevicesChanged?.call();
    }
    if (replacesMe) {
      await HubChange.noteReplacedBy(
        db,
        device,
        helloEpoch,
        address: peerAddress,
        port: hello['port'],
      );
      host.onReplaced?.call();
      host.onDevicesChanged?.call();
      throw SyncRefusedException(
        SyncRefusal.stale,
        await HubChange.refusalDetails(db, identity.epoch),
      );
    }
    if (rows.first['revoked_at'] != null) {
      // A REMOVED DEVICE HANDS IN WHAT IT NEVER SENT (app 1.4.3,
      // `hand_in.dart`) — once; then it is retired, and refused for good.
      final pushed = await HandInDesk.greet(
        db,
        device,
        hello['pushed'],
        deviceEpoch: hello['epoch'],
      );
      if (pushed == null) {
        // Retired. The last net: it still says which card codes it sold
        // and never uploaded (it cannot have any — but the shop must know
        // a card is gone whatever else went wrong).
        final sold = hello['sold'];
        if (sold is List && sold.isNotEmpty) {
          final late = await _leases.reportSold(device, sold);
          if (late.recorded > 0 || late.twice > 0) {
            host.onDevicesChanged?.call();
          }
        }
        // (With the line of its log the main device has everything up to:
        // the device tells from it whether anything of it is still out.)
        throw await HandInDesk.refusal(db, device);
      }
      _greeted = true;
      _handIn = true;
      // A REPLACED OLD MAIN DEVICE (app 1.4.4) is told what of its log is
      // not its to send: what the promoted device had pulled of it, and
      // what that device and this one wrote themselves.
      final former = await HandInDesk.formerMain(db, device);
      _formerMain = former != null;
      await _notePending(device, hello['pending']);
      host.onDevicesChanged?.call();
      final sync = SyncRepository(db);
      await link.send(
        SyncMessage.json(SyncMessageType.helloOk, {
          'time': host.now().toUtc().millisecondsSinceEpoch,
          'head': await sync.head(),
          'floor': await sync.floor(),
          'epoch': identity.epoch,
          'name': identity.deviceName,
          'app': host.appVersion,
          // "You were removed: send what you have, and nothing else
          // happens" — with how much of its log is here already.
          'handin': 1,
          'pushed': pushed,
          if (former != null) ...{
            'strike': former.cur,
            'strike_epoch': former.epoch,
            'skip': [former.by, identity.deviceNo],
          },
        }),
      );
      _greetingSent = true;
      return;
    }
    // THE EPOCH (app 1.4.3): a device that knows a NEWER main device is not
    // talked to (this one has been replaced, and has now heard of it); one
    // that knows an older one, or whose position this log no longer
    // reaches, reconciles before anything else.
    final bool reconcile;
    // A FIELD PHONE (app 2.0.7) is told that it is one, and gets no more —
    // also by a main device that never heard of it (a counter made the main
    // device with an old copy, a backup from before).
    if (hello['field'] == 1) await _devices.stillField(device);
    final view = await FieldView.of(db, device);
    try {
      reconcile = await _recon.greet(device, hello, identity, view: view);
    } on SyncRefusedException catch (refusal) {
      if (refusal.reason == SyncRefusal.stale && higher) {
        // REPLACED (app 1.4.3), told by a COUNTER of a newer epoch. App
        // 1.4.4: it says which device it follows and where (`main`,
        // `main_at`) — a device of this shop's list that is no counter of
        // this one: that one is the main device now, and this device
        // hands in to it. Otherwise it waits, frozen, for that device to
        // say so itself.
        final main = hello['main'];
        final at = hello['main_at'];
        if (main is int &&
            main != identity.deviceNo &&
            main != device &&
            await _knownDevice(main)) {
          await HubChange.noteReplacedBy(db, main, helloEpoch);
          if (at is String && at.isNotEmpty) {
            await SyncStore(db).write(HubChange.newHubAddressKey, at);
          }
        }
        host.onReplaced?.call();
      }
      host.onDevicesChanged?.call();
      rethrow;
    }
    await _devices.noteVisit(
      device,
      name: hello['name'] as String?,
      appVersion: hello['app'] as String?,
      schemaVersion: hello['schema'] as int?,
      address: peerAddress,
      now: host.now(),
    );
    // It speaks this version: "needs the update" is over.
    await SyncSkew.clear(db, device);
    // THE PREFIX IS THE HUB'S TO GIVE (app 1.4.2): the device numbers its
    // papers with what the answer says.
    final prefix =
        await _devices.agreePrefix(device, hello['prefix'] as String?);
    // What it was correcting and no longer is, is free again.
    final claims = hello['claims'];
    await CorrectionClaims.keepOnly(db, device, claims is List ? claims : const []);
    _greeted = true;
    await _notePending(device, hello['pending']);
    await _topUp(device, force: true);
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
        'prefix': prefix,
        if (await CodeLeases.isHeld(db, device)) 'recall': 1,
        if (reconcile) 'reconcile': 1,
        if (view != null) 'field': 1,
      }),
    );
    _greetingSent = true;
  }

  /// A device of this shop's list (any state).
  Future<bool> _knownDevice(int deviceNo) async => (await db.query(
        'devices',
        columns: ['id'],
        where: 'device_no = ?',
        whereArgs: [deviceNo],
        limit: 1,
      ))
          .isNotEmpty;

  /// One step of the device's reconcile (`reconcile.dart`).
  Future<void> _reconcile(Map<String, Object?> request) async {
    final device = peerDeviceNo;
    if (device == null || !_greeted || _handIn) {
      throw const SyncRefusedException(SyncRefusal.protocol);
    }
    // (A reconcile writes what the device brings: not during a move.)
    await _holdWhileMoving(device);
    final answer = await _recon.handle(device, request);
    final done = _recon.last;
    if (done != null) {
      _recon.last = null;
      // What it brought is in this database: what shows it reads again.
      if (done.written > 0) {
        host.onReceived?.call(
          device,
          PushResult(
            applied: true,
            to: 0,
            written: done.written,
            waiting: done.waiting,
            tables: done.tables,
          ),
        );
      }
      host.onDevicesChanged?.call();
    }
    await link.send(SyncMessage.json(SyncMessageType.reconAnswer, answer));
  }

  /// Hands the device card codes when it is short of them — at its
  /// greeting, after its own work arrived (it may have sold some), and
  /// before a pull when something that matters to it happened on the Hub
  /// since this session last looked (codes loaded or sold, a setting, a
  /// device). What it is handed goes down with the very next rows.
  Future<void> _topUp(int device, {bool force = false}) async {
    final head = await SyncRepository(db).head();
    // The owner gave this device cards again (or it did not leave after
    // all): that changes no row of the tables below.
    final held = await CodeLeases.isHeld(db, device);
    final givenAgain = _wasHeld == true && !held;
    _wasHeld = held;
    if (!force && !givenAgain) {
      if (head == _leasesSeenAt) return;
      final news = await db.rawQuery(
        'SELECT 1 FROM change_log WHERE seq > ? AND tbl IN (?, ?, ?, ?, ?) '
        'LIMIT 1',
        [
          _leasesSeenAt,
          SyncSchema.tableNo['voucher_codes'],
          SyncSchema.tableNo['voucher_batches'],
          SyncSchema.tableNo['products'],
          SyncSchema.tableNo['settings'],
          SyncSchema.tableNo['devices'],
        ],
      );
      if (news.isEmpty) {
        _leasesSeenAt = head;
        return;
      }
    }
    // A code this main device cannot read (one a counter gave back under
    // the key of a main device that never came back) is never handed out:
    // it waits in the locked pool for that key (app 1.4.3).
    final cipher = host.codeCipher;
    if (cipher != null) await HubChange.lockUnreadable(db, cipher);
    await _leases.topUp(device, now: host.now());
    _leasesSeenAt = await SyncRepository(db).head();
  }

  // ---- Questions ---------------------------------------------------------

  /// One question of the device's, answered from the database. A question
  /// this version does not know is answered "unknown", not refused: a
  /// newer app may ask more.
  Future<void> _ask(Map<String, Object?> ask) async {
    final device = peerDeviceNo;
    if (device == null || !_greeted) {
      throw const SyncRefusedException(SyncRefusal.protocol);
    }
    if (_handIn) {
      // A REMOVED DEVICE asks one thing (app 1.4.3): "I have sent
      // everything — retire me." Nothing else is answered — but a REPLACED
      // OLD MAIN DEVICE (app 1.4.4) first hands over its card key, pool and
      // main-device state (`givekey`), as a demoted one did.
      final at = ask['at'];
      final cursor = ask['cursor'];
      final Map<String, Object?> retired;
      if (ask['what'] == 'givekey' && _formerMain) {
        retired = await HubChange.receiveHandOver(
          db,
          host.codeCipher,
          device,
          ask,
        );
      } else {
        retired = ask['what'] == 'retire' && at is int
            ? await _receiver.retire(
                device,
                at: at,
                cursor: cursor is int ? cursor : 0,
              )
            : const <String, Object?>{'ok': 0, 'why': 'removed'};
      }
      if (retired['ok'] == 1) host.onDevicesChanged?.call();
      await link.send(
        SyncMessage.json(SyncMessageType.answer, {'id': ask['id'], ...retired}),
      );
      return;
    }
    final active = await db.query(
      'devices',
      columns: ['id'],
      where: 'device_no = ? AND revoked_at IS NULL',
      whereArgs: [device],
      limit: 1,
    );
    if (active.isEmpty) throw const SyncRefusedException(SyncRefusal.revoked);
    final Map<String, Object?> answer;
    switch (ask['what']) {
      case 'codes':
        final cipher = host.codeCipher;
        final wanted = ask['codes'];
        answer = {
          'ok': 1,
          'codes': cipher == null || wanted is! List
              ? const <String, String>{}
              : await _leases.secrets(
                  device,
                  [for (final uuid in wanted) if (uuid is String) uuid],
                  cipher,
                ),
        };
      case 'prefix':
        final granted =
            await _devices.changePrefix(device, '${ask['prefix'] ?? ''}');
        answer = granted == null
            ? {'ok': 0, 'why': 'taken'}
            : {'ok': 1, 'prefix': granted};
        if (granted != null) host.onDevicesChanged?.call();
      case 'claim':
        answer = await CorrectionClaims.grant(
          db,
          device,
          '${ask['kind']}',
          '${ask['uuid']}',
        );
      case 'pay':
        // The device is about to take a customer's payment (app 1.4.6):
        // what they owe NOW, without what others have just announced.
        answer = await PaymentIntents.answer(db, device, ask, now: host.now());
      case 'xfer':
        // The device is about to receive or cancel a transfer (app 2.0.2):
        // it takes everything the main device has — the papers about the
        // transfer among it — and looks itself.
        answer = {'ok': 1};
      case 'hold':
        // The device is about to leave the shop (or did not, after all):
        // it gives its cards back and is handed none meanwhile.
        await _leases.setHold(device, on: ask['on'] == 1, byDevice: true);
        answer = {'ok': 1};
      case 'release':
        await CorrectionClaims.release(
          db,
          device,
          '${ask['kind']}',
          '${ask['uuid']}',
        );
        answer = {'ok': 1};
      // THE MAIN DEVICE CHANGES (app 1.4.3, `hub_change.dart`).
      case 'handover':
        // The device this one is being moved to has everything and asks
        // for what is the main device's alone: the card key, the pool, the
        // main-device state, the peers' keys.
        final cipher = host.codeCipher;
        answer = await HubChange.moving(db) == device && cipher != null
            ? await HubChange.handOverPayload(db, cipher, deletes: true)
            : const {'ok': 0, 'why': 'moving'};
      case 'moved':
        // …and has made itself the main device.
        answer = await HubChange.moved(
          db,
          device,
          ask['epoch'],
          address: peerAddress,
          port: ask['port'],
        );
        if (answer['ok'] == 1) host.onReplaced?.call();
      case 'givekey':
        // An old main device that came back as a counter hands over its
        // card key, pool and state.
        answer = await HubChange.receiveHandOver(
          db,
          host.codeCipher,
          device,
          ask,
        );
        if (answer['ok'] == 1) host.onDevicesChanged?.call();
      default:
        answer = {'ok': 0, 'why': 'unknown'};
    }
    await link.send(
      SyncMessage.json(SyncMessageType.answer, {
        'id': ask['id'],
        // Where the Hub's log is now: the device takes everything up to
        // here before it acts on the answer.
        'head': await SyncRepository(db).head(),
        ...answer,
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
    await _holdWhileMoving(device);
    // Refused (revoked) for a device removed while it was connected: what
    // it sent before stays, and the rest comes in at its next connection —
    // the hand-in (app 1.4.3).
    final result = await _receiver.receive(
      device,
      // (Before its reconcile is done, what the device had "seen of the
      // log" is a position in another log: `ReconcileHub.adapt`.)
      await _recon.adapt(PushBatch.fromJson(push)),
      handIn: _handIn,
    );
    if (result.applied) {
      if (!_handIn &&
          (result.tables.contains('voucher_codes') ||
              result.tables.contains('invoices'))) {
        await _topUp(device, force: true);
      }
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
    // A position in another log, or one this log no longer reaches: the
    // device reconciles first (app 1.4.3) — it is told at its greeting, and
    // again here should it ask all the same.
    if (_recon.pending != null) {
      throw SyncRefusedException(
        SyncRefusal.behind,
        {'floor': await SyncRepository(db).floor()},
      );
    }
    // THE OWNER CHANGED WHAT THIS DEVICE HOLDS while it was connected (a
    // field phone now, or not any more, or of another place): it greets
    // again, and the two compare.
    final view = await FieldView.of(db, device);
    if ((view?.signature ?? FieldCopy.wholeShop) !=
        await FieldCopy.given(db, device)) {
      throw const SyncLinkClosed('view');
    }
    // "Everything after N" also says: everything up to N is in.
    await _devices.notePulled(device, after);
    // It asks for news only when everything it sent was answered: from
    // here on it knows what of its work this device has.
    await CorrectionClaims.noteSure(db, device);
    await _notePending(device, pull['pending']);
    await _topUp(device);
    final SyncBatch batch;
    try {
      batch = await _reader.read(
        after: after,
        // Not sent back what it sent itself.
        forDevice: device,
        view: view,
        limit: limit == null || limit < 1 || limit > SyncReader.defaultLimit
            ? SyncReader.defaultLimit
            : limit,
      );
    } on SyncLogCutException catch (cut) {
      throw SyncRefusedException(SyncRefusal.behind, {'floor': cut.floor});
    }
    _notified = batch.head;
    await link.send(
      SyncMessage.json(SyncMessageType.rows, {
        ...batch.toJson(),
        // The owner took this device's cards back: it returns what it has
        // not sold (said with every answer until it is given cards again).
        if (await CodeLeases.isHeld(db, device)) 'recall': 1,
        // The main device is being moved to this device (app 1.4.3): it
        // asks for the hand-over once it has everything.
        if (await HubChange.moving(db) == device) 'move': 1,
      }),
    );
  }

  /// How often a device's work that waits for a move looks again.
  static const Duration holdEvery = Duration(milliseconds: 200);

  /// THE MAIN DEVICE IS BEING MOVED (app 1.4.3): the work of any device but
  /// the target waits, its connection open — this device takes no work
  /// meanwhile. The move done, the device is told where the main device is
  /// now over this very connection ([tellReplaced]: it follows without a
  /// code); the move cancelled, the work is taken here as always.
  Future<void> _holdWhileMoving(int device) async {
    while (true) {
      if (link.isClosed) throw const SyncLinkClosed('moved');
      final identity = await SyncRepository(db).identity();
      if (identity == null || identity.role != DeviceRole.hub) {
        throw const SyncRefusedException(SyncRefusal.notHub);
      }
      if (await Reconcile.replaced(db) != null) {
        throw SyncRefusedException(
          SyncRefusal.stale,
          await HubChange.refusalDetails(db, identity.epoch),
        );
      }
      final moving = await HubChange.moving(db);
      if (moving == null || moving == device) return;
      await Future<void>.delayed(holdEvery);
    }
  }

  /// THIS MAIN DEVICE WAS REPLACED (app 1.4.3): the device at the other end
  /// is told so — with the device it follows from now on when this one
  /// moved there ([details] of `HubChange.refusalDetails`) — and the
  /// connection ends.
  Future<void> tellReplaced(Map<String, Object?> details) async {
    if (link.isClosed || isPairing) return;
    await _refuse(SyncRefusal.stale, details);
    await link.close();
  }
}
