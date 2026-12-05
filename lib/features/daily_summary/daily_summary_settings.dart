import '../../core/constants/settings_keys.dart';
import '../../domain/models/daily_summary.dart';
import '../debts/report/report_schedule.dart';

/// Settings → "Daily summary notification". In the `settings` table, so it
/// travels with a backup. The TIME is not here: the daily job has one time
/// for everything it makes (`SettingsKeys.debtReportMinute`).
class DailySummarySettings {
  const DailySummarySettings({this.enabled = false, this.enabledAt});

  final bool enabled;

  /// When it was last turned on — a summary due before that was never owed
  /// (the catch-up rule of the daily job).
  final DateTime? enabledAt;

  static DailySummarySettings fromMap(Map<String, String> stored) {
    String get(String key) => stored[key] ?? SettingsKeys.defaults[key] ?? '';
    final at = int.tryParse(get(SettingsKeys.dailySummaryEnabledAt)) ?? 0;
    return DailySummarySettings(
      enabled: get(SettingsKeys.dailySummaryEnabled) == '1',
      enabledAt: at <= 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
    );
  }

  Map<String, String> toMap() => {
        SettingsKeys.dailySummaryEnabled: enabled ? '1' : '0',
        SettingsKeys.dailySummaryEnabledAt:
            '${enabledAt?.toUtc().millisecondsSinceEpoch ?? 0}',
      };

  DailySummarySettings copyWith({bool? enabled, DateTime? enabledAt}) =>
      DailySummarySettings(
        enabled: enabled ?? this.enabled,
        enabledAt: enabledAt ?? this.enabledAt,
      );
}

/// How early the scheduler may wake the job and still mean "tonight":
/// WorkManager aims at the chosen minute, and a run a few moments before it
/// must not be taken for yesterday's.
const Duration summaryEarlyTolerance = Duration(minutes: 15);

/// THE DAY A RUN OF THE JOB SUMMARIZES: the local day of the last time the
/// job was due. The run of 22:00 tells today; one that Android held back
/// until 00:20, and the catch-up of the next morning, tell the day that was
/// due — yesterday — not a new day with nothing in it yet.
DateTime summaryDayFor(
  DateTime now,
  int minuteOfDay, {
  Duration? utcOffset,
}) {
  final offset = utcOffset ?? now.toLocal().timeZoneOffset;
  final due = lastScheduledRun(
    now.add(summaryEarlyTolerance),
    minuteOfDay,
    utcOffset: offset,
  );
  // The date on the wall clock of [offset].
  final wall = due.toUtc().add(offset);
  return utcOffset == null
      ? localDayOf(due)
      : DateTime(wall.year, wall.month, wall.day);
}
