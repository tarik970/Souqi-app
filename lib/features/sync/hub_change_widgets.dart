import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/backup/backup_file.dart';
import '../../core/logging/error_log.dart';
import '../../core/platform/native_bridge.dart';
import '../../core/providers.dart';
import '../../core/sync/link.dart' show SyncLink;
import '../../core/sync/pairing_code.dart';
import '../../core/money/money_format.dart' show localizeDigits;
import '../../core/widgets/save_guard.dart';
import '../../data/backup/backup_service.dart';
import '../../data/sync/code_key_import.dart';
import '../../data/repositories/sync_repository.dart';
import '../../data/sync/device_repository.dart';
import '../../data/sync/field_copy.dart' show FieldPhone;
import '../../data/sync/hub_change.dart';
import '../../data/sync/sync_protocol.dart' show SyncRefusedException;
import '../../data/sync/sync_runtime.dart' show ClientRuntime;
import '../../domain/models/voucher.dart' show AuditAction, AuditEntry;
import '../../l10n/generated/app_localizations.dart';
import '../backup/backup_dialogs.dart';
import '../backup/backup_providers.dart';
import '../invoice/invoice_providers.dart';
import '../security/pin_dialogs.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';
import '../vouchers/voucher_providers.dart';
import '../year_archive/archive_sync_widgets.dart' show archMoment;
import 'add_device_screen.dart';
import 'join_shop_screen.dart'
    show joinFailureOf, joinFailureText, joinScannerProvider;
import 'sync_dialogs.dart';
import 'sync_providers.dart';

/// THE MAIN DEVICE CHANGES (app 1.4.3, `hub_change.dart`) — what the Devices
/// & sync page shows of it:
///
/// - on a COUNTER: "Make this phone the main device" (the old one is gone
///   for good: Owner PIN and a typed word, the copy's age on screen) and
///   "Connect to the new main device" (its code, scanned);
/// - on the MAIN DEVICE: a move under way ("Cancel the move"), "«N» is the
///   main device now" with "Hand in now" (app 1.4.4), the old
///   main device's locked cards ("Import the card key" / "Write them off"),
///   and on each device's row "Move the main device here" and "Replace with
///   a new phone".

// ---- What the screens read ---------------------------------------------------

/// The main device's side, with the names of the devices it mentions.
class HubChangeView {
  const HubChangeView(this.state, this.names);

  final HubChangeState state;
  final Map<int, String> names;

  String nameOf(int no) => names[no] ?? '$no';

  /// Nothing to show.
  bool get quiet =>
      state.movingTo == null &&
      state.replacedBy == null &&
      (state.lockedPool == null || state.lockedCodes == 0);
}

final hubChangeProvider = FutureProvider.autoDispose<HubChangeView>((
  ref,
) async {
  // Read again whenever the sync says something moved.
  ref.watch(syncStatusProvider.select((s) => s.value?.revision ?? 0));
  ref.watch(syncStatusProvider.select((s) => s.value?.phase));
  final db = ref.watch(databaseProvider).db;
  final state = await HubChange.state(db);
  final names = <int, String>{};
  for (final no in {state.movingTo, state.replacedBy, state.lockedPool}) {
    if (no != null) names[no] = await HubChange.deviceName(db, no);
  }
  return HubChangeView(state, names);
});

/// How a counter reaches the new main device whose code it scanned when no
/// sync runs here (null: `PairingDialer.open`, the network). Tests give
/// their own link.
final hubmFollowDialProvider =
    Provider<Future<SyncLink> Function(PairingOffer offer)?>((ref) => null);

/// A counter's side: whether it may be made the main device (null = not:
/// removed, or not a counter) and whether its old card key still goes to
/// the main device.
/// — and whether it is a distributor's phone ([FieldPhone.holdsLess]), which
/// is never made the main device.
final hubChangeClientProvider = FutureProvider.autoDispose<
    ({PromoteInfo? info, bool handOverDue, bool holdsLess})>((ref) async {
  ref.watch(syncStatusProvider.select((s) => s.value?.phase));
  ref.watch(syncStatusProvider.select((s) => s.value?.lastSyncAt));
  final db = ref.watch(databaseProvider).db;
  return (
    info: await HubChange.promoteInfo(db),
    handOverDue: (await HubChange.state(db)).handOverDue,
    holdsLess: await FieldPhone.holdsLess(db),
  );
});

