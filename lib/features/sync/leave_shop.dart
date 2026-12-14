import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/repositories/sync_repository.dart';
import '../../data/sync/device_repository.dart';
import '../../l10n/generated/app_localizations.dart';
import '../security/pin_dialogs.dart';
import 'left_shop_notice.dart';
import 'sync_dialogs.dart';
import 'sync_providers.dart';

/// LEAVING THE SHOP (app 1.4b) — THE ONE FLOW, for both doors to it: the
/// button on Settings → Devices & sync, and (app 1.4.5) the button on the
/// notice of a phone the main device removed (`RemovedDeviceBanner`). The
/// doors differ in who gets to them — Devices & sync is behind the Owner's
/// gate, the notice is in front of whoever holds the phone — and in nothing
/// else: what is asked here is asked at both.
///
/// What this phone made and the main device has not got would never reach
/// the shop once it has left — so:
///
/// - nothing unsent: the ordinary question;
/// - something unsent: [SyncLeaveBlockedDialog] — the number, "Sync now",
///   counted again as the sync moves. Leaving all the same is the Owner's
///   decision alone: a tick there, then the gate of every Owner-only action
///   (the PIN; in a shop with users the Owner, or an Owner's PIN), and the
///   audit log gets the number.
///
/// The database counts once more inside the leave itself: a sale made
/// between the question and the answer brings the dialog back.
///
/// THE CARDS THIS DEVICE HAS NOT SOLD GO BACK FIRST (app 1.4.2), when the
/// main device can be told — asked once the owner has said "leave"; a phone
/// that did not leave after all may be handed cards again.
///
/// Once it has left, the app starts over on the same data, as a phone on
/// its own; what it still holds of the shop's users and PIN is said there
/// (`left_shop_notice.dart`).
///
/// [onBusy]: true while the leave itself is under way (the caller's
/// buttons stand still), false when it is over.
///
/// Returns whether this phone has left the shop.
Future<bool> leaveShopFlow(
  BuildContext context, {
  void Function(bool busy)? onBusy,
}) async {
  // Read before the first dialog: nothing is asked of the scope after an
  // await — it is another one once the app has started over.
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context);
  final database = container.read(databaseProvider);
  final restart = container.read(appRestartProvider);
  final client = container.read(clientRuntimeProvider);
  var returned = false;
  var left = false;

  Future<void> giveBack() async {
    if (returned) return;
    returned = true;
    await client?.returnCodes();
  }

  Future<bool> leave() async {
    var unsent = await runSave<PendingUploads>(
      context,
      () => SyncRepository(database.db).pendingUploads(),
      what: 'leave shop',
    );
    while (unsent != null) {
      if (!context.mounted) return false;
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
        if (yes != true || !context.mounted) return false;
        force = false;
      } else {
        final choice = await showDialog<SyncLeaveChoice>(
          context: context,
          builder: (_) => SyncLeaveBlockedDialog(
            key: const ValueKey('sync-leave-blocked-dialog'),
            unsent: blocked,
          ),
        );
        if (choice == null || !context.mounted) return false;
        force = choice == SyncLeaveChoice.leaveAnyway;
        if (force &&
            !await requirePinIfSet(
              context,
              reason: l10n.syncUpLeavePinReason,
            )) {
          return false;
        }
        if (!context.mounted) return false;
      }
      onBusy?.call(true);
      try {
        await giveBack();
        if (!context.mounted) return false;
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
          // (Only where nothing started over — a screen on its own: the
          // app's own start-over builds everything anew.)
          if (context.mounted) {
            container
              ..invalidate(deviceIdentityProvider)
              ..invalidate(leftShopNoticeProvider);
          }
          return true;
        }
      } finally {
        onBusy?.call(false);
      }
    }
    return false;
  }

  try {
    left = await leave();
  } finally {
    // It did not leave after all: it may be handed cards again.
    if (returned && !left) unawaited(client?.keepCodes());
  }
  return left;
}
