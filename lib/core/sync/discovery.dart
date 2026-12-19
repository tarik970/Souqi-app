/// Finding the Hub on the shop's Wi-Fi (app 1.4, docs/sync-design.md §2.1).
library;

import 'dart:async';
import 'dart:math' as math;

import 'lan.dart' show LanSockets;
import 'sync_platform.dart';

/// How a [HubCandidate] was found.
enum HubFoundBy {
  /// The address the Hub had the last time this device spoke to it.
  lastKnown,

  /// Announced on the Wi-Fi under the shop's name (mDNS).
  nsd,

  /// The Wi-Fi's gateway: the Hub itself when its phone runs the hotspot.
  gateway,

  /// It answered when the device's own /24 was walked.
  probe,

  /// Typed, or scanned from the Hub's screen. Never produced here: it is
  /// what the pairing screen labels its own candidates with.
  manual,
}

/// An address on the local network where something answered on the sync
/// port. NOT YET THE HUB: see [HubDiscovery].
class HubCandidate {
  const HubCandidate({
    required this.address,
    required this.port,
    required this.how,
    this.txt = const {},
  });

  /// A private IPv4 address, "192.168.1.20".
  final String address;
  final int port;
  final HubFoundBy how;

  /// What an mDNS announcement carried (`v` = protocol version, `e` = the
  /// Hub's epoch); empty for the other ways. A hint, never a fact.
  final Map<String, String> txt;

  @override
  bool operator ==(Object other) =>
      other is HubCandidate &&
      other.address == address &&
      other.port == port &&
      other.how == how;

  @override
  int get hashCode => Object.hash(address, port, how);

  @override
  String toString() => 'HubCandidate($address:$port, ${how.name})';
}

/// "Does anything accept a connection at [ip]:[port] within [timeout]?"
/// Given by the caller, who owns the only socket factory (lan.dart).
typedef LanProbe = Future<bool> Function(String ip, int port, Duration timeout);

/// Finds where the Hub may be, in the order of the design — the first hit
/// wins:
///
///  1. the last known address,
///  2. mDNS: a `_souqi._tcp` service named after the shop,
///  3. the Wi-Fi's gateway at the sync port (the Hub's phone runs the
///     hotspot),
///  4. a walk of the /24 of each of this device's own private addresses,
///     at most [maxParallel] connections at a time.
///
/// THE LAST KNOWN ADDRESS IS NOT WAITED FOR (app 1.4.5). A Hub that is
/// still there answers within milliseconds, and then nothing else is asked.
/// One that is not — the router gave the Hub another address — would cost
/// its whole [directTimeout] before the search proper begins; so after
/// [lastKnownLead] steps 2–4 start while that question is still out. Its
/// answer counts whenever it comes.
///
/// Typing the address (or scanning the Hub's code again) is the screen's
/// business.
///
/// DISCOVERY IS NEVER TRUSTED. A candidate is only "something answered
/// there": anybody on the Wi-Fi can announce the shop's name, sit on the
/// gateway or listen on the port, and a last known address may belong to
/// another device today. Whatever answers must still prove it is this
/// shop's Hub in the handshake (§3.2) before a byte of the shop goes to
/// it. That is why [find] is a stream: a candidate that fails the handshake
/// is not the end, the next one follows.
///
/// THIS CLASS OPENS NO SOCKET. It asks through [probe], and it never asks
/// about an address outside the private ranges (10/8, 172.16/12,
/// 192.168/16, 169.254/16), about one of this device's own addresses, or —
/// in step 4 — outside the device's own /24.
class HubDiscovery {
  HubDiscovery({
    required this.platform,
    required this.probe,
    this.port = _defaultSyncPort,
    this.probeTimeout = const Duration(milliseconds: 300),
    this.directTimeout = const Duration(seconds: 1),
    this.nsdWait = const Duration(seconds: 2),
    this.lastKnownLead = const Duration(milliseconds: 250),
    this.maxParallel = 32,
    this.platformWait = const Duration(seconds: 1),
    this.onTried,
  })  : assert(port > 0 && port < 65536),
        assert(maxParallel > 0);

  /// The same number as `defaultSyncPort` (pairing_code.dart).
  static const int _defaultSyncPort = 48621;

  final SyncPlatform platform;
  final LanProbe probe;

  /// The port asked at the gateway and in the walk. (The last known address
  /// and an mDNS announcement carry their own.)
  final int port;

  /// For each address of the walk.
  final Duration probeTimeout;

  /// For an address there is a reason to believe in: the last known one,
  /// an announced one, the gateway.
  final Duration directTimeout;

