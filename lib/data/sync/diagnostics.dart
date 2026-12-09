import 'dart:async';
import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../core/sync/discovery.dart';
import '../../core/sync/link.dart';
import 'sync_protocol.dart';
import 'sync_store.dart';

/// WHAT THE SYNC REMEMBERS ABOUT ITS OWN CONNECTION (app 1.4.3) — the facts
/// behind Settings → Devices & sync → "Check the connection" and behind the
/// "update the app" lines. Everything here only LOOKS: nothing in this file
/// changes a row of the shop, opens a socket (lib/core/sync/lan.dart is the
/// one place that does) or stands between a cashier and a sale.
///
/// Three things:
///  - [SyncEchoes]: one small question to the main device over the session
///    that is open anyway — how long the answer takes, and what its clock
///    says;
///  - [ClientTrace] / [HubSearch]: what the last search for the main device
///    tried and what answered — so that "announced on the Wi-Fi but not
///    reachable" (a router that keeps devices apart) can be told from "not
///    there at all";
///  - [SyncSkew]: which of two devices that refuse each other for their
///    version is the older one.

// ---- The echo ---------------------------------------------------------------

/// The main device's answer to "are you there?".
class SyncEcho {
  const SyncEcho({required this.roundTrip, required this.hubAheadMs});

  /// From the question leaving this device to the answer arriving: the
  /// Wi-Fi both ways and the main device's own moment of work.
  final Duration roundTrip;

  /// The main device's clock minus this device's, in milliseconds, taken at
  /// the middle of the round trip (so it is good to about half of
  /// [roundTrip]). Positive = this device's clock is BEHIND.
  final int hubAheadMs;
}

class _EchoWait {
  _EchoWait(this.sentAtMs) : watch = Stopwatch()..start();

  /// This device's clock when the question left (epoch ms).
  final int sentAtMs;
  final Stopwatch watch;
  final Completer<SyncEcho?> done = Completer<SyncEcho?>();
}

/// THE ECHOES OF ONE CLIENT SESSION: `SyncMessageType.echo` out,
/// `SyncMessageType.echoBack` in. Beside the session's own exchange, never
/// inside it: the answer is picked out of the incoming messages wherever
/// the session happens to be reading, so a question never disturbs a push
/// or a pull that is under way — and never waits for one either.
///
/// The session opens it once the main device has greeted this device and
/// closes it when the connection ends; in between [ask] may be called by
/// anybody, any number of times.
class SyncEchoes {
  SyncLink? _link;
  int _id = 0;
  final Map<int, _EchoWait> _waiting = {};

  /// The main device greeted this device over [link]: it can be asked.
  void open(SyncLink link) => _link = link;

  bool get isOpen => _link != null && !_link!.isClosed;

  /// The connection ended: whoever still waits is told "no answer".
  void close() {
    _link = null;
    for (final wait in _waiting.values) {
      if (!wait.done.isCompleted) wait.done.complete(null);
    }
    _waiting.clear();
  }

  /// An `echoBack` arrived. Whatever is wrong with it is ignored: this must
  /// never end a session.
  void answered(SyncMessage message) {
    try {
      final json = message.json;
      final wait = _waiting.remove(json['id']);
      if (wait == null || wait.done.isCompleted) return;
      wait.watch.stop();
      final took = wait.watch.elapsed;
      final hubTime = json['time'];
      // The main device read its clock about half-way through.
      final middle = wait.sentAtMs + took.inMilliseconds ~/ 2;
      wait.done.complete(
        SyncEcho(
          roundTrip: took,
          hubAheadMs: hubTime is int ? hubTime - middle : 0,
        ),
      );
    } on Object {
      // Not an answer this version understands.
    }
  }

  /// Asks the main device once. Null when no connection is open, when it
  /// ends first, or when no answer comes within [wait].
  Future<SyncEcho?> ask({
    Duration wait = const Duration(seconds: 5),
    DateTime Function() now = DateTime.now,
  }) async {
    final link = _link;
    if (link == null || link.isClosed) return null;
    final id = ++_id;
    final waiting = _EchoWait(now().toUtc().millisecondsSinceEpoch);
    _waiting[id] = waiting;
    try {
      await link.send(SyncMessage.json(SyncMessageType.echo, {'id': id}));
    } on Object {
      _waiting.remove(id);
      return null;
    }
    final timer = Timer(wait, () {
      _waiting.remove(id);
      if (!waiting.done.isCompleted) waiting.done.complete(null);
    });
    try {
      return await waiting.done.future;
    } finally {
      timer.cancel();
    }
  }

