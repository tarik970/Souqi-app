import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:sqflite/sqflite.dart';

import 'app_root.dart';
import 'config/features.dart';
import 'core/licensing/license_service.dart';
import 'core/logging/error_log.dart';
import 'core/logging/error_reporting.dart';
import 'core/platform/license_platform.dart';
import 'core/platform/native_bridge.dart';
import 'core/platform/report_platform.dart';
import 'core/security/secure_key_store.dart';
import 'data/backup/backup_service.dart';
import 'data/backup/restore_journal.dart';
import 'data/db/app_database.dart';
import 'data/db/damage_watch.dart';
import 'data/db/database_health.dart';
import 'features/backup/auto_backup.dart';
import 'features/backup/backup_providers.dart';
import 'features/debts/report/report_providers.dart';
import 'features/demo/demo_mode.dart';
import 'features/license/background_license.dart';
import 'features/startup/damaged_database_app.dart';
import 'features/startup/database_guard.dart';
import 'features/startup/running_damage.dart';
import 'features/startup/startup_failure_app.dart';
import 'features/users/user_lock.dart';

Future<void> main() async {
  assert(featureFlagsConsistent,
      'accounts and debt feature flags require customersEnabled');
  WidgetsFlutterBinding.ensureInitialized();
  // Before the app's own navigator listens: "back" on the sign-in screen
  // of a multi-user shop never reaches the screens under it.
  UserBackBlock.install();
  // From here on, an error nobody catches is written to the local error
  // log (Settings → About → "Share error log").
  await startErrorLog();
  // Before the first database is opened: a statement that finds the shop's
  // file damaged while the app runs leads to the same screen as a start.
  DamageWatch.onDamage = RunningDamage(
    leaveApp: _leaveApp,
    showTrouble: _showDamagedDatabase,
    startAgain: _startApp,
    jobs: const MethodChannelReportPlatform(),
  ).heard;
  await _startApp();
}

/// Takes the app off the screen: its scope ends, and the sync with it. (A
/// main device in the background draws no frames: the wait has an end.)
Future<void> _leaveApp() async {
  runApp(const ClosingApp());
  await WidgetsBinding.instance.endOfFrame
      .timeout(const Duration(seconds: 2), onTimeout: () {});
}

/// Opens the shop's data and shows the app — or, when that fails, a screen
/// that SAYS so (`StartupFailureApp`) instead of a white one: the data is
/// still on the phone, "Try again" runs this again, and the error log can
/// be sent to the developer from there.
Future<void> _startApp() async {
  DatabaseHealth? checked;
  AppDatabase? opened;
  try {
    final dbPath = await AppDatabase.defaultPath();
    // A restore the app was killed in the middle of (battery, force stop)
    // is finished or undone BEFORE the database is opened: one of the two
    // complete databases, with its own card-code keys, is what opens.
    try {
      await RestoreJournal(
        dbPath: dbPath,
        keys: const SecureStorageKeyStore(),
      ).recover();
    } on Object catch (error, stack) {
      // Nothing to recover, or the Keystore did not answer: the next start
      // tries again (the marker stays until it succeeds).
      reportError(error, stack, context: 'restore recovery');
    }

    // DEMO MODE is never remembered: a start always opens the shop's own
    // data, and a demo file a killed app left behind is deleted here.
    await deleteLeftoverDemo();

    // THE DATABASE IS LOOKED AT BEFORE IT IS OPENED (app 1.4.5,
    // lib/data/db/database_health.dart): Android deletes a database it
    // finds corrupt while opening it for writing. A damaged file is set
    // aside untouched instead, no database is opened at all, and the owner
    // is asked what to do.
    final health = DatabaseHealth(dbPath: dbPath, onEvent: _logDatabaseCheck);
    final trouble = await _checkDatabase(health);
    if (trouble != null) {
      _showDamagedDatabase(health, trouble);
      return;
    }

    checked = health;
    final appDb = opened = await AppDatabase.open();
    // The license of this phone is checked here, on every start, before
    // the first screen exists (`AppStart.load`).
    final start = await AppStart.load(appDb);
    DatabaseGuard.install(health).opened(appDb);

    // What an earlier backup or restore left in the temporary folder.
    unawaited(BackupService(
      factory: databaseFactory,
      keys: const SecureStorageKeyStore(),
      workDir: appBackupWorkDir,
    ).sweep());

    runApp(SouqiRoot(start: start));
  } on Object catch (error, stack) {
    reportError(error, stack, context: 'startup');
    if (checked != null && await _damagedWhileOpening(checked, opened, error)) {
      return;
    }
    runApp(StartupFailureApp(error: error, onRetry: _startApp));
  }
}

/// The short look of an ordinary start found nothing, and then the app's own
/// first statements met a damaged page: the file is set aside as if the
/// check had found it. False = that is not what went wrong.
Future<bool> _damagedWhileOpening(
  DatabaseHealth health,
  AppDatabase? opened,
  Object error,
) async {
  if (!saysDatabaseIsDamaged(error)) return false;
  try {
    DatabaseGuard.instance?.database = null;
    await opened?.close();
    final trouble = await health.setAsideIfDamaged();
    if (trouble == null) return false;
    _showDamagedDatabase(health, trouble);
    return true;
  } on Object catch (failure, stack) {
    reportError(failure, stack, context: 'setting the database aside');
    return false;
  }
}

