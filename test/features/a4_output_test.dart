import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/config/wholesale.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/licensing/license_service.dart';
import 'package:souqi/core/licensing/license_status.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/core/platform/external_action_bridge.dart';
import 'package:souqi/core/platform/native_bridge.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/vouchers/code_import.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/invoice_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/voucher_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/features/a4/a4_documents.dart';
import 'package:souqi/features/a4/a4_layout.dart';
import 'package:souqi/features/a4/a4_output.dart';
import 'package:souqi/features/debts/debt_output.dart';
import 'package:souqi/features/debts/debt_papers.dart';
import 'package:souqi/features/debts/receipt_screen.dart';
import 'package:souqi/features/debts/report/report_providers.dart';
import 'package:souqi/features/invoice/invoice_actions.dart';
import 'package:souqi/features/invoice/invoice_output.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/invoice/invoice_settings_screen.dart';
import 'package:souqi/features/returns/return_paper.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'a4_test_kit.dart';
import 'invoice_test_utils.dart';
import 'report_test_utils.dart';

/// A license that lets nothing out.
class _LockedLicense implements LicenseService {
  @override
  Future<void> ensureCanPrint() async => throw const LicenseRequiredException(
        LicensedAction.print,
        LicenseStatus(
          mode: LicenseMode.unlicensed,
          reason: UnlicensedReason.trialDaysOver,
          featureMask: 0,
          canSell: false,
          canPrint: false,
        ),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// WHERE AN A4 DOCUMENT GOES (wholesale, app version 1.1.0): the system
/// print dialog, the share sheet, WhatsApp, the phone's storage — through a
/// fake Android bridge and a real database — and that NOTHING changes for a
/// shop that never switched A4 on: the same buttons, the same receipt
/// printer, the same pictures.
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late FakeNativeBridge bridge;
  late Directory outputDir;

  /// Where the card-code key lives in these tests (the Android Keystore in
  /// the app).
  late InMemoryKeyStore keyStore;

  Future<void> settle(WidgetTester tester, [int rounds = 14]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    await tester.pump();
  }

  /// Pumps frames (and lets real async work run) until [done] holds: making
  /// a PDF and writing its file take a variable amount of real time.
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

  /// Waits for the running output action to finish: its button is disabled
  /// while it runs.
  Future<void> untilIdle(
    WidgetTester tester, [
    Key button = const ValueKey('invoice-more'),
  ]) async {
    await tester.pump();
    await until(
      tester,
      () =>
          tester.widget<ButtonStyleButton>(find.byKey(button)).onPressed != null,
    );
    await settle(tester, 30);
  }

  Future<T> db<T extends Object>(
    WidgetTester tester,
    Future<T> Function() action,
  ) async {
    final result = await tester.runAsync(action);
    if (result == null) throw StateError('runAsync returned no result');
    return result;
  }

  Future<void> storeNow(Map<String, String> values) async {
    for (final entry in values.entries) {
      await database.db.insert(
        'settings',
        {'key': entry.key, 'value': entry.value, 'updated_at': 0},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  Future<void> store(WidgetTester tester, Map<String, String> values) => db(
        tester,
        () async {
          await storeNow(values);
          return true;
        },
      );

  Future<String> stored(WidgetTester tester, String key) => db(
        tester,
        () async {
          final rows = await database.db
              .query('settings', where: 'key = ?', whereArgs: [key]);
          return rows.isEmpty ? '<absent>' : rows.single['value'] as String;
        },
      );

  List<Override> overrides({LicenseService? license}) => [
        databaseProvider.overrideWithValue(database),
        nativeBridgeProvider.overrideWithValue(bridge),
        secretKeyStoreProvider.overrideWithValue(keyStore),
        printerRetryWindowProvider.overrideWithValue(Duration.zero),
        outputDirectoryProvider.overrideWithValue(() async => outputDir),
        // The two fonts straight from the assets folder.
        reportFontsProvider.overrideWithValue(testReportFonts),
        if (license != null) licenseServiceProvider.overrideWithValue(license),
      ];

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget home, {
    Locale locale = const Locale('en'),
    LicenseService? license,
  }) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          ...overrides(license: license),
          appLocaleProvider.overrideWith(() => AppLocaleNotifier(locale)),
        ],
        child: MaterialApp(
          locale: locale,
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

  Future<void> pumpBar(WidgetTester tester, Widget bar, {LicenseService? license}) =>
      pumpScreen(
        tester,
        Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: bar)),
        license: license,
      );

  /// The shop switched A4 on, and these kinds of document go out as A4.
  Future<void> a4On(
    WidgetTester tester,
    List<DocumentKind> kinds, {
    Map<String, String> more = const {},
  }) async {
    FeatureGate.switchOn([Feature.a4]);
    await store(tester, {
      SettingsKeys.invoiceLanguage: 'en',
      SettingsKeys.shopName: 'Hope Store',
      for (final kind in kinds) kind.settingsKey: DocumentFormat.a4.db,
      ...more,
    });
  }

  bool isPdf(String path) =>
      String.fromCharCodes(File(path).readAsBytesSync().take(5)) == '%PDF-';

  const printKey = ValueKey('invoice-primary-print');
  const moreKey = ValueKey('invoice-more');
  const noticeKey = ValueKey('a4-output-notice');
  const printerSettings = {
    SettingsKeys.printerMac: 'AA:BB:CC:DD:EE:FF',
    SettingsKeys.printerName: 'XP-80',
  };

  setUp(() async {
    database = await openTestDb();
    bridge = FakeNativeBridge();
    keyStore = InMemoryKeyStore();
    outputDir = await Directory.systemTemp.createTemp('souqi_a4_');
  });

  tearDown(() async {
    FeatureGate.reset();
    await database.close();
    try {
      if (outputDir.existsSync()) outputDir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle for a moment.
    }
  });

  group('the settings', () {
    test('default to the receipt printer for every document', () {
      final s = InvoiceSettings.fromMap(const {});
      for (final kind in DocumentKind.values) {
        expect(s.formatOf(kind), DocumentFormat.thermal);
      }
      expect(s.showPriceLevel, isFalse);
      expect(s.a4Notes, '');
      expect(s.a4SignatureLines, isTrue);
    });

    test('are stored key by key and read back', () {
      final s = const InvoiceSettings()
          .withFormat(DocumentKind.invoice, DocumentFormat.a4)
          .withFormat(DocumentKind.statement, DocumentFormat.a4)
          .copyWith(
            showPriceLevel: true,
            a4Notes: 'Goods are returned within 3 days.',
            a4SignatureLines: false,
          );
      final map = s.toMap();
      expect(map[SettingsKeys.docFormatInvoice], 'A4');
      expect(map[SettingsKeys.docFormatReturn], 'THERMAL');
      expect(map[SettingsKeys.docFormatReceipt], 'THERMAL');
      expect(map[SettingsKeys.docFormatStatement], 'A4');
      expect(map[SettingsKeys.showPriceLevel], '1');
      expect(map[SettingsKeys.a4SignatureLines], '0');

      final back = InvoiceSettings.fromMap(map);
      expect(back.invoiceFormat, DocumentFormat.a4);
      expect(back.returnFormat, DocumentFormat.thermal);
      expect(back.receiptFormat, DocumentFormat.thermal);
      expect(back.statementFormat, DocumentFormat.a4);
      expect(back.showPriceLevel, isTrue);
      expect(back.a4Notes, 'Goods are returned within 3 days.');
      expect(back.a4SignatureLines, isFalse);
      // A value nobody wrote is the receipt printer.
      expect(DocumentFormat.fromDb('PDF'), DocumentFormat.thermal);
      expect(DocumentFormat.fromDb(null), DocumentFormat.thermal);
    });

    test('a stored A4 format counts only while the shop has A4 switched on',
        () {
      final s = const InvoiceSettings()
          .withFormat(DocumentKind.invoice, DocumentFormat.a4);
      // Never switched on (a grocery shop that restored a wholesale backup).
      expect(usesA4(s, DocumentKind.invoice), isFalse);

      FeatureGate.switchOn([Feature.a4]);
      expect(usesA4(s, DocumentKind.invoice), isTrue);
      expect(usesA4(s, DocumentKind.receipt), isFalse);
      expect(usesA4(s, null), isFalse);
      expect(usesA4(null, DocumentKind.invoice), isFalse);

      // Switched on by the shop, but not in its license.
      FeatureGate.applyWithout([Feature.a4]);
      expect(usesA4(s, DocumentKind.invoice), isFalse);
    });
  });

  group('the bridge', () {
    test('printing a PDF tells the PIN locks a system screen is opening',
        () async {
      final events = <String>[];
      final fake = FakeNativeBridge();
      final external = ExternalActionBridge(
        fake,
        onStarting: () => events.add('starting'),
        onNotStarted: () => events.add('not started'),
      );
      expect(await external.printPdf('a.pdf', 'Job', pageCount: 3), isTrue);
      expect(events, ['starting']);
      expect(fake.printedPdfs.single,
          (path: 'a.pdf', jobName: 'Job', pageCount: 3));

      // No print service: nothing came up in front of the app.
      events.clear();
      fake.printDialogOpens = false;
      expect(await external.printPdf('a.pdf', 'Job'), isFalse);
      expect(events, ['starting', 'not started']);

      events.clear();
      fake.printPdfError = const OutputException(OutputFailure.unknown, 'gone');
      await expectLater(
        external.printPdf('a.pdf', 'Job'),
        throwsA(isA<OutputException>()),
      );
      expect(events, ['starting', 'not started']);
    });
  });

  group('A4Output', () {
    ProviderContainer containerOf({LicenseService? license}) {
      final container =
          ProviderContainer(overrides: overrides(license: license));
      addTearDown(container.dispose);
      return container;
    }

    test('stages "-a4.pdf" files; a reprint gets its own name', () async {
      await storeNow({
        SettingsKeys.invoiceLanguage: 'en',
        SettingsKeys.shopName: 'Hope Store',
      });
      final output = containerOf().read(a4OutputProvider);
      final paper = invoiceA4Paper(sypInvoice(lines: 150, invoiceNo: 41));
      expect(output.fileNameOf(paper), 'invoice-41-a4.pdf');
      expect(output.fileNameOf(paper, copy: true), 'invoice-41-a4-copy.pdf');

      expect(await output.printDocument(paper), isTrue);
      final job = bridge.printedPdfs.single;
      expect(job.path, endsWith('invoice-41-a4.pdf'));
      expect(job.jobName, 'Hope Store — Invoice no. 41');
      // The page count the print dialog shows before it has read the file.
      expect(job.pageCount, 4);
      expect(isPdf(job.path), isTrue);

      expect(await output.printDocument(paper, copy: true), isTrue);
      expect(bridge.printedPdfs.last.path, endsWith('invoice-41-a4-copy.pdf'));
      // The original is still there for the print dialog that has it open.
      expect(File(job.path).existsSync(), isTrue);
      // The copy says COPY on its pages: it is not the same file.
      expect(
        File(bridge.printedPdfs.last.path).readAsBytesSync(),
        isNot(File(job.path).readAsBytesSync()),
      );

      // The bytes are the document, built with the app's settings.
      final bytes = await output.pdfBytes(paper);
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      final doc = await output.document(paper);
      expect(doc.document.pdfPageList.pages, hasLength(4));
    });

    test('share, WhatsApp and save carry the PDF', () async {
      await storeNow({SettingsKeys.invoiceLanguage: 'en'});
      final output = containerOf().read(a4OutputProvider);
      final paper = invoiceA4Paper(sypInvoice(invoiceNo: 9));

      await output.sharePdf(paper);
      expect(bridge.shared.single.mimeType, 'application/pdf');
      expect(bridge.shared.single.path, endsWith('invoice-9-a4.pdf'));
      expect(bridge.shared.single.text, 'Invoice no. 9');

      expect(
        await output.sendToWhatsApp(
          paper,
          package: whatsAppPackage,
          internationalPhone: '963944123456',
        ),
        isTrue,
      );
      expect(bridge.whatsAppSends.single.mimeType, 'application/pdf');
      expect(bridge.whatsAppSends.single.path, endsWith('invoice-9-a4.pdf'));

      expect(await output.savePdf(paper), 'Download/Souqi/invoice-9-a4.pdf');
      expect(bridge.saved.single.fileName, 'invoice-9-a4.pdf');
      expect(bridge.saved.single.mimeType, 'application/pdf');
      expect(isPdf(bridge.saved.single.path), isTrue);
    });

    test('nothing goes out without a license', () async {
      final output =
          containerOf(license: _LockedLicense()).read(a4OutputProvider);
      final paper = invoiceA4Paper(sypInvoice());
      final refused = throwsA(
        isA<OutputException>().having(
          (e) => e.failure,
          'failure',
          OutputFailure.licenseRequired,
        ),
      );
      await expectLater(output.printDocument(paper), refused);
      await expectLater(output.sharePdf(paper), refused);
      await expectLater(output.savePdf(paper), refused);
      await expectLater(
        output.sendToWhatsApp(
          paper,
          package: whatsAppPackage,
          internationalPhone: '963944123456',
        ),
        refused,
      );
      expect(bridge.printedPdfs, isEmpty);
      expect(bridge.shared, isEmpty);
      expect(bridge.saved, isEmpty);
      expect(bridge.whatsAppSends, isEmpty);
      // Not even a file was made.
      expect(outputDir.listSync(), isEmpty);
    });
  });

  group('A4 off: the invoice bar is what it always was', () {
    Future<void> expectThermalBar(WidgetTester tester) async {
      expect(find.byKey(noticeKey), findsNothing);
      expect(find.text('Print'), findsOneWidget);
      expect(find.text('Print (A4)'), findsNothing);

      await tester.tap(find.byKey(moreKey));
      await settle(tester);
      expect(find.text('Share as image'), findsOneWidget);
      expect(find.text('Share as PDF'), findsOneWidget);
      expect(find.text('Send on WhatsApp'), findsOneWidget);
      expect(find.text('Save image to phone'), findsOneWidget);
      expect(find.text('Save PDF to phone'), findsOneWidget);
      // The PDF of the receipt strip, under its own name.
      await tester.tap(find.byKey(const ValueKey('invoice-more-savePdf')));
      await untilIdle(tester);
      expect(bridge.saved.single.fileName, 'invoice-41.pdf');

      await tester.tap(find.byKey(printKey));
      await untilIdle(tester);
      expect(bridge.printed, hasLength(1));
      expect(bridge.printed.single.address, 'AA:BB:CC:DD:EE:FF');
      expect(find.text('Sent to the printer'), findsOneWidget);
      expect(bridge.printedPdfs, isEmpty);
      expect(tester.takeException(), isNull);
    }

    testWidgets('the shop never switched A4 on — whatever format is stored',
        (tester) async {
      await store(tester, {
        ...printerSettings,
        for (final kind in DocumentKind.values)
          kind.settingsKey: DocumentFormat.a4.db,
      });
      await pumpBar(tester, InvoiceActions(invoice: sypInvoice(invoiceNo: 41)));
      await expectThermalBar(tester);
    });

    testWidgets('A4 is on, but invoices stay on the receipt printer',
        (tester) async {
      await a4On(
        tester,
        [DocumentKind.statement, DocumentKind.receipt],
        more: printerSettings,
      );
      await pumpBar(tester, InvoiceActions(invoice: sypInvoice(invoiceNo: 41)));
      await expectThermalBar(tester);
    });
  });

  group('A4 invoices', () {
    testWidgets('Print opens the system print dialog on the PDF',
        (tester) async {
      // A receipt printer is set up too — and is left alone.
      await a4On(tester, [DocumentKind.invoice], more: printerSettings);
      await pumpBar(
        tester,
        InvoiceActions(invoice: sypInvoice(lines: 150, invoiceNo: 41)),
      );
      expect(find.byKey(noticeKey), findsOneWidget);
      expect(find.text('Print (A4)'), findsOneWidget);

      await tester.tap(find.byKey(printKey));
      await untilIdle(tester);
      expect(tester.takeException(), isNull);
      final job = bridge.printedPdfs.single;
      expect(job.path, endsWith('invoice-41-a4.pdf'));
      expect(job.jobName, 'Hope Store — Invoice no. 41');
      expect(job.pageCount, 4);
      expect(isPdf(job.path), isTrue);
      // Nothing went to the receipt printer, and nothing claims it did.
      expect(bridge.printed, isEmpty);
      expect(find.text('Sent to the printer'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a phone without a print service says so', (tester) async {
      await a4On(tester, [DocumentKind.invoice]);
      bridge.printDialogOpens = false;
      await pumpBar(tester, InvoiceActions(invoice: sypInvoice()));
      await tester.tap(find.byKey(printKey));
      await untilIdle(tester);
      expect(
        find.text(
          'This phone has no print service. Share or save the PDF instead.',
        ),
        findsOneWidget,
      );

      // A file that cannot be handed over is an error, not a silence.
      bridge
        ..printDialogOpens = true
        ..printPdfError =
            const OutputException(OutputFailure.unknown, 'PRINT_FAILED');
      await tester.tap(find.byKey(printKey));
      await untilIdle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.textContaining('PRINT_FAILED'), findsOneWidget);
      expect(bridge.printedPdfs, hasLength(1));
    });

    testWidgets('"More" offers the PDF three ways, and no pictures',
        (tester) async {
      await a4On(tester, [DocumentKind.invoice]);
      await pumpBar(tester, InvoiceActions(invoice: sypInvoice(invoiceNo: 9)));

      await tester.tap(find.byKey(moreKey));
      await settle(tester);
      expect(find.text('Share as PDF'), findsOneWidget);
      expect(find.text('Send on WhatsApp'), findsOneWidget);
      expect(find.text('Save PDF to phone'), findsOneWidget);
      expect(find.text('Share as image'), findsNothing);
      expect(find.text('Save image to phone'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('invoice-more-sharePdf')));
      await untilIdle(tester);
      final share = bridge.shared.single;
      expect(share.mimeType, 'application/pdf');
      expect(share.path, endsWith('invoice-9-a4.pdf'));
      expect(share.text, 'Hope Store — Invoice no. 9');
      expect(isPdf(share.path), isTrue);

      await tester.tap(find.byKey(moreKey));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('invoice-more-savePdf')));
      await untilIdle(tester);
      expect(bridge.saved.single.fileName, 'invoice-9-a4.pdf');
      expect(bridge.saved.single.mimeType, 'application/pdf');
      expect(
        find.text('Saved to Download/Souqi/invoice-9-a4.pdf'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('output mode Share: Share as PDF is the main button',
        (tester) async {
      await a4On(
        tester,
        [DocumentKind.invoice],
        more: {SettingsKeys.outputMode: 'BOTH'},
      );
      await pumpBar(tester, InvoiceActions(invoice: sypInvoice(invoiceNo: 9)));
      const shareKey = ValueKey('invoice-primary-sharePdf');
      expect(find.byKey(printKey), findsOneWidget);
      expect(find.byKey(shareKey), findsOneWidget);
      expect(find.byKey(const ValueKey('invoice-primary-shareImage')),
          findsNothing);

      await tester.tap(find.byKey(shareKey));
      await untilIdle(tester);
      expect(bridge.shared.single.path, endsWith('invoice-9-a4.pdf'));
    });

    testWidgets('a customer phone sends the PDF to that WhatsApp chat',
        (tester) async {
      await a4On(tester, [DocumentKind.invoice]);
      await pumpBar(
        tester,
        InvoiceActions(invoice: sypInvoice(customerPhone: '0944 123 456')),
      );
      const whatsAppKey = ValueKey('invoice-whatsapp');
      await tester.tap(find.byKey(whatsAppKey));
      await untilIdle(tester);
      final send = bridge.whatsAppSends.single;
      expect(send.phone, '963944123456');
      expect(send.package, whatsAppPackage);
      expect(send.mimeType, 'application/pdf');
      expect(send.path, endsWith('invoice-7-a4.pdf'));
      expect(bridge.shared, isEmpty);

      // The chat cannot be opened directly: the share sheet, with the PDF.
      bridge.whatsAppOpens = false;
      await tester.tap(find.byKey(whatsAppKey));
      await untilIdle(tester);
      expect(bridge.shared.single.mimeType, 'application/pdf');

      // No WhatsApp at all: the same.
      bridge.installedWhatsApp = const [];
      await tester.tap(find.byKey(whatsAppKey));
      await untilIdle(tester);
      expect(bridge.shared, hasLength(2));
      expect(bridge.shared.last.path, endsWith('invoice-7-a4.pdf'));
    });

    testWidgets('a reprint from the archive is a COPY file', (tester) async {
      await a4On(tester, [DocumentKind.invoice]);
      await pumpBar(
        tester,
        InvoiceActions(invoice: sypInvoice(invoiceNo: 9), copy: true),
      );
      await tester.tap(find.byKey(printKey));
      await untilIdle(tester);
      expect(bridge.printedPdfs.single.path, endsWith('invoice-9-a4-copy.pdf'));
    });

    testWidgets('the Arabic invoice language makes an Arabic job',
        (tester) async {
      await a4On(
        tester,
        [DocumentKind.invoice],
        more: {
          SettingsKeys.invoiceLanguage: 'ar',
          SettingsKeys.shopName: 'متجر الأمل',
        },
      );
      // The APP is in English: the paper follows the invoice language.
      await pumpBar(tester, InvoiceActions(invoice: sypInvoice(invoiceNo: 9)));
      await tester.tap(find.byKey(printKey));
      await untilIdle(tester);
      expect(tester.takeException(), isNull);
      expect(bridge.printedPdfs.single.jobName, 'متجر الأمل — فاتورة رقم 9');
      expect(isPdf(bridge.printedPdfs.single.path), isTrue);
    });

    testWidgets('a locked license is told, and nothing is printed',
        (tester) async {
      await a4On(tester, [DocumentKind.invoice]);
      await pumpBar(
        tester,
        InvoiceActions(invoice: sypInvoice()),
        license: _LockedLicense(),
      );
      await tester.tap(find.byKey(printKey));
      await untilIdle(tester);
      expect(tester.takeException(), isNull);
      expect(
        find.text('Printing and sharing are locked until Souqi is activated.'),
        findsOneWidget,
      );
      expect(bridge.printedPdfs, isEmpty);
    });
  });

  group('A4 returns, receipts and statements', () {
    const paperPrint = ValueKey('paper-primary-print');
    const paperMore = ValueKey('paper-more');

    final receipt = ReceiptData(
      payment: DebtEntry(
        id: 9,
        customerId: 1,
        type: DebtEntryType.payment,
        direction: -1,
        amountBaseMinor: 4000,
        paymentMethod: PaymentMethod.cash,
        receiptNo: 37,
        balanceBeforeBaseMinor: 10000,
        createdAt: DateTime(2026, 11, 25, 14, 35),
        recordedAt: DateTime(2026, 11, 25, 14, 35),
      ),
      customerName: 'Ahmad Hasan',
      customerPhone: '0944 123 456',
      baseCurrencyCode: 'SYP',
    );

    StatementData statement() {
      final at = DateTime(2026, 11, 5);
      final entry = DebtEntry(
        id: 1,
        customerId: 1,
        type: DebtEntryType.debt,
        direction: 1,
        amountBaseMinor: 8000,
        invoiceNo: 152,
        createdAt: at,
        recordedAt: at,
      );
      return StatementData(
        statement: AccountStatement(
          from: DateTime(2026, 11),
          to: DateTime(2026, 12),
          openingBalanceBaseMinor: 15000,
          lines: [LedgerLine(entry: entry, balanceAfterBaseMinor: 23000)],
        ),
        customerName: 'Ahmad Hasan',
        baseCurrencyCode: 'SYP',
        printedAt: DateTime(2026, 11, 25, 16),
      );
    }

    final saleReturn = InvoiceReturn(
      id: 5,
      returnNo: 12,
      invoiceId: 3,
      invoiceNo: 152,
      createdAt: DateTime(2026, 11, 27, 16, 30),
      currencyCode: 'SYP',
      baseCurrencyCode: 'SYP',
      rate: RateFraction.one,
      refundMinor: 1000,
      refundBaseMinor: 1000,
      method: RefundMethod.cash,
      cashMinor: 1000,
      debtMinor: 0,
      creditMinor: 0,
      items: const [
        InvoiceReturnItem(
          id: 2,
          invoiceItemId: 2,
          productName: 'Tea',
          kind: ProductKind.goods,
          qtyThousandths: 1000,
          grossMinor: 1000,
          refundMinor: 1000,
        ),
      ],
    );

    testWidgets('each kind follows its own switch', (tester) async {
      // Receipts on A4; returns and statements on the receipt printer.
      await a4On(tester, [DocumentKind.receipt], more: printerSettings);
      await pumpBar(tester, PaperActions(paper: returnPaper(saleReturn)));
      expect(find.byKey(noticeKey), findsNothing);
      expect(find.text('Print'), findsOneWidget);
      await tester.tap(find.byKey(paperPrint));
      await untilIdle(tester, paperMore);
      expect(bridge.printed, hasLength(1));
      expect(bridge.printedPdfs, isEmpty);

      await pumpBar(tester, PaperActions(paper: receiptPaper(receipt)));
      expect(find.byKey(noticeKey), findsOneWidget);
      expect(find.text('Print (A4)'), findsOneWidget);
      await tester.tap(find.byKey(paperPrint));
      await untilIdle(tester, paperMore);
      expect(tester.takeException(), isNull);
      expect(bridge.printed, hasLength(1));
      final job = bridge.printedPdfs.single;
      expect(job.path, endsWith('receipt-37-a4.pdf'));
      expect(job.jobName, 'Hope Store — Receipt no. 37');
      expect(job.pageCount, 1);
      expect(isPdf(job.path), isTrue);
    });

    testWidgets('a return: print, share and save the A4 PDF', (tester) async {
      await a4On(tester, [DocumentKind.saleReturn]);
      await pumpBar(tester, PaperActions(paper: returnPaper(saleReturn)));
      expect(find.byKey(noticeKey), findsOneWidget);

      await tester.tap(find.byKey(paperPrint));
      await untilIdle(tester, paperMore);
      expect(bridge.printedPdfs.single.path, endsWith('return-12-a4.pdf'));
      expect(
        bridge.printedPdfs.single.jobName,
        'Hope Store — Return no. 12 — From invoice 152',
      );

      await tester.tap(find.byKey(paperMore));
      await settle(tester);
      expect(find.text('Share as image'), findsNothing);
      expect(find.text('Save image to phone'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('paper-more-sharePdf')));
      await untilIdle(tester, paperMore);
      expect(bridge.shared.single.path, endsWith('return-12-a4.pdf'));
      expect(bridge.shared.single.mimeType, 'application/pdf');

      await tester.tap(find.byKey(paperMore));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('paper-more-savePdf')));
      await untilIdle(tester, paperMore);
      expect(bridge.saved.single.fileName, 'return-12-a4.pdf');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a statement: the PDF, also as a copy; no print service',
        (tester) async {
      await a4On(tester, [DocumentKind.statement]);
      await pumpBar(
        tester,
        PaperActions(
          paper: statementPaper(statement(), customerId: 4),
          copy: true,
        ),
      );
      await tester.tap(find.byKey(paperPrint));
      await untilIdle(tester, paperMore);
      final job = bridge.printedPdfs.single;
      expect(job.path, endsWith('statement-4-20261125-a4-copy.pdf'));
      expect(job.jobName, 'Hope Store — Account statement — Ahmad Hasan');

      bridge.printDialogOpens = false;
      await tester.tap(find.byKey(paperPrint));
      await untilIdle(tester, paperMore);
      expect(
        find.text(
          'This phone has no print service. Share or save the PDF instead.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a receipt goes to the customer\'s WhatsApp as a PDF',
        (tester) async {
      await a4On(tester, [DocumentKind.receipt]);
      await pumpBar(tester, PaperActions(paper: receiptPaper(receipt)));
      await tester.tap(find.byKey(const ValueKey('paper-whatsapp')));
      await untilIdle(tester, paperMore);
      final send = bridge.whatsAppSends.single;
      expect(send.phone, '963944123456');
      expect(send.mimeType, 'application/pdf');
      expect(send.path, endsWith('receipt-37-a4.pdf'));
    });
  });

  group('A4 and card codes', () {
    const pin = '2580';
    final pinDialog = find.byKey(const ValueKey('pin-entry-dialog'));

    /// A card sold from code stock, a PIN, and one sale of two cards.
    Future<Invoice> sellCards() async {
      final cipher = CodeCipher(keyStore);
      final cardId = await insertProduct(
        database.db,
        name: 'Card 5000',
        kind: 'SERVICE',
        soldFromCodeStock: 1,
      );
      await VoucherRepository(database.db, cipher).addBatch(
        productId: cardId,
        parsed: parseCodeList(
          '1111222233334444\n5555666677778888',
          columns: CodeColumns.codeOnly,
        ),
      );
      await PinRepository(SettingsRepository(database.db)).set(pin);
      return InvoiceRepository(database.db, codeCipher: cipher).save(
        Invoice.fromCart(
          cart: const Cart().add(CartLine(
            productId: cardId,
            name: 'Card 5000',
            kind: ProductKind.service,
            unitPriceMinor: 5000,
            priceCurrencyCode: 'SYP',
            qtyThousandths: 2000,
            codeStock: true,
          )),
          ctx: CurrencyContext.of([syp], baseCode: 'SYP'),
          createdAt: DateTime.now().toUtc(),
        ),
      );
    }

    Future<List<Map<String, Object?>>> reprints(WidgetTester tester) => db(
          tester,
          () => database.db.query(
            'audit_log',
            where: 'action = ?',
            whereArgs: ['INVOICE_REPRINT'],
          ),
        );

    test('the A4 page lists the sold codes in the clear', () async {
      final invoice = await sellCards();
      final container = ProviderContainer(overrides: overrides());
      addTearDown(container.dispose);
      final codes =
          await container.read(invoiceOutputProvider).codesOf(invoice);
      expect(codes, hasLength(2));
      final capture = await A4Capture.of(
        (fonts) => buildA4Invoice(
          invoice,
          context: A4Context(
            settings: const InvoiceSettings(language: 'en'),
            currencies: testCurrencies,
            fonts: fonts,
          ),
          codes: codes,
        ),
      );
      expect(capture.warnings, isEmpty);
      expect(capture.text, contains('Card codes'));
      expect(capture.text, contains('1111 2222 3333 4444'));
      expect(capture.text, contains('5555 6666 7777 8888'));
    });

    testWidgets('the first A4 output is the original; the next asks for the '
        'PIN, is a COPY and is logged', (tester) async {
      await a4On(tester, [DocumentKind.invoice]);
      final invoice = await db(tester, sellCards);
      await pumpBar(tester, InvoiceActions(invoice: invoice));
      final original = 'invoice-${invoice.invoiceNo}-a4.pdf';
      final copy = 'invoice-${invoice.invoiceNo}-a4-copy.pdf';

      // The print dialog never came up: that was not an output.
      bridge.printDialogOpens = false;
      await tester.tap(find.byKey(printKey));
      await untilIdle(tester);
      expect(bridge.printedPdfs.single.path, endsWith(original));

      // The original: no PIN, no mark, nothing in the log.
      bridge.printDialogOpens = true;
      await tester.tap(find.byKey(printKey));
      await untilIdle(tester);
      expect(pinDialog, findsNothing);
      expect(bridge.printedPdfs, hasLength(2));
      expect(bridge.printedPdfs.last.path, endsWith(original));
      expect(await reprints(tester), isEmpty);

      // Again: the PIN first. Backing out prints nothing.
      await tester.tap(find.byKey(printKey));
      await until(tester, () => pinDialog.evaluate().isNotEmpty);
      await tester.tap(find.descendant(
        of: pinDialog,
        matching: find.text('Cancel'),
      ));
      await untilIdle(tester);
      expect(bridge.printedPdfs, hasLength(2));
      expect(await reprints(tester), isEmpty);

      // With the PIN: a COPY file, and a line in the audit log.
      await tester.tap(find.byKey(printKey));
      await until(tester, () => pinDialog.evaluate().isNotEmpty);
      await tester.enterText(
        find.byKey(const ValueKey('pin-entry-field')),
        pin,
      );
      await tester.tap(find.byKey(const ValueKey('pin-entry-ok')));
      await until(tester, () => bridge.printedPdfs.length == 3);
      await untilIdle(tester);
      expect(tester.takeException(), isNull);
      expect(bridge.printedPdfs.last.path, endsWith(copy));
      final logged = await reprints(tester);
      expect(logged, hasLength(1));
      expect(logged.single['details'], contains('"output":"print"'));
      expect(logged.single['details'], contains('"count":2'));
      expect(logged.single['product_name'], 'Card 5000');
    });
  });

  group('invoice settings', () {
    /// Scrolls the settings list until [finder] is built and on screen.
    Future<void> reveal(WidgetTester tester, Finder finder) async {
      // The form's own list (a text field is a Scrollable too, and the
      // preview above the form scrolls as well).
      final list = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;
      for (var i = 0; i < 40 && finder.evaluate().isEmpty; i++) {
        await tester.drag(list, const Offset(0, -250));
        await settle(tester, 2);
      }
      // Not below: it was scrolled past (the list builds only what shows).
      for (var i = 0; i < 80 && finder.evaluate().isEmpty; i++) {
        await tester.drag(list, const Offset(0, 250));
        await settle(tester, 2);
      }
      await tester.ensureVisible(finder);
      await settle(tester, 2);
    }

    Finder segment(DocumentKind kind, String label) => find.descendant(
          of: find.byKey(ValueKey('doc-format-${kind.name}')),
          matching: find.text(label),
        );

    testWidgets('a shop without A4 sees no document formats, and no price '
        'level switch', (tester) async {
      tester.view.physicalSize = const Size(1200, 16000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await store(tester, {SettingsKeys.docFormatInvoice: 'A4'});
      await pumpScreen(tester, const InvoiceSettingsScreen());
      // (pumpScreen sets its own window; make the whole page build again.)
      tester.view.physicalSize = const Size(1200, 16000);
      await settle(tester);
      // The section before it is there; this one is not.
      expect(find.byKey(const ValueKey('output-mode')), findsOneWidget);
      expect(find.text('Document format'), findsNothing);
      expect(find.byKey(const ValueKey('doc-format-invoice')), findsNothing);
      expect(find.byKey(const ValueKey('a4-notes')), findsNothing);
      expect(find.byKey(const ValueKey('a4-sample-print')), findsNothing);
      expect(find.byKey(const ValueKey('toggle-price-level')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('choosing A4 for a document stores it and opens what the A4 '
        'page adds', (tester) async {
      FeatureGate.switchOn([Feature.a4]);
      await pumpScreen(tester, const InvoiceSettingsScreen());
      await reveal(tester, find.text('Document format'));
      for (final label in [
        'Invoices',
        'Returns',
        'Payment receipts',
        'Account statements',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      // Everything on the receipt printer: nothing A4 to set up yet.
      expect(find.byKey(const ValueKey('a4-notes')), findsNothing);
      expect(find.byKey(const ValueKey('a4-sample-print')), findsNothing);

      await reveal(tester, segment(DocumentKind.statement, 'A4'));
      await tester.tap(segment(DocumentKind.statement, 'A4'));
      await settle(tester);
      expect(await stored(tester, SettingsKeys.docFormatStatement), 'A4');
      // Only the one that was touched.
      expect(await stored(tester, SettingsKeys.docFormatInvoice), isNot('A4'));

      await reveal(tester, find.byKey(const ValueKey('a4-notes')));
      await tester.enterText(
        find.byKey(const ValueKey('a4-notes')),
        'Goods are returned within 3 days.',
      );
      await settle(tester);
      expect(
        await stored(tester, SettingsKeys.a4Notes),
        'Goods are returned within 3 days.',
      );

      await reveal(tester, find.byKey(const ValueKey('a4-signature-lines')));
      await tester.tap(find.byKey(const ValueKey('a4-signature-lines')));
      await settle(tester);
      expect(await stored(tester, SettingsKeys.a4SignatureLines), '0');

      // Back to the receipt printer: the A4 extras go away, their values
      // stay stored.
      await reveal(tester, segment(DocumentKind.statement, 'Thermal'));
      await tester.tap(segment(DocumentKind.statement, 'Thermal'));
      await settle(tester);
      expect(await stored(tester, SettingsKeys.docFormatStatement), 'THERMAL');
      expect(find.byKey(const ValueKey('a4-notes')), findsNothing);
      expect(
        await stored(tester, SettingsKeys.a4Notes),
        'Goods are returned within 3 days.',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('"Print an A4 sample" opens the print dialog on a sample '
        'invoice', (tester) async {
      await a4On(tester, [DocumentKind.invoice]);
      await pumpScreen(tester, const InvoiceSettingsScreen());
      final sample = find.byKey(const ValueKey('a4-sample-print'));
      await reveal(tester, sample);
      await tester.tap(sample);
      await until(tester, () => bridge.printedPdfs.isNotEmpty);
      await settle(tester, 20);
      expect(tester.takeException(), isNull);
      final job = bridge.printedPdfs.single;
      expect(job.path, endsWith('-a4.pdf'));
      expect(job.jobName, startsWith('Hope Store — Invoice no. '));
      expect(isPdf(job.path), isTrue);
      expect(find.byType(SnackBar), findsNothing);

      bridge.printDialogOpens = false;
      await tester.tap(sample);
      await until(tester, () => bridge.printedPdfs.length == 2);
      await settle(tester, 20);
      expect(
        find.text(
          'This phone has no print service. Share or save the PDF instead.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('"Show the price level" appears with price levels, and is '
        'stored', (tester) async {
      FeatureGate.switchOn([Feature.priceLevels]);
      await pumpScreen(tester, const InvoiceSettingsScreen());
      // Price levels alone bring no document formats.
      expect(find.text('Document format'), findsNothing);
      final toggle = find.byKey(const ValueKey('toggle-price-level'));
      await reveal(tester, toggle);
      expect(find.text('Show the price level'), findsOneWidget);
      expect(await stored(tester, SettingsKeys.showPriceLevel), '<absent>');
      await tester.tap(toggle);
      await settle(tester);
      expect(await stored(tester, SettingsKeys.showPriceLevel), '1');
      expect(tester.takeException(), isNull);
    });
  });
}
