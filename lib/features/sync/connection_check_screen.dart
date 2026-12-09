import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/logging/error_log.dart';
import '../../core/providers.dart';
import '../../core/sync/discovery.dart';
import '../../core/sync/pairing_code.dart' show defaultSyncPort;
import '../../data/db/app_database.dart';
import '../../data/db/sync_schema.dart';
import '../../data/repositories/sync_repository.dart';
import '../../data/sync/connection_check.dart';
import '../../data/sync/diagnostics.dart';
import '../../data/sync/sync_runtime.dart';
import '../../l10n/generated/app_localizations.dart';
import '../backup/backup_providers.dart';
import '../customers/customers_providers.dart';
import '../debts/report/report_providers.dart';
import 'sync_providers.dart';
import 'sync_text.dart';

/// "CHECK THE CONNECTION" (app 1.4.3, docs/sync-design.md §15.3) — the page
/// under Settings → Devices & sync, on a device of the shop and on its main
/// device: one sentence that says whether the devices reach each other,
/// what to do when they do not, the facts behind it, and a button that
/// copies all of it as plain text for whoever helps the owner.
///
/// THE PAGE ONLY LOOKS (`ConnectionChecker`). The words are made once, by
/// [clientCheckText] / [hubCheckText], and both the page and the copied
/// report are those words — the report can never say something the owner
/// did not see.

// ---- The words ----------------------------------------------------------------

/// A line of the page.
class CheckLine {
  const CheckLine(this.text, {this.warn = false, this.keyName});

  final String text;

  /// Something to act on: shown in the warning colour.
  final bool warn;

  /// The widget key of the line, for the tests.
  final String? keyName;
}

class CheckSection {
  const CheckSection(this.title, this.lines);

  final String title;
  final List<CheckLine> lines;
}

/// Everything a check says.
class CheckText {
  const CheckText({
    required this.tone,
    required this.headline,
    required this.hints,
    required this.sections,
    required this.role,
    this.shop,
  });

  final SyncTone tone;

  /// The one sentence.
  final String headline;

  /// What to do about it, in order.
  final List<String> hints;
  final List<CheckSection> sections;

  /// "Role: main device" — for the report.
  final String role;

  /// "Shop: 1a2b…" — the first characters of the shop's id, never all of
  /// it; null where there is no shop.
  final String? shop;
}

/// "192.168.1.20" — with the port only when it is not the usual one.
String _place(String address, [int? port]) {
  if (port != null) {
    return port == defaultSyncPort || port == 0 ? address : '$address:$port';
  }
  const usual = ':$defaultSyncPort';
  return address.endsWith(usual)
      ? address.substring(0, address.length - usual.length)
      : address;
}

String _stepName(AppLocalizations l10n, HubFoundBy how) => switch (how) {
      HubFoundBy.lastKnown => l10n.diagConnStepLastKnown,
      HubFoundBy.nsd => l10n.diagConnStepNsd,
      HubFoundBy.gateway => l10n.diagConnStepGateway,
      HubFoundBy.probe => l10n.diagConnStepProbe,
      HubFoundBy.manual => l10n.diagConnStepManual,
    };

/// "40 seconds", "3 minutes", "2 hours", "5 days".
String _span(AppLocalizations l10n, int milliseconds) {
  final time = Duration(milliseconds: milliseconds.abs());
  if (time.inSeconds < 60) return l10n.diagConnDurSeconds(time.inSeconds);
  if (time.inMinutes < 60) return l10n.diagConnDurMinutes(time.inMinutes);
  if (time.inHours < 24) return l10n.diagConnDurHours(time.inHours);
  return l10n.diagConnDurDays(time.inDays);
}

String? _shopLine(AppLocalizations l10n, DeviceIdentity? identity) {
  final shop = identity?.shopId;
  if (shop == null) return null;
  final text = SyncSchema.uuidText(shop);
  return l10n.diagConnReportShop(text.length <= 4 ? text : text.substring(0, 4));
}

