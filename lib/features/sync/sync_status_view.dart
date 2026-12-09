import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../data/repositories/sync_repository.dart';
import '../../data/sync/sync_runtime.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart';
import 'connection_check_screen.dart' show SyncUpdateAdvice;
import 'sync_providers.dart';
import 'sync_text.dart';

/// WHERE THE SYNC STANDS, in words: the body of the status card on the
/// Devices screen and of the sheet the chip opens — one widget, so both
/// always say the same.
///
/// A client: the main device's name and address, the state (or the problem
/// with its way out), when it last had everything, what still waits — and
/// what it still holds for the main device ("Waiting to upload: 3" or
/// "Everything is on the main device", with when that was last so).
/// The main device: where it listens (or that it has no Wi-Fi) and how
/// many devices are connected now.
///
/// "5 minutes ago" grows old on an open screen: the widget reads the clock
/// again twice a minute.
class SyncStatusView extends ConsumerStatefulWidget {
  const SyncStatusView({super.key, required this.status});

  final SyncStatus status;

  @override
  ConsumerState<SyncStatusView> createState() => _SyncStatusViewState();
}

class _SyncStatusViewState extends ConsumerState<SyncStatusView> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final status = widget.status;
    final tone = syncTone(status);
    final color = syncToneColor(context, tone);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final isHub = status.role == DeviceRole.hub;

    final String title;
    final String state;
    final lines = <Widget>[];
    if (isHub) {
      title = l10n.syncTileHub;
      state = syncHubStateText(l10n, status);
      lines.add(
        Text(
          l10n.syncHubConnected(status.connected),
          key: const ValueKey('sync-status-connected'),
          style: muted,
        ),
      );
    } else {
      title = status.hubName.isEmpty
          ? l10n.syncMainDevice
          : l10n.syncClientHub(status.hubName);
      state = syncClientStateText(l10n, status);
      // Which of the two devices to update (app 1.4.3); no line while the
      // main device has not said what it runs.
      if (status.problem == SyncProblem.updateNeeded) {
        lines.add(const SyncUpdateAdvice());
      }
      if (syncIsRechecking(status)) {
        lines.add(Text(l10n.syncProblemRechecking, style: muted));
      }
      if (status.hubAddress.isNotEmpty) {
        lines.add(
          Text(
            l10n.syncHubAddress(status.hubAddress),
            key: const ValueKey('sync-status-address'),
            style: muted,
          ),
        );
      }
      lines.add(
        Text(
          syncLastSyncedText(
            l10n,
            status.lastSyncAt,
            now: ref.watch(clockProvider)(),
            locale: ref.watch(appLocaleProvider).languageCode,
          ),
          key: const ValueKey('sync-status-last'),
          style: muted,
        ),
      );
      if (status.waiting > 0) {
        lines.add(
          Text(
            l10n.syncWaitingRows(status.waiting),
            key: const ValueKey('sync-status-waiting'),
            style: muted,
          ),
        );
      }
      // WHAT THIS PHONE STILL HOLDS FOR THE MAIN DEVICE (app 1.4b): the
      // larger of what the running sync last counted and what the database
      // says. "Everything is there" is only said on the database's word —
      // a sync that is not running counts nothing.
      final uploads = ref.watch(syncUploadsProvider).value;
      final unsent = math.max(status.pending, uploads?.unsent.shown ?? 0);
      if (unsent > 0) {
        lines.add(
          Text(
            l10n.syncUpWaitingToUpload(unsent),
            key: const ValueKey('sync-status-uploads'),
            style: muted?.copyWith(
              color: syncToneColor(context, SyncTone.waiting),
              fontWeight: FontWeight.w600,
            ),
          ),
        );
      } else if (uploads != null) {
        lines.add(
          Text(
            l10n.syncUpAllOnHub,
            key: const ValueKey('sync-status-uploads'),
            style: muted,
          ),
        );
      }
      final uploaded = uploads?.lastCompleteAt;
      if (uploaded != null) {
        lines.add(
          Text(
            syncLastUploadText(
              l10n,
              uploaded,
              now: ref.watch(clockProvider)(),
              locale: ref.watch(appLocaleProvider).languageCode,
            ),
            key: const ValueKey('sync-status-uploaded'),
            style: muted,
          ),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 2, end: 12),
              child: _ToneIcon(tone: tone, color: color),
            ),
            Expanded(
              child: Text(
                title,
                key: const ValueKey('sync-status-title'),
                style: theme.textTheme.titleMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          state,
          key: const ValueKey('sync-status-state'),
          style: theme.textTheme.bodyLarge?.copyWith(
            color: tone == SyncTone.good || tone == SyncTone.busy
                ? null
                : color,
          ),
        ),
        for (final line in lines) ...[const SizedBox(height: 4), line],
      ],
    );
  }
}

/// The state as a small picture: a tick, a turning ring, a cloud with a
/// stroke, a warning.
class _ToneIcon extends StatelessWidget {
  const _ToneIcon({required this.tone, required this.color});

  final SyncTone tone;
  final Color color;

  @override
  Widget build(BuildContext context) => switch (tone) {
        SyncTone.busy => SizedBox(
            width: 22,
            height: 22,
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: CircularProgressIndicator(strokeWidth: 2.5, color: color),
            ),
          ),
        SyncTone.good =>
          Icon(Icons.check_circle_outline, size: 22, color: color),
        SyncTone.waiting => Icon(Icons.wifi_off, size: 22, color: color),
        SyncTone.attention => Icon(Icons.error_outline, size: 22, color: color),
      };
}