// ---- The audit log -----------------------------------------------------------

/// The facts of a `HUB_PROMOTE` / `HUB_MOVE` / `DEVICE_REPLACE` /
/// `CODE_KEY_IMPORT` line that the log's ordinary facts do not say (the
/// device's name and a `count` are said there).
List<String> hubmAuditFacts(
  AppLocalizations l10n,
  AuditEntry line, {
  required String locale,
}) {
  final action = line.action;
  if (action != AuditAction.hubPromote.db &&
      action != AuditAction.hubMove.db &&
      action != AuditAction.deviceReplace.db &&
      action != AuditAction.codeKeyImport.db) {
    return const [];
  }
  final details = line.details;
  final step = details['started'] == 1
      ? l10n.hubmStepStarted
      : details['cancelled'] == 1
          ? l10n.hubmStepCancelled
          : details['took_over'] == 1
              ? l10n.hubmStepTookOver
              : details['demoted'] == 1
                  ? l10n.hubmStepDemoted
                  : details['follow'] == 1
                      ? l10n.hubmStepFollow
                      : null;
  return [
    if (step != null) l10n.hubmAuditStep(step),
    if (details['copy_at'] is int)
      l10n.hubmAuditCopyAt(
        archMoment(
          DateTime.fromMillisecondsSinceEpoch(
            details['copy_at']! as int,
            isUtc: true,
          ),
          locale,
        ),
      ),
    if (details['codes'] is int && (details['codes']! as int) > 0)
      l10n.hubmAuditCards(localizeDigits('${details['codes']}', locale)),
  ];
}

// ---- Shared pieces -----------------------------------------------------------

void _say(BuildContext context, String message) =>
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));

/// The Owner's gate: in a shop with users the Owner (or an Owner's PIN);
/// otherwise the PIN when one is set. Null = refused; otherwise who
/// allowed it ('' = whoever is signed in, or nobody to name).
Future<String?> _ownerGate(BuildContext context, String reason) async {
  final container = ProviderScope.containerOf(context, listen: false);
  if (container.read(multiUserProvider)) {
    final approval = await authorizeBy(context, null, detail: reason);
    return approval == null ? null : approval.approvedByName ?? '';
  }
  return await requirePinIfSet(context, reason: reason) ? '' : null;
}

ButtonStyle _dangerOutline(BuildContext context) {
  final error = Theme.of(context).colorScheme.error;
  return OutlinedButton.styleFrom(
    foregroundColor: error,
    side: BorderSide(color: error),
  );
}

/// A button with the line under it that says what it does.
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

/// A framed notice with an icon, a title, its text and its buttons.
class _Notice extends StatelessWidget {
  const _Notice({
    super.key,
    required this.icon,
    required this.title,
    required this.text,
    this.danger = false,
    this.actions = const [],
  });

  final IconData icon;
  final String title;
  final String text;
  final bool danger;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tone = danger ? scheme.error : scheme.primary;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: tone),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: tone),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(title, style: theme.textTheme.titleSmall),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(text),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: actions),
            ],
          ],
        ),
      ),
    );
  }
}

// ---- On the main device ------------------------------------------------------

/// The main device's notices: a move under way, a newer main device, the
/// old main device's locked cards. No height while there is none.
class HubChangeHubPanel extends ConsumerStatefulWidget {
  const HubChangeHubPanel({super.key});

  @override
  ConsumerState<HubChangeHubPanel> createState() => _HubChangeHubPanelState();
}

class _HubChangeHubPanelState extends ConsumerState<HubChangeHubPanel> {
  bool _busy = false;