List<CheckLine> _phoneLines(
  AppLocalizations l10n,
  String appVersion,
  String model,
  int sdk, {
  String? hubApp,
}) =>
    [
      CheckLine(
        hubApp == null
            ? l10n.diagConnVersionMine(appVersion)
            : l10n.diagConnVersions(appVersion, hubApp),
        keyName: 'conn-versions',
      ),
      if (model.isNotEmpty || sdk > 0)
        CheckLine(l10n.diagConnPhone(model.isEmpty ? '—' : model, '$sdk')),
    ];

/// THE MAIN DEVICE NAMES THE DEVICE TO UPDATE — [name], or itself; "both"
/// where it cannot be told which of the two is older.
String deviceSkewText(
  AppLocalizations l10n,
  String name,
  DeviceSkew skew,
  String appVersion,
) {
  final theirs = SyncSkew.shown(skew.app, other: appVersion);
  final mine = SyncSkew.shown(appVersion, other: skew.app);
  if (skew.app.isEmpty) return l10n.diagConnSkewUnknown(name);
  return switch (skew.older) {
    SkewSide.otherDevice => l10n.diagConnSkewDeviceOlder(name, theirs, mine),
    SkewSide.thisDevice => l10n.diagConnSkewHubOlder(name, theirs, mine),
    SkewSide.unknown => l10n.diagConnSkewUnknown(name),
  };
}

/// A DEVICE NAMES THE DEVICE TO UPDATE — this one or its main device; null
/// where it cannot be told (the general sentence stays).
String? hubSkewText(AppLocalizations l10n, DeviceSkew? skew, String appVersion) {
  if (skew == null || skew.app.isEmpty) return null;
  final hub = SyncSkew.shown(skew.app, other: appVersion);
  final mine = SyncSkew.shown(appVersion, other: skew.app);
  return switch (skew.older) {
    SkewSide.thisDevice => l10n.diagConnSkewUpdateThis(hub, mine),
    SkewSide.otherDevice => l10n.diagConnSkewUpdateMain(mine, hub),
    SkewSide.unknown => null,
  };
}

