import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show SimpleKeyPair;
import 'package:sqflite/sqflite.dart';

import '../../core/security/code_cipher.dart';
import '../../core/sync/byte_pipe.dart';
import '../../core/sync/discovery.dart';
import '../../core/sync/lan.dart';
import '../../core/sync/link.dart';
import '../../core/sync/noise.dart';
import '../../core/sync/noise_link.dart';
import '../../core/sync/pairing_code.dart';
import '../../core/sync/sync_keys.dart';
import '../../core/sync/sync_platform.dart';
import '../../core/utils/shop_clock.dart';
import '../db/sync_schema.dart';
import '../repositories/sync_repository.dart';
import 'client_session.dart';
import 'code_key_import.dart';
import 'code_leases.dart';
import 'correction_claims.dart';
import 'device_repository.dart';
import 'diagnostics.dart';
import 'field_copy.dart' show FieldPhone;
import 'hub_change.dart';
import 'hub_session.dart';
import 'reconcile.dart';
import 'sync_applier.dart';
import 'sync_outbox.dart';
import 'sync_protocol.dart';
import 'sync_store.dart';

/// What both ends of a connection must agree on before a byte is trusted
/// (the Noise prologue): a link of another version, or of another shop,
/// fails its handshake.
abstract final class SyncWire {
  static List<int> get pairingPrologue => utf8.encode('souqi-pair-1');

  static List<int> sessionPrologue(Uint8List shopId) =>
      [...utf8.encode('souqi-sync-1:'), ...shopId];
}

/// Where the sync of this device stands.
enum SyncPhase {
  /// Not running (a device on its own, or stopped).
  off,

  /// CLIENT: looking for the Hub on the Wi-Fi.
  searching,

  /// CLIENT: the Hub answered; proving who is who.
  connecting,

  /// CLIENT: rows are arriving.
  syncing,

  /// CLIENT: connected, and it has everything. HUB: listening.
  upToDate,

  /// CLIENT: the Hub is not reachable now; tried again by itself. HUB: no
  /// Wi-Fi address to listen on.
  offline,

  /// It cannot go on by itself: [SyncStatus.problem] says why.
  problem,
}

/// Why the sync of a client stopped until somebody does something.
enum SyncProblem {
  /// The owner removed this device from the shop.
  removed,

  /// The Hub does not know this device (it was set up again, or it shares
  /// another shop now).
  notKnown,

  /// This app and the Hub's are too far apart: update the older one.
  updateNeeded;

  // (Until app 1.4.2 also `behind`: "away for so long that the Hub no
  // longer has the changes it missed — join again". Since 1.4.3 such a
  // device RECONCILES at its next greeting (`reconcile.dart`) and goes on
  // by itself; a `behind` written by 1.4.2 parses as no problem.)

  static SyncProblem? parse(String? name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }
}

class SyncStatus {
  const SyncStatus({
    this.role = DeviceRole.standalone,
    this.phase = SyncPhase.off,
    this.problem,
    this.hubName = '',
    this.hubAddress = '',
    this.lastSyncAt,
    this.waiting = 0,
    this.pending = 0,
    this.addresses = const [],
    this.port = 0,
    this.connected = 0,
    this.pairingOpen = false,
    this.revision = 0,
    this.checking = false,
  });

  /// CLIENT (app 1.4.3): it is comparing everything it holds with the main
  /// device (`reconcile.dart`) — and selling all the while.
  final bool checking;

  final DeviceRole role;
  final SyncPhase phase;
  final SyncProblem? problem;

  /// CLIENT: the Hub's name and where it was last reached.
  final String hubName;
  final String hubAddress;

  /// CLIENT: when it last had everything the Hub has.
  final DateTime? lastSyncAt;

  /// CLIENT: rows of the Hub that could not be written yet.
  final int waiting;

  /// CLIENT (app 1.4b): what this device has made and the Hub has not
  /// acknowledged yet — sales, payments, expenses… counted as the cashier
  /// would count them (`PendingUploads.shown`). 0 = everything is on the
  /// main device.
  final int pending;

  /// HUB: where it listens.
  final List<String> addresses;
  final int port;

  /// HUB: devices connected now.
  final int connected;

  /// HUB: a code for adding a device is open.
  final bool pairingOpen;

  /// HUB: goes up whenever the device list may have changed.
  final int revision;

  bool get isConnected =>
      phase == SyncPhase.syncing || phase == SyncPhase.upToDate;

  SyncStatus copyWith({
    SyncPhase? phase,
    SyncProblem? problem,
    bool clearProblem = false,
    String? hubName,
    String? hubAddress,
    DateTime? lastSyncAt,
    int? waiting,
    int? pending,
    List<String>? addresses,
    int? port,
    int? connected,
    bool? pairingOpen,
    int? revision,
    bool? checking,
  }) =>
      SyncStatus(
        checking: checking ?? this.checking,
        role: role,
        phase: phase ?? this.phase,
        problem: clearProblem ? null : problem ?? this.problem,
        hubName: hubName ?? this.hubName,
        hubAddress: hubAddress ?? this.hubAddress,
        lastSyncAt: lastSyncAt ?? this.lastSyncAt,
        waiting: waiting ?? this.waiting,
        pending: pending ?? this.pending,
        addresses: addresses ?? this.addresses,
        port: port ?? this.port,
        connected: connected ?? this.connected,
        pairingOpen: pairingOpen ?? this.pairingOpen,
        revision: revision ?? this.revision,
      );
}

/// THE SYNC OF A RUNNING APP — one of the two below, for as long as the
/// app's scope lives. A device on its own has none: no socket is opened,
/// nothing is announced, nothing listens.
abstract class SyncRuntime {
  SyncRuntime(SyncStatus first) : _status = first;

  SyncStatus _status;
  final StreamController<SyncStatus> _changes =
      StreamController<SyncStatus>.broadcast();
  bool _stopped = false;

  SyncStatus get status => _status;
  Stream<SyncStatus> get changes => _changes.stream;
  bool get isStopped => _stopped;

  void _set(SyncStatus next) {
    _status = next;
    if (!_changes.isClosed) _changes.add(next);
  }

  Future<void> start();

  /// Closes every connection and listener. Safe to call twice.
  Future<void> stop();
}

/// The texts of the Hub's notification (Android keeps the Hub reachable
/// with the screen off only while a notification says so).
class HubNotice {
  const HubNotice({
    required this.title,
    required this.text,
    required this.channelName,
  });

  final String title;
  final String text;
  final String channelName;
}

/// An open offer to add a device: what the QR code and the typed code say.
class OpenPairing {
  OpenPairing(this.offer, this.expiresAt, {this.replaces});

  final PairingOffer offer;
  final DateTime expiresAt;

  /// The phone that takes this code REPLACES that device (app 1.4.3).
  final int? replaces;

  /// The owner's answer to the phone that asked: it is a distributor's
  /// phone (app 2.0.7). Null = not said: what the device was before.
  bool? field;

  /// A device has opened a connection with it: it serves no second one.
  bool used = false;

  /// WHAT BECAME OF THAT DEVICE, once its connection has said so: true =
  /// it was added and has confirmed that its copy of the shop is in place;
  /// false = its connection ended without that (it asked for nothing, the
  /// owner said no, the shop is full, the copy never arrived — an adding
  /// is taken back by then). Null while that is still open. The page that
  /// shows the code reads this; it must not guess from the device list,
  /// which other devices change too.
  bool? added;
}

/// THE HUB'S SIDE: listens on this device's private addresses, lets in the
/// devices of the shop (each proves itself with the key it was added with)
/// and — while the owner has a code open — one new device.
class HubRuntime extends SyncRuntime {
  HubRuntime({
    required this.db,
    required this.keys,
    required this.platform,
    required this.appVersion,
    required this.factory,
    required this.workDir,
    required this.maxDevices,
    required this.shopName,
    this.notice,
    this.onReceived,
    this.codeCipher,
    this.port = defaultSyncPort,
    this.now = DateTime.now,
    this.pollEvery = const Duration(seconds: 1),
    this.refreshEvery = const Duration(seconds: 15),
    this.onRoleChanged,
    this.formerHubEvery = const Duration(seconds: 60),
  }) : super(const SyncStatus(role: DeviceRole.hub));

  /// THIS DEVICE IS NO LONGER THE MAIN DEVICE (app 1.4.3): it moved to
  /// another device and is a counter now — the app starts again as one.
  final void Function()? onRoleChanged;

