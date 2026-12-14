import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/format/region_format.dart';
import '../../core/providers.dart';
import '../../data/sync/hand_in.dart';
import '../../l10n/generated/app_localizations.dart';
import 'leave_shop.dart';
import 'sync_providers.dart';

/// A DEVICE THAT WAS REMOVED FROM ITS SHOP, ON THE SCREENS (app 1.4.3; the
/// engine is `lib/data/sync/hand_in.dart`).
///
/// - On the removed device: [removedStatusProvider] (what its own database
///   says: handing in, handed in, or records that are only here) and
///   [RemovedDeviceBanner] — home, the sale screen, Devices & sync. On the
///   home screen the notice carries "Leave the shop" itself (app 1.4.5).
/// - On the main device: [handInStatesProvider] and [HandInDeviceLine] — the
///   line under a removed device in the list of devices.

/// THIS DEVICE: whether it was removed, and where its hand-in stands. Read
/// from its own database whenever the sync says something moved.
///
/// It also keeps [DeviceGate.removed] true to what the database says, so
/// that a refusal reads "this phone was removed", not "changed on the main
/// device only".
final removedStatusProvider = FutureProvider<RemovedStatus>((ref) async {
  if (!DeviceGate.isClient) return RemovedStatus.none;
  ref
    ..watch(
      syncStatusProvider.select((s) {
        final status = s.value;
        return (
          status?.problem,
          status?.phase,
          status?.pending,
          status?.lastSyncAt,
        );
      }),
    )
    ..watch(deviceIdentityProvider);
  final status = await RemovedDevice.status(ref.watch(databaseProvider).db);
  DeviceGate.removed = status.isRemoved;
  DeviceGate.formerMain = status.wasMain;
  return status;
});

/// Where the hand-in stands, in a sentence ('' for a device that was not
/// removed).
String removedStateText(AppLocalizations l10n, RemovedStatus status) {
  final by = status.replacedBy;
  if (by != null) {
    // THIS PHONE WAS THE MAIN DEVICE and was replaced (app 1.4.4).
    return switch (status.phase) {
      RemovedPhase.no => '',
      RemovedPhase.handingIn => status.unsent > 0
          ? l10n.hubrBannerWaiting(status.unsent, by)
          : l10n.hubrBannerFinish(by),
      RemovedPhase.handedIn => status.handedIn > 0
          ? l10n.hubrBannerDone(status.handedIn, by)
          : l10n.hubrBannerDoneNone(by),
      RemovedPhase.stranded => l10n.hubrBannerStranded(status.unsent, by),
    };
  }
  return switch (status.phase) {
      RemovedPhase.no => '',
      RemovedPhase.handingIn => status.unsent > 0
          ? l10n.handinBannerWaiting(status.unsent)
          : l10n.handinBannerFinish,
      RemovedPhase.handedIn => status.handedIn > 0
          ? l10n.handinBannerDone(status.handedIn)
          : l10n.handinBannerDoneNone,
      RemovedPhase.stranded => l10n.handinBannerStranded(status.unsent),
    };
}

/// The banner's title and what this phone may still do.
String removedTitle(AppLocalizations l10n, RemovedStatus status) =>
    status.wasMain ? l10n.hubrBannerTitle : l10n.handinBannerTitle;

String removedRefusal(AppLocalizations l10n, RemovedStatus status) =>
    status.wasMain ? l10n.hubrRefusal : l10n.handinRemovedRefusal;

/// "THIS PHONE WAS REMOVED FROM THE SHOP": what happened, how many records
/// were handed in or still wait, and what to do now. No height at all on a
/// device that was not removed.
///
/// "LEAVE THE SHOP" IS ON THE NOTICE ITSELF (app 1.4.5, [showLeave]): the
/// way on for a removed phone is out of the shop, and until now that button
/// was only in Settings → Devices & sync, behind the owner's PIN — which
/// whoever holds a removed phone may not know. The main device has already
/// removed it, so NO PIN stands in front of the button here. What it starts
/// is the one flow of Devices & sync (`leaveShopFlow`), as strict as there:
/// the question first; records that are only here bring the warning with
/// their number, and leaving all the same is still the Owner's decision
/// (the PIN).
///
/// A phone that WAS THE MAIN DEVICE and was replaced gets the button once
/// it has handed in everything — not while its hand-in is under way.
class RemovedDeviceBanner extends ConsumerWidget {
  const RemovedDeviceBanner({
    super.key,
    this.padding = const EdgeInsets.fromLTRB(12, 8, 12, 0),
    this.flat = false,
    this.collapsed = false,
    this.showLeave = true,
  });

  /// Around the card (not used when [flat]).
  final EdgeInsetsGeometry padding;

  /// "Leave the shop" on the card. False on Devices & sync, where the
  /// page's own button stands right under the notice. Never on the sale
  /// screen's strip ([flat]).
  final bool showLeave;

  /// Whether the notice offers the way out for [status].
  static bool offersLeave(RemovedStatus status) =>
      status.isRemoved &&
      (!status.wasMain || status.phase == RemovedPhase.handedIn);

