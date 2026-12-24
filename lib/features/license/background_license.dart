import 'dart:io';

import 'package:sqflite/sqflite.dart';

import '../../config/features.dart';
import '../../config/wholesale.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/format/region_format.dart';
import '../../core/l10n/languages.dart';
import '../../core/licensing/license_service.dart';
import '../../core/platform/report_platform.dart';
import '../../data/repositories/settings_repository.dart';
import '../../data/sync/field_copy.dart' show FieldPhone;
import '../debts/report/daily_job.dart';
import '../debts/report/debt_report_pdf.dart';

/// What the daily job may make tonight, as the license has it.
class DailyJobRights {
  const DailyJobRights({
    required this.debtReport,
    required this.backup,
    this.summary = false,
  });

  /// The daily summary notification (app 1.2.0).
  final bool summary;

  /// The daily debt report (needs the debt ledger and customers too).
  final bool debtReport;

  /// The daily automatic backup.
  final bool backup;
}

/// THE LICENSE CHECK OF THE BACKGROUND ENGINE.
///
/// The engine WorkManager starts has no `ProviderScope` and never saw the
/// app's own check, so it makes its own: [license] reads the stored code,
/// verifies the signature, the device and the expiry — read-only, the engine
/// writes nothing — and `featureOn` then answers here as it does in the
/// app. A license without the daily report writes no report; one without
/// backups writes no backup.
///
/// A phone that is NOT licensed (the trial is over, the license expired)
/// keeps its features for reading: the report and the backup go on — the
/// shop's data is never locked away.
Future<DailyJobRights> dailyJobRights(LicenseService license) async {
  try {
    final status = await license.start(readOnly: true);
    FeatureGate.apply(status.featureMask);
  } on Object {
    // A check that could not be made must not cost the shop tonight's
    // backup. Selling is what a license guards, and that is not done here.
    FeatureGate.reset();
  }
  return DailyJobRights(
    debtReport: featureOn(Feature.dailyReport),
    backup: featureOn(Feature.backup),
    summary: featureOn(Feature.dailySummary),
  );
}

/// The daily job as the background engine runs it: the license first, then
/// only what it allows. (`debtReportWorkerMain` in main.dart calls this; the
/// tests call it with fakes.)
Future<DailyJobResult> runDailyJobInBackground({
  required Database db,
  required ReportPlatform platform,
  required LicenseService license,
  required Future<Directory> Function() stagingDir,
  required Future<ReportFonts> Function() loadFonts,
  required Future<DailyOutput?> Function(Map<String, String> stored)
      backupOutput,
  DateTime Function() clock = DateTime.now,
}) async {
  final rights = await dailyJobRights(license);
  // The shop's number format, date format and week start: this engine never
  // ran `AppStart.load`, and the report must be written as the app writes it.
  final stored = await SettingsRepository(db).getAll();
  RegionFormats.apply(
    RegionFormat.fromMap(stored),
    appLanguage: normalizeLanguage(stored[SettingsKeys.appLanguage]),
  );
  return DailyReportJob(
    db: db,
    platform: platform,
    stagingDir: stagingDir,
    loadFonts: loadFonts,
    featureOn: rights.debtReport,
    clock: clock,
    backupOutput: rights.backup ? backupOutput : null,
    summaryOn: rights.summary,
    // The profit reports are the shop's own switch on top of the license:
    // this engine reads it as the app does, so tonight's summary tells the
    // profit exactly when the screens would.
    profitOn: await _profitOn(db),
  ).run(ReportTrigger.scheduled, lockHeld: true);
}

Future<bool> _profitOn(Database db) async {
  try {
    await loadFeatureSwitches(SettingsRepository(db));
  } on Object {
    return false;
  }
  // (A distributor's phone holds no costs, app 2.0.7: `costsOn` — asked of
  // the database, `DeviceGate` is not set in this engine.)
  return featureOn(Feature.profit) && !await FieldPhone.isOne(db);
}
