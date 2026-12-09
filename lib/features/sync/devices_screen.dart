import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/logging/error_log.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/sync_repository.dart';
import '../../data/sync/device_repository.dart';
import '../../data/sync/sync_runtime.dart';
import '../../l10n/generated/app_localizations.dart';
import '../backup/backup_providers.dart';
import '../customers/customers_providers.dart';
import '../license/license_providers.dart';
import '../security/pin_dialogs.dart';
import 'add_device_screen.dart';
import 'connection_check_screen.dart';
import 'hub_change_widgets.dart';
import 'join_shop_screen.dart';
import 'removed_device.dart';
import 'review_list_screen.dart';
import 'sync_dialogs.dart';
import 'sync_providers.dart';
import 'sync_status_view.dart';
import 'sync_text.dart';

/// SETTINGS → "DEVICES & SYNC" (app 1.4.0): the one thing a shop sees of
/// the sync until it pairs a second phone.
///
/// WHO OPENS IT. It decides what this phone is in its shop and who gets a
/// copy of the shop's data: the Owner's business. In a shop with users
/// only the Owner (or whoever the Owner's PIN lets in) gets past the tile;
/// in a shop without users the shop PIN is asked when one is set. Not in
/// demo mode: the demo is a device of its own that is thrown away.
Future<void> openDevicesScreen(BuildContext context) async {
  final navigator = Navigator.of(context);
  final l10n = AppLocalizations.of(context);
  // No permission named: an action without one is the Owner's.
  final allowed = await requirePinIfSet(context, reason: l10n.syncPinReason);
  if (!allowed || !navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => const DevicesScreen()),
  );
}

/// The tile on the settings screen.
class DevicesSettingsTile extends ConsumerWidget {
  const DevicesSettingsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(demoModeProvider)) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final role = ref.watch(deviceIdentityProvider).value?.role;
    return ListTile(
      key: const ValueKey('setting-devices'),
      leading: const Icon(Icons.devices_outlined),
      title: Text(l10n.syncDevicesTitle),
      subtitle: Text(
        switch (role) {
          DeviceRole.hub => l10n.syncTileHub,
          DeviceRole.client => l10n.syncTileClient,
          DeviceRole.standalone || null => l10n.syncTileAlone,
        },
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => openDevicesScreen(context),
    );
  }
}

/// The page. What it shows follows what the database says this phone is:
/// on its own, the shop's main device, or a phone of a shop.
class DevicesScreen extends ConsumerWidget {
  const DevicesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final identity = ref.watch(deviceIdentityProvider).value;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.syncDevicesTitle)),
      body: SafeArea(
        child: switch (identity?.role) {
          null => const SizedBox.shrink(),
          DeviceRole.standalone => const _AloneBody(),
          DeviceRole.hub => _HubBody(identity: identity!),
          DeviceRole.client => const _ClientBody(),
        },
      ),
    );
  }
}

/// What the running sync says — or, where none runs on a paired phone
/// (the sync did not start), "off" in this phone's role.
SyncStatus _statusOf(WidgetRef ref, DeviceRole role) {
  final status = ref.watch(syncStatusProvider).value;
  return status == null || status.role != role
      ? SyncStatus(role: role)
      : status;
}

void _say(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));

/// A card of the page: the same frame for the status, the hints and the
/// explanations.
class _Panel extends StatelessWidget {
  const _Panel({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        child: Padding(padding: const EdgeInsets.all(16), child: child),
      );
}

/// A button of the page with one line under it that says what it does.
class _Choice extends StatelessWidget {
  const _Choice({required this.button, required this.hint});