  /// How often a promoted main device tries to tell the main device it
  /// replaced (`HubChange.tellFormerHub`) while that one has not come back.
  final Duration formerHubEvery;

  final Database db;
  final SyncKeyStore keys;
  final SyncPlatform platform;
  final String appVersion;
  final DatabaseFactory factory;
  final Future<Directory> Function() workDir;
  final Future<int> Function() maxDevices;
  final Future<String> Function() shopName;
  final HubNotice? notice;

  /// Rows of another device were written into these tables (app 1.4b):
  /// the screens showing them reload.
  final void Function(Set<String> tables)? onReceived;

  /// The key of this device's card codes (app 1.4.2): what a device that
  /// was handed codes is told their secrets with.
  final CodeCipher? codeCipher;
  final int port;
  final DateTime Function() now;
  final Duration pollEvery;
  final Duration refreshEvery;

  /// The owner's answer to "add this device?": set by the screen that shows
  /// the code, for as long as it is on screen. Nobody there = no.
  Future<bool> Function(PairRequest request)? approver;

  /// How long a code for adding a device is good for.
  static const Duration pairingValidFor = Duration(minutes: 5);

  /// A caller that fails the handshake this often is not answered for
  /// [lockOut] (guessing a pairing code must not be cheap).
  static const int failuresAllowed = 3;
  static const Duration lockOut = Duration(seconds: 30);

  LanServer? _server;
  StreamSubscription<Socket>? _accepting;
  Timer? _poll;
  Timer? _refresh;
  NoiseKeyPair? _static;
  Uint8List? _shopId;
  OpenPairing? _pairing;
  int _head = -1;
  String? _announced;
  final Map<HubSession, SyncLink> _sessions = {};
  final Map<String, (int, DateTime?)> _failures = {};

  late final HubHost _host = HubHost(
    appVersion: appVersion,
    factory: factory,
    workDir: workDir,
    maxDevices: maxDevices,
    shopName: shopName,
    approve: (request) async => await approver?.call(request) ?? false,
    onDevicesChanged: _devicesChanged,
    onReceived: (device, result) {
      if (result.tables.isNotEmpty) onReceived?.call(result.tables);
    },
    codeCipher: codeCipher,
    onReplaced: () => unawaited(_replacedNow()),
    now: now,
  );

  OpenPairing? get pairing {
    final open = _pairing;
    if (open == null) return null;
    if (open.used || !now().isBefore(open.expiresAt)) return null;
    return open;
  }

  @override
  Future<void> start() async {
    if (_stopped || _server != null) return;
    final identity = await SyncRepository(db).identity();
    if (identity == null || identity.role != DeviceRole.hub) return;
    _shopId = identity.shopId;
    _static = await NoiseKeyPair.fromSimpleKeyPair(await keys.deviceKeyPair());
    final wanted =
        await SyncStore(db).readInt(SyncStore.hubPort, orElse: port);
    final server = await LanServer.start(
      port: wanted,
      addresses: _ownAddresses,
    );
    if (_stopped) {
      await server.close();
      return;
    }
    _server = server;
    _accepting = server.connections.listen(_onSocket);
    _refresh = Timer.periodic(refreshEvery, (_) => unawaited(_refreshNow()));
    _poll = Timer.periodic(pollEvery, (_) => unawaited(_tellNews()));
    // THE MAIN DEVICE CHANGES (app 1.4.3, `hub_change.dart`): a card key
    // import a crash interrupted is finished; the main device this one
    // replaced is told so whenever it can be reached; one that learned
    // before this start that it was replaced acts on it.
    final cipher = codeCipher;
    if (cipher != null) {
      try {
        await CodeKeyImport(db, cipher).resume();
      } on Object {
        // Tried again at the next start; sales read either key meanwhile.
      }
    }
    _former = Timer.periodic(
      formerHubEvery,
      (_) => unawaited(_tellFormerHub()),
    );
    unawaited(_tellFormerHub());
    unawaited(_replacedNow());
    // THE NOTIFICATION THAT KEEPS THE HUB REACHABLE COMES FIRST (app 1.4.6):
    // the announcement on the Wi-Fi waits for Android's answer, and a phone
    // that does not give one left the Hub listening with nothing to keep it
    // awake — devices then found it only while somebody used it.
    final texts = notice;
    if (texts != null) {
      try {
        await platform.hubServiceStart(
          title: texts.title,
          text: texts.text,
          channelName: texts.channelName,
        ).timeout(const Duration(seconds: 5));
      } on Object {
        // Without the notification the Hub still serves while it is on
        // screen; the Devices screen says so.
      }
    }
    _publish();
    await _announce();
  }

  /// This device's addresses on the Wi-Fi: what Android says (it knows
  /// which network is the Wi-Fi or the hotspot), else every private one.
  Future<List<InternetAddress>> _ownAddresses() async {
    try {
      // (A main device whose Android does not answer still has to listen.)
      final info =
          await platform.networkInfo().timeout(const Duration(seconds: 2));
      final found = [
        for (final text in info.addresses) ?LanAddress.parsePrivate(text),
      ];
      if (found.isNotEmpty) return found;
    } on Object {
      // Not on a phone, or the bridge is away: the plain list.
    }
    return LanSockets.privateAddresses();
  }

  Future<void> _refreshNow() async {
    final server = _server;
    if (server == null || _stopped) return;
    final before = '${server.addresses.map((a) => a.address).join(',')}'
        ':${server.port}';
    await server.refresh();
    final after = '${server.addresses.map((a) => a.address).join(',')}'
        ':${server.port}';
    if (before != after) {
      await _announce();
      _publish();
    }
  }

  /// Announces the Hub on the Wi-Fi under the shop's name, so that a
  /// device finds it when the router has given it a new address.
  Future<void> _announce() async {
    final server = _server;
    final shop = _shopId;
    if (server == null || shop == null) return;
    await SyncStore(db).write(SyncStore.hubPort, server.port);
    final key = '${server.port}';
    if (_announced == key) return;
    try {
      await platform.nsdRegister(
        name: HubDiscovery.serviceNameFor(SyncSchema.uuidText(shop)),
        port: server.port,
      ).timeout(const Duration(seconds: 5));
      _announced = key;
    } on Object {
      // No mDNS on this phone: the devices find the Hub by its address.
    }
  }

  void _publish() {
    final server = _server;
    final addresses = [
      if (server != null)
        for (final address in server.addresses) address.address,
    ];
    _set(
      _status.copyWith(
        phase: _stopped || server == null
            ? SyncPhase.off
            : addresses.isEmpty
                ? SyncPhase.offline
                : SyncPhase.upToDate,
        addresses: addresses,
        port: server?.port ?? 0,
        connected: {
          for (final session in _sessions.keys)
            if (!session.isPairing) session.deviceNo,
        }.length,
        pairingOpen: pairing != null,
      ),
    );
  }

  void _devicesChanged() {
    _set(_status.copyWith(revision: _status.revision + 1));
  }

  // ---- Who may come in ---------------------------------------------------

  bool _lockedOut(String address) {
    final until = _failures[address]?.$2;
    if (until == null) return false;
    if (now().isBefore(until)) return true;
    _failures.remove(address);
    return false;
  }

  void _failed(String address) {
    final count = (_failures[address]?.$1 ?? 0) + 1;
    _failures[address] = (
      count,
      count >= failuresAllowed ? now().add(lockOut) : null,
    );
  }

  void _onSocket(Socket socket) {
    final String address;
    try {
      address = socket.remoteAddress.address;
    } on Object {
      socket.destroy();
      return;
    }
    if (_stopped || _lockedOut(address)) {
      socket.destroy();
      return;
    }
    unawaited(_serve(socket, address));
  }