  /// How long an mDNS answer is waited for before the next step.
  final Duration nsdWait;

  /// How long the last known address has the search to itself. After that
  /// the other steps start, whether it has answered or not.
  final Duration lastKnownLead;

  /// Connections at a time in the walk.
  final int maxParallel;

  /// How long Android is waited for — which network this is, starting and
  /// stopping the mDNS search (app 1.4.6). A call that never comes back
  /// must not hold up the steps that do not need it.
  final Duration platformWait;

  /// Told of every address that was asked and whether anything answered
  /// there (app 1.4.3, the connection check): what lets "the main device
  /// announces itself and nothing answers at its address" be told from "it
  /// is not here". It only listens — what it does changes nothing of the
  /// search, and what it throws is dropped.
  final void Function(HubFoundBy how, String address, int port, bool answered)?
      onTried;

  /// The Hub's mDNS name for a shop: `souqi-` and the first 8 characters of
  /// the shop id. The Hub registers under it, the others look for it.
  static String serviceNameFor(String shopId) =>
      'souqi-${shopId.length <= 8 ? shopId : shopId.substring(0, 8)}';

  /// Whether the announced name [found] is [expected] — or [expected] as
  /// Android renames it when the name is already on the network:
  /// "souqi-1a2b3c4d (2)". Letter case does not count (mDNS).
  static bool nameMatches(String found, String expected) {
    if (expected.isEmpty) return false;
    final name = found.toLowerCase();
    final wanted = expected.toLowerCase();
    if (!name.startsWith(wanted)) return false;
    if (name.length == wanted.length) return true;
    // "souqi-1a2b3c4d5" is another shop, not a copy of this one.
    final next = name.codeUnitAt(wanted.length);
    final letterOrDigit = (next >= 0x30 && next <= 0x39) ||
        (next >= 0x61 && next <= 0x7a) ||
        next == 0x2d;
    return !letterOrDigit;
  }

  /// Every address that answered, in the order of the steps.
  ///
  /// Nothing is asked before somebody listens, nothing new is asked while
  /// the listener is PAUSED — which is what `await for` does while its body
  /// runs the handshake — and cancelling stops the mDNS search and every
  /// question not yet asked (those already on their way end by their own
  /// timeout, [probeTimeout] at most in the walk). So:
  ///
  /// ```dart
  /// await for (final candidate in discovery.find(...)) {
  ///   if (await handshake(candidate)) break; // first hit wins
  /// }
  /// ```
  ///
  /// A listener that neither pauses nor cancels gets all four steps. The
  /// stream ends when they are done and never carries an error: a step
  /// that cannot run (no Wi-Fi, no mDNS on this phone, a probe that
  /// throws) is skipped.
  ///
  /// [nsdName] is the name to look for ([serviceNameFor]); null skips
  /// mDNS. [lastKnownPort] defaults to [port].
  Stream<HubCandidate> find({
    String? lastKnownAddress,
    int? lastKnownPort,
    String? nsdName,
  }) =>
      _Search(this, lastKnownAddress, lastKnownPort ?? port, nsdName)
          .out
          .stream;

  /// The first address that answers, or null when none did within
  /// [timeout]. The search is stopped either way.
  Future<HubCandidate?> first({
    String? lastKnownAddress,
    int? lastKnownPort,
    String? nsdName,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final candidates = StreamIterator(
      find(
        lastKnownAddress: lastKnownAddress,
        lastKnownPort: lastKnownPort,
        nsdName: nsdName,
      ),
    );
    try {
      final found =
          await candidates.moveNext().timeout(timeout, onTimeout: () => false);
      return found ? candidates.current : null;
    } finally {
      await candidates.cancel();
    }
  }
}

/// One run of [HubDiscovery.find].
class _Search {
  _Search(this._d, this._lastKnownAddress, this._lastKnownPort, this._nsdName) {
    out = StreamController<HubCandidate>(
      onListen: () => unawaited(_run()),
      onResume: _wakeUp,
      onCancel: _cancel,
    );
  }

  final HubDiscovery _d;
  final String? _lastKnownAddress;
  final int _lastKnownPort;
  final String? _nsdName;

  late final StreamController<HubCandidate> out;

  /// Cancelled, or finished.
  bool _stopped = false;

  /// Completed when a paused listener resumes, or leaves.
  Completer<void>? _resumed;

  /// Completed when the mDNS step has something to do.
  Completer<void>? _nsdNews;

  /// Set while a candidate is being delivered to the listener; completed
  /// once the listener has had it.
  Completer<void>? _handingOver;

  StreamSubscription<NsdEvent>? _nsdEvents;
  bool _nsdStarted = false;

