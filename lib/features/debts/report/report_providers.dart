import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../config/features.dart';
import '../../../core/logging/error_log.dart';
import '../../../core/platform/report_platform.dart';
import '../../../core/providers.dart';
import '../../../data/backup/backup_handover.dart';
import '../../backup/auto_backup.dart';
import '../../backup/backup_providers.dart';
import '../../customers/customers_providers.dart';
import '../../daily_summary/daily_summary_providers.dart';
import '../../security/audit_providers.dart';
import '../../sync/sync_providers.dart';
import 'daily_job.dart';
import 'debt_report_pdf.dart';
import 'device_jobs.dart';
import 'report_schedule.dart';
import 'report_settings.dart';

/// The Android side of the report (files, WorkManager, the notification).
/// Tests override it with a fake.
final reportPlatformProvider = Provider<ReportPlatform>(
  (ref) => const MethodChannelReportPlatform(),
);

/// Where the job stages its files: a folder of the app's own, which is
/// never swept by the share-file housekeeping (the copies there are what
/// the notification's "Share" sends, possibly days later).
Future<Directory> appReportStagingDir() async {
  final base = await getApplicationSupportDirectory();
  return Directory(p.join(base.path, stagingDirName));
}

final reportStagingDirProvider = Provider<Future<Directory> Function()>(
  (ref) => appReportStagingDir,
);

/// The bundled fonts, for the PDFs: Tajawal and its Latin companion (the
/// Turkish letters). Also used by the background engine, which has the same
/// asset bundle.
Future<ReportFonts> loadBundledReportFonts() async => ReportFonts.fromBytes(
      regular: await rootBundle.load(ReportFonts.regularAsset),
      bold: await rootBundle.load(ReportFonts.boldAsset),
      latinRegular: await rootBundle.load(ReportFonts.latinRegularAsset),
      latinBold: await rootBundle.load(ReportFonts.latinBoldAsset),
    );

final reportFontsProvider = Provider<Future<ReportFonts> Function()>(
  (ref) => loadBundledReportFonts,
);

class DebtReportSettingsNotifier extends AsyncNotifier<DebtReportSettings> {
  @override
  Future<DebtReportSettings> build() async => DebtReportSettings.fromMap(
        await ref.watch(settingsRepositoryProvider).getAll(),
      );

  /// Applies [next] at once and writes it.
  Future<void> save(DebtReportSettings next) async {
    state = AsyncData(next);
    await ref.read(settingsRepositoryProvider).setMany(next.toMap());
  }
}

final debtReportSettingsProvider =
    AsyncNotifierProvider<DebtReportSettingsNotifier, DebtReportSettings>(
  DebtReportSettingsNotifier.new,
);

/// The last run, as Android keeps it.
final debtReportStatusProvider = FutureProvider<DebtReportStatus>((ref) async {
  try {
    return DebtReportStatus.fromJson(
      await ref.watch(reportPlatformProvider).loadStatus(),
    );
  } on Object {
    return const DebtReportStatus();
  }
});

final batteryExemptProvider = FutureProvider.autoDispose<bool>((ref) async {
  try {
    return await ref.watch(reportPlatformProvider).batteryOptimizationIgnored();
  } on Object {
    // Unknown: say nothing rather than nag.
    return true;
  }
});

final reportNotificationsAllowedProvider =
    FutureProvider.autoDispose<bool>((ref) async {
  try {
    return await ref.watch(reportPlatformProvider).notificationsAllowed();
  } on Object {
    return true;
  }
});