  Future<void> _guard(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// "Cancel the move": this device takes work again.
  Future<void> _cancelMove() => _guard(() async {
        final l10n = AppLocalizations.of(context);
        final container = ProviderScope.containerOf(context, listen: false);
        final hub = container.read(hubRuntimeProvider);
        final db = container.read(databaseProvider).db;
        final done = await runSave<bool>(
          context,
          () async {
            if (hub != null) {
              await hub.cancelMove();
            } else {
              await HubChange.cancelMove(db);
            }
            return true;
          },
          what: 'cancel move',
        );
        container.invalidate(hubChangeProvider);
        if (done == true && mounted) _say(context, l10n.hubmMoveCancelled);
      });

  /// "Hand in now" (app 1.4.4): the main device that was replaced becomes
  /// what hands in to the new one — what the sync does by itself as soon
  /// as it hears of it; this is the button for when it did not (the app
  /// was not running). No way back to a counter: it is retired after.
  Future<void> _handInNow() => _guard(() async {
        final container = ProviderScope.containerOf(context, listen: false);
        final database = container.read(databaseProvider);
        final restart = container.read(appRestartProvider);
        // Nobody is served any more: the running sync stops first.
        await container.read(hubRuntimeProvider)?.stop();
        if (!mounted) return;
        await runSave<bool>(
          context,
          () => HubChange.retireReplaced(database.db),
          what: 'replaced main device hands in',
        );
        // Whatever came of it, the app starts over as what it is now.
        await restart(database, null);
      });

  /// "Write them off": the old main device's unsold cards are voided.
  Future<void> _writeOff(int pool, int count, String name) => _guard(() async {
        final l10n = AppLocalizations.of(context);
        final container = ProviderScope.containerOf(context, listen: false);
        final db = container.read(databaseProvider).db;
        final yes = await showDialog<bool>(
          context: context,
          builder: (_) => SyncConfirmDialog(
            key: const ValueKey('hubm-writeoff-dialog'),
            title: l10n.hubmWriteOffTitle(name),
            message: l10n.hubmWriteOffText(count, name),
            confirm: l10n.hubmWriteOffConfirm,
            danger: true,
          ),
        );
        if (yes != true || !mounted) return;
        final approvedBy = await _ownerGate(context, l10n.hubmWriteOff);
        if (approvedBy == null || !mounted) return;
        final written = await runSave<int>(
          context,
          () => CodeKeyImport.writeOff(
            db,
            pool: pool,
            approvedBy: approvedBy,
          ),
          what: 'write off cards',
        );
        refreshVoucherData(container);
        container.invalidate(hubChangeProvider);
        if (written != null && mounted) {
          _say(context, l10n.hubmWriteOffDone(written));
        }
      });

  /// "Import the card key": a backup of the old main device and its
  /// password; only the card key is taken from it.
  Future<void> _import(int pool, String name) => _guard(() async {
        final l10n = AppLocalizations.of(context);
        final container = ProviderScope.containerOf(context, listen: false);
        final db = container.read(databaseProvider).db;
        final cipher = container.read(codeCipherProvider);
        final bridge = container.read(nativeBridgeProvider);
        final service = container.read(backupServiceProvider);
        final go = await showDialog<bool>(
          context: context,
          builder: (_) => SyncConfirmDialog(
            key: const ValueKey('hubm-import-dialog'),
            title: l10n.hubmImportKey,
            message:
                '${l10n.hubmImportKeyHint(name)}\n\n${l10n.hubmImportKeyRisk(name)}',
            confirm: l10n.hubmImportPick,
          ),
        );
        if (go != true || !mounted) return;
        final approvedBy = await _ownerGate(context, l10n.hubmImportKey);
        if (approvedBy == null || !mounted) return;
        final PickedFile? picked;
        try {
          picked = await bridge.pickFile();
        } on Object {
          if (mounted) _say(context, l10n.hubmImportFailed);
          return;
        }
        if (picked == null || !mounted) return;
        ExtractedBackup? extracted;
        try {
          try {
            extracted = await runWithProgress(
              context,
              l10n.restoreChecking,
              () => service.inspect(picked!.path),
            );
          } on Object {
            if (mounted) _say(context, l10n.hubmImportFailed);
            return;
          }
          if (!mounted) return;
          final opened = await showDialog<Object>(
            context: context,
            builder: (_) => BackupUnlockDialog(
              manifest: extracted!.manifest,
              unlock: (password) => service.unlock(extracted!, password),
            ),
          );
          if (!mounted) return;
          if (opened is! UnlockedBackup) {
            if (opened != null) _say(context, l10n.hubmImportFailed);
            return;
          }
          Uint8List? key;
          try {
            final text = opened.voucherKeys;
            key = text == null ? null : base64Decode(text);
          } on FormatException {
            key = null;
          }
          if (key == null || key.length != 64) {
            _say(context, l10n.hubmImportNoKey);
            return;
          }
          final Object result;
          try {
            result = await runWithProgress<Object>(
              context,
              l10n.hubmImportKey,
              () async {
                try {
                  return await CodeKeyImport(db, cipher).run(
                    key!,
                    pool: pool,
                    approvedBy: approvedBy,
                  );
                } on WrongCardKeyException catch (wrong) {
                  return wrong;
                }
              },
            );
          } on Object catch (error, stack) {
            reportError(error, stack, context: 'card key import');
            if (mounted) _say(context, l10n.hubmImportFailed);
            return;
          }
          refreshVoucherData(container);
          container.invalidate(hubChangeProvider);
          if (!mounted) return;
          _say(
            context,
            result is int
                ? l10n.hubmImportDone(result)
                : l10n.hubmImportWrongKey(name),
          );
        } finally {
          await extracted?.discard();
        }
      });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final view = ref.watch(hubChangeProvider).value;
    if (view == null || view.quiet) return const SizedBox.shrink();
    final state = view.state;
    final moving = state.movingTo;
    final replacedBy = state.replacedBy;
    final pool = state.lockedPool;
    return Column(
      key: const ValueKey('hubm-hub-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A newer main device: this one serves nobody until it is a
        // device of the shop (a move ends that way by itself).
        // A newer main device (app 1.4.4): this one takes no new work; it
        // hands in to that device and is retired — by itself once it knows
        // which device it is, or with one tap.
        if (replacedBy != null && replacedBy != moving && state.replacedSure)
          _Notice(
            key: const ValueKey('hubm-replaced'),
            icon: Icons.swap_horiz,
            danger: true,
            title: l10n.hubmReplacedTitle(view.nameOf(replacedBy)),
            text: l10n.hubrHandInText(view.nameOf(replacedBy)),
            actions: [
              FilledButton(
                key: const ValueKey('hubm-hand-in'),
                onPressed: _busy ? null : _handInNow,
                child: Text(l10n.hubrHandInButton),
              ),
            ],
          )
        else if (replacedBy != null && replacedBy != moving)
          _Notice(
            key: const ValueKey('hubm-replaced'),
            icon: Icons.swap_horiz,
            danger: true,
            title: l10n.hubrWaitingTitle,
            text: l10n.hubrWaitingText,
          )
        else if (moving != null)
          _Notice(
            key: const ValueKey('hubm-moving'),
            icon: Icons.swap_horiz,
            title: l10n.hubmMoving(view.nameOf(moving)),
            text: l10n.hubmCardsWait(view.nameOf(moving)),
            actions: [
              OutlinedButton(
                key: const ValueKey('hubm-cancel-move'),
                onPressed: _busy ? null : _cancelMove,
                child: Text(l10n.hubmMoveCancel),
              ),
            ],
          ),
        if (pool != null && state.lockedCodes > 0)
          _Notice(
            key: const ValueKey('hubm-locked-cards'),
            icon: Icons.lock_outline,
            title: l10n.hubmCardsLockedTitle(
              state.lockedCodes,
              view.nameOf(pool),
            ),
            text: '${l10n.hubmCardsLockedText(view.nameOf(pool))}\n\n'
                '${l10n.hubmImportKeyRisk(view.nameOf(pool))}',
            actions: [
              FilledButton.icon(
                key: const ValueKey('hubm-import-key'),
                onPressed:
                    _busy ? null : () => _import(pool, view.nameOf(pool)),
                icon: const Icon(Icons.key_outlined),
                label: Text(l10n.hubmImportKey),
              ),
              OutlinedButton(
                key: const ValueKey('hubm-write-off'),
                style: _dangerOutline(context),
                onPressed: _busy
                    ? null
                    : () => _writeOff(
                          pool,
                          state.lockedCodes,
                          view.nameOf(pool),
                        ),
                child: Text(l10n.hubmWriteOff),
              ),
            ],
          ),
      ],
    );
  }
}