  Future<void> _serve(Socket socket, String address) async {
    int? deviceNo;
    OpenPairing? pairingUsed;
    final NoiseLink link;
    final door = _DoorPipe(SocketPipe(socket));
    try {
      link = await NoiseLink.accept(door, (hello) async {
        if (hello.kind == NoiseLinkKind.pairing) {
          final open = pairing;
          if (open == null) return null;
          pairingUsed = open;
          return NoiseCredentials.pairing(
            secret: open.offer.secret,
            prologue: SyncWire.pairingPrologue,
          );
        }
        final peer = await _peerOf(hello.keyId);
        final shop = _shopId;
        final own = _static;
        if (peer == null || shop == null || own == null) return null;
        deviceNo = peer.$1;
        return NoiseCredentials.session(
          localStatic: own,
          remoteStatic: peer.$2,
          prologue: SyncWire.sessionPrologue(shop),
        );
      });
    } on Object {
      // A stranger, a wrong code, a connection that died: told nothing.
      //
      // A CALLER THAT LEFT WITHOUT A WORD GUESSED NOTHING (app 1.4.5): that
      // is how a device of the shop looks whether anybody listens here
      // before it calls (`HubDiscovery`'s probe, "Check the connection").
      // Counted as failed handshakes, three of them — a search that asks
      // the same address as "last known", "announced" and "the gateway" —
      // shut the shop's own device out for [lockOut], and it then read the
      // closed door as "this main device does not know me". One that
      // connects and stays silent until the handshake times out is counted
      // as before.
      if (door.heard || !door.left) _failed(address);
      return;
    }
    _failures.remove(address);
    if (_stopped) {
      await link.close();
      return;
    }
    final used = pairingUsed;
    if (used != null) {
      if (used.used) {
        // Two devices with the same code: only the first is served.
        await link.close();
        return;
      }
      used.used = true;
    }
    // THE SAME DEVICE AGAIN (app 1.4.5): its app was closed and opened, or
    // its Wi-Fi went and came back. The connection it had is dead on its
    // side, however open it still looks from here — nothing says so until a
    // minute of silence has passed. The caller that proved itself just now
    // (the handshake: it holds that device's key) is the device; what was
    // open for it before is ended, so nothing is sent into the dead one and
    // the device counts once.
    final again = used == null ? deviceNo : null;
    if (again != null) {
      for (final MapEntry(key: older, value: olderLink)
          in _sessions.entries.toList()) {
        if (!older.isPairing && older.deviceNo == again) {
          unawaited(olderLink.close());
        }
      }
    }
    final session = HubSession(
      db: db,
      link: link,
      host: _host,
      peerDeviceNo: used != null ? null : deviceNo,
      peerAddress: address,
      onPaired: used == null ? null : () => used.added = true,
      replaces: used?.replaces,
      field: () => used?.field,
    );
    _sessions[session] = link;
    _publish();
    try {
      await session.run();
    } on Object {
      // One device's connection must never take the Hub down; the device
      // connects again.
    } finally {
      _sessions.remove(session);
      // (After the session's own end: an adding it did not see confirmed
      // has been taken back by now.)
      used?.added ??= false;
      if (used != null && identical(_pairing, used)) _pairing = null;
      if (!_stopped) {
        _publish();
        _devicesChanged();
      }
    }
  }

  /// The device whose key has the id [keyId] (number, public key) — also a
  /// removed one: it is let in to be told that it was removed (which is
  /// why the shop's device list is asked, not `sync_peers`: a removed
  /// device has no row there any more).
  Future<(int, Uint8List)?> _peerOf(Uint8List keyId) async {
    final rows = await db.query(
      'devices',
      columns: ['device_no', 'public_key'],
      where: 'is_hub = 0 AND public_key IS NOT NULL',
    );
    for (final row in rows) {
      final key = row['public_key'];
      if (key is! Uint8List || key.length != 32) continue;
      final id = syncKeyFingerprint(key);
      var same = id.length == keyId.length;
      for (var i = 0; same && i < id.length; i++) {
        same = id[i] == keyId[i];
      }
      if (same) return (row['device_no']! as int, key);
    }
    return null;
  }

  /// Tells every connected device when the shop's log has grown.
  Future<void> _tellNews() async {
    if (_stopped || _sessions.isEmpty) return;
    final int head;
    try {
      head = await SyncRepository(db).head();
    } on Object {
      return;
    }
    if (head == _head) return;
    _head = head;
    for (final session in _sessions.keys.toList()) {
      if (!session.isPairing) unawaited(session.notify(head));
    }
  }

  // ---- What the owner does -----------------------------------------------

  // ---- The main device changes (app 1.4.3, `hub_change.dart`) -------------

  Timer? _former;
  bool _telling = false;
  bool _replacedHandled = false;

  /// A PROMOTED MAIN DEVICE TELLS THE ONE IT REPLACED, when that one can be
  /// reached at its last address: it greets it saying "I replaced you"
  /// (whatever the two epochs), and the old one learns that it was
  /// replaced (it stops serving).
  Future<void> _tellFormerHub() async {
    if (_stopped || _telling) return;
    final shop = _shopId;
    if (shop == null) return;
    _telling = true;
    try {
      // (App 1.4.4: also a replaced old main device whose hand-in came
      // here with a move — it hands in to this device.)
      for (final former in await HubChange.formerHubs(db)) {
        final address = former.address;
        if (address == null || isConnected(former.no)) continue;
        try {
          final at = address.lastIndexOf(':');
          final ip = at <= 0 ? address : address.substring(0, at);
          final port = at <= 0
              ? defaultSyncPort
              : int.tryParse(address.substring(at + 1)) ?? defaultSyncPort;
          final socket = await LanSockets.connect(
            ip,
            port,
            timeout: const Duration(seconds: 3),
          );
          final link = await NoiseLink.initiate(
            SocketPipe(socket),
            await NoiseCredentials.sessionFor(
              deviceKeyPair: await keys.deviceKeyPair(),
              remoteStatic: former.key,
              prologue: SyncWire.sessionPrologue(shop),
            ),
          );
          await HubChange.tellFormerHub(
            link,
            db,
            appVersion: appVersion,
            port: _server?.port,
            to: former.no,
          );
        } on Object {
          // Not there (yet): tried again later.
        }
      }
    } on Object {
      // Tried again later.
    } finally {
      _telling = false;
    }
  }

  /// THIS MAIN DEVICE WAS REPLACED: every connected device is told (one
  /// this device was MOVING to is named — the devices follow it), nobody is
  /// served any more; a device that moved becomes a counter of the new main
  /// device by itself ([onRoleChanged]); one that was REPLACED (app 1.4.4)
  /// becomes what hands in, by itself, as soon as the device that replaced
  /// it has said so (`HubChange.retireReplaced`) — and is retired after.
  /// Told only by a counter of a newer epoch, it waits frozen.
  Future<void> _replacedNow() async {
    if (_stopped || _replacedHandled) return;
    try {
      if (await Reconcile.replaced(db) == null) return;
      _replacedHandled = true;
      final epoch = (await SyncRepository(db).identity())?.epoch ?? 0;
      final details = await HubChange.refusalDetails(db, epoch);
      await Future.wait([
        for (final session in _sessions.keys.toList())
          session.tellReplaced(details),
      ]);
      if (await HubChange.finishMove(db) ||
          await HubChange.retireReplaced(db)) {
        onRoleChanged?.call();
        return;
      }
      // Not sure of the new main device yet: told again when it is.
      _replacedHandled = false;
      _devicesChanged();
    } on Object {
      _replacedHandled = false;
    }
  }

  /// THE OWNER MOVES THE MAIN DEVICE TO [target] (Owner PIN on this
  /// device; [target] is connected). The other devices stay connected, and
  /// their work waits (`HubSession`: it is not taken while the move runs);
  /// once the target has taken over they are told over that connection
  /// where the main device is now ([_replacedNow]). The target is told
  /// with its next answer and takes over by itself. Throws
  /// [MoveNotPossibleException] (`not_connected` when it is not here).
  Future<void> move(int target, {required String approvedBy}) async {
    if (!isConnected(target)) {
      throw const MoveNotPossibleException('not_connected');
    }
    await HubChange.startMove(db, target, approvedBy: approvedBy);
    _devicesChanged();
    await _tellNews();
  }

  /// The owner cancels the move: this device takes work again.
  Future<void> cancelMove({String approvedBy = ''}) async {
    await HubChange.cancelMove(db, approvedBy: approvedBy);
    _devicesChanged();
  }

  /// Opens a new code for adding ONE device (the one before is void).
  /// Null when this device has no address on a Wi-Fi to be reached at.
  /// [replaces]: the phone that takes it replaces that device (app 1.4.3).
  Future<OpenPairing?> openPairing({int? replaces}) async {
    final server = _server;
    final shop = _shopId;
    final own = _static;
    if (server == null || shop == null || own == null || _stopped) return null;
    await server.refresh();
    final addresses = [for (final a in server.addresses) a.address];
    if (addresses.isEmpty) {
      _publish();
      return null;
    }
    final open = OpenPairing(
      PairingOffer(
        addresses: addresses.take(3).toList(),
        port: server.port,
        secret: PairingOffer.newSecret(),
        hubKeyFingerprint: syncKeyFingerprint(own.publicKey),
        shopIdPrefix: shop.sublist(0, PairingOffer.shopPrefixLength),
      ),
      now().add(pairingValidFor),
      replaces: replaces,
    );
    _pairing = open;
    _publish();
    return open;
  }

