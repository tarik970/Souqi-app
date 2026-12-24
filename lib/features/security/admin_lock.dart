import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/providers.dart';
import '../../config/device_gate.dart';
import '../../domain/models/permission.dart'
    show fieldPhonePermissions, ownerAreaPermissions;
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../users/authorize.dart' show refusedOnFieldPhone;
import '../users/user_session.dart';
import 'audit_providers.dart';
import 'pin_dialogs.dart';
import 'pin_session.dart';

// What every caller of this file's gates names.
export '../../domain/models/permission.dart' show Permission;
export '../users/user_session.dart' show multiUserProvider;

/// "PIN TO OPEN SETTINGS, ARCHIVE AND STATISTICS" (off by default) — the
/// three places where a shop's set-up, its history and its figures are.
///
/// ONE SESSION for the three, with the rules of everything the PIN opens
/// ([PinSessionNotifier], the same class behind the debts): it locks again
/// after the "lock again after" time without a touch, and at once when the
/// app goes to the background — two minutes later when the app itself sent
/// the seller away (a share sheet, a file picker: `PinBackgroundGuard`).
///
/// The pieces:
/// - [requireAdminAccess]: asked by the three tiles of the home screen
///   before they open.
/// - [AdminLockGate]: around each of the three screens. It is what keeps
///   the session honest once a screen is open — see there.
/// - [AdminRequirePinTile]: the switch, in Settings → Security.
///
/// IN A SHOP WITH USERS (app 1.3.0) the setting is not asked: each of these
/// screens is behind its PERMISSION, always ([adminSessionOf]). A user whose
/// role has it walks in; one whose role has not sees the lock, and "Unlock"
/// is "Ask a manager".
final adminRequirePinProvider = FutureProvider<bool>((ref) async {
  if (ref.watch(multiUserProvider)) return true;
  return ref
      .watch(settingsRepositoryProvider)
      .getBool(SettingsKeys.adminRequirePin);
});

/// WHETHER THE SCREEN BEHIND [permission] IS LOCKED AT ALL (app 1.4.5):
/// [adminRequirePinProvider] — and, on a COUNTER OF A SHOP WITHOUT USERS,
/// the owner's part of the app (the settings, with backup and the devices
/// under them) whenever the shop has a PIN, whatever the switch says: a
/// counter is an open till, but its set-up is the owner's.
final adminGateProvider =
    FutureProvider.family<bool, Permission>((ref, permission) async {
  if (ref.watch(multiUserProvider)) return true;
  final openCounter =
      ref.watch(userSessionProvider.select((s) => s.openCounter));
  if (openCounter &&
      ownerAreaPermissions.contains(permission) &&
      await ref.watch(pinIsSetProvider.future)) {
    return true;
  }
  return ref.watch(adminRequirePinProvider.future);
});

/// Settings, the archive and the statistics, unlocked with the PIN.
class AdminUnlockNotifier extends PinSessionNotifier {}

final adminUnlockedProvider =
    NotifierProvider<AdminUnlockNotifier, bool>(AdminUnlockNotifier.new);

/// The session a screen behind [permission] reads: without users the one
/// PIN session of the three screens, as always; in a shop with users the
/// session of that permission.
NotifierProvider<PinSessionNotifier, bool> adminSessionOf(
  Permission permission, {
  required bool multiUser,
}) =>
    multiUser ? permissionSessionProvider(permission) : adminUnlockedProvider;

