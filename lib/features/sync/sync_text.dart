import 'package:material_ui/material_ui.dart';

import '../../core/sync/pairing_code.dart' show defaultSyncPort;
import '../../data/repositories/sync_repository.dart';
import '../../data/sync/sync_runtime.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/report/debt_report_settings_screen.dart'
    show formatReportWhen;

/// THE WORDS OF "DEVICES & SYNC" (app 1.4.0): what the state of the sync is
/// called on the Devices screen, on the chip and in its sheet — in one
/// place, so the three never say different things about the same moment.
///
/// The shop's language is "main device", "the shop's Wi-Fi", "sync": the
/// engine's words (Hub, client, pairing, protocol) never reach a screen.

/// How a state of the sync is coloured: the dot of the chip, the icon of
/// the status card.
enum SyncTone {
  /// Everything is as it should be.
  good,

  /// Something is under way and ends by itself.
  busy,

  /// It does not work now, and comes back by itself.
  waiting,

  /// It does not go on until somebody does something.
  attention,
}

/// The colour of [tone] on the app's cream surface.
Color syncToneColor(BuildContext context, SyncTone tone) {
  final scheme = Theme.of(context).colorScheme;
  return switch (tone) {
    SyncTone.good => scheme.primary,
    SyncTone.busy => scheme.primary,
    // The amber of the app's accent is too light on cream for an icon.
    SyncTone.waiting => const Color(0xFF9A6700),
    SyncTone.attention => scheme.error,
  };
}

/// How this device's sync is doing, in one glance.
///
/// A problem counts whatever the phase is: the runtime asks the main
/// device again by itself, so "removed" may stand next to "searching".
SyncTone syncTone(SyncStatus status) {
  if (status.problem != null) return SyncTone.attention;
  if (status.role == DeviceRole.hub) {
    return status.phase == SyncPhase.upToDate
        ? SyncTone.good
        : SyncTone.waiting;
  }
  return switch (status.phase) {
    SyncPhase.upToDate => SyncTone.good,
    SyncPhase.syncing || SyncPhase.connecting => SyncTone.busy,
    SyncPhase.searching ||
    SyncPhase.offline ||
    SyncPhase.off ||
    SyncPhase.problem =>
      SyncTone.waiting,
  };
}

/// The few words of the chip.
String syncChipLabel(AppLocalizations l10n, SyncStatus status) {
  if (status.role == DeviceRole.hub) return l10n.syncChipHub(status.connected);
  return switch (syncTone(status)) {
    SyncTone.good => l10n.syncChipSynced,
    SyncTone.busy => l10n.syncChipSyncing,
    SyncTone.waiting => l10n.syncChipOffline,
    SyncTone.attention => l10n.syncChipAttention,
  };
}

/// What stopped a client until somebody does something, with the way out.
String syncProblemText(AppLocalizations l10n, SyncProblem problem) =>
    switch (problem) {
      SyncProblem.removed => l10n.syncProblemRemoved,
      SyncProblem.notKnown => l10n.syncProblemNotKnown,
      SyncProblem.behind => l10n.syncProblemBehind,
      SyncProblem.updateNeeded => l10n.syncProblemUpdate,
    };

/// True when the way out of [problem] is to leave the shop and join again
/// (an update is the other way out: the phone stays in its shop).
bool syncProblemNeedsRejoin(SyncProblem problem) =>
    problem != SyncProblem.updateNeeded;

/// Where a CLIENT's sync stands, as a sentence.
String syncClientStateText(AppLocalizations l10n, SyncStatus status) {
  final problem = status.problem;
  if (problem != null) return syncProblemText(l10n, problem);
  return switch (status.phase) {
    SyncPhase.off => l10n.syncNotRunning,
    SyncPhase.searching => l10n.syncStateSearching,
    SyncPhase.connecting => l10n.syncStateConnecting,
    SyncPhase.syncing => l10n.syncStateSyncing,
    SyncPhase.upToDate => l10n.syncStateUpToDate,
    // "Problem" without a reason should not happen; it is not reachable
    // now either way.
    SyncPhase.offline || SyncPhase.problem => l10n.syncStateOffline,
  };
}

/// A client with a problem that is being asked about again right now.
bool syncIsRechecking(SyncStatus status) =>
    status.problem != null &&
    (status.phase == SyncPhase.searching ||
        status.phase == SyncPhase.connecting);

/// Where the MAIN DEVICE listens: "192.168.1.20:48621", one per network it
/// is on. The port is only said when it is not the usual one — a phone
/// that types the address leaves it out then.
String syncAddressesText(List<String> addresses, int port) => [
      for (final address in addresses)
        port == defaultSyncPort || port == 0 ? address : '$address:$port',
    ].join(' · ');

/// Where the MAIN DEVICE's sharing stands, as a sentence.
String syncHubStateText(AppLocalizations l10n, SyncStatus status) =>
    switch (status.phase) {
      SyncPhase.off => l10n.syncNotRunning,
      SyncPhase.upToDate when status.addresses.isNotEmpty =>
        l10n.syncHubListening(
          syncAddressesText(status.addresses, status.port),
        ),
      _ => l10n.syncHubNoWifi,
    };

/// "just now", "5 minutes ago", "3 hours ago", "yesterday", "4 days ago".
///
/// Hours up to a day; from then on the days of the calendar, so that
/// "yesterday" is never the day before it.
String syncAgoText(
  AppLocalizations l10n,
  DateTime at, {
  required DateTime now,
}) {
  final passed = now.difference(at);
  if (passed.inMinutes < 1) return l10n.syncAgoNow;
  if (passed.inMinutes < 60) return l10n.syncAgoMinutes(passed.inMinutes);
  if (passed.inHours < 24) return l10n.syncAgoHours(passed.inHours);
  final then = at.toLocal();
  final today = now.toLocal();
  final days = DateTime.utc(today.year, today.month, today.day)
      .difference(DateTime.utc(then.year, then.month, then.day))
      .inDays;
  return l10n.syncAgoDays(days < 1 ? 1 : days);
}

/// "Last synced 5 minutes ago (today 14:02)" — how long ago for the
/// glance, the clock for the owner who wants to be sure.
String syncLastSyncedText(
  AppLocalizations l10n,
  DateTime? at, {
  required DateTime now,
  required String locale,
}) =>
    at == null
        ? l10n.syncNeverSynced
        : l10n.syncLastSynced(
            syncAgoText(l10n, at, now: now),
            formatReportWhen(l10n, at, now: now, locale: locale),
          );

/// THE SENTENCE the shop is promised on every screen that has to do with
/// its devices, and in "About" on every phone: the same words everywhere.
class SyncLanOnlyNote extends StatelessWidget {
  const SyncLanOnlyNote({super.key, this.textAlign = TextAlign.start});

  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.wifi_lock_outlined, size: 18, color: color),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            AppLocalizations.of(context).syncLanOnlyNote,
            key: const ValueKey('sync-lan-only-note'),
            textAlign: textAlign,
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}