  void closePairing() {
    _pairing = null;
    approver = null;
    if (!_stopped) _publish();
  }

  /// The Wi-Fi announcement of this main device is up (a device whose
  /// address for it went stale finds it by that).
  bool get isAnnounced => _announced != null;

  /// Whether device [deviceNo] has a connection open right now.
  bool isConnected(int deviceNo) => _sessions.keys
      .any((session) => !session.isPairing && session.deviceNo == deviceNo);

  /// BEFORE A DEVICE IS REMOVED: how much of its work has not reached this
  /// device. One that is connected right now sends what it has by itself;
  /// it is given a moment ([settle]) to say what it holds, and up to
  /// [wait] to send it. The answer is what the device last said — for a
  /// device that cannot be reached, as of the last time it was heard.
  ///
  /// ITS CARD CODES (app 1.4.2): a device that is connected is asked to
  /// give back the codes it has not sold ([CodeLeases.setHold]) and the
  /// wait covers that too; [DeviceUploads.codes] says how many it still
  /// holds at the end — those are frozen when it is removed. The caller
  /// that does NOT go on to remove the device gives it cards again
  /// ([keepDevice]).
  Future<DeviceUploads> uploadsBeforeRemoval(
    int deviceNo, {
    Duration settle = const Duration(seconds: 3),
    Duration wait = const Duration(seconds: 20),
    Duration every = const Duration(milliseconds: 300),
  }) async {
    final started = now();
    final leases = CodeLeases(db);
    final wasHeld = await CodeLeases.isHeld(db, deviceNo);
    if (isConnected(deviceNo) && await CodeLeases.heldBy(db, deviceNo) > 0) {
      await leases.setHold(deviceNo, on: true);
      if (!wasHeld) _heldForRemoval.add(deviceNo);
    }
    while (true) {
      final connected = isConnected(deviceNo);
      ShopDevice? device;
      for (final known in await DeviceRepository(db).devices()) {
        if (known.deviceNo == deviceNo) device = known;
      }
      final waited = now().difference(started);
      final pending = device?.pendingUploads;
      final codes = await CodeLeases.heldBy(db, deviceNo);
      final done = _stopped ||
          device == null ||
          !connected ||
          waited >= wait ||
          (waited >= settle &&
              pending == 0 &&
              device.waitingRows == 0 &&
              codes == 0);
      if (done) {
        return DeviceUploads(
          connected: connected,
          pending: pending,
          waiting: device?.waitingRows ?? 0,
          lastSyncAt: device?.lastSyncAt,
          lastSeenAt: device?.lastSeenAt,
          codes: codes,
        );
      }
      await Future<void>.delayed(every);
    }
  }

  /// The devices whose cards were taken back only because they were about
  /// to be removed.
  final Set<int> _heldForRemoval = {};

  /// The owner did not remove device [deviceNo] after all: it is handed
  /// card codes again (unless they had been taken back before).
  Future<void> keepDevice(int deviceNo) async {
    if (_heldForRemoval.remove(deviceNo)) {
      await CodeLeases(db).setHold(deviceNo, on: false);
    }
  }

  /// Removes a device from the shop and ends its connection. [unsent]:
  /// what the owner was shown as not uploaded when they confirmed (it goes
  /// into the audit log when it is not 0).
  Future<bool> revoke(int deviceNo, {int? unsent}) async {
    _heldForRemoval.remove(deviceNo);
    final removed = await DeviceRepository(db)
        .revoke(deviceNo, now: now(), unsent: unsent);
    for (final MapEntry(key: session, value: link)
        in _sessions.entries.toList()) {
      if (session.deviceNo == deviceNo) unawaited(link.close());
    }
    _devicesChanged();
    return removed;
  }

  /// [deviceNo] is a distributor's phone from now on, or an ordinary device
  /// again (app 2.0.7, `DeviceRepository.setField`). Its connection ends: it
  /// comes back at once, and is greeted as what it is now.
  Future<bool> setField(
    int deviceNo, {
    required bool field,
    String approvedBy = '',
  }) async {
    final changed = await DeviceRepository(db)
        .setField(deviceNo, field: field, approvedBy: approvedBy);
    if (changed) {
      for (final MapEntry(key: session, value: link)
          in _sessions.entries.toList()) {
        if (session.deviceNo == deviceNo) unawaited(link.close());
      }
      _devicesChanged();
    }
    return changed;
  }

  @override
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    _poll?.cancel();
    _refresh?.cancel();
    _former?.cancel();
    _pairing = null;
    approver = null;
    await _accepting?.cancel();
    for (final link in _sessions.values.toList()) {
      unawaited(link.close());
    }
    await _server?.close();
    _server = null;
    try {
      await platform.nsdUnregister().timeout(const Duration(seconds: 2));
    } on Object {
      // Nothing was announced.
    }
    try {
      await platform.hubServiceStop().timeout(const Duration(seconds: 2));
    } on Object {
      // No notification was up.
    }
    _set(_status.copyWith(phase: SyncPhase.off, connected: 0));
    await _changes.close();
  }
}

/// The bytes of a caller at the main device's door, with a note of what it
/// did before the handshake was over: said something, or left by itself.
/// (Once the link is up nobody reads the notes any more.)
class _DoorPipe implements BytePipe {
  _DoorPipe(this._pipe);

  final BytePipe _pipe;

  /// The caller sent at least one byte.
  bool heard = false;

  /// The connection ended from the caller's side while the link was still
  /// listening — not by this side closing it (a handshake that timed out).
  bool left = false;

  @override
  late final Stream<Uint8List> input = _pipe.input.transform(
    StreamTransformer<Uint8List, Uint8List>.fromHandlers(
      handleData: (chunk, sink) {
        if (chunk.isNotEmpty) heard = true;
        sink.add(chunk);
      },
      handleDone: (sink) {
        left = true;
        sink.close();
      },
    ),
  );

  @override
  void add(Uint8List bytes) => _pipe.add(bytes);

  @override
  Future<void> flush() => _pipe.flush();

  @override
  Future<void> close() => _pipe.close();
}

/// A CLIENT'S SIDE: finds the Hub, proves itself, pulls what is new and
/// stays connected for more; when the connection ends it looks again —
/// quickly at first, then every half minute. Selling never waits for it.
///
/// HOW SOON IT LOOKS AGAIN (app 1.4.5). A WAKE is a moment at which the
/// main device may well be reachable although it was not a moment ago: the
/// start of the app, the app coming back to the screen, the Wi-Fi coming or
/// going, "Sync now", and a connection that was up and ended. For
/// [quickFor] after a wake the pauses between two searches are short
/// ([retryQuick]: 0.5 s, 1 s, then 2 s over and over); after that they
/// double from [retryFirst] up to [retryMax]. Before 1.4.5 only the slow
/// rhythm existed, and nothing woke it: a phone that came back to the
/// screen waited out whatever was left of its half minute.
///
/// WHAT IT SAYS MEANWHILE. `searching` — the chip's "Connecting…" — from a
/// wake until a search HAD A NETWORK TO SEARCH and found no main device
/// (or [offlineAfter] has passed on a phone without Wi-Fi); `offline` from
/// then on, also during the later searches, until the next wake. "Offline"
/// means "looked for and not reached", never "has not looked yet".
class ClientRuntime extends SyncRuntime {
  ClientRuntime({
    required this.db,
    required this.keys,
    required this.platform,
    required this.appVersion,
    this.onApplied,
    this.codeCipher,
    this.onIdentity,
    this.find,
    this.port = defaultSyncPort,
    this.now = DateTime.now,
    this.outboxPoll = const Duration(seconds: 2),
    this.pendingEvery = const Duration(seconds: 3),
    this.retryFirst = const Duration(seconds: 2),
    this.retryMax = const Duration(seconds: 10),
    this.retryQuick,
    this.quickFor = const Duration(seconds: 30),
    this.offlineAfter = const Duration(seconds: 6),
    this.retryProblem = const Duration(minutes: 10),
    this.searchFor = const Duration(seconds: 20),
    this.platformWait = const Duration(seconds: 2),
    this.strangerFor = const Duration(seconds: 35),
    this.onRoleChanged,
  }) : super(const SyncStatus(role: DeviceRole.client));