  /// This device's own addresses: never asked.
  final Set<String> _own = {};

  /// "ip:port" already asked (the walk does not ask again) and already
  /// handed out (nothing is handed out twice).
  final Set<String> _asked = {};
  final Set<String> _given = {};

  /// "ip:port" whose question is out right now: one question to one address
  /// at a time (the last known address may also be the gateway, or the one
  /// mDNS announces).
  final Set<String> _flying = {};

  Future<void> _run() async {
    try {
      final info = await _networkInfo();
      for (final address in info.addresses) {
        final own = _privateIpv4(address);
        if (own != null) _own.add(own);
      }
      // A Hub that is still at its address answers long before the lead is
      // over, and the listener has it before anything else is asked. A dead
      // address is not waited for: its question stays out, the search goes
      // on beside it.
      final lastKnown = _askLastKnown();
      await _atMost(lastKnown, _d.lastKnownLead);
      await _askNsd();
      await _askGateway(info);
      await _walk(info);
      await lastKnown;
    } catch (_) {
      // Finding nothing is an answer; an error here helps nobody.
    } finally {
      await _stopNsd();
      if (!_stopped) {
        _stopped = true;
        unawaited(out.close());
      }
    }
  }

  Future<void> _cancel() {
    _stopped = true;
    _wakeUp();
    _nsdWakeUp();
    return _stopNsd();
  }

  void _wakeUp() {
    final waiting = _resumed;
    _resumed = null;
    if (waiting != null && !waiting.isCompleted) waiting.complete();
  }

  void _nsdWakeUp() {
    final waiting = _nsdNews;
    _nsdNews = null;
    if (waiting != null && !waiting.isCompleted) waiting.complete();
  }

  /// Nothing may be asked right now: a candidate is on its way to the
  /// listener, or the listener is paused over one.
  bool get _held => _handingOver != null || out.isPaused;

  /// Completes when [_held] may have changed (or the search was cancelled).
  Future<void> _released() =>
      (_handingOver ?? (_resumed ??= Completer<void>())).future;

  /// Waits while [_held]. False once the search is over. (A caller is told
  /// one turn later, so [_ask] checks again itself, without a gap.)
  Future<bool> _mayGoOn() async {
    while (!_stopped && _held) {
      await _released();
    }
    return !_stopped;
  }

  Future<LanNetworkInfo> _networkInfo() async {
    try {
      return await _d.platform.networkInfo().timeout(_d.platformWait);
    } catch (_) {
      return LanNetworkInfo.none;
    }
  }

  /// Asks [address]:[port] and hands it out when something answers.
  Future<void> _ask(
    String? address,
    int port,
    Duration timeout,
    HubFoundBy how, {
    Map<String, String> txt = const {},
  }) async {
    final ip = address == null ? null : _privateIpv4(address);
    if (ip == null || port < 1 || port > 65535) return;
    if (_own.contains(ip)) return;
    final key = '$ip:$port';
    if (_given.contains(key)) return;
    // From the last check to the question itself nothing else runs: a
    // search that was cancelled or paused a moment ago asks no more.
    while (true) {
      if (_stopped) return;
      if (!_held) break;
      await _released();
    }
    // Already being asked (the last known address, still out): its answer
    // is the answer.
    if (_flying.contains(key) || _given.contains(key)) return;
    _asked.add(key);
    _flying.add(key);
    bool answered;
    try {
      answered = await _d.probe(ip, port, timeout);
    } catch (_) {
      answered = false;
    } finally {
      _flying.remove(key);
    }
    try {
      _d.onTried?.call(how, ip, port, answered);
    } catch (_) {
      // A listener's trouble is not the search's.
    }
    if (!answered || _stopped || !_given.add(key)) return;
    // The listener gets it — and pauses for its handshake, or leaves —
    // before anything more is asked: the search holds until the event has
    // been delivered.
    final handingOver = _handingOver = Completer<void>();
    out.add(HubCandidate(address: ip, port: port, how: how, txt: txt));
    await Future<void>.delayed(Duration.zero);
    if (identical(_handingOver, handingOver)) _handingOver = null;
    handingOver.complete();
  }

  // ---- 1. The last known address --------------------------------------

  Future<void> _askLastKnown() => _ask(
        _lastKnownAddress,
        _lastKnownPort,
        _d.directTimeout,
        HubFoundBy.lastKnown,
      );