/// The gate in front of Settings, the Archive and the Statistics: with the
/// setting on, asks for the PIN unless the session is still unlocked.
/// Returns whether the caller may go on. With the setting off it asks
/// nothing.
///
/// [permission] is what the screen is behind in a shop with users: there
/// this is the permission check (and "Ask a manager" for a user without
/// it), whatever the setting says.
Future<bool> requireAdminAccess(
  BuildContext context, {
  required Permission permission,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  if (refusedOnFieldPhone(context, permission)) return false;
  if (!await container.read(adminGateProvider(permission).future)) return true;
  final session = adminSessionOf(
    permission,
    multiUser: container.read(multiUserProvider),
  );
  if (container.read(session)) {
    // Opening one of the three is using the session.
    container.read(session.notifier).touch();
    return true;
  }
  // The idle time is read before the timer needs it.
  await container.read(pinAutoLockMinutesProvider.future);
  if (!context.mounted) return false;
  final l10n = AppLocalizations.of(context);
  if (!await requirePin(
    context,
    reason: l10n.pinReasonAdminAccess,
    permission: permission,
  )) {
    return false;
  }
  container.read(session.notifier).unlock();
  return true;
}

/// Around a whole screen — Settings, the Archive, the Statistics. With the
/// setting off it is [child] and nothing else.
///
/// With it on:
/// - [child] is shown only while the session is unlocked; otherwise a lock
///   and an "Unlock" button are, under the screen's own title. Until the
///   PIN has been entered nothing of [child] is built — and so nothing is
///   read.
/// - EVERY TOUCH ANYWHERE IN THE APP COUNTS AS USING THE SESSION WHILE THIS
///   SCREEN IS OPEN, whatever is on top of it: Settings is a tree of pages
///   (invoice settings, currencies, backup…) and an archive is mostly its
///   invoices, and an owner who spends ten minutes inside one of them is
///   not idle. Once they are back on the home screen this gate is gone, the
///   touches of a sale no longer count, and the session runs out.
/// - WHEN THE SESSION LOCKS, whatever was opened from this screen closes
///   (the rule of `PinGuardedRoute`): an invoice of the archive or a page
///   of the settings must not stay readable on top of a locked door. This
///   screen itself is hidden, not thrown away — its search, its scroll
///   position are there again after the PIN.
class AdminLockGate extends ConsumerStatefulWidget {
  const AdminLockGate({
    super.key,
    required this.title,
    required this.permission,
    required this.child,
  });

  /// The title of the screen, shown over the lock.
  final String title;

  /// What the screen is behind in a shop with users.
  final Permission permission;
  final Widget child;

  @override
  ConsumerState<AdminLockGate> createState() => _AdminLockGateState();
}

class _AdminLockGateState extends ConsumerState<AdminLockGate> {
  /// The session was open at least once while this gate was on screen:
  /// [AdminLockGate.child] exists and is kept.
  bool _built = false;

  @override
  void initState() {
    super.initState();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    super.dispose();
  }

  NotifierProvider<PinSessionNotifier, bool> get _session => adminSessionOf(
        widget.permission,
        multiUser: ref.read(multiUserProvider),
      );

  void _onPointer(PointerEvent event) {
    if (event is! PointerDownEvent || !mounted) return;
    // Does nothing while the session is locked (or the setting is off).
    ref.read(_session.notifier).touch();
  }

  /// The session just locked: close what was opened from this screen.
  void _closeWhatIsOnTop() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (ref.read(adminGateProvider(widget.permission)).value != true) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive || route.isCurrent) return;
    Navigator.of(context).popUntil((candidate) => candidate == route);
  }

  @override
  Widget build(BuildContext context) {
    final required = ref.watch(adminGateProvider(widget.permission)).value;
    final session = adminSessionOf(
      widget.permission,
      multiUser: ref.watch(multiUserProvider),
    );
    final unlocked = ref.watch(session);
    ref.listen(session, (previous, next) {
      if (previous == true && !next && mounted) _closeWhatIsOnTop();
    });
    // Until the setting is read, nothing of the screen is shown.
    if (required == null) {
      return Scaffold(appBar: AppBar(title: Text(widget.title)));
    }
    // (A distributor's phone holds nothing of it: it says so.)
    final open = (!required || unlocked) && !_notHere(widget.permission);
    if (open) _built = true;

    // ONE shape of tree whatever the state, so [child] keeps its place —
    // and its state — when the door closes and opens again.
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_built)
          Offstage(
            offstage: !open,
            child: TickerMode(enabled: open, child: widget.child),
          )
        else
          const SizedBox.shrink(),
        if (!open)
          _LockedScreen(title: widget.title, permission: widget.permission),
      ],
    );
  }
}

/// This is a distributor's phone, and what [permission] opens never reached
/// it (app 2.0.7).
bool _notHere(Permission permission) =>
    DeviceGate.isField && fieldPhonePermissions.contains(permission);

class _LockedScreen extends StatelessWidget {
  const _LockedScreen({required this.title, required this.permission});

  final String title;
  final Permission permission;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final notHere = _notHere(permission);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.lock_outline,
                size: 40,
                color: theme.colorScheme.outline,
              ),
              const SizedBox(height: 12),
              Text(
                notHere ? l10n.fieldNoFigures : l10n.adminLockedMessage,
                key: const ValueKey('admin-locked'),
                textAlign: TextAlign.center,
              ),
              if (!notHere) ...[
                const SizedBox(height: 12),
                FilledButton.tonal(
                  key: const ValueKey('admin-unlock'),
                  onPressed: () =>
                      requireAdminAccess(context, permission: permission),
                  child: Text(l10n.unlock),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Settings → Security → "PIN to open settings, archive and statistics"
/// (off by default).
///
/// Switching it ON makes sure a PIN exists first; switching it OFF asks for
/// the PIN — taking a lock off is exactly what the lock is for. Both are
/// written to the audit log.
class AdminRequirePinTile extends ConsumerWidget {
  const AdminRequirePinTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final on = ref.watch(adminRequirePinProvider).value ?? false;
    return SwitchListTile(
      key: const ValueKey('setting-admin-require-pin'),
      secondary: const Icon(Icons.admin_panel_settings_outlined),
      title: Text(l10n.adminRequirePinTitle),
      subtitle: Text(l10n.adminRequirePinSubtitle),
      value: on,
      onChanged: (value) async {
        final container = ProviderScope.containerOf(context, listen: false);
        final allowed = value
            ? await ensurePinIsSet(context, reason: l10n.adminRequirePinTitle, permission: Permission.settings)
            : await requirePin(context, reason: l10n.pinReasonAdminAccess, permission: Permission.settings);
        if (!allowed) return;
        await container
            .read(settingsRepositoryProvider)
            .setBool(SettingsKeys.adminRequirePin, value);
        await container
            .read(auditRepositoryProvider)
            .log(value ? AuditAction.adminLockOn : AuditAction.adminLockOff);
        // Whoever just set the lock (or entered the PIN to remove it) is
        // the one holding the key — and is standing inside Settings.
        container.read(adminUnlockedProvider.notifier).unlock();
        container
          ..invalidate(adminRequirePinProvider)
          ..invalidate(auditLogProvider);
      },
    );
  }
}