/// On a device's row of the main device's list: "Move the main device
/// here" and "Replace with a new phone". [enabled]: the device is in the
/// shop and the page is not busy. Nothing while a move or a newer main
/// device is under way.
class HubChangeDeviceActions extends ConsumerWidget {
  const HubChangeDeviceActions({
    super.key,
    required this.deviceNo,
    required this.name,
    required this.enabled,
    this.field = false,
  });

  final int deviceNo;
  final String name;
  final bool enabled;

  /// It is a distributor's phone (app 2.0.7).
  final bool field;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final view = ref.watch(hubChangeProvider).value;
    if (view == null ||
        view.state.movingTo != null ||
        view.state.replacedBy != null) {
      return const SizedBox.shrink();
    }
    final hub = ref.watch(hubRuntimeProvider);
    final on = enabled && hub != null;
    return Wrap(
      spacing: 4,
      children: [
        // (A distributor's phone does not hold the whole shop: it is never
        // the main device.)
        if (!field)
          TextButton.icon(
            key: ValueKey('hubm-move-$deviceNo'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            onPressed: on ? () => hubmMove(context, deviceNo, name) : null,
            icon: const Icon(Icons.swap_horiz, size: 18),
            label: Text(l10n.hubmMoveButton),
          ),
        TextButton.icon(
          key: ValueKey('hubm-replace-$deviceNo'),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          onPressed: on ? () => hubmReplace(context, deviceNo, name) : null,
          icon: const Icon(Icons.phonelink_setup_outlined, size: 18),
          label: Text(l10n.hubmReplaceButton),
        ),
      ],
    );
  }
}