/// The job as the app runs it (catch-up, "Create report now").
final dailyReportJobProvider = Provider<DailyReportJob>((ref) {
  return DailyReportJob(
    db: ref.watch(databaseProvider).db,
    platform: ref.watch(reportPlatformProvider),
    stagingDir: ref.watch(reportStagingDirProvider),
    loadFonts: ref.watch(reportFontsProvider),
    featureOn: featureOn(Feature.dailyReport),
    clock: ref.watch(clockProvider),
    // The daily summary notification (app 1.2.0), with the day's profit
    // while the profit reports are on. Never of the demo shop's made-up day.
    summaryOn: featureOn(Feature.dailySummary) && !ref.watch(demoModeProvider),
    profitOn: featureOn(Feature.profit),
    // Read only when the daily backup is on: the rest of the job needs no
    // Keystore and no second database connection.
    backupOutput: (stored) async {
      // A license without backups makes none, by hand or by night.
      if (!featureOn(Feature.backup)) return null;
      if (!AutoBackupSettings.fromMap(stored).enabled) return null;
      return autoBackupOutput(
        stored,
        keys: ref.read(secretKeyStoreProvider),
        factory: ref.read(databaseFactoryProvider),
        workDir: ref.read(backupWorkDirProvider),
        appVersion: ref.read(appVersionProvider),
        // On the phone the copy is read on a thread of its own.
        runSql: switch (ref.read(reportPlatformProvider)) {
          final MethodChannelReportPlatform phone => phone.runSql,
          _ => null,
        },
      );
    },
  );
});

/// What the daily job has to make, as far as on/off goes: the debt report
/// (with the ledger on) and/or the automatic backup (with its password set
/// on this phone). Null = nothing: no run should be planned.
Future<({int minuteOfDay, DateTime? enabledAt})?> dailyJobPlan(
  ProviderContainer container,
) async {
  final report = await container.read(debtReportSettingsProvider.future);
  final backup = await container.read(autoBackupSettingsProvider.future);
  // SEVERAL DEVICES (app 1.4.1): a client leaves the report and the summary
  // to the main device — its own switches stay as they are and plan nothing.
  final device = await DeviceJobs.read(container.read(databaseProvider).db);
  final reportOn =
      device.shopReports && featureOn(Feature.dailyReport) && report.enabled;
  // A client's backup stays planned whatever the device holds right now:
  // whether tonight's is made is decided tonight (`DailyReportJob.run`).
  final backupOn = featureOn(Feature.backup) &&
      backup.enabled &&
      await container.read(autoBackupHasKeyProvider.future);
  // The daily summary notification (app 1.2.0): the third output, with its
  // own on/off and the same one time.
  final summary = await container.read(dailySummarySettingsProvider.future);
  final summaryOn = device.shopReports &&
      featureOn(Feature.dailySummary) &&
      summary.enabled &&
      !container.read(demoModeProvider);
  if (!reportOn && !backupOn && !summaryOn) return null;
  final since = [
    if (reportOn) report.enabledAt,
    if (backupOn) backup.enabledAt,
    if (summaryOn) summary.enabledAt,
  ];
  // Owed from the EARLIEST of the outputs that are on; one that never said
  // when it was turned on owes from always.
  DateTime? enabledAt;
  if (!since.contains(null)) {
    enabledAt = since.cast<DateTime>().reduce((a, b) => a.isBefore(b) ? a : b);
  }
  return (minuteOfDay: report.minuteOfDay, enabledAt: enabledAt);
}

/// Plans the daily run again — or drops it when nothing is on any more —
/// after the report or the backup was turned on or off, or the time moved.
Future<void> replanDailyJob(ProviderContainer container) async {
  // DEMO MODE: a switch of the demo shop never plans or cancels anything.
  if (container.read(demoModeProvider)) return;
  final platform = container.read(reportPlatformProvider);
  final plan = await dailyJobPlan(container);
  try {
    if (plan == null) {
      await platform.cancelSchedule();
    } else {
      await platform.schedule(plan.minuteOfDay, replace: true);
    }
  } on Object {
    // Not on Android (or a test): nothing to plan.
  }
}

/// True while the app itself is making a report.
class ReportRunningNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool running) => state = running;
}

final reportRunningProvider =
    NotifierProvider<ReportRunningNotifier, bool>(ReportRunningNotifier.new);

/// Runs the job in the app and refreshes what shows its status.
Future<DailyJobResult> runDebtReport(
  ProviderContainer container,
  ReportTrigger trigger,
) async {
  final running = container.read(reportRunningProvider.notifier);
  running.set(true);
  try {
    final result = await container.read(dailyReportJobProvider).run(trigger);
    // A client's due backup was left to the main device: written down by
    // the app, once (the job itself never writes the database).
    if (result.backupHandedOver) await noteBackupHandover(container);
    return result;
  } finally {
    running.set(false);
    container.invalidate(debtReportStatusProvider);
  }
}

