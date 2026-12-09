import 'dart:async';

import 'package:sqflite/sqflite.dart';

import '../../core/sync/discovery.dart';
import '../../core/sync/sync_platform.dart';
import '../repositories/sync_repository.dart';
import 'device_repository.dart';
import 'diagnostics.dart';
import 'sync_runtime.dart';

/// "CHECK THE CONNECTION" (app 1.4.3, docs/sync-design.md §15.3): what a
/// shop's device can say about its own connection, gathered in one place
/// for the page under Settings → Devices & sync — and for the report the
/// owner copies to whoever helps him.
///
/// IT ONLY LOOKS. Every figure comes from what the running sync already
/// knows (its status, the trace of its last search, the device list) and
/// what the phone says about its Wi-Fi; the one thing that travels is a
/// single small question to the main device over the connection that is
/// open anyway (`ClientRuntime.echo`). No socket is opened here, no
/// permission asked, no row of the shop written.

// ---- A device of the shop ---------------------------------------------------

/// What stands between a device and its main device — the one sentence the
/// page starts with. In the order they are asked: the first that is true.
enum ClientVerdict {
  /// The sync is not running on this device.
  notRunning,

  /// Connected: the main device answers.
  connected,

  /// The main device answers and says no (`SyncStatus.problem`).
  problem,

  /// Android does not let the app reach the local network.
  noPermission,

  /// This device is on no Wi-Fi.
  noWifi,

  /// The first search since the app started is still under way.
  searching,

  /// The main device announces itself on this Wi-Fi and nothing answers at
  /// its address: the router keeps the devices apart.
  blocked,

  /// Something answers where the main device was, and it is not this
  /// shop's main device.
  stranger,

  /// Nothing announced, nothing answered.
  notFound,
}

class ClientCheck {
  const ClientCheck({
    required this.at,
    required this.verdict,
    required this.status,
    required this.network,
    required this.permission,
    required this.appVersion,
    this.identity,
    this.search,
    this.searching = false,
    this.foundBy,
    this.foundAt,
    this.echo,
    this.echoAsked = false,
    this.clockOffsetMs = 0,
    this.unsent = 0,
    this.skew,
  });

  final DateTime at;
  final ClientVerdict verdict;
  final SyncStatus status;
  final DeviceIdentity? identity;

  /// What the phone says about its Wi-Fi (`LanNetworkInfo.none` where it
  /// says nothing).
  final LanNetworkInfo network;
  final LocalNetworkPermission permission;

  /// The last search for the main device that is over; null = none yet.
  final HubSearch? search;

  /// A search is under way right now.
  final bool searching;

  /// How the connection that is open (or the last one) was found, and
  /// where.
  final HubFoundBy? foundBy;
  final String? foundAt;

  /// The main device's answer to the one question; null = none (not
  /// connected, or no answer in time — [echoAsked] tells the two apart).
  final SyncEcho? echo;
  final bool echoAsked;

  /// The main device's clock minus this device's as the sync last measured
  /// it (`local_state.clock_offset_ms`; 0 = they agree to within two
  /// seconds).
  final int clockOffsetMs;

  /// What this device made and the main device has not acknowledged, as
  /// the cashier counts it: the larger of what the running sync last
  /// counted and what the database says.
  final int unsent;

  final String appVersion;

  /// What the main device last said of its own app, and which of the two
  /// is older; null = it never said.
  final DeviceSkew? skew;

  /// The phone said something about its network at all (it does not on a
  /// device that is not Android).
  bool get networkKnown =>
      network.sdk > 0 || network.wifi || network.addresses.isNotEmpty;

  /// The clock difference to show: the fresh one where the main device
  /// just answered, else the one of the last sync. Positive = this device
  /// is BEHIND.
  int get hubAheadMs => echo?.hubAheadMs ?? clockOffsetMs;

  /// An answer that takes this long is worth a word.
  static const Duration slowAfter = Duration(milliseconds: 500);

  bool get isSlow => echo != null && echo!.roundTrip >= slowAfter;
}

// ---- The main device --------------------------------------------------------

enum HubVerdict {
  /// The sync is not running on this device.
  notRunning,

  /// No address on a Wi-Fi: nobody can reach it.
  noWifi,

  /// The notification (foreground service) that keeps it reachable with
  /// the screen off is gone.
  serviceOff,

