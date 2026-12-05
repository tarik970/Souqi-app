import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/printing/png_encoder.dart';
import 'package:souqi/core/printing/raster.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/domain/models/tax.dart';
import 'package:souqi/features/a4/a4_documents.dart';
import 'package:souqi/features/a4/a4_layout.dart';
import 'package:souqi/features/debts/debt_output.dart';
import 'package:souqi/features/debts/debt_papers.dart';
import 'package:souqi/features/debts/receipt_screen.dart';
import 'package:souqi/features/debts/report/debt_report_pdf.dart';
import 'package:souqi/features/invoice/invoice_output.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/invoice/invoice_view.dart';
import 'package:souqi/features/region/region_presets.dart';
import 'package:souqi/features/returns/return_paper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'a4_test_kit.dart';
import 'turkish_test_kit.dart';

/// WHAT A TURKISH CUSTOMER IS HANDED (app 1.1.1): the receipt strip at 80
/// and 58 mm, the A4 documents, and the raster that goes to the printer —
/// every word Turkish, the numbers 1.250,50, the dates 24.11.2026, the
/// letters drawn by the bundled fonts.
///
/// (The daily debt report in Turkish — Excel and PDF — is in
/// test/data/debt_report_test.dart, the letters themselves in
/// test/core/turkish_fonts_test.dart.)
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });
  tearDown(RegionFormats.reset);

  /// Marks that keep a number in one piece inside right-to-left text; they
  /// are not something a reader sees.
  final invisible = [
    for (final code in [0x2066, 0x2067, 0x2068, 0x2069, 0x200E, 0x200F])
      String.fromCharCode(code),
  ];

  String visible(String text) =>
      invisible.fold(text, (result, mark) => result.replaceAll(mark, ''));

  bool hasArabic(String text) =>
      text.runes.any((rune) => rune >= 0x0600 && rune <= 0x06FF);

  // The 80 mm paper of the shop's printer and the 58 mm one.
  final wide = turkishTaxSettings;
  final narrow = turkishTaxSettings.copyWith(paperWidthMm: 58, sideMarginMm: 5);

  /// Lays [paper] out at the printable width of [settings] and returns every
  /// line of text on it, top to bottom.
  Future<List<String>> linesOf(
    WidgetTester tester,
    Widget paper,
    InvoiceSettings settings,
  ) async {
    tester.view.physicalSize = const Size(1200, 9000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Directionality(
        // A new paper each time, never an update of the last one.
        key: UniqueKey(),
        textDirection: TextDirection.ltr,
        child: SingleChildScrollView(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: settings.printableDots.toDouble(),
              child: paper,
            ),
          ),
        ),
      ),
    );
    // Nothing overflowed its line or the paper.
    expect(tester.takeException(), isNull);
    return [
      for (final text in tester.widgetList<Text>(find.byType(Text)))
        visible(text.data ?? text.textSpan?.toPlainText() ?? ''),
    ];
  }

  const taxOn = TaxConfig(enabled: true);

  group('the receipt strip', () {
    test('the two papers are 512 and 384 dots wide', () {
      expect(wide.printableDots, 512);
      expect(narrow.printableDots, 384);
    });

    for (final settings in [wide, narrow]) {
      final mm = settings.paperWidthMm.round();

      testWidgets('[$mm mm] a sale with the KDV shown, a discount, the '
          'shop\'s tax identity — every line', (tester) async {
        final lines = await linesOf(
          tester,
          InvoiceView(
            invoice: turkishInvoice(
              tax: taxOn,
              discount: const Discount.amount(8845),
            ),
            settings: settings,
            currencies: turkishCurrencies,
            isCopy: true,
          ),
          settings,
        );
        expect(lines, [
          'KOPYA',
          'Işık Toptan Gıda',
          'Tel: 0216 555 44 33',
          'Çarşı Cad. No: 5, Kadıköy / İstanbul',
          'Vergi Dairesi:',
          'Kadıköy',
          'VKN/TCKN:',
          '1234567890',
          'MERSİS No:',
          '0123456789012345',
          'Ticaret Sicil No:',
          '98765',
          'Bilgi Fişi',
          'Fiş no 152',
          '24.11.2026 14:35',
          'Müşteri:',
          'Şükrü Öztürk',
          'Telefon:',
          '0532 111 22 33',
          'Çay 500 g (İthal)',
          '2 Koli',
          '×',
          '1.250,50',
          '2.501,00',
          'Köy ekmeği',
          '3 Adet',
          '×',
          '12,50',
          '37,50',
          'Süzme yoğurt',
          '0,5 kg',
          '×',
          '99,90',
          '49,95',
          'Ara toplam',
          '2.588,45',
          'İndirim',
          '88,45',
          // Each rate: what the tax is charged on, then the tax.
          'Matrah %1',
          '35,86',
          'KDV %1',
          '0,36',
          'Matrah %10',
          '43,85',
          'KDV %10',
          '4,39',
          'Matrah %20',
          '2.012,95',
          'KDV %20',
          '402,59',
          'Toplam KDV',
          '407,34',
          'Toplam',
          '2.500,00 ₺',
          'Teşekkür ederiz, yine bekleriz',
          'Bilgi Fişi — Mali değeri yoktur',
          'Souqi ile hazırlanmıştır',
        ]);
      });

      testWidgets('[$mm mm] a plain sale: the title, the legal line, no tax '
          'and no identity lines', (tester) async {
        final plain = settings.copyWith(legal: turkishSettings.legal);
        final lines = await linesOf(
          tester,
          InvoiceView(
            invoice: turkishInvoice(),
            settings: plain,
            currencies: turkishCurrencies,
          ),
          plain,
        );
        expect(
          lines,
          containsAllInOrder([
            'Işık Toptan Gıda',
            'Bilgi Fişi',
            'Fiş no 152',
            '24.11.2026 14:35',
            'Müşteri:',
            'Toplam',
            '2.588,45 ₺',
            'Bilgi Fişi — Mali değeri yoktur',
          ]),
        );
        expect(lines, isNot(contains('KOPYA')));
        expect(lines.where((line) => line.contains('KDV')), isEmpty);
        expect(lines.where((line) => line.contains('Matrah')), isEmpty);
        expect(lines, isNot(contains('VKN/TCKN:')));
        // The word a shop must not print by accident.
        expect(lines.where((line) => line.contains('Fatura')), isEmpty);
      });

      testWidgets('[$mm mm] prices without the KDV: it is added on top; a '
          'voided sale is stamped İPTAL', (tester) async {
        final lines = await linesOf(
          tester,
          InvoiceView(
            invoice: turkishInvoice(
              tax: const TaxConfig(enabled: true, pricesIncludeTax: false),
            ).copyWith(
              voidedAt: DateTime(2026, 11, 26, 10, 5),
              voidReason: 'Yanlış müşteri',
            ),
            settings: settings,
            currencies: turkishCurrencies,
          ),
          settings,
        );
        expect(lines.first, 'İPTAL');
        expect(
          lines,
          containsAllInOrder([
            'İptal tarihi:',
            '26.11.2026 10:05',
            'Matrah %1',
            '37,50',
            'KDV %1',
            '0,38',
            'Matrah %10',
            '49,95',
            'KDV %10',
            '5,00',
            'Matrah %20',
            '2.501,00',
            'KDV %20',
            '500,20',
            'Toplam KDV',
            '505,58',
            'Toplam',
            // 2.588,45 + 505,58
            '3.094,03 ₺',
          ]),
        );
      });

      testWidgets('[$mm mm] a return, a payment receipt and an account '
          'statement', (tester) async {
        final returned = await linesOf(
          tester,
          ReturnView(
            document: turkishReturn(),
            settings: settings,
            currencies: turkishCurrencies,
          ),
          settings,
        );
        expect(
          returned,
          containsAllInOrder([
            'Işık Toptan Gıda',
            'İade',
            'İade no 12',
            '27.11.2026 16:30',
            'Fiş 152 üzerinden',
            'Müşteri:',
            'Şükrü Öztürk',
            'Çay 500 g (İthal)',
            '1 Koli',
            '1.250,50',
            'İade tutarı',
            '1.250,50 ₺',
            'İade şekli:',
            'Nakit',
            'Neden:',
            'Koli ezilmiş',
            'Bilgi Fişi — Mali değeri yoktur',
          ]),
        );

        final receipt = await linesOf(
          tester,
          ReceiptView(
            receipt: turkishReceipt(),
            settings: settings,
            currencies: turkishCurrencies,
          ),
          settings,
        );
        expect(
          receipt,
          containsAllInOrder([
            'Tahsilat makbuzu',
            'Makbuz no 37',
            '25.11.2026 14:35',
            'Ödeyen:',
            'Şükrü Öztürk',
            'Önceki bakiye',
            'borçlu',
            '5.000,00 ₺',
            'Ödenen tutar',
            '1.250,50 ₺',
            'Yöntem:',
            'Nakit',
            'Yeni bakiye',
            'borçlu',
            '3.749,50 ₺',
            'Not:',
            'Kasım ayı için',
          ]),
        );
        // A receipt is not a sale: the "no fiscal value" line of the sales
        // slip is not on it.
        expect(receipt, isNot(contains('Bilgi Fişi — Mali değeri yoktur')));

        final reversed = await linesOf(
          tester,
          ReceiptView(
            receipt: turkishReceipt(reversedById: 99),
            settings: settings,
            currencies: turkishCurrencies,
            isCopy: true,
          ),
          settings,
        );
        expect(reversed.take(2), ['KOPYA', 'İPTAL']);

        final statement = await linesOf(
          tester,
          StatementView(
            data: turkishStatement(),
            settings: settings,
            currencies: turkishCurrencies,
          ),
          settings,
        );
        expect(
          statement,
          containsAllInOrder([
            'Hesap ekstresi',
            'Müşteri:',
            'Şükrü Öztürk',
            '01.11.2026',
            '30.11.2026',
            'Devreden bakiye',
            'borçlu',
            '1.500,00 ₺',
            '05.11.2026',
            'Fiş 152',
            'Borç',
            '800,00',
            '06.11.2026',
            'Makbuz 37',
            'Alacak',
            '300,50',
            'Toplam borç',
            '800,00 ₺',
            'Toplam alacak',
            '300,50 ₺',
            'Kapanış bakiyesi',
            'borçlu',
            '1.999,50 ₺',
            '25.11.2026 16:00',
          ]),
        );

        // Not one Arabic letter on a Turkish paper.
        for (final line in [...returned, ...receipt, ...statement]) {
          expect(hasArabic(line), isFalse, reason: line);
        }
      });
    }

    testWidgets('an Arabic or English paper of the same shop keeps its own '
        'numbers and words', (tester) async {
      // The invoice language decides, not the app's.
      for (final (language, total, title) in [
        ('en', '2,588.45 ₺', 'Total'),
        ('ar', '2,588.45 ₺', 'الإجمالي'),
      ]) {
        final settings = turkishSettings.copyWith(language: language);
        final lines = await linesOf(
          tester,
          InvoiceView(
            invoice: turkishInvoice(),
            settings: settings,
            currencies: turkishCurrencies,
          ),
          settings,
        );
        expect(lines, contains(total), reason: language);
        expect(lines, contains(title), reason: language);
        // The Turkish defaults are Turkish's alone.
        expect(lines, isNot(contains('Bilgi Fişi')), reason: language);
        expect(
          lines,
          isNot(contains('Bilgi Fişi — Mali değeri yoktur')),
          reason: language,
        );
      }
    });
  });

  group('what goes to the printer', () {
    late AppDatabase database;
    late ProviderContainer container;

    Future<T> real<T extends Object>(
      WidgetTester tester,
      Future<T> Function() action,
    ) async {
      final result = await tester.runAsync(action);
      if (result == null) throw StateError('runAsync returned no result');
      return result;
    }

    /// A shop set up with the Turkey preset, its identity filled in and
    /// the KDV shown, printing on [paperMm] paper.
    Future<void> open(
      WidgetTester tester, {
      required int paperMm,
      double? sideMarginMm,
    }) async {
      database = await real(tester, openTestDb);
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(database)],
      );
      addTearDown(() async {
        container.dispose();
        await database.close();
      });
      await tester.runAsync(() async {
        await applyRegionPreset(container, Country.turkey);
        await container.read(invoiceSettingsProvider.future);
        await container.read(invoiceSettingsProvider.notifier).change(
              (s) => s.copyWith(
                shopName: turkishShopName,
                headerText: 'Tel: 0216 555 44 33',
                paperWidthMm: paperMm.toDouble(),
                sideMarginMm: sideMarginMm,
                legal: turkishIdentity.copyWith(tax: taxOn),
              ),
            );
      });
    }

    bool hasInk(RgbaImage image) {
      for (var i = 0; i < image.rgba.length; i += 4) {
        if (image.rgba[i] < 128) return true;
      }
      return false;
    }

    bool sameImage(RgbaImage a, RgbaImage b) {
      if (a.width != b.width || a.height != b.height) return false;
      for (var i = 0; i < a.rgba.length; i++) {
        if (a.rgba[i] != b.rgba[i]) return false;
      }
      return true;
    }

    /// A one-line sale of a product called [name].
    Invoice saleOf(String name) => Invoice.fromCart(
          cart: const Cart().add(CartLine(
            name: name,
            unitName: 'Adet',
            unitPriceMinor: 1250,
            priceCurrencyCode: 'TRY',
            qtyThousandths: 1000,
          )),
          ctx: CurrencyContext.of([lira, dollar], baseCode: 'TRY'),
          createdAt: DateTime(2026, 11, 24, 14, 35),
        ).copyWith(invoiceNo: 7);

    for (final (paperMm, margin, dots) in [(80, null, 512), (58, 5.0, 384)]) {
      testWidgets('[$paperMm mm] the Turkey preset prints a Turkish strip, '
          'exactly the printable width', (tester) async {
        await open(tester, paperMm: paperMm, sideMarginMm: margin);
        final settings = await real(
          tester,
          () => container.read(invoiceSettingsProvider.future),
        );
        expect(settings.language, 'tr');
        expect(settings.printableDots, dots);

        final output = container.read(invoiceOutputProvider);
        final invoice = turkishInvoice(tax: taxOn);
        final printed =
            await real(tester, () => output.renderForPrinter(invoice));
        expect(printed.width, dots);
        expect(printed.height, greaterThan(400));
        expect(hasInk(printed), isTrue);

        // The copy carries the KOPYA box: a taller strip.
        final copy = await real(
          tester,
          () => output.renderForPrinter(invoice, copy: true),
        );
        expect(copy.height, greaterThan(printed.height));

        final png = await real(tester, () => output.sharePng(invoice));
        expect(readPngSize(png)!.width, greaterThanOrEqualTo(2 * dots));
        final pdf = await real(tester, () => output.sharePdf(invoice));
        expect(String.fromCharCodes(pdf.take(5)), '%PDF-');

        // The papers of the debt ledger, through the same pipeline.
        final papers = container.read(ledgerPaperOutputProvider);
        for (final paper in [
          receiptPaper(turkishReceipt()),
          statementPaper(turkishStatement(), customerId: 1),
          returnPaper(turkishReturn()),
        ]) {
          final strip =
              await real(tester, () => papers.renderForPrinter(paper));
          expect(strip.width, dots, reason: paper.fileName);
          expect(hasInk(strip), isTrue, reason: paper.fileName);
        }
      });
    }

    testWidgets('ş, ğ, İ and ı reach the paper as themselves: not as s, g, '
        'I, i, and not as an empty box', (tester) async {
      await open(tester, paperMm: 80);
      final output = container.read(invoiceOutputProvider);
      Future<RgbaImage> strip(String name) =>
          real(tester, () => output.renderForPrinter(saleOf(name)));

      // A code point no font has: what a missing glyph prints.
      final box = String.fromCharCode(0xE000);
      for (final (turkish, plain) in [
        ('Şeker', 'Seker'),
        ('Yağ', 'Yag'),
        ('İğne', 'Igne'),
        ('Ilık', 'Ilik'),
        ('Çöp', 'Cop'),
        ('Ürün', 'Urun'),
      ]) {
        final printed = await strip(turkish);
        expect(sameImage(printed, await strip(plain)), isFalse,
            reason: '$turkish is printed as $plain');
        final index = [
          for (var i = 0; i < turkish.length; i++)
            if (turkish[i] != plain[i]) i,
        ].first;
        final boxed = turkish.replaceRange(index, index + 1, box);
        expect(sameImage(printed, await strip(boxed)), isFalse,
            reason: '$turkish is printed with a box');
        // The same word twice is the same strip: the comparison means
        // something.
        expect(sameImage(printed, await strip(turkish)), isTrue);
      }
    });
  });

  group('A4', () {
    A4Context context(InvoiceSettings settings, ReportFonts fonts) =>
        A4Context(
          settings: settings,
          currencies: turkishCurrencies,
          fonts: fonts,
        );

    test('the sales document: "Satış Belgesi", the tax table, the legal '
        'line, the stamps', () async {
      final capture = await A4Capture.of((fonts) => buildA4Invoice(
            turkishInvoice(
              tax: taxOn,
              discount: const Discount.amount(8845),
            ),
            context: context(turkishTaxSettings, fonts),
            copy: true,
          ));
      // Every letter had a glyph in the bundled fonts.
      expect(capture.warnings, isEmpty);
      expect(capture.pageCount, 1);
      for (final text in [
        'KOPYA',
        'Işık Toptan Gıda',
        'Çarşı Cad. No: 5, Kadıköy / İstanbul',
        'Vergi Dairesi: Kadıköy',
        'VKN/TCKN: 1234567890',
        'MERSİS No: 0123456789012345',
        'Ticaret Sicil No: 98765',
        'Müşteri: Şükrü Öztürk',
        'Adres: Bağdat Cad. 12, Kadıköy / İstanbul',
        'Satış Belgesi',
        'Fiş no 152',
        'Tarih: 24.11.2026 14:35',
        '# Ürün Birim Miktar Birim fiyat Toplam',
        '1 Çay 500 g (İthal) Koli 2 1.250,50 2.501,00',
        '3 Süzme yoğurt kg 0,5 99,90 49,95',
        'Ara toplam 2.588,45',
        'İndirim 88,45',
        'Matrah %1 35,86 KDV %1 0,36',
        'Matrah %10 43,85 KDV %10 4,39',
        'Matrah %20 2.012,95 KDV %20 402,59',
        'Toplam KDV 407,34',
        'Toplam 2.500,00 ₺',
        'Bilgi Fişi — Mali değeri yoktur',
        'Sayfa 1 / 1',
        'Teslim alan',
        'Satıcı',
      ]) {
        expect(capture.text, contains(text));
      }
      expect(capture.text, isNot(contains('Fatura')));
      expect(hasArabic(capture.text), isFalse);

      final voided = await A4Capture.of((fonts) => buildA4Invoice(
            turkishInvoice().copyWith(
              voidedAt: DateTime(2026, 11, 26, 10, 5),
              voidReason: 'Yanlış müşteri',
            ),
            context: context(turkishSettings, fonts),
          ));
      expect(voided.warnings, isEmpty);
      expect(voided.text, contains('İPTAL'));
      expect(voided.text, contains('Toplam 2.588,45 ₺'));
    });

    test('the return, the payment receipt and the account statement',
        () async {
      final returned = await A4Capture.of((fonts) => buildA4Return(
            turkishReturn(),
            context: context(turkishTaxSettings, fonts),
          ));
      expect(returned.warnings, isEmpty);
      for (final text in [
        'İade no 12',
        'Fiş 152 üzerinden',
        'Tarih: 27.11.2026 16:30',
        '# Ürün Birim Miktar İade tutarı',
        '1 Çay 500 g (İthal) Koli 1 1.250,50',
        'Neden Koli ezilmiş',
        'İade tutarı 1.250,50 ₺',
        'İade şekli Nakit',
      ]) {
        expect(returned.text, contains(text));
      }

      final receipt = await A4Capture.of((fonts) => buildA4Receipt(
            turkishReceipt(),
            context: context(turkishTaxSettings, fonts),
          ));
      expect(receipt.warnings, isEmpty);
      for (final text in [
        'Ödeyen: Şükrü Öztürk',
        'Makbuz no 37',
        'Tarih: 25.11.2026 14:35',
        'Not Kasım ayı için',
        'Önceki bakiye borçlu 5.000,00 ₺',
        'Ödenen tutar 1.250,50 ₺',
        'Yöntem Nakit',
        'Yeni bakiye borçlu 3.749,50 ₺',
      ]) {
        expect(receipt.text, contains(text));
      }

      final statement = await A4Capture.of((fonts) => buildA4Statement(
            turkishStatement(),
            context: context(turkishTaxSettings, fonts),
          ));
      expect(statement.warnings, isEmpty);
      for (final text in [
        'Hesap ekstresi',
        'Dönem: 01.11.2026 — 30.11.2026',
        'Yazdırma tarihi: 25.11.2026 16:00',
        'Tarih Açıklama Borç Alacak Bakiye',
        'Devreden bakiye borçlu 1.500,00',
        '05.11.2026 Fiş 152 800,00 borçlu 2.300,00',
        '06.11.2026 Makbuz 37 300,50 borçlu 1.999,50',
        'Toplam borç 800,00 ₺',
        'Toplam alacak 300,50 ₺',
        'Kapanış bakiyesi borçlu 1.999,50 ₺',
      ]) {
        expect(statement.text, contains(text));
      }
      for (final capture in [returned, receipt, statement]) {
        expect(hasArabic(capture.text), isFalse);
      }
    });
  });
}