/// Writes down, once, that this client's automatic backup was handed over
/// to the main device (`BackupHandover`: a mark and a line in the audit
/// log). A record that cannot be written costs nothing but the line — the
/// next due run tries again.
Future<void> noteBackupHandover(ProviderContainer container) async {
  try {
    final written =
        await BackupHandover(container.read(databaseProvider).db).record();
    if (written) container.invalidate(auditLogProvider);
  } on Object catch (error, stack) {
    reportError(error, stack, context: 'backup handover');
  }
}

/// How long after a backup the background engine's "I am done" still means
/// the run that made it (WorkManager gives a worker ten minutes).
const Duration backgroundRunWindow = Duration(minutes: 15);

/// AFTER A RUN OF THE BACKGROUND ENGINE (it tells the app when it is done):
/// that engine never writes the database, so what it did with a client's
/// backup is decided again here — the same question, asked of the same
/// database a moment later — and a backup it left to the main device is
/// written down ([noteBackupHandover]). With the app closed at that hour
/// the next start does it: the run that was left out is caught up, and the
/// catch-up decides the same.
Future<void> afterBackgroundDailyJob(ProviderContainer container) async {
  try {
    if (container.read(demoModeProvider)) return;
    final db = container.read(databaseProvider).db;
    if (!(await DeviceJobs.read(db)).backupHandedOver) return;
    // Only where an automatic backup was due at all: switched on, with its
    // password on this phone, on a license that makes backups.
    final backup = await container.read(autoBackupSettingsProvider.future);
    if (!featureOn(Feature.backup) ||
        !backup.enabled ||
        !await container.read(autoBackupHasKeyProvider.future)) {
      return;
    }
    // The engine MADE the backup of this run — the device still held unsent
    // work then, acknowledged in the moments since: nothing was left out.
    container.invalidate(debtReportStatusProvider);
    final made =
        (await container.read(debtReportStatusProvider.future)).lastBackupAt;
    if (made != null &&
        container.read(clockProvider)().difference(made).abs() <
            backgroundRunWindow) {
      return;
    }
    await noteBackupHandover(container);
  } on Object catch (error, stack) {
    reportError(error, stack, context: 'backup handover');
  }
}

/// CLIENT: what this device makes of the daily job right now, for the notes
/// on its settings pages ("3 waiting — backup still on"). Read again when
/// the sync says the number of waiting records moved.
final deviceJobsProvider = FutureProvider.autoDispose<DeviceJobs>((ref) {
  ref.watch(syncStatusProvider.select((status) => status.value?.pending ?? 0));
  return DeviceJobs.read(ref.watch(databaseProvider).db);
});

/// On every app start: make sure the daily run is planned (WorkManager
/// keeps it across reboots and updates; this re-plans it after a time-zone
/// change or anything else that lost it), then the CATCH-UP RULE — a
/// report that was due and not made is made now.
///
/// The daily backup (phase 5) is part of the same run: the job is planned
/// while EITHER the report or the backup is on.
Future<void> debtReportOnAppStart(ProviderContainer container) async {
  // DEMO MODE: the demo shop has nothing planned — and "nothing planned"
  // must never cancel the run of the shop's own data.
  if (container.read(demoModeProvider)) return;
  final plan = await dailyJobPlan(container);
  final platform = container.read(reportPlatformProvider);
  if (plan == null) {
    // A plan left over from before (a restored database that has it off):
    // the worker would wake every day for nothing.
    try {
      await platform.cancelSchedule();
    } on Object {
      // Nothing planned on this platform.
    }
    return;
  }
  try {
    await platform.schedule(plan.minuteOfDay);
  } on Object {
    // Not on Android (or a test): nothing to plan.
  }
  final status = await container.read(debtReportStatusProvider.future);
  final due = needsCatchUp(
    now: container.read(clockProvider)(),
    minuteOfDay: plan.minuteOfDay,
    lastSuccessAt: status.lastSuccessAt,
    enabledAt: plan.enabledAt,
    lastAttemptAt: status.lastAttemptAt,
  );
  if (!due) return;
  await runDebtReport(container, ReportTrigger.catchUp);
}