  /// It listens; whoever is on the Wi-Fi can reach it.
  reachable,
}

/// One device of the shop as the main device sees its connection.
class DeviceReach {
  const DeviceReach({
    required this.device,
    required this.connected,
    this.address,
    this.skew,
  });

  final ShopDevice device;

  /// Its connection is open right now.
  final bool connected;

  /// Where it last connected from (`sync_peers.last_address`).
  final String? address;

  /// It last greeted with a version this device refuses.
  final DeviceSkew? skew;
}

class HubCheck {
  const HubCheck({
    required this.at,
    required this.verdict,
    required this.status,
    required this.network,
    required this.appVersion,
    this.identity,
    this.serviceRunning,
    this.batteryExempt,
    this.announced = false,
    this.devices = const [],
  });

  final DateTime at;
  final HubVerdict verdict;
  final SyncStatus status;
  final DeviceIdentity? identity;
  final LanNetworkInfo network;
  final String appVersion;

  /// The notification is up; null = it cannot be told on this device.
  final bool? serviceRunning;

  /// Android exempts the app from battery saving; null = unknown.
  final bool? batteryExempt;

  /// The Wi-Fi announcement is up.
  final bool announced;

  /// The shop's other devices, in the order of the device list.
  final List<DeviceReach> devices;

  int get connectedNow => devices.where((d) => d.connected).length;
}

// ---- Asking -----------------------------------------------------------------