/// A DISTRIBUTOR'S PHONE, OR NOT (app 2.0.7): the owner says it here, on the
/// main device — what that means, then the Owner's gate. Nothing where the
/// shop has no second place and the device is an ordinary one.
class FieldPhoneAction extends ConsumerWidget {
  const FieldPhoneAction({
    super.key,
    required this.device,
    required this.name,
    required this.enabled,
  });

  final ShopDevice device;
  final String name;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!device.isField && !featureOn(Feature.multiLocation)) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    return TextButton.icon(
      key: ValueKey('field-${device.isField ? 'stop' : 'make'}-${device.deviceNo}'),
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      onPressed: enabled
          ? () => setFieldPhone(
                context,
                device.deviceNo,
                name,
                field: !device.isField,
              )
          : null,
      icon: const Icon(Icons.local_shipping_outlined, size: 18),
      label: Text(device.isField ? l10n.fieldStopButton : l10n.fieldMakeButton),
    );
  }
}

/// Asks, and makes [deviceNo] a distributor's phone ([field]) or an ordinary
/// device again. True when it was done.
Future<bool> setFieldPhone(
  BuildContext context,
  int deviceNo,
  String name, {
  required bool field,
}) async {
  final l10n = AppLocalizations.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final yes = await showDialog<bool>(
    context: context,
    builder: (_) => SyncConfirmDialog(
      key: const ValueKey('field-dialog'),
      icon: Icons.local_shipping_outlined,
      title: field ? l10n.fieldMakeTitle(name) : l10n.fieldStopTitle(name),
      message: field ? l10n.fieldMakeText : l10n.fieldStopText,
      confirm: field ? l10n.fieldMakeConfirm : l10n.fieldStopConfirm,
    ),
  );
  if (yes != true || !context.mounted) return false;
  final approvedBy = await _ownerGate(
    context,
    field ? l10n.fieldMakeButton : l10n.fieldStopButton,
  );
  if (approvedBy == null || !context.mounted) return false;
  final hub = container.read(hubRuntimeProvider);
  final db = container.read(databaseProvider).db;
  final done = await runSave<bool>(
    context,
    () async {
      hub != null
          ? await hub.setField(deviceNo, field: field, approvedBy: approvedBy)
          : await DeviceRepository(db)
              .setField(deviceNo, field: field, approvedBy: approvedBy);
      return true;
    },
    what: 'distributor phone',
  );
  container
    ..invalidate(shopDevicesProvider)
    ..invalidate(hubChangeProvider);
  if (done == true && context.mounted) _say(context, l10n.fieldChanged(name));
  return done == true;
}

