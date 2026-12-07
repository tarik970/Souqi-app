/// THE ONLY PLACE IN THE APP THAT MAY OPEN A SOCKET.
///
/// The owner's promise, printed in the app: "Souqi only talks to devices in
/// your shop; it never connects to the internet." This file is what makes
/// the promise checkable (docs/sync-design.md, Decisions Q16, §2.2):
///
///  - a connection is made only to an IPv4 LITERAL inside the private
///    ranges — a host name is refused without ever asking DNS;
///  - the Hub listens only on this device's own private addresses, never on
///    0.0.0.0, and drops at once a caller whose address is not private;
///  - test/sync/no_internet_test.dart fails when any other file under lib/
///    mentions a socket, an HTTP client or a name lookup.
///
/// So: need a connection? Add it HERE, behind [LanAddress.isPrivate], or
/// not at all.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// The sync port (§2.1). If it is taken the Hub listens on a free one, and
/// the QR and the discovery carry the real port.
const int defaultSyncPort = 48621;

/// An address that is not a device of the shop's own network: a public
/// address, a host name, IPv6, anything that is not a private IPv4 literal.
/// Thrown BEFORE any socket call is made.
class NotLanAddressException implements Exception {
  const NotLanAddressException(this.address);

  final String address;

  @override
  String toString() => 'NotLanAddressException($address)';
}

abstract final class LanAddress {
  /// Whether [address] can only be a device on the shop's own network:
  /// IPv4 in 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16 (RFC 1918) or
  /// 169.254.0.0/16 (link-local, what phones give each other when nobody
  /// hands out addresses).
  ///
  /// Everything else is NOT: public IPv4, every IPv6 address (also an
  /// IPv4-mapped one), multicast, broadcast, 0.0.0.0, the carrier's
  /// 100.64.0.0/10. Loopback (127.0.0.0/8) only while
  /// [LanSockets.allowLoopbackForTests] is on.
  static bool isPrivate(InternetAddress address) {
    if (address.type != InternetAddressType.IPv4) return false;
    final raw = address.rawAddress;
    if (raw.length != 4) return false;
    final a = raw[0];
    final b = raw[1];
    if (a == 10) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    if (a == 192 && b == 168) return true;
    if (a == 169 && b == 254) return true;
    if (a == 127) return LanSockets.allowLoopbackForTests;
    return false;
  }

  /// [text] as an IPv4 address when it is exactly four decimal numbers
  /// 0..255 with dots between them — no name, no IPv6, no spaces, no
  /// leading zeros (which some systems read as octal), no other spelling a
  /// resolver might accept. Null otherwise. Nothing is looked up.
  static InternetAddress? parseIpv4(String text) {
    final match = _dottedQuad.firstMatch(text);
    if (match == null) return null;
    final raw = Uint8List(4);
    for (var i = 0; i < 4; i++) {
      final part = match.group(i + 1)!;
      if (part.length > 1 && part.startsWith('0')) return null;
      final value = int.parse(part);
      if (value > 255) return null;
      raw[i] = value;
    }
    return InternetAddress.fromRawAddress(raw, type: InternetAddressType.IPv4);
  }

  static final RegExp _dottedQuad =
      RegExp(r'^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$');

  /// [text] as a private IPv4 address, or null.
  static InternetAddress? parsePrivate(String text) {
    final address = parseIpv4(text);
    return address != null && isPrivate(address) ? address : null;
  }
}

abstract final class LanSockets {
  /// FOR TESTS ONLY: counts 127.0.0.0/8 as private, so that a test can make
  /// a real connection on the machine it runs on. Nothing in lib/ turns it
  /// on (no_internet_test.dart checks).
  static bool allowLoopbackForTests = false;

  /// Connects to a device of the shop.
  ///
  /// [ip] must be a private IPv4 literal; anything else — `8.8.8.8`,
  /// `example.com`, `::1` — throws [NotLanAddressException] before any
  /// socket call and without a DNS lookup.
  ///
  /// [sourceAddress] is this device's own address on the Wi-Fi: the socket
  /// is bound to it, so the connection cannot leave through mobile data
  /// when Android decides that a Wi-Fi "without internet" is not worth
  /// using (§2.2). It must be private too.
  static Future<Socket> connect(
    String ip,
    int port, {
    Duration timeout = const Duration(seconds: 5),
    InternetAddress? sourceAddress,
  }) async {
    final address = LanAddress.parsePrivate(ip);
    if (address == null) throw NotLanAddressException(ip);
    if (sourceAddress != null && !LanAddress.isPrivate(sourceAddress)) {
      throw NotLanAddressException(sourceAddress.address);
    }
    if (port < 1 || port > 65535) {
      throw ArgumentError.value(port, 'port', 'a port is 1..65535');
    }
    final socket = await Socket.connect(
      address,
      port,
      sourceAddress: sourceAddress,
      timeout: timeout,
    );
    // What was asked for is what was connected; checked all the same.
    try {
      if (!LanAddress.isPrivate(socket.remoteAddress)) {
        throw NotLanAddressException(socket.remoteAddress.address);
      }
    } catch (_) {
      socket.destroy();
      rethrow;
    }
    return socket;
  }

