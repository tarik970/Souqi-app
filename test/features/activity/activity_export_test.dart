import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/reports/xlsx_writer.dart';
import 'package:souqi/data/repositories/activity_repository.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';

import 'package:souqi/domain/models/activity.dart';

import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/activity/activity_export.dart';
import 'package:souqi/features/debts/report/report_providers.dart';
import 'package:souqi/features/invoice/invoice_output.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/security/audit_providers.dart';
import 'package:souqi/features/users/user_session.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/db_test_utils.dart';
import '../invoice_test_utils.dart';
import '../permissions/permissions_test_kit.dart';
import '../report_test_utils.dart';

/// THE LOG AS A FILE (app 2.0.4): exactly the lines of the filter and of the
/// reader's scope, amounts as numbers, and a note when it was cut.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    for (final language in ['ar', 'en', 'tr']) {
      await initializeDateFormatting(language);
    }
  });

  String sheetOf(List<int> bytes) {
    final file = ZipDecoder()
        .decodeBytes(bytes)
        .files
        .firstWhere((file) => file.name == 'xl/worksheets/sheet1.xml');
    return utf8.decode(file.content as List<int>);
  }

  int rowsOf(String sheet) => RegExp('<row ').allMatches(sheet).length;

  ActivityFile file({
    String language = 'en',
    int lines = 2,
    bool cut = false,
    bool several = true,
  }) =>
      ActivityFile(
        shopName: 'متجر النور',
        language: language,
        lines: [
          for (var i = 0; i < lines; i++)
            ActivityFileLine(
              at: DateTime(2026, 12, 20, 10, i % 60),
              user: 'Sami',
              device: 'B · Counter 2',
              what: 'Invoice voided',
              details: 'Reason: خطأ في الزبون · B-$i',
              amountMinor: i.isEven ? 1500 + i : null,
            ),
        ],
        filter: 'Voids',
        madeAt: DateTime(2026, 12, 20, 18),
        withUsers: several,
        withDevices: several,
        cut: cut,
        symbol: 'ل.س',
      );

  AppLocalizations l10n(String language) =>
      lookupAppLocalizations(Locale(language));

  test('Excel: a heading, a row for each line, the amount a number', () {
    final sheet = sheetOf(buildActivityXlsx(file(), l10n('en')));
    expect(rowsOf(sheet), 3);
    expect(sheet, contains('B · Counter 2'));
    expect(sheet, contains('خطأ في الزبون'));
    expect(
      sheet,
      contains('s="${XlsxStyle.money.index}"><v>1500</v></c>'),
    );
    expect(sheet, isNot(contains('newest lines')));
    // One user, one device: no columns that say the same in every row.
    final alone = sheetOf(buildActivityXlsx(file(several: false), l10n('en')));
    expect(alone, isNot(contains('Counter 2')));
    expect(alone, isNot(contains('Sami')));
  });

  test('a file that was cut says so, in Excel and in the PDF', () async {
    final sheet = sheetOf(buildActivityXlsx(file(cut: true), l10n('en')));
    expect(rowsOf(sheet), 4);
    expect(sheet, contains('newest lines (lines: 2)'));
  });

  for (final language in ['ar', 'en', 'tr']) {
    test('PDF ($language): the most lines a file holds, on many pages',
        () async {
      final document = await buildActivityPdf(
        file(language: language, lines: activityPdfLines, cut: true),
        l10n(language),
        await testReportFonts(),
      );
      final bytes = await document.save();
      expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
      expect(document.document.pdfPageList.pages.length, greaterThan(20));
    });
  }

  group('what is shared', () {
    late PermShop shop;
    late Directory folder;
    late FakeNativeBridge bridge;

    setUp(() async {
      shop = await PermShop.open();
      folder = await Directory.systemTemp.createTemp('souqi_activity_export');
      bridge = FakeNativeBridge();
      FeatureGate.switchOn([Feature.users, Feature.customers]);
      final db = shop.database.db;
      await emptyAuditLog(db);
      for (final (user, action, amount) in [
        (shop.cashier, AuditAction.invoiceVoid, 1111),
        (shop.manager, AuditAction.invoiceVoid, 2222),
        (shop.manager, AuditAction.cashIn, 3333),
      ]) {
        await SyncRepository(db).setCurrentUser(user.id);
        await AuditRepository(db).log(action, amountMinor: amount);
      }
      await SyncRepository(db).setCurrentUser(null);
    });
    tearDown(() async {
      FeatureGate.reset();
      await shop.close();
      await folder.delete(recursive: true);
    });

    Future<ProviderContainer> container() async {
      final session =
          await UserSession.load(shop.database.db, keepUserId: shop.owner.id);
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(shop.database),
          nativeBridgeProvider.overrideWithValue(bridge),
          outputDirectoryProvider.overrideWithValue(() async => folder),
          reportFontsProvider.overrideWithValue(testReportFonts),
          userSessionProvider.overrideWith(() => UserSessionNotifier(session)),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('Excel: the filter\'s lines and no other', () async {
      final c = await container();
      final made = await c.read(activityExporterProvider).share(
            (
              filter: const ActivityFilter(kind: ActivityKind.voids),
              reader: ActivityReader.everything,
            ),
            pdf: false,
          );
      expect(made.lines, hasLength(2));
      expect(made.cut, isFalse);
      expect(made.filter, isNotEmpty);
      final shared = bridge.shared.single;
      expect(shared.path, endsWith('.xlsx'));
      expect(shared.mimeType, XlsxWorkbook.mimeType);
      final sheet = sheetOf(await File(shared.path).readAsBytes());
      expect(rowsOf(sheet), 3);
      expect(sheet, contains('1111'));
      expect(sheet, contains('2222'));
      expect(sheet, isNot(contains('3333')));
    });

    test('never more than the reader may see: one user\'s lines, whatever the '
        'filter asks for', () async {
      final scope =
          (await ActivityRepository(shop.database.db)
              .scopeOfUser(shop.cashier.id!))!;
      final c = await container();
      final reader = ActivityReader(scope: scope, userId: shop.manager.id);
      for (final (filter, count) in [
        (ActivityFilter.none, 1),
        (ActivityFilter(userId: shop.manager.id), 0),
      ]) {
        final made = await c.read(activityExporterProvider).share(
              (filter: filter, reader: reader),
              pdf: true,
            );
        expect(made.lines, hasLength(count));
      }
      expect(bridge.shared.first.path, endsWith('.pdf'));
      expect(bridge.shared.first.mimeType, 'application/pdf');
      expect(
        latin1.decode(
          (await File(bridge.shared.first.path).readAsBytes()).sublist(0, 5),
        ),
        '%PDF-',
      );
    });
  });
}