/// What a device of the shop says about its connection.
CheckText clientCheckText(
  AppLocalizations l10n,
  ClientCheck check, {
  required String locale,
}) {
  final status = check.status;
  final network = check.network;
  final connected = check.verdict == ClientVerdict.connected;
  final problem = status.problem;

  final String headline;
  final hints = <String>[];
  final SyncTone tone;
  switch (check.verdict) {
    case ClientVerdict.notRunning:
      headline = l10n.syncNotRunning;
      tone = SyncTone.waiting;
    case ClientVerdict.connected:
      headline = l10n.diagConnClientOk;
      tone = SyncTone.good;
      if (check.echoAsked && check.echo == null) {
        hints.add(l10n.diagConnNoAnswer);
      } else if (check.isSlow) {
        hints.add(l10n.diagConnSlow);
      }
    case ClientVerdict.problem:
      headline = syncProblemText(l10n, problem!);
      tone = SyncTone.attention;
      if (problem == SyncProblem.updateNeeded) {
        final advice = hubSkewText(l10n, check.skew, check.appVersion);
        if (advice != null) hints.add(advice);
      }
    case ClientVerdict.noPermission:
      headline = l10n.diagConnNoPermission;
      tone = SyncTone.attention;
      hints
        ..add(l10n.diagConnNoPermissionHint)
        ..add(l10n.diagConnKeepsSelling);
    case ClientVerdict.noWifi:
      headline = l10n.diagConnNoWifi;
      tone = SyncTone.waiting;
      hints
        ..add(l10n.diagConnNoWifiHint)
        ..add(l10n.diagConnKeepsSelling);
    case ClientVerdict.searching:
      headline = l10n.diagConnSearching;
      tone = SyncTone.busy;
    case ClientVerdict.blocked:
      headline = l10n.diagConnBlocked;
      tone = SyncTone.attention;
      hints
        ..add(l10n.diagConnBlockedHint)
        ..add(l10n.diagConnBlockedHotspot)
        ..add(l10n.diagConnKeepsSelling);
    case ClientVerdict.stranger:
      headline = l10n.diagConnStranger;
      tone = SyncTone.waiting;
      hints
        ..add(l10n.diagConnStrangerHint)
        ..add(l10n.diagConnKeepsSelling);
    case ClientVerdict.notFound:
      headline = l10n.diagConnNotFound;
      tone = SyncTone.waiting;
      hints
        ..add(l10n.diagConnNotFoundHint)
        ..add(l10n.diagConnBatteryHint(l10n.syncHubNoticeTitle))
        ..add(l10n.diagConnKeepsSelling);
  }

  // ---- This device ----
  final own = <CheckLine>[
    if (network.wifi && network.addresses.isNotEmpty)
      CheckLine(
        l10n.diagConnFactWifi(network.addresses.join(' · ')),
        keyName: 'conn-own-wifi',
      )
    else if (check.networkKnown && !network.wifi)
      CheckLine(l10n.diagConnFactNoWifi, warn: true, keyName: 'conn-own-wifi'),
    if (network.hotspot) CheckLine(l10n.diagConnFactHotspot),
    if (network.gateway != null)
      CheckLine(l10n.diagConnFactGateway(network.gateway!)),
    ..._phoneLines(
      l10n,
      check.appVersion,
      network.model,
      network.sdk,
      hubApp: check.skew?.app,
    ),
  ];

  // ---- The main device ----
  final hub = <CheckLine>[];
  final where = connected
      ? (check.foundAt ?? status.hubAddress)
      : status.hubAddress;
  if (where.isNotEmpty) {
    hub.add(
      CheckLine(
        connected
            ? l10n.diagConnFactAt(_place(where))
            : l10n.diagConnFactLastAt(_place(where)),
        keyName: 'conn-hub-at',
      ),
    );
  }
  final foundBy = check.foundBy;
  if (connected && foundBy != null) {
    hub.add(
      CheckLine(
        l10n.diagConnFactFoundBy(_stepName(l10n, foundBy)),
        keyName: 'conn-found-by',
      ),
    );
  }
  final echo = check.echo;
  if (echo != null) {
    hub.add(
      CheckLine(
        l10n.diagConnRoundTrip('${echo.roundTrip.inMilliseconds}'),
        warn: check.isSlow,
        keyName: 'conn-round-trip',
      ),
    );
  }
  // The clocks: what the main device just said, else what the last sync
  // measured (nothing where neither says anything).
  final ahead = check.hubAheadMs;
  if (echo != null || check.clockOffsetMs != 0) {
    if (ahead.abs() < 2000) {
      hub.add(CheckLine(l10n.diagConnClockSame, keyName: 'conn-clock'));
    } else {
      hub
        ..add(
          CheckLine(
            ahead > 0
                ? l10n.diagConnClockBehind(_span(l10n, ahead))
                : l10n.diagConnClockAhead(_span(l10n, ahead)),
            keyName: 'conn-clock',
          ),
        )
        ..add(CheckLine(l10n.diagConnClockMeaning));
    }
  }

  // ---- The sync ----
  final sync = <CheckLine>[
    CheckLine(
      syncLastSyncedText(
        l10n,
        status.lastSyncAt,
        now: check.at,
        locale: locale,
      ),
      keyName: 'conn-last-sync',
    ),
    check.unsent > 0
        ? CheckLine(
            l10n.syncUpWaitingToUpload(check.unsent),
            warn: true,
            keyName: 'conn-unsent',
          )
        : CheckLine(l10n.syncUpAllOnHub, keyName: 'conn-unsent'),
    if (status.waiting > 0) CheckLine(l10n.syncWaitingRows(status.waiting)),
  ];

  // ---- The last search ----
  final tried = <CheckLine>[];
  if (!connected && check.verdict != ClientVerdict.notRunning) {
    final search = check.search;
    if (search == null) {
      tried.add(CheckLine(l10n.diagConnNoSearch));
    } else {
      for (final one in search.tries) {
        final how = _stepName(l10n, one.how);
        final at = _place(one.address, one.port);
        tried.add(
          CheckLine(
            !one.answered
                ? l10n.diagConnTryNoAnswer(how, at)
                : one.accepted == false
                    ? l10n.diagConnTryRefused(how, at)
                    : l10n.diagConnTryAnswered(how, at),
            warn: !one.answered && one.how == HubFoundBy.nsd,
          ),
        );
      }
      final walkHit = search.tries.any(
        (t) => t.how == HubFoundBy.probe && t.answered,
      );
      if (search.walked > 0 && !walkHit) {
        tried.add(CheckLine(l10n.diagConnWalkNothing));
      }
      if (tried.isEmpty) tried.add(CheckLine(l10n.diagConnWalkNothing));
    }
  }

  final number = check.identity?.deviceNo ?? 0;
  return CheckText(
    tone: tone,
    headline: headline,
    hints: hints,
    role: l10n.diagConnReportRoleCounter('$number'),
    shop: _shopLine(l10n, check.identity),
    sections: [
      CheckSection(l10n.syncThisDevice, own),
      CheckSection(
        status.hubName.isEmpty
            ? l10n.syncMainDevice
            : l10n.syncClientHub(status.hubName),
        hub,
      ),
      CheckSection(l10n.diagConnSectionSync, sync),
      if (tried.isNotEmpty) CheckSection(l10n.diagConnSearchTitle, tried),
    ],
  );
}

