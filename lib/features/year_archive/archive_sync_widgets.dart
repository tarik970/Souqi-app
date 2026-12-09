import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/format/region_format.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../data/sync/device_repository.dart';
import '../../data/sync/hub_restore.dart';
import '../../domain/models/voucher.dart' show AuditEntry;
import '../../l10n/generated/app_localizations.dart';

// ARCHIVE AND RESTORE IN A SHOP OF SEVERAL DEVICES (app 1.4.3): what the
// owner reads about them — the question before an archive, the warning
// before a restore on the main device, the card wait after it, the late
// sale on the review list.

/// A moment as the shop reads it: "31.12.2025 14:35" in the shop's digits.
String archMoment(DateTime at, String locale) =>
    localizeDigits(paperDateTime(at.toLocal(), language: locale), locale);

/// BEFORE A YEAR IS ARCHIVED ON THE MAIN DEVICE: the devices that have not
/// synced since the end of that year (or still have something to send) —
/// "«Counter 3» last synced 28.12.2025 14:00". Pops true for "Archive
/// anyway", false / null otherwise.
class ArchiveDevicesBehindDialog extends ConsumerWidget {
  const ArchiveDevicesBehindDialog({
    super.key,
    required this.year,
    required this.devices,
  });

  final String year;
  final List<ShopDevice> devices;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);
    final shown = localizeDigits(year, locale);
    return AlertDialog(
      key: const ValueKey('archive-behind-dialog'),
      icon: Icon(Icons.phonelink_erase_outlined,
          color: theme.colorScheme.error),
      title: Text(l10n.archBehindTitle(shown)),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final device in devices)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                behindLine(l10n, device, locale),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          const SizedBox(height: 6),
          Text(l10n.archBehindHint(shown)),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('archive-behind-cancel'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('archive-behind-go'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.archBehindGo),
        ),
      ],
    );
  }

  /// One device's line.
  static String behindLine(
    AppLocalizations l10n,
    ShopDevice device,
    String locale,
  ) {
    final seen = device.lastSeenAt;
    if (seen == null) return l10n.archBehindNever(device.name);
    if ((device.pendingUploads ?? 0) > 0 || device.waitingRows > 0) {
      return '${l10n.archBehindLine(device.name, archMoment(seen, locale))} '
          '${l10n.archBehindUnsent(device.name)}';
    }
    return l10n.archBehindLine(device.name, archMoment(seen, locale));
  }
}

/// BEFORE A BACKUP IS RESTORED ON THE MAIN DEVICE: when each other device
/// last synced, when the backup was made, and what that means. Pops true
/// for "Restore anyway".
class HubRestoreWarningDialog extends ConsumerWidget {
  const HubRestoreWarningDialog({
    super.key,
    required this.backupAt,
    required this.witnesses,
  });

  final DateTime backupAt;
  final List<({String name, DateTime? at})> witnesses;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);
    return AlertDialog(
      key: const ValueKey('hub-restore-warning'),
      icon: Icon(Icons.warning_amber, color: theme.colorScheme.error),
      title: Text(l10n.archRestoreTitle),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final witness in witnesses)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                witness.at == null
                    ? l10n.archBehindNever(witness.name)
                    : l10n.archRestoreWitness(
                        witness.name,
                        archMoment(witness.at!, locale),
                      ),
              ),
            ),
          Text(
            l10n.archRestoreBackupAt(archMoment(backupAt, locale)),
            style: theme.textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          Text(
            l10n.archRestoreExplain,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.error),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('hub-restore-cancel'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('hub-restore-go'),
          style: FilledButton.styleFrom(
            backgroundColor: theme.colorScheme.error,
            foregroundColor: theme.colorScheme.onError,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.archRestoreGo),
        ),
      ],
    );
  }
}

// ---- The card wait after a restore -------------------------------------------

/// MAIN DEVICE: the devices card codes wait for after a restore (names);
/// empty almost always. Read again after a sync or a removal.
final cardsAwaitedProvider = FutureProvider.autoDispose<List<String>>((ref) {
  if (!DeviceGate.isHub) return const <String>[];
  return HubRestore.cardsAwaited(ref.watch(databaseProvider).db);
});

/// The sentence of the card wait.
String cardsWaitText(AppLocalizations l10n, List<String> devices) =>
    l10n.archCardsWait(devices.map((name) => '«$name»').join(l10n.localeName == 'ar' ? '، ' : ', '));

/// The card wait as a card on a page (sale screen, Card stock); nothing
/// while cards are not waiting.
class CardsWaitBanner extends ConsumerWidget {
  const CardsWaitBanner({super.key, this.margin = const EdgeInsets.all(12)});

  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final devices = ref.watch(cardsAwaitedProvider).value ?? const <String>[];
    if (devices.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    return Card(
      key: const ValueKey('cards-wait-banner'),
      margin: margin,
      color: theme.colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.hourglass_top,
                size: 20, color: theme.colorScheme.onErrorContainer),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                cardsWaitText(l10n, devices),
                style: TextStyle(color: theme.colorScheme.onErrorContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---- The late sale on the review list and in the audit log ------------------

/// What a `SYNC_LATE_SALE` line says: title and body. [number]: the
/// invoice number as the shop reads it (with its prefix); [amount]: the
/// amount in the base currency, formatted.
({String title, String body}) lateSaleText(
  AppLocalizations l10n,
  AuditEntry line, {
  required String locale,
  required String number,
  required String amount,
}) {
  final details = line.details;
  final year = localizeDigits('${details['year'] ?? ''}', locale);
  final device = (details['device_name'] as String?)?.trim();
  final who = device == null || device.isEmpty ? '?' : device;
  return (
    title: l10n.archLateSaleTitle(year),
    body: details['kept'] == 0
        ? l10n.archLateChangeText(who, number, year)
        : l10n.archLateSaleText(number, amount, who, year),
  );
}

/// The facts of a `HUB_RESTORE` / `SYNC_LATE_SALE` audit line.
List<String> archAuditFacts(
  AppLocalizations l10n,
  AuditEntry line, {
  required String locale,
}) {
  final details = line.details;
  return [
    if (details['backup_at'] is int && details['epoch'] is int)
      l10n.archAuditBackupOf(archMoment(
        DateTime.fromMillisecondsSinceEpoch(details['backup_at']! as int,
            isUtc: true),
        locale,
      )),
    if (details['epoch'] is int && details['devices'] is int)
      l10n.archAuditAwaited(localizeDigits('${details['devices']}', locale)),
    if (details['year'] is String && details['runs'] is List)
      l10n.archAuditLateYear(localizeDigits(details['year']! as String, locale)),
    if (details['runs'] is List && details['kept'] == 0)
      l10n.archAuditNotApplied,
  ];
}