  /// THE MAIN DEVICE'S ANSWER to an `echo` whose body is [question]: the
  /// same id, and its clock now.
  static SyncMessage answerTo(Map<String, Object?> question, DateTime now) =>
      SyncMessage.json(SyncMessageType.echoBack, {
        'id': question['id'],
        'time': now.toUtc().millisecondsSinceEpoch,
      });
}

// ---- The search -------------------------------------------------------------

/// One address a search asked.
class HubTry {
  HubTry({
    required this.how,
    required this.address,
    required this.port,
    required this.answered,
  });

  final HubFoundBy how;
  final String address;
  final int port;

  /// Something accepted a connection there.
  bool answered;

  /// What answered proved to be this shop's main device (true), or did not
  /// (false); null = it was not asked to (nothing answered, or an earlier
  /// address had already won).
  bool? accepted;
}

/// ONE SEARCH FOR THE MAIN DEVICE: what was tried, in order, and what
/// became of each.
class HubSearch {
  HubSearch(this.startedAt);

  final DateTime startedAt;
  DateTime? endedAt;

  /// The addresses there was a reason to ask (the last one, an announced
  /// one, the gateway), each with its answer — and every address of the
  /// walk that answered. At most [maxTries]; a search does not need more to
  /// be understood.
  final List<HubTry> tries = [];

  /// Addresses of the walk through the network that did not answer.
  int walked = 0;

  static const int maxTries = 40;

  bool get isOver => endedAt != null;

  HubTry? _of(HubFoundBy how, String address, int port) {
    for (final known in tries) {
      if (known.how == how && known.address == address && known.port == port) {
        return known;
      }
    }
    return null;
  }

  /// The discovery asked [address]:[port] (`HubDiscovery.onTried`).
  void tried(HubFoundBy how, String address, int port, bool answered) {
    if (how == HubFoundBy.probe && !answered) {
      walked++;
      return;
    }
    final known = _of(how, address, port);
    if (known != null) {
      known.answered = known.answered || answered;
      return;
    }
    if (tries.length >= maxTries) return;
    tries.add(
      HubTry(how: how, address: address, port: port, answered: answered),
    );
  }

  HubTry _entry(HubCandidate candidate) {
    final known = _of(candidate.how, candidate.address, candidate.port);
    if (known != null) return known..answered = true;
    final fresh = HubTry(
      how: candidate.how,
      address: candidate.address,
      port: candidate.port,
      answered: true,
    );
    tries.add(fresh);
    return fresh;
  }

  /// What answered at [candidate] did not shake hands as this shop's main
  /// device.
  void refused(HubCandidate candidate) => _entry(candidate).accepted = false;

  /// [candidate] is the main device: the connection is open.
  void accepted(HubCandidate candidate) => _entry(candidate).accepted = true;

  /// The main device announced itself on the Wi-Fi.
  bool get announced => tries.any((t) => t.how == HubFoundBy.nsd);

  bool get anyAnswered => tries.any((t) => t.answered);

  bool get anyAccepted => tries.any((t) => t.accepted == true);

  /// ANNOUNCED, AND SILENT: the main device says "I am here, at this
  /// address" and nothing answers there — nor anywhere else. The two
  /// devices are on one Wi-Fi that does not let them talk to each other.
  bool get announcedButSilent =>
      !anyAnswered &&
      tries.any((t) => t.how == HubFoundBy.nsd && !t.answered);

  /// Something answers, and none of it is this shop's main device.
  bool get onlyStrangers =>
      !anyAccepted && tries.any((t) => t.accepted == false);
}

/// WHAT A CLIENT'S RUNNING SYNC LAST DID TO FIND ITS MAIN DEVICE. Written
/// by `ClientRuntime` as it goes; read by the connection check.
class ClientTrace {
  /// The search that is under way; null between two.
  HubSearch? running;

  /// The last search that is over (whether it found anything or not).
  HubSearch? last;

  /// How many searches have ended since the app started.
  int searches = 0;

  /// How the connection that is open now — or the last one that was — was
  /// found, and where.
  HubFoundBy? foundBy;
  String? foundAt;

  HubSearch begin(DateTime at) => running = HubSearch(at);

  void end(HubSearch search, DateTime at) {
    search.endedAt = at;
    if (identical(running, search)) running = null;
    last = search;
    searches++;
  }

  void connected(HubSearch search, HubCandidate candidate) {
    search.accepted(candidate);
    foundBy = candidate.how;
    foundAt = '${candidate.address}:${candidate.port}';
  }
}

// ---- Versions ---------------------------------------------------------------

/// Which of two devices has the older app.
enum SkewSide {
  /// This device: update it.
  thisDevice,

