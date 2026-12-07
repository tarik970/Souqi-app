import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories/sync_repository.dart';
import '../../data/sync/sync_runtime.dart';
import '../../l10n/generated/app_localizations.dart';
import 'devices_screen.dart';
import 'sync_providers.dart';
import 'sync_status_view.dart';
import 'sync_text.dart';

/// THE SYNC, ALWAYS IN SIGHT on a phone of a shop with several devices: a
/// small chip on every screen — "Synced", "Syncing…", "Offline", "Needs
/// attention" on a phone that follows the main device; "Main device · 2
/// connected" on the main device. A tap opens what it means
/// ([SyncStatusSheet]).
///
/// ON A PHONE ON ITS OWN IT IS NOTHING AT ALL: [child] as it is. It asks
/// one question — where the sync stands — and for a phone that never
/// paired the answer is "off" without anything having been started.
///
/// WHERE IT SITS. There is no corner of a 360-wide screen that is free on
/// every page (titles, actions, totals, keypads), so the chip does not lie
/// over anything: like the demo banner it takes a slim band of its own
/// above the app (under the status bar, in the app bar's colour), in
/// `MaterialApp.builder` — above the Navigator, so pages, dialogs and
/// sheets all sit under it, and never on a paper: papers are drawn from
/// their own widgets, not from the screen. The screens below are told
/// their true room (`MediaQuery`), so the ones that pick a tighter layout
/// on a short phone still pick right.
class SyncStatusChip extends ConsumerStatefulWidget {
  const SyncStatusChip({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  /// The app's Navigator: the sheet opens on it.
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  ConsumerState<SyncStatusChip> createState() => _SyncStatusChipState();
}

class _SyncStatusChipState extends ConsumerState<SyncStatusChip> {
  /// The app keeps its state (the Navigator and every page) when the band
  /// appears over it — the first word of the sync comes a moment after the
  /// first frame.
  final _app = GlobalKey();
  bool _sheetOpen = false;

  Future<void> _openSheet() async {
    final navigator = widget.navigatorKey.currentState;
    final context = navigator?.overlay?.context;
    if (context == null || _sheetOpen) return;
    _sheetOpen = true;
    try {
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => const SyncStatusSheet(),
      );
    } finally {
      _sheetOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(syncStatusProvider).value;
    final app = KeyedSubtree(key: _app, child: widget.child);
    if (status == null || status.role == DeviceRole.standalone) return app;

    final scheme = Theme.of(context).colorScheme;
    final media = MediaQuery.of(context);
    return Column(
      children: [
        // The band is the top of the screen now: the status bar's icons are
        // light on it, as on the app bar.
        AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: Material(
            color: scheme.primary,
            child: SafeArea(
              bottom: false,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  child: _Chip(status: status, onTap: _openSheet),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => MediaQuery(
              // The band used the status bar's room: the screens start
              // under it, in the room that is really left.
              data: media.copyWith(
                size: constraints.biggest,
                padding: media.padding.copyWith(top: 0),
                viewPadding: media.viewPadding.copyWith(top: 0),
              ),
              child: app,
            ),
          ),
        ),
      ],
    );
  }
}

/// The chip itself: a dot (or a turning ring) and two or three words.
class _Chip extends StatelessWidget {
  const _Chip({required this.status, required this.onTap});

  final SyncStatus status;
  final VoidCallback onTap;

  /// Colours that read on the app bar's green.
  static const _good = Color(0xFF9BE7B4);
  static const _waiting = Color(0xFFFFC857);
  static const _onBand = Colors.white;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final tone = syncChipTone(status);
    final attention = tone == SyncTone.attention;
    final radius = BorderRadius.circular(12);
    // A chip stays a chip: its words grow with the phone's text size only
    // so far.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Material(
        color: attention ? scheme.error : const Color(0x29FFFFFF),
        borderRadius: radius,
        child: InkWell(
          key: const ValueKey('sync-chip'),
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 10,
                  height: 10,
                  child: switch (tone) {
                    SyncTone.busy => const CircularProgressIndicator(
                        key: ValueKey('sync-chip-turning'),
                        strokeWidth: 2,
                        color: _onBand,
                      ),
                    _ => DecoratedBox(
                        key: ValueKey('sync-chip-dot-${tone.name}'),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: switch (tone) {
                            SyncTone.good => _good,
                            SyncTone.waiting => _waiting,
                            _ => attention ? scheme.onError : _onBand,
                          },
                        ),
                      ),
                  },
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    syncChipLabel(l10n, status),
                    key: const ValueKey('sync-chip-label'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: attention ? scheme.onError : _onBand,
                      fontSize: 12,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What the chip means: the status card's words, "Sync now" on a phone
/// that follows the main device, and the way to "Devices & sync".
class SyncStatusSheet extends ConsumerWidget {
  const SyncStatusSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final status = ref.watch(syncStatusProvider).value;
    if (status == null || status.role == DeviceRole.standalone) {
      return const SizedBox.shrink();
    }
    return SingleChildScrollView(
      key: const ValueKey('sync-sheet'),
      // A modal sheet takes no bottom safe area of its own.
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SyncStatusView(status: status),
          const SizedBox(height: 16),
          if (status.role == DeviceRole.client)
            FilledButton.icon(
              key: const ValueKey('sync-sheet-now'),
              onPressed: () {
                // Asked at the tap: the running sync is only there a moment
                // after the app started.
                final runtime = ref.refresh(clientRuntimeProvider);
                runtime?.syncNow();
              },
              icon: const Icon(Icons.sync),
              label: Text(l10n.syncNow),
            ),
          TextButton.icon(
            key: const ValueKey('sync-sheet-devices'),
            onPressed: () {
              // The page opens on the Navigator the sheet leaves.
              final navigator = Navigator.of(context);
              navigator.pop();
              openDevicesScreen(navigator.context);
            },
            icon: const Icon(Icons.devices_outlined),
            label: Text(l10n.syncDevicesTitle),
          ),
        ],
      ),
    );
  }
}