/// What the main device says about its own reachability and each device.
CheckText hubCheckText(AppLocalizations l10n, HubCheck check) {
  final status = check.status;
  final String headline;
  final hints = <String>[];
  final SyncTone tone;
  switch (check.verdict) {
    case HubVerdict.notRunning:
      headline = l10n.syncNotRunning;
      tone = SyncTone.waiting;
    case HubVerdict.noWifi:
      headline = l10n.syncHubNoWifi;
      tone = SyncTone.waiting;
    case HubVerdict.serviceOff:
      headline = l10n.diagConnServiceOff;
      tone = SyncTone.attention;
      hints.add(l10n.diagConnServiceOffHint);
    case HubVerdict.reachable:
      headline = l10n.diagConnHubOk;
      tone = SyncTone.good;
      if (check.devices.isNotEmpty && check.connectedNow == 0) {
        hints.add(l10n.diagConnHubNobody);
      }
  }
  // A device that cannot sync for its version is the first thing to know.
  for (final reach in check.devices) {
    final skew = reach.skew;
    if (skew == null) continue;
    hints.add(
      deviceSkewText(l10n, _deviceName(l10n, reach), skew, check.appVersion),
    );
  }

  final running = check.verdict != HubVerdict.notRunning;
  final own = <CheckLine>[
    status.addresses.isEmpty
        ? CheckLine(l10n.diagConnFactNoWifi, warn: running)
        : CheckLine(
            l10n.diagConnHubAddresses(status.addresses.join(' · ')),
            keyName: 'conn-hub-addresses',
          ),
    if (status.port > 0) CheckLine(l10n.diagConnHubPort('${status.port}')),
    if (check.network.hotspot) CheckLine(l10n.diagConnFactHotspot),
    if (check.serviceRunning != null)
      check.serviceRunning!
          ? CheckLine(l10n.diagConnNoticeOn, keyName: 'conn-notice')
          : CheckLine(
              l10n.diagConnNoticeOff,
              warn: true,
              keyName: 'conn-notice',
            ),
    if (check.batteryExempt != null)
      check.batteryExempt!
          ? CheckLine(l10n.diagConnBatteryOk, keyName: 'conn-battery')
          : CheckLine(
              l10n.diagConnBatteryRisk,
              warn: true,
              keyName: 'conn-battery',
            ),
    if (running)
      CheckLine(
        check.announced ? l10n.diagConnAnnounced : l10n.diagConnNotAnnounced,
      ),
    ..._phoneLines(
      l10n,
      check.appVersion,
      check.network.model,
      check.network.sdk,
    ),
  ];

  return CheckText(
    tone: tone,
    headline: headline,
    hints: hints,
    role: l10n.diagConnReportRoleMain,
    shop: _shopLine(l10n, check.identity),
    sections: [
      CheckSection(l10n.syncThisDevice, own),
      if (check.devices.isNotEmpty)
        CheckSection(l10n.syncDevicesSection, [
          CheckLine(
            l10n.syncHubConnected(check.connectedNow),
            keyName: 'conn-connected',
          ),
        ]),
      for (final reach in check.devices)
        CheckSection(_deviceName(l10n, reach), [
          CheckLine(
            _reachText(l10n, reach, check.at),
            keyName: 'conn-device-${reach.device.deviceNo}',
          ),
          if (reach.device.appVersion.isNotEmpty && reach.skew == null)
            CheckLine(l10n.syncDeviceApp(reach.device.appVersion)),
          if (reach.skew != null)
            CheckLine(
              deviceSkewText(
                l10n,
                _deviceName(l10n, reach),
                reach.skew!,
                check.appVersion,
              ),
              warn: true,
              keyName: 'conn-device-skew-${reach.device.deviceNo}',
            ),
          if ((reach.device.pendingUploads ?? 0) > 0)
            CheckLine(l10n.syncUpDevicePending(reach.device.pendingUploads!)),
        ]),
    ],
  );
}