  final Widget button;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        button,
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
          child: Text(
            hint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// A button that takes something away: outlined in the error colour.
ButtonStyle _dangerStyle(BuildContext context) {
  final error = Theme.of(context).colorScheme.error;
  return OutlinedButton.styleFrom(
    foregroundColor: error,
    side: BorderSide(color: error),
  );
}

// ---- A phone on its own ---------------------------------------------------

/// A PHONE ON ITS OWN: what several devices are, in three sentences, and
/// the two ways in. Nothing here asks the phone about its network: that
/// starts when the owner picks one of the two.
class _AloneBody extends ConsumerStatefulWidget {
  const _AloneBody();

  @override
  ConsumerState<_AloneBody> createState() => _AloneBodyState();
}

class _AloneBodyState extends ConsumerState<_AloneBody> {
  bool _busy = false;

  Future<void> _makeMainDevice() async {
    final l10n = AppLocalizations.of(context);
    if (!ref.read(licenseProvider).canPairDevices) {
      await showDialog<void>(
        context: context,
        builder: (_) => SyncMessageDialog(
          key: const ValueKey('sync-one-device-dialog'),
          title: l10n.syncOneDeviceTitle,
          message: l10n.syncOneDeviceText,
        ),
      );
      return;
    }
    // Read before the dialog: nothing is asked of `ref` after an await.
    final database = ref.read(databaseProvider);
    final keys = ref.read(syncKeyStoreProvider);
    final platform = ref.read(syncPlatformProvider);
    final appVersion = ref.read(appVersionProvider);
    final restart = ref.read(appRestartProvider);
    final yes = await showDialog<bool>(
      context: context,
      builder: (_) => SyncConfirmDialog(
        key: const ValueKey('sync-make-hub-dialog'),
        icon: Icons.hub_outlined,
        title: l10n.syncMakeHubConfirmTitle,
        message: l10n.syncMakeHubConfirmText,
        confirm: l10n.syncMakeHubConfirm,
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _busy = true);
    try {
      if (!await syncNetworkAllowed(platform)) {
        if (mounted) _say(context, l10n.syncNeedsLocalNetwork);
        return;
      }
      var model = '';
      try {
        model = (await platform.networkInfo()).model;
      } on Object {
        // Not on a phone: the list shows the device's name alone.
      }
      if (!mounted) return;
      final done = await runSave<bool>(
        context,
        () async {
          await DeviceRepository(database.db).becomeHub(
            publicKey: await keys.devicePublicKey(),
            appVersion: await appVersion(),
            model: model,
          );
          return true;
        },
        what: 'become main device',
      );
      if (done != true) return;
      // The same data, started over: the sharing begins with the new start.
      await restart(database, null);
      if (mounted) ref.invalidate(deviceIdentityProvider);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _join() => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const JoinShopScreen()),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return ListView(
      key: const ValueKey('sync-alone'),
      padding: const EdgeInsets.all(16),
      children: [
        Text(l10n.syncAloneTitle, style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(l10n.syncAloneIntro, style: theme.textTheme.bodyLarge),
        const SizedBox(height: 12),
        const SyncLanOnlyNote(),
        const SizedBox(height: 24),
        _Choice(
          button: FilledButton.icon(
            key: const ValueKey('sync-make-hub'),
            onPressed: _busy ? null : _makeMainDevice,
            icon: const Icon(Icons.hub_outlined),
            label: Text(l10n.syncMakeHub),
          ),
          hint: l10n.syncMakeHubHint,
        ),
        const SizedBox(height: 20),
        _Choice(
          button: OutlinedButton.icon(
            key: const ValueKey('sync-join'),
            onPressed: _busy ? null : _join,
            icon: const Icon(Icons.login),
            label: Text(l10n.syncJoinShop),
          ),
          hint: l10n.syncJoinShopHint,
        ),
      ],
    );
  }
}

// ---- The main device ------------------------------------------------------

/// THE MAIN DEVICE: where it can be reached, who is in the shop, adding and
/// removing a device, and the way back to a phone on its own.
class _HubBody extends ConsumerStatefulWidget {
  const _HubBody({required this.identity});

  final DeviceIdentity identity;

  @override
  ConsumerState<_HubBody> createState() => _HubBodyState();
}

class _HubBodyState extends ConsumerState<_HubBody> {
  bool _busy = false;

  /// The device that is being asked what it still has to send — the step
  /// in front of removing it; null = none.
  int? _checking;

  String _nameOf(AppLocalizations l10n, ShopDevice device) =>
      device.name.trim().isEmpty ? l10n.syncDeviceNoName : device.name.trim();

  Future<void> _add() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const AddDeviceScreen()),
    );
    if (mounted) ref.invalidate(shopDevicesProvider);
  }

  /// REMOVING A DEVICE (app 1.4b). What it has not sent would never be in
  /// the shop's books, so the question comes second:
  ///
  /// 1. The device is asked what it still holds — one that is connected is
  ///    given the time to send it (the row shows "Checking…" meanwhile).
  /// 2. It is here and has sent everything: the ordinary question.
  ///    Anything else — records left, a device that cannot be reached, one
  ///    that never said — the question with THE NUMBER in it, and a tick in
  ///    front of its red button ([SyncUnsentDialog]).
  ///
  /// The number the owner saw goes into the audit log with the removal.
  Future<void> _remove(ShopDevice device) async {
    final l10n = AppLocalizations.of(context);
    final name = _nameOf(l10n, device);
    // Read before the first await: nothing is asked of `ref` after one.
    // (Asked anew: the running sync is only there a moment after the app
    // started.)
    final hub = ref.refresh(hubRuntimeProvider);
    final db = ref.read(databaseProvider).db;
    final clock = ref.read(clockProvider);
    setState(() => _checking = device.deviceNo);
    final uploads = await runSave<DeviceUploads>(
      context,
      () async {
        if (hub != null) return hub.uploadsBeforeRemoval(device.deviceNo);
        // No running sync to ask (the sharing did not start): what the
        // device last said, as of then.
        var last = device;
        for (final known in await DeviceRepository(db).devices()) {
          if (known.deviceNo == device.deviceNo) last = known;
        }
        return DeviceUploads(
          connected: false,
          pending: last.pendingUploads,
          waiting: last.waitingRows,
          lastSyncAt: last.lastSyncAt,
          lastSeenAt: last.lastSeenAt,
        );
      },
      what: 'device uploads',
    );
    if (!mounted) {
      // The page is gone: nobody is asked, so the device stays.
      unawaited(hub?.keepDevice(device.deviceNo));
      return;
    }
    setState(() => _checking = null);
    if (uploads == null) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (_) => uploads.isClean && uploads.codes == 0
          ? SyncConfirmDialog(
              key: const ValueKey('sync-remove-dialog'),
              title: l10n.syncRemoveConfirmTitle(name),
              message: l10n.handinRemoveText,
              confirm: l10n.syncRemoveConfirm,
              danger: true,
            )
          : SyncUnsentDialog(
              key: const ValueKey('sync-remove-unsent-dialog'),
              title: l10n.syncRemoveConfirmTitle(name),
              paragraphs: syncUnsentRemovalText(
                l10n,
                name,
                uploads,
                now: clock(),
              ),
              confirm: l10n.syncUpRemoveAnyway,
              // Not lost any more (app 1.4.3): handed in when it comes back.
              tick: l10n.handinRemoveTick,
            ),
    );
    if (yes != true) {
      // It stays: it is handed cards again (they were asked back only
      // because it was about to go).
      try {
        await hub?.keepDevice(device.deviceNo);
      } on Object catch (error, stack) {
        reportError(error, stack, context: 'keep device');
      }
      return;
    }
    if (!mounted) return;
    // What the device last said it had not sent (null = it never said).
    // The rows of it that wait on this device are counted by the removal
    // itself.
    final unsent = uploads.pending;
    // The running sync also ends the device's connection; without one
    // (the sharing did not start) the list alone is changed.
    final removed = await runSave<bool>(
      context,
      () => hub != null
          ? hub.revoke(device.deviceNo, unsent: unsent)
          : DeviceRepository(db).revoke(device.deviceNo, unsent: unsent),
      what: 'remove device',
    );
    if (removed == null || !mounted) return;
    ref.invalidate(shopDevicesProvider);
    _say(context, l10n.syncRemovedDone(name));
  }