  /// The other one: update that one.
  otherDevice,

  /// It cannot be told (a version that does not read as one): "update
  /// both".
  unknown,
}

/// What a device that was refused for its version said about itself.
class DeviceSkew {
  const DeviceSkew({
    required this.deviceNo,
    required this.app,
    required this.older,
    this.at,
  });

  final int deviceNo;

  /// Its app version as it said it ("1.4.2+10"); '' when it said none.
  final String app;

  /// Seen from the device that holds this record.
  final SkewSide older;

  /// When it last tried.
  final DateTime? at;
}

/// "UPDATE THE APP" — ON WHICH DEVICE? (docs/sync-design.md §13.) Two
/// devices whose protocol or schema differ refuse each other
/// (`SyncRefusal.version`); both go on selling and nothing is lost. What
/// they said to each other in that one exchange is kept here so that each
/// screen can name the device that has to be updated:
///
///  - the MAIN DEVICE keeps `skew:<N>` for a device N whose greeting it
///    refused (its app, protocol and schema, and when), until that device
///    is greeted;
///  - a DEVICE keeps `hub_app`: what the main device last said of itself —
///    in its greeting, or in its refusal.
///
/// Both are keys of the device's own `sync_state`: never synced, gone when
/// the device leaves the shop.
abstract final class SyncSkew {
  static const String _prefix = 'skew:';

  /// CLIENT: the main device's app, protocol and schema as it last said
  /// them (JSON `{app, v, schema}`).
  static const String hubApp = 'hub_app';

  static String keyOf(int deviceNo) => '$_prefix$deviceNo';

  /// `1.4.3+11` against `1.4.2+10`: negative when [a] is older, 0 when they
  /// are the same, positive when [a] is newer; null when one of them does
  /// not read as a version. The build number only decides between equal
  /// version numbers.
  static int? compareVersions(String a, String b) {
    final left = _parse(a);
    final right = _parse(b);
    if (left == null || right == null) return null;
    for (var i = 0; i < left.length || i < right.length; i++) {
      final l = i < left.length ? left[i] : 0;
      final r = i < right.length ? right[i] : 0;
      if (l != r) return l < r ? -1 : 1;
    }
    return 0;
  }

  /// [major, minor, patch…, build].
  static List<int>? _parse(String version) {
    final text = version.trim();
    if (text.isEmpty) return null;
    final plus = text.indexOf('+');
    final name = plus < 0 ? text : text.substring(0, plus);
    final build = plus < 0 ? '0' : text.substring(plus + 1);
    final parts = <int>[];
    for (final part in name.split('.')) {
      final value = int.tryParse(part);
      if (value == null || value < 0) return null;
      parts.add(value);
    }
    if (parts.isEmpty || parts.length > 4) return null;
    while (parts.length < 4) {
      parts.add(0);
    }
    parts.add(int.tryParse(build) ?? 0);
    return parts;
  }

  /// A version as a person reads it: "1.4.2" — the build number
  /// ("1.4.2+10") only when [other] has the same number without it.
  static String shown(String version, {String other = ''}) {
    String name(String text) {
      final plus = text.indexOf('+');
      return plus < 0 ? text : text.substring(0, plus);
    }

    final text = version.trim();
    return name(text) == name(other.trim()) ? text : name(text);
  }

  /// WHICH SIDE IS OLDER: the protocol decides where both said theirs, then
  /// the schema, then the app's version.
  static SkewSide older({
    required String mine,
    required String theirs,
    int? theirProtocol,
    int? theirSchema,
    int myProtocol = SyncProtocol.version,
    int? mySchema,
  }) {
    SkewSide by(int order) =>
        order < 0 ? SkewSide.thisDevice : SkewSide.otherDevice;
    if (theirProtocol != null && theirProtocol != myProtocol) {
      return by(myProtocol.compareTo(theirProtocol));
    }
    if (theirSchema != null && mySchema != null && theirSchema != mySchema) {
      return by(mySchema.compareTo(theirSchema));
    }
    final order = compareVersions(mine, theirs);
    return order == null || order == 0 ? SkewSide.unknown : by(order);
  }

  // ---- The main device ------------------------------------------------------

