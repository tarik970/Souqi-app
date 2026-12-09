import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/providers.dart';
import '../../data/repositories/sync_repository.dart';
import '../../l10n/generated/app_localizations.dart';
import 'sync_providers.dart';
import 'sync_text.dart';

/// The name of the shop this phone holds the data of (a phone that joined
/// holds the main device's): for the word after a join.
final _shopNameProvider = FutureProvider.autoDispose<String>(
  (ref) =>
      ref.watch(settingsRepositoryProvider).getString(SettingsKeys.shopName),
);

/// What the app says on its first screen after this phone joined a shop:
/// whose data it shows now, and where its own went. The page that did the
/// joining is gone by then, and so is the name it was told — it is read
/// from the shop's data, and left out while (or where) there is none.
class SyncJoinedText extends ConsumerWidget {
  const SyncJoinedText({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final shop = (ref.watch(_shopNameProvider).value ?? '').trim();
    return Text(
      shop.isEmpty ? l10n.syncJoinedTextNoName : l10n.syncJoinedText(shop),
      key: const ValueKey('sync-joined-text'),
    );
  }
}

/// The question in front of a step that changes what this phone is in its
/// shop (becoming the main device, removing a device, stopping, leaving).
/// Pops true for "yes"; null when it is dismissed.
///
/// [danger] paints the confirming button in the error colour: the step
/// takes something away.
class SyncConfirmDialog extends StatelessWidget {
  const SyncConfirmDialog({
    super.key,
    required this.title,
    required this.message,
    required this.confirm,
    this.danger = false,
    this.icon,
  });

  final String title;
  final String message;
  final String confirm;
  final bool danger;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      icon: icon == null ? null : Icon(icon),
      title: Text(title),
      scrollable: true,
      content: Text(message),
      actions: [
        TextButton(
          key: const ValueKey('sync-confirm-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('sync-confirm-yes'),
          style: danger
              ? FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                )
              : null,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirm),
        ),
      ],
    );
  }
}

/// THE QUESTION IN FRONT OF A STEP THAT LOSES WORK (app 1.4b): a device is
/// removed from the shop while records of it have not reached the main
/// device — or may not have. [paragraphs] say how much, in plain numbers,
/// the first one the loudest.
///
/// The red button stays dead until the owner ticked "I understand": a
/// "yes" tapped out of habit must not cost a day's sales. Pops true; null
/// when it is dismissed. (Owns its tick for its whole life.)
class SyncUnsentDialog extends StatefulWidget {
  const SyncUnsentDialog({
    super.key,
    required this.title,
    required this.paragraphs,
    required this.confirm,
    this.tick,
  });

  final String title;
  final List<String> paragraphs;
  final String confirm;

  /// The words of the tick; null = "what has not reached the main device
  /// is lost to the shop".
  final String? tick;

  @override
  State<SyncUnsentDialog> createState() => _SyncUnsentDialogState();
}

class _SyncUnsentDialogState extends State<SyncUnsentDialog> {
  bool _understood = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AlertDialog(
      icon: Icon(Icons.warning_amber_rounded, color: scheme.error),
      title: Text(widget.title),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, text) in widget.paragraphs.indexed) ...[
            if (index > 0) const SizedBox(height: 8),
            Text(
              text,
              key: index == 0 ? const ValueKey('sync-unsent-count') : null,
              style: index == 0
                  ? theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    )
                  : null,
            ),
          ],
          const SizedBox(height: 8),
          _UnderstoodTick(
            value: _understood,
            onChanged: (value) => setState(() => _understood = value),
            text: widget.tick,
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('sync-unsent-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('sync-unsent-yes'),
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: _understood ? () => Navigator.of(context).pop(true) : null,
          child: Text(widget.confirm),
        ),
      ],
    );
  }
}

