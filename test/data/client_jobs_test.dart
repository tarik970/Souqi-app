import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/backup/backup_crypto.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/platform/report_platform.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/backup/backup_handover.dart';
import 'package:souqi/data/backup/backup_service.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/features/backup/auto_backup.dart';
import 'package:souqi/features/backup/backup_providers.dart';
import 'package:souqi/features/customers/customers_providers.dart';
import 'package:souqi/features/daily_summary/daily_summary_settings.dart';
import 'package:souqi/features/debts/report/daily_job.dart';
import 'package:souqi/features/debts/report/device_jobs.dart';
import 'package:souqi/features/debts/report/report_providers.dart';
import 'package:souqi/features/debts/report/report_schedule.dart';
import 'package:souqi/features/debts/report/report_settings.dart';
import 'package:souqi/features/license/background_license.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/licensing/license_test_kit.dart';
import '../features/report_test_utils.dart';
import '../sync/simulator.dart';
import 'db_test_utils.dart';

/// What one run of the daily job made.
class _Made {
  _Made(this.result, FakeReportPlatform platform)
      : files = [
          for (final folder in platform.folders.values) ...folder.keys,
        ],
        notices = platform.notices,
        status = platform.status;

  final DailyJobResult result;
  final List<String> files;
  final List<ReportNotice> notices;
  final Map<String, Object?>? status;

  bool get report => files.any(debtReportFiles.matches);
  bool get backup => files.any(autoBackupFiles.matches);
  bool get summary =>
      notices.any((notice) => notice.slot == ReportNoticeSlot.summary);

  /// Nothing at all: no file, no notification, no status.
  bool get nothing => files.isEmpty && notices.isEmpty && status == null;
}