class ConnectionChecker {
  ConnectionChecker({
    required this.db,
    required this.platform,
    required this.appVersion,
    this.schemaVersion,
    this.batteryExempt,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;

  final Database db;
  final SyncPlatform platform;
  final String appVersion;
  final int? schemaVersion;

  /// "Is the app exempt from battery saving?" — the phone's answer; null =
  /// nobody to ask.
  final Future<bool> Function()? batteryExempt;
  final DateTime Function() now;

  Future<LanNetworkInfo> _network() async {
    try {
      return await platform.networkInfo();
    } on Object {
      return LanNetworkInfo.none;
    }
  }

  Future<DeviceIdentity?> _identity() async {
    try {
      return await SyncRepository(db).identity();
    } on Object {
      return null;
    }
  }

  /// A DEVICE OF THE SHOP: where it stands with its main device.
  /// [runtime] is its running sync (null = not running).
  Future<ClientCheck> client(
    ClientRuntime? runtime, {
    Duration echoWait = const Duration(seconds: 5),
  }) async {
    final network = await _network();
    var permission = LocalNetworkPermission.notNeeded;
    try {
      // Read, never asked for: this page changes nothing.
      permission = await platform.localNetworkPermission();
    } on Object {
      // Not a phone that has it.
    }
    final identity = await _identity();
    var offset = 0;
    var unsent = 0;
    DeviceSkew? skew;
    try {
      offset = await SyncRepository(db).clockOffsetMs();
      unsent = (await SyncRepository(db).pendingUploads()).shown;
      skew = await SyncSkew.withHub(
        db,
        appVersion: appVersion,
        schemaVersion: schemaVersion,
      );
    } on Object {
      // What is not known is not shown.
    }
    if (runtime == null) {
      return ClientCheck(
        at: now(),
        verdict: ClientVerdict.notRunning,
        status: const SyncStatus(),
        identity: identity,
        network: network,
        permission: permission,
        appVersion: appVersion,
        clockOffsetMs: offset,
        unsent: unsent,
        skew: skew,
      );
    }
    SyncEcho? echo;
    var asked = false;
    if (runtime.isConnected) {
      asked = true;
      try {
        echo = await runtime.echo(wait: echoWait);
      } on Object {
        echo = null;
      }
    }
    // After the question: the status of the moment the answer came.
    final status = runtime.status;
    final trace = runtime.trace;
    final search = trace.last;
    final connected = echo != null ||
        (runtime.isConnected &&
            status.problem == null &&
            (status.phase == SyncPhase.upToDate ||
                status.phase == SyncPhase.syncing));
    final ClientVerdict verdict;
    if (connected) {
      verdict = ClientVerdict.connected;
    } else if (status.problem != null) {
      verdict = ClientVerdict.problem;
    } else if (permission == LocalNetworkPermission.denied) {
      verdict = ClientVerdict.noPermission;
    } else if ((network.sdk > 0 ||
            network.wifi ||
            network.addresses.isNotEmpty) &&
        !network.wifi) {
      verdict = ClientVerdict.noWifi;
    } else if (search == null) {
      verdict = ClientVerdict.searching;
    } else if (search.announcedButSilent) {
      verdict = ClientVerdict.blocked;
    } else if (search.onlyStrangers) {
      verdict = ClientVerdict.stranger;
    } else {
      verdict = ClientVerdict.notFound;
    }
    return ClientCheck(
      at: now(),
      verdict: verdict,
      status: status,
      identity: identity,
      network: network,
      permission: permission,
      search: search,
      searching: trace.running != null,
      foundBy: trace.foundBy,
      foundAt: trace.foundAt,
      echo: echo,
      echoAsked: asked,
      clockOffsetMs: offset,
      unsent: status.pending > unsent ? status.pending : unsent,
      appVersion: appVersion,
      skew: skew,
    );
  }

  /// "CHECK AGAIN" ON A DEVICE THAT IS NOT CONNECTED: has the sync look for
  /// the main device now (what "Sync now" does) and waits until that
  /// search is over, or a connection is open, or [wait] has passed.
  static Future<void> searchNow(
    ClientRuntime runtime, {
    Duration wait = const Duration(seconds: 25),
    Duration every = const Duration(milliseconds: 200),
  }) async {
    if (runtime.isConnected) return;
    final before = runtime.trace.searches;
    runtime.syncNow();
    final watch = Stopwatch()..start();
    while (watch.elapsed < wait) {
      if (runtime.isConnected || runtime.trace.searches > before) return;
      await Future<void>.delayed(every);
    }
  }

  /// THE MAIN DEVICE: whether the others can reach it, and when each of
  /// them last did. [runtime] is its running sync (null = not running).
  Future<HubCheck> hub(HubRuntime? runtime) async {
    final network = await _network();
    final identity = await _identity();
    bool? exempt;
    try {
      exempt = await batteryExempt?.call();
    } on Object {
      exempt = null;
    }
    var devices = const <DeviceReach>[];
    try {
      devices = await _devices(runtime);
    } on Object {
      // The list is shown by the page above; here it is only a detail.
    }
    if (runtime == null) {
      return HubCheck(
        at: now(),
        verdict: HubVerdict.notRunning,
        status: const SyncStatus(),
        identity: identity,
        network: network,
        appVersion: appVersion,
        batteryExempt: exempt,
        devices: devices,
      );
    }
    final status = runtime.status;
    bool? service;
    final notice = runtime.notice;
    if (notice != null && status.phase != SyncPhase.off) {
      try {
        // The same words it shows already: the notification is asked "are
        // you there?", not changed.
        service = await platform.hubServiceUpdate(
          title: notice.title,
          text: notice.text,
        );
      } on Object {
        service = null;
      }
    }
    final HubVerdict verdict;
    if (status.phase == SyncPhase.off) {
      verdict = HubVerdict.notRunning;
    } else if (status.addresses.isEmpty) {
      verdict = HubVerdict.noWifi;
    } else if (service == false) {
      verdict = HubVerdict.serviceOff;
    } else {
      verdict = HubVerdict.reachable;
    }
    return HubCheck(
      at: now(),
      verdict: verdict,
      status: status,
      identity: identity,
      network: network,
      appVersion: appVersion,
      serviceRunning: service,
      batteryExempt: exempt,
      announced: runtime.isAnnounced,
      devices: devices,
    );
  }

  Future<List<DeviceReach>> _devices(HubRuntime? runtime) async {
    final all = await DeviceRepository(db).devices();
    final addresses = {
      for (final row in await db.query(
        'sync_peers',
        columns: ['device_no', 'last_address'],
      ))
        row['device_no']! as int: row['last_address'] as String?,
    };
    final skews = await SyncSkew.ofDevices(
      db,
      appVersion: appVersion,
      schemaVersion: schemaVersion,
    );
    return [
      for (final device in all)
        if (device.isActive && !device.isHub)
          DeviceReach(
            device: device,
            connected: runtime?.isConnected(device.deviceNo) ?? false,
            address: addresses[device.deviceNo],
            skew: skews[device.deviceNo],
          ),
    ];
  }
}