  /// The sale screen's form: a strip across the screen, two lines at most;
  /// a tap says the whole of it.
  final bool flat;

  /// The keyboard is up (the sale screen says so): no height.
  final bool collapsed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!DeviceGate.isClient) return const SizedBox.shrink();
    final status = ref.watch(removedStatusProvider).value;
    if (status == null || !status.isRemoved || collapsed) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // Handed in: said calmly. Anything still only here: it stands out.
    final calm = status.phase == RemovedPhase.handedIn;
    final background = calm ? scheme.secondaryContainer : scheme.errorContainer;
    final foreground =
        calm ? scheme.onSecondaryContainer : scheme.onErrorContainer;
    final state = removedStateText(l10n, status);
    final icon = Icon(
      calm ? Icons.cloud_done_outlined : Icons.phonelink_erase_outlined,
      size: 20,
      color: foreground,
    );
    if (flat) {
      return Material(
        key: const ValueKey('removed-device-banner'),
        color: background,
        child: InkWell(
          onTap: () {
            ScaffoldMessenger.maybeOf(context)
              ?..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text('$state ${removedRefusal(l10n, status)}'),
                ),
              );
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                icon,
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${removedTitle(l10n, status)}. $state',
                    key: const ValueKey('removed-device-state'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: padding,
      child: Container(
        key: const ValueKey('removed-device-banner'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(padding: const EdgeInsets.only(top: 2), child: icon),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    removedTitle(l10n, status),
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: foreground,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    state,
                    key: const ValueKey('removed-device-state'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    removedRefusal(l10n, status),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: foreground,
                    ),
                  ),
                  if (showLeave && offersLeave(status)) ...[
                    const SizedBox(height: 8),
                    _BannerLeave(
                      background: background,
                      foreground: foreground,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Leave the shop" on the notice: the button, in the notice's own colours
/// turned around so that it stands out on it, still while the flow runs.
class _BannerLeave extends StatefulWidget {
  const _BannerLeave({required this.background, required this.foreground});

  /// The notice's colours.
  final Color background;
  final Color foreground;

  @override
  State<_BannerLeave> createState() => _BannerLeaveState();
}

class _BannerLeaveState extends State<_BannerLeave> {
  bool _busy = false;

  Future<void> _leave() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await leaveShopFlow(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: FilledButton.icon(
        key: const ValueKey('removed-device-leave'),
        style: FilledButton.styleFrom(
          backgroundColor: widget.foreground,
          foregroundColor: widget.background,
        ),
        onPressed: _busy ? null : _leave,
        icon: const Icon(Icons.logout),
        label: Text(l10n.syncLeaveShop),
      ),
    );
  }
}

/// MAIN DEVICE: where the hand-in of each removed device stands
/// (`HandInDesk.states`), read again whenever the list of devices may have
/// changed.
final handInStatesProvider = FutureProvider<Map<int, HandInState>>((ref) {
  if (!DeviceGate.isHub) return const <int, HandInState>{};
  ref.watch(syncStatusProvider.select((s) => s.value?.revision ?? 0));
  return HandInDesk.states(ref.watch(databaseProvider).db);
});

/// MAIN DEVICE: what became of a removed device's unsent work, as a
/// sentence: it handed in everything (when), it is handing in (how many
/// documents came so far), or it comes in when it connects again — also for
/// a device the main device keeps nothing for ([state] null: removed by an
/// earlier version and never heard from since; it hands in all the same).
String handInDeviceText(
  AppLocalizations l10n,
  HandInState? state, {
  required String locale,
}) {
  if (state == null) return l10n.handinDeviceWaiting;
  if (state.replacedBy != null) {
    // A REPLACED OLD MAIN DEVICE (app 1.4.4).
    final at = state.retiredAt;
    if (state.retired) {
      return at == null
          ? l10n.hubrDeviceWaiting
          : l10n.hubrDeviceDone(
              shortDateFormat(locale).add_jm().format(at.toLocal()),
            );
    }
    return state.documents > 0
        ? l10n.hubrDeviceComing(state.documents)
        : l10n.hubrDeviceWaiting;
  }
  if (state.retired) {
    final at = state.retiredAt;
    return at == null
        ? l10n.handinDeviceWaiting
        : l10n.handinDeviceDone(
            shortDateFormat(locale).add_jm().format(at.toLocal()),
          );
  }
  return state.documents > 0
      ? l10n.handinDeviceComing(state.documents)
      : l10n.handinDeviceWaiting;
}

/// The line under a removed device in the main device's list. No height
/// when there is nothing to say.
class HandInDeviceLine extends ConsumerWidget {
  const HandInDeviceLine({super.key, required this.deviceNo});

  final int deviceNo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final states = ref.watch(handInStatesProvider).value;
    if (states == null) return const SizedBox.shrink();
    final text = handInDeviceText(
      AppLocalizations.of(context),
      states[deviceNo],
      locale: ref.watch(appLocaleProvider).languageCode,
    );
    final theme = Theme.of(context);
    return Text(
      text,
      key: ValueKey('sync-device-handin-$deviceNo'),
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}
