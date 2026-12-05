import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/app.dart';
import 'package:souqi/core/backup/archive_file.dart';
import 'package:souqi/core/backup/backup_crypto.dart';
import 'package:souqi/core/backup/backup_file.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/year_archive_repository.dart';
import 'package:souqi/features/backup/backup_dialogs.dart';
import 'package:souqi/features/backup/backup_providers.dart';
import 'package:souqi/features/customers/customers_providers.dart';
import 'package:souqi/features/debts/report/report_providers.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/settings/storage_providers.dart';
import 'package:souqi/features/year_archive/archive_viewer_screen.dart';
import 'package:souqi/features/year_archive/year_archive_dialogs.dart';
import 'package:souqi/features/year_archive/year_archive_providers.dart';
import 'package:souqi/features/year_archive/year_archive_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/correction_test_kit.dart';
import '../data/year_archive_test_kit.dart';
import 'invoice_test_utils.dart';
import 'report_test_utils.dart';
import 'turkish_test_kit.dart';

/// Housekeeping that stays in one state: a removal in the middle of its
/// work, or the lock held by another job.
class _HeldHousekeeping extends HousekeepingController {
  _HeldHousekeeping(this.held);

  final HousekeepingState held;

  @override
  HousekeepingState build() => held;

  @override
  Future<DeleteOutcome?> continueArchive() async => null;
}