String _deviceName(AppLocalizations l10n, DeviceReach reach) {
  final name = reach.device.name.trim();
  return name.isEmpty ? l10n.syncDeviceNoName : name;
}

String _reachText(AppLocalizations l10n, DeviceReach reach, DateTime now) {
  final address = reach.address;
  if (reach.connected) {
    return address == null || address.isEmpty
        ? l10n.diagConnDevConnected
        : l10n.diagConnDevConnectedFrom(address);
  }
  final seen = syncLastHeard(reach.device.lastSyncAt, reach.device.lastSeenAt);
  if (seen == null) return l10n.syncNeverSeen;
  final ago = syncAgoText(l10n, seen, now: now);
  return address == null || address.isEmpty
      ? l10n.syncLastSeen(ago)
      : l10n.diagConnDevSeenFrom(ago, address);
}

/// THE REPORT THE OWNER COPIES: plain text, the page's own words. It names
/// addresses on the shop's Wi-Fi and the devices as the owner called them;
/// it carries no key, no code, the shop's id only by its first characters,
/// and nothing of a customer, a sale or a price.
String connectionReportText(
  AppLocalizations l10n,
  CheckText text, {
  required DateTime at,
}) {
  String two(int value) => value.toString().padLeft(2, '0');
  final when = at.toLocal();
  final lines = <String>[
    l10n.diagConnReportTitle,
    '${when.year}-${two(when.month)}-${two(when.day)} '
        '${two(when.hour)}:${two(when.minute)}',
    text.role,
    if (text.shop != null) text.shop!,
    '',
    text.headline,
    for (final hint in text.hints) hint,
  ];
  for (final section in text.sections) {
    if (section.lines.isEmpty) continue;
    lines
      ..add('')
      ..add('[${section.title}]');
    for (final line in section.lines) {
      lines.add('- ${line.text}');
    }
  }
  return lines.join('\n');
}

// ---- The lines other pages show -----------------------------------------------

/// MAIN DEVICE: the devices that last greeted with a version this one does
/// not talk to, by device number. Read again whenever the device list may
/// have changed.
final deviceSkewsProvider =
    FutureProvider.autoDispose<Map<int, DeviceSkew>>((ref) async {
  ref.watch(syncStatusProvider.select((s) => s.value?.revision ?? 0));
  final db = ref.watch(databaseProvider).db;
  final version = await ref.watch(appVersionProvider)();
  return SyncSkew.ofDevices(
    db,
    appVersion: version,
    schemaVersion: AppDatabase.schemaVersion,
  );
});

/// A DEVICE: the sentence that names which of it and its main device has
/// to be updated; null while there is nothing to say.
final hubSkewAdviceProvider = FutureProvider.autoDispose<String?>((ref) async {
  ref.watch(
    syncStatusProvider.select((s) => (s.value?.problem, s.value?.phase)),
  );
  final db = ref.watch(databaseProvider).db;
  final l10n = lookupAppLocalizations(ref.watch(appLocaleProvider));
  final version = await ref.watch(appVersionProvider)();
  final skew = await SyncSkew.withHub(
    db,
    appVersion: version,
    schemaVersion: AppDatabase.schemaVersion,
  );
  return hubSkewText(l10n, skew, version);
});

