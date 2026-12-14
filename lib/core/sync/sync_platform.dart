/// What the sync between the shop's devices (app 1.4) needs from Android:
/// what the Wi-Fi looks like from this device, the Hub's name on it (mDNS),
/// the foreground service that keeps the Hub awake, and Android 17's
/// local-network permission.
///
/// Its own channels, no plugin (like the printer): "souqi/sync" and the
/// event channel "souqi/sync/nsd" — android/app/src/main/kotlin/com/souqi/
/// souqi/SyncChannel.kt and HubService.kt — registered on the app's engine
/// only: the background worker never syncs.
///
/// NOTHING HERE OPENS A SOCKET. Sockets have one home, lib/core/sync/
/// lan.dart, which refuses every address outside the private ranges.
///
/// On anything that is not Android (the tests on Windows, a desktop Hub one
/// day) the channel has nobody behind it, and [ChannelSyncPlatform] answers
/// "no network information, no mDNS, no service, permission not needed"
/// instead of throwing: the engine above it is pure Dart and still works
/// with an address typed by hand.
library;

import 'dart:async';

import 'package:flutter/services.dart';

/// The local network as this device sees it.
class LanNetworkInfo {
  const LanNetworkInfo({
    required this.wifi,
    required this.addresses,
    this.gateway,
    this.hotspot = false,
    this.model = '',
    this.sdk = 0,
  });

  /// Nothing is known: not Android, or nothing is connected.
  static const none = LanNetworkInfo(wifi: false, addresses: []);

  /// A local network is up: this device is on a Wi-Fi (or a cable), or runs
  /// a hotspot itself. Mobile data never counts.
  final bool wifi;

  /// This device runs the hotspot (a guess from the interface list: an
  /// address on a Wi-Fi interface that belongs to no network it joined).
  final bool hotspot;

  /// This device's own private IPv4 addresses on those networks ("192.168.
  /// 1.23"). Never an address of the mobile operator, although operators
  /// hand out private ones too.
  final List<String> addresses;

  /// The Wi-Fi's default gateway, when it is a private IPv4 address. On a
  /// phone's hotspot that is the phone itself — the reliable way to find a
  /// Hub that runs the hotspot.
  final String? gateway;

  /// "Samsung SM-A145F": the name the owner sees in the device list.
  final String model;

  /// Android's API level (0 where there is no Android).
  final int sdk;

  @override
  String toString() =>
      'LanNetworkInfo(wifi: $wifi, hotspot: $hotspot, addresses: $addresses, '
      'gateway: $gateway, model: $model, sdk: $sdk)';
}

/// A `_souqi._tcp` service: the Hub's announcement on the Wi-Fi.
class NsdService {
  const NsdService({
    required this.name,
    this.host,
    this.port = 0,
    this.txt = const {},
    this.hosts = const [],
  });

  /// `souqi-<first 8 characters of the shop id>`; Android appends " (2)"
  /// when the name is already taken on the network.
  final String name;

  /// Its private IPv4 address; null when it announced none (or for a
  /// service that was lost).
  final String? host;

  /// Every private IPv4 address it announced; [host] is the first.
  final List<String> hosts;

  final int port;

  /// `v` = protocol version, `e` = the Hub's epoch. Announced, so NOT
  /// trusted: anybody on the Wi-Fi can announce anything.
  final Map<String, String> txt;

  @override
  String toString() => 'NsdService($name, $host:$port, $txt)';
}

enum NsdEventKind { found, lost }

/// A service appeared (resolved: it has its address and port) or went.
class NsdEvent {
  const NsdEvent(this.kind, this.service);

  const NsdEvent.found(this.service) : kind = NsdEventKind.found;

  const NsdEvent.lost(this.service) : kind = NsdEventKind.lost;

  final NsdEventKind kind;
  final NsdService service;

  @override
  String toString() => 'NsdEvent(${kind.name}, $service)';
}

/// Android 17's "reach devices on the local network" permission.
enum LocalNetworkPermission {
  granted,

  /// Refused — or needed and missing from the build. LAN connections time
  /// out; the screen should send the owner to the app's permissions
  /// ("Nearby devices").
  denied,

  /// This Android (or this build's target) does not have the permission:
  /// the local network is open to the app as it is.
  notNeeded,
}

/// A real failure on the Android side (never "already registered" or "not
/// running" — those are not errors).
class SyncPlatformException implements Exception {
  const SyncPlatformException(this.code, [this.message]);

  /// `NSD_UNAVAILABLE`, `NSD_ARGUMENT`, `NSD_REGISTER_FAILED`,
  /// `NSD_DISCOVERY_FAILED`, `HUB_SERVICE_FAILED`, `FAILED`.
  final String code;
  final String? message;

  @override
  String toString() => 'SyncPlatformException($code, $message)';
}

/// Every call may be repeated: registering what is registered, stopping
/// what is not running and so on change nothing and do not throw.
abstract class SyncPlatform {
  Future<LanNetworkInfo> networkInfo();

