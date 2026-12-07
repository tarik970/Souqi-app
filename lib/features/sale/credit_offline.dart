import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/providers.dart';
import '../../domain/models/debt.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/report/debt_report_settings_screen.dart'
    show formatReportWhen;

/// SELLING ON CREDIT ON A DEVICE THAT IS OUT OF TOUCH (app 1.4.1;
/// docs/sync-design.md §9.2, "Decisions" Q8) — for the payment sheet.
///
/// A client knows a customer's balance as of its last sync. While it is not
/// connected to the main device:
///
/// - it says so, in one line under the customer ([CreditOfflineLine]):
///   "Balance as of today 14:02 — this device is offline". It never stands
///   in the way and adds no tap;
/// - with the shop's rule "require manager approval" and a last sync older
///   than an hour, a sale that goes onto the account of a customer who has
///   a limit needs the approval a sale over the limit needs
///   ([CreditOffline.approvalNeeded]; the sheet asks, `DebtRepository`
///   refuses the sale that comes without it).
///
/// Read from this device's own database when the sheet opens — no network,
/// and nothing at all on the main device or a device on its own. The cash
/// sale never opens the sheet and never reads it.
final creditOfflineProvider = FutureProvider.autoDispose<CreditOffline>((
  ref,
) async {
  if (!DeviceGate.isClient) return CreditOffline.none;
  return ref.watch(debtRepositoryProvider).creditOffline();
});

/// "Balance as of today 14:02 — this device is offline".
String creditOfflineText(
  AppLocalizations l10n,
  CreditOffline offline, {
  required DateTime now,
  required String locale,
}) {
  final at = offline.lastSyncAt;
  return at == null
      ? l10n.creditOfflineBalanceUnknown
      : l10n.creditOfflineBalanceAsOf(
          formatReportWhen(l10n, at, now: now, locale: locale),
        );
}

/// The one line. No height at all while the device is in touch.
class CreditOfflineLine extends ConsumerWidget {
  const CreditOfflineLine({super.key, required this.offline});

  final CreditOffline offline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!offline.offline) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(Icons.cloud_off_outlined, size: 16, color: color),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              creditOfflineText(
                l10n,
                offline,
                now: DateTime.now(),
                locale: ref.watch(appLocaleProvider).languageCode,
              ),
              key: const ValueKey('pay-offline-balance'),
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