/// "I understand: what has not reached the main device is lost to the
/// shop." — the tick in front of a red button.
class _UnderstoodTick extends StatelessWidget {
  const _UnderstoodTick({
    required this.value,
    required this.onChanged,
    this.text,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  /// Other words than "lost" (app 1.4.3: a removed device hands in).
  final String? text;

  @override
  Widget build(BuildContext context) => CheckboxListTile(
        key: const ValueKey('sync-unsent-tick'),
        value: value,
        onChanged: (ticked) => onChanged(ticked ?? false),
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: EdgeInsets.zero,
        title: Text(
          text ?? AppLocalizations.of(context).syncUpLostTick,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      );
}

/// How the owner answered [SyncLeaveBlockedDialog].
enum SyncLeaveChoice {
  /// Everything arrived while the dialog was open: an ordinary leave.
  leave,

  /// Leave although records have not reached the main device — the caller
  /// still asks for the Owner's confirmation before it does.
  leaveAnyway,
}

/// A CLIENT WANTS TO LEAVE ITS SHOP WHILE IT HOLDS WORK THE MAIN DEVICE HAS
/// NOT GOT (app 1.4b). Leaving now would keep those records out of the
/// shop's books for good, so the dialog says how many there are, offers
/// "Sync now", and counts again whenever the sync says something moved —
/// when nothing is left it turns into the ordinary question.
///
/// "Leave anyway" is there for a phone whose main device is gone: behind a
/// tick here and the Owner's confirmation in the caller.
///
/// Pops a [SyncLeaveChoice]; null when it is dismissed.
class SyncLeaveBlockedDialog extends ConsumerStatefulWidget {
  const SyncLeaveBlockedDialog({super.key, required this.unsent});

  /// What was unsent when the dialog opened.
  final PendingUploads unsent;

  @override
  ConsumerState<SyncLeaveBlockedDialog> createState() =>
      _SyncLeaveBlockedDialogState();
}

class _SyncLeaveBlockedDialogState
    extends ConsumerState<SyncLeaveBlockedDialog> {
  late PendingUploads _unsent = widget.unsent;
  bool _understood = false;

  /// Counts again, in the database: the truth, not what a screen was told.
  Future<void> _recount() async {
    final db = ref.read(databaseProvider).db;
    final unsent = await SyncRepository(db).pendingUploads();
    if (!mounted) return;
    setState(() => _unsent = unsent);
  }

  void _syncNow() {
    // Asked at the tap: the running sync is only there a moment after the
    // app started.
    ref.refresh(clientRuntimeProvider)?.syncNow();
    unawaited(_recount());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    ref.listen(syncStatusProvider, (_, _) => unawaited(_recount()));
    final status = ref.watch(syncStatusProvider).value;
    final done = _unsent.isEmpty;
    final danger = FilledButton.styleFrom(
      backgroundColor: scheme.error,
      foregroundColor: scheme.onError,
    );
    return AlertDialog(
      icon: Icon(
        done ? Icons.cloud_done_outlined : Icons.cloud_upload_outlined,
        color: done ? scheme.primary : scheme.error,
      ),
      title: Text(
        done ? l10n.syncLeaveConfirmTitle : l10n.syncUpLeaveBlockedTitle,
      ),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: done
            ? [
                Text(
                  l10n.syncUpLeaveAllSent,
                  key: const ValueKey('sync-leave-all-sent'),
                  style: theme.textTheme.bodyLarge,
                ),
                const SizedBox(height: 8),
                Text(l10n.syncLeaveConfirmText),
              ]
            : [
                Text(
                  l10n.syncUpLeaveUnsent(_unsent.shown),
                  key: const ValueKey('sync-leave-unsent'),
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                // A phone that was removed (app 1.4.3): connecting hands in
                // everything it has not sent.
                Text(
                  DeviceGate.isRemoved
                      ? l10n.handinLeaveHow
                      : l10n.syncUpLeaveHow,
                ),
                const SizedBox(height: 8),
                Text(
                  status == null || status.role != DeviceRole.client
                      ? l10n.syncNotRunning
                      : syncClientStateText(l10n, status),
                  key: const ValueKey('sync-leave-state'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  key: const ValueKey('sync-leave-sync-now'),
                  onPressed: _syncNow,
                  icon: const Icon(Icons.sync),
                  label: Text(l10n.syncNow),
                ),
                const SizedBox(height: 4),
                _UnderstoodTick(
                  value: _understood,
                  onChanged: (value) => setState(() => _understood = value),
                ),
              ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('sync-leave-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        if (done)
          FilledButton(
            key: const ValueKey('sync-leave-yes'),
            style: danger,
            onPressed: () => Navigator.of(context).pop(SyncLeaveChoice.leave),
            child: Text(l10n.syncLeaveConfirm),
          )
        else
          FilledButton(
            key: const ValueKey('sync-leave-anyway'),
            style: danger,
            onPressed: _understood
                ? () => Navigator.of(context).pop(SyncLeaveChoice.leaveAnyway)
                : null,
            child: Text(l10n.syncUpLeaveAnyway),
          ),
      ],
    );
  }
}

/// Something the owner has to know before they can go on (the licence is
/// for one device, other devices are still in the shop): one button.
class SyncMessageDialog extends StatelessWidget {
  const SyncMessageDialog({
    super.key,
    required this.title,
    required this.message,
    this.icon = Icons.info_outline,
  });

  final String title;
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      icon: Icon(icon),
      title: Text(title),
      scrollable: true,
      content: Text(message),
      actions: [
        FilledButton(
          key: const ValueKey('sync-message-ok'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.done),
        ),
      ],
    );
  }
}
