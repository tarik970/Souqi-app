import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/document_number.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/repositories/archive_repository.dart';
import 'package:souqi/data/repositories/counter_repository.dart';
import 'package:souqi/data/repositories/debt_report_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/features/a4/a4_documents.dart';
import 'package:souqi/features/a4/a4_layout.dart';
import 'package:souqi/features/archive/archive_screen.dart';
import 'package:souqi/features/archive/invoice_detail_screen.dart';
import 'package:souqi/features/debts/debt_papers.dart';
import 'package:souqi/features/debts/debt_text.dart';
import 'package:souqi/features/debts/receipt_screen.dart';
import 'package:souqi/features/debts/report/debt_report_pdf.dart';
import 'package:souqi/features/debts/report/debt_report_xlsx.dart';
import 'package:souqi/features/invoice/invoice_actions.dart';
import 'package:souqi/features/invoice/invoice_output.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/invoice/invoice_view.dart';
import 'package:souqi/features/returns/return_paper.dart';
import 'package:souqi/features/security/audit_log_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/correction_test_kit.dart';
import '../data/db_test_utils.dart';
import 'a4_test_kit.dart';
import 'invoice_test_utils.dart';

/// A DOCUMENT'S NUMBER IS SHOWN AS ITS SERIES NUMBER (app 1.4.0).
///
/// Every document number is stored as `device_no × 1,000,000,000 + series`.
/// On device 1 the first invoice is stored as 1000000001 — and a person
/// reads, prints, shares, exports and searches it as "1" ("B-1" when the
/// device numbers under the prefix B). Here a real database is made device
/// 1, a sale, a payment, a return and a shift are written through the
/// repositories, and every way the app has of saying their numbers is asked
/// what it says.
///
/// (The arithmetic and the models' getters: test/core/format/
/// series_number_test.dart. That no screen formats a stored number:
/// test/core/format/series_number_guard_test.dart.)
void main() {
  setUpAll(sqfliteFfiInit);
  tearDown(FeatureGate.reset);

  const first = deviceNumberSpan + 1; // 1000000001

  final lri = String.fromCharCode(0x2066);
  final pdi = String.fromCharCode(0x2069);
  String pinned(String number) => '$lri$number$pdi';

  final en = lookupAppLocalizations(const Locale('en'));
  const paper = InvoiceSettings(language: 'en', shopName: 'Al-Baraka');

  /// Makes [db] the database of device [deviceNo]: its identity, and its
  /// four counters at the foot of its own block of numbers.
  Future<void> becomeDevice(
    Database db,
    int deviceNo, {
    String prefix = '',
  }) async {
    final sync = SyncRepository(db);
    await sync.ensureIdentity();
    await db.update('local_state', {'device_no': deviceNo}, where: 'id = 1');
    for (final name in const [
      CounterRepository.invoiceNo,
      CounterRepository.receiptNo,
      CounterRepository.returnNo,
      CounterRepository.shiftNo,
    ]) {
      final base = deviceNo * deviceNumberSpan;
      final updated = await db.update(
        'counters',
        {'value': base},
        where: 'name = ?',
        whereArgs: [name],
      );
      if (updated == 0) {
        await db.insert('counters', {'name': name, 'value': base});
      }
    }
    if (prefix.isNotEmpty) await sync.setNumberPrefix(prefix);
  }

  /// [text] without what separates the digits of a number.
  String bare(String text) => text.replaceAll(RegExp('[,.  $lri$pdi]'), '');

  /// [text] says [phrase] — as a whole number, not as the start of a longer
  /// one — and nowhere the number a document is stored under.
  void expectSays(String text, String phrase) {
    expect(
      RegExp('${RegExp.escape(phrase)}(?![0-9,])').hasMatch(text),
      isTrue,
      reason: '"$phrase" in: $text',
    );
    expect(bare(text), isNot(contains('100000000')), reason: text);
  }

  /// Every piece of text on the screen, in the order it is built.
  List<String> wordsOf(WidgetTester tester) => [
        for (final text in tester.widgetList<Text>(find.byType(Text)))
          text.data ?? text.textSpan!.toPlainText(),
      ];

  /// Nothing on the screen is the number a document is stored under.
  void expectNoStoredNumber(WidgetTester tester) {
    final words = wordsOf(tester);
    expect(words, isNotEmpty);
    for (final word in words) {
      expect(bare(word), isNot(contains('100000000')), reason: word);
    }
  }

  Future<void> settle(WidgetTester tester, [int rounds = 14]) async {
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

  /// A paper of the receipt printer, at its printable width.
  Future<void> pumpPaper(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1200, 6000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SingleChildScrollView(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: paper.printableDots.toDouble(),
              child: child,
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  }

  /// A screen of the app on [shop]'s database, in English.
  Future<void> pumpScreen(
    WidgetTester tester,
    TestShop shop,
    Widget home, {
    FakeNativeBridge? bridge,
    Directory? outputDir,
  }) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(shop.database),
          appLocaleProvider
              .overrideWith(() => AppLocaleNotifier(const Locale('en'))),
          nativeBridgeProvider
              .overrideWithValue(bridge ?? FakeNativeBridge()),
          secretKeyStoreProvider.overrideWithValue(shop.keyStore),
          printerRetryWindowProvider.overrideWithValue(Duration.zero),
          if (outputDir != null)
            outputDirectoryProvider.overrideWithValue(() async => outputDir),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(),
          home: home,
        ),
      ),
    );
    await settle(tester);
  }

  /// Chooses "Invoice no." in the archive's search box and types [number].
  Future<void> searchNumber(WidgetTester tester, String number) async {
    await tester.tap(find.byKey(const ValueKey('archive-search-target')));
    await animated(tester);
    // The menu item, not its label (see archive_screen_test.dart).
    final item = find.ancestor(
      of: find.text(en.archiveInvoiceNoHint),
      matching: find.byWidgetPredicate((w) => w is CheckedPopupMenuItem),
    );
    await tester.ensureVisible(item);
    await animated(tester);
    await tester.tap(item);
    await animated(tester);
    await tester.enterText(find.byKey(const ValueKey('archive-search')), number);
    await settle(tester);
  }

  A4Context a4(ReportFonts fonts) => A4Context(
        settings: paper,
        currencies: testCurrencies,
        fonts: fonts,
      );

  ReceiptData receiptOf(DebtEntry payment) => ReceiptData(
        payment: payment,
        customerName: 'Ahmad',
        customerPhone: '0944 111 222',
        baseCurrencyCode: 'SYP',
      );

  /// What a shop does in a morning: a sale on credit, a payment against
  /// it, half of it brought back, and the drawer's shift.
  Future<
      ({
        Invoice sale,
        DebtEntry payment,
        InvoiceReturn back,
        Shift shift,
      })> morning(TestShop shop) async {
    final sale =
        await shop.sell([shop.sugar(qty: 2000)], customer: true, paid: 0);
    final payment = await shop.debts.recordPayment(
      customerId: shop.ahmad,
      amountMinor: 1000,
      currencyCode: 'SYP',
      currencyDecimals: 0,
      baseCode: 'SYP',
      baseDecimals: 0,
    );
    final back = await shop.corrections.saveReturn(ReturnDraft(
      invoiceId: sale.id!,
      method: RefundMethod.debt,
      lines: [
        ReturnLineRequest(
          invoiceItemId: sale.items.single.id!,
          qtyThousandths: 500,
        ),
      ],
    ));
    final shift = await ShiftRepository(shop.db).open();
    return (sale: sale, payment: payment, back: back, shift: shift);
  }

  // A DEVICE OTHER THAN THE SHOP'S FIRST NEVER SHOWS A BARE NUMBER (app
  // 1.4.1): two devices both have a document 1, and what tells them apart
  // is the prefix. Device 1 was given none here (its owner emptied the
  // box) — its numbers are read under the stand-in "D1" (`shownPrefixOf`),
  // on every screen, paper, file name and export.
  group('device 1 that was given no prefix: read as "D1-1", never bare', () {
    late TestShop shop;
    late Invoice sale;
    late DebtEntry payment;
    late InvoiceReturn back;
    late Shift shift;

    setUp(() async {
      shop = await TestShop.open();
      await becomeDevice(shop.db, 1);
      final done = await morning(shop);
      sale = done.sale;
      payment = done.payment;
      back = done.back;
      shift = done.shift;
    });
    tearDown(() => shop.close());

    test('stored under the device\'s block, read as "D1-1"', () async {
      expect(sale.invoiceNo, first);
      expect(sale.seriesNo, 1);
      expect(payment.receiptNo, first);
      expect(payment.receiptSeriesNo, 1);
      expect(back.returnNo, first);
      expect(back.seriesNo, 1);
      expect(back.invoiceNo, first, reason: 'the snapshot of its invoice');
      expect(back.invoiceSeriesNo, 1);
      expect(shift.shiftNo, first);
      expect(shift.displayNo, 'D1-1');
      // Nothing was stamped: the stand-in is how the number is SHOWN.
      expect(sale.seriesPrefix, 'D1');
      expect(payment.seriesPrefix, 'D1');
      expect(back.seriesPrefix, 'D1');
      expect(back.invoiceSeriesPrefix, 'D1');

      // What the rows themselves hold: the stored number is the identity,
      // `series_no` is what the triggers stamped beside it.
      final invoice = (await shop.db.query('invoices')).single;
      expect(invoice['invoice_no'], first);
      expect(invoice['series_no'], 1);
      expect(invoice['series_prefix'], isNull);
      final returned = (await shop.db.query('invoice_returns')).single;
      expect(returned['return_no'], first);
      expect(returned['invoice_no'], first);
      expect(returned['series_no'], 1);
      final receipt = (await shop.db.query(
        'debt_transactions',
        where: 'id = ?',
        whereArgs: [payment.id],
      ))
          .single;
      expect(receipt['receipt_no'], first);
      expect(receipt['series_no'], 1);

      // Read back, as the archive and the ledger read them.
      final read = (await shop.invoices.getById(sale.id!))!;
      expect(read.invoiceNo, first);
      expect(read.seriesNo, 1);
      expect((await shop.debts.entryById(payment.id))!.receiptSeriesNo, 1);

      // The next one is "2".
      final second = await shop.sell([shop.tea()]);
      expect(second.invoiceNo, first + 1);
      expect(second.seriesNo, 2);
    });

    testWidgets('the receipt printer\'s papers: invoice, return, receipt',
        (tester) async {
      await pumpPaper(
        tester,
        InvoiceView(invoice: sale, settings: paper, currencies: testCurrencies),
      );
      expect(find.text(en.invoiceNoLabel(pinned('D1-1'))), findsOneWidget);
      expectNoStoredNumber(tester);

      await pumpPaper(
        tester,
        ReturnView(document: back, settings: paper, currencies: testCurrencies),
      );
      expect(find.text(en.returnNoLabel(pinned('D1-1'))), findsOneWidget);
      expect(
        find.text(en.returnFromInvoice(pinned('D1-1'))),
        findsOneWidget,
      );
      expectNoStoredNumber(tester);

      await pumpPaper(
        tester,
        ReceiptView(
          receipt: receiptOf(payment),
          settings: paper,
          currencies: testCurrencies,
        ),
      );
      expect(find.text(en.receiptNoLabel(pinned('D1-1'))), findsOneWidget);
      expectNoStoredNumber(tester);
    });

    test('A4: invoice, return, receipt', () async {
      final invoice = await A4Capture.of(
        (fonts) => buildA4Invoice(sale, context: a4(fonts), copy: false),
      );
      expect(invoice.warnings, isEmpty);
      expectSays(invoice.text, 'Invoice no. D1-1');

      final returned = await A4Capture.of(
        (fonts) => buildA4Return(back, context: a4(fonts), copy: false),
      );
      expect(returned.warnings, isEmpty);
      expectSays(returned.text, 'Return no. D1-1 From invoice D1-1');

      final receipt = await A4Capture.of(
        (fonts) => buildA4Receipt(
          receiptOf(payment),
          context: a4(fonts),
          copy: false,
        ),
      );
      expect(receipt.warnings, isEmpty);
      expectSays(receipt.text, 'Receipt no. D1-1');
    });

    test('file names and the line that travels with a shared file', () {
      final invoice = invoiceA4Paper(sale);
      expect(invoice.fileName, 'invoice-D1-1');
      expect(invoice.caption(en), 'Invoice no. ${pinned('D1-1')}');

      final returned = returnPaper(back);
      expect(returned.fileName, 'return-D1-1');
      expect(
        returned.caption(en),
        'Return no. ${pinned('D1-1')} — From invoice ${pinned('D1-1')}',
      );

      final receipt = receiptPaper(receiptOf(payment));
      expect(receipt.fileName, 'receipt-D1-1');
      expect(receipt.caption(en), 'Receipt no. ${pinned('D1-1')}');
    });

    test('the account\'s own words: statement lines, the ledger, a reversal',
        () async {
      String say(DebtEntry entry) => describeEntry(en, entry, locale: 'en');

      final ledger = await shop.debts.ledger(shop.ahmad);
      expect(
        {for (final line in ledger) say(line.entry)},
        {
          'Invoice ${pinned('D1-1')}',
          'Receipt ${pinned('D1-1')}',
          'Return no. ${pinned('D1-1')}',
        },
      );

      final reversal = await shop.debts.reverse(payment.id, reason: 'typo');
      expect(reversal.reversedReceiptNo, first);
      expect(reversal.reversedReceiptSeriesNo, 1);
      expect(
        say(reversal),
        en.entryReversalOf('Receipt ${pinned('D1-1')}'),
      );
      expect(
        describeReversedOriginal(en, reversal, locale: 'en'),
        'Receipt ${pinned('D1-1')}',
      );

      // The same through the statement a customer is handed.
      final statement = await shop.debts.statement(shop.ahmad);
      for (final line in statement.lines) {
        expect(bare(say(line.entry)), isNot(contains('100000000')));
      }
    });

    test('the debt report\'s workbook: the numbers of the papers', () async {
      final data =
          await DebtReportRepository(shop.db).build(now: DateTime.now());
      final receipts = [
        for (final m in data.movements)
          if (m.entry.receiptNo != null) m.entry,
      ];
      expect(receipts.single.receiptNo, first);
      expect(receipts.single.receiptSeriesNo, 1);

      final sheets = {
        for (final file
            in ZipDecoder().decodeBytes(buildDebtReportXlsx(data)).files)
          if (file.isFile) file.name: utf8.decode(file.content as List<int>),
      };
      expect(sheets, isNotEmpty);
      for (final MapEntry(key: name, value: xml) in sheets.entries) {
        expect(xml, isNot(contains('100000000')), reason: name);
      }
      // The receipt's and the invoice's cells: "D1-1", as text.
      expect(sheets.values.join(), contains('>D1-1<'));
    });

    test('a card code says the invoice it was sold on', () async {
      await shop.loadCodes('1111222233334444');
      final cards = await shop.sell([shop.card()]);
      expect(cards.invoiceNo, first + 1);
      final code = (await shop.vouchers.codesOfInvoice(cards.id!)).single;
      expect(code.soldInvoiceNo, first + 1);
      expect(code.soldInvoiceSeriesNo, 2);
      expect(code.soldInvoicePrefix, 'D1');
    });

    test('searching by number: "1" finds it, the stored number does not',
        () async {
      final second = await shop.sell([shop.tea()]);
      final archive = ArchiveRepository(shop.db);

      final found =
          await archive.page(filter: const ArchiveFilter(invoiceNo: 1));
      expect(found.map((e) => e.id), [sale.id]);
      expect(found.single.invoiceNo, first);
      expect(found.single.seriesNo, 1);
      expect(
        (await archive.summary(const ArchiveFilter(invoiceNo: 1))).count,
        1,
      );
      expect(
        (await archive.page(filter: const ArchiveFilter(invoiceNo: 2)))
            .map((e) => e.id),
        [second.id],
      );
      expect(
        await archive.page(filter: const ArchiveFilter(invoiceNo: first)),
        isEmpty,
        reason: 'nobody types the number a document is stored under',
      );
      // As it is shown, "D1-1": found; under another device's prefix: not.
      expect(
        (await archive.page(
          filter: const ArchiveFilter(invoiceNo: 1, invoicePrefix: 'D1'),
        ))
            .map((e) => e.id),
        [sale.id],
      );
      expect(
        await archive.page(
          filter: const ArchiveFilter(invoiceNo: 1, invoicePrefix: 'B'),
        ),
        isEmpty,
      );

      // By the index made for it.
      final (sql, args) =
          archive.summaryQuery(const ArchiveFilter(invoiceNo: 1));
      final plan = [
        for (final row
            in await shop.db.rawQuery('EXPLAIN QUERY PLAN $sql', args))
          '${row['detail']}',
      ].join('\n');
      expect(plan, contains('idx_invoices_series'));

      // The returns list: by the return's own number or its invoice's.
      final returns =
          await shop.corrections.returnsPage(const ArchiveFilter(invoiceNo: 1));
      expect(returns.map((r) => r.id), [back.id]);
      expect(
        await shop.corrections.returnsPage(const ArchiveFilter(invoiceNo: 2)),
        isEmpty,
      );
      expect(
        await shop.corrections
            .returnsPage(const ArchiveFilter(invoiceNo: first)),
        isEmpty,
      );
    });

    testWidgets('the archive: the row reads "Invoice no. D1-1", typing 1 '
        'finds it', (tester) async {
      await db(tester, () => shop.sell([shop.tea()]));
      await pumpScreen(tester, shop, const ArchiveScreen());

      // The row is still KNOWN by its stored number…
      const row = ValueKey('archive-invoice-$first');
      const other = ValueKey('archive-invoice-${first + 1}');
      expect(find.byKey(row), findsOneWidget);
      expect(find.byKey(other), findsOneWidget);
      // …and reads as its series number.
      expect(
        find.descendant(
          of: find.byKey(row),
          matching: find.text(en.invoiceNoLabel(pinned('D1-1'))),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(other),
          matching: find.text(en.invoiceNoLabel(pinned('D1-2'))),
        ),
        findsOneWidget,
      );
      expectNoStoredNumber(tester);

      await searchNumber(tester, '1');
      expect(find.byKey(row), findsOneWidget);
      expect(find.byKey(other), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey('archive-search')),
        '$first',
      );
      await settle(tester);
      expect(find.byKey(row), findsNothing);
      expect(find.text('No invoice matches these filters'), findsOneWidget);
    });

    testWidgets('the invoice\'s own screen', (tester) async {
      await pumpScreen(tester, shop, InvoiceDetailScreen(invoiceId: sale.id!));
      expect(find.text(en.invoiceNoLabel(pinned('D1-1'))), findsWidgets);
      expectNoStoredNumber(tester);
    });

    testWidgets('sharing: the file is invoice-D1-1.png and its line says '
        '"Invoice no. D1-1"', (tester) async {
      final bridge = FakeNativeBridge();
      final outputDir = await db(
        tester,
        () => Directory.systemTemp.createTemp('souqi_series_'),
      );
      addTearDown(() {
        try {
          if (outputDir.existsSync()) outputDir.deleteSync(recursive: true);
        } on FileSystemException {
          // Windows may still hold a handle; the temp folder cleans itself.
        }
      });
      await db(tester, () async {
        final settings = SettingsRepository(shop.db);
        await settings.setString(SettingsKeys.outputMode, 'SHARE');
        await settings.setString(SettingsKeys.invoiceLanguage, 'en');
        return true;
      });
      await pumpScreen(
        tester,
        shop,
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: InvoiceActions(invoice: sale),
          ),
        ),
        bridge: bridge,
        outputDir: outputDir,
      );

      const share = ValueKey('invoice-primary-shareImage');
      expect(find.byKey(share), findsOneWidget);
      await tester.tap(find.byKey(share));
      await tester.pump();
      await until(tester, () => bridge.shared.isNotEmpty);

      final shared = bridge.shared.single;
      expect(shared.path, endsWith('invoice-D1-1.png'));
      expect(shared.text, endsWith('Invoice no. ${pinned('D1-1')}'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the audit log keeps the stored number and reads out the '
        'series number with its prefix', (tester) async {
      await db(tester, () async {
        await shop.vouchers.logReprint(
          invoiceNo: sale.invoiceNo,
          codeCount: 1,
          output: 'print',
        );
        return true;
      });
      // What the log holds is the stored number, whole.
      final kept = await db(tester, () => shop.audit('INVOICE_REPRINT'));
      expect('${kept.single['details']}', contains('$first'));

      await pumpScreen(tester, shop, const AuditLogScreen());
      expect(
        find.textContaining(en.invoiceNoLabel(pinned('D1-1'))),
        findsWidgets,
      );
      expect(
        find.textContaining(en.returnNoLabel(pinned('D1-1'))),
        findsWidgets,
      );
      expectNoStoredNumber(tester);
    });
  });

  group('device 1, numbering under the prefix B', () {
    late TestShop shop;
    late Invoice sale;
    late DebtEntry payment;
    late InvoiceReturn back;
    late Shift shift;

    setUp(() async {
      shop = await TestShop.open();
      await becomeDevice(shop.db, 1, prefix: 'B');
      final done = await morning(shop);
      sale = done.sale;
      payment = done.payment;
      back = done.back;
      shift = done.shift;
    });
    tearDown(() => shop.close());

    test('stored the same, read as "B-1"', () {
      expect(sale.invoiceNo, first);
      expect(sale.seriesPrefix, 'B');
      expect(
        documentNumber('${sale.seriesNo}', sale.seriesPrefix),
        pinned('B-1'),
      );
      expect(documentFileNumber(sale.seriesNo, sale.seriesPrefix), 'B-1');
      expect(shift.shiftNo, first);
      expect(shift.displayNo, 'B-1');
    });

    testWidgets('the receipt printer\'s papers', (tester) async {
      await pumpPaper(
        tester,
        InvoiceView(invoice: sale, settings: paper, currencies: testCurrencies),
      );
      expect(find.text(en.invoiceNoLabel(pinned('B-1'))), findsOneWidget);
      expectNoStoredNumber(tester);

      await pumpPaper(
        tester,
        ReturnView(document: back, settings: paper, currencies: testCurrencies),
      );
      expect(find.text(en.returnNoLabel(pinned('B-1'))), findsOneWidget);
      expect(find.text(en.returnFromInvoice(pinned('B-1'))), findsOneWidget);
      expectNoStoredNumber(tester);

      await pumpPaper(
        tester,
        ReceiptView(
          receipt: receiptOf(payment),
          settings: paper,
          currencies: testCurrencies,
        ),
      );
      expect(find.text(en.receiptNoLabel(pinned('B-1'))), findsOneWidget);
      expectNoStoredNumber(tester);
    });

    test('A4, file names, captions, the ledger', () async {
      final invoice = await A4Capture.of(
        (fonts) => buildA4Invoice(sale, context: a4(fonts), copy: false),
      );
      expectSays(invoice.text, 'Invoice no. B-1');
      final returned = await A4Capture.of(
        (fonts) => buildA4Return(back, context: a4(fonts), copy: false),
      );
      expectSays(returned.text, 'Return no. B-1 From invoice B-1');
      final receipt = await A4Capture.of(
        (fonts) => buildA4Receipt(
          receiptOf(payment),
          context: a4(fonts),
          copy: false,
        ),
      );
      expectSays(receipt.text, 'Receipt no. B-1');

      expect(invoiceA4Paper(sale).fileName, 'invoice-B-1');
      expect(
        invoiceA4Paper(sale).caption(en),
        'Invoice no. ${pinned('B-1')}',
      );
      expect(returnPaper(back).fileName, 'return-B-1');
      expect(
        returnPaper(back).caption(en),
        'Return no. ${pinned('B-1')} — From invoice ${pinned('B-1')}',
      );
      expect(receiptPaper(receiptOf(payment)).fileName, 'receipt-B-1');
      expect(
        receiptPaper(receiptOf(payment)).caption(en),
        'Receipt no. ${pinned('B-1')}',
      );

      final ledger = await shop.debts.ledger(shop.ahmad);
      expect(
        {
          for (final line in ledger)
            describeEntry(en, line.entry, locale: 'en'),
        },
        {
          'Invoice ${pinned('B-1')}',
          'Receipt ${pinned('B-1')}',
          'Return no. ${pinned('B-1')}',
        },
      );
    });

    testWidgets('the archive row, and the search by the bare number',
        (tester) async {
      await pumpScreen(tester, shop, const ArchiveScreen());
      const row = ValueKey('archive-invoice-$first');
      expect(
        find.descendant(
          of: find.byKey(row),
          matching: find.text(en.invoiceNoLabel(pinned('B-1'))),
        ),
        findsOneWidget,
      );
      expectNoStoredNumber(tester);

      await searchNumber(tester, '1');
      expect(find.byKey(row), findsOneWidget);
    });
  });

  group('two devices of one shop both have an invoice 5', () {
    late TestShop shop;

    setUp(() async {
      shop = await TestShop.open();
      final db = shop.db;
      await SyncRepository(db).ensureIdentity();
      // The Hub's own (device 0, no prefix)…
      await insertInvoice(db, invoiceNo: 5, createdAt: TestShop.saleTime);
      await insertInvoice(db, invoiceNo: 15, createdAt: TestShop.saleTime);
      // …and the ones written under the prefix B on device 1.
      await SyncRepository(db).setNumberPrefix('B');
      await insertInvoice(
        db,
        invoiceNo: deviceNumberSpan + 5,
        createdAt: TestShop.saleTime,
      );
      await insertInvoice(
        db,
        invoiceNo: deviceNumberSpan + 50,
        createdAt: TestShop.saleTime,
      );
    });
    tearDown(() => shop.close());

    test('the search finds both, each with its own prefix', () async {
      final found = await ArchiveRepository(shop.db)
          .page(filter: const ArchiveFilter(invoiceNo: 5));
      expect(
        {for (final e in found) e.invoiceNo},
        {5, deviceNumberSpan + 5},
      );
      expect({for (final e in found) e.seriesNo}, {5});
      expect(
        {
          for (final e in found)
            documentFileNumber(e.seriesNo, e.seriesPrefix),
        },
        {'5', 'B-5'},
      );
    });

    testWidgets('and the archive lists both: "Invoice no. 5" and "B-5"',
        (tester) async {
      await pumpScreen(tester, shop, const ArchiveScreen());
      expect(find.byType(ListTile), findsNWidgets(4));

      await searchNumber(tester, '5');
      expect(find.byType(ListTile), findsNWidgets(2));
      expect(find.byKey(const ValueKey('archive-invoice-5')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('archive-invoice-${deviceNumberSpan + 5}')),
        findsOneWidget,
      );
      expect(find.text(en.invoiceNoLabel('5')), findsOneWidget);
      expect(find.text(en.invoiceNoLabel(pinned('B-5'))), findsOneWidget);
      expectNoStoredNumber(tester);
    });
  });

  group('device 0 — every shop that never paired', () {
    late TestShop shop;

    setUp(() async => shop = await TestShop.open());
    tearDown(() => shop.close());

    test('the number is itself: stored 1, shown 1, found by 1', () async {
      final done = await morning(shop);
      expect(done.sale.invoiceNo, 1);
      expect(done.sale.seriesNo, 1);
      expect(done.payment.receiptNo, 1);
      expect(done.payment.receiptSeriesNo, 1);
      expect(done.back.returnNo, 1);
      expect(done.back.seriesNo, 1);
      expect(done.back.invoiceSeriesNo, 1);
      expect(done.shift.shiftNo, 1);
      expect(done.shift.displayNo, '1');

      expect(invoiceA4Paper(done.sale).fileName, 'invoice-1');
      expect(returnPaper(done.back).fileName, 'return-1');
      expect(receiptPaper(receiptOf(done.payment)).fileName, 'receipt-1');

      final found = await ArchiveRepository(shop.db)
          .page(filter: const ArchiveFilter(invoiceNo: 1));
      expect(found.single.id, done.sale.id);
      expect(
        (await shop.corrections.returnsPage(const ArchiveFilter(invoiceNo: 1)))
            .single
            .id,
        done.back.id,
      );
    });
  });
}
