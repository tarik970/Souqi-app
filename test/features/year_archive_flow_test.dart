import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/config/features.dart';
import 'package:souqi/core/backup/archive_file.dart';
import 'package:souqi/core/backup/backup_crypto.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/platform/native_bridge.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/backup/year_archive_service.dart';
import 'package:souqi/data/repositories/archive_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/year_archive_repository.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/backup/backup_providers.dart';
import 'package:souqi/features/customers/customers_providers.dart';
import 'package:souqi/features/debts/report/report_providers.dart';
import 'package:souqi/features/invoice/invoice_actions.dart';
import 'package:souqi/features/invoice/invoice_output.dart';
import 'package:souqi/features/invoice/invoice_preview.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/settings/settings_screen.dart';
import 'package:souqi/features/settings/storage_providers.dart';
import 'package:souqi/features/year_archive/archive_viewer_screen.dart';
import 'package:souqi/features/year_archive/year_archive_providers.dart';
import 'package:souqi/features/year_archive/year_archive_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/correction_test_kit.dart';
import '../data/year_archive_test_kit.dart';
import 'invoice_test_utils.dart';
import 'report_test_utils.dart';

/// "Save to phone" that fails when told to.
class _Bridge extends FakeNativeBridge {
  bool saveFails = false;
  final folders = <String?>[];

  @override
  Future<String> saveToDownloads({
    required String filePath,
    required String fileName,
    required String mimeType,
    String? subfolder,
  }) {
    if (saveFails) {
      throw const OutputException(OutputFailure.storagePermissionDenied);
    }
    folders.add(subfolder);
    return super.saveToDownloads(
      filePath: filePath,
      fileName: fileName,
      mimeType: mimeType,
      subfolder: subfolder,
    );
  }
}

/// An archive service whose written file never reads back.
class _UnreadableService extends YearArchiveService {
  _UnreadableService({required super.factory, required super.workDir});

  @override
  Future<void> verify(CreatedArchiveFile created, {required BackupKey key}) =>
      throw const ArchiveVerifyFailedException('test');
}