  /// MAIN DEVICE: device [deviceNo] greeted with a version this one does
  /// not talk to ([hello] is its greeting). Only for a device of the shop:
  /// one that was removed is told so at its next greeting anyway.
  static Future<void> noteRefused(
    DatabaseExecutor db,
    int deviceNo,
    Map<String, Object?> hello, {
    required DateTime now,
  }) async {
    try {
      final active = await db.query(
        'devices',
        columns: ['id'],
        where: 'device_no = ? AND is_hub = 0 AND revoked_at IS NULL',
        whereArgs: [deviceNo],
        limit: 1,
      );
      if (active.isEmpty) return;
      final app = hello['app'];
      final v = hello['v'];
      final schema = hello['schema'];
      await SyncStore(db).write(
        keyOf(deviceNo),
        jsonEncode({
          'app': app is String ? app : '',
          if (v is int) 'v': v,
          if (schema is int) 'schema': schema,
          'at': now.toUtc().millisecondsSinceEpoch,
        }),
      );
    } on Object {
      // A note for a screen: never a reason for the refusal itself to fail.
    }
  }

  /// MAIN DEVICE: device [deviceNo] was greeted — whatever was wrong with
  /// its version is over.
  static Future<void> clear(DatabaseExecutor db, int deviceNo) async {
    try {
      await db.delete(
        'sync_state',
        where: 'key = ?',
        whereArgs: [keyOf(deviceNo)],
      );
    } on Object {
      // As above.
    }
  }

  /// MAIN DEVICE: the devices of the shop that last greeted with a version
  /// this one refuses, by device number. [appVersion] and [schemaVersion]
  /// are this device's own.
  static Future<Map<int, DeviceSkew>> ofDevices(
    DatabaseExecutor db, {
    required String appVersion,
    int? schemaVersion,
  }) async {
    final said = await SyncStore(db).readPrefix(_prefix);
    if (said.isEmpty) return const {};
    final active = {
      for (final row in await db.query(
        'devices',
        columns: ['device_no'],
        where: 'is_hub = 0 AND revoked_at IS NULL',
      ))
        row['device_no']! as int,
    };
    final found = <int, DeviceSkew>{};
    for (final MapEntry(:key, :value) in said.entries) {
      final deviceNo = int.tryParse(key.substring(_prefix.length));
      if (deviceNo == null || !active.contains(deviceNo)) continue;
      final json = _json(value);
      if (json == null) continue;
      final app = json['app'] is String ? json['app']! as String : '';
      final at = json['at'];
      found[deviceNo] = DeviceSkew(
        deviceNo: deviceNo,
        app: app,
        older: older(
          mine: appVersion,
          theirs: app,
          theirProtocol: _int(json['v']),
          theirSchema: _int(json['schema']),
          mySchema: schemaVersion,
        ),
        at: at is int
            ? DateTime.fromMillisecondsSinceEpoch(at, isUtc: true)
            : null,
      );
    }
    return found;
  }

  // ---- A device of the shop -------------------------------------------------

  /// CLIENT: what the main device said of itself — [said] is its greeting
  /// (`helloOk`) or the details of its refusal. Written only when it
  /// changed; a message that names no app changes nothing.
  static Future<void> noteHub(
    DatabaseExecutor db,
    Map<String, Object?> said,
  ) async {
    try {
      final app = said['app'];
      if (app is! String || app.isEmpty) return;
      final v = said['v'];
      final schema = said['schema'];
      final text = jsonEncode({
        'app': app,
        if (v is int) 'v': v,
        if (schema is int) 'schema': schema,
      });
      final store = SyncStore(db);
      if (await store.readString(hubApp) != text) {
        await store.write(hubApp, text);
      }
    } on Object {
      // A note for a screen.
    }
  }

  /// CLIENT: the main device's app version as it last said it; null = it
  /// never said.
  static Future<String?> hubAppOf(DatabaseExecutor db) async {
    final json = _json(await SyncStore(db).read(hubApp));
    final app = json?['app'];
    return app is String && app.isNotEmpty ? app : null;
  }

  /// CLIENT: which of this device ([appVersion]) and its main device is the
  /// older one, by what the main device last said. Null = it never said.
  static Future<DeviceSkew?> withHub(
    DatabaseExecutor db, {
    required String appVersion,
    int? schemaVersion,
  }) async {
    final json = _json(await SyncStore(db).read(hubApp));
    final app = json?['app'];
    if (json == null || app is! String || app.isEmpty) return null;
    return DeviceSkew(
      deviceNo: 0,
      app: app,
      older: older(
        mine: appVersion,
        theirs: app,
        theirProtocol: _int(json['v']),
        theirSchema: _int(json['schema']),
        mySchema: schemaVersion,
      ),
    );
  }

  static int? _int(Object? value) => value is int ? value : null;

  static Map<String, Object?>? _json(Object? value) {
    if (value is! String) return null;
    try {
      final decoded = jsonDecode(value);
      return decoded is Map<String, Object?> ? decoded : null;
    } on FormatException {
      return null;
    }
  }
}
