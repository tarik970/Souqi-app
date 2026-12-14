import 'package:material_ui/material_ui.dart';

import '../../core/money/money_format.dart';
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
    // LOOKING FOR THE MAIN DEVICE IS "UNDER WAY" (app 1.4.5): the runtime
    // says `searching` only for the first tries after a start, after the
    // app came back to the screen, after the Wi-Fi changed — and `offline`
    // once it has looked and not found. Until then it said `searching`
    // during every search, and this called both "waiting": a counter that
    // had not tried yet read "Offline".
    SyncPhase.syncing ||
    SyncPhase.connecting ||
    SyncPhase.searching =>
      SyncTone.busy,
    SyncPhase.offline || SyncPhase.off || SyncPhase.problem => SyncTone.waiting,
  };
}

/// The dot of the chip: [syncTone] — except that a client which is
/// connected and still holds work of its own is "under way", not "done":
/// it is sending.
SyncTone syncChipTone(SyncStatus status) {
  final tone = syncTone(status);
  return tone == SyncTone.good &&
          status.role == DeviceRole.client &&
          status.pending > 0
      ? SyncTone.busy
      : tone;
}

/// The few words of the chip.
///
/// A CLIENT THAT HOLDS WORK THE MAIN DEVICE HAS NOT GOT says how much
/// ("3 waiting") whatever the connection does — most of all while there is
/// none: that is the moment the seller has to know the sales are only here.
/// The dot keeps saying how the connection is.
String syncChipLabel(AppLocalizations l10n, SyncStatus status) {
  if (status.role == DeviceRole.hub) return l10n.syncChipHub(status.connected);
  if (status.pending > 0) return l10n.syncUpChipWaiting(status.pending);
  return switch (syncTone(status)) {
    SyncTone.good => l10n.syncChipSynced,
    // "Syncing…" once the main device talks to this one; before that it
    // is being looked for or greeted: "Connecting…".
    SyncTone.busy =>
      status.isConnected ? l10n.syncChipSyncing : l10n.sfxChipConnecting,
    SyncTone.waiting => l10n.syncChipOffline,
    SyncTone.attention => l10n.syncChipAttention,
  };
}

/// What stopped a client until somebody does something, with the way out.
String syncProblemText(AppLocalizations l10n, SyncProblem problem) =>
    switch (problem) {
      SyncProblem.removed => l10n.syncProblemRemoved,
      SyncProblem.notKnown => l10n.syncProblemNotKnown,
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
    // Comparing everything with the main device (app 1.4.3): also after
    // being away longer than the main device keeps its log.
    SyncPhase.syncing when status.checking => l10n.reconStateChecking,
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

/// "Last complete upload 5 minutes ago (today 14:02)": when everything this
/// phone had made was last on the main device.
String syncLastUploadText(
  AppLocalizations l10n,
  DateTime at, {
  required DateTime now,
  required String locale,
}) =>
    l10n.syncUpLastUpload(
      syncAgoText(l10n, at, now: now),
      formatReportWhen(l10n, at, now: now, locale: locale),
    );

/// When the main device last heard anything of a device: the later of its
/// last exchange and its last visit; null = never.
DateTime? syncLastHeard(DateTime? syncedAt, DateTime? seenAt) =>
    syncedAt == null || (seenAt != null && seenAt.isAfter(syncedAt))
        ? seenAt
        : syncedAt;

/// WHAT THE OWNER IS TOLD BEFORE A DEVICE IS REMOVED that is not known to
/// have sent everything ([uploads] is not `isClean`) — the number first:
///
/// - how many of its records have not reached the main device, or that
///   this is not known (it never said), or that it had sent everything
///   when it was last heard;
/// - for a device that is not connected: as of when that is, and that
///   what it sold since is not counted;
/// - what removing a device means anyway.
List<String> syncUnsentRemovalText(
  AppLocalizations l10n,
  String name,
  DeviceUploads uploads, {
  required DateTime now,
}) {
  final heard = syncLastHeard(uploads.lastSyncAt, uploads.lastSeenAt);
  return [
    // (A device that has sent everything and is here is asked about only
    // because of the cards it still holds.)
    // (Since app 1.4.3 nothing of it is lost: a removed device hands in
    // what it has not sent the next time it reaches the main device —
    // `hand_in.dart`. The words say so.)
    if (uploads.isClean)
      ...const <String>[]
    else if (uploads.pending == null)
      l10n.handinRemoveUnknown(name)
    else if (uploads.known > 0)
      l10n.handinRemoveUnsent(uploads.known, name)
    else
      l10n.syncUpRemoveNotHere(name),
    if (!uploads.connected)
      heard == null
          ? l10n.handinRemoveNotConnected
          : l10n.handinRemoveHeard(syncAgoText(l10n, heard, now: now)),
    // ITS CARD CODES (app 1.4.2): what it has not given back is frozen.
    if (uploads.codes > 0)
      l10n.syncRemoveCodesText(
        formatMinor(uploads.codes, decimals: 0, locale: l10n.localeName),
        name,
      ),
    l10n.handinRemoveText,
  ];
}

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