/// ARCHIVING A YEAR AND OPENING AN ARCHIVE FILE, on the screens: the steps,
/// the PIN, what is asked before anything is removed, what lands in the
/// database — and the read-only viewer.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  const pin = '2580';
  const password = ArchiveBench.password;
  const fileName = 'souqi-archive-2025.souqi-archive';

  late TestShop shop;
  late ArchiveYears years;
  late _Bridge bridge;
  late FakeReportPlatform platform;
  late Directory root;

  Directory workDir() => Directory(p.join(root.path, 'work'));

  setUp(() async {
    shop = await TestShop.open();
    years = await ArchiveYears.seed(shop);
    // English papers, so the marks read "ARCHIVE" and "COPY".
    await SettingsRepository(shop.db)
        .setString(SettingsKeys.invoiceLanguage, 'en');
    bridge = _Bridge();
    platform = FakeReportPlatform();
    root = await Directory.systemTemp.createTemp('souqi_year_archive_test');
  });
  tearDown(() async {
    FeatureGate.reset();
    await shop.close();
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle for a moment.
    }
  });

  Future<void> settle(WidgetTester tester, [int rounds = 12]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    await tester.pump();
  }

  /// Long enough for a page, a sheet or a dialog to finish sliding in or out.
  Future<void> animated(WidgetTester tester) async {
    await settle(tester, 28);
    for (var i = 0; i < 20 && tester.binding.transientCallbackCount > 0; i++) {
      await settle(tester, 4);
    }
  }

  /// Waits on an effect that takes a variable amount of real time (a key
  /// derived, a file written, a transaction) instead of on a number of
  /// frames.
  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 2000 && !done(); i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(done(), isTrue, reason: 'timed out waiting');
    await settle(tester, 3);
  }

  Future<T> db<T extends Object>(
    WidgetTester tester,
    Future<T> Function() action,
  ) async {
    final result = await tester.runAsync(action);
    if (result == null) throw StateError('runAsync returned no result');
    return result;
  }

  Future<void> setPin(WidgetTester tester) => db(tester, () async {
        await PinRepository(SettingsRepository(shop.db)).set(pin);
        return true;
      });

  Future<int> invoicesIn(WidgetTester tester, int year) => db(
        tester,
        () => ArchiveRepository(shop.db).countMatching(
          ArchiveFilter(from: DateTime(year), to: DateTime(year + 1)),
        ),
      );

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    List<Override> overrides = const [],
    double height = 1300,
  }) async {
    tester.view.physicalSize = Size(1200, height * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          databaseProvider.overrideWithValue(shop.database),
          databaseFactoryProvider.overrideWithValue(databaseFactoryFfi),
          appLocaleProvider
              .overrideWith(() => AppLocaleNotifier(const Locale('en'))),
          nativeBridgeProvider.overrideWithValue(bridge),
          reportPlatformProvider.overrideWithValue(platform),
          secretKeyStoreProvider.overrideWithValue(shop.keyStore),
          outputDirectoryProvider
              .overrideWithValue(() async => Directory(p.join(root.path, 'out'))
                ..createSync(recursive: true)),
          archiveWorkDirProvider.overrideWithValue(() async => workDir()),
          backupIterationsProvider.overrideWithValue(ArchiveBench.iterations),
          appVersionProvider.overrideWithValue(() async => '1.2.0+6'),
          clockProvider.overrideWithValue(() => ArchiveYears.now),
          ...overrides,
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: home,
        ),
      ),
    );
    await settle(tester);
  }

  Finder key(String value) => find.byKey(ValueKey(value));

  bool shown(String value) => key(value).evaluate().isNotEmpty;

  final pinDialog = key('pin-entry-dialog');

  Future<void> enterPin(WidgetTester tester) async {
    expect(pinDialog, findsOneWidget);
    await tester.enterText(key('pin-entry-field'), pin);
    await tester.tap(key('pin-entry-ok'));
    await until(tester, () => pinDialog.evaluate().isEmpty);
    await animated(tester);
  }

  /// Year 2025 → the confirmation, ticked and confirmed.
  Future<void> confirmYear(WidgetTester tester) async {
    await until(tester, () => shown('archive-year-2025'));
    await tester.tap(key('archive-year-2025'));
    await until(tester, () => shown('archive-year-confirm-dialog'));
    await animated(tester);
    await tester.tap(key('archive-year-confirm-check'));
    await settle(tester);
    await tester.tap(key('archive-year-confirm-ok'));
    await animated(tester);
  }

  Future<void> typePassword(
    WidgetTester tester, {
    String first = password,
    String second = password,
  }) async {
    await until(tester, () => shown('archive-password-dialog'));
    await animated(tester);
    await tester.enterText(key('archive-password-1'), first);
    await tester.enterText(key('archive-password-2'), second);
    await tester.tap(key('archive-password-ok'));
    await settle(tester);
  }

  Future<void> closeMessage(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: key('backup-message-dialog'),
        matching: find.byType(FilledButton),
      ),
    );
    await animated(tester);
  }

  group('Settings', () {
    testWidgets('"Archive old years" is in the Archive section — not without '
        'the backup feature, and not in demo mode', (tester) async {
      await pump(tester, const SettingsScreen(), height: 9000);
      expect(key('setting-auto-delete'), findsOneWidget);
      expect(key('setting-year-archive'), findsOneWidget);
      expect(find.text('Archive old years'), findsOneWidget);

      FeatureGate.applyWithout([Feature.backup]);
      await pump(tester, const SettingsScreen(), height: 9000);
      expect(key('setting-auto-delete'), findsOneWidget);
      expect(key('setting-year-archive'), findsNothing);
      FeatureGate.reset();

      await pump(
        tester,
        const SettingsScreen(),
        height: 9000,
        overrides: [demoModeProvider.overrideWithValue(true)],
      );
      expect(key('setting-year-archive'), findsNothing);

      // And from there to the page (on a screen of a size a page
      // transition can be drawn at).
      await pump(tester, const SettingsScreen());
      for (var i = 0; i < 80 && !shown('setting-year-archive'); i++) {
        await tester.drag(
          find.byType(Scrollable).first,
          const Offset(0, -400),
          warnIfMissed: false,
        );
        await settle(tester, 3);
      }
      await tester.ensureVisible(key('setting-year-archive'));
      await settle(tester);
      await tester.tap(key('setting-year-archive'));
      await animated(tester);
      expect(key('year-archive-screen'), findsOneWidget);
    });
  });

  group('archiving a year', () {
    testWidgets('confirm with the tick → PIN → password twice → the file is '
        'saved → the invoices go; the audit line says what went',
        (tester) async {
      await setPin(tester);
      final before = await db(tester, () => figuresOf(shop.db));
      final ledger =
          await db(tester, () => rowsOf(shop.db, 'debt_transactions'));
      final facts = await db(
        tester,
        () => YearArchiveRepository(shop.db)
            .facts(ArchiveYears.from, ArchiveYears.to),
      );

      await pump(tester, const YearArchiveScreen());
      await until(tester, () => shown('archive-year-2025'));
      // The past years that have invoices — never the current one.
      expect(key('archive-year-2024'), findsOneWidget);
      expect(key('archive-year-2026'), findsNothing);
      expect(find.textContaining('9 invoices'), findsOneWidget);

      await tester.tap(key('archive-year-2025'));
      await until(tester, () => shown('archive-year-confirm-dialog'));
      await animated(tester);
      expect(find.text('Archive 2025?'), findsOneWidget);
      expect(
        tester.widget<Text>(key('archive-year-confirm-facts')).data,
        startsWith('Invoices: 9 · Returns: 2 · Sales: '),
      );
      // Nothing without the tick.
      expect(
        tester.widget<FilledButton>(key('archive-year-confirm-ok')).onPressed,
        isNull,
      );
      await tester.tap(key('archive-year-confirm-check'));
      await settle(tester);
      await tester.tap(key('archive-year-confirm-ok'));
      await animated(tester);

      // The PIN, because one is set.
      await enterPin(tester);

      // The password: two that differ are not accepted, a short one neither.
      await typePassword(tester, second: 'souq-2025');
      expect(find.text('The two passwords are not the same'), findsOneWidget);
      await typePassword(tester, first: '123', second: '123');
      expect(
        find.text('The password needs at least 6 characters'),
        findsOneWidget,
      );
      expect(await invoicesIn(tester, 2025), ArchiveYears.invoices2025,
          reason: 'nothing happened yet');
      await typePassword(tester);

      await until(tester, () => shown('archive-year-done-dialog'));
      await animated(tester);
      expect(find.text('2025 is archived'), findsOneWidget);
      // The progress dialog took ITSELF away, not the one above it.
      expect(key('archive-removing-dialog'), findsNothing);
      expect(
        tester.widget<Text>(key('archive-year-done-count')).data,
        'Invoices moved to the file: 9',
      );
      expect(find.text(fileName), findsWidgets);
      expect(
        tester.widget<Text>(key('archive-year-done-where')).data,
        'Saved to Download/Souqi/Archives/$fileName',
      );

      // Saved once, where archives go, under its own type.
      expect(bridge.saved, hasLength(1));
      expect(bridge.saved.single.fileName, fileName);
      expect(bridge.saved.single.mimeType, archiveFileMimeType);
      expect(bridge.folders, ['Souqi/Archives']);

      // The invoices of 2025 are gone; the neighbours are not.
      expect(await invoicesIn(tester, 2025), 0);
      expect(await invoicesIn(tester, 2024), 1);
      expect(await invoicesIn(tester, 2026), 2);
      // Every figure reads as before.
      expect(await db(tester, () => figuresOf(shop.db)), before);
      // The ledger is as it was, less its links to the removed rows.
      const links = {'invoice_id', 'return_id'};
      expect(
        await db(
          tester,
          () => rowsOf(shop.db, 'debt_transactions', except: links),
        ),
        [
          for (final row in ledger)
            {
              for (final e in row.entries)
                if (!links.contains(e.key)) e.key: e.value,
            },
        ],
      );
      // One run, finished, and its line in the audit log.
      final runs =
          await db(tester, () => YearArchiveRepository(shop.db).runs());
      expect(runs.single.isComplete, isTrue);
      expect(runs.single.fileName, fileName);
      final audit = await db(
        tester,
        () => shop.audit(AuditAction.archiveYear.db),
      );
      expect(audit, hasLength(1));
      expect(audit.single['details'], contains('"label":"2025"'));
      expect(audit.single['details'], contains('"invoices":9'));
      expect(audit.single['details'], contains('"file":"$fileName"'));
      expect(
        audit.single['details'],
        contains('"amount":${facts.totalBaseMinor}'),
      );

      // The saved file opens with the password and holds the year.
      final held = await db(tester, () async {
        final service = YearArchiveService(
          factory: databaseFactoryFfi,
          workDir: () async => Directory(p.join(root.path, 'check')),
        );
        final extracted = await service.inspect(bridge.saved.single.path);
        final opened = await service.open(extracted, password);
        final found = await YearArchiveService.factsOf(opened);
        await opened.close();
        await extracted.discard();
        return found;
      });
      expect(held, facts);

      // A copy for somewhere else, from the same dialog.
      await tester.tap(key('archive-year-done-share'));
      await until(tester, () => bridge.shared.isNotEmpty);
      expect(bridge.shared.single.path, endsWith(fileName));
      expect(bridge.shared.single.mimeType, archiveFileMimeType);

      await tester.tap(key('archive-year-done-ok'));
      await animated(tester);
      // The page: 2025 is no longer offered, and is listed as archived.
      await until(tester, () => !shown('archive-year-2025'));
      expect(key('archive-year-2024'), findsOneWidget);
      expect(key('archive-run-${runs.single.id}'), findsOneWidget);
      expect(key('archive-year-pending'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('without a PIN none is asked; a file that cannot be saved '
        'removes nothing', (tester) async {
      bridge.saveFails = true;
      await pump(tester, const YearArchiveScreen());
      await confirmYear(tester);
      expect(pinDialog, findsNothing);
      await typePassword(tester);

      await until(tester, () => shown('backup-message-dialog'));
      expect(find.text('Saving needs the storage permission'), findsOneWidget);
      await closeMessage(tester);

      expect(await invoicesIn(tester, 2025), ArchiveYears.invoices2025);
      expect(await db(tester, () => shop.count('archive_runs')), 0);
      expect(await db(tester, () => shop.count('archived_days')), 0);
      expect(
        await db(tester, () => shop.audit(AuditAction.archiveYear.db)),
        isEmpty,
      );
      expect(key('archive-year-done-dialog'), findsNothing);
      // The year is still offered.
      expect(key('archive-year-2025'), findsOneWidget);
    });

    testWidgets('a file that does not read back is not trusted: nothing is '
        'saved, nothing removed', (tester) async {
      await pump(
        tester,
        const YearArchiveScreen(),
        overrides: [
          yearArchiveServiceProvider.overrideWithValue(
            _UnreadableService(
              factory: databaseFactoryFfi,
              workDir: () async => workDir(),
            ),
          ),
        ],
      );
      await confirmYear(tester);
      await typePassword(tester);

      await until(tester, () => shown('backup-message-dialog'));
      expect(
        find.text('The archive file did not read back correctly. Nothing was '
            'removed — try again.'),
        findsOneWidget,
      );
      await closeMessage(tester);
      expect(bridge.saved, isEmpty);
      expect(await invoicesIn(tester, 2025), ArchiveYears.invoices2025);
      expect(await db(tester, () => shop.count('archive_runs')), 0);
    });

    testWidgets('with a report folder chosen, the file can go there — and a '
        'folder that is gone removes nothing', (tester) async {
      await db(tester, () async {
        final settings = SettingsRepository(shop.db);
        await settings.setString(
          SettingsKeys.debtReportFolderUri,
          'content://tree/card',
        );
        await settings.setString(
          SettingsKeys.debtReportFolderName,
          'Backup card',
        );
        return true;
      });
      platform.folderOk = false;
      await pump(tester, const YearArchiveScreen());
      await confirmYear(tester);
      await typePassword(tester);
      await until(tester, () => shown('archive-destination-sheet'));
      await animated(tester);
      expect(find.text('Backup card'), findsOneWidget);
      await tester.tap(key('archive-to-folder'));
      await until(tester, () => shown('backup-message-dialog'));
      await closeMessage(tester);
      expect(await invoicesIn(tester, 2025), ArchiveYears.invoices2025);
      expect(await db(tester, () => shop.count('archive_runs')), 0);

      // The card is back in.
      platform.folderOk = true;
      await confirmYear(tester);
      await typePassword(tester);
      await until(tester, () => shown('archive-destination-sheet'));
      await animated(tester);
      await tester.tap(key('archive-to-folder'));
      await until(tester, () => shown('archive-year-done-dialog'));
      await animated(tester);
      expect(key('archive-removing-dialog'), findsNothing);
      expect(
        tester.widget<Text>(key('archive-year-done-where')).data,
        'Saved to Backup card',
      );
      expect(platform.folder('content://tree/card').keys, [fileName]);
      expect(bridge.saved, isEmpty);
      expect(await invoicesIn(tester, 2025), 0);
    });

    testWidgets('an archive cut short goes on when the page is opened — the '
        'file is not written again', (tester) async {
      final before = await db(tester, () => figuresOf(shop.db));
      // The app was closed after the first chunk.
      await db(tester, () async {
        final bench = await ArchiveBench.open();
        final created = await bench.export(shop.db);
        final repository = YearArchiveRepository(shop.db);
        final run = await repository.begin(
          from: ArchiveYears.from,
          to: ArchiveYears.to,
          label: '2025',
          fileName: created.name,
          exported: created.facts,
          now: ArchiveYears.now,
        );
        await repository.removeChunk(run, baseDecimals: 0, limit: 4);
        await bench.close();
        return true;
      });
      expect(await invoicesIn(tester, 2025), 5);

      await pump(tester, const YearArchiveScreen());
      for (var i = 0; i < 200; i++) {
        if (await invoicesIn(tester, 2025) == 0) break;
        await settle(tester, 4);
      }
      await animated(tester);
      expect(await invoicesIn(tester, 2025), 0);
      final runs =
          await db(tester, () => YearArchiveRepository(shop.db).runs());
      expect(runs.single.isComplete, isTrue);
      expect(await db(tester, () => figuresOf(shop.db)), before);
      expect(
        await db(tester, () => shop.audit(AuditAction.archiveYear.db)),
        hasLength(1),
      );
      // Nothing was exported, saved or asked.
      expect(bridge.saved, isEmpty);
      expect(key('archive-password-dialog'), findsNothing);
      expect(key('archive-removing-dialog'), findsNothing);
      await until(tester, () => !shown('archive-year-pending'));
      expect(tester.takeException(), isNull);
    });
  });

  group('housekeeping', () {
    late ProviderContainer container;

    setUp(() {
      container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(shop.database),
          databaseFactoryProvider.overrideWithValue(databaseFactoryFfi),
          archiveWorkDirProvider.overrideWithValue(() async => workDir()),
          outputDirectoryProvider.overrideWithValue(
            () async =>
                Directory(p.join(root.path, 'out'))..createSync(recursive: true),
          ),
          clockProvider.overrideWithValue(() => ArchiveYears.now),
        ],
      );
    });
    tearDown(() => container.dispose());

    Future<ArchiveRun> begun({int removed = 0}) async {
      final bench = await ArchiveBench.open();
      final created = await bench.export(shop.db);
      final repository = YearArchiveRepository(shop.db);
      final run = await repository.begin(
        from: ArchiveYears.from,
        to: ArchiveYears.to,
        label: '2025',
        fileName: created.name,
        exported: created.facts,
        now: ArchiveYears.now,
      );
      if (removed > 0) {
        await repository.removeChunk(run, baseDecimals: 0, limit: removed);
      }
      await bench.close();
      return run;
    }

    test('the removal runs under the lock and reports its progress',
        () async {
      final run = await begun();
      final states = <HousekeepingState>[];
      container.listen(housekeepingProvider, (_, next) => states.add(next));
      final controller = container.read(housekeepingProvider.notifier);

      final running = controller.removeArchived(run);
      // Claimed before the first await: a second job is turned away.
      expect(container.read(housekeepingProvider).deleting, isTrue);
      expect((await controller.removeArchived(run)).refused, isTrue);
      expect(
        (await controller.deleteMatching(const ArchiveFilter())).refused,
        isTrue,
      );
      final outcome = await running;

      expect(outcome.complete, isTrue);
      expect(outcome.deleted, ArchiveYears.invoices2025);
      expect(container.read(housekeepingProvider).busy, isFalse);
      final progress = states.where((s) => s.deleting && s.total > 0);
      expect(progress.first.done, 0);
      expect(progress.last.done, ArchiveYears.invoices2025);
      expect(progress.every((s) => s.total == ArchiveYears.invoices2025),
          isTrue);
      expect(
        (await YearArchiveRepository(shop.db).runs()).single.isComplete,
        isTrue,
      );
    });

    test('the next start of the app continues a run that was cut short, and '
        'sweeps what an open archive left behind', () async {
      final before = await figuresOf(shop.db);
      await begun(removed: 3);
      // A decrypted archive from a session that was killed.
      final leftover = Directory(p.join(workDir().path, 'view-1'))
        ..createSync(recursive: true);
      File(p.join(leftover.path, 'archive.db')).writeAsStringSync('x');

      await container.read(housekeepingProvider.notifier).runOnAppStart();

      final repository = YearArchiveRepository(shop.db);
      expect(await repository.pendingRun(), isNull);
      expect((await repository.runs()).single.isComplete, isTrue);
      expect(
        await ArchiveRepository(shop.db).countMatching(
          ArchiveFilter(from: ArchiveYears.from, to: ArchiveYears.to),
        ),
        0,
      );
      expect(await figuresOf(shop.db), before);
      expect(await shop.audit(AuditAction.archiveYear.db), hasLength(1));
      expect(leftover.existsSync(), isFalse);

      // A second start has nothing to do.
      await container.read(housekeepingProvider.notifier).runOnAppStart();
      expect(await shop.audit(AuditAction.archiveYear.db), hasLength(1));
      expect(await figuresOf(shop.db), before);
    });

    test('with no archive pending, a start of the app removes nothing',
        () async {
      final invoices = await shop.count('invoices');
      await container.read(housekeepingProvider.notifier).runOnAppStart();
      expect(await shop.count('invoices'), invoices);
      expect(await shop.count('archive_runs'), 0);
    });
  });

  group('opening an archive file', () {
    /// Archives 2025 of the shop and returns a copy of the file, as the
    /// file picker hands it over.
    Future<String> archived(WidgetTester tester) => db(tester, () async {
          final bench = await ArchiveBench.open();
          final run = await bench.archive(shop.db, chunk: 4);
          final picked = Directory(p.join(root.path, 'picked'))
            ..createSync(recursive: true);
          final path = p.join(picked.path, run.fileName);
          await File(bench.out(run.fileName)).copy(path);
          await bench.close();
          return path;
        });

    Future<void> search(WidgetTester tester, String text) async {
      await tester.enterText(key('archive-viewer-search'), text);
      // The search waits a moment for the typing to stop.
      await tester.pump(const Duration(milliseconds: 350));
      await settle(tester, 20);
    }

    int tiles(String prefix) => find
        .byWidgetPredicate((w) {
          final k = w.key;
          return k is ValueKey<String> && k.value.startsWith(prefix);
        })
        .evaluate()
        .length;

    testWidgets('wrong password, then the right one: the read-only viewer — '
        'search, an invoice, a return, marked ARCHIVE and COPY',
        (tester) async {
      final path = await archived(tester);
      bridge.anyFileToPick = PickedFile(name: fileName, path: path);
      final liveInvoices = await db(tester, () => shop.count('invoices'));

      await pump(tester, const YearArchiveScreen(), height: 2200);
      await tester.tap(key('archive-file-open'));
      await until(tester, () => shown('archive-unlock-dialog'));
      await animated(tester);
      // What the file says about itself, before the password.
      expect(find.text('Invoices: 9 · Returns: 2'), findsOneWidget);
      expect(find.text('App version 1.2.0'), findsOneWidget);

      await tester.enterText(key('archive-unlock-password'), 'souq-2025');
      await tester.tap(key('archive-unlock-ok'));
      await until(
        tester,
        () => find.text('Wrong password — try again.').evaluate().isNotEmpty,
      );
      expect(key('archive-viewer'), findsNothing);

      await tester.enterText(key('archive-unlock-password'), password);
      await tester.tap(key('archive-unlock-ok'));
      await until(tester, () => shown('archive-viewer'));
      await animated(tester);

      // ---- The list -----------------------------------------------------
      expect(find.text('Archive 2025'), findsOneWidget);
      expect(
        find.text('Read-only archive file. Nothing in it can be changed, '
            'voided or returned.'),
        findsOneWidget,
      );
      await until(tester, () => tiles('archived-invoice-') > 0);
      expect(tiles('archived-invoice-'), ArchiveYears.invoices2025);
      // Newest first.
      expect(
        tester.getTopLeft(key('archived-invoice-${years.late_.invoiceNo}')).dy,
        lessThan(
          tester
              .getTopLeft(key('archived-invoice-${years.discounted.invoiceNo}'))
              .dy,
        ),
      );

      // By customer.
      await search(tester, 'ahmad');
      await until(tester, () => tiles('archived-invoice-') == 3);
      // By product.
      await search(tester, 'bag');
      await until(tester, () => tiles('archived-invoice-') == 1);
      expect(key('archived-invoice-${years.bag.invoiceNo}'), findsOneWidget);
      // By number.
      await search(tester, '${years.late_.invoiceNo}');
      await until(tester, () => tiles('archived-invoice-') == 1);
      expect(key('archived-invoice-${years.late_.invoiceNo}'), findsOneWidget);
      // Nothing.
      await search(tester, 'zzzz');
      await until(tester, () => shown('archive-viewer-empty'));
      await search(tester, '');
      await until(
        tester,
        () => tiles('archived-invoice-') == ArchiveYears.invoices2025,
      );

      // The returns of the year's invoices — also the one dated in 2026.
      await tester.tap(find.text('Returns'));
      await until(tester, () => tiles('archived-return-') == 2);
      expect(
        key('archived-return-${years.lateReturn.returnNo}'),
        findsOneWidget,
      );
      await tester.tap(find.text('Invoices'));
      await until(
        tester,
        () => tiles('archived-invoice-') == ArchiveYears.invoices2025,
      );

      // ---- An invoice ----------------------------------------------------
      await tester.tap(key('archived-invoice-${years.debt.invoiceNo}'));
      await until(tester, () => shown('archived-invoice-view'));
      await animated(tester);
      expect(
        tester.widget<Text>(key('archived-invoice-number')).data,
        'Invoice no. ${years.debt.invoiceNo}',
      );
      expect(
        find.text('Anything printed or shared from here is marked ARCHIVE '
            'and COPY.'),
        findsOneWidget,
      );
      // On the paper itself.
      expect(find.text('ARCHIVE', skipOffstage: false), findsOneWidget);
      expect(find.text('COPY', skipOffstage: false), findsOneWidget);
      final preview = tester.widget<InvoicePaperPreview>(
        key('archived-invoice-view'),
      );
      expect(preview.isCopy, isTrue);
      expect(preview.invoice.fromArchive, isTrue);
      expect(preview.invoice.id, isNull);
      expect(preview.invoice.customerName, 'Ahmad');
      final actions =
          tester.widget<InvoiceActions>(find.byType(InvoiceActions));
      expect(actions.copy, isTrue);
      expect(actions.invoice.fromArchive, isTrue);
      // Nothing that changes a sale is offered.
      for (final gone in [
        'invoice-return',
        'invoice-void',
        'archive-delete-invoice',
      ]) {
        expect(key(gone), findsNothing, reason: gone);
      }

      // Shared through the normal pipeline, as a copy.
      if (shown('invoice-primary-shareImage')) {
        await tester.tap(key('invoice-primary-shareImage'));
      } else {
        await tester.tap(key('invoice-more'));
        await animated(tester);
        await tester.tap(key('invoice-more-shareImage'));
      }
      await until(tester, () => bridge.shared.isNotEmpty);
      expect(
        bridge.shared.single.path,
        endsWith('invoice-${years.debt.invoiceNo}-copy.png'),
      );
      expect(File(bridge.shared.single.path).lengthSync(), greaterThan(1000));

      // ---- Its return ------------------------------------------------------
      final returnTile = key('archived-return-${years.debtReturn.returnNo}');
      await tester.ensureVisible(returnTile);
      await settle(tester);
      await tester.tap(returnTile);
      await until(tester, () => shown('archived-return-preview'));
      await animated(tester);
      expect(
        tester.widget<Text>(key('archived-return-number')).data,
        'Return no. ${years.debtReturn.returnNo}',
      );
      // On this paper too (the invoice's is still there, under this page).
      for (final mark in ['ARCHIVE', 'COPY']) {
        expect(
          find.descendant(
            of: key('archived-return-preview'),
            matching: find.text(mark, skipOffstage: false),
            skipOffstage: false,
          ),
          findsOneWidget,
          reason: mark,
        );
      }
      await tester.pageBack();
      await animated(tester);

      // ---- A voided invoice keeps its banner -------------------------------
      await tester.pageBack();
      await animated(tester);
      await tester.tap(key('archived-invoice-${years.voided.invoiceNo}'));
      await until(tester, () => shown('archived-invoice-view'));
      await animated(tester);
      expect(key('archived-invoice-void-banner'), findsOneWidget);
      expect(find.text('Reason: wrong customer'), findsOneWidget);
      await tester.pageBack();
      await animated(tester);

      // ---- Leaving it ------------------------------------------------------
      await tester.pageBack();
      await animated(tester);
      expect(key('year-archive-screen'), findsOneWidget);
      // The decrypted copy is deleted, and so is the picker's copy.
      await until(tester, () {
        final work = workDir();
        if (!work.existsSync()) return true;
        return work
            .listSync()
            .every((e) => !p.basename(e.path).startsWith('view-'));
      });
      await until(tester, () => !File(path).existsSync());
      // The shop's own data was only looked at.
      expect(await db(tester, () => shop.count('invoices')), liveInvoices);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a file that is no archive, and one from a newer version, '
        'say so and open nothing', (tester) async {
      final path = await archived(tester);
      // Cut short while it was copied.
      final cut = File(p.join(root.path, 'cut.souqi-archive'));
      await db(tester, () async {
        final bytes = await File(path).readAsBytes();
        await cut.writeAsBytes(bytes.sublist(0, bytes.length ~/ 3));
        return true;
      });
      bridge.anyFileToPick = PickedFile(name: 'cut', path: cut.path);
      await pump(tester, const YearArchiveScreen());
      await tester.tap(key('archive-file-open'));
      await until(tester, () => shown('backup-message-dialog'));
      expect(find.text('Not a usable archive'), findsOneWidget);
      await closeMessage(tester);
      expect(key('archive-unlock-dialog'), findsNothing);

      // Made by a newer app.
      final newer = p.join(root.path, 'newer.souqi-archive');
      await db(tester, () async {
        final service = YearArchiveService(
          factory: databaseFactoryFfi,
          workDir: () async => Directory(p.join(root.path, 'make')),
        );
        final extracted = await service.inspect(path);
        final key = await deriveBackupKey(
          password,
          salt: extracted.manifest.kdf.salt,
          iterations: extracted.manifest.kdf.iterations,
        );
        final m = extracted.manifest;
        final bytes = ArchiveManifest(
          appVersion: '9.0.0',
          schemaVersion: m.schemaVersion + 1,
          createdAt: m.createdAt,
          rangeFrom: m.rangeFrom,
          rangeTo: m.rangeTo,
          label: m.label,
          counts: m.counts,
          totalBaseMinor: m.totalBaseMinor,
          returnsBaseMinor: m.returnsBaseMinor,
          baseCurrencyCode: m.baseCurrencyCode,
          baseDecimals: m.baseDecimals,
          shopName: m.shopName,
          payload: m.payload,
          kdf: m.kdf,
        ).toBytes();
        await writeArchiveZip(
          newer,
          manifest: bytes,
          signature: key.sign(bytes),
          payload: extracted.payload,
        );
        await extracted.discard();
        return true;
      });
      bridge.anyFileToPick = PickedFile(name: 'newer', path: newer);
      await tester.tap(key('archive-file-open'));
      await until(tester, () => shown('backup-message-dialog'));
      expect(find.text('Archive from a newer version'), findsOneWidget);
      expect(find.textContaining('(9.0.0)'), findsOneWidget);
      await closeMessage(tester);
      expect(key('archive-unlock-dialog'), findsNothing);
      expect(key('archive-viewer'), findsNothing);

      // Backing out of the picker does nothing at all.
      bridge.anyFileToPick = null;
      await tester.tap(key('archive-file-open'));
      await animated(tester);
      expect(key('backup-message-dialog'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  test('the viewer reads an archive with the app\'s own repositories',
      () async {
    final bench = await ArchiveBench.open();
    addTearDown(bench.close);
    final run = await bench.archive(shop.db);
    final extracted = await bench.service.inspect(bench.out(run.fileName));
    final opened = await bench.service.open(extracted, password);
    addTearDown(opened.close);
    await extracted.discard();
    final reader = ArchiveReader(opened);

    expect(await reader.page(), hasLength(ArchiveYears.invoices2025));
    // A period inside the year.
    expect(
      await reader.page(from: DateTime(2025, 6), to: DateTime(2025, 9)),
      hasLength(3),
    );
    // Arabic-Indic digits find a number too.
    expect(
      (await reader.search('١٠')).map((e) => e.invoiceNo),
      [years.late_.invoiceNo],
    );
    expect(await reader.search('ahmad'), hasLength(3));
    expect((await reader.search('tea')).length, greaterThanOrEqualTo(4));
    // The account number of the renewal.
    expect(
      (await reader.search('0011-2233')).map((e) => e.invoiceNo),
      [years.renewal.invoiceNo],
    );
    expect(await reader.returns(''), hasLength(2));
    expect(
      (await reader.returns('${years.debtReturn.returnNo}'))
          .map((r) => r.returnNo),
      contains(years.debtReturn.returnNo),
    );

    final one = await reader.invoice(years.debt.id!);
    expect(one!.invoice.fromArchive, isTrue);
    expect(one.invoice.id, isNull);
    expect(one.invoice.items, hasLength(1));
    expect(one.returns.single.fromArchive, isTrue);
    expect(one.returns.single.returnNo, years.debtReturn.returnNo);
    final document = await reader.returnDocument(one.returns.single.id);
    expect(document!.fromArchive, isTrue);
    expect(document.items, hasLength(1));
    expect(await reader.invoice(999999), isNull);
  });
}
