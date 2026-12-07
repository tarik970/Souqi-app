import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/repositories/sync_repository.dart';
import '../../data/sync/device_repository.dart';
import '../../data/sync/sync_runtime.dart';
import '../../l10n/generated/app_localizations.dart';
import '../backup/backup_providers.dart';
import '../customers/customers_providers.dart';
import '../license/license_providers.dart';
import '../security/pin_dialogs.dart';
import 'add_device_screen.dart';
import 'join_shop_screen.dart';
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

  String _nameOf(AppLocalizations l10n, ShopDevice device) =>
      device.name.trim().isEmpty ? l10n.syncDeviceNoName : device.name.trim();

  Future<void> _add() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const AddDeviceScreen()),
    );
    if (mounted) ref.invalidate(shopDevicesProvider);
  }

  Future<void> _remove(ShopDevice device) async {
    final l10n = AppLocalizations.of(context);
    final name = _nameOf(l10n, device);
    // Read before the dialog: nothing is asked of `ref` after an await.
    // (Asked anew: the running sync is only there a moment after the app
    // started.)
    final hub = ref.refresh(hubRuntimeProvider);
    final db = ref.read(databaseProvider).db;
    final yes = await showDialog<bool>(
      context: context,
      builder: (_) => SyncConfirmDialog(
        key: const ValueKey('sync-remove-dialog'),
        title: l10n.syncRemoveConfirmTitle(name),
        message: l10n.syncRemoveConfirmText,
        confirm: l10n.syncRemoveConfirm,
        danger: true,
      ),
    );
    if (yes != true || !mounted) return;
    // The running sync also ends the device's connection; without one
    // (the sharing did not start) the list alone is changed.
    final removed = await runSave<bool>(
      context,
      () => hub != null
          ? hub.revoke(device.deviceNo)
          : DeviceRepository(db).revoke(device.deviceNo),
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
        message: l10n.syncStopConfirmText,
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
    final hint = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return ListView(
      key: const ValueKey('sync-hub'),
      padding: const EdgeInsets.all(16),
      children: [
        _Panel(
          key: const ValueKey('sync-status-card'),
          child: SyncStatusView(status: status),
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
          onPressed: full || !reachable || _busy ? null : _add,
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
            onRemove: device.isActive && !device.isHub && !_busy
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
        const SizedBox(height: 24),
        _Choice(
          button: OutlinedButton.icon(
            key: const ValueKey('sync-stop-sharing'),
            style: _dangerStyle(context),
            onPressed: _busy ? null : _stop,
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
    required this.onRemove,
  });

  final ShopDevice device;
  final String name;
  final bool isThis;
  final DateTime now;

  /// Null where the device cannot be removed (the main device itself, a
  /// device that was removed already).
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
                if (!device.isHub && !removed)
                  Text(
                    seen == null
                        ? l10n.syncNeverSeen
                        : l10n.syncLastSeen(syncAgoText(l10n, seen, now: now)),
                    style: muted,
                  ),
                if (onRemove != null)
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

  Future<void> _leave() async {
    final l10n = AppLocalizations.of(context);
    final database = ref.read(databaseProvider);
    final restart = ref.read(appRestartProvider);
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
    if (yes != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final done = await runSave<bool>(
        context,
        () async {
          await DeviceRepository(database.db).leaveShop();
          return true;
        },
        what: 'leave shop',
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

    return ListView(
      key: const ValueKey('sync-client'),
      padding: const EdgeInsets.all(16),
      children: [
        _Panel(
          key: const ValueKey('sync-status-card'),
          child: SyncStatusView(status: status),
        ),
        const SizedBox(height: 16),
        if (mustRejoin) ...[
          leave,
          const SizedBox(height: 16),
          syncNow,
        ] else ...[
          syncNow,
          const SizedBox(height: 32),
          leave,
        ],
      ],
    );
  }
}