  /// Announces the Hub as `_souqi._tcp` under [name]. Returns the name
  /// Android registered (it may have added " (2)"), or null where there is
  /// no mDNS. A new call replaces the announcement before it.
  Future<String?> nsdRegister({
    required String name,
    required int port,
    Map<String, String> txt = const {},
  });

  Future<void> nsdUnregister();

  /// What [nsdDiscoverStart] finds, while somebody listens. Listen BEFORE
  /// starting; a listener that leaves stops the search.
  Stream<NsdEvent> get nsdEvents;

  /// Starts looking for `_souqi._tcp` services (and holds the Wi-Fi
  /// multicast lock until [nsdDiscoverStop]). False where there is no mDNS.
  Future<bool> nsdDiscoverStart();

  Future<void> nsdDiscoverStop();

  /// The Hub's foreground service: a permanent notification with [title]
  /// and [text] — in the app's language; the Android side holds no text —
  /// a Wi-Fi lock and a wake lock. [channelName] is what the phone's
  /// notification settings call it (the title when left out). Call it with
  /// the app on screen. When it runs already only the texts change.
  Future<void> hubServiceStart({
    required String title,
    required String text,
    String? channelName,
  });

  /// New texts ("Souqi Hub · 3 devices"). False when the service is not
  /// running — Android may have ended it; nothing is started.
  Future<bool> hubServiceUpdate({required String title, required String text});

  Future<void> hubServiceStop();

  /// The state of the local-network permission; with [request] the user is
  /// asked when it is needed and not yet granted, and the answer comes when
  /// they have decided.
  Future<LocalNetworkPermission> localNetworkPermission({bool request = false});

  /// Keeps every socket of the app on the Wi-Fi this phone has joined, even
  /// when Android made mobile data the default network — which it does on a
  /// Wi-Fi without internet, i.e. on the usual shop router. True when a
  /// Wi-Fi is bound now; while on, the binding follows the Wi-Fi as it
  /// comes and goes. For a CLIENT; the Hub only answers and needs none.
  Future<bool> bindToWifi(bool on);

  /// THE WI-FI CAME OR WENT (app 1.4.5) while [bindToWifi] is on: true when
  /// a Wi-Fi is bound now, false when the one that was is lost. What a
  /// client looks for the Hub again by, at once, instead of at its next
  /// turn. Only a hint — nothing is ever decided on it. Never an error;
  /// where nobody can tell (not Android), nothing ever comes.
  Stream<bool> get wifiChanges;
}

/// The real one.
class ChannelSyncPlatform implements SyncPlatform {
  ChannelSyncPlatform();

  static const _channel = MethodChannel('souqi/sync');

  /// The event channel's name. Spoken to by hand (see [nsdEvents]).
  static const _nsdName = 'souqi/sync/nsd';
  static const _nsdControl = MethodChannel(_nsdName);
  static const _codec = StandardMethodCodec();

  StreamController<NsdEvent>? _nsd;

  /// [missing] is the answer where nobody is behind the channel.
  static Future<T> _call<T>(
    String method,
    Object? arguments, {
    required T missing,
    required T Function(Object? value) read,
  }) async {
    try {
      return read(await _channel.invokeMethod<Object?>(method, arguments));
    } on MissingPluginException {
      return missing;
    } on PlatformException catch (e) {
      throw SyncPlatformException(e.code, e.message);
    }
  }

  @override
  Future<LanNetworkInfo> networkInfo() => _call(
        'networkInfo',
        null,
        missing: LanNetworkInfo.none,
        read: (value) {
          if (value is! Map) return LanNetworkInfo.none;
          return LanNetworkInfo(
            wifi: value['wifi'] == true,
            hotspot: value['hotspot'] == true,
            addresses: _strings(value['addresses']),
            gateway: _text(value['gateway']),
            model: _text(value['model']) ?? '',
            sdk: value['sdk'] is int ? value['sdk'] as int : 0,
          );
        },
      );

  @override
  Future<String?> nsdRegister({
    required String name,
    required int port,
    Map<String, String> txt = const {},
  }) =>
      _call<String?>(
        'nsdRegister',
        {'name': name, 'port': port, 'txt': txt},
        missing: null,
        read: (value) => _text(value) ?? name,
      );

  @override
  Future<void> nsdUnregister() =>
      _call<void>('nsdUnregister', null, missing: null, read: (_) {});

  /// The event channel, spoken to by hand instead of through `EventChannel`:
  /// that class reports a channel nobody is behind as a Flutter error, and
  /// here it is a normal state (not Android).
  @override
  Stream<NsdEvent> get nsdEvents =>
      (_nsd ??= StreamController<NsdEvent>.broadcast(
        onListen: _listenNsd,
        onCancel: _cancelNsd,
      ))
          .stream;