  /// Completes with [work], or after [time] when that is sooner. ([work]
  /// goes on either way.)
  Future<void> _atMost(Future<void> work, Duration time) {
    final done = Completer<void>();
    void finish() {
      if (!done.isCompleted) done.complete();
    }

    final timer = Timer(time, finish);
    unawaited(
      work.whenComplete(() {
        timer.cancel();
        finish();
      }),
    );
    return done.future;
  }

  // ---- 2. mDNS ----------------------------------------------------------

  Future<void> _askNsd() async {
    final wanted = _nsdName;
    if (wanted == null || wanted.isEmpty) return;
    if (!await _mayGoOn()) return;
    final found = <NsdService>[];
    var timeUp = false;
    Timer? patience;
    try {
      // Listening first: nothing found is missed.
      _nsdEvents = _d.platform.nsdEvents.listen(
        (event) {
          if (event.kind != NsdEventKind.found) return;
          if (!HubDiscovery.nameMatches(event.service.name, wanted)) return;
          found.add(event.service);
          _nsdWakeUp();
        },
        onError: (Object _) {},
      );
      _nsdStarted = true;
      if (!await _d.platform.nsdDiscoverStart().timeout(_d.platformWait)) {
        return;
      }
      patience = Timer(_d.nsdWait, () {
        timeUp = true;
        _nsdWakeUp();
      });
      // While the listener is paused over a candidate the search stays on:
      // what is announced meanwhile is kept for when it comes back.
      while (await _mayGoOn()) {
        if (found.isEmpty) {
          if (timeUp) break;
          await (_nsdNews ??= Completer<void>()).future;
          continue;
        }
        final service = found.removeAt(0);
        final hosts = service.hosts.isNotEmpty ? service.hosts : [?service.host];
        for (final host in hosts) {
          await _ask(
            host,
            service.port,
            _d.directTimeout,
            HubFoundBy.nsd,
            txt: service.txt,
          );
        }
      }
    } catch (_) {
      // mDNS does not work on this phone: the next steps do not need it.
    } finally {
      patience?.cancel();
      await _stopNsd();
    }
  }

  /// Stops listening and stops the search. Safe to call twice.
  Future<void> _stopNsd() async {
    final events = _nsdEvents;
    _nsdEvents = null;
    final started = _nsdStarted;
    _nsdStarted = false;
    try {
      await events?.cancel();
      if (started) {
        await _d.platform.nsdDiscoverStop().timeout(_d.platformWait);
      }
    } catch (_) {
      // It is stopped as far as this search is concerned.
    }
  }

  // ---- 3. The gateway -----------------------------------------------------

  Future<void> _askGateway(LanNetworkInfo info) =>
      _ask(info.gateway, _d.port, _d.directTimeout, HubFoundBy.gateway);

  // ---- 4. The walk --------------------------------------------------------

  Future<void> _walk(LanNetworkInfo info) async {
    final hosts = <String>[];
    final networks = <String>{};
    for (final own in _own) {
      final network = own.substring(0, own.lastIndexOf('.'));
      if (!networks.add(network)) continue;
      // .0 is the network and .255 its broadcast address: 254 hosts.
      for (var last = 1; last <= 254; last++) {
        final ip = '$network.$last';
        if (_own.contains(ip) || _asked.contains('$ip:${_d.port}')) continue;
        hosts.add(ip);
      }
    }
    if (hosts.isEmpty) return;
    var next = 0;
    Future<void> worker() async {
      while (await _mayGoOn()) {
        if (next >= hosts.length) return;
        final ip = hosts[next++];
        await _ask(ip, _d.port, _d.probeTimeout, HubFoundBy.probe);
      }
    }

    await Future.wait([
      for (var i = 0; i < math.min(_d.maxParallel, hosts.length); i++) worker(),
    ]);
  }
}

/// [text] in its plain form ("192.168.1.20") when it is an IPv4 address in
/// a private range — 10/8, 172.16/12, 192.168/16, 169.254/16 — else null.
String? _privateIpv4(String text) {
  final parts = text.trim().split('.');
  if (parts.length != 4) return null;
  final bytes = <int>[];
  for (final part in parts) {
    if (part.isEmpty || part.length > 3) return null;
    for (final unit in part.codeUnits) {
      if (unit < 0x30 || unit > 0x39) return null;
    }
    final value = int.parse(part);
    if (value > 255) return null;
    bytes.add(value);
  }
  final private = bytes[0] == 10 ||
      (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) ||
      (bytes[0] == 192 && bytes[1] == 168) ||
      (bytes[0] == 169 && bytes[1] == 254) ||
      // A test with real sockets on one machine: the app's own search.
      (bytes[0] == 127 && LanSockets.allowLoopbackForTests);
  return private ? bytes.join('.') : null;
}