  /// THE MAIN DEVICE WAS MOVED TO THIS DEVICE (app 1.4.3): it is the main
  /// device now — the app starts again as one.
  final void Function()? onRoleChanged;

  bool _promoted = false;

  final Database db;
  final SyncKeyStore keys;
  final SyncPlatform platform;
  final String appVersion;

  /// Rows of these tables were written: the screens showing them reload.
  final void Function(Set<String> tables)? onApplied;

  /// THIS device's key for card codes (app 1.4.2): what the codes it is
  /// handed are kept under.
  final CodeCipher? codeCipher;

  /// The main device gave this device another number prefix.
  final void Function()? onIdentity;

  /// Where the Hub may be, instead of [HubDiscovery] — for tests, which
  /// have no Wi-Fi to search.
  final Stream<HubCandidate> Function(String? lastAddress, int? lastPort)?
      find;
  final int port;
  final DateTime Function() now;

  /// While connected: how often the session looks whether the cashier has
  /// made something new to send up.
  final Duration outboxPoll;

  /// How often the number of unsent records is read for the status chip —
  /// connected or not: a sale made offline shows as waiting at once.
  final Duration pendingEvery;

  /// THE SLOW RHYTHM: the pause after a search that found nothing doubles
  /// from this up to [retryMax] — ten seconds since app 1.4.6 (it was half
  /// a minute): a counter is open on the screen when it searches at all.
  final Duration retryFirst;
  final Duration retryMax;

  /// THE QUICK ONE: the pauses of the first [quickFor] after a wake, the
  /// last of them over and over. Null: a quarter of [retryFirst], half of
  /// it, then [retryFirst] itself — 0.5 s, 1 s, 2 s, 2 s, …
  final List<Duration>? retryQuick;
  final Duration quickFor;

  /// On a phone that has no Wi-Fi address (yet) a search finds nothing
  /// without having looked anywhere: "Offline" is said only when this long
  /// has passed since the wake. (A search that had a network says it as
  /// soon as it is over.)
  final Duration offlineAfter;

  /// How long a device that was refused waits before it asks again by
  /// itself. Nothing a Hub says is final: the device may have been added
  /// again, the older app updated — so every problem heals when its cause
  /// is gone, without anybody having to find a button. (A wake asks again
  /// at once.)
  final Duration retryProblem;
  final Duration searchFor;

  /// HOW LONG ANDROID IS WAITED FOR (app 1.4.6): which Wi-Fi this is, the
  /// binding to it, this device's key. A call that never comes back must
  /// not keep a counter on "Connecting…": the search goes on without the
  /// answer (the key: the next search asks again).
  final Duration platformWait;

  /// A Hub that answers but will not shake hands this often in a row — and
  /// for at least [strangerFor], which is longer than a main device shuts a
  /// caller out after wrong codes ([HubRuntime.lockOut]) — does not know
  /// this device any more. (The time is new in app 1.4.5: four quick
  /// searches take seconds, and a door that is closed for half a minute is
  /// not a main device that has forgotten the device.)
  static const int strangerAfter = 4;
  final Duration strangerFor;

  Future<void>? _loop;
  SimpleKeyPair? _keyPair;
  Completer<void>? _wake;
  SyncLink? _link;
  ClientSession? _session0;
  int _handshakesRefused = 0;
  final Stopwatch _refusedFor = Stopwatch();

  /// Since the last wake.
  final Stopwatch _sinceWake = Stopwatch();

  /// Quick pauses taken since the last wake.
  int _quickTries = 0;

  /// "Offline" was said since the last wake: the searches after it are not
  /// announced again (the chip would flicker between the two for nothing).
  bool _saidOffline = false;

  /// Completed to make the search that is running start over (the Wi-Fi
  /// changed under it).
  Completer<void>? _searchAgain;
  bool _startOver = false;

  /// The last search had a network to search, or something answered.
  bool _lookedSomewhere = false;

  StreamSubscription<bool>? _wifi;

  // ---- Questions to the main device (app 1.4.2) ----------------------------

  /// A connection to the main device is open right now: it can be asked.
  bool get isConnected => _session0 != null && !_stopped;

  /// What the last search for the main device tried, and how the open
  /// connection was found — for "Check the connection" (app 1.4.3).
  final ClientTrace trace = ClientTrace();

  /// ONE SMALL QUESTION to the main device over the open connection: how
  /// long the answer takes and what its clock says. Null when there is no
  /// connection, or no answer within [wait]. Changes nothing anywhere.
  Future<SyncEcho?> echo({
    Duration wait = const Duration(seconds: 5),
  }) async {
    final session = _session0;
    if (session == null || _stopped) return null;
    return session.echoes.ask(wait: wait, now: now);
  }

  /// "CHECK EVERYTHING AGAINST THE MAIN DEVICE" (app 1.4.3,
  /// `reconcile.dart`): over the open connection this device compares every
  /// row it holds with the main device's and takes what differs. Null when
  /// there is no connection or it ended first. The device sells meanwhile.
  Future<ReconcileResult?> checkEverything() async {
    final session = _session0;
    if (session == null || _stopped) return null;
    try {
      return await session.checkEverything();
    } on Object {
      return null;
    }
  }

  /// Asks the main device [what] over the open connection. Null when there
  /// is none, when it ends first, or when no answer comes within [wait] —
  /// "the main device cannot be reached right now".
  Future<Map<String, Object?>?> _ask(
    String what,
    Map<String, Object?> payload, {
    bool pullAfter = false,
    Duration wait = const Duration(seconds: 15),
  }) async {
    final session = _session0;
    if (session == null || _stopped) return null;
    final question = SyncAsk(what, payload, pullAfter);
    session.ask(question);
    try {
      return await question.answer.timeout(wait);
    } on Object {
      return null;
    }
  }

  /// THIS DEVICE ASKS FOR THE NUMBER PREFIX [prefix] — the main device
  /// gives it unless another device uses or used it — and numbers with it
  /// from the moment the answer is here. Throws
  /// [InvalidNumberPrefixException] for what is no prefix.
  Future<PrefixAnswer> changePrefix(String prefix) async {
    final wanted = SyncRepository.normalizePrefix(prefix);
    final answer = await _ask('prefix', {'prefix': wanted});
    if (answer == null) return PrefixAnswer.unreachable;
    if (answer['ok'] != 1) return PrefixAnswer.taken;
    final granted = answer['prefix'];
    await SyncRepository(db).setNumberPrefix(
      granted is String ? granted : wanted,
      granted: true,
    );
    onIdentity?.call();
    return PrefixAnswer.done;
  }

  /// THIS DEVICE ASKS TO CORRECT a paper the main device already has
  /// ([kind] and the paper's [uuid], see `CorrectionClaims`). With a yes it
  /// holds the newest state of the paper and the right to correct it —
  /// until the correction is made, or [release].
  Future<ClaimAnswer> claim(String kind, String uuid) async {
    final answer = await _ask(
      'claim',
      {'kind': kind, 'uuid': uuid},
      pullAfter: true,
    );
    if (answer == null) {
      // No answer in time — the main device may have said yes all the same:
      // the paper is not left to a device that is not going to correct it.
      // (Questions go one after the other: this one is heard after that
      // yes. A connection that ended says the same at its next greeting.)
      if (_session0 != null) {
        unawaited(_ask('release', {'kind': kind, 'uuid': uuid}));
      }
      return const ClaimAnswer(ClaimResult.unreachable);
    }
    if (answer['ok'] == 1) {
      await CorrectionClaims.take(db, kind, uuid);
      final rest = answer['waiting'];
      return ClaimAnswer(
        ClaimResult.granted,
        waitingFor: rest is String ? rest : null,
      );
    }
    return switch (answer['why']) {
      'held' => ClaimAnswer(ClaimResult.held, by: '${answer['by'] ?? ''}'),
      'done' => ClaimAnswer(ClaimResult.done, by: '${answer['by'] ?? ''}'),
      'gone' => const ClaimAnswer(ClaimResult.done),
      _ => const ClaimAnswer(ClaimResult.unreachable),
    };
  }