/// MAIN DEVICE, in a device's row of the list: "«Counter 2» needs the
/// update…" — nothing (and no height) for a device that syncs.
class DeviceSkewLine extends ConsumerWidget {
  const DeviceSkewLine({super.key, required this.deviceNo, required this.name});

  final int deviceNo;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skew = ref.watch(deviceSkewsProvider).value?[deviceNo];
    if (skew == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final color = theme.colorScheme.error;
    // The version is known here only as the provider read it.
    final mine = ref.watch(_ownVersionProvider).value ?? '';
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 1, end: 4),
            child: Icon(Icons.system_update_outlined, size: 16, color: color),
          ),
          Expanded(
            child: Text(
              deviceSkewText(l10n, name, skew, mine),
              key: ValueKey('sync-device-skew-$deviceNo'),
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

final _ownVersionProvider = FutureProvider.autoDispose<String>(
  (ref) => ref.watch(appVersionProvider)(),
);

/// A DEVICE, under "the versions differ": which one to update.
class SyncUpdateAdvice extends ConsumerWidget {
  const SyncUpdateAdvice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final advice = ref.watch(hubSkewAdviceProvider).value;
    if (advice == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Text(
      advice,
      key: const ValueKey('sync-status-update-advice'),
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.error,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

// ---- The page -----------------------------------------------------------------

/// Opens the page. Nothing is asked first: whoever reached "Devices & sync"
/// may look, and the page changes nothing.
Future<void> openConnectionCheck(BuildContext context) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const ConnectionCheckScreen()),
    );

class ConnectionCheckScreen extends ConsumerStatefulWidget {
  const ConnectionCheckScreen({super.key});

  @override
  ConsumerState<ConnectionCheckScreen> createState() =>
      _ConnectionCheckScreenState();
}

class _ConnectionCheckScreenState
    extends ConsumerState<ConnectionCheckScreen> {
  ClientCheck? _client;
  HubCheck? _hub;
  bool _busy = false;

  /// A check has ended, with or without a result.
  bool _looked = false;

  /// The check waits for a search for the main device to end.
  bool _searching = false;

  /// Something changed while a check ran: one more when it is over.
  bool _again = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_check());
    });
  }

  /// [search]: the owner tapped "Check again" — a device that is not
  /// connected looks for its main device first.
  Future<void> _check({bool search = false}) async {
    if (_busy) {
      _again = true;
      return;
    }
    // Everything of `ref` before the first await. (The runtimes are asked
    // anew: the running sync is only there a moment after the app started.)
    final hubRuntime = ref.refresh(hubRuntimeProvider);
    final clientRuntime = ref.refresh(clientRuntimeProvider);
    final db = ref.read(databaseProvider).db;
    final platform = ref.read(syncPlatformProvider);
    final version = ref.read(appVersionProvider);
    final phone = ref.read(reportPlatformProvider);
    final clock = ref.read(clockProvider);
    setState(() => _busy = true);
    try {
      final checker = ConnectionChecker(
        db: db,
        platform: platform,
        appVersion: await version(),
        schemaVersion: AppDatabase.schemaVersion,
        batteryExempt: phone.batteryOptimizationIgnored,
        now: clock,
      );
      final identity = await SyncRepository(db).identity();
      if (identity?.role == DeviceRole.hub) {
        final check = await checker.hub(hubRuntime);
        if (mounted) setState(() => _hub = check);
      } else if (identity?.role == DeviceRole.client) {
        if (search && clientRuntime != null && !clientRuntime.isConnected) {
          if (mounted) setState(() => _searching = true);
          await ConnectionChecker.searchNow(clientRuntime);
        }
        final check = await checker.client(clientRuntime);
        if (mounted) setState(() => _client = check);
      }
    } on Object catch (error, stack) {
      // Never the raw error: the page keeps what it last knew.
      reportError(error, stack, context: 'connection check');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _searching = false;
          _looked = true;
        });
        if (_again) {
          _again = false;
          unawaited(_check());
        }
      }
    }
  }

  Future<void> _copy(CheckText text, DateTime at) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(
      ClipboardData(text: connectionReportText(l10n, text, at: at)),
    );
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.diagConnCopied)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    // The connection came or went, a device came or left: look again.
    ref.listen(
      syncStatusProvider.select((s) {
        final status = s.value;
        return status == null
            ? null
            : (
                status.problem,
                status.connected,
                status.phase == SyncPhase.upToDate ||
                    status.phase == SyncPhase.syncing,
                status.addresses.length,
                status.revision,
              );
      }),
      (before, now) {
        // (Not the first word of the status: the page checks as it opens.)
        if (before != null && now != null) unawaited(_check());
      },
    );

    final client = _client;
    final hub = _hub;
    final CheckText? text = client != null
        ? clientCheckText(l10n, client, locale: locale)
        : hub != null
            ? hubCheckText(l10n, hub)
            : null;
    final at = client?.at ?? hub?.at;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.diagConnTitle)),
      body: SafeArea(
        child: ListView(
          key: const ValueKey('conn-check'),
          padding: const EdgeInsets.all(16),
          children: [
            if (text == null && (_busy || !_looked))
              _Waiting(text: l10n.diagConnChecking)
            else if (text == null) ...[
              // A device on its own, or a check that could not be made.
              Text(l10n.syncNotRunning, key: const ValueKey('conn-verdict')),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const ValueKey('conn-again'),
                onPressed: () => _check(search: true),
                icon: const Icon(Icons.refresh),
                label: Text(l10n.diagConnAgain),
              ),
            ] else ...[
              _VerdictCard(text: text),
              if (_searching) ...[
                const SizedBox(height: 12),
                _Waiting(text: l10n.diagConnSearching),
              ],
              for (final section in text.sections)
                if (section.lines.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _SectionView(section: section),
                ],
              const SizedBox(height: 24),
              FilledButton.icon(
                key: const ValueKey('conn-again'),
                onPressed: _busy ? null : () => _check(search: true),
                icon: const Icon(Icons.refresh),
                label: Text(_busy ? l10n.diagConnChecking : l10n.diagConnAgain),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const ValueKey('conn-copy'),
                onPressed: at == null ? null : () => _copy(text, at),
                icon: const Icon(Icons.copy_outlined),
                label: Text(l10n.diagConnCopy),
              ),
            ],
            const SizedBox(height: 16),
            Text(
              l10n.diagConnReadOnly,
              key: const ValueKey('conn-read-only'),
              style: muted,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(text, key: const ValueKey('conn-waiting'))),
          ],
        ),
      );
}