  Future<void> _stop() async {
    final l10n = AppLocalizations.of(context);
    final database = ref.read(databaseProvider);
    final restart = ref.read(appRestartProvider);
    // Asked of the database at this moment, not of the list on screen.
    final others = await DeviceRepository.activeCount(database.db) - 1;
    // Card codes frozen with devices that were removed: stopping takes
    // them back, whatever became of them out there.
    final frozen = await DeviceRepository(database.db).codesElsewhere();
    if (!mounted) return;
    if (others > 0) {
      // Every other phone would be cut off without a word: each is removed
      // by name first.
      await showDialog<void>(
        context: context,
        builder: (_) => SyncMessageDialog(
          key: const ValueKey('sync-stop-blocked-dialog'),
          title: l10n.syncStopBlockedTitle,
          message: l10n.syncStopBlockedText(others),
        ),
      );
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (_) => SyncConfirmDialog(
        key: const ValueKey('sync-stop-dialog'),
        title: l10n.syncStopConfirmTitle,
        message: frozen > 0
            ? '${l10n.syncStopConfirmText}\n\n'
                '${l10n.syncStopCodesText(formatMinor(frozen, decimals: 0, locale: l10n.localeName))}'
            : l10n.syncStopConfirmText,
        confirm: l10n.syncStopSharing,
        danger: true,
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final done = await runSave<bool>(
        context,
        () async {
          await DeviceRepository(database.db).stopBeingHub();
          return true;
        },
        what: 'stop sharing',
      );
      if (done != true) return;
      await restart(database, null);
      if (mounted) ref.invalidate(deviceIdentityProvider);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final status = _statusOf(ref, DeviceRole.hub);
    final devices = ref.watch(shopDevicesProvider).value ?? const [];
    final max = ref.watch(licenseProvider).maxDevices;
    final used = devices.where((d) => d.isActive).length;
    final full = used >= max;
    final reachable =
        status.phase == SyncPhase.upToDate && status.addresses.isNotEmpty;
    final now = ref.watch(clockProvider)();
    final locale = ref.watch(appLocaleProvider).languageCode;
    final idle = !_busy && _checking == null;
    final hint = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return ListView(
      key: const ValueKey('sync-hub'),
      padding: const EdgeInsets.all(16),
      children: [
        // The main device changed or is changing (app 1.4.3): no height
        // while it is not.
        const HubChangeHubPanel(),
        _Panel(
          key: const ValueKey('sync-status-card'),
          child: SyncStatusView(status: status),
        ),
        // What the merge decided on its own and the owner has not looked
        // at (no height while nothing waits).
        HomeReviewCard(
          padding: const EdgeInsets.only(top: 12),
          onOpen: () => openReviewList(context),
        ),
        const SizedBox(height: 16),
        Text(
          l10n.syncSeats(used, max),
          key: const ValueKey('sync-seats'),
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          key: const ValueKey('sync-add-device'),
          onPressed: full || !reachable || !idle ? null : _add,
          icon: const Icon(Icons.add),
          label: Text(l10n.syncAddDevice),
        ),
        if (full || !reachable)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
            child: Text(
              // A full shop is the reason that stays; the Wi-Fi comes back.
              full
                  ? l10n.syncSeatsFull
                  : status.phase == SyncPhase.off
                      ? l10n.syncNotRunning
                      : l10n.syncAddNeedsWifi,
              key: const ValueKey('sync-add-blocked'),
              style: hint,
            ),
          ),
        const SizedBox(height: 24),
        Text(l10n.syncDevicesSection, style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        for (final device in devices)
          _DeviceRow(
            key: ValueKey('sync-device-${device.deviceNo}'),
            device: device,
            name: _nameOf(l10n, device),
            isThis: device.deviceNo == widget.identity.deviceNo,
            now: now,
            locale: locale,
            checking: _checking == device.deviceNo,
            onRemove: device.isActive && !device.isHub && idle
                ? () => _remove(device)
                : null,
          ),
        const SizedBox(height: 16),
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.notifications_active_outlined,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.syncKeepReachableTitle,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(l10n.syncKeepReachableText),
            ],
          ),
        ),
        const SizedBox(height: 16),
        // "Check the connection" (app 1.4.3): a page that only looks.
        _Choice(
          button: OutlinedButton.icon(
            key: const ValueKey('sync-check-connection'),
            onPressed: () => openConnectionCheck(context),
            icon: const Icon(Icons.network_check),
            label: Text(l10n.diagConnTitle),
          ),
          hint: l10n.diagConnHint,
        ),
        const SizedBox(height: 24),
        _Choice(
          button: OutlinedButton.icon(
            key: const ValueKey('sync-stop-sharing'),
            style: _dangerStyle(context),
            onPressed: idle ? _stop : null,
            icon: const Icon(Icons.link_off),
            label: Text(l10n.syncStopSharing),
          ),
          hint: l10n.syncStopSharingHint,
        ),
      ],
    );
  }
}