  /// This device's private IPv4 addresses, the ones a router or a hotspot
  /// gave out first, link-local ones last. Empty with the Wi-Fi off.
  static Future<List<InternetAddress>> privateAddresses() async {
    final interfaces = await NetworkInterface.list(
      includeLoopback: allowLoopbackForTests,
      includeLinkLocal: true,
      type: InternetAddressType.IPv4,
    );
    final found = <InternetAddress>[];
    final seen = <String>{};
    for (final interface in interfaces) {
      for (final address in interface.addresses) {
        if (LanAddress.isPrivate(address) && seen.add(address.address)) {
          found.add(address);
        }
      }
    }
    int rank(InternetAddress address) {
      final a = address.rawAddress[0];
      return a == 169 ? 1 : (a == 127 ? 2 : 0);
    }

    return [
      for (var r = 0; r <= 2; r++) ...found.where((a) => rank(a) == r),
    ];
  }
}

/// The Hub's listener: one listening socket per private address of this
/// device, all on the same port.
///
/// Never 0.0.0.0: a phone with mobile data on has a public address too, and
/// a wildcard listener would answer on it.
class LanServer {
  LanServer._(this._wantedPort, this._listAddresses);

  /// Starts listening on [port] on every private address this device has
  /// now. With none (Wi-Fi off) the server is open and silent; call
  /// [refresh] when the network changes.
  ///
  /// If [port] is taken, a free one is used instead: read [LanServer.port].
  ///
  /// [addresses] replaces the list of this device's addresses — for tests.
  /// An address it returns that is not private is still never bound.
  static Future<LanServer> start({
    int port = defaultSyncPort,
    Future<List<InternetAddress>> Function()? addresses,
  }) async {
    if (port < 0 || port > 65535) {
      throw ArgumentError.value(port, 'port', 'a port is 0..65535');
    }
    final server =
        LanServer._(port, addresses ?? LanSockets.privateAddresses);
    await server.refresh();
    return server;
  }

  final int _wantedPort;
  final Future<List<InternetAddress>> Function() _listAddresses;
  final Map<String, ServerSocket> _listeners = {};
  final StreamController<Socket> _connections = StreamController<Socket>();
  int? _boundPort;
  bool _closed = false;
  Future<void> _work = Future<void>.value();

  /// The port every listener is on: the wanted one, or the free one taken
  /// in its place. (Before the first address could be bound: the wanted
  /// one.) Read it again after every [refresh]: when every listener was
  /// lost and new ones are opened, the choice is made anew.
  int get port => _boundPort ?? _wantedPort;

  /// The addresses listened on now.
  List<InternetAddress> get addresses =>
      [for (final listener in _listeners.values) listener.address];

  /// Callers from outside the private ranges that were dropped.
  int rejected = 0;

  /// Addresses that could not be bound at the last [refresh] (the port in
  /// use on that interface, the interface gone meanwhile).
  final List<String> failedAddresses = [];

  /// Accepted connections, each from a private address. One listener.
  Stream<Socket> get connections => _connections.stream;

  bool get isClosed => _closed;

  /// Reads this device's addresses again and opens / closes listeners to
  /// match: a hotspot turned on later, a Wi-Fi that changed.
  Future<void> refresh() {
    // One at a time, in the order asked.
    final next = _work.then((_) => _refresh());
    _work = next.then<void>((_) {}, onError: (_) {});
    return next;
  }

  Future<void> _refresh() async {
    if (_closed) return;
    final now = <String, InternetAddress>{
      for (final address in await _listAddresses())
        if (LanAddress.isPrivate(address)) address.address: address,
    };
    if (_closed) return;
    for (final gone
        in _listeners.keys.where((a) => !now.containsKey(a)).toList()) {
      await _closeListener(gone);
    }
    failedAddresses.clear();
    for (final entry in now.entries) {
      if (_closed) return;
      if (_listeners.containsKey(entry.key)) continue;
      final listener = await _bind(entry.value);
      if (listener == null) {
        failedAddresses.add(entry.key);
        continue;
      }
      if (_closed) {
        await listener.close();
        return;
      }
      _listeners[entry.key] = listener;
      listener.listen(
        _accept,
        // A listener that breaks (its interface went away) is forgotten;
        // the next refresh opens it again if the address is still there.
        onError: (Object _) => unawaited(_closeListener(entry.key)),
        onDone: () => _listeners.remove(entry.key),
      );
    }
    if (_listeners.isEmpty) _boundPort = null;
  }

  Future<ServerSocket?> _bind(InternetAddress address) async {
    final fixed = _boundPort;
    try {
      final listener = await ServerSocket.bind(address, fixed ?? _wantedPort);
      _boundPort = listener.port;
      return listener;
    } on SocketException {
      // Every listener shares one port (the QR carries one): once it is
      // chosen, an interface where it is taken is left out.
      if (fixed != null || _wantedPort == 0) return null;
    }
    try {
      final listener = await ServerSocket.bind(address, 0);
      _boundPort = listener.port;
      return listener;
    } on SocketException {
      return null;
    }
  }

  void _accept(Socket socket) {
    var private = false;
    try {
      private = LanAddress.isPrivate(socket.remoteAddress);
    } catch (_) {
      // Gone already.
    }
    if (!private || _closed) {
      if (!private) rejected++;
      socket.destroy();
      return;
    }
    _connections.add(socket);
  }

  Future<void> _closeListener(String address) async {
    final listener = _listeners.remove(address);
    if (listener == null) return;
    try {
      await listener.close();
    } catch (_) {
      // Closed is closed.
    }
  }

  /// Stops listening. Connections already accepted stay open: they belong
  /// to whoever took them from [connections].
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _work;
    for (final address in _listeners.keys.toList()) {
      await _closeListener(address);
    }
    // Not awaited: it completes only once somebody listens.
    unawaited(_connections.close());
  }
}
