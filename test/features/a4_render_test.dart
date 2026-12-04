import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:souqi/config/features.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/core/printing/pdf_fonts.dart';
import 'package:souqi/core/printing/png_encoder.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_extras.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/a4/a4_documents.dart';
import 'package:souqi/features/a4/a4_layout.dart';
import 'package:souqi/features/debts/debt_papers.dart';
import 'package:souqi/features/debts/report/debt_report_pdf.dart';

import 'a4_test_kit.dart';
import 'invoice_test_utils.dart';

/// The A4 documents (wholesale, app version 1.1.0) as they are really
/// written: an invoice, a return, a payment receipt and an account
/// statement, in Arabic and in English — the words on each page, the page
/// count, the marks, and that the pdf package never had to give up on a
/// character ("Unable to find a font to draw…").
///
/// No database and no widgets: the builders are plain functions.
void main() {
  const english = InvoiceSettings(
    language: 'en',
    shopName: 'Hope Store',
    headerText: 'Baghdad St.\n011 222 3333',
    footerText: 'Thank you',
    currencyDisplay: CurrencyDisplay.code,
  );
  const arabic = InvoiceSettings(
    shopName: 'متجر الأمل',
    headerText: 'دمشق - شارع بغداد\n011 222 3333',
    footerText: 'شكراً لزيارتكم',
  );

  // Direction marks, from their code points: typed into a string they
  // would be invisible here.
  final rle = String.fromCharCode(0x202B);
  final pdf = String.fromCharCode(0x202C);
  final rlm = String.fromCharCode(0x200F);

  late A4Probe probe;

  setUpAll(() => probe = A4Probe(a4RealFonts()));
  tearDown(FeatureGate.reset);

  A4Context contextOf(InvoiceSettings settings, ReportFonts fonts) => A4Context(
        settings: settings,
        currencies: testCurrencies,
        fonts: fonts,
      );

  Future<A4Capture> invoiceOn(
    InvoiceSettings settings,
    Invoice invoice, {
    bool copy = false,
    List<InvoiceCode> codes = const [],
  }) =>
      A4Capture.of(
        (fonts) => buildA4Invoice(
          invoice,
          context: contextOf(settings, fonts),
          copy: copy,
          codes: codes,
        ),
      );

  /// Every word of [phrase], shaped, is on the page — for Arabic, which is
  /// never drawn as it is typed.
  void expectShaped(A4Capture capture, String phrase, {int? page}) {
    final words = page == null ? capture.words : capture.pages[page];
    expect(
      words,
      containsAll(probe.shaped(phrase)),
      reason: '"$phrase" is not drawn (shaped)',
    );
  }

  /// A document that never fell back to a box, and never wrote an Arabic
  /// letter the way it is typed (unjoined, left to right).
  void expectCleanText(A4Capture capture) {
    expect(capture.warnings, isEmpty);
    for (final word in capture.words) {
      expect(
        word.runes.any(isUnshapedArabicLetter),
        isFalse,
        reason: 'unshaped Arabic was drawn: "$word"',
      );
    }
  }

  Invoice voided(Invoice invoice) => invoice.copyWith(
        voidedAt: DateTime(2026, 11, 26, 10, 5),
        voidReason: 'duplicate',
      );

  /// A wholesale sale: three cartons of twelve at the Wholesale level, to a
  /// customer with an address.
  Invoice wholesaleInvoice({String levelName = 'Wholesale'}) {
    final ctx = CurrencyContext.of([syp, usd], baseCode: 'SYP');
    final cart = const Cart().add(const CartLine(
      name: 'Tea',
      code: '204',
      unitName: 'carton',
      unitPriceMinor: 60000,
      priceCurrencyCode: 'SYP',
      qtyThousandths: 3000,
      packageId: 1,
      packageFactorThousandths: 12000,
      baseUnitName: 'pc',
    ));
    return Invoice.fromCart(
      cart: cart,
      ctx: ctx,
      createdAt: DateTime(2026, 11, 24, 9, 5),
      customerId: 1,
      customerName: 'Ahmad Hasan',
      customerPhone: '0944 123 456',
      customerAddress: 'Damascus, Mazzeh 12',
      note: 'Deliver before noon',
      priceLevel:
          const PriceLevel(id: 2, nameAr: 'جملة', nameEn: 'Wholesale'),
      priceLevelName: levelName,
    ).copyWith(invoiceNo: 31);
  }

  group('the capture itself', () {
    test('sees a character the font cannot draw', () async {
      // Without this the empty warning lists below would prove nothing.
      final capture = await A4Capture.of((fonts) {
        final doc = pw.Document();
        doc.addPage(
          pw.Page(
            theme: pw.ThemeData.withFont(base: fonts.regular),
            build: (context) => pw.Text('ok \u{1F600}'),
          ),
        );
        return doc;
      });
      expect(capture.warnings, isNotEmpty);
      expect(capture.words, contains('ok'));
    });
  });

  group('A4 invoice', () {
    test('English: one A4 page of real text, left to right', () async {
      final capture = await invoiceOn(english, sypInvoice());
      expectCleanText(capture);
      expect(String.fromCharCodes(capture.bytes.sublist(0, 5)), '%PDF-');
      expect(capture.pageCount, 1);
      expect(capture.pages, hasLength(1));
      expect(capture.formats.single.width, closeTo(595.28, 0.01));
      expect(capture.formats.single.height, closeTo(841.89, 0.01));

      final text = capture.text;
      // The letterhead, the phone in the order it was typed.
      expect(text, contains('Hope Store Baghdad St. 011 222 3333'));
      expect(text, contains('Invoice no. 7'));
      expect(text, contains('Date: 2026/11/24 09:05'));
      // The table, in reading order.
      expect(text, contains('# Item Unit Qty Unit price Total'));
      expect(text, contains('1 Item 1 2 1,500 3,000'));
      expect(text, contains('2 Item 2 2 1,501 3,002'));
      expect(text, contains('Total 6,002 SYP'));
      expect(text, contains('Received by Seller'));
      expect(text, contains('Thank you'));
      expect(text, contains('Powered by Souqi'));
      expect(text, contains('Page 1 of 1'));
      // Neither mark on an ordinary first print.
      expect(text, isNot(contains('COPY')));
      expect(text, isNot(contains('VOID')));
      expect(text, isNot(contains('Trial version')));
    });

    test('Arabic: shaped words, right to left, columns reversed', () async {
      final invoice = Invoice.fromCart(
        cart: const Cart().add(const CartLine(
          name: 'سكر أبيض',
          unitName: 'كغ',
          unitPriceMinor: 5000,
          priceCurrencyCode: 'SYP',
          qtyThousandths: 2500,
        )),
        ctx: CurrencyContext.of([syp, usd], baseCode: 'SYP'),
        createdAt: DateTime(2026, 11, 24, 9, 5),
        customerId: 1,
        customerName: 'أحمد الحسن',
        customerPhone: '0944 123 456',
      ).copyWith(invoiceNo: 7);
      final capture = await invoiceOn(arabic, invoice);
      expectCleanText(capture);
      expect(capture.pageCount, 1);

      for (final phrase in [
        'متجر الأمل',
        'دمشق - شارع بغداد',
        'فاتورة رقم',
        'التاريخ:',
        'الزبون:',
        'أحمد الحسن',
        'الهاتف:',
        'الصنف',
        'الوحدة',
        'الكمية',
        'سعر الوحدة',
        'الإجمالي',
        'سكر أبيض',
        'كغ',
        'المستلم',
        'البائع',
        'شكراً لزيارتكم',
        'مدعوم من سوقي',
        'صفحة',
      ]) {
        expectShaped(capture, phrase);
      }
      final text = capture.text;
      // Numbers, the date and the phone are written as typed.
      expect(text, contains('2026/11/24 09:05'));
      expect(text, contains('0944 123 456'));
      // A row is handed to the table from its LAST column to its first
      // (the table itself cannot run right to left): total, price, qty,
      // unit, item, number.
      final row = [
        '12,500',
        '5,000',
        '2.5',
        probe.word('كغ'),
        ...probe.shaped('سكر أبيض'),
        '1',
      ].join(' ');
      expect(text, contains(row));
      // The total with its currency symbol.
      expect(capture.words, contains(probe.word('ل.س')));
      expect(capture.words, contains('12,500'));
    });

    for (final (name, settings) in [('Arabic', arabic), ('English', english)]) {
      test('$name: 150 lines run over four pages, header on each', () async {
        final capture = await invoiceOn(
          settings,
          sypInvoice(lines: 150, customerPhone: '0944 123 456'),
        );
        expectCleanText(capture);
        expect(capture.pageCount, 4);
        expect(capture.pages, hasLength(4));
        for (final format in capture.formats) {
          expect(format.width, closeTo(PdfPageFormat.a4.width, 0.01));
          expect(format.height, closeTo(PdfPageFormat.a4.height, 0.01));
        }

        final en = settings.language == 'en';
        final header = en
            ? ['#', 'Item', 'Unit', 'Qty', 'Total']
            : [
                for (final label in ['م', 'الصنف', 'الكمية', 'الإجمالي'])
                  probe.word(label),
              ];
        for (var page = 0; page < 4; page++) {
          // The table header again on every page.
          expect(capture.pages[page], containsAll(header), reason: 'page $page');
          if (en) {
            expect(capture.pageText(page), contains('Page ${page + 1} of 4'));
            expect(capture.pageText(page), contains('Thank you'));
          } else {
            expectShaped(capture, 'صفحة', page: page);
            expectShaped(capture, 'شكراً لزيارتكم', page: page);
          }
        }
        // The full letterhead once; after it a line with the shop and the
        // document.
        if (en) {
          expect(capture.pageText(0), contains('Baghdad St.'));
          for (var page = 1; page < 4; page++) {
            expect(capture.pageText(page), isNot(contains('Baghdad')));
            expect(capture.pageText(page), contains('Hope Store'));
            expect(capture.pageText(page), contains('Invoice no. 7'));
          }
        }

        // Every line, once.
        expect(capture.count('Item'), en ? 150 + 4 : 150);
        final text = capture.text;
        expect(
          text,
          contains(
            en ? '1 Item 1 2 1,500 3,000' : '3,000 1,500 2 Item 1 1',
          ),
        );
        expect(
          text,
          contains(
            en
                ? '150 Item 150 2 1,649 3,298'
                : '3,298 1,649 2 Item 150 150',
          ),
        );
        // The totals and the signatures close the last page only.
        expect(capture.count('472,350'), 1);
        expect(capture.pages.last, contains('472,350'));
        if (en) {
          expect(capture.pageText(3), contains('Total 472,350 SYP'));
          expect(capture.pageText(3), contains('Received by Seller'));
          expect(capture.pageText(0), isNot(contains('Received')));
        } else {
          expectShaped(capture, 'المستلم', page: 3);
        }
        // Text, not pictures of text: a long invoice is a small file.
        expect(capture.bytes.length, lessThan(100 * 1024));
      });
    }

    test('mixed currencies print as the receipt strip prints them', () async {
      final invoice = crossCurrencyInvoice(
        customerName: 'Ahmad Hasan',
        extraCodes: const ['SYP'],
      );
      final capture = await invoiceOn(english, invoice);
      expectCleanText(capture);
      final text = capture.text;
      // The line priced in pounds on a dollar invoice: its ORIGINAL price
      // with its currency, the converted total with the invoice's.
      expect(text, contains('1 Sugar kg 10 5,000 SYP 3.85 USD'));
      // The line already in the invoice currency names no currency.
      expect(text, contains('2 Oil 2 2.50 5.00'));
      expect(text, contains('Total 8.85 USD'));
      // The total in the extra currency, and the rate it was made with.
      expect(text, contains('≈ 115,050 SYP'));
      expect(text, contains('1 USD = 13,000 SYP'));

      // In Arabic with currency symbols: nothing is reordered into a box.
      final ar = await invoiceOn(arabic, invoice);
      expectCleanText(ar);
      expect(ar.words, containsAll(['5,000', '3.85', '8.85', '115,050', r'$']));
      expect(ar.words, contains(probe.word('ل.س')));
      expect(ar.words, contains('≈'));
    });

    test('the item code and unit columns follow their switches', () async {
      final invoice = crossCurrencyInvoice();
      final withCode = await invoiceOn(
        english.copyWith(showItemCode: true),
        invoice,
      );
      expect(withCode.text, contains('Sugar 101'));
      final bare = await invoiceOn(
        english.copyWith(showUnit: false, showUnitPrice: false),
        invoice,
      );
      expectCleanText(bare);
      expect(bare.text, contains('# Item Qty Total'));
      expect(bare.text, isNot(contains('101')));
      // Without the price column a converted line needs no currency.
      expect(bare.text, contains('1 Sugar 10 3.85 2 Oil 2 5.00'));
    });

    test('a discount shows the subtotal and what was taken off', () async {
      final invoice = Invoice.fromCart(
        cart: const Cart()
            .add(const CartLine(
              name: 'Rice',
              unitPriceMinor: 10000,
              priceCurrencyCode: 'SYP',
              qtyThousandths: 2000,
            ))
            .withDiscount(const Discount.percent(1250)),
        ctx: CurrencyContext.of([syp, usd], baseCode: 'SYP'),
        createdAt: DateTime(2026, 11, 24, 9, 5),
      ).copyWith(invoiceNo: 8);
      final capture = await invoiceOn(english, invoice);
      expectCleanText(capture);
      expect(capture.text, contains('Subtotal 20,000'));
      expect(capture.text, contains('Discount 12.5% 2,500'));
      expect(capture.text, contains('Total 17,500 SYP'));

      FeatureGate.applyWithout([Feature.discount]);
      final off = await invoiceOn(english, invoice);
      expect(off.text, isNot(contains('Discount')));
      expect(off.text, contains('Total 17,500 SYP'));
    });

    test('COPY is boxed on every page of a reprint', () async {
      final copy = await invoiceOn(english, sypInvoice(lines: 150), copy: true);
      expectCleanText(copy);
      expect(copy.pageCount, 4);
      for (final page in copy.pages) {
        expect(page.where((w) => w == 'COPY'), hasLength(1));
      }
      expect(copy.text, isNot(contains('VOID')));

      final ar = await invoiceOn(arabic, sypInvoice(lines: 150), copy: true);
      expectCleanText(ar);
      for (var page = 0; page < ar.pageCount; page++) {
        expectShaped(ar, 'نسخة', page: page);
      }
    });

    test('VOID is stamped and written across every page', () async {
      final qr = english.copyWith(
        paymentQrEnabled: true,
        paymentQrText: 'https://pay.example/hope',
      );
      final capture = await invoiceOn(qr, voided(sypInvoice(lines: 150)));
      expectCleanText(capture);
      expect(capture.pageCount, 4);
      for (final page in capture.pages) {
        // The boxed mark over the page and the word across it.
        expect(page.where((w) => w == 'VOID'), hasLength(2));
      }
      expect(capture.text, contains('Voided on: 2026/11/26 10:05'));
      // A voided invoice asks nobody to pay.
      expect(capture.text, isNot(contains('Scan to pay')));

      // A reprint of a voided invoice carries both marks.
      final both = await invoiceOn(qr, voided(sypInvoice()), copy: true);
      expect(both.text, contains('VOID COPY'));

      final ar = await invoiceOn(arabic, voided(sypInvoice()));
      expectCleanText(ar);
      expectShaped(ar, 'ملغاة');
      // The app's own "أُلغيت في" — a vowel mark right after the hamza —
      // is what the pdf package's bidi pass cannot take: it is drawn
      // without the mark (see "text the bidi pass can take" below).
      expectShaped(ar, 'ألغيت في:');
      expect(ar.text, contains('2026/11/26'));
    });

    test('the payment QR follows its settings', () async {
      final qr = english.copyWith(
        paymentQrEnabled: true,
        paymentQrText: 'https://pay.example/hope',
        paymentQrNote: 'Hope Bank 0012 3456',
      );
      final plain = await invoiceOn(english, sypInvoice());
      final withQr = await invoiceOn(qr, sypInvoice());
      expectCleanText(withQr);
      expect(plain.text, isNot(contains('Scan to pay')));
      expect(withQr.text, contains('Scan to pay Hope Bank 0012 3456'));
      // The code itself is drawn (as squares): the page got heavier.
      expect(withQr.bytes.length, greaterThan(plain.bytes.length + 300));

      // "Only when something is left to pay": not on a sale paid in full.
      final unpaidOnly = qr.copyWith(paymentQrWhen: PaymentQrWhen.unpaidOnly);
      final paid = await invoiceOn(unpaidOnly, sypInvoice());
      expect(paid.text, isNot(contains('Scan to pay')));
      final onCredit = await invoiceOn(
        unpaidOnly,
        sypInvoice().copyWith(paidMinor: 1000),
      );
      expect(onCredit.text, contains('Scan to pay'));

      // Its own caption, or none.
      final own = await invoiceOn(
        qr.copyWith(paymentQrCaption: 'Pay by ShamCash'),
        sypInvoice(),
      );
      expect(own.text, contains('Pay by ShamCash'));
      expect(own.text, isNot(contains('Scan to pay')));
    });

    test('the debt lines: paid, remaining, balance before and after',
        () async {
      final invoice = Invoice.fromCart(
        cart: const Cart().add(const CartLine(
          name: 'Rice',
          unitPriceMinor: 6002,
          priceCurrencyCode: 'SYP',
          qtyThousandths: 1000,
        )),
        ctx: CurrencyContext.of([syp, usd], baseCode: 'SYP'),
        createdAt: DateTime(2026, 11, 24, 9, 5),
        customerId: 1,
        customerName: 'Ahmad Hasan',
      ).copyWith(
        invoiceNo: 9,
        paidMinor: 1000,
        prevBalanceBaseMinor: 5000,
        newBalanceBaseMinor: 10002,
      );
      final settings = english.copyWith(
        showPreviousBalance: true,
        showNewBalance: true,
      );
      final capture = await invoiceOn(settings, invoice);
      expectCleanText(capture);
      final text = capture.text;
      expect(text, contains('Paid 1,000 SYP'));
      expect(text, contains('Remaining (debt) 5,002 SYP'));
      expect(text, contains('Previous balance owes 5,000 SYP'));
      expect(text, contains('New balance owes 10,002 SYP'));

      // The balances are off by default.
      final defaults = await invoiceOn(english, invoice);
      expect(defaults.text, contains('Remaining (debt) 5,002 SYP'));
      expect(defaults.text, isNot(contains('balance')));

      // With the ledger off the settings arrive without debt lines.
      final off = await invoiceOn(settings.withoutDebtLines(), invoice);
      expect(off.text, isNot(contains('Paid')));
      expect(off.text, isNot(contains('Remaining')));
      expect(off.text, isNot(contains('balance')));
      expect(off.text, contains('Total 6,002 SYP'));

      // A credit balance reads "credit", and the Arabic words are shaped.
      final ar = await invoiceOn(
        arabic.copyWith(showPreviousBalance: true, showNewBalance: true),
        invoice.copyWith(prevBalanceBaseMinor: -3000, newBalanceBaseMinor: 2002),
      );
      expectCleanText(ar);
      for (final phrase in [
        'المدفوع',
        'الباقي (دين)',
        'الرصيد السابق',
        'الرصيد الجديد',
        'له',
        'عليه',
      ]) {
        expectShaped(ar, phrase);
      }
      expect(ar.words, containsAll(['1,000', '5,002', '3,000', '2,002']));
    });

    test('the customer block: name, phone, address — by their switches',
        () async {
      final invoice = wholesaleInvoice();
      final capture = await invoiceOn(english, invoice);
      expectCleanText(capture);
      expect(capture.text, contains('Customer: Ahmad Hasan'));
      expect(capture.text, contains('Phone: 0944 123 456'));
      expect(capture.text, contains('Address: Damascus, Mazzeh 12'));

      // A paper that hides who the customer is does not say where they are.
      final hidden = await invoiceOn(
        english.copyWith(showCustomerName: false, showCustomerPhone: false),
        invoice,
      );
      expect(hidden.text, isNot(contains('Ahmad')));
      expect(hidden.text, isNot(contains('0944')));
      expect(hidden.text, isNot(contains('Mazzeh')));

      FeatureGate.applyWithout([Feature.customers]);
      final off = await invoiceOn(english, invoice);
      expect(off.text, isNot(contains('Ahmad')));
      expect(off.text, isNot(contains('Mazzeh')));
    });

    test('the price level prints only when switched on in both places',
        () async {
      final invoice = wholesaleInvoice();
      final shown = english.copyWith(showPriceLevel: true);

      // The shop never switched price levels on: nothing, whatever is saved.
      final off = await invoiceOn(shown, invoice);
      expect(off.text, isNot(contains('Price level')));

      FeatureGate.switchOn([Feature.priceLevels]);
      final on = await invoiceOn(shown, invoice);
      expectCleanText(on);
      expect(on.text, contains('Price level: Wholesale'));

      final unset = await invoiceOn(english, invoice);
      expect(unset.text, isNot(contains('Price level')));

      // An invoice sold without a level has nothing to print.
      final none = await invoiceOn(shown, sypInvoice());
      expect(none.text, isNot(contains('Price level')));

      final ar = await invoiceOn(
        arabic.copyWith(showPriceLevel: true),
        wholesaleInvoice(levelName: 'جملة'),
      );
      expectCleanText(ar);
      expectShaped(ar, 'مستوى السعر:');
      expectShaped(ar, 'جملة');
    });

    test('a line sold by the package says what the package holds', () async {
      final capture = await invoiceOn(english, wholesaleInvoice());
      expectCleanText(capture);
      // 3 cartons of 12 at 60,000.
      expect(capture.text, contains('1 Tea carton × 12 pc 3 60,000 180,000'));
      final noUnit = await invoiceOn(
        english.copyWith(showUnit: false),
        wholesaleInvoice(),
      );
      expect(noUnit.text, isNot(contains('carton')));
      expect(noUnit.text, isNot(contains('×')));
      // A line sold by the piece has no such line.
      final plain = await invoiceOn(english, sypInvoice());
      expect(plain.text, isNot(contains('×')));
    });

    test('notes: the shop\'s standing notes and the invoice\'s own', () async {
      final settings = english.copyWith(
        a4Notes: 'Goods are returned within 3 days.\nBank: Hope 0012 3456',
      );
      final capture = await invoiceOn(settings, wholesaleInvoice());
      expectCleanText(capture);
      expect(capture.text, contains('Notes Goods are returned within 3 days.'));
      expect(capture.text, contains('Bank: Hope 0012 3456'));
      expect(capture.text, contains('Deliver before noon'));

      final none = await invoiceOn(english, sypInvoice());
      expect(none.text, isNot(contains('Notes')));

      final ar = await invoiceOn(
        arabic.copyWith(a4Notes: 'تُرد البضاعة خلال 3 أيام'),
        sypInvoice(),
      );
      expectCleanText(ar);
      expectShaped(ar, 'ملاحظات');
      expectShaped(ar, 'تُرد البضاعة خلال 3 أيام');
    });

    test('the signature lines can be switched off', () async {
      final off = await invoiceOn(
        english.copyWith(a4SignatureLines: false),
        sypInvoice(),
      );
      expect(off.text, isNot(contains('Received by')));
      expect(off.text, isNot(contains('Seller')));
      expect(off.text, contains('Total 6,002 SYP'));
    });

    test('the totals, the payment QR and the signature lines are never '
        'split over two pages', () async {
      final qr = english.copyWith(
        paymentQrEnabled: true,
        paymentQrText: 'https://pay.example/hope',
      );
      // Whatever the number of lines, the page that carries the total
      // carries the lines to sign on — and never those alone.
      // ("Total" alone is a column of the table, on every page.)
      final total = RegExp(r'Total [\d,]+ SYP');
      for (var lines = 28; lines <= 44; lines++) {
        final capture = await invoiceOn(qr, sypInvoice(lines: lines));
        expect(capture.warnings, isEmpty);
        final last = capture.pageText(capture.pageCount - 1);
        expect(last, contains(total), reason: '$lines lines');
        expect(last, contains('Scan to pay'), reason: '$lines lines');
        expect(last, contains('Received by Seller'), reason: '$lines lines');
        expect(capture.count('Seller'), 1, reason: '$lines lines');
        for (var page = 0; page < capture.pageCount - 1; page++) {
          expect(
            capture.pageText(page),
            isNot(contains(total)),
            reason: '$lines lines, page ${page + 1}',
          );
        }
      }
    });

    test('a page of terms runs under the totals at full width, over as many '
        'pages as it needs, the signature lines after it', () async {
      final terms = [
        for (var i = 1; i <= 90; i++)
          'Term $i: goods stay the property of the seller until they are '
              'paid for in full, and are returned within three days only.',
      ].join('\n');
      final capture = await invoiceOn(
        english.copyWith(a4Notes: terms),
        wholesaleInvoice(),
      );
      expectCleanText(capture);
      expect(capture.pageCount, greaterThan(1));
      final text = capture.text;
      for (final i in [1, 45, 90]) {
        expect(text, contains('Term $i: goods stay the property'));
      }
      // The invoice's own note too, and the order: totals, notes, signing.
      expect(text, contains('Deliver before noon'));
      final total = text.indexOf('Total 180,000 SYP');
      final notes = text.indexOf('Notes Term 1:');
      final signing = text.lastIndexOf('Received by Seller');
      expect(total, isNonNegative);
      expect(notes, greaterThan(total));
      expect(signing, greaterThan(text.indexOf('Term 90:')));
      expect(capture.count('Seller'), 1);
      expect(capture.pageText(0), contains('Total 180,000 SYP'));
      expect(
        capture.pageText(capture.pageCount - 1),
        contains('Received by Seller'),
      );

      // One paragraph longer than a page is cut, not refused.
      final wall = List.filled(900, 'goods stay the property of the seller')
          .join(' ');
      final long = await invoiceOn(
        english.copyWith(a4Notes: wall),
        sypInvoice(),
      );
      expect(long.warnings, isEmpty);
      expect(long.pageCount, greaterThan(1));
      expect(long.count('property'), 900);

      final ar = await invoiceOn(
        arabic.copyWith(
          a4Notes: [
            for (var i = 1; i <= 90; i++)
              'تبقى البضاعة ملكاً للبائع حتى سداد كامل قيمتها ولا تُرد بعد '
                  'ثلاثة أيام من تاريخ الفاتورة رقم $i',
          ].join('\n'),
        ),
        sypInvoice(),
      );
      expectCleanText(ar);
      expect(ar.pageCount, greaterThan(1));
      expectShaped(ar, 'المستلم', page: ar.pageCount - 1);
    });

    test('a vowel mark after a hamza letter does not stop the document',
        () async {
      // "أَحمد", "إِيمان", "آًّ": the pdf package's bidi pass throws on a
      // combining mark that follows a letter with its hamza built in.
      const names = ['أَحمد الحسن', 'إِيمان', 'مؤَسسة آًّ', 'José́ café'];
      for (final settings in [english, arabic]) {
        for (final name in names) {
          final capture = await invoiceOn(
            settings.copyWith(a4Notes: name, headerText: name),
            crossCurrencyInvoice(customerName: name, customerPhone: '0944'),
          );
          expect(capture.warnings, isEmpty, reason: name);
          expect(capture.pageCount, 1, reason: name);
        }
      }
      // The name is still there, without the one mark.
      final capture = await invoiceOn(
        arabic,
        crossCurrencyInvoice(customerName: 'أَحمد الحسن'),
      );
      expectCleanText(capture);
      expectShaped(capture, 'أحمد الحسن');
    });

    test('a trial says so on every page instead of the Souqi line', () async {
      final capture = await invoiceOn(
        english.copyWith(trialNotice: true),
        sypInvoice(lines: 150),
      );
      for (var page = 0; page < capture.pageCount; page++) {
        expect(capture.pageText(page), contains('Trial version'));
        expect(capture.pageText(page), isNot(contains('Powered by')));
      }
      final ar = await invoiceOn(
        arabic.copyWith(trialNotice: true),
        sypInvoice(),
      );
      expectShaped(ar, 'نسخة تجريبية');

      final quiet = await invoiceOn(
        english.copyWith(showPoweredBy: false),
        sypInvoice(),
      );
      expect(quiet.text, isNot(contains('Powered by')));
      expect(quiet.text, isNot(contains('Trial')));
    });

    test('contact numbers go above or below, as set', () async {
      const contacts = [
        InvoiceContact(name: 'Sales', phone: '0944 111 222'),
        InvoiceContact(phone: '+963 11 333 4444'),
      ];
      final top = await invoiceOn(
        english.copyWith(showContacts: true, contacts: contacts),
        sypInvoice(lines: 150),
      );
      expectCleanText(top);
      expect(top.pageText(0), contains('Sales: 0944 111 222'));
      expect(top.pageText(0), contains('+963 11 333 4444'));
      expect(top.pageText(1), isNot(contains('Sales:')));

      final foot = await invoiceOn(
        english.copyWith(
          showContacts: true,
          contacts: contacts,
          contactsPosition: ContactsPosition.footer,
        ),
        sypInvoice(lines: 150),
      );
      for (var page = 0; page < foot.pageCount; page++) {
        expect(foot.pageText(page), contains('Sales: 0944 111 222'));
      }

      final off = await invoiceOn(
        english.copyWith(contacts: contacts),
        sypInvoice(),
      );
      expect(off.text, isNot(contains('Sales:')));
    });

    test('Arabic names on an English page are shaped, in typed order',
        () async {
      final invoice = Invoice.fromCart(
        cart: const Cart().add(const CartLine(
          name: 'سكر Sugar 1kg',
          unitName: 'كغ',
          unitPriceMinor: 5000,
          priceCurrencyCode: 'SYP',
          qtyThousandths: 1000,
        )),
        ctx: CurrencyContext.of([syp, usd], baseCode: 'SYP'),
        createdAt: DateTime(2026, 11, 24, 9, 5),
        customerId: 1,
        customerName: 'أحمد الحسن',
      ).copyWith(invoiceNo: 5);
      final capture = await invoiceOn(
        english.copyWith(shopName: 'متجر الأمل', footerText: 'شكراً لزيارتكم'),
        invoice,
      );
      expectCleanText(capture);
      expectShaped(capture, 'متجر الأمل');
      expectShaped(capture, 'أحمد الحسن');
      expectShaped(capture, 'شكراً لزيارتكم');
      expect(capture.text, contains('Customer:'));
      // The mixed item name: its Arabic word, then the Latin ones.
      expect(capture.text, contains('${probe.word('سكر')} Sugar 1kg'));
    });

    test('what Tajawal cannot draw is left out, never boxed', () async {
      final settings = english.copyWith(
        shopName: 'Hope \u{1F600} Store',
        headerText: 'Open 9–5 ❤ prices in ₺',
        footerText: 'Thanks \u{1F64F}',
        a4Notes: 'Tab\there',
      );
      final invoice = Invoice.fromCart(
        cart: const Cart().add(const CartLine(
          name: 'Phone \u{1F4F1} case',
          unitPriceMinor: 5000,
          priceCurrencyCode: 'SYP',
          qtyThousandths: 1000,
        )),
        ctx: CurrencyContext.of([syp, usd], baseCode: 'SYP'),
        createdAt: DateTime(2026, 11, 24, 9, 5),
        customerId: 1,
        // A name pasted from a chat, with its direction marks.
        customerName: '$rleأحمد$pdf$rlm Ahmad',
      ).copyWith(invoiceNo: 6);
      final capture = await invoiceOn(settings, invoice);
      expectCleanText(capture);
      expect(capture.text, contains('Hope Store'));
      expect(capture.text, contains('prices in'));
      expect(capture.text, contains('Thanks'));
      expect(capture.text, contains('Phone case'));
      expect(capture.text, contains('Tab here'));
      expect(capture.words, contains('Ahmad'));
      expectShaped(capture, 'أحمد');

      final ar = await invoiceOn(
        arabic.copyWith(headerText: 'أهلاً \u{1F600} بكم', a4Notes: 'شكراً ❤'),
        invoice,
      );
      expectCleanText(ar);
      expectShaped(ar, 'أهلاً بكم');
    });

    test('sold card codes are listed in the clear, grouped', () async {
      final invoice = sypInvoice();
      final codes = [
        InvoiceCode(
          id: 1,
          productName: 'Syriatel 5000',
          code: '1234567890123456',
          masked: '•••• 3456',
          serial: 'SN-7781',
          expiryAt: DateTime(2027, 3, 1),
        ),
        const InvoiceCode(
          id: 2,
          productName: 'MTN 2000',
          code: null,
          masked: '•••• 9911',
          unreadable: true,
        ),
      ];
      final capture = await invoiceOn(english, invoice, codes: codes);
      expectCleanText(capture);
      final text = capture.text;
      expect(text, contains('Card codes'));
      expect(text, contains('Syriatel 5000 1234 5678 9012 3456'));
      expect(text, contains('SN-7781'));
      expect(text, contains('MTN 2000 •••• 9911'));

      final ar = await invoiceOn(arabic, invoice, codes: codes);
      expectCleanText(ar);
      expectShaped(ar, 'رموز البطاقات');
      // The digits of a code keep their order on an Arabic page.
      expect(ar.text, contains('1234 5678 9012 3456'));

      // Without the voucher feature a stray list is not printed.
      FeatureGate.applyWithout([Feature.vouchers]);
      final off = await invoiceOn(english, invoice, codes: codes);
      expect(off.text, isNot(contains('Card codes')));
      expect(off.text, isNot(contains('1234')));
    });

    test('a logo is placed in the letterhead of the first page', () async {
      // A small grey square.
      final png = encodePngRgb(
        width: 8,
        height: 8,
        rgb: Uint8List.fromList(List.filled(8 * 8 * 3, 0x60)),
      );
      final capture = await invoiceOn(
        english.copyWith(logoPng: () => png),
        sypInvoice(),
      );
      expectCleanText(capture);
      expect(capture.text, contains('Hope Store'));
      expect(capture.pageCount, 1);
    });
  });

  group('A4 return', () {
    InvoiceReturn document({
      int cash = 12000,
      int debt = 0,
      String? reason = 'damaged bag',
    }) =>
        InvoiceReturn(
          id: 5,
          returnNo: 12,
          invoiceId: 3,
          invoiceNo: 152,
          createdAt: DateTime(2026, 11, 27, 16, 30),
          currencyCode: 'SYP',
          baseCurrencyCode: 'SYP',
          rate: RateFraction.one,
          refundMinor: cash + debt,
          refundBaseMinor: cash + debt,
          method: debt > 0 ? RefundMethod.debt : RefundMethod.cash,
          cashMinor: cash,
          debtMinor: debt,
          creditMinor: 0,
          reason: reason,
          customerId: 1,
          customerName: 'Ahmad Hasan',
          customerPhone: '0944 123 456',
          items: [
            InvoiceReturnItem(
              id: 1,
              invoiceItemId: 1,
              productName: 'Sugar',
              productCode: '101',
              kind: ProductKind.goods,
              unitName: 'kg',
              qtyThousandths: 1500,
              grossMinor: 12000,
              refundMinor: cash + debt - 1000,
            ),
            const InvoiceReturnItem(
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

    Future<A4Capture> returnOn(
      InvoiceSettings settings,
      InvoiceReturn value, {
      bool copy = false,
    }) =>
        A4Capture.of(
          (fonts) => buildA4Return(
            value,
            context: contextOf(settings, fonts),
            copy: copy,
          ),
        );

    test('English: number, invoice, customer, lines, refund, reason',
        () async {
      // The payment QR is on — and must not reach a return.
      final settings = english.copyWith(
        paymentQrEnabled: true,
        paymentQrText: 'https://pay.example/hope',
      );
      final capture = await returnOn(settings, document());
      expectCleanText(capture);
      expect(capture.pageCount, 1);
      final text = capture.text;
      expect(text, contains('Hope Store'));
      expect(text, contains('Customer: Ahmad Hasan Phone: 0944 123 456'));
      expect(text, contains('Return no. 12 From invoice 152'));
      expect(text, contains('Date: 2026/11/27 16:30'));
      expect(text, contains('# Item Unit Qty Refund'));
      expect(text, contains('1 Sugar kg 1.5 11,000 2 Tea 1 1,000'));
      expect(text, contains('Refund total 12,000 SYP'));
      expect(text, contains('Refund method Cash'));
      expect(text, contains('Reason damaged bag'));
      expect(text, contains('Received by Seller'));
      expect(text, contains('Page 1 of 1'));
      expect(text, isNot(contains('Scan to pay')));
      expect(text, isNot(contains('COPY')));
    });

    test('a refund given back two ways says each amount; a copy is marked',
        () async {
      final capture = await returnOn(
        english,
        document(cash: 5000, debt: 7000, reason: null),
        copy: true,
      );
      expectCleanText(capture);
      expect(capture.text, contains('Refund total 12,000 SYP'));
      expect(capture.text, contains('7,000 SYP'));
      expect(capture.text, contains('Cash 5,000 SYP'));
      expect(capture.text, isNot(contains('Refund method')));
      expect(capture.text, isNot(contains('Reason')));
      expect(capture.count('COPY'), 1);
    });

    test('Arabic', () async {
      final capture = await returnOn(arabic, document(reason: 'كيس تالف'));
      expectCleanText(capture);
      for (final phrase in [
        'متجر الأمل',
        'مرتجع رقم',
        'من فاتورة',
        'المردود',
        'المبلغ المردود',
        'طريقة الرد',
        'نقداً',
        'السبب',
        'كيس تالف',
        'المستلم',
      ]) {
        expectShaped(capture, phrase);
      }
      expect(capture.words, containsAll(['12', '152', '11,000', '12,000']));
    });
  });

  group('A4 payment receipt', () {
    DebtEntry payment({
      int amount = 4000,
      int before = 10000,
      int? origAmount,
      String? origCurrency,
      RateFraction? origRate,
      String? note,
      int? reversedById,
    }) =>
        DebtEntry(
          id: 9,
          customerId: 1,
          type: DebtEntryType.payment,
          direction: -1,
          amountBaseMinor: amount,
          origAmountMinor: origAmount,
          origCurrencyCode: origCurrency,
          origRate: origRate,
          paymentMethod: PaymentMethod.cash,
          receiptNo: 37,
          balanceBeforeBaseMinor: before,
          note: note,
          createdAt: DateTime(2026, 11, 25, 14, 35),
          recordedAt: DateTime(2026, 11, 25, 14, 35),
          reversedById: reversedById,
        );

    Future<A4Capture> receiptOn(
      InvoiceSettings settings,
      DebtEntry entry, {
      bool copy = false,
      String name = 'Ahmad Hasan',
    }) =>
        A4Capture.of(
          (fonts) => buildA4Receipt(
            ReceiptData(
              payment: entry,
              customerName: name,
              customerPhone: '0944 123 456',
              customerAddress: 'Damascus, Mazzeh 12',
              baseCurrencyCode: 'SYP',
            ),
            context: contextOf(settings, fonts),
            copy: copy,
          ),
        );

    test('English: who paid, the balance before, the amount, the balance '
        'after', () async {
      final capture = await receiptOn(english, payment(note: 'first part'));
      expectCleanText(capture);
      expect(capture.pageCount, 1);
      final text = capture.text;
      expect(text, contains('Received from: Ahmad Hasan'));
      expect(text, contains('Phone: 0944 123 456'));
      expect(text, contains('Address: Damascus, Mazzeh 12'));
      expect(text, contains('Receipt no. 37'));
      expect(text, contains('Date: 2026/11/25 14:35'));
      expect(text, contains('Previous balance owes 10,000 SYP'));
      expect(text, contains('Amount paid 4,000 SYP'));
      expect(text, contains('Method Cash'));
      expect(text, contains('New balance owes 6,000 SYP'));
      expect(text, contains('Note first part'));
      expect(text, contains('Received by Seller'));
      expect(text, isNot(contains('CANCELLED')));
    });

    test('paid in another currency: what was handed over, and the rate',
        () async {
      final capture = await receiptOn(
        english,
        payment(
          amount: 130000,
          before: 100000,
          origAmount: 1000,
          origCurrency: 'USD',
          origRate: const RateFraction(13000, 1),
        ),
      );
      expectCleanText(capture);
      expect(capture.text, contains('Amount paid 130,000 SYP'));
      expect(capture.text, contains('Received as 10.00 USD'));
      expect(capture.text, contains('1 USD = 13,000 SYP'));
      // Paid more than was owed: the customer is now in credit.
      expect(capture.text, contains('New balance credit 30,000 SYP'));
    });

    test('a reversed payment is CANCELLED, and never carries the QR',
        () async {
      final settings = english.copyWith(
        paymentQrEnabled: true,
        paymentQrText: 'https://pay.example/hope',
        paymentQrOnReceipts: true,
      );
      final live = await receiptOn(settings, payment());
      expect(live.text, contains('Scan to pay'));
      expect(live.text, isNot(contains('CANCELLED')));

      final reversed =
          await receiptOn(settings, payment(reversedById: 11), copy: true);
      expectCleanText(reversed);
      // The boxed mark and the word across the page.
      expect(reversed.count('CANCELLED'), 2);
      expect(reversed.count('COPY'), 1);
      expect(reversed.text, isNot(contains('Scan to pay')));

      // Off by default on receipts.
      final off = await receiptOn(
        settings.copyWith(paymentQrOnReceipts: false),
        payment(),
      );
      expect(off.text, isNot(contains('Scan to pay')));
    });

    test('Arabic', () async {
      final capture = await receiptOn(
        arabic,
        payment(reversedById: 11),
        name: 'أحمد الحسن',
      );
      expectCleanText(capture);
      for (final phrase in [
        'سند قبض رقم',
        'استلمنا من:',
        'أحمد الحسن',
        'الرصيد السابق',
        'المبلغ المدفوع',
        'الطريقة',
        'الرصيد الجديد',
        'عليه',
        'ملغى',
      ]) {
        expectShaped(capture, phrase);
      }
      expect(capture.words, containsAll(['37', '10,000', '4,000', '6,000']));
    });
  });

  group('A4 account statement', () {
    String grouped(int value) {
      final digits = '${value.abs()}';
      final out = StringBuffer();
      for (var i = 0; i < digits.length; i++) {
        if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
        out.write(digits[i]);
      }
      return out.toString();
    }

    /// Brought forward [opening]; then invoices of 8,000 and receipts of
    /// 3,000 in turn, one a day.
    StatementData statement({
      int entries = 2,
      int opening = 15000,
      String name = 'Ahmad Hasan',
      bool reversedFirst = false,
    }) {
      var running = opening;
      final lines = <LedgerLine>[];
      for (var i = 0; i < entries; i++) {
        final at = DateTime(2026, 11, 2).add(Duration(days: i));
        final debit = i.isEven;
        final entry = DebtEntry(
          id: i + 1,
          customerId: 1,
          type: debit ? DebtEntryType.debt : DebtEntryType.payment,
          direction: debit ? 1 : -1,
          amountBaseMinor: debit ? 8000 : 3000,
          invoiceNo: debit ? 152 + i : null,
          receiptNo: debit ? null : 37 + i,
          reversedById: reversedFirst && i == 0 ? 99 : null,
          createdAt: at,
          recordedAt: at,
        );
        running += entry.signedBaseMinor;
        lines.add(LedgerLine(entry: entry, balanceAfterBaseMinor: running));
      }
      return StatementData(
        statement: AccountStatement(
          from: DateTime(2026, 11),
          to: DateTime(2026, 12),
          openingBalanceBaseMinor: opening,
          lines: lines,
        ),
        customerName: name,
        customerPhone: '0944 123 456',
        customerAddress: 'Damascus, Mazzeh 12',
        baseCurrencyCode: 'SYP',
        printedAt: DateTime(2026, 11, 25, 16),
      );
    }

    Future<A4Capture> statementOn(
      InvoiceSettings settings,
      StatementData data, {
      bool copy = false,
    }) =>
        A4Capture.of(
          (fonts) => buildA4Statement(
            data,
            context: contextOf(settings, fonts),
            copy: copy,
          ),
        );

    test('English: opening, every entry with its running balance, closing',
        () async {
      final capture = await statementOn(english, statement());
      expectCleanText(capture);
      expect(capture.pageCount, 1);
      final text = capture.text;
      expect(text, contains('Customer: Ahmad Hasan'));
      expect(text, contains('Address: Damascus, Mazzeh 12'));
      expect(text, contains('Account statement'));
      // The last day of the range, not its exclusive end.
      expect(text, contains('Period: 2026/11/01 — 2026/11/30'));
      expect(text, contains('Printed on: 2026/11/25 16:00'));
      expect(text, contains('Date Description Debit Credit Balance'));
      expect(text, contains('Balance brought forward owes 15,000'));
      expect(text, contains('2026/11/02 Invoice 152 8,000 owes 23,000'));
      expect(text, contains('2026/11/03 Receipt 38 3,000 owes 20,000'));
      // The closing row of the table, then the totals box.
      expect(text, contains('Closing balance 8,000 3,000 owes 20,000'));
      expect(text, contains('Total debits 8,000 SYP'));
      expect(text, contains('Total credits 3,000 SYP'));
      expect(text, contains('Closing balance owes 20,000 SYP'));
      expect(text, contains('Received by Seller'));
      expect(text, contains('Page 1 of 1'));
    });

    test('400 entries: many pages, the header and the right balance on '
        'every row', () async {
      final data = statement(entries: 400);
      final capture = await statementOn(english, data, copy: true);
      expectCleanText(capture);
      expect(capture.pageCount, greaterThan(6));
      expect(capture.pages, hasLength(capture.pageCount));
      final hasRows = RegExp(r'(Invoice|Receipt) \d');
      for (var page = 0; page < capture.pageCount; page++) {
        final text = capture.pageText(page);
        // The table header over every page that carries rows (the last one
        // may hold the close of the statement alone).
        if (page == 0 || hasRows.hasMatch(text)) {
          expect(text, contains('Date Description Debit Credit Balance'));
        } else {
          expect(page, capture.pageCount - 1);
        }
        expect(text, contains('Page ${page + 1} of ${capture.pageCount}'));
        expect(text, contains('COPY'));
      }
      // The totals and the lines to sign on: together, on the last page.
      expect(capture.count('Seller'), 1);
      expect(
        capture.pageText(capture.pageCount - 1),
        contains('Received by Seller'),
      );
      // Every row carries the balance AFTER it, in order.
      final text = capture.text;
      var from = 0;
      for (final line in data.statement.lines) {
        final entry = line.entry;
        final row = '${entry.isDebit ? 'Invoice ${entry.invoiceNo}' : 'Receipt ${entry.receiptNo}'} '
            '${grouped(entry.amountBaseMinor)} '
            'owes ${grouped(line.balanceAfterBaseMinor)}';
        final at = text.indexOf(row, from);
        expect(at, isNonNegative, reason: 'missing or out of order: $row');
        from = at + row.length;
      }
      final closing = data.statement.closingBalanceBaseMinor;
      expect(closing, 15000 + 200 * 8000 - 200 * 3000);
      expect(
        capture.pageText(capture.pageCount - 1),
        contains('Closing balance owes ${grouped(closing)} SYP'),
      );
      expect(capture.bytes.length, lessThan(250 * 1024));
    });

    test('a credit balance, a cancelled entry, an empty period', () async {
      // Brought forward in credit, crossing into debt.
      final credit = await statementOn(
        english,
        statement(opening: -5000, reversedFirst: true),
      );
      expectCleanText(credit);
      expect(credit.text, contains('Balance brought forward credit 5,000'));
      expect(credit.text, contains('Invoice 152 (Reversed) 8,000 owes 3,000'));
      // Settled to the pound: the bare amount, neither word.
      expect(credit.text, contains('Receipt 38 3,000 0'));

      final empty = await statementOn(english, statement(entries: 0));
      expectCleanText(empty);
      expect(empty.text, contains('No entries in this period'));
      expect(empty.text, contains('Closing balance owes 15,000 SYP'));
    });

    test('the payment QR goes on a statement that leaves something to pay',
        () async {
      final settings = english.copyWith(
        paymentQrEnabled: true,
        paymentQrText: 'https://pay.example/hope',
        paymentQrWhen: PaymentQrWhen.unpaidOnly,
      );
      final owing = await statementOn(settings, statement());
      expect(owing.text, contains('Scan to pay'));
      final inCredit = await statementOn(settings, statement(opening: -90000));
      expect(inCredit.text, isNot(contains('Scan to pay')));
      final off = await statementOn(
        settings.copyWith(paymentQrOnStatements: false),
        statement(),
      );
      expect(off.text, isNot(contains('Scan to pay')));
    });

    test('Arabic: shaped, columns reversed, the period from the right',
        () async {
      final capture =
          await statementOn(arabic, statement(name: 'أحمد الحسن'));
      expectCleanText(capture);
      for (final phrase in [
        'كشف حساب',
        'الزبون:',
        'أحمد الحسن',
        'الفترة:',
        'تاريخ الطباعة:',
        'البيان',
        'مدين',
        'دائن',
        'الرصيد',
        'رصيد سابق',
        'الرصيد الختامي',
        'مجموع المدين',
        'مجموع الدائن',
        'عليه',
      ]) {
        expectShaped(capture, phrase);
      }
      final text = capture.text;
      // One left-to-right text: the first day is written last, so that it
      // sits on the right, where an Arabic reader starts.
      expect(text, contains('2026/11/30 — 2026/11/01'));
      // The header row from its last column to its first.
      expect(
        text,
        contains(
          [
            for (final label in ['الرصيد', 'دائن', 'مدين', 'البيان', 'التاريخ'])
              probe.word(label),
          ].join(' '),
        ),
      );
      expect(capture.words, containsAll(['23,000', '20,000', '8,000', '3,000']));
    });
  });

  group('where the words sit', () {
    A4Kit kitOf(InvoiceSettings settings) =>
        A4Kit(contextOf(settings, probe.fonts));

    test('an amount: the number, then its currency, by the page', () {
      final ar = kitOf(arabic);
      final en = kitOf(english);
      // Arabic reads from the right: the number is right of its currency.
      expect(
        probe.leftToRight(ar.amount(5000, 'SYP'), rtl: true),
        [probe.word('ل.س'), '5,000'],
      );
      expect(probe.leftToRight(en.amount(5000, 'SYP'), rtl: false),
          ['5,000', 'SYP']);
      // An Arabic symbol on an English page still follows the number.
      final symbol = kitOf(
        english.copyWith(currencyDisplay: CurrencyDisplay.symbol),
      );
      expect(
        probe.leftToRight(symbol.amount(5000, 'SYP'), rtl: false),
        ['5,000', probe.word('ل.س')],
      );
      expect(probe.leftToRight(symbol.amount(250, 'USD'), rtl: false),
          ['2.50', r'$']);
      expect(probe.leftToRight(ar.amount(250, 'USD'), rtl: true),
          [r'$', '2.50']);
    });

    test('a balance in words keeps word, number and currency apart', () {
      expect(
        probe.leftToRight(kitOf(arabic).balance(5000, 'SYP'), rtl: true),
        [probe.word('ل.س'), '5,000', probe.word('عليه')],
      );
      expect(
        probe.leftToRight(kitOf(arabic).balance(-5000, 'SYP'), rtl: true),
        [probe.word('ل.س'), '5,000', probe.word('له')],
      );
      expect(
        probe.leftToRight(kitOf(english).balance(-5000, 'SYP'), rtl: false),
        ['credit', '5,000', 'SYP'],
      );
      expect(
        probe.leftToRight(kitOf(english).balance(0, 'SYP'), rtl: false),
        ['0', 'SYP'],
      );
    });

    test('the rate line reads "1 USD = 13,000 SYP" in page order', () {
      expect(
        probe.leftToRight(
          kitOf(english).rateLine('USD', '13,000', 'SYP'),
          rtl: false,
        ),
        ['1', 'USD', '=', '13,000', 'SYP'],
      );
      expect(
        probe.leftToRight(
          kitOf(arabic).rateLine('USD', '13,000', 'SYP'),
          rtl: true,
        ),
        [probe.word('ل.س'), '13,000', '=', r'$', '1'],
      );
    });

    test('a phone typed in groups keeps its order beside Arabic', () {
      final ar = kitOf(arabic);
      expect(
        probe.leftToRight(ar.freeText('هاتف 011 222 3333'), rtl: true),
        ['011', '222', '3333', probe.word('هاتف')],
      );
      // Alone on its line it is plain left-to-right text.
      expect(
        probe.leftToRight(ar.freeText('011 222 3333'), rtl: true),
        ['011', '222', '3333'],
      );
      expect(
        probe.leftToRight(
          kitOf(english).freeText('Tel 011 222 3333'),
          rtl: false,
        ),
        ['Tel', '011', '222', '3333'],
      );
    });

    test('a mixed line on an English page keeps the typed order', () {
      final en = kitOf(english);
      final painted = probe.paint(en.text('Ahmad أحمد الحسن 0944'), rtl: false);
      expect(painted.warnings, isEmpty);
      final runs = painted.runs.toList()..sort((a, b) => a.x.compareTo(b.x));
      // The Arabic run itself reads from the right: its last word first.
      expect(
        [for (final run in runs) run.text],
        ['Ahmad', probe.word('الحسن'), probe.word('أحمد'), '0944'],
      );
    });

    test('a "label: value" field starts at the page\'s leading edge', () {
      const field = A4Field('الهاتف', '0944 123 456');
      expect(
        probe.leftToRight(kitOf(arabic).field(field), rtl: true, width: 300),
        ['0944', '123', '456', probe.word('الهاتف:')],
      );
      expect(
        probe.leftToRight(
          kitOf(english).field(const A4Field('Phone', '0944 123 456')),
          rtl: false,
          width: 300,
        ),
        ['Phone:', '0944', '123', '456'],
      );
      // The label hugs the right edge of an Arabic box.
      final label = probe
          .paint(kitOf(arabic).field(field), rtl: true, width: 300)
          .runs
          .firstWhere((run) => run.text == probe.word('الهاتف:'));
      expect(label.x, greaterThan(250));
    });

    test('a table: first column on the right in Arabic, left in English',
        () {
      List<String> headers(A4Kit kit, {required bool rtl}) {
        final l10n = kit.l10n;
        return probe.leftToRight(
          kit.table(
            [
              A4Column(l10n.a4ColNo, fixed: 24),
              A4Column(l10n.a4ColItem, flex: 5),
              A4Column(l10n.a4ColQty, flex: 2, align: A4Align.end),
              A4Column(l10n.a4ColTotal, flex: 2, align: A4Align.end),
            ],
            const [],
          ),
          rtl: rtl,
        );
      }

      expect(headers(kitOf(english), rtl: false), ['#', 'Item', 'Qty', 'Total']);
      expect(headers(kitOf(arabic), rtl: true), [
        for (final label in ['الإجمالي', 'الكمية', 'الصنف', 'م'])
          probe.word(label),
      ]);
    });

    test('numbers align to the end of their column', () {
      // The same amount in a 100-point table cell (a cell is exactly as
      // wide as its column): at its right edge in English, at its left edge
      // in Arabic.
      A4Run inCell(InvoiceSettings settings) {
        final kit = kitOf(settings);
        return probe
            .paint(
              pw.SizedBox(
                width: 100,
                child: kit.cell(kit.amount(5000, 'SYP', withCurrency: false)),
              ),
              rtl: kit.rtl,
              width: 100,
            )
            .runs
            .single;
      }

      expect(inCell(english).x, greaterThan(50));
      expect(inCell(arabic).x, lessThan(20));
    });
  });

  group('text the bidi pass can take', () {
    // The marks, from their code points (invisible or easy to lose here).
    final fatha = String.fromCharCode(0x064E);
    final damma = String.fromCharCode(0x064F);
    final shadda = String.fromCharCode(0x0651);
    final tanween = String.fromCharCode(0x064B);
    final acute = String.fromCharCode(0x0301);

    test('a mark right after a letter with a built-in hamza is dropped', () {
      expect(bidiPassSafe('أ$dammaلغيت في'), 'ألغيت في');
      expect(bidiPassSafe('أ$fathaحمد'), 'أحمد');
      expect(bidiPassSafe('إ${String.fromCharCode(0x0650)}يمان'), 'إيمان');
      // Every mark of a run of them.
      expect(bidiPassSafe('آ$tanween$shaddaب'), 'آب');
      expect(bidiPassSafe('مؤ$fathaسسة'), 'مؤسسة');
      expect(bidiPassSafe('é$acute'), 'é');
    });

    test('everything else is left exactly as typed', () {
      for (final text in [
        '',
        'Hope Store 5,000 SYP',
        'أحمد الحسن',
        'شكرا$tanween لزيارتكم',
        // A mark after a plain letter is kept, also beside a hamza letter.
        'ت$dammaرد البضاعة',
        'أهل$fatha$shaddaا',
        'e$acute',
      ]) {
        expect(bidiPassSafe(text), same(text));
      }
    });

    test('what it lets through, the page can set right to left', () {
      for (final raw in [
        'أ$dammaلغيت في: 2026/11/26',
        'آ$tanween$shadda أ$fatha إ$damma ؤ$shadda ئ$fatha',
      ]) {
        final shaped = probe.paint(
          pw.Text(bidiPassSafe(raw), textDirection: pw.TextDirection.rtl),
          rtl: true,
        );
        expect(shaped.warnings, isEmpty);
        expect(shaped.runs, isNotEmpty);
      }
    });
  });
}