  Future<void> _listenNsd() async {
    final controller = _nsd!;
    ServicesBinding.instance.defaultBinaryMessenger.setMessageHandler(
      _nsdName,
      (ByteData? message) async {
        // Null is the platform's "end of stream"; the search can be
        // started again on the same stream, so it is not closed.
        if (message == null || controller.isClosed) return null;
        try {
          final event = parseNsdEvent(_codec.decodeEnvelope(message));
          if (event != null) controller.add(event);
        } on PlatformException catch (e) {
          controller.addError(SyncPlatformException(e.code, e.message));
        }
        return null;
      },
    );
    try {
      await _nsdControl.invokeMethod<void>('listen');
    } on MissingPluginException {
      // Not Android: a stream on which nothing ever comes.
    } on PlatformException catch (e) {
      if (!controller.isClosed) {
        controller.addError(SyncPlatformException(e.code, e.message));
      }
    }
  }

  Future<void> _cancelNsd() async {
    ServicesBinding.instance.defaultBinaryMessenger
        .setMessageHandler(_nsdName, null);
    try {
      await _nsdControl.invokeMethod<void>('cancel');
    } on MissingPluginException {
      // Nothing was listening on the other side either.
    } on PlatformException {
      // "No active stream to cancel": then it is cancelled.
    }
  }

  @override
  Future<bool> nsdDiscoverStart() => _call(
        'nsdDiscoverStart',
        null,
        missing: false,
        read: (value) => value == true,
      );

  @override
  Future<void> nsdDiscoverStop() =>
      _call<void>('nsdDiscoverStop', null, missing: null, read: (_) {});

  @override
  Future<void> hubServiceStart({
    required String title,
    required String text,
    String? channelName,
  }) =>
      _call<void>(
        'hubServiceStart',
        {'title': title, 'text': text, 'channelName': channelName},
        missing: null,
        read: (_) {},
      );

  @override
  Future<bool> hubServiceUpdate({
    required String title,
    required String text,
  }) =>
      _call(
        'hubServiceUpdate',
        {'title': title, 'text': text},
        missing: false,
        read: (value) => value == true,
      );

  @override
  Future<void> hubServiceStop() =>
      _call<void>('hubServiceStop', null, missing: null, read: (_) {});

  @override
  Future<LocalNetworkPermission> localNetworkPermission({
    bool request = false,
  }) =>
      _call(
        'localNetworkPermission',
        {'request': request},
        missing: LocalNetworkPermission.notNeeded,
        read: (value) => switch (value) {
          'granted' => LocalNetworkPermission.granted,
          'denied' => LocalNetworkPermission.denied,
          _ => LocalNetworkPermission.notNeeded,
        },
      );

  @override
  Future<bool> bindToWifi(bool on) => _call(
        'bindToWifi',
        {'on': on},
        missing: false,
        read: (value) => value == true,
      );

  /// One for the whole app, as the channel is: the Android side calls
  /// "wifiChanged" on "souqi/sync" with true or false. Listened to from the
  /// first time somebody asks and never taken off again — a runtime that
  /// ends and the one that follows it (the app starting again in place)
  /// must not undo each other's listening.
  static StreamController<bool>? _wifi;

  @override
  Stream<bool> get wifiChanges {
    final existing = _wifi;
    if (existing != null) return existing.stream;
    final controller = _wifi = StreamController<bool>.broadcast();
    try {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'wifiChanged') controller.add(call.arguments == true);
        return null;
      });
    } on Object {
      // No engine to listen on (a plain Dart test): nothing ever comes.
    }
    return controller.stream;
  }

  /// One event of "souqi/sync/nsd" as the Android side sends it:
  /// `{event: "found"|"lost", name, host, hosts, port, txt}`. Null for
  /// anything else — what comes from the network is never taken on trust,
  /// not even its shape.
  static NsdEvent? parseNsdEvent(Object? raw) {
    if (raw is! Map) return null;
    final name = _text(raw['name']);
    if (name == null) return null;
    final kind = switch (raw['event']) {
      'found' => NsdEventKind.found,
      'lost' => NsdEventKind.lost,
      _ => null,
    };
    if (kind == null) return null;
    final hosts = _strings(raw['hosts']);
    final host = _text(raw['host']) ?? (hosts.isEmpty ? null : hosts.first);
    final port = raw['port'];
    final txt = <String, String>{};
    final rawTxt = raw['txt'];
    if (rawTxt is Map) {
      rawTxt.forEach((key, value) {
        if (key is String && value is String) txt[key] = value;
      });
    }
    return NsdEvent(
      kind,
      NsdService(
        name: name,
        host: host,
        hosts: [
          ?host,
          for (final other in hosts)
            if (other != host) other,
        ],
        port: port is int && port > 0 && port < 65536 ? port : 0,
        txt: txt,
      ),
    );
  }

  static String? _text(Object? value) =>
      value is String && value.isNotEmpty ? value : null;

  static List<String> _strings(Object? value) => value is List
      ? [
          for (final item in value)
            if (item is String && item.isNotEmpty) item,
        ]
      : const [];
}