  /// WHAT DOES THE CUSTOMER OWE RIGHT NOW? (app 1.4.6, `PaymentIntents`) —
  /// asked before this device saves a payment of [amountBaseMinor] from the
  /// customer [customerUuid]: in base minor units, what other devices are
  /// taking at this moment left out; negative = in credit. With [sure] the
  /// cashier knows it is more than that. Null = the main device cannot be
  /// asked (or does not know the customer yet): this device's own balance
  /// counts, and the form says as of when it is.
  Future<int?> askPayment(
    String customerUuid,
    int amountBaseMinor, {
    bool sure = false,
  }) async {
    final answer = await _ask(
      'pay',
      {
        'customer': customerUuid,
        'amount': amountBaseMinor,
        if (sure) 'sure': 1,
      },
      pullAfter: true,
      wait: const Duration(seconds: 5),
    );
    final owes = answer?['owes'];
    return answer?['ok'] == 1 && owes is int ? owes : null;
  }

  /// THIS DEVICE IS ABOUT TO SAY WHAT BECAME OF A TRANSFER (receive it,
  /// cancel it — app 2.0.2): it asks the main device first, five seconds at
  /// most, and takes everything it has, so that a transfer another device
  /// received a moment ago is seen here. True = asked and caught up; false =
  /// no answer: the device goes by its own copy (the main device puts a
  /// second paper right later).
  Future<bool> askTransfer(String transferUuid) async {
    final answer = await _ask(
      'xfer',
      {'transfer': transferUuid},
      pullAfter: true,
      wait: const Duration(seconds: 5),
    );
    return answer?['ok'] == 1;
  }

  /// Something was saved that the other devices should know NOW (a payment,
  /// a reversal): it goes up at once instead of at the next look
  /// ([outboxPoll]). Nothing on a device that is not connected.
  void pushNow() => _session0?.lookNow();

  /// The correction was not made after all: the paper is free again (here
  /// at once; the main device is told when it can be).
  Future<void> release(String kind, String uuid) async {
    if (!await CorrectionClaims.holds(db, kind, uuid)) return;
    await CorrectionClaims.done(db, kind, uuid);
    unawaited(_ask('release', {'kind': kind, 'uuid': uuid}));
  }

  /// THIS DEVICE IS ABOUT TO LEAVE THE SHOP: it gives back the card codes
  /// it has not sold — when the main device can be told. It asks to be
  /// handed no more, gives everything back, and waits (up to [wait]) until
  /// that has gone up. Returns how many codes it gave back; 0 when the main
  /// device cannot be reached: the codes then stay this device's on the
  /// shop's books, nobody sells them, and the owner decides about them when
  /// he removes the device there.
  Future<int> returnCodes({
    Duration wait = const Duration(seconds: 8),
    Duration every = const Duration(milliseconds: 200),
  }) async {
    if (await CodeLeases(db).sellableHere() == 0 &&
        (await CodeLeases(db).missing()).isEmpty) {
      return 0;
    }
    final held = await _ask('hold', {'on': 1}, wait: wait);
    if (held == null || held['ok'] != 1) return 0;
    final returned = await CodeLeases(db).giveBack();
    if (returned > 0) {
      onApplied?.call(const {'voucher_codes'});
      syncNow();
      final until = now().add(wait);
      while (!_stopped &&
          now().isBefore(until) &&
          !await SyncOutbox(db).isEmpty) {
        await Future<void>.delayed(every);
      }
    }
    return returned;
  }

  /// It did not leave after all: the main device may hand it cards again.
  Future<void> keepCodes() async {
    await _ask('hold', {'on': 0});
  }

  Timer? _pendingTimer;
  int _pendingLines = -1;
  bool _countingPending = false;

  /// Reads how much is unsent and says so when it changed. Cheap when
  /// nothing happened: one count of a small table.
  Future<void> _refreshPending() async {
    if (_stopped || _countingPending) return;
    _countingPending = true;
    try {
      final sync = SyncRepository(db);
      final lines = await sync.changeCount();
      if (lines == _pendingLines) return;
      final shown = lines == 0 ? 0 : (await sync.pendingUploads()).shown;
      _pendingLines = lines;
      if (!_stopped && shown != _status.pending) {
        _set(_status.copyWith(pending: shown));
      }
    } on Object {
      // The database is going away (a start-over): nothing to show.
    } finally {
      _countingPending = false;
    }
  }

  @override
  Future<void> start() async {
    if (_stopped || _loop != null) return;
    final identity = await SyncRepository(db).identity();
    if (identity == null || identity.role != DeviceRole.client) return;
    final store = SyncStore(db);
    final last = await store.readInt(SyncStore.lastSyncAt);
    final problem = SyncProblem.parse(await store.readString(SyncStore.problem));
    _set(
      _status.copyWith(
        // What was wrong the last time is shown until the Hub has been
        // asked again — which is the first thing that happens now.
        phase: SyncPhase.searching,
        problem: problem,
        hubName: await store.readString(SyncStore.hubName) ?? '',
        hubAddress: await store.readString(SyncStore.hubAddress) ?? '',
        lastSyncAt: last == 0
            ? null
            : DateTime.fromMillisecondsSinceEpoch(last, isUtc: true).toLocal(),
        waiting: await store.pendingCount(),
        pending: (await SyncRepository(db).pendingUploads()).shown,
      ),
    );
    _pendingTimer =
        Timer.periodic(pendingEvery, (_) => unawaited(_refreshPending()));
    // A card key import a crash interrupted is finished (app 1.4.3).
    final cipher = codeCipher;
    if (cipher != null) {
      try {
        await CodeKeyImport(db, cipher).resume();
      } on Object {
        // Tried again at the next start.
      }
    }
    // A distributor's phone that was killed while it forgot what it no
    // longer holds goes on with it, Wi-Fi or not (app 2.0.7).
    if (identity.field) {
      unawaited(
        FieldPhone.forget(db).catchError((Object _) {
          // Tried again at the next greeting.
        }),
      );
    }
    try {
      // The shop's Wi-Fi often has no internet; Android would send this
      // app's connections through mobile data instead. Not these.
      await platform.bindToWifi(true).timeout(platformWait);
    } on Object {
      // Not on a phone, or Android does not answer: looked for all the same.
    }
    if (_stopped) return;
    try {
      // The Wi-Fi came (or went, and another may be there): looked for
      // again at once, and a search that is running starts over — it began
      // on a network that is not the one there is now.
      _wifi = platform.wifiChanges.listen(
        (_) => wake(startOver: true),
        onError: (Object _) {},
      );
    } on Object {
      // Not on a phone.
    }
    _loop = _run(identity);
  }

  /// FOLLOWS A NEW MAIN DEVICE OVER ITS ONE-TIME CODE (app 1.4.3,
  /// `HubChange.followOver`): whether or not the two have heard of each
  /// other. The owner says yes on that device. Returns its name; then this
  /// device looks for it at once. Throws `FollowException`,
  /// [SyncRefusedException] (declined, not reached…), [SyncLinkClosed].
  Future<String> follow(PairingOffer offer) async {
    final name = await followByCode(
      db,
      offer,
      keys: keys,
      appVersion: appVersion,
      platform: platform,
    );
    syncNow();
    return name;
  }

  /// [follow] WITHOUT A RUNNING SYNC (the sync is off, or did not start):
  /// the same way over the code's one-time link — never by this phone's
  /// list of devices alone (the new main device may not know this one).
  /// [dial] opens the link (`PairingDialer.open`; tests give their own).
  static Future<String> followByCode(
    Database db,
    PairingOffer offer, {
    required SyncKeyStore keys,
    required String appVersion,
    SyncPlatform? platform,
    Future<SyncLink> Function(PairingOffer offer)? dial,
  }) async {
    final link = dial != null
        ? await dial(offer)
        : await PairingDialer.open(offer, platform: platform);
    final session = JoinSession(link);
    try {
      final name = await HubChange.followOver(
        db,
        offer,
        publicKey: Uint8List.fromList(await keys.devicePublicKey()),
        appVersion: appVersion,
        ask: session.request,
      );
      await session.done();
      return name;
    } on Object {
      await session.close();
      rethrow;
    }
  }

  /// Looks for the Hub now (the "Sync now" button) — also when it was
  /// refused before: the reason may be over.
  void syncNow() => wake();