/// ARCHIVING OLD YEARS ON THE SMALLEST PHONE, AT THE LARGEST FONT — 360×640,
/// font scale 1.3 — in Arabic, English and Turkish, with the REAL fonts and
/// the app's theme (with the test font every letter is a square and the
/// check passes or fails for the wrong reason).
///
/// Long names everywhere a shop can put one: the customer, the product, the
/// report folder, the shop itself; numbers in the millions. Nothing may
/// overflow; what does not fit scrolls, and the button that goes on stays
/// reachable above the keyboard.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  const phone = Size(360, 640);
  const keyboardInset = 280.0;
  const longCustomer = 'عبد الرحمن محمد الأحمد — سوبر ماركت النور والهدى';
  const longProduct =
      'Refined sunflower oil, large tin for restaurants and hotels, 5 L';
  const longFolder = 'Backups of the shop — SanDisk Ultra 128 GB memory card';
  const longShop = 'Al-Baraka wholesale groceries and household supplies';
  // A period that is no whole year has the longest name.
  const longFile = 'souqi-archive-20240301-20250228.souqi-archive';

  late TestShop shop;
  late ArchiveYears years;
  late Directory root;

  setUp(() async {
    shop = await TestShop.open();
    years = await ArchiveYears.seed(shop);
    root = await Directory.systemTemp.createTemp('souqi_archive_layout');
    // The archive takes the names with it.
    await shop.db.update(
      'invoices',
      {'customer_name': longCustomer},
      where: 'customer_name = ?',
      whereArgs: ['Ahmad'],
    );
    await shop.db.update('invoice_items', {'product_name': longProduct});
    await shop.db.update('invoice_return_items', {'product_name': longProduct});
  });
  tearDown(() async {
    RegionFormats.reset();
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

  Future<void> animated(WidgetTester tester) async {
    await settle(tester, 28);
    for (var i = 0; i < 20 && tester.binding.transientCallbackCount > 0; i++) {
      await settle(tester, 4);
    }
  }

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 1500 && !done(); i++) {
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

  Future<void> pumpPhone(
    WidgetTester tester,
    Widget screen, {
    required String locale,
    List<Override> overrides = const [],
  }) async {
    const dpr = 2.0;
    tester.view.devicePixelRatio = dpr;
    tester.view.physicalSize = phone * dpr;
    tester.view.padding = const FakeViewPadding(top: 24 * dpr, bottom: 48 * dpr);
    tester.view.viewPadding = tester.view.padding;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          databaseProvider.overrideWithValue(shop.database),
          databaseFactoryProvider.overrideWithValue(databaseFactoryFfi),
          appLocaleProvider
              .overrideWith(() => AppLocaleNotifier(Locale(locale))),
          nativeBridgeProvider.overrideWithValue(FakeNativeBridge()),
          reportPlatformProvider.overrideWithValue(FakeReportPlatform()),
          secretKeyStoreProvider.overrideWithValue(shop.keyStore),
          archiveWorkDirProvider.overrideWithValue(
            () async => Directory(p.join(root.path, 'work')),
          ),
          backupIterationsProvider.overrideWithValue(ArchiveBench.iterations),
          clockProvider.overrideWithValue(() => ArchiveYears.now),
          ...overrides,
        ],
        child: MaterialApp(
          locale: Locale(locale),
          theme: buildTheme(locale),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: screen,
        ),
      ),
    );
    await settle(tester, 24);
    expect(tester.takeException(), isNull, reason: 'first frame, $locale');
  }

  /// Nothing overflowed since the last look — and when something did, WHAT.
  void expectNoOverflow(WidgetTester tester, String what) {
    final error = tester.takeException();
    if (error == null) return;
    final culprits = <String>[];
    void visit(RenderObject node) {
      if (node.toStringShort().contains('OVERFLOWING')) {
        culprits.add(
          '${node.toStringShort()} ${node.paintBounds}: ${node.debugCreator}',
        );
      }
      node.visitChildren(visit);
    }

    visit(tester.binding.rootElement!.renderObject!);
    fail([what, error, ...culprits].join('\n'));
  }

  Finder key(String value) => find.byKey(ValueKey(value));

  bool shown(String value) => key(value).evaluate().isNotEmpty;

  /// Drags the page's list to its end: every row is laid out on the way.
  Future<void> scrollThrough(
    WidgetTester tester,
    Finder within,
    String what,
  ) async {
    final list = find
        .descendant(
          of: within,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        )
        .first;
    for (var i = 0; i < 60; i++) {
      final position = tester.state<ScrollableState>(list).position;
      if (position.pixels >= position.maxScrollExtent) break;
      await tester.drag(list, const Offset(0, -220), warnIfMissed: false);
      await settle(tester, 4);
      expectNoOverflow(tester, '$what, drag $i');
    }
  }

  /// [finder] is wholly on the screen, above the keyboard when it is up.
  void expectOnScreen(
    WidgetTester tester,
    Finder finder,
    String what, {
    double keyboard = 0,
  }) {
    final rect = tester.getRect(finder);
    expect(rect.left, greaterThanOrEqualTo(0), reason: what);
    expect(rect.right, lessThanOrEqualTo(phone.width), reason: what);
    expect(rect.top, greaterThanOrEqualTo(0), reason: what);
    expect(
      rect.bottom,
      lessThanOrEqualTo(phone.height - keyboard),
      reason: what,
    );
  }

  void keyboardUp(WidgetTester tester) => tester.view.viewInsets =
      FakeViewPadding(bottom: keyboardInset * tester.view.devicePixelRatio);

  /// A bare screen with one button that opens [show].
  Widget host(Future<void> Function(BuildContext context) show) => Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => show(context),
              child: const Text('open it'),
            ),
          ),
        ),
      );

  Future<void> openHost(WidgetTester tester) async {
    await tester.tap(find.text('open it'));
    await animated(tester);
  }

  Future<void> closeTop(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    tester.view.resetViewInsets();
    await animated(tester);
  }

  final manifest = ArchiveManifest(
    appVersion: '1.2.0+6',
    schemaVersion: 12,
    createdAt: DateTime.utc(2026, 11, 25, 21, 30),
    rangeFrom: DateTime(2024, 3),
    rangeTo: DateTime(2025, 3),
    label: '2024-03-01 – 2025-02-28',
    counts: const ArchiveFileCounts(
      invoices: 1204000,
      items: 5210000,
      returns: 31000,
      returnItems: 40000,
    ),
    totalBaseMinor: 98400000000,
    returnsBaseMinor: 410000000,
    baseCurrencyCode: 'SYP',
    baseDecimals: 0,
    shopName: longShop,
    payload: const ArchivePayloadInfo(
      plainSize: 4096,
      plainSha256: '',
      sealedSize: 4124,
      sealedSha256: '',
      chunks: 1,
    ),
    kdf: const BackupKdf(iterations: 1000, salt: [1, 2, 3, 4, 5, 6, 7, 8]),
  );

  for (final language in ['ar', 'en', 'tr']) {
    group(language, () {
      testWidgets('the archive page: the years, an archive cut short, what '
          'was archived before', (tester) async {
        await db(tester, () async {
          final settings = SettingsRepository(shop.db);
          await settings.setString(
            SettingsKeys.debtReportFolderUri,
            'content://tree/card',
          );
          await settings.setString(
            SettingsKeys.debtReportFolderName,
            longFolder,
          );
          final bench = await ArchiveBench.open();
          // 2024 went earlier; 2025 was cut short after four invoices.
          await bench.archive(
            shop.db,
            from: DateTime(2024),
            to: DateTime(2025),
            label: '2024',
          );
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

        // Another job holds the lock: the page shows what is waiting.
        await pumpPhone(
          tester,
          const YearArchiveScreen(),
          locale: language,
          overrides: [
            housekeepingProvider.overrideWith(
              () => _HeldHousekeeping(
                const HousekeepingState(phase: HousekeepingPhase.optimizing),
              ),
            ),
          ],
        );
        await until(tester, () => shown('archive-year-pending'));
        expectNoOverflow(tester, 'the page');
        expectOnScreen(
          tester,
          key('archive-year-continue'),
          '"Continue" of the archive cut short',
        );
        await scrollThrough(tester, find.byType(YearArchiveScreen), 'the page');
        // The list ends with what was archived, file names and all.
        expect(
          find.textContaining('souqi-archive-2024.souqi-archive'),
          findsOneWidget,
        );

        // And the plain page, with nothing waiting and the lock free.
        await db(tester, () async {
          final repository = YearArchiveRepository(shop.db);
          final run = (await repository.pendingRun())!;
          while (await repository.removeChunk(run, baseDecimals: 0) > 0) {}
          await repository.complete(run, now: ArchiveYears.now);
          return true;
        });
        await pumpPhone(tester, const YearArchiveScreen(), locale: language);
        await until(tester, () => shown('archive-file-open'));
        expect(key('archive-year-pending'), findsNothing);
        expectNoOverflow(tester, 'the plain page');
        await scrollThrough(
          tester,
          find.byType(YearArchiveScreen),
          'the plain page',
        );
      });

      testWidgets('the question, the password with the keyboard up, where '
          'the file goes, the progress, "archived"', (tester) async {
        final l10n = lookupAppLocalizations(Locale(language));

        // ---- "Archive 2025?" ----------------------------------------------
        await pumpPhone(
          tester,
          host((context) => showDialog<bool>(
                context: context,
                builder: (_) => const ArchiveYearConfirmDialog(
                  label: '2024-03-01 – 2025-02-28',
                  facts: ArchiveRangeFacts(
                    invoices: 1204000,
                    returns: 31000,
                    totalBaseMinor: 98400000000,
                  ),
                  baseCode: 'SYP',
                  baseDecimals: 0,
                ),
              )),
          locale: language,
        );
        await openHost(tester);
        expectNoOverflow(tester, 'the question');
        // The buttons stay on the screen; the text above them scrolls.
        expectOnScreen(tester, key('archive-year-confirm-ok'), 'Archive');
        await tester.ensureVisible(key('archive-year-confirm-check'));
        await settle(tester);
        await tester.tap(key('archive-year-confirm-check'));
        await settle(tester);
        expectNoOverflow(tester, 'the question, ticked');
        expect(
          tester
              .widget<FilledButton>(key('archive-year-confirm-ok'))
              .onPressed,
          isNotNull,
        );
        expectOnScreen(tester, key('archive-year-confirm-ok'), 'Archive');
        await closeTop(tester);

        // ---- The password -------------------------------------------------
        await pumpPhone(
          tester,
          host((context) => showDialog<String>(
                context: context,
                builder: (_) => const ArchivePasswordDialog(),
              )),
          locale: language,
        );
        await openHost(tester);
        expectNoOverflow(tester, 'the password');
        keyboardUp(tester);
        await settle(tester);
        expectNoOverflow(tester, 'the password, keyboard up');
        await tester.enterText(key('archive-password-1'), 'souq-2026');
        await tester.enterText(key('archive-password-2'), 'souq-2025');
        await tester.tap(key('archive-password-ok'));
        await settle(tester);
        expect(find.text(l10n.backupPasswordMismatch), findsOneWidget);
        expectNoOverflow(tester, 'the password, with its error');
        expectOnScreen(
          tester,
          key('archive-password-ok'),
          'OK above the keyboard',
          keyboard: keyboardInset,
        );
        await closeTop(tester);

        // ---- Where the file goes ------------------------------------------
        await pumpPhone(
          tester,
          host((context) => showModalBottomSheet<ArchiveDestination>(
                context: context,
                showDragHandle: true,
                isScrollControlled: true,
                builder: (_) =>
                    const ArchiveDestinationSheet(folderName: longFolder),
              )),
          locale: language,
        );
        await openHost(tester);
        expectNoOverflow(tester, 'where the file goes');
        expectOnScreen(tester, key('archive-to-phone'), 'to the phone');
        // Clear of the system's bar at the bottom.
        expect(
          tester.getRect(key('archive-to-folder')).bottom,
          lessThanOrEqualTo(phone.height - 48),
        );
        await closeTop(tester);

        // ---- The progress ---------------------------------------------------
        await pumpPhone(
          tester,
          host((context) => showDialog<void>(
                context: context,
                barrierDismissible: false,
                builder: (_) => const ArchiveRemovingDialog(
                  label: '2024-03-01 – 2025-02-28',
                ),
              )),
          locale: language,
          overrides: [
            housekeepingProvider.overrideWith(
              () => _HeldHousekeeping(
                const HousekeepingState(
                  phase: HousekeepingPhase.deleting,
                  done: 1187500,
                  total: 1204000,
                ),
              ),
            ),
          ],
        );
        await openHost(tester);
        expect(key('archive-removing-dialog'), findsOneWidget);
        expectNoOverflow(tester, 'the progress');
        expectOnScreen(tester, key('archive-removing-dialog'), 'the progress');
        // Neither the back button nor a tap beside it sends it away.
        await tester.binding.handlePopRoute();
        await animated(tester);
        await tester.tapAt(const Offset(6, 40));
        await animated(tester);
        expect(key('archive-removing-dialog'), findsOneWidget);

        // ---- "Archived" -----------------------------------------------------
        await pumpPhone(
          tester,
          host((context) => showDialog<void>(
                context: context,
                builder: (_) => ArchiveYearDoneDialog(
                  label: '2024-03-01 – 2025-02-28',
                  invoices: 1204000,
                  fileName: longFile,
                  savedTo: 'Download/$archiveDownloadsFolder/$longFile',
                  onShare: () {},
                ),
              )),
          locale: language,
        );
        await openHost(tester);
        expectNoOverflow(tester, 'archived');
        expectOnScreen(tester, key('archive-year-done-ok'), 'Done');
        expectOnScreen(tester, key('archive-year-done-share'), 'Share');
        await closeTop(tester);
      });

      testWidgets('opening a file: its password with the keyboard up, and '
          'what is said about a file that cannot be used', (tester) async {
        final l10n = lookupAppLocalizations(Locale(language));
        await pumpPhone(
          tester,
          host((context) => showDialog<Object>(
                context: context,
                builder: (_) => ArchiveUnlockDialog(
                  manifest: manifest,
                  unlock: (_) => throw const WrongBackupPasswordException(),
                ),
              )),
          locale: language,
        );
        await openHost(tester);
        expectNoOverflow(tester, 'the file\'s password');
        keyboardUp(tester);
        await settle(tester);
        await tester.enterText(key('archive-unlock-password'), 'souq-2025');
        await tester.tap(key('archive-unlock-ok'));
        await settle(tester);
        expect(find.text(l10n.archiveFileWrongPassword), findsOneWidget);
        expectNoOverflow(tester, 'the file\'s password, wrong');
        expectOnScreen(
          tester,
          key('archive-unlock-ok'),
          'Open above the keyboard',
          keyboard: keyboardInset,
        );
        await closeTop(tester);

        for (final (title, message) in [
          (l10n.archiveFileCorruptTitle, l10n.archiveFileCorruptText),
          (l10n.archiveFileNewerTitle, l10n.archiveFileNewerText('12.10.3')),
          (l10n.archiveYearTitle, l10n.archiveYearVerifyFailed),
          (l10n.archiveYearTitle, l10n.archiveYearRefusedCurrent('2026-01-01')),
          (l10n.archiveYearTitle, l10n.archiveYearRefusedChanged),
        ]) {
          await pumpPhone(
            tester,
            host((context) => showDialog<void>(
                  context: context,
                  builder: (_) =>
                      BackupMessageDialog(title: title, message: message),
                )),
            locale: language,
          );
          await openHost(tester);
          expectNoOverflow(tester, title);
          expectOnScreen(
            tester,
            find.descendant(
              of: key('backup-message-dialog'),
              matching: find.byType(FilledButton),
            ),
            'OK of "$title"',
          );
          await closeTop(tester);
        }
      });

      testWidgets('the opened archive: the list, a search with the keyboard '
          'up, the returns, an invoice, a voided one, a return document',
          (tester) async {
        await db(tester, () async {
          await SettingsRepository(shop.db)
              .setString(SettingsKeys.invoiceLanguage, language);
          return true;
        });
        late ArchiveBench bench;
        final opened = await db(tester, () async {
          bench = await ArchiveBench.open();
          final run = await bench.archive(shop.db);
          final extracted =
              await bench.service.inspect(bench.out(run.fileName));
          final opened =
              await bench.service.open(extracted, ArchiveBench.password);
          await extracted.discard();
          return opened;
        });
        final reader = ArchiveReader(opened);
        try {
          // ---- The list ---------------------------------------------------
          await pumpPhone(
            tester,
            ArchiveViewerScreen(opened: opened),
            locale: language,
          );
          await until(
            tester,
            () => shown('archived-invoice-${years.late_.invoiceNo}'),
          );
          expectNoOverflow(tester, 'the list');
          await scrollThrough(tester, key('archive-viewer'), 'the list');

          // A search, typed with the keyboard up.
          await tester.pumpWidget(const SizedBox());
          await pumpPhone(
            tester,
            ArchiveViewerScreen(opened: opened),
            locale: language,
          );
          await until(tester, () => shown('archive-viewer-search'));
          await tester.tap(key('archive-viewer-search'));
          keyboardUp(tester);
          await settle(tester);
          // The file's facts make room: what is found shows ABOVE the
          // keyboard, without scrolling.
          expect(key('archive-viewer-info'), findsNothing);
          await tester.enterText(
            key('archive-viewer-search'),
            '${years.late_.invoiceNo}',
          );
          await tester.pump(const Duration(milliseconds: 350));
          await until(
            tester,
            () => find
                .byWidgetPredicate((w) {
                  final k = w.key;
                  return k is ValueKey<String> &&
                      k.value.startsWith('archived-invoice-');
                })
                .evaluate()
                .length ==
                1,
          );
          expectNoOverflow(tester, 'a search, keyboard up');
          expect(
            tester
                .getRect(key('archived-invoice-${years.late_.invoiceNo}'))
                .top,
            lessThan(phone.height - keyboardInset - 24),
            reason: 'the result shows above the keyboard',
          );
          await tester.enterText(key('archive-viewer-search'), 'zzzz');
          await tester.pump(const Duration(milliseconds: 350));
          await until(tester, () => shown('archive-viewer-empty'));
          expectNoOverflow(tester, 'nothing found, keyboard up');
          tester.view.resetViewInsets();
          await tester.enterText(key('archive-viewer-search'), '');
          await tester.pump(const Duration(milliseconds: 350));
          await until(tester, () => shown('archive-viewer-info'));

          // The returns.
          await tester.tap(
            find.descendant(
              of: key('archive-viewer-kind'),
              matching: find.text(l10n(language).docKindReturn),
            ),
          );
          await until(
            tester,
            () => shown('archived-return-${years.lateReturn.returnNo}'),
          );
          expectNoOverflow(tester, 'the returns');

          // ---- An invoice with its return ---------------------------------
          await pumpPhone(
            tester,
            ArchivedInvoiceScreen(reader: reader, invoiceId: years.debt.id!),
            locale: language,
          );
          await until(tester, () => shown('archived-invoice-view'));
          expectNoOverflow(tester, 'an invoice');
          await scrollThrough(
            tester,
            find.byType(ArchivedInvoiceScreen),
            'an invoice',
          );

          // ---- A voided one -------------------------------------------------
          await pumpPhone(
            tester,
            ArchivedInvoiceScreen(reader: reader, invoiceId: years.voided.id!),
            locale: language,
          );
          await until(tester, () => shown('archived-invoice-void-banner'));
          expectNoOverflow(tester, 'a voided invoice');
          await scrollThrough(
            tester,
            find.byType(ArchivedInvoiceScreen),
            'a voided invoice',
          );

          // ---- A return document --------------------------------------------
          await pumpPhone(
            tester,
            ArchivedReturnScreen(
              reader: reader,
              returnId: years.debtReturn.id,
            ),
            locale: language,
          );
          await until(tester, () => shown('archived-return-preview'));
          expectNoOverflow(tester, 'a return document');
          await scrollThrough(
            tester,
            find.byType(ArchivedReturnScreen),
            'a return document',
          );
        } finally {
          await tester.pumpWidget(const SizedBox());
          await tester.runAsync(() async {
            await opened.close();
            await bench.close();
          });
        }
      });
    });
  }
}

AppLocalizations l10n(String language) =>
    lookupAppLocalizations(Locale(language));
