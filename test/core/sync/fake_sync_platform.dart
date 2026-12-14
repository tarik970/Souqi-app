import 'dart:async';

import 'package:souqi/core/sync/sync_platform.dart';

/// The Android side of the sync, in memory: a test (or the multi-device
/// simulator) says what the Wi-Fi looks like and what is announced on it,
/// and reads back what the app asked for.
///
/// It behaves like the real one where that matters: every call can be
/// repeated, mDNS events only arrive while a search runs, and a listener
/// that leaves stops the search.
class FakeSyncPlatform implements SyncPlatform {
  // ---- What the test sets ------------------------------------------------

  LanNetworkInfo info = LanNetworkInfo.none;

  /// Thrown by [networkInfo] when set.
  Object? networkInfoError;

  /// False = a platform without mDNS (not Android).
  bool nsdAvailable = true;

  /// Thrown by [nsdDiscoverStart] / [nsdRegister] when set.
  Object? nsdError;

  /// What is "on the Wi-Fi": announced to every search as it starts.
  final announced = <NsdService>[];

  /// Called when a search starts (after [announced] went out).
  void Function()? onDiscoverStart;

  /// The name [nsdRegister] answers with instead of the one asked for
  /// (Android's "name (2)").
  String? registeredAs;

  /// Thrown by [hubServiceStart] when set.
  Object? hubServiceError;

  LocalNetworkPermission permission = LocalNetworkPermission.notNeeded;

  /// What the user answers when asked.
  bool grantOnRequest = true;

  /// A Wi-Fi this device has joined, for [bindToWifi].
  bool wifiToBind = true;

  // ---- What the test reads -------------------------------------------------

  /// Every call, in order: "networkInfo", "nsdDiscoverStart", …
  final calls = <String>[];

  /// The Hub's announcement, while registered.
  NsdService? registered;

  bool discovering = false;
  int discoverStarts = 0;
  int discoverStops = 0;

  /// Listeners on [nsdEvents] now.
  int nsdListeners = 0;

  /// The foreground service's notification, while it runs.
  ({String title, String text, String? channelName})? hubService;

  int permissionRequests = 0;

  /// [bindToWifi] is on (whether or not a Wi-Fi is there to bind).
  bool wifiBinding = false;

  late final StreamController<NsdEvent> _events =
      StreamController<NsdEvent>.broadcast(
    onListen: () => nsdListeners++,
    onCancel: () {
      nsdListeners--;
      // As on Android: a search nobody hears is stopped.
      if (discovering) {
        discovering = false;
        discoverStops++;
      }
    },
  );

  /// Something appears on (or leaves) the Wi-Fi. Heard only by a running
  /// search.
  void emit(NsdEvent event) {
    if (discovering && !_events.isClosed) _events.add(event);
  }

  /// A service appears: kept in [announced] and told to a running search.
  void announce(NsdService service) {
    announced.add(service);
    emit(NsdEvent.found(service));
  }

  @override
  Future<LanNetworkInfo> networkInfo() async {
    calls.add('networkInfo');
    final error = networkInfoError;
    if (error != null) throw error;
    return info;
  }

  @override
  Future<String?> nsdRegister({
    required String name,
    required int port,
    Map<String, String> txt = const {},
  }) async {
    calls.add('nsdRegister');
    if (!nsdAvailable) return null;
    final error = nsdError;
    if (error != null) throw error;
    final given = registeredAs ?? name;
    registered = NsdService(name: given, port: port, txt: Map.of(txt));
    return given;
  }

  @override
  Future<void> nsdUnregister() async {
    calls.add('nsdUnregister');
    registered = null;
  }

  @override
  Stream<NsdEvent> get nsdEvents => _events.stream;

  @override
  Future<bool> nsdDiscoverStart() async {
    calls.add('nsdDiscoverStart');
    if (!nsdAvailable) return false;
    final error = nsdError;
    if (error != null) throw error;
    if (discovering) return true;
    discovering = true;
    discoverStarts++;
    for (final service in List.of(announced)) {
      emit(NsdEvent.found(service));
    }
    onDiscoverStart?.call();
    return true;
  }

  @override
  Future<void> nsdDiscoverStop() async {
    calls.add('nsdDiscoverStop');
    if (!discovering) return;
    discovering = false;
    discoverStops++;
  }

  @override
  Future<void> hubServiceStart({
    required String title,
    required String text,
    String? channelName,
  }) async {
    calls.add('hubServiceStart');
    final error = hubServiceError;
    if (error != null) throw error;
    hubService = (
      title: title,
      text: text,
      channelName: channelName ?? hubService?.channelName,
    );
  }

  @override
  Future<bool> hubServiceUpdate({
    required String title,
    required String text,
  }) async {
    calls.add('hubServiceUpdate');
    final running = hubService;
    if (running == null) return false;
    hubService = (title: title, text: text, channelName: running.channelName);
    return true;
  }

  @override
  Future<void> hubServiceStop() async {
    calls.add('hubServiceStop');
    hubService = null;
  }

  @override
  Future<LocalNetworkPermission> localNetworkPermission({
    bool request = false,
  }) async {
    calls.add('localNetworkPermission');
    if (request && permission == LocalNetworkPermission.denied) {
      permissionRequests++;
      if (grantOnRequest) permission = LocalNetworkPermission.granted;
    }
    return permission;
  }

  @override
  Future<bool> bindToWifi(bool on) async {
    calls.add('bindToWifi');
    wifiBinding = on;
    return on && wifiToBind;
  }

  final StreamController<bool> _wifi = StreamController<bool>.broadcast();

  @override
  Stream<bool> get wifiChanges => _wifi.stream;

  /// The Wi-Fi came ([on]) or went, as Android would say it.
  void wifiChanged(bool on) {
    wifiToBind = on;
    if (!_wifi.isClosed) _wifi.add(on);
  }

  /// Ends the event streams (a test's tear-down).
  Future<void> dispose() async {
    await _events.close();
    await _wifi.close();
  }
}