  /// A WAKE (app 1.4.5, see the class): the main device may be reachable
  /// now — the app came back to the screen, the Wi-Fi changed, somebody
  /// asked. A pause that is running ends, the quick pauses begin again, and
  /// a status that said "offline" says "looking" until it has looked.
  /// [startOver]: a search that is running is dropped and begun again (a
  /// connection that is up is never touched). Costs nothing when the
  /// device is connected, and nothing ever waits for it.
  void wake({bool startOver = false}) {
    if (_stopped) return;
    _awake();
    if (_status.phase == SyncPhase.offline) {
      _set(_status.copyWith(phase: SyncPhase.searching));
    }
    if (startOver) {
      final again = _searchAgain;
      if (again != null && !again.isCompleted) again.complete();
    }
    final wake = _wake;
    if (wake != null && !wake.isCompleted) wake.complete();
  }

  /// The quick pauses start from the first again.
  void _awake() {
    _sinceWake
      ..reset()
      ..start();
    _quickTries = 0;
    _saidOffline = false;
  }

  Future<void> _pause(Duration time) async {
    final wake = _wake = Completer<void>();
    final timer = Timer(time, () {
      if (!wake.isCompleted) wake.complete();
    });
    await wake.future;
    timer.cancel();
  }

  /// The pause before the next search: a quick one for [quickFor] after a
  /// wake, then the slow rhythm ([slow] is its last pause; null = none yet).
  (Duration, Duration?) _nextPause(Duration? slow) {
    if (_sinceWake.elapsed < quickFor) {
      final quick = retryQuick ??
          [retryFirst ~/ 4, retryFirst ~/ 2, retryFirst];
      if (quick.isNotEmpty) {
        final at = _quickTries < quick.length ? _quickTries : quick.length - 1;
        _quickTries++;
        return (quick[at], null);
      }
    }
    final next = slow == null
        ? retryFirst
        : (slow * 2 > retryMax ? retryMax : slow * 2);
    return (next, next);
  }

  /// This device was refused as removed and has not handed in yet.
  bool _handInDue = false;

  Future<void> _run(DeviceIdentity identity) async {
    final store = SyncStore(db);
    Duration? slow;
    _awake();
    while (!_stopped) {
      if (_status.phase == SyncPhase.problem) {
        // Until somebody asks again, or for a while: then it is tried
        // again, and the problem is either still there or gone. (A device
        // that has just learned it was removed connects again at once: the
        // next connection is its hand-in.)
        await _pause(_handInDue ? retryFirst : retryProblem);
        if (_stopped) break;
        _set(_status.copyWith(phase: SyncPhase.searching));
      }
      var greeted = false;
      _startOver = false;
      try {
        greeted = await _oneRound(identity, store);
        if (_promoted) {
          // The main device now (`HubChange.takeOver`): this loop is over.
          onRoleChanged?.call();
          break;
        }
      } on SyncRefusedException catch (refusal) {
        // What the main device said of itself, first: the screen that
        // shows the problem names the device to update from it.
        await SyncSkew.noteHub(db, refusal.details);
        // REMOVED (app 1.4.3, `hand_in.dart`): not retired yet means the
        // main device is waiting for what this device has not sent.
        _handInDue = refusal.reason == SyncRefusal.revoked &&
            refusal.details['retired'] != 1 &&
            refusal.details['handed_in'] != 1;
        await _refused(refusal.reason, store);
        // RETIRED: the main device has said its last word to this phone —
        // it has everything (or records are still only here, and the
        // screen says so; nothing is dropped). Nothing to try again.
        if (refusal.reason == SyncRefusal.revoked &&
            (refusal.details['retired'] == 1 ||
                refusal.details['handed_in'] == 1)) {
          break;
        }
      } on Object {
        // Anything else is "not now": the next round tries again.
      }
      if (_stopped) break;
      if (_startOver) {
        // The Wi-Fi changed under the search: the next one begins now.
        continue;
      }
      if (greeted) {
        // The connection was up and ended (the main device's app was
        // closed, a Wi-Fi hiccup): it is looked for like after a start.
        _awake();
      }
      if (_status.phase != SyncPhase.problem) {
        // "Offline" once it was looked for where it could be — not for a
        // search that had no network to look on, in the first moments.
        final looked = !greeted && _lookedSomewhere;
        if (looked || _saidOffline || _sinceWake.elapsed >= offlineAfter) {
          _saidOffline = true;
          _set(_status.copyWith(phase: SyncPhase.offline));
        } else {
          _set(_status.copyWith(phase: SyncPhase.searching));
        }
      }
      final (pause, slowNow) = _nextPause(slow);
      slow = slowNow;
      await _pause(pause);
    }
  }

  Future<void> _refused(SyncRefusal reason, SyncStore store) async {
    final problem = switch (reason) {
      SyncRefusal.revoked => SyncProblem.removed,
      SyncRefusal.unknownDevice || SyncRefusal.wrongShop => SyncProblem.notKnown,
      SyncRefusal.version => SyncProblem.updateNeeded,
      // BEHIND THE LOG (app 1.4.3): the next greeting makes this device
      // reconcile — no problem to show, no way out to take.
      // The Hub is busy, or said something this app does not know: later.
      _ => null,
    };
    if (problem == null) return;
    await store.write(SyncStore.problem, problem.name);
    _set(_status.copyWith(phase: SyncPhase.problem, problem: problem));
  }

  /// One search and — when the Hub is found — one connection, until it
  /// ends. True when the Hub greeted this device.
  Future<bool> _oneRound(DeviceIdentity identity, SyncStore store) async {
    final hubKey = await store.readBytes(SyncStore.hubKey);
    final shop = identity.shopId;
    _lookedSomewhere = false;
    if (hubKey == null || shop == null) return false;
    // (Once "offline" was said it stays said through the searches that
    // follow, until something answers or the next wake.)
    if (!_saidOffline) _set(_status.copyWith(phase: SyncPhase.searching));
    final again = _searchAgain = Completer<void>();
    final search = trace.begin(now());
    final credentials = await NoiseCredentials.sessionFor(
      // Read from the Keystore once, not for every search.
      deviceKeyPair: _keyPair ??=
          await keys.deviceKeyPair().timeout(platformWait * 5),
      remoteStatic: hubKey,
      prologue: SyncWire.sessionPrologue(shop),
    );
    final (lastAddress, lastPort) = _split(
      await store.readString(SyncStore.hubAddress),
    );
    InternetAddress? source;
    try {
      final info = await platform.networkInfo().timeout(platformWait);
      for (final text in info.addresses) {
        source = LanAddress.parsePrivate(text);
        if (source != null) break;
      }
    } on Object {
      // Not on a phone, or no answer: the system picks the way.
    }
    // This phone is on a network: a search that finds nothing has looked.
    _lookedSomewhere = source != null;
    final discovery = HubDiscovery(
      platform: platform,
      port: port,
      onTried: search.tried,
      probe: (ip, port, timeout) async {
        try {
          final socket = await LanSockets.connect(
            ip,
            port,
            timeout: timeout,
            sourceAddress: source,
          );
          socket.destroy();
          return true;
        } on Object {
          return false;
        }
      },
    );
    final candidates = StreamIterator(
      find?.call(lastAddress, lastPort) ??
          discovery.find(
            lastKnownAddress: lastAddress,
            lastKnownPort: lastPort,
            nsdName: HubDiscovery.serviceNameFor(SyncSchema.uuidText(shop)),
          ),
    );
    final deadline = now().add(searchFor);
    // Something listened at an address and would not shake hands.
    var refused = false;
    try {
      while (!_stopped) {
        final left = deadline.difference(now());
        if (left <= Duration.zero) break;
        final has = await Future.any([
          candidates.moveNext().timeout(left, onTimeout: () => false),
          again.future.then((_) => false),
        ]);
        if (again.isCompleted) {
          // The Wi-Fi changed: what this search is asking belongs to the
          // network before. The next one starts at once.
          _startOver = true;
          break;
        }
        if (!has) break;
        final candidate = candidates.current;
        _lookedSomewhere = true;
        _set(_status.copyWith(phase: SyncPhase.connecting));
        final NoiseLink link;
        var reached = false;
        try {
          final socket = await LanSockets.connect(
            candidate.address,
            candidate.port,
            sourceAddress: source,
          );
          reached = true;
          link = await NoiseLink.initiate(SocketPipe(socket), credentials);
        } on Object {
          // Something else listens there, or it is not this shop's Hub.
          // (For the connection check: only what was reached "answered
          // and is not the main device".)
          if (reached) {
            refused = true;
            search.refused(candidate);
          }
          continue;
        }
        // (Not waited for: stopping the search asks Android, and the main
        // device is at the other end of [link] already.)
        unawaited(candidates.cancel());
        _handshakesRefused = 0;
        trace.connected(search, candidate);
        trace.end(search, now());
        return await _session(link, candidate, store);
      }
    } finally {
      _searchAgain = null;
      await candidates.cancel();
      if (!search.isOver) trace.end(search, now());
    }
    // ANSWERS, AND WILL NOT SHAKE HANDS — search after search, and for
    // longer than a main device keeps its door shut after wrong codes: it
    // does not know this device. (An address where the connection itself
    // failed says nothing of the kind: the main device has gone, which is
    // "offline". Until app 1.4.5 that was counted too.)
    if (refused) {
      if (_handshakesRefused++ == 0) {
        _refusedFor
          ..reset()
          ..start();
      }
      if (_handshakesRefused >= strangerAfter &&
          _refusedFor.elapsed >= strangerFor) {
        _handshakesRefused = 0;
        await _refused(SyncRefusal.unknownDevice, store);
      }
    }
    return false;
  }

