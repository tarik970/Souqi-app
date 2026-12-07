import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/providers.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart';
import '../debts/report/debt_report_settings_screen.dart';
import '../debts/report/report_providers.dart';
import '../invoice/invoice_providers.dart';
import '../security/audit_providers.dart';
import '../security/pin_dialogs.dart';
import 'daily_summary_providers.dart';
import 'daily_summary_screen.dart';
import 'daily_summary_settings.dart';

/// Settings → "Daily summary": the notification's on/off, the time of the
/// daily job (ONE time for the summary, the debt report and the automatic
/// backup) and "Open today's summary".
///
/// Nothing at all — header included — for a license without the daily
/// summary, and in demo mode (the daily jobs do not run on made-up data).
///
/// Turning it on asks for the PIN when one is set (the notification tells
/// the shop's sales, profit and cash) and both ways are written to the
/// audit log, like the daily debt report.
class DailySummarySettingsSection extends ConsumerStatefulWidget {
  const DailySummarySettingsSection({super.key});

  @override
  ConsumerState<DailySummarySettingsSection> createState() =>
      _DailySummarySettingsSectionState();
}

class _DailySummarySettingsSectionState
    extends ConsumerState<DailySummarySettingsSection> {
  bool _busy = false;

  ProviderContainer get _container =>
      ProviderScope.containerOf(context, listen: false);

  Future<void> _log(ProviderContainer container, AuditAction action) async {
    await container
        .read(auditRepositoryProvider)
        .log(action, entityType: 'daily_summary');
    container.invalidate(auditLogProvider);
  }

  Future<void> _setEnabled(DailySummarySettings s, bool on) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final container = _container;
    final notifier = container.read(dailySummarySettingsProvider.notifier);
    setState(() => _busy = true);
    try {
      if (!on) {
        await notifier.save(s.copyWith(enabled: false));
        // The debt report or the backup may still need the run.
        await replanDailyJob(container);
        await _log(container, AuditAction.dailySummaryOff);
        return;
      }
      if (!await requirePinIfSet(context, reason: l10n.dailySummaryPinReason, permission: Permission.settings)) {
        return;
      }
      // Asked here, while the owner is looking: the background job cannot.
      try {
        await container
            .read(nativeBridgeProvider)
            .requestNotificationPermission();
      } on Object {
        // Shown below when still off.
      }
      await notifier.save(
        s.copyWith(enabled: true, enabledAt: container.read(clockProvider)()),
      );
      await replanDailyJob(container);
      await _log(container, AuditAction.dailySummaryOn);
      container.invalidate(reportNotificationsAllowedProvider);
      final exempt = await container.read(batteryExemptProvider.future);
      if (exempt || !mounted) return;
      final wants = await showDialog<bool>(
        context: context,
        builder: (_) => const BatteryExemptionDialog(),
      );
      if (wants != true) return;
      try {
        await container.read(nativeBridgeProvider).requestBatteryExemption();
      } on Object {
        // The daily debt report's page offers it again.
      }
      container.invalidate(batteryExemptProvider);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickTime(int minuteOfDay) async {
    final picked = await showTimePicker(
      context: context,
      initialTime:
          TimeOfDay(hour: minuteOfDay ~/ 60, minute: minuteOfDay % 60),
    );
    if (picked == null || !mounted) return;
    final container = _container;
    final report = await container.read(debtReportSettingsProvider.future);
    await container.read(debtReportSettingsProvider.notifier).save(
          report.copyWith(minuteOfDay: picked.hour * 60 + picked.minute),
        );
    // One run makes everything: plan it for the new time.
    await replanDailyJob(container);
  }

  Future<void> _allowNotifications() async {
    final container = _container;
    try {
      await container.read(nativeBridgeProvider).requestNotificationPermission();
    } on Object {
      // Stays blocked; the line stays.
    }
    container.invalidate(reportNotificationsAllowedProvider);
  }

  @override
  Widget build(BuildContext context) {
    if (!featureOn(Feature.dailySummary) || ref.watch(demoModeProvider)) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final settings = ref.watch(dailySummarySettingsProvider).value ??
        const DailySummarySettings();
    final minuteOfDay =
        ref.watch(debtReportSettingsProvider).value?.minuteOfDay;
    final time = minuteOfDay == null
        ? ''
        : MaterialLocalizations.of(context).formatTimeOfDay(
            TimeOfDay(hour: minuteOfDay ~/ 60, minute: minuteOfDay % 60),
          );
    // SEVERAL DEVICES (app 1.4.1): the summary comes from the main device,
    // which has the whole shop's figures. On a client the switch is shown
    // OFF and does not move, with the reason under it — whatever it holds:
    // the stored value is not touched and counts again the day this device
    // is on its own (`DeviceJobs`). "Open today's summary" stays.
    final client = DeviceGate.isClient;
    final on = !client && settings.enabled;
    final notificationsOn =
        !on || (ref.watch(reportNotificationsAllowedProvider).value ?? true);

    return Column(
      key: const ValueKey('setting-daily-summary-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            l10n.dailySummaryTitle,
            style: theme.textTheme.titleSmall
                ?.copyWith(color: theme.colorScheme.primary),
          ),
        ),
        SwitchListTile(
          key: const ValueKey('setting-daily-summary'),
          secondary: const Icon(Icons.notifications_active_outlined),
          title: Text(l10n.dailySummarySettingTitle),
          subtitle: client
              ? Text(
                  l10n.clientJobsSummaryNote,
                  key: const ValueKey('setting-daily-summary-client-note'),
                  // Readable although the tile is disabled: it is the reason.
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                )
              : Text(
                  !on
                      ? l10n.dailySummarySettingOff
                      : featureOn(Feature.profit)
                          ? l10n.dailySummarySettingOn(time)
                          : l10n.dailySummarySettingOnNoProfit(time),
                ),
          value: on,
          onChanged: _busy || client
              ? null
              : (value) => _setEnabled(settings, value),
        ),
        if (on) ...[
          ListTile(
            key: const ValueKey('setting-daily-summary-time'),
            leading: const Icon(Icons.schedule),
            title: Text(l10n.dailySummarySettingTime),
            subtitle: Text(l10n.dailySummarySettingTimeHint),
            trailing: Text(time, style: theme.textTheme.titleMedium),
            onTap: minuteOfDay == null ? null : () => _pickTime(minuteOfDay),
          ),
          if (!notificationsOn)
            ListTile(
              key: const ValueKey('setting-daily-summary-blocked'),
              leading: Icon(
                Icons.notifications_off_outlined,
                color: theme.colorScheme.error,
              ),
              title: Text(l10n.debtReportNotificationsBlocked),
              subtitle: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: _allowNotifications,
                  child: Text(l10n.debtReportAllowNotifications),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text(
              l10n.dailySummarySettingHint,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
        ListTile(
          key: const ValueKey('setting-daily-summary-open'),
          leading: const Icon(Icons.today_outlined),
          title: Text(l10n.dailySummaryOpenToday),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => openDailySummary(context),
        ),
        const Divider(),
      ],
    );
  }
}
