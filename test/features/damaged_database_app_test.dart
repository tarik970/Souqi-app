import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/app_root.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/backup/backup_crypto.dart';
import 'package:souqi/core/backup/backup_file.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/backup/backup_service.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/database_health.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/features/backup/backup_actions.dart'
    show BackupBusyException;
import 'package:souqi/features/debts/report/report_providers.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/startup/damaged_database_app.dart';
import 'package:souqi/features/startup/database_guard.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/licensing/license_test_kit.dart';
import '../data/db_test_utils.dart';
import 'invoice_test_utils.dart';
import 'report_test_utils.dart';

/// THE SCREEN OF A DAMAGED DATABASE, AND THE WAY BACK FROM IT (app 1.4.5).
///
/// Everything is the real thing: the shop is a database FILE made by the
/// app's own `AppDatabase.open`, the backup is made by `BackupService`, the
/// file is damaged the ways a phone damages one, found by
/// `DatabaseHealth.checkAtStart` — and then the owner's buttons are tapped:
/// `DamagedDatabaseApp` on the real `DamagedDatabaseFlow`. Only the phone
/// is a stand-in (the file picker, the share sheet, the Keystore).
///
/// A restore ends with THE APP ON SCREEN — `SouqiRoot` on the restored
/// database, started by `AppStart.load` as `main` starts it.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  /// Fast for the tests; the app uses `backupKdfIterations`.
  const iterations = 1000;
  const password = 'souq-2026';

  late Directory root;
  late String dir;
  late String path;
  late InMemoryKeyStore keys;
  late FakeLicensePlatform phone;
  late FakeReportPlatform jobs;
  late BackupService backups;
  late String backupPath;
  late int tableRootPage;
  late int pageSize;

  /// What the flow was asked to do.
  AppDatabase? opened;
  AppStart? start;
  AppRestartNotice? startNotice;
  var starts = 0;
  var startAgains = 0;
  var shares = 0;
  var shareOpens = true;
  String? picked;

  Future<void> settle(WidgetTester tester, [int rounds = 12]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    await tester.pump();
  }

  /// Pumps until [done] — for work whose length is the database's.
  Future<void> until(
    WidgetTester tester,
    bool Function() done, {
    required String what,
  }) async {
    final watch = Stopwatch()..start();
    while (!done()) {
      if (watch.elapsed > const Duration(seconds: 90)) {
        fail('never happened: $what');
      }
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
    }
    await settle(tester);
  }

  Future<T> db<T extends Object>(
    WidgetTester tester,
    Future<T> Function() action,
  ) async {
    final result = await tester.runAsync(
      () => action().timeout(const Duration(seconds: 60)),
    );
    if (result == null) throw StateError('runAsync returned no result');
    return result;
  }

  void window(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 4800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  DatabaseHealth health() => DatabaseHealth(
        dbPath: path,
        factory: databaseFactoryFfi,
        clock: () => DateTime(2026, 12, 13, 10),
      );

  DamagedDatabaseFlow flow() => DamagedDatabaseFlow(
        health: health(),
        backups: backups,
        openDatabase: () =>
            AppDatabase.open(factory: databaseFactoryFfi, path: path),
        // What `main` does, with the phone of the tests.
        startApp: (database, notice) async {
          opened = database;
          startNotice = notice;
          start = await AppStart.load(database, keys: keys, platform: phone);
          starts++;
        },
        startAgain: () async => startAgains++,
        pickBackup: () async => picked,
        jobs: jobs,
        shareLog: () async {
          shares++;
          return shareOpens;
        },
      );

  Uint8List bytes([String? of]) => File(of ?? path).readAsBytesSync();

  bool shown(String key) => find.byKey(ValueKey(key)).evaluate().isNotEmpty;

  String textOf(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(ValueKey(key))).data!;

  Future<int> count(String table, [String? file]) async {
    final db = await databaseFactoryFfi.openDatabase(
      file ?? path,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    try {
      return (await db.rawQuery('SELECT COUNT(*) AS n FROM $table'))
          .single['n']! as int;
    } finally {
      await db.close();
    }
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('souqi-damaged-');
    dir = p.join(root.path, 'databases');
    await Directory(dir).create(recursive: true);
    path = p.join(dir, AppDatabase.fileName);
    keys = InMemoryKeyStore();
    phone = FakeLicensePlatform();
    jobs = FakeReportPlatform();
    backups = BackupService(
      factory: databaseFactoryFfi,
      keys: keys,
      workDir: () async => Directory(p.join(root.path, 'work')),
    );
    opened = null;
    start = null;
    startNotice = null;
    starts = 0;
    startAgains = 0;
    shares = 0;
    shareOpens = true;

    // A shop of its own: a name, products, a customer and three sales…
    final shop = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
    final settings = SettingsRepository(shop.db);
    await settings.setString(SettingsKeys.appLanguage, 'en');
    await settings.setString(SettingsKeys.shopName, 'Al Noor Market');
    await settings.setString(SettingsKeys.setupDone, '1');
    await insertProduct(shop.db, name: 'Real Sugar');
    await insertCustomer(shop.db, name: 'Real Ahmad');
    for (var no = 1; no <= 3; no++) {
      await insertInvoice(shop.db, invoiceNo: no);
    }
    // …backed up…
    final created = await backups.create(
      shop.db,
      key: await newBackupKey(password, iterations: iterations),
      appVersion: '1.4.5+13',
      outPath: p.join(root.path, 'out', 'shop.$backupExtension'),
    );
    backupPath = created.path;
    picked = p.join(root.path, 'picked.$backupExtension');
    await File(backupPath).copy(picked!);
    // …and then two more sales, and enough rows for a table of many pages.
    await insertInvoice(shop.db, invoiceNo: 4);
    await insertInvoice(shop.db, invoiceNo: 5);
    await shop.db.transaction((txn) async {
      for (var i = 0; i < 400; i++) {
        await insertProduct(txn, name: 'Shelf item $i with a long name');
      }
    });
    tableRootPage = (await shop.db.rawQuery(
      "SELECT rootpage FROM sqlite_master WHERE name = 'products'",
    ))
        .single['rootpage']! as int;
    pageSize = (await shop.db.rawQuery('PRAGMA page_size'))
        .single
        .values
        .single! as int;
    await shop.close();
    // The app was killed with the shop on the screen.
    await health().noteOpened(role: 'S', hadData: true);
  });

  tearDown(() async {
    FeatureGate.reset();
    RegionFormats.reset();
    try {
      await opened?.close();
    } on Object {
      // Closed by the test already.
    }
    try {
      root.deleteSync(recursive: true);
    } on Object {
      // A file still held on this platform: the temp folder is swept later.
    }
  });

  // ---- The ways the file is damaged --------------------------------------

  void breakHeader() {
    final content = bytes();
    content.setRange(0, 16, List.filled(16, 0x5a));
    File(path).writeAsBytesSync(content, flush: true);
  }

  void cutInTheMiddle() {
    final content = bytes();
    final keep = (content.length ~/ pageSize ~/ 2) * pageSize + pageSize ~/ 3;
    File(path).writeAsBytesSync(content.sublist(0, keep), flush: true);
  }

  void breakATablePage() {
    final content = bytes();
    final at = (tableRootPage - 1) * pageSize;
    expect(at, greaterThan(pageSize));
    for (var i = 0; i < pageSize; i++) {
      content[at + i] = (i * 31 + 7) & 0xff;
    }
    File(path).writeAsBytesSync(content, flush: true);
  }

  /// The check of an app start, and the screen it leads to.
  Future<DatabaseTrouble> startOnDamage(
    WidgetTester tester, {
    Locale? locale = const Locale('en'),
  }) async {
    final trouble = await tester.runAsync(() => health().checkAtStart());
    expect(trouble, isNotNull, reason: 'the damage was not found');
    window(tester);
    await tester.pumpWidget(
      DamagedDatabaseApp(
        key: UniqueKey(),
        trouble: trouble!,
        flow: flow(),
        locale: locale,
      ),
    );
    await settle(tester);
    return trouble;
  }

  Future<void> showTrouble(
    WidgetTester tester,
    DatabaseTrouble trouble, {
    Locale? locale = const Locale('en'),
  }) async {
    window(tester);
    await tester.pumpWidget(
      DamagedDatabaseApp(
        key: UniqueKey(),
        trouble: trouble,
        flow: flow(),
        locale: locale,
      ),
    );
    await settle(tester);
  }

  /// The app itself, started by the flow, on screen.
  Future<void> showTheApp(WidgetTester tester) async {
    expect(start, isNotNull, reason: 'the flow did not start the app');
    await tester.pumpWidget(
      SouqiRoot(
        key: UniqueKey(),
        start: start!,
        notice: startNotice,
        demoFactory: databaseFactoryFfi,
        testOverrides: [
          platformBridgeProvider.overrideWithValue(FakeNativeBridge()),
          reportPlatformProvider.overrideWithValue(jobs),
          secretKeyStoreProvider.overrideWithValue(keys),
        ],
      ),
    );
    await settle(tester, 30);
  }

  Future<void> takeDown(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester, 30);
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final target = find.byKey(ValueKey(key));
    await tester.ensureVisible(target);
    await tester.pump();
    await tester.tap(target);
    await tester.pump();
  }

  /// "Restore a backup", the password, and the wait for the restore.
  Future<void> restoreThroughTheScreen(WidgetTester tester) async {
    await tapKey(tester, 'damaged-restore');
    await until(
      tester,
      () => shown('backup-unlock-dialog'),
      what: 'the backup is read and its password asked for',
    );
    await tester.enterText(
      find.byKey(const ValueKey('backup-unlock-password')),
      password,
    );
    await tester.tap(find.byKey(const ValueKey('backup-unlock-ok')));
    await until(tester, () => starts == 1, what: 'the app is started');
  }

  final damages = <String, void Function()>{
    'a broken header': breakHeader,
    'a file cut short in the middle': cutInTheMiddle,
    'a damaged page inside a table': breakATablePage,
  };

  group('found at the start, set aside, shown — and the shop restored', () {
    for (final MapEntry(key: name, value: damage) in damages.entries) {
      testWidgets('$name: the screen instead of the app, the file kept as it '
          'is, and a restore of a real backup brings the shop back',
          (tester) async {
        final l10n = await AppLocalizations.delegate.load(const Locale('en'));
        damage();
        final damaged = bytes();

        final trouble = await startOnDamage(tester);

        // Set aside: the same bytes under another name, nothing under the
        // database's own.
        final kept = p.join(dir, trouble.keptAs);
        expect(File(path).existsSync(), isFalse);
        expect(bytes(kept), damaged);
        // The screen says so, and offers the four ways on.
        expect(textOf(tester, 'damaged-title'), l10n.grdDamagedTitle);
        expect(textOf(tester, 'damaged-body'), l10n.grdDamagedBody);
        expect(textOf(tester, 'damaged-kept'), contains(trouble.keptAs!));
        expect(textOf(tester, 'damaged-reason'), contains(trouble.reason));
        expect(shown('damaged-device-note'), isFalse,
            reason: 'a phone on its own has nothing to be told about a shop');
        for (final button in [
          'damaged-restore',
          'damaged-retry',
          'damaged-share-log',
          'damaged-start-empty',
        ]) {
          expect(shown(button), isTrue, reason: button);
        }
        expect(find.text(l10n.grdDamagedRestore), findsOneWidget);
        expect(find.text(l10n.retry), findsOneWidget);
        expect(find.text(l10n.errorLogShare), findsOneWidget);
        expect(find.text(l10n.grdDamagedStartEmpty), findsOneWidget);
        expect(find.byType(HomeScreen), findsNothing);

        await restoreThroughTheScreen(tester);

        // The app starts on the restored shop, and says how it went.
        expect(startNotice, AppRestartNotice.restored);
        expect(jobs.locked, isFalse, reason: 'the run lock was given back');
        await showTheApp(tester);
        await until(
          tester,
          () => find.byType(HomeScreen).evaluate().isNotEmpty,
          what: 'the home screen of the restored shop',
        );
        await until(
          tester,
          () => shown('restart-notice'),
          what: '"Backup restored" is said',
        );
        expect(find.text(l10n.restoreDoneTitle), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('restart-notice-ok')));
        await settle(tester, 30);
        expect(tester.takeException(), isNull);
        await takeDown(tester);
        await tester.runAsync(() => opened!.close());

        // The shop as it was when the backup was made…
        expect(await db(tester, () => count('invoices')), 3);
        expect(await db(tester, () => count('products')), 1);
        expect(await db(tester, () => count('customers')), 1);
        // …the damaged file still kept, byte for byte…
        expect(bytes(kept), damaged);
        // …and the next start is an ordinary one.
        final next = await tester.runAsync(() async {
          final h = health();
          return (
            pending: await h.pending(),
            trouble: await h.checkAtStart(),
            background: await h.safeForBackground(),
          );
        });
        expect(next!.pending, isFalse);
        expect(next.trouble, isNull);
        expect(next.background, isTrue);
      });
    }
  });

  group('"Restore a backup" that does not come to a restore', () {
    testWidgets('a file that is no backup, a wrong password and a cancelled '
        'picker change nothing: no database is made, the screen stays',
        (tester) async {
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      breakHeader();
      final damaged = bytes();
      final trouble = await startOnDamage(tester);
      final kept = p.join(dir, trouble.keptAs);

      // Nothing picked.
      final real = picked;
      picked = null;
      await tapKey(tester, 'damaged-restore');
      await settle(tester);
      expect(shown('backup-unlock-dialog'), isFalse);

      // Not a backup.
      picked = p.join(root.path, 'holiday.jpg');
      File(picked!).writeAsBytesSync(List.generate(5000, (i) => i & 0xff));
      await tapKey(tester, 'damaged-restore');
      await until(
        tester,
        () => find.text(l10n.restoreCorruptTitle).evaluate().isNotEmpty,
        what: '"not a backup" is said',
      );
      await tester.tap(find.text(l10n.done));
      await settle(tester, 30);

      // The right file, the wrong password — and then "Cancel".
      picked = real;
      await tapKey(tester, 'damaged-restore');
      await until(
        tester,
        () => shown('backup-unlock-dialog'),
        what: 'the password is asked for',
      );
      await tester.enterText(
        find.byKey(const ValueKey('backup-unlock-password')),
        'not-the-password',
      );
      await tester.tap(find.byKey(const ValueKey('backup-unlock-ok')));
      await until(
        tester,
        () => find.text(l10n.backupWrongPassword).evaluate().isNotEmpty,
        what: 'the wrong password is refused',
      );
      await tester.tap(find.text(l10n.cancel));
      await settle(tester, 30);

      expect(starts, 0);
      expect(shown('damaged-title'), isTrue);
      expect(
        tester
            .widget<ButtonStyleButton>(
              find.byKey(const ValueKey('damaged-restore')),
            )
            .enabled,
        isTrue,
        reason: 'the screen is not left busy',
      );
      expect(File(path).existsSync(), isFalse,
          reason: 'a database is made only when a backup goes into it');
      expect(bytes(kept), damaged);
      expect(await db(tester, () => health().pending()), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('while the daily job runs the restore waits its turn: said, '
        'and nothing is touched', (tester) async {
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      breakHeader();
      await startOnDamage(tester);
      jobs.locked = true;

      await tapKey(tester, 'damaged-restore');
      await until(
        tester,
        () => shown('backup-unlock-dialog'),
        what: 'the password is asked for',
      );
      await tester.enterText(
        find.byKey(const ValueKey('backup-unlock-password')),
        password,
      );
      await tester.tap(find.byKey(const ValueKey('backup-unlock-ok')));
      await until(
        tester,
        () => find.text(l10n.restoreBusy).evaluate().isNotEmpty,
        what: '"try again in a moment" is said',
      );

      expect(starts, 0);
      expect(File(path).existsSync(), isFalse);
      expect(jobs.locked, isTrue, reason: 'the job\'s own lock is not taken');
      expect(await db(tester, () => health().pending()), isTrue);
      // The snack bar's own timer.
      await tester.pump(const Duration(seconds: 10));
      await settle(tester);
    });
  });

  group('"Try again"', () {
    testWidgets('a file that is still damaged: said on the screen, nothing '
        'started, nothing moved', (tester) async {
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      breakATablePage();
      final damaged = bytes();
      final trouble = await startOnDamage(tester);
      expect(shown('damaged-still'), isFalse);
      expect(find.text(l10n.grdDamagedRetryHint), findsOneWidget);

      await tapKey(tester, 'damaged-retry');
      await until(
        tester,
        () => shown('damaged-still'),
        what: '"still damaged" is said',
      );

      expect(textOf(tester, 'damaged-still'), l10n.grdDamagedStill);
      expect(startAgains, 0);
      expect(File(path).existsSync(), isFalse);
      expect(bytes(p.join(dir, trouble.keptAs)), damaged);
    });

    testWidgets('a file that is sound after all goes back to its place and '
        'the app\'s start runs again', (tester) async {
      final sound = bytes();
      // Set aside by a start that could not read it for a moment.
      const kept = 'souqi.damaged-20261212-080000.db';
      File(path).renameSync(p.join(dir, kept));
      File(p.join(dir, 'souqi.damaged.json')).writeAsStringSync(
        '{"v":1,"state":"aside","reason":"open: disk I/O error","role":"S",'
        '"at":1,"moves":[["souqi.db","$kept"]]}',
      );
      final trouble = await startOnDamage(tester);
      expect(trouble.keptAs, kept);

      await tapKey(tester, 'damaged-retry');
      await until(tester, () => startAgains == 1, what: 'the start is run');

      expect(bytes(), sound);
      expect(File(p.join(dir, kept)).existsSync(), isFalse);
      expect(await db(tester, () => health().pending()), isFalse);
      expect(await db(tester, () => count('invoices')), 5);
    });
  });

  group('"Share error log"', () {
    testWidgets('hands the log to the share sheet, and says so when that '
        'does not open', (tester) async {
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      breakHeader();
      await startOnDamage(tester);

      await tapKey(tester, 'damaged-share-log');
      await settle(tester);
      expect(shares, 1);
      expect(find.text(l10n.errorLogShareFailed), findsNothing);

      shareOpens = false;
      await tapKey(tester, 'damaged-share-log');
      await settle(tester);
      expect(shares, 2);
      expect(find.text(l10n.errorLogShareFailed), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
      await settle(tester);
    });
  });

  group('"Start with an empty shop"', () {
    testWidgets('does nothing without the second confirmation and its tick; '
        'with it the app starts as on a new phone, and the damaged file '
        'stays kept', (tester) async {
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      breakHeader();
      final damaged = bytes();
      final trouble = await startOnDamage(tester);
      final kept = p.join(dir, trouble.keptAs);
      bool canConfirm() => tester
          .widget<ButtonStyleButton>(
            find.byKey(const ValueKey('start-empty-confirm')),
          )
          .enabled;

      // The first tap only asks.
      await tapKey(tester, 'damaged-start-empty');
      await settle(tester, 30);
      expect(shown('start-empty-dialog'), isTrue);
      expect(find.text(l10n.grdStartEmptyText), findsOneWidget);
      expect(canConfirm(), isFalse, reason: 'not without the tick');
      await tester.tap(
        find.byKey(const ValueKey('start-empty-confirm')),
        warnIfMissed: false,
      );
      await settle(tester);
      expect(shown('start-empty-dialog'), isTrue);
      expect(starts, 0);

      // "Cancel" — and nothing happened.
      await tester.tap(find.text(l10n.cancel));
      await settle(tester, 30);
      expect(shown('start-empty-dialog'), isFalse);
      expect(starts, 0);
      expect(File(path).existsSync(), isFalse);

      // Asked again, the tick is not remembered.
      await tapKey(tester, 'damaged-start-empty');
      await settle(tester, 30);
      expect(canConfirm(), isFalse);
      await tester.tap(find.byKey(const ValueKey('start-empty-check')));
      await settle(tester);
      expect(canConfirm(), isTrue);
      await tester.tap(find.byKey(const ValueKey('start-empty-confirm')));
      await until(tester, () => starts == 1, what: 'the app is started');

      expect(startNotice, isNull);
      expect(start!.setupDone, isFalse, reason: 'a new shop: its setup first');
      await takeDown(tester);
      await tester.runAsync(() => opened!.close());
      expect(await db(tester, () => count('invoices')), 0);
      expect(await db(tester, () => count('products')), 0);
      expect(bytes(kept), damaged, reason: 'the damaged file is still kept');
      expect(await db(tester, () => health().pending()), isFalse);
      expect(await db(tester, () async => await health().checkAtStart() == null),
          isTrue);
    });
  });

  group('what the screen says, and to whom', () {
    DatabaseTrouble troubleOf(String role, {bool lost = false}) =>
        DatabaseTrouble(
          lost: lost,
          reason: 'header: the file does not begin as an SQLite database',
          role: role,
          atMs: 1,
          keptAs: lost ? null : 'souqi.damaged-20261213-100000.db',
        );

    testWidgets('a counter is told where its unsent sales are and how it '
        'comes back to its shop; the main device, how the shop goes on',
        (tester) async {
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));

      await showTrouble(tester, troubleOf('C'));
      expect(textOf(tester, 'damaged-device-note'), l10n.grdDamagedCounterNote);

      await showTrouble(tester, troubleOf('H'));
      expect(textOf(tester, 'damaged-device-note'), l10n.grdDamagedMainNote);

      await showTrouble(tester, troubleOf('S'));
      expect(shown('damaged-device-note'), isFalse);
      await showTrouble(tester, troubleOf(''));
      expect(shown('damaged-device-note'), isFalse);
      // The same four ways on, whatever the device was.
      for (final role in ['C', 'H']) {
        await showTrouble(tester, troubleOf(role));
        for (final button in [
          'damaged-restore',
          'damaged-retry',
          'damaged-share-log',
          'damaged-start-empty',
        ]) {
          expect(shown(button), isTrue, reason: '$role $button');
        }
      }
    });

    testWidgets('a file that is gone is called gone, and no kept file is '
        'promised', (tester) async {
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      await showTrouble(tester, troubleOf('S', lost: true));
      expect(textOf(tester, 'damaged-title'), l10n.grdLostTitle);
      expect(textOf(tester, 'damaged-body'), l10n.grdLostBody);
      expect(shown('damaged-kept'), isFalse);
      expect(shown('damaged-restore'), isTrue);
      expect(shown('damaged-start-empty'), isTrue);
    });

    testWidgets('in the phone\'s language — Arabic, English or Turkish — and '
        'in Arabic on a phone in any other (the saved language is in the '
        'file that cannot be read)', (tester) async {
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      for (final (phoneLanguage, shownIn) in [
        ('ar', 'ar'),
        ('en', 'en'),
        ('tr', 'tr'),
        ('de', 'ar'),
      ]) {
        tester.platformDispatcher.localeTestValue = Locale(phoneLanguage);
        await showTrouble(tester, troubleOf('C'), locale: null);
        final l10n = await AppLocalizations.delegate.load(Locale(shownIn));
        expect(textOf(tester, 'damaged-title'), l10n.grdDamagedTitle,
            reason: phoneLanguage);
        expect(
          textOf(tester, 'damaged-device-note'),
          l10n.grdDamagedCounterNote,
          reason: phoneLanguage,
        );
        expect(find.text(l10n.grdDamagedRestore), findsOneWidget);
        expect(
          Directionality.of(tester.element(find.byType(DamagedDatabaseScreen))),
          shownIn == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
      }
    });
  });

  group('what the running app writes down for the next start', () {
    testWidgets('what the device is, that it holds a shop, and whether it is '
        'on the screen — the main device of a shop stays "in use" in the '
        'background', (tester) async {
      final h = health();
      late DatabaseGuard guard;
      Future<HealthNote> noteAfter(void Function() happens) async =>
          (await tester.runAsync(() async {
            happens();
            await guard.settled();
            return h.readNote();
          }))!;
      void lifecycle(List<AppLifecycleState> states) {
        for (final state in states) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
      }

      const leaving = [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ];
      const coming = [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ];
      final appDb = (await tester.runAsync(
        () => AppDatabase.open(factory: databaseFactoryFfi, path: path),
      ))!;
      opened = appDb;
      guard = DatabaseGuard.install(h);
      addTearDown(() {
        WidgetsBinding.instance.removeObserver(guard);
        DatabaseGuard.instance = null;
        lifecycle([AppLifecycleState.resumed]);
      });
      await tester.runAsync(() => h.noteInUse(false));

      // The start: the database is open, the app on the screen.
      var note = await noteAfter(() => guard.opened(appDb));
      expect(note.role, 'S');
      expect(note.hadData, isTrue);
      expect(note.inUse, isTrue);

      // Only a system dialog over it: still on the screen.
      note = await noteAfter(() => lifecycle([AppLifecycleState.inactive]));
      expect(note.inUse, isTrue);
      // To the background: left as it should be.
      note = await noteAfter(
        () => lifecycle([AppLifecycleState.hidden, AppLifecycleState.paused]),
      );
      expect(note.inUse, isFalse);
      note = await noteAfter(() => lifecycle(coming));
      expect(note.inUse, isTrue);

      // The same phone as the main device of a shop: after the start-over
      // that made it one, the background is "in use" too.
      await tester.runAsync(() async {
        await SyncRepository(appDb.db).ensureIdentity();
        await appDb.db.update(
          'local_state',
          {
            'role': DeviceRole.hub.db,
            'shop_id': Uint8List.fromList(List<int>.filled(16, 9)),
            'device_no': 0,
          },
          where: 'id = 1',
        );
      });
      note = await noteAfter(() => guard.opened(appDb));
      expect(note.role, 'H');
      note = await noteAfter(() => lifecycle(leaving));
      expect(note.inUse, isTrue);
      note = await noteAfter(() => lifecycle(coming));
      expect(note.inUse, isTrue);
    });
  });

  group('the flow itself', () {
    test('a backup made on a MAIN DEVICE, restored from this screen, makes '
        'a phone on its own — no second main device of the shop', () async {
      // The shop's file becomes a main device's, and is backed up as one.
      final shop = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      await SyncRepository(shop.db).ensureIdentity();
      await shop.db.update(
        'local_state',
        {
          'role': DeviceRole.hub.db,
          'shop_id': Uint8List.fromList(List<int>.filled(16, 9)),
          'device_no': 0,
        },
        where: 'id = 1',
      );
      expect(await SyncRepository(shop.db).role(), DeviceRole.hub);
      final created = await backups.create(
        shop.db,
        key: await newBackupKey(password, iterations: iterations),
        appVersion: '1.4.5+13',
        outPath: p.join(root.path, 'out', 'main.$backupExtension'),
      );
      await shop.close();
      await health().noteOpened(role: 'H', hadData: true);
      breakHeader();
      final damaged = bytes();
      final trouble = await health().checkAtStart();
      expect(trouble!.role, 'H');

      final unlocked =
          await backups.unlock(await backups.inspect(created.path), password);
      await flow().restore(unlocked);

      expect(starts, 1);
      expect(await SyncRepository(opened!.db).role(), DeviceRole.standalone);
      expect(
        (await opened!.db.rawQuery('SELECT COUNT(*) AS n FROM invoices'))
            .single['n'],
        5,
      );
      expect(bytes(p.join(dir, trouble.keptAs)), damaged);
      expect(await health().pending(), isFalse);
    });

    test('a restore that is refused leaves nothing behind but an empty '
        'database, which the next choice uses; the damaged file is kept '
        'through all of it', () async {
      breakHeader();
      final damaged = bytes();
      final trouble = await health().checkAtStart();
      final kept = p.join(dir, trouble!.keptAs);
      final f = flow();

      // The daily job holds the run lock.
      jobs.locked = true;
      final first =
          await backups.unlock(await backups.inspect(backupPath), password);
      await expectLater(
        f.restore(first),
        throwsA(isA<BackupBusyException>()),
      );
      expect(File(path).existsSync(), isFalse);
      jobs.locked = false;

      // A backup whose database is not what its manifest says.
      final tampered =
          await backups.unlock(await backups.inspect(backupPath), password);
      final inside = tampered.extracted.database;
      final content = inside.readAsBytesSync();
      content.setRange(0, 16, List.filled(16, 0x5a));
      inside.writeAsBytesSync(content, flush: true);
      await expectLater(f.restore(tampered), throwsA(anything));
      expect(starts, 0);
      expect(jobs.locked, isFalse);
      expect(await health().pending(), isTrue,
          reason: 'still undecided: the screen comes again at the next start');
      expect((await health().checkAtStart())!.keptAs, trouble.keptAs);
      expect(bytes(kept), damaged);

      // The owner picks the real backup: it goes into that empty database.
      final good =
          await backups.unlock(await backups.inspect(backupPath), password);
      await f.restore(good);
      expect(starts, 1);
      expect(startNotice, AppRestartNotice.restored);
      expect(
        (await opened!.db.rawQuery('SELECT COUNT(*) AS n FROM invoices'))
            .single['n'],
        3,
      );
      expect(bytes(kept), damaged);
      expect(await health().pending(), isFalse);
    });
  });
}