  Future<bool> _session(
    NoiseLink link,
    HubCandidate candidate,
    SyncStore store,
  ) async {
    if (_stopped) {
      await link.close();
      return false;
    }
    _link = link;
    final address = '${candidate.address}:${candidate.port}';
    await store.write(SyncStore.hubAddress, address);
    var greeted = false;
    try {
      final session = _session0 = ClientSession(
        db: db,
        link: link,
        appVersion: appVersion,
        now: now,
        outboxPoll: outboxPoll,
        codeCipher: codeCipher,
        events: ClientEvents(
          onIdentity: onIdentity,
          onCodes: () => onApplied?.call(const {'voucher_codes'}),
          onPushed: (rows, left) {
            _pendingLines = -1;
            _set(_status.copyWith(phase: SyncPhase.syncing, pending: left));
          },
          onGreeted: (hubName, offset) {
            greeted = true;
            ShopClock.apply(offset);
            // Whatever was wrong is over: the Hub talks to this device.
            unawaited(store.write(SyncStore.problem, null));
            _set(
              _status.copyWith(
                phase: SyncPhase.syncing,
                clearProblem: true,
                hubName: hubName,
                hubAddress: address,
              ),
            );
          },
          onApplied: _applied,
          // COMPARING EVERYTHING WITH THE MAIN DEVICE (app 1.4.3,
          // `reconcile.dart`): said while it runs; what it wrote here is
          // read again by what shows it.
          onReconciling: (running) => _set(
            _status.copyWith(
              checking: running,
              phase: running ? SyncPhase.syncing : null,
            ),
          ),
          onReconciled: (result) {
            if (result.tables.isNotEmpty) onApplied?.call(result.tables);
          },
          // THE MAIN DEVICE WAS MOVED HERE (app 1.4.3).
          onPromoted: () => _promoted = true,
          // A removed phone handed in everything (app 1.4.3): nothing of it
          // waits any more — what shows it reads again.
          onHandedIn: () {
            _pendingLines = 0;
            _set(_status.copyWith(pending: 0, lastSyncAt: now()));
          },
          onCaughtUp: (waiting) {
            _pendingLines = 0;
            _set(
              _status.copyWith(
                phase: SyncPhase.upToDate,
                waiting: waiting,
                pending: 0,
                lastSyncAt: now(),
              ),
            );
          },
        ),
      );
      await session.run();
    } finally {
      _link = null;
      _session0 = null;
    }
    return greeted;
  }

  void _applied(ApplyResult result) {
    _set(
      _status.copyWith(phase: SyncPhase.syncing, waiting: result.waiting),
    );
    if (result.tables.isNotEmpty) onApplied?.call(result.tables);
  }

  static (String?, int?) _split(String? address) {
    if (address == null) return (null, null);
    final at = address.lastIndexOf(':');
    if (at <= 0) return (address, null);
    return (address.substring(0, at), int.tryParse(address.substring(at + 1)));
  }

  @override
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    _pendingTimer?.cancel();
    final wifi = _wifi;
    _wifi = null;
    unawaited(wifi?.cancel());
    final wake = _wake;
    if (wake != null && !wake.isCompleted) wake.complete();
    // A search that is waiting for an answer ends now, not by its timeouts.
    final again = _searchAgain;
    if (again != null && !again.isCompleted) again.complete();
    // The Wi-Fi binding is given back BEFORE anything is waited for (app
    // 1.4.5). When the app starts over in place, the runtime that follows
    // this one binds a moment later; were this one still closing its link
    // then (a dead link takes its two seconds), its "off" would arrive
    // after that "on" and leave the app unbound — on a Wi-Fi without
    // internet its connections would then leave through mobile data and
    // never arrive. Said first, the two are in order. (A socket that is
    // open keeps its network; closing the link needs no binding.)
    final unbound = () async {
      try {
        await platform.bindToWifi(false).timeout(platformWait);
      } on Object {
        // Not on a phone.
      }
    }();
    await _link?.close();
    await unbound;
    try {
      await _loop?.timeout(const Duration(seconds: 5));
    } on Object {
      // A search on its way ends by its own timeouts.
    }
    _set(_status.copyWith(phase: SyncPhase.off));
    await _changes.close();
  }
}

/// What the main device answered to "may I number with this prefix?".
enum PrefixAnswer {
  /// Yes: this device numbers with it now.
  done,

  /// Another device of the shop uses or used it.
  taken,

  /// The main device cannot be asked right now.
  unreachable,
}

enum ClaimResult {
  /// Yes: this device corrects the paper.
  granted,

  /// Another device is correcting it right now.
  held,

  /// It has been corrected already (this device has the correction now).
  done,

  /// The main device cannot be asked right now.
  unreachable,
}

/// What the main device answered to "may I correct this paper?".
class ClaimAnswer {
  const ClaimAnswer(this.result, {this.by = '', this.waitingFor});

  final ClaimResult result;

  /// The name of the device that is at it ([ClaimResult.held]).
  final String by;

  /// A purchase the main device has only a part of ([ClaimResult.granted],
  /// app 2.0.3): the name of the device the rest comes from.
  final String? waitingFor;
}

/// What the Hub knows about a device's unsent work when the owner is about
/// to remove it (`HubRuntime.uploadsBeforeRemoval`).
class DeviceUploads {
  const DeviceUploads({
    required this.connected,
    required this.pending,
    this.waiting = 0,
    this.lastSyncAt,
    this.lastSeenAt,
    this.codes = 0,
  });

  /// Unsold card codes the device still holds, by the Hub's books (app
  /// 1.4.2): frozen when it is removed now.
  final int codes;

  /// The device has a connection open right now.
  final bool connected;

  /// How many records it last said it had not sent; null = it never said
  /// (it has not connected since app 1.4.1).
  final int? pending;

  /// Rows of its own that wait on the Hub for another of its rows.
  final int waiting;
  final DateTime? lastSyncAt;
  final DateTime? lastSeenAt;

  /// Nothing is known to be missing: it said "nothing left" — and it is
  /// here to have said so just now.
  bool get isClean => connected && pending == 0 && waiting == 0;

  /// What would be lost as far as the Hub knows.
  int get known => (pending ?? 0) + waiting;
}

/// A PHONE THAT JOINS: opens the connection the Hub's code describes — the
/// first of its addresses that answers and knows the code's secret.
abstract final class PairingDialer {
  /// Throws [SyncRefusedException] (`notHub`) when no address answered with
  /// the code's secret: not on the same Wi-Fi, the code is over, or it was
  /// typed wrong.
  static Future<NoiseLink> open(
    PairingOffer offer, {
    SyncPlatform? platform,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    InternetAddress? source;
    if (platform != null) {
      try {
        await platform.bindToWifi(true).timeout(const Duration(seconds: 2));
      } on Object {
        // Not on a phone, or no answer.
      }
      try {
        final info =
            await platform.networkInfo().timeout(const Duration(seconds: 2));
        for (final text in info.addresses) {
          source = LanAddress.parsePrivate(text);
          if (source != null) break;
        }
      } on Object {
        // Not on a phone.
      }
    }
    for (final address in offer.addresses) {
      try {
        final socket = await LanSockets.connect(
          address,
          offer.port,
          timeout: timeout,
          sourceAddress: source,
        );
        return await NoiseLink.initiate(
          SocketPipe(socket),
          NoiseCredentials.pairing(
            secret: offer.secret,
            prologue: SyncWire.pairingPrologue,
          ),
        );
      } on Object {
        continue;
      }
    }
    throw const SyncRefusedException(SyncRefusal.notHub);
  }
}