/// MOVE THE MAIN DEVICE to [deviceNo] (connected now; Owner PIN).
Future<void> hubmMove(BuildContext context, int deviceNo, String name) async {
  final l10n = AppLocalizations.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final hub = container.read(hubRuntimeProvider);
  if (hub == null) {
    _say(context, l10n.syncNotRunning);
    return;
  }
  if (!hub.isConnected(deviceNo)) {
    _say(context, l10n.hubmMoveNotConnected(name));
    return;
  }
  final yes = await showDialog<bool>(
    context: context,
    builder: (_) => SyncConfirmDialog(
      key: const ValueKey('hubm-move-dialog'),
      title: l10n.hubmMoveTitle(name),
      message: l10n.hubmMoveText(name),
      confirm: l10n.hubmMoveConfirm,
    ),
  );
  if (yes != true || !context.mounted) return;
  final approvedBy = await _ownerGate(context, l10n.hubmMoveButton);
  if (approvedBy == null || !context.mounted) return;
  final result = await runSave<Object>(
    context,
    () async {
      try {
        await hub.move(deviceNo, approvedBy: approvedBy);
        return true;
      } on MoveNotPossibleException catch (no) {
        return no;
      }
    },
    what: 'move main device',
  );
  container.invalidate(hubChangeProvider);
  if (result is MoveNotPossibleException && context.mounted) {
    _say(
      context,
      result.why == 'field'
          ? l10n.fieldNoMove(name)
          : l10n.hubmMoveNotConnected(name),
    );
  }
}

/// REPLACE [deviceNo] WITH A NEW PHONE (Owner PIN): the code for the new
/// phone, which takes the old one's name, prefix and numbers.
Future<void> hubmReplace(
  BuildContext context,
  int deviceNo,
  String name,
) async {
  final l10n = AppLocalizations.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final yes = await showDialog<bool>(
    context: context,
    builder: (_) => SyncConfirmDialog(
      key: const ValueKey('hubm-replace-dialog'),
      title: l10n.hubmReplaceTitle(name),
      message: l10n.hubmReplaceText(name),
      confirm: l10n.hubmReplaceConfirm,
      danger: true,
    ),
  );
  if (yes != true || !context.mounted) return;
  final approvedBy = await _ownerGate(context, l10n.hubmReplaceButton);
  if (approvedBy == null || !context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => AddDeviceScreen(
        replaces: deviceNo,
        title: l10n.hubmReplaceButton,
        note: l10n.hubmReplacing(name),
      ),
    ),
  );
  container
    ..invalidate(shopDevicesProvider)
    ..invalidate(hubChangeProvider);
}

// ---- On a counter --------------------------------------------------------------

/// A counter's two ways on when the main device changed: follow the new
/// one (its code), or become it (the old one is gone for good).
class HubChangeClientPanel extends ConsumerStatefulWidget {
  const HubChangeClientPanel({super.key});

