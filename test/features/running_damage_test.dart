import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/app_root.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/backup/backup_service.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/damage_watch.dart';
import 'package:souqi/data/db/database_health.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/features/debts/report/report_providers.dart';
import 'package:souqi/features/debts/report/report_settings.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/startup/damaged_database_app.dart';
import 'package:souqi/features/startup/database_guard.dart';
import 'package:souqi/features/startup/running_damage.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/licensing/license_test_kit.dart';
import '../data/db_test_utils.dart';
import 'invoice_test_utils.dart';
import 'report_test_utils.dart';

/// THE DATABASE TURNS OUT DAMAGED WHILE THE APP RUNS: the recovery screen of
/// a start, with the file set aside — wired as `main` wires it
/// (`DamageWatch` → `RunningDamage` → `DamagedDatabaseApp`), on real files.
/// Only the phone is a stand-in.
void main() {
  setUpAll(sqfliteFfiInit);

  late Directory root;
  late String path;
  late DatabaseHealth health;
  late FakeReportPlatform jobs;
  late AppDatabase shop;
  late RunningDamage running;
  late List<String> steps;
  DatabaseTrouble? shown;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('souqi-running-');
    path = p.join(root.path, AppDatabase.fileName);
    health = DatabaseHealth(dbPath: path, factory: databaseFactoryFfi);
    jobs = FakeReportPlatform();
    steps = [];
    shown = null;
    running = RunningDamage(
      leaveApp: () async => steps.add('left'),
      showTrouble: (_, trouble) {
        steps.add('shown');
        shown = trouble;
      },
      startAgain: () async => steps.add('again'),
      jobs: jobs,
      lockPause: const Duration(milliseconds: 5),
    );
    DamageWatch.onDamage = running.heard;
    shop = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
    final settings = SettingsRepository(shop.db);
    await settings.setString(SettingsKeys.appLanguage, 'en');
    await settings.setString(SettingsKeys.setupDone, '1');
    await shop.db.transaction((txn) async {
      for (var i = 0; i < 400; i++) {
        await insertProduct(txn, name: 'Shelf item $i with a long name');
      }
    });
    DatabaseGuard.install(health).opened(shop);
    await DatabaseGuard.instance!.settled();
  });

  tearDown(() async {
    DamageWatch.onDamage = null;
    final guard = DatabaseGuard.instance;
    if (guard != null) WidgetsBinding.instance.removeObserver(guard);
    DatabaseGuard.instance = null;
    FeatureGate.reset();
    RegionFormats.reset();
    try {
      await shop.close();
    } on Object {
      // Closed by the app.
    }
    try {
      root.deleteSync(recursive: true);
    } on Object {
      // A file still held on this platform.
    }
  });

  Future<void> meetTheDamage() => expectLater(
        shop.db.rawQuery('SELECT name FROM products'),
        throwsA(predicate(saysDatabaseIsDamaged)),
      );

  test('the app leaves the screen, the file is set aside as it is, and the '
      'recovery screen is shown — once, however many statements fail',
      () async {
    await damageTableUnder(shop.db, path, 'products');
    final damaged = File(path).readAsBytesSync();
    await Future.wait([meetTheDamage(), meetTheDamage(), meetTheDamage()]);
    await running.work;

    expect(steps, ['left', 'shown']);
    expect(shop.db.isOpen, isFalse);
    expect(shown!.lost, isFalse);
    expect(shown!.role, 'S');
    expect(File(path).existsSync(), isFalse);
    expect(
      File(p.join(root.path, shown!.keptAs)).readAsBytesSync(),
      damaged,
    );
    expect(jobs.locked, isFalse, reason: 'the run lock was given back');
    // Killed right here, the next start shows the same file.
    final next = await DatabaseHealth(dbPath: path, factory: databaseFactoryFfi)
        .checkAtStart();
    expect(next!.keptAs, shown!.keptAs);
  });

  test('while a restore or the nightly job holds the files it waits its turn',
      () async {
    await damageTableUnder(shop.db, path, 'products');
    jobs.locked = true;
    await meetTheDamage();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(steps, isEmpty);
    expect(File(path).existsSync(), isTrue);
    // Already written down: a start would check in full.
    expect((await health.readNote())!.suspect, isTrue);

    jobs.locked = false;
    await running.work;
    expect(steps, ['left', 'shown']);
  });

  test('the damage was in another file: the app goes on, and the next minute '
      'is not spent on looking again', () async {
    running.heard(Exception('database disk image is malformed'));
    await running.work;
    expect(steps, isEmpty);
    expect(jobs.locked, isFalse);
    expect(shop.db.isOpen, isTrue);
    running.heard(Exception('database disk image is malformed'));
    expect(running.work, isNull);
  });

  test('before the app has a database, and after it was closed for good, '
      'nothing is done', () async {
    DatabaseGuard.instance!.database = null;
    running.heard(Exception('database disk image is malformed'));
    expect(running.work, isNull);
  });

  testWidgets('from the running app to the recovery screen, which names the '
      'latest automatic backup', (tester) async {
    tester.view.physicalSize = const Size(1200, 4800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final keys = InMemoryKeyStore();
    jobs.status = DebtReportStatus(
      lastBackupAt: DateTime.now().toUtc(),
      backupLocation: 'Download/Souqi/Reports',
    ).toJson();

    Future<void> until(bool Function() done, String what) async {
      final watch = Stopwatch()..start();
      while (!done()) {
        if (watch.elapsed > const Duration(seconds: 60)) {
          fail('never happened: $what');
        }
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1)),
        );
      }
    }

    final start = (await tester.runAsync(
      () => AppStart.load(shop, keys: keys, platform: FakeLicensePlatform()),
    ))!;
    await tester.pumpWidget(
      SouqiRoot(
        start: start,
        demoFactory: databaseFactoryFfi,
        testOverrides: [
          platformBridgeProvider.overrideWithValue(FakeNativeBridge()),
          reportPlatformProvider.overrideWithValue(jobs),
          secretKeyStoreProvider.overrideWithValue(keys),
        ],
      ),
    );
    await until(
      () => find.byType(HomeScreen).evaluate().isNotEmpty,
      'the home screen',
    );
    // What the app writes once at its start (app 2.0.5) is in the file before
    // that is damaged: a write in the same moment would hide the damage.
    var noted = false;
    while (!noted) {
      await tester.pump(const Duration(milliseconds: 16));
      noted = (await tester.runAsync(
        () async => (await shop.db.query(
          'settings',
          where: 'key = ?',
          whereArgs: [SettingsKeys.alertNotified],
        )).isNotEmpty,
      ))!;
    }

    // As `main` does it, with the tester in place of `runApp`.
    DatabaseTrouble? trouble;
    final left = Completer<void>();
    var leaving = false;
    final wired = RunningDamage(
      leaveApp: () {
        leaving = true;
        return left.future;
      },
      showTrouble: (_, found) => trouble = found,
      startAgain: () async => fail('the file is damaged'),
      jobs: jobs,
    );
    DamageWatch.onDamage = wired.heard;
    await tester.runAsync(() async {
      await damageTableUnder(shop.db, path, 'products');
      await meetTheDamage();
    });
    await until(() => leaving, 'the app is asked off the screen');
    await tester.pumpWidget(const ClosingApp());
    left.complete();
    await until(() => trouble != null, 'the file is set aside');
    await tester.pumpWidget(
      DamagedDatabaseApp(
        key: UniqueKey(),
        trouble: trouble!,
        flow: DamagedDatabaseFlow(
          health: health,
          backups: BackupService(
            factory: databaseFactoryFfi,
            keys: keys,
            workDir: () async => Directory(p.join(root.path, 'work')),
          ),
          openDatabase: () => throw StateError('not in this test'),
          startApp: (_, _) async {},
          startAgain: () async {},
          pickBackup: () async => null,
          jobs: jobs,
        ),
        locale: const Locale('en'),
      ),
    );
    await until(
      () => find
          .byKey(const ValueKey('damaged-latest-backup'))
          .evaluate()
          .isNotEmpty,
      'the latest backup is named',
    );
    expect(find.byKey(const ValueKey('damaged-restore')), findsOneWidget);
    final latest = tester
        .widget<Text>(find.byKey(const ValueKey('damaged-latest-backup')))
        .data!;
    expect(latest, contains('Last daily backup: '));
    expect(latest, contains('Download/Souqi/Reports'));
    expect(tester.takeException(), isNull);
  });
}