/// One device of the shop in the main device's list.
class _DeviceRow extends StatelessWidget {
  const _DeviceRow({
    super.key,
    required this.device,
    required this.name,
    required this.isThis,
    required this.now,
    required this.locale,
    required this.checking,
    required this.onRemove,
  });

  final ShopDevice device;
  final String name;
  final bool isThis;
  final DateTime now;

  /// The app's language, for the clock time of the last sync.
  final String locale;

  /// It is being asked what it still has to send (the owner tapped
  /// "Remove"): the row says so where its button was.
  final bool checking;

  /// Null where the device cannot be removed (the main device itself, a
  /// device that was removed already) or not right now.
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final removed = !device.isActive;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final facts = [
      l10n.syncDeviceNo(device.deviceNo),
      if (device.prefix.isNotEmpty) l10n.syncDevicePrefix(device.prefix),
      if (device.appVersion.isNotEmpty) l10n.syncDeviceApp(device.appVersion),
      if (device.model.isNotEmpty) device.model,
    ];
    final seen = device.lastSeenAt;
    final synced = device.lastSyncAt;
    final pending = device.pendingUploads;
    final amber = syncToneColor(context, SyncTone.waiting);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 2, end: 12),
            child: Icon(
              device.isHub ? Icons.hub_outlined : Icons.smartphone_outlined,
              color: removed ? scheme.outline : scheme.primary,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: removed ? scheme.outline : null,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (device.isHub) _Badge(text: l10n.syncMainDevice),
                    if (isThis) _Badge(text: l10n.syncThisDevice),
                    if (removed)
                      _Badge(text: l10n.syncDeviceRemoved, muted: true),
                  ],
                ),
                const SizedBox(height: 4),
                Text(facts.join(' · '), style: muted),
                // The main device does not visit itself; a removed device
                // no longer comes.
                if (!device.isHub && !removed) ...[
                  // When it last gave or took something — its last visit
                  // for a device that has not said since app 1.4b.
                  Text(
                    synced != null
                        ? syncLastSyncedText(
                            l10n,
                            synced,
                            now: now,
                            locale: locale,
                          )
                        : seen == null
                            ? l10n.syncNeverSeen
                            : l10n.syncLastSeen(
                                syncAgoText(l10n, seen, now: now),
                              ),
                    key: ValueKey('sync-device-last-${device.deviceNo}'),
                    style: muted,
                  ),
                  // WHAT IT STILL HOLDS FOR THIS DEVICE, as it last said.
                  // A device that never came says nothing yet: "Not seen
                  // yet" above is all there is to know.
                  if (pending != null || synced != null || seen != null)
                    Text(
                      pending == null
                          ? l10n.syncUpDeviceUnknown
                          : pending > 0
                              ? l10n.syncUpDevicePending(pending)
                              : l10n.syncUpDeviceAllUploaded,
                      key: ValueKey('sync-device-uploads-${device.deviceNo}'),
                      style: pending != null && pending > 0
                          ? muted?.copyWith(
                              color: amber,
                              fontWeight: FontWeight.w600,
                            )
                          : muted,
                    ),
                  // Rows of it that arrived before the rows they belong to.
                  if (device.waitingRows > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                              top: 1,
                              end: 4,
                            ),
                            child: Icon(
                              Icons.warning_amber_rounded,
                              size: 16,
                              color: amber,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              l10n.syncUpDeviceHeld(device.waitingRows),
                              key: ValueKey(
                                'sync-device-held-${device.deviceNo}',
                              ),
                              style: muted?.copyWith(color: amber),
                            ),
                          ),
                        ],
                      ),
                    ),
                  // It cannot sync until one of the two is updated (app
                  // 1.4.3): which one. No height for a device that syncs.
                  DeviceSkewLine(deviceNo: device.deviceNo, name: name),
                  // Move the main device here; replace it (app 1.4.3).
                  HubChangeDeviceActions(
                    deviceNo: device.deviceNo,
                    name: name,
                    enabled: onRemove != null,
                  ),
                ],
                // A removed device (app 1.4.3): what became of the work it
                // had not sent — handed in, coming in, or still out there.
                if (!device.isHub && removed)
                  HandInDeviceLine(deviceNo: device.deviceNo),
                if (checking)
                  Padding(
                    key: ValueKey('sync-remove-checking-${device.deviceNo}'),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(l10n.syncUpChecking, style: muted),
                        ),
                      ],
                    ),
                  )
                else if (onRemove != null)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      key: ValueKey('sync-remove-${device.deviceNo}'),
                      style: TextButton.styleFrom(
                        foregroundColor: scheme.error,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: onRemove,
                      icon: const Icon(Icons.person_remove_outlined, size: 18),
                      label: Text(l10n.syncRemoveDevice),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Main device", "This device", "Removed": a word in a small frame.
class _Badge extends StatelessWidget {
  const _Badge({required this.text, this.muted = false});

  final String text;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: muted ? scheme.surfaceContainerHighest : scheme.primaryContainer,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Text(
          text,
          style: theme.textTheme.labelMedium?.copyWith(
            color: muted ? scheme.onSurfaceVariant : scheme.onPrimaryContainer,
          ),
        ),
      ),
    );
  }
}