  @override
  ConsumerState<HubChangeClientPanel> createState() =>
      _HubChangeClientPanelState();
}

class _HubChangeClientPanelState extends ConsumerState<HubChangeClientPanel> {
  bool _busy = false;

  Future<void> _guard(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// "Connect to the new main device": its code, scanned.
  Future<void> _follow() => _guard(() async {
        final l10n = AppLocalizations.of(context);
        final container = ProviderScope.containerOf(context, listen: false);
        final db = container.read(databaseProvider).db;
        final scan = container.read(joinScannerProvider);
        final text = await scan(context);
        if (text == null || !mounted) return;
        final offer = PairingOffer.parse(text);
        if (offer == null) {
          _say(context, l10n.syncJoinNotACode);
          return;
        }
        final approvedBy = await _ownerGate(context, l10n.hubmFollowButton);
        if (approvedBy == null || !mounted) return;
        final runtime = container.read(clientRuntimeProvider);
        final dial = container.read(hubmFollowDialProvider);
        final Object result;
        try {
          // ALWAYS over the code's own link (the owner says yes on the new
          // main device — whether or not the two know each other): by the
          // running sync, or on its own when none runs. Never by this
          // phone's list alone — the new main device may not know it.
          result = await runWithProgress<Object>(
            context,
            l10n.syncJoinStepAsking,
            () async {
              try {
                if (runtime != null && dial == null) {
                  return await runtime.follow(offer);
                }
                return await ClientRuntime.followByCode(
                  db,
                  offer,
                  keys: container.read(syncKeyStoreProvider),
                  appVersion: await container.read(appVersionProvider)(),
                  platform: container.read(syncPlatformProvider),
                  dial: dial,
                );
              } on FollowException catch (problem) {
                return problem.problem;
              } on SyncRefusedException catch (refused) {
                return refused;
              }
            },
          );
        } on Object catch (error) {
          if (mounted) {
            _say(context, joinFailureText(l10n, joinFailureOf(error)));
          }
          return;
        }
        if (!mounted) return;
        if (result is SyncRefusedException) {
          final why = result.details['follow'];
          _say(
            context,
            why == 'taken'
                ? l10n.hubmFollowTaken
                : why == 'removed'
                    ? l10n.hubmFollowRemoved
                    : joinFailureText(l10n, joinFailureOf(result)),
          );
          return;
        }
        if (result is String) {
          container.read(clientRuntimeProvider)?.syncNow();
          container.invalidate(hubChangeClientProvider);
          _say(context, l10n.hubmFollowDone(result));
          return;
        }
        if (result == FollowProblem.unknownDevice) {
          // A device added after this phone last synced: the way on is out
          // and in again — what that costs, counted.
          final unsent = (await SyncRepository(db).pendingUploads()).shown;
          if (!mounted) return;
          await showDialog<void>(
            context: context,
            builder: (_) => SyncMessageDialog(
              key: const ValueKey('hubm-follow-unknown-dialog'),
              title: l10n.hubmFollowUnknownTitle,
              message: l10n.hubmFollowUnknownText(unsent),
            ),
          );
          return;
        }
        _say(context, switch (result as FollowProblem) {
          FollowProblem.otherShop => l10n.hubmFollowOtherShop,
          FollowProblem.unknownDevice => l10n.hubmFollowUnknownTitle,
          FollowProblem.typed => l10n.hubmFollowTyped,
          FollowProblem.itself => l10n.hubmFollowItself,
        });
      });

  /// "Make this phone the main device": the typed word, then the Owner.
  Future<void> _promote() => _guard(() async {
        final l10n = AppLocalizations.of(context);
        final container = ProviderScope.containerOf(context, listen: false);
        final database = container.read(databaseProvider);
        final restart = container.read(appRestartProvider);
        final locale = container.read(appLocaleProvider).languageCode;
        final info = await HubChange.promoteInfo(database.db);
        if (info == null || !mounted) return;
        final hubName = info.hubName.trim().isEmpty
            ? l10n.syncDeviceNoName
            : info.hubName.trim();
        final yes = await showDialog<bool>(
          context: context,
          builder: (_) => HubmPromoteDialog(
            hubName: hubName,
            copyAt: info.copyAt,
            locale: locale,
          ),
        );
        if (yes != true || !mounted) return;
        final approvedBy = await _ownerGate(context, l10n.hubmPromoteTitle);
        if (approvedBy == null || !mounted) return;
        // The running sync stops first: it was a counter's.
        await container.read(clientRuntimeProvider)?.stop();
        if (!mounted) return;
        final done = await runSave<PromoteResult>(
          context,
          () => HubChange.promote(database.db, approvedBy: approvedBy),
          what: 'promote to main device',
        );
        if (mounted && done != null) _say(context, l10n.hubmPromoted);
        // Whatever came of it, the app starts over as what it is now.
        await restart(database, null);
      });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final value = ref.watch(hubChangeClientProvider).value;
    final info = value?.info;
    if (value == null || (info == null && !value.handOverDue)) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return Column(
      key: const ValueKey('hubm-client-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (value.handOverDue)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              l10n.hubmHandOverWaiting(
                info == null || info.hubName.trim().isEmpty
                    ? l10n.syncDeviceNoName
                    : info.hubName.trim(),
              ),
              key: const ValueKey('hubm-handover-waiting'),
              style: theme.textTheme.bodyMedium,
            ),
          ),
        if (info != null) ...[
          _Choice(
            button: OutlinedButton.icon(
              key: const ValueKey('hubm-follow'),
              onPressed: _busy ? null : _follow,
              icon: const Icon(Icons.qr_code_scanner),
              label: Text(l10n.hubmFollowButton),
            ),
            hint: l10n.hubmFollowHint,
          ),
          const SizedBox(height: 16),
          _Choice(
            button: OutlinedButton.icon(
              key: const ValueKey('hubm-promote'),
              style: _dangerOutline(context),
              onPressed: _busy || value.holdsLess ? null : _promote,
              icon: const Icon(Icons.star_outline),
              label: Text(l10n.hubmPromoteButton),
            ),
            hint: value.holdsLess ? l10n.fieldNoPromote : l10n.hubmPromoteHint,
          ),
        ],
      ],
    );
  }
}

