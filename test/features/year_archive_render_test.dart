import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/features/a4/a4_documents.dart';
import 'package:souqi/features/a4/a4_layout.dart';
import 'package:souqi/features/debts/report/debt_report_pdf.dart';
import 'package:souqi/features/invoice/invoice_view.dart';
import 'package:souqi/features/returns/return_paper.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';

import 'a4_test_kit.dart';
import 'invoice_test_utils.dart';
import 'turkish_test_kit.dart';

/// WHAT IS PRINTED AND SHARED OUT OF AN ARCHIVE FILE (app 1.2.0) says so:
/// "ARCHIVE" above "COPY", in the paper's own language — on the receipt
/// strip and on A4, for an invoice and for a return document.
void main() {
  const english = InvoiceSettings(language: 'en', shopName: 'Al-Baraka');
  const arabic = InvoiceSettings(language: 'ar', shopName: 'بقالة البركة');

  InvoiceReturn returned() => InvoiceReturn(
        id: 5,
        returnNo: 12,
        invoiceId: 3,
        invoiceNo: 152,
        createdAt: DateTime(2025, 11, 27, 16, 30),
        currencyCode: 'SYP',
        baseCurrencyCode: 'SYP',
        rate: RateFraction.one,
        refundMinor: 12000,
        refundBaseMinor: 12000,
        method: RefundMethod.cash,
        cashMinor: 12000,
        customerName: 'Ahmad Hasan',
        items: const [
          InvoiceReturnItem(
            id: 1,
            invoiceItemId: 1,
            productName: 'Sugar',
            kind: ProductKind.goods,
            unitName: 'kg',
            qtyThousandths: 1500,
            grossMinor: 12000,
            refundMinor: 12000,
          ),
        ],
      );

  /// Every text of [paper], top to bottom.
  Future<List<String>> linesOf(
    WidgetTester tester,
    Widget paper,
    InvoiceSettings s,
  ) async {
    tester.view.physicalSize = const Size(1200, 6000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SingleChildScrollView(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: s.printableDots.toDouble(), child: paper),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    return [
      for (final text in tester.widgetList<Text>(find.byType(Text)))
        text.data ?? text.textSpan?.toPlainText() ?? '',
    ];
  }

  test('the words: ARCHIVE / أرشيف / ARŞİV', () {
    String mark(String language) =>
        lookupAppLocalizations(Locale(language)).archiveFilePaperMark;
    expect(mark('en'), 'ARCHIVE');
    expect(mark('ar'), 'أرشيف');
    // Written with its own capitals, never made by toUpperCase().
    expect(mark('tr'), 'ARŞİV');
  });

  test('an invoice marked as out of an archive has no row id', () {
    final live = sypInvoice().copyWith(id: 41);
    expect(live.fromArchive, isFalse);
    final archived = live.copyWith(fromArchive: true);
    expect(archived.fromArchive, isTrue);
    expect(archived.id, isNull);
    expect(archived.invoiceNo, live.invoiceNo);
    expect(archived.totalMinor, live.totalMinor);
    // And it stays so through any further copy.
    expect(archived.copyWith(id: 9).id, isNull);
    expect(archived.copyWith(invoiceNo: 3).fromArchive, isTrue);

    final document = returned();
    expect(document.fromArchive, isFalse);
    final out = document.asArchived();
    expect(out.fromArchive, isTrue);
    expect(out.returnNo, document.returnNo);
    expect(out.items, document.items);
    expect(out.refundMinor, document.refundMinor);
    expect(out.customerName, document.customerName);
  });

  group('the receipt strip', () {
    final papers = [
      (english, testCurrencies, sypInvoice(), ['ARCHIVE', 'COPY']),
      (arabic, testCurrencies, sypInvoice(), ['أرشيف', 'نسخة']),
      (turkishSettings, turkishCurrencies, turkishInvoice(), ['ARŞİV', 'KOPYA']),
    ];

    for (final (settings, currencies, invoice, marks) in papers) {
      testWidgets('[${settings.language}] an invoice out of an archive file: '
          '${marks.join(' above ')}', (tester) async {
        final lines = await linesOf(
          tester,
          InvoiceView(
            invoice: invoice.copyWith(fromArchive: true),
            settings: settings,
            currencies: currencies,
            isCopy: true,
          ),
          settings,
        );
        expect(lines.take(2), marks);
        expect(
          find.byKey(const ValueKey('paper-archive-mark')),
          findsOneWidget,
        );

        // The same invoice from the shop's own archive: a copy, no more.
        final own = await linesOf(
          tester,
          InvoiceView(
            invoice: invoice,
            settings: settings,
            currencies: currencies,
            isCopy: true,
          ),
          settings,
        );
        expect(own.first, marks.last);
        expect(own, isNot(contains(marks.first)));
      });

      testWidgets('[${settings.language}] a return document out of an '
          'archive file: ${marks.join(' above ')}', (tester) async {
        final document =
            settings.language == 'tr' ? turkishReturn() : returned();
        final lines = await linesOf(
          tester,
          ReturnView(
            document: document.asArchived(),
            settings: settings,
            currencies: currencies,
            isCopy: true,
          ),
          settings,
        );
        expect(lines.take(2), marks);

        final own = await linesOf(
          tester,
          ReturnView(
            document: document,
            settings: settings,
            currencies: currencies,
            isCopy: true,
          ),
          settings,
        );
        expect(own.first, marks.last);
        expect(own, isNot(contains(marks.first)));
      });
    }

    testWidgets('a VOIDED invoice out of an archive keeps its stamp: VOID, '
        'ARCHIVE, COPY', (tester) async {
      final invoice = sypInvoice().copyWith(
        voidedAt: DateTime(2025, 7, 7, 13),
        voidReason: 'duplicate',
        fromArchive: true,
      );
      final lines = await linesOf(
        tester,
        InvoiceView(
          invoice: invoice,
          settings: english,
          currencies: testCurrencies,
          isCopy: true,
        ),
        english,
      );
      expect(lines.take(3), ['VOID', 'ARCHIVE', 'COPY']);
    });

    testWidgets('fits the 58 mm paper at the largest font', (tester) async {
      for (final settings in [english, arabic, turkishSettings]) {
        final narrow = settings.copyWith(
          paperWidthMm: 58,
          baseFontSize: 32,
        );
        await linesOf(
          tester,
          InvoiceView(
            invoice: (settings.language == 'tr'
                    ? turkishInvoice()
                    : sypInvoice())
                .copyWith(fromArchive: true),
            settings: narrow,
            currencies: settings.language == 'tr'
                ? turkishCurrencies
                : testCurrencies,
            isCopy: true,
          ),
          narrow,
        );
        expect(tester.takeException(), isNull, reason: settings.language);
      }
    });
  });

  group('A4', () {
    late A4Probe probe;
    setUpAll(() => probe = A4Probe(a4RealFonts()));

    A4Context contextOf(
      InvoiceSettings settings,
      ReportFonts fonts, {
      bool turkish = false,
    }) =>
        A4Context(
          settings: settings,
          currencies: turkish ? turkishCurrencies : testCurrencies,
          fonts: fonts,
        );

    Future<A4Capture> invoiceOn(
      InvoiceSettings settings,
      Invoice invoice, {
      bool turkish = false,
    }) =>
        A4Capture.of(
          (fonts) => buildA4Invoice(
            invoice,
            context: contextOf(settings, fonts, turkish: turkish),
            copy: true,
          ),
        );

    Future<A4Capture> returnOn(
      InvoiceSettings settings,
      InvoiceReturn document, {
      bool turkish = false,
    }) =>
        A4Capture.of(
          (fonts) => buildA4Return(
            document,
            context: contextOf(settings, fonts, turkish: turkish),
            copy: true,
          ),
        );

    test('an invoice out of an archive file is marked on every page',
        () async {
      final en = await invoiceOn(
        english,
        sypInvoice(lines: 150).copyWith(fromArchive: true),
      );
      expect(en.warnings, isEmpty);
      expect(en.pageCount, greaterThan(1));
      for (final page in en.pages) {
        expect(page.where((w) => w == 'ARCHIVE'), hasLength(1));
        expect(page.where((w) => w == 'COPY'), hasLength(1));
      }
      expect(en.text, contains('ARCHIVE COPY'));

      final ar = await invoiceOn(
        arabic,
        sypInvoice().copyWith(fromArchive: true),
      );
      expect(ar.warnings, isEmpty);
      expect(ar.words, containsAll(probe.shaped('أرشيف')));
      expect(ar.words, containsAll(probe.shaped('نسخة')));

      final tr = await invoiceOn(
        turkishSettings,
        turkishInvoice().copyWith(fromArchive: true),
        turkish: true,
      );
      expect(tr.warnings, isEmpty);
      expect(tr.words, contains('ARŞİV'));
      expect(tr.words, contains('KOPYA'));

      // From the shop's own archive: a copy, no more.
      final own = await invoiceOn(english, sypInvoice());
      expect(own.text, isNot(contains('ARCHIVE')));
      expect(own.count('COPY'), 1);
    });

    test('a return document out of an archive file is marked too', () async {
      final en = await returnOn(english, returned().asArchived());
      expect(en.warnings, isEmpty);
      expect(en.text, contains('ARCHIVE COPY'));

      final ar = await returnOn(arabic, returned().asArchived());
      expect(ar.words, containsAll(probe.shaped('أرشيف')));

      final tr = await returnOn(
        turkishSettings,
        turkishReturn().asArchived(),
        turkish: true,
      );
      expect(tr.words, contains('ARŞİV'));
      expect(tr.words, contains('KOPYA'));

      final own = await returnOn(english, returned());
      expect(own.text, isNot(contains('ARCHIVE')));
    });
  });
}
