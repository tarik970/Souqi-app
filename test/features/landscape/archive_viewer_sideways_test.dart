import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/features/backup/backup_providers.dart';
import 'package:souqi/features/customers/customers_providers.dart';
import 'package:souqi/features/debts/report/report_providers.dart';
import 'package:souqi/features/year_archive/archive_viewer_screen.dart';
import 'package:souqi/features/year_archive/year_archive_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/correction_test_kit.dart';
import '../../data/year_archive_test_kit.dart';
import '../report_test_utils.dart';
import 'landscape_kit.dart';

/// A PHONE HELD SIDEWAYS (app 1.4.5): AN OPENED ARCHIVE FILE of a past year
/// — its list with the search box, one of its invoices and one of its
/// returns. They need a real archive file (a year of a shop exported and
/// opened again), which is why they are not one line of the matrix beside
/// this file. What is looked at is in landscape_kit.dart.
void main() {
  setUpAll(setUpSideways);

  late TestShop shop;
  late ArchiveYears years;

  setUp(() async {
    shop = await TestShop.open();
    years = await ArchiveYears.seed(shop);
    // The codes of the cards were written with the shop's own key.
    sidewaysKeys = shop.keyStore;
  });
  tearDown(() async {
    RegionFormats.reset();
    await shop.close();
  });

  testWidgets('sideways: an opened archive file — its list, an invoice and '
      'a return of it', (tester) async {
    resetSidewaysAtEnd(tester);
    late ArchiveBench bench;
    final opened = (await tester.runAsync(() async {
      bench = await ArchiveBench.open();
      final run = await bench.archive(shop.db);
      final extracted = await bench.service.inspect(bench.out(run.fileName));
      final opened =
          await bench.service.open(extracted, ArchiveBench.password);
      await extracted.discard();
      return opened;
    }))!;
    final reader = ArchiveReader(opened);
    final problems = SidewaysProblems();

    /// Frames and real time until [key] is drawn (the file is read from the
    /// disk; a paper is rendered).
    Future<void> shown(String key) async {
      final finder = find.byKey(ValueKey(key));
      for (var i = 0; i < 300 && finder.evaluate().isEmpty; i++) {
        await sidewaysSettle(tester, 1);
      }
      expect(
        finder,
        findsWidgets,
        reason: 'waited for $key; on the screen: '
            '${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).take(40).toList()}',
      );
      await sidewaysSettle(tester, 3);
    }

    try {
      for (final language in sidewaysLanguages) {
        // (name, screen, what is drawn when it is ready, a row further
        // down that must be reached by scrolling.)
        for (final (name, screen, ready, reach)
            in <(String, Widget, String, String?)>[
          (
            'the list',
            ArchiveViewerScreen(opened: opened),
            // Sideways the search and the two kinds are the list's first
            // rows: the invoices come after them, one drag away.
            'archive-viewer-kind',
            'archived-invoice-${years.late_.invoiceNo}',
          ),
          (
            'an invoice',
            ArchivedInvoiceScreen(reader: reader, invoiceId: years.debt.id!),
            // (Its paper is under its head: one drag away, as the rows.)
            'archived-invoice-number',
            null,
          ),
          (
            'a return',
            ArchivedReturnScreen(
              reader: reader,
              returnId: years.debtReturn.id,
            ),
            'archived-return-number',
            null,
          ),
        ]) {
          turnSideways(tester, sidewaysPhones.first);
          tester.platformDispatcher.textScaleFactorTestValue = 1.0;
          await pumpSideways(
            tester,
            screen,
            database: shop.database,
            language: language,
            overrides: [
              databaseFactoryProvider.overrideWithValue(databaseFactoryFfi),
              reportPlatformProvider.overrideWithValue(FakeReportPlatform()),
              archiveWorkDirProvider.overrideWithValue(
                () async => Directory(p.join(bench.root.path, 'work')),
              ),
              backupIterationsProvider
                  .overrideWithValue(ArchiveBench.iterations),
              clockProvider.overrideWithValue(() => ArchiveYears.now),
            ],
          );
          await shown(ready);
          collectExceptions(tester, problems, '$language $name, first frame');
          await checkSideways(tester, problems, language: '$language $name');
          if (reach != null) {
            final row = find.byKey(ValueKey(reach));
            // (The check above leaves a list at its end: from its top.)
            tester
                .state<ScrollableState>(
                  find
                      .descendant(
                        of: find.byKey(const ValueKey('archive-viewer')),
                        matching: find.byType(Scrollable),
                      )
                      .first,
                )
                .position
                .jumpTo(0);
            await sidewaysSettle(tester, 2);
            for (var i = 0; i < 40 && row.evaluate().isEmpty; i++) {
              await tester.dragFrom(
                const Offset(320, 300),
                const Offset(0, -150),
              );
              await sidewaysSettle(tester, 2);
            }
            expect(
              row,
              findsWidgets,
              reason: '$language $name: its rows are reached by scrolling; '
                  'window ${tester.view.physicalSize / tester.view.devicePixelRatio}, '
                  'keyboard ${tester.view.viewInsets.bottom}, list at '
                  '${tester.state<ScrollableState>(find.descendant(of: find.byKey(const ValueKey('archive-viewer')), matching: find.byType(Scrollable)).first).position}; '
                  'on the screen: ${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).take(30).toList()}',
            );
            collectExceptions(tester, problems, '$language $name, scrolled');
          }
        }
      }
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await opened.close();
        await bench.close();
      });
    }
    problems.expectNone();
  });
}