// ---- A phone of a shop ----------------------------------------------------

/// A PHONE OF A SHOP: how its sync is doing, "Sync now", and the way out.
class _ClientBody extends ConsumerStatefulWidget {
  const _ClientBody();

  @override
  ConsumerState<_ClientBody> createState() => _ClientBodyState();
}

class _ClientBodyState extends ConsumerState<_ClientBody> {
  bool _busy = false;

  void _syncNow() {
    final l10n = AppLocalizations.of(context);
    // Asked anew: the running sync is only there a moment after the app
    // started.
    final runtime = ref.refresh(clientRuntimeProvider);
    if (runtime == null) {
      _say(context, l10n.syncNotRunning);
      return;
    }
    runtime.syncNow();
    _say(context, l10n.syncStateSearching);
  }

  /// "CHECK EVERYTHING AGAINST THE MAIN DEVICE" (app 1.4.3, `reconcile.dart`):
  /// over the open connection — offline it says so and does nothing. The
  /// phone sells meanwhile; the status line says what is under way.
  Future<void> _checkEverything() async {
    final l10n = AppLocalizations.of(context);
    final runtime = ref.read(clientRuntimeProvider);
    if (runtime == null || !runtime.isConnected) {
      _say(context, l10n.reconCheckNotConnected);
      return;
    }
    setState(() => _busy = true);
    try {
      final result = await runtime.checkEverything();
      if (!mounted) return;
      final fixed = result == null ? 0 : result.down + result.removed;
      _say(
        context,
        result == null
            ? l10n.reconCheckNotConnected
            : fixed == 0 && result.up == 0
                ? l10n.reconCheckSame
                : l10n.reconCheckDone(
                    formatMinor(fixed, decimals: 0, locale: l10n.localeName),
                  ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// LEAVING THE SHOP (app 1.4b). What this phone made and the main device
  /// has not got would never reach the shop once it has left — so:
  ///
  /// - nothing unsent: the ordinary question, as before;
  /// - something unsent: [SyncLeaveBlockedDialog] — the number, "Sync now",
  ///   counted again as the sync moves. Leaving all the same is the
  ///   Owner's decision alone: a tick there, then the gate of every
  ///   Owner-only action here (the PIN; in a shop with users the Owner, or
  ///   an Owner's PIN), and the audit log gets the number.
  ///
  /// The database counts once more inside the leave itself: a sale made
  /// between the question and the answer brings the dialog back.
  Future<void> _leave() async {
    final l10n = AppLocalizations.of(context);
    final database = ref.read(databaseProvider);
    final restart = ref.read(appRestartProvider);
    // THE CARDS THIS DEVICE HAS NOT SOLD GO BACK FIRST (app 1.4.2), when
    // the main device can be told — asked once the owner has said "leave".
    final client = ref.read(clientRuntimeProvider);
    var returned = false;
    var left = false;
    try {
      left = await _leaveAfter(
        l10n,
        database,
        restart,
        giveBack: () async {
          if (returned) return;
          returned = true;
          await client?.returnCodes();
        },
      );
    } finally {
      // It did not leave after all: it may be handed cards again.
      if (returned && !left) unawaited(client?.keepCodes());
    }
  }

  /// True when this device has left the shop.
  Future<bool> _leaveAfter(
    AppLocalizations l10n,
    AppDatabase database,
    Future<void> Function(AppDatabase, AppRestartNotice?) restart, {
    required Future<void> Function() giveBack,
  }) async {
    var unsent = await runSave<PendingUploads>(
      context,
      () => SyncRepository(database.db).pendingUploads(),
      what: 'leave shop',
    );
    while (unsent != null) {
      if (!mounted) return false;
      final blocked = unsent;
      final bool force;
      if (blocked.isEmpty) {
        final yes = await showDialog<bool>(
          context: context,
          builder: (_) => SyncConfirmDialog(
            key: const ValueKey('sync-leave-dialog'),
            title: l10n.syncLeaveConfirmTitle,
            message: l10n.syncLeaveConfirmText,
            confirm: l10n.syncLeaveConfirm,
            danger: true,
          ),
        );
        if (yes != true || !mounted) return false;
        force = false;
      } else {
        final choice = await showDialog<SyncLeaveChoice>(
          context: context,
          builder: (_) => SyncLeaveBlockedDialog(
            key: const ValueKey('sync-leave-blocked-dialog'),
            unsent: blocked,
          ),
        );
        if (choice == null || !mounted) return false;
        force = choice == SyncLeaveChoice.leaveAnyway;
        if (force &&
            !await requirePinIfSet(
              context,
              reason: l10n.syncUpLeavePinReason,
            )) {
          return false;
        }
        if (!mounted) return false;
      }
      setState(() => _busy = true);
      try {
        await giveBack();
        if (!mounted) return false;
        // "None" = it left; anything else is what stood in the way.
        unsent = await runSave<PendingUploads>(
          context,
          () async {
            try {
              await DeviceRepository(database.db)
                  .leaveShop(evenWithUnsent: force);
              return PendingUploads.none;
            } on UnsentWorkException catch (stillThere) {
              return stillThere.unsent;
            }
          },
          what: 'leave shop',
        );
        if (unsent != null && unsent.isEmpty) {
          await restart(database, null);
          if (mounted) ref.invalidate(deviceIdentityProvider);
          return true;
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final status = _statusOf(ref, DeviceRole.client);
    final problem = status.problem;
    // Removed, unknown or too far behind: the way on is out and in again,
    // so that is the button that stands out. Otherwise it is "Sync now".
    final mustRejoin = problem != null && syncProblemNeedsRejoin(problem);

    final leave = _Choice(
      button: mustRejoin
          ? FilledButton.icon(
              key: const ValueKey('sync-leave'),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: _busy ? null : _leave,
              icon: const Icon(Icons.logout),
              label: Text(l10n.syncLeaveShop),
            )
          : OutlinedButton.icon(
              key: const ValueKey('sync-leave'),
              style: _dangerStyle(context),
              onPressed: _busy ? null : _leave,
              icon: const Icon(Icons.logout),
              label: Text(l10n.syncLeaveShop),
            ),
      hint: l10n.syncLeaveShopHint,
    );
    final syncNow = mustRejoin
        ? OutlinedButton.icon(
            key: const ValueKey('sync-now'),
            onPressed: _busy ? null : _syncNow,
            icon: const Icon(Icons.sync),
            label: Text(l10n.syncNow),
          )
        : FilledButton.icon(
            key: const ValueKey('sync-now'),
            onPressed: _busy ? null : _syncNow,
            icon: const Icon(Icons.sync),
            label: Text(l10n.syncNow),
          );

    // "Check the connection" (app 1.4.3): a page that only looks.
    final checkConnection = _Choice(
      button: OutlinedButton.icon(
        key: const ValueKey('sync-check-connection'),
        onPressed: () => openConnectionCheck(context),
        icon: const Icon(Icons.network_check),
        label: Text(l10n.diagConnTitle),
      ),
      hint: l10n.diagConnHint,
    );

    return ListView(
      key: const ValueKey('sync-client'),
      padding: const EdgeInsets.all(16),
      children: [
        // Removed from the shop (app 1.4.3): what was handed in, what still
        // waits, what to do. No height on every other device.
        const RemovedDeviceBanner(padding: EdgeInsets.only(bottom: 16)),
        _Panel(
          key: const ValueKey('sync-status-card'),
          child: SyncStatusView(status: status),
        ),
        const SizedBox(height: 16),
        if (mustRejoin) ...[
          leave,
          const SizedBox(height: 16),
          syncNow,
          const SizedBox(height: 16),
          checkConnection,
          const SizedBox(height: 24),
          // Another main device (app 1.4.3): follow it, or become it.
          const HubChangeClientPanel(),
        ] else ...[
          syncNow,
          const SizedBox(height: 16),
          checkConnection,
          const SizedBox(height: 16),
          // "Check everything against the main device" (app 1.4.3).
          _Choice(
            button: OutlinedButton.icon(
              key: const ValueKey('sync-check-everything'),
              onPressed: _busy ? null : _checkEverything,
              icon: const Icon(Icons.compare_arrows),
              label: Text(l10n.reconCheckButton),
            ),
            hint: l10n.reconCheckHint,
          ),
          const SizedBox(height: 24),
          // Another main device (app 1.4.3): follow it, or become it.
          const HubChangeClientPanel(),
          const SizedBox(height: 32),
          leave,
        ],
      ],
    );
  }
}