/// "MAKE THIS PHONE THE MAIN DEVICE?" — how old this phone's copy is, and
/// the word to type before the button opens. Pops true.
class HubmPromoteDialog extends StatefulWidget {
  const HubmPromoteDialog({
    super.key,
    required this.hubName,
    required this.copyAt,
    required this.locale,
  });

  final String hubName;

  /// When this phone last had everything from the main device; null =
  /// never.
  final DateTime? copyAt;
  final String locale;

  @override
  State<HubmPromoteDialog> createState() => _HubmPromoteDialogState();
}

class _HubmPromoteDialogState extends State<HubmPromoteDialog> {
  final _typed = TextEditingController();

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final word = l10n.hubmPromoteWord;
    final copyAt = widget.copyAt;
    final ready = _typed.text.trim() == word;
    return AlertDialog(
      key: const ValueKey('hubm-promote-dialog'),
      icon: Icon(Icons.warning_amber_rounded, color: scheme.error),
      title: Text(l10n.hubmPromoteTitle),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            copyAt == null
                ? l10n.hubmCopyUnknown
                : l10n.hubmCopyFrom(archMoment(copyAt, widget.locale)),
            key: const ValueKey('hubm-promote-copy'),
            style: theme.textTheme.titleSmall?.copyWith(color: scheme.error),
          ),
          const SizedBox(height: 12),
          Text(l10n.hubmPromoteText(widget.hubName)),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('hubm-promote-word'),
            controller: _typed,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: l10n.hubmTypeToConfirm(word),
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('hubm-promote-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('hubm-promote-yes'),
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: ready ? () => Navigator.of(context).pop(true) : null,
          child: Text(l10n.hubmPromoteConfirm),
        ),
      ],
    );
  }
}