void _logDatabaseCheck(String message) =>
    ErrorLog.instance.record(message, null, context: 'database check');

/// The check of a start. A check that itself fails decides nothing — the
/// app starts as it always did — unless it had already begun to set the
/// database aside: then the marker it wrote is what counts.
Future<DatabaseTrouble?> _checkDatabase(DatabaseHealth health) async {
  try {
    return await health.checkAtStart();
  } on Object catch (error, stack) {
    reportError(error, stack, context: 'database check');
    try {
      return await health.trouble();
    } on Object {
      return null;
    }
  }
}

/// The screen INSTEAD of the app (`DamagedDatabaseApp`): restore a backup,
/// try again, share the error log, or — confirmed twice — start empty.
void _showDamagedDatabase(DatabaseHealth health, DatabaseTrouble trouble) {
  runApp(
    DamagedDatabaseApp(
      key: UniqueKey(),
      trouble: trouble,
      flow: DamagedDatabaseFlow(
        health: health,
        backups: BackupService(
          factory: databaseFactory,
          keys: const SecureStorageKeyStore(),
          workDir: appBackupWorkDir,
        ),
        openDatabase: AppDatabase.open,
        startApp: (database, notice) async {
          try {
            final start = await AppStart.load(database);
            DatabaseGuard.install(health).opened(database);
            runApp(SouqiRoot(start: start, notice: notice));
          } on Object catch (error, stack) {
            reportError(error, stack, context: 'startup');
            runApp(StartupFailureApp(error: error, onRetry: _startApp));
          }
        },
        startAgain: _startApp,
        pickBackup: () async =>
            (await const MethodChannelNativeBridge().pickFile())?.path,
        jobs: const MethodChannelReportPlatform(),
      ),
    ),
  );
}

/// THE DAILY JOB — the debt report and the automatic backup — run by
/// WorkManager in a Flutter engine of its own with no screen
/// (android/.../DebtReportWorker.kt starts it by this name).
///
/// It builds the outputs, writes them, rotates the old files, records the
/// status and posts the notification — [DailyReportJob], the same code the
/// app runs for a catch-up or "Create report now" — and then tells the
/// worker it may end. It only READS the database.
///
/// It takes the run lock BEFORE it opens the database, and stays away while
/// a restore is half-way: a restore in the app holds the same lock for its
/// swap, so the file is never replaced under this engine.
///
/// THE LICENSE IS CHECKED HERE TOO (`runDailyJobInBackground`): this engine
/// has no `ProviderScope` and never saw the app's own check, so it reads
/// the stored activation code itself, verifies it, and makes only what the
/// license allows.
@pragma('vm:entry-point')
Future<void> debtReportWorkerMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  // This engine has its own log file; "Share error log" sends both.
  await startErrorLog(engine: 'worker');
  const platform = MethodChannelReportPlatform();
  var locked = false;
  String? damagedPath;
  try {
    final dbPath = await AppDatabase.defaultPath();
    // A page that goes bad during the job: the job fails and says so, and
    // the app's next start (or its own next statement) finds the damage.
    DamageWatch.onDamage = (_) => damagedPath = dbPath;
    if (await RestoreJournal.pending(dbPath)) return;
    if (!await platform.tryBeginRun()) return;
    locked = true;
    // A DAMAGED DATABASE IS NOT THIS ENGINE'S TO OPEN (app 1.4.5): one
    // that was set aside and waits for the owner's decision, or one that
    // looks damaged now. It is looked at read-only first; what is done
    // about it is the app's next start's, on the screen. (App 1.4.6: a
    // copy is looked at, on a thread of its own — no sale waits for it.)
    if (!await DatabaseHealth(dbPath: dbPath, onEvent: _logDatabaseCheck)
        .safeForBackground(quickCheck: platform.quickCheck)) {
      return;
    }
    // A CONNECTION OF ITS OWN: the app may be open in this same process,
    // and the ordinary open would hand this engine the app's connection —
    // which the close below would then take away from the app.
    final appDb = await AppDatabase.open(ownConnection: true);
    try {
      await runDailyJobInBackground(
        db: appDb.db,
        platform: platform,
        license: LicenseService(
          db: appDb.db,
          keys: const SecureStorageKeyStore(),
          platform: const MethodChannelLicensePlatform(),
        ),
        stagingDir: appReportStagingDir,
        loadFonts: loadBundledReportFonts,
        backupOutput: (stored) => autoBackupOutput(
          stored,
          keys: const SecureStorageKeyStore(),
          factory: databaseFactory,
          workDir: appBackupWorkDir,
          appVersion: platformAppVersion,
          runSql: platform.runSql,
        ),
      );
    } finally {
      await appDb.close();
    }
  } on Object catch (error, stack) {
    // The worker records the failure when no status was written.
    reportError(error, stack, context: 'daily job');
  } finally {
    final suspect = damagedPath;
    if (suspect != null) {
      await DatabaseHealth(dbPath: suspect, onEvent: _logDatabaseCheck)
          .noteSuspect();
    }
    // Nothing is written after the worker is told it may end the engine.
    await ErrorLog.instance.flush();
    if (locked) await platform.endRun();
    await platform.workerFinished();
  }
}