/// THE AUTOMATIC JOBS ON A PAIRED DEVICE (app 1.4.1), on real devices of one
/// shop (the sync's own simulator): the daily debt report and the daily
/// summary run on the main device only; a client's automatic backup runs
/// while it holds work the main device has not acknowledged, and is handed
/// over — written down once — when it holds none.
///
/// Every device here has all three switched ON in its own settings, with the
/// backup's password on the phone: what differs is only what the device IS.
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;
  late SimDevice client;
  late Directory root;
  late InMemoryKeyStore keys;

  setUp(() async {
    sim = await Sim.open();
    client = await sim.join('Counter 2');
    root = await Directory.systemTemp.createTemp('souqi-client-jobs-');
    keys = InMemoryKeyStore();
    final key = await newBackupKey('nightly-1', iterations: 1000);
    await keys.write(autoBackupKeyName, key.toStored());
  });

  tearDown(() async {
    DeviceGate.reset();
    FeatureGate.reset();
    RegionFormats.reset();
    await sim.close();
    try {
      await root.delete(recursive: true);
    } on FileSystemException {
      // A handle still closing on Windows.
    }
  });

  /// The three jobs switched on in the device's OWN settings.
  Future<void> switchOn(
    Database db, {
    bool report = true,
    bool summary = true,
    bool backup = true,
    DateTime? since,
    int minuteOfDay = defaultReportMinuteOfDay,
  }) =>
      SettingsRepository(db).setMany({
        SettingsKeys.appLanguage: 'en',
        ...DebtReportSettings(
          enabled: report,
          notify: false,
          formats: const {ReportFormat.xlsx},
          enabledAt: since,
          minuteOfDay: minuteOfDay,
        ).toMap(),
        ...DailySummarySettings(enabled: summary, enabledAt: since).toMap(),
        ...AutoBackupSettings(enabled: backup, keepDays: 3, enabledAt: since)
            .toMap(),
      });

  Future<Map<String, String>> switches(Database db) async {
    final stored = await SettingsRepository(db).getAll();
    return {
      for (final key in const [
        SettingsKeys.debtReportEnabled,
        SettingsKeys.dailySummaryEnabled,
        SettingsKeys.backupAutoEnabled,
      ])
        key: stored[key] ?? '',
    };
  }

  const allOn = {
    SettingsKeys.debtReportEnabled: '1',
    SettingsKeys.dailySummaryEnabled: '1',
    SettingsKeys.backupAutoEnabled: '1',
  };

  Future<DailyOutput?> backupOutput(Map<String, String> stored) =>
      autoBackupOutput(
        stored,
        keys: keys,
        factory: databaseFactoryFfi,
        workDir: () async => Directory(p.join(root.path, 'work')),
        appVersion: () async => Sim.appVersion,
      );

  /// One run of the job on [db], as [trigger].
  Future<_Made> run(
    Database db, [
    ReportTrigger trigger = ReportTrigger.scheduled,
  ]) async {
    final platform = FakeReportPlatform();
    final result = await DailyReportJob(
      db: db,
      platform: platform,
      stagingDir: () async => Directory(p.join(root.path, 'reports')),
      loadFonts: testReportFonts,
      featureOn: true,
      summaryOn: true,
      backupOutput: backupOutput,
    ).run(trigger);
    return _Made(result, platform);
  }

  /// A cash sale on [device] — work it has made and not sent yet.
  Future<void> sell(SimDevice device) => device.db.transaction((txn) async {
        final updated = await txn.rawUpdate(
          "UPDATE counters SET value = value + 1 WHERE name = 'invoice_no'",
        );
        if (updated == 0) {
          await txn.insert('counters', {'name': 'invoice_no', 'value': 1});
        }
        final no = (await txn.query(
          'counters',
          where: "name = 'invoice_no'",
        ))
            .single['value']! as int;
        final invoice = await insertInvoice(txn, invoiceNo: no);
        await insertInvoiceItem(txn, invoiceId: invoice);
      });

  Future<PendingUploads> pending() =>
      SyncRepository(client.db).pendingUploads();

  Future<int> handoverLines(Database db) async => (await db.query(
        'audit_log',
        where: "action = 'BACKUP_HANDOVER'",
      ))
          .length;

  Future<int> mark() =>
      SyncStore(client.db).readInt(SyncStore.backupHandedOver);

  /// What the database looked like, to show that a run wrote nothing.
  Future<List<int>> footprint(Database db) async => [
        for (final table in const ['audit_log', 'change_log', 'sync_state'])
          ((await db.rawQuery('SELECT COUNT(*) AS n FROM $table')).first['n']
              as int?)!,
      ];

  /// The app, on [database]: the providers the daily job is run through.
  ProviderContainer app(AppDatabase database, FakeReportPlatform platform) {
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(database),
      databaseFactoryProvider.overrideWithValue(databaseFactoryFfi),
      secretKeyStoreProvider.overrideWithValue(keys),
      backupWorkDirProvider.overrideWithValue(
        () async => Directory(p.join(root.path, 'work')),
      ),
      appVersionProvider.overrideWithValue(() async => Sim.appVersion),
      reportPlatformProvider.overrideWithValue(platform),
      reportStagingDirProvider.overrideWithValue(
        () async => Directory(p.join(root.path, 'reports')),
      ),
      reportFontsProvider.overrideWithValue(testReportFonts),
      clockProvider.overrideWithValue(DateTime.now),
    ]);
    addTearDown(container.dispose);
    return container;
  }

  group('who makes what', () {
    test('a device on its own: the report, the summary and the backup',
        () async {
      final alone = await openTestDb();
      addTearDown(alone.close);
      await insertInvoice(alone.db, invoiceNo: 1);
      await switchOn(alone.db);

      final made = await run(alone.db);
      expect(made.result.outcome, ReportOutcome.ok);
      expect(made.report, isTrue);
      expect(made.summary, isTrue);
      expect(made.backup, isTrue);
      expect(made.result.backupHandedOver, isFalse);
      expect((await DeviceJobs.read(alone.db)).role, DeviceRole.standalone);
    });

    test('the main device: the report, the summary and the backup', () async {
      await switchOn(sim.hub.db);

      final made = await run(sim.hub.db);
      expect(made.result.outcome, ReportOutcome.ok);
      expect(made.report, isTrue);
      expect(made.summary, isTrue);
      expect(made.backup, isTrue);
      expect(made.result.backupHandedOver, isFalse);

      final jobs = await DeviceJobs.read(sim.hub.db);
      expect(jobs.role, DeviceRole.hub);
      expect(jobs.shopReports, isTrue);
      expect(jobs.backup, isTrue);
      expect(jobs.backupHandedOver, isFalse);
    });

    test('a client that holds unsent work: no report, no summary — and its '
        'backup runs, as it is set up', () async {
      await sim.sync(client);
      await switchOn(client.db);
      await sell(client);
      expect((await pending()).isEmpty, isFalse);

      final made = await run(client.db);
      expect(made.result.outcome, ReportOutcome.ok);
      expect(made.backup, isTrue, reason: 'the only second copy of that sale');
      expect(made.report, isFalse);
      expect(made.summary, isFalse);
      expect(made.result.backupHandedOver, isFalse);
      expect(made.files, hasLength(1));

      final jobs = await DeviceJobs.read(client.db);
      expect(jobs.isClient, isTrue);
      expect(jobs.shopReports, isFalse);
      expect(jobs.backup, isTrue);
      expect(jobs.backupHandedOver, isFalse);
      // Nothing was handed over, and nothing says so.
      expect(await mark(), 0);
      expect(await handoverLines(client.db), 0);
      // The switches are the device's own and stay what they were.
      expect(await switches(client.db), allOn);
    });

    test('a client whose work is all acknowledged: nothing runs — and the '
        'job writes nothing to the database', () async {
      await switchOn(client.db);
      await sell(client);
      expect((await sim.sync(client)).caughtUp, isTrue);
      expect((await pending()).isEmpty, isTrue);
      final before = await footprint(client.db);

      final made = await run(client.db);
      expect(made.result.skipped, isTrue);
      expect(made.result.backupHandedOver, isTrue);
      expect(made.nothing, isTrue);

      // The job only reads: the mark and the audit line are the app's to
      // write (the background engine never writes the database).
      expect(await footprint(client.db), before);
      expect(await mark(), 0);
      expect(await handoverLines(client.db), 0);
      expect(await switches(client.db), allOn);

      final jobs = await DeviceJobs.read(client.db);
      expect(jobs.backup, isFalse);
      expect(jobs.backupHandedOver, isTrue);
    });

    test('a catch-up decides the same as the scheduled run', () async {
      await switchOn(client.db);
      await sim.sync(client);
      final idle = await run(client.db, ReportTrigger.catchUp);
      expect(idle.nothing, isTrue);
      expect(idle.result.backupHandedOver, isTrue);

      await sell(client);
      final busy = await run(client.db, ReportTrigger.catchUp);
      expect(busy.backup, isTrue);
      expect(busy.report, isFalse);
      expect(busy.summary, isFalse);
    });

    test('"Create report now" makes no report on a client — with or without '
        'unsent work', () async {
      await switchOn(client.db);
      await sim.sync(client);
      for (final unsent in [false, true]) {
        if (unsent) await sell(client);
        final made = await run(client.db, ReportTrigger.manual);
        expect(made.result.skipped, isTrue, reason: 'unsent: $unsent');
        expect(made.nothing, isTrue, reason: 'unsent: $unsent');
        // A run by hand never was a due backup: nothing is handed over.
        expect(made.result.backupHandedOver, isFalse);
      }
      // …and on the main device it is what it always was.
      await switchOn(sim.hub.db);
      final hub = await run(sim.hub.db, ReportTrigger.manual);
      expect(hub.report, isTrue);
      expect(hub.backup, isFalse);
      expect(hub.summary, isFalse);
    });

    test('the backup switched off on a client: nothing was due, nothing is '
        'handed over', () async {
      await switchOn(client.db, backup: false);
      await sim.sync(client);
      final made = await run(client.db);
      expect(made.result.skipped, isTrue);
      expect(made.result.backupHandedOver, isFalse);
      expect(made.nothing, isTrue);
    });

    test('a client without the backup password on the phone: the same',
        () async {
      await keys.delete(autoBackupKeyName);
      await switchOn(client.db);
      await sim.sync(client);
      final made = await run(client.db);
      expect(made.result.skipped, isTrue);
      expect(made.result.backupHandedOver, isFalse);
    });
  });

  group('the hand-over is written down once', () {
    test('the first due backup that is left out: one mark, one audit line — '
        'never a second; unsent work brings the backup back', () async {
      await switchOn(client.db);
      await sell(client);
      await sim.sync(client);
      final platform = FakeReportPlatform();
      final container = app(client.database, platform);

      // 1. Due, and everything is on the main device: left out, written down.
      final first = await runDebtReport(container, ReportTrigger.catchUp);
      expect(first.skipped, isTrue);
      expect(first.backupHandedOver, isTrue);
      expect(platform.folders, isEmpty);
      expect(await mark(), 1);
      expect(await handoverLines(client.db), 1);
      expect(await BackupHandover(client.db).recorded(), isTrue);
      final line = (await client.db.query(
        'audit_log',
        where: "action = 'BACKUP_HANDOVER'",
      ))
          .single;
      expect(line['entity_type'], 'backup');

      // The line travels to the main device like every other.
      await sim.sync(client);
      expect((await pending()).isEmpty, isTrue);
      expect(await handoverLines(sim.hub.db), 1);

      // 2. Due again, still nothing unsent: left out, nothing more written.
      final second = await runDebtReport(container, ReportTrigger.catchUp);
      expect(second.backupHandedOver, isTrue);
      expect(platform.folders, isEmpty);
      expect(await mark(), 1);
      expect(await handoverLines(client.db), 1);

      // 3. A sale the main device has not received: the backup runs again.
      await sell(client);
      final third = await runDebtReport(container, ReportTrigger.catchUp);
      expect(third.outcome, ReportOutcome.ok);
      expect(third.backupHandedOver, isFalse);
      expect(
        platform.folder(null).keys.where(autoBackupFiles.matches),
        hasLength(1),
      );
      expect(platform.folder(null).keys.where(debtReportFiles.matches), isEmpty);
      expect(platform.notices, isEmpty, reason: 'no summary on a client');

      // 4. Acknowledged again: left out again — and still ONE line.
      await sim.sync(client);
      final fourth = await runDebtReport(container, ReportTrigger.catchUp);
      expect(fourth.skipped, isTrue);
      expect(fourth.backupHandedOver, isTrue);
      expect(await mark(), 1);
      expect(await handoverLines(client.db), 1);
      await sim.sync(client);
      expect(await handoverLines(sim.hub.db), 1);
    });

    test('BackupHandover.record: only on a client, only with nothing unsent, '
        'only once', () async {
      // The main device, and a device on its own: nothing to hand over.
      expect(await BackupHandover(sim.hub.db).record(), isFalse);
      expect(await handoverLines(sim.hub.db), 0);
      final alone = await openTestDb();
      addTearDown(alone.close);
      expect(await BackupHandover(alone.db).record(), isFalse);
      expect(await BackupHandover(alone.db).recorded(), isFalse);

      // A client with unsent work: a sale saved since the job looked.
      await sim.sync(client);
      await sell(client);
      expect(await BackupHandover(client.db).record(), isFalse);
      expect(await mark(), 0);
      expect(await handoverLines(client.db), 0);

      await sim.sync(client);
      expect(await BackupHandover(client.db).record(), isTrue);
      expect(await BackupHandover(client.db).record(), isFalse);
      expect(await mark(), 1);
      expect(await handoverLines(client.db), 1);
    });

    test('after a run of the background engine the app writes it down — '
        'where a backup was due at all', () async {
      await switchOn(client.db, backup: false);
      await sim.sync(client);
      final platform = FakeReportPlatform();
      final container = app(client.database, platform);

      // The automatic backup is off here: nothing was due.
      await afterBackgroundDailyJob(container);
      expect(await mark(), 0);

      // On, with unsent work: the engine made the backup.
      await switchOn(client.db);
      container.invalidate(autoBackupSettingsProvider);
      await sell(client);
      await afterBackgroundDailyJob(container);
      expect(await mark(), 0);

      // …and the sale was acknowledged in the moments since: the backup of
      // this run WAS made (the engine's status says so) — nothing left out.
      await sim.sync(client);
      platform.status = DebtReportStatus(
        lastAttemptAt: DateTime.now(),
        lastSuccessAt: DateTime.now(),
        outcome: ReportOutcome.ok,
        lastBackupAt: DateTime.now(),
      ).toJson();
      await afterBackgroundDailyJob(container);
      expect(await mark(), 0);

      // The next night, everything acknowledged: the engine left it out
      // (its last backup is yesterday's).
      platform.status = DebtReportStatus(
        lastBackupAt: DateTime.now().subtract(const Duration(days: 1)),
      ).toJson();
      await afterBackgroundDailyJob(container);
      expect(await mark(), 1);
      expect(await handoverLines(client.db), 1);
      await sim.sync(client);
      await afterBackgroundDailyJob(container);
      expect(await handoverLines(client.db), 1);

      // The main device never hands anything over.
      await switchOn(sim.hub.db);
      await afterBackgroundDailyJob(app(sim.hub.database, FakeReportPlatform()));
      expect(await handoverLines(sim.hub.db), 1, reason: 'the client\'s line');
      expect(
        await SyncStore(sim.hub.db).readInt(SyncStore.backupHandedOver),
        0,
      );
    });
  });

  group('the plan of the run and the app start', () {
    final since = DateTime.now().subtract(const Duration(days: 3));

    test('a client with the report and the summary on, the backup off: no '
        'plan — a run planned before it joined is dropped', () async {
      await switchOn(client.db, backup: false, since: since);
      final platform = FakeReportPlatform();
      final container = app(client.database, platform);

      expect(await dailyJobPlan(container), isNull);
      await debtReportOnAppStart(container);
      expect(platform.schedules, isEmpty);
      expect(platform.cancels, 1);
      expect(platform.folders, isEmpty);
      expect(platform.notices, isEmpty);
      // Not because anything was switched off.
      expect(await switches(client.db), {
        ...allOn,
        SettingsKeys.backupAutoEnabled: '0',
      });
    });

    test('the same switches on the main device: planned', () async {
      await switchOn(sim.hub.db, backup: false, since: since);
      final container = app(sim.hub.database, FakeReportPlatform());
      expect(await dailyJobPlan(container), isNotNull);
    });

    test('a client with the backup on: planned for the backup — and the '
        'start catches up on what the device holds then', () async {
      // Due at midnight, switched on days ago: today's run is owed.
      await switchOn(client.db, since: since, minuteOfDay: 0);
      await sim.sync(client);
      await sell(client);
      final platform = FakeReportPlatform();
      final container = app(client.database, platform);

      final plan = await dailyJobPlan(container);
      expect(plan, isNotNull);
      expect(plan!.minuteOfDay, 0);

      // Unsent work: the catch-up makes the backup — and only the backup.
      await debtReportOnAppStart(container);
      expect(platform.schedules.single.minute, 0);
      expect(platform.folder(null).keys.where(autoBackupFiles.matches),
          hasLength(1));
      expect(platform.folder(null).keys.where(debtReportFiles.matches), isEmpty);
      expect(platform.notices, isEmpty);
      expect(await mark(), 0);
    });

    test('a client with the backup on and nothing unsent: the start leaves '
        'the owed backup out and writes the hand-over down', () async {
      await switchOn(client.db, since: since, minuteOfDay: 0);
      await sim.sync(client);
      final platform = FakeReportPlatform();
      final container = app(client.database, platform);

      await debtReportOnAppStart(container);
      expect(platform.schedules.single.minute, 0, reason: 'still planned');
      expect(platform.folders, isEmpty);
      expect(platform.status, isNull);
      expect(await mark(), 1);
      expect(await handoverLines(client.db), 1);

      // The next start, with the line on the main device: nothing more.
      await sim.sync(client);
      await debtReportOnAppStart(container);
      expect(platform.folders, isEmpty);
      expect(await handoverLines(client.db), 1);
    });
  });

  group('the background engine', () {
    late TestDeveloper developer;
    setUpAll(() async => developer = await TestDeveloper.create());

    Future<_Made> night(Database db) async {
      final platform = FakeReportPlatform();
      final clock = TestClock(DateTime.now());
      final result = await runDailyJobInBackground(
        db: db,
        platform: platform,
        // The engine's own check of the license; it only reads.
        license: testLicenseService(
          db: db,
          keys: keys,
          platform: FakeLicensePlatform(),
          clock: clock,
          developer: developer,
        ),
        stagingDir: () async => Directory(p.join(root.path, 'reports')),
        loadFonts: testReportFonts,
        clock: clock.call,
        backupOutput: backupOutput,
      );
      return _Made(result, platform);
    }

    test('a run planned before the device joined does nothing after it — '
        'and makes everything again once the device has left', () async {
      await switchOn(client.db);
      await sim.sync(client);
      final before = await footprint(client.db);

      // A client, everything acknowledged.
      final idle = await night(client.db);
      expect(idle.result.skipped, isTrue);
      expect(idle.result.backupHandedOver, isTrue);
      expect(idle.nothing, isTrue);
      expect(await footprint(client.db), before, reason: 'it only reads');

      // A client with a sale the main device has not received.
      await sell(client);
      final busy = await night(client.db);
      expect(busy.backup, isTrue);
      expect(busy.report, isFalse);
      expect(busy.summary, isFalse);

      // The same phone, the same switches, on its own again.
      await sim.sync(client);
      await DeviceRepository(client.db).leaveShop();
      final alone = await night(client.db);
      expect(alone.report, isTrue);
      expect(alone.summary, isTrue);
      expect(alone.backup, isTrue);
    });
  });

  group('leaving the shop', () {
    test('the device is on its own switches again, as they were — and the '
        'mark of the hand-over is gone', () async {
      await switchOn(client.db);
      await sell(client);
      await sim.sync(client);
      expect(await BackupHandover(client.db).record(), isTrue);
      await sim.sync(client);
      expect(await mark(), 1);
      expect((await run(client.db)).nothing, isTrue);
      expect(await switches(client.db), allOn);

      await DeviceRepository(client.db).leaveShop();

      expect((await DeviceJobs.read(client.db)).role, DeviceRole.standalone);
      expect(await switches(client.db), allOn, reason: 'never overwritten');
      expect(await mark(), 0);
      final made = await run(client.db);
      expect(made.result.outcome, ReportOutcome.ok);
      expect(made.report, isTrue);
      expect(made.summary, isTrue);
      expect(made.backup, isTrue);
      expect(made.result.backupHandedOver, isFalse);

      // …and the plan is the device's own again.
      final container = app(client.database, FakeReportPlatform());
      expect(await dailyJobPlan(container), isNotNull);
    });
  });

  group('"No backup for 7 days"', () {
    test('not said on a client that holds nothing unsent; said while it '
        'does, and on the main device', () async {
      await sell(client);
      await sim.sync(client);
      // Everything is on the main device, whose backup covers the shop.
      expect(
        await app(client.database, FakeReportPlatform())
            .read(backupReminderProvider.future),
        isFalse,
      );

      // A sale only this device holds, and no backup of it anywhere.
      await sell(client);
      expect(
        await app(client.database, FakeReportPlatform())
            .read(backupReminderProvider.future),
        isTrue,
      );

      // The main device has the shop's data and never made a backup.
      expect(
        await app(sim.hub.database, FakeReportPlatform())
            .read(backupReminderProvider.future),
        isTrue,
      );
    });
  });
}