/// The one sentence and what to do about it.
class _VerdictCard extends StatelessWidget {
  const _VerdictCard({required this.text});

  final CheckText text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = text.tone;
    final color = syncToneColor(context, tone);
    return Card(
      key: const ValueKey('conn-verdict-card'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(top: 2, end: 12),
                  child: Icon(
                    switch (tone) {
                      SyncTone.good => Icons.check_circle_outline,
                      SyncTone.busy => Icons.search,
                      SyncTone.waiting => Icons.wifi_off,
                      SyncTone.attention => Icons.error_outline,
                    },
                    size: 24,
                    color: color,
                  ),
                ),
                Expanded(
                  child: Text(
                    text.headline,
                    key: const ValueKey('conn-verdict'),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: tone == SyncTone.good || tone == SyncTone.busy
                          ? null
                          : color,
                    ),
                  ),
                ),
              ],
            ),
            for (final (index, hint) in text.hints.indexed) ...[
              const SizedBox(height: 8),
              Text(
                hint,
                key: ValueKey('conn-hint-$index'),
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SectionView extends StatelessWidget {
  const _SectionView({required this.section});

  final CheckSection section;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final warn = theme.textTheme.bodyMedium?.copyWith(
      color: syncToneColor(context, SyncTone.waiting),
      fontWeight: FontWeight.w600,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(section.title, style: theme.textTheme.titleSmall),
        for (final line in section.lines) ...[
          const SizedBox(height: 4),
          Text(
            line.text,
            // ValueKey<String>, not ValueKey<String?>: a key equals only a
            // key of its own type.
            key: line.keyName == null ? null : ValueKey<String>(line.keyName!),
            style: line.warn ? warn : muted,
          ),
        ],
      ],
    );
  }
}
