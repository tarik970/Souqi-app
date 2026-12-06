import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/format/document_number.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/features/a4/a4_documents.dart';
import 'package:souqi/features/a4/a4_layout.dart';
import 'package:souqi/features/debts/debt_papers.dart';
import 'package:souqi/features/debts/debt_text.dart';
import 'package:souqi/features/debts/receipt_screen.dart';
import 'package:souqi/features/debts/report/debt_report_pdf.dart';
import 'package:souqi/features/invoice/cashier_line.dart';
import 'package:souqi/features/invoice/invoice_view.dart';
import 'package:souqi/features/returns/return_paper.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/correction_test_kit.dart';
import 'a4_test_kit.dart';
import 'invoice_test_utils.dart';

/// THE "DEVICE PREFIX" AND THE CASHIER'S NAME ON PAPER (app 1.3.0) — the
/// receipt strip and A4, in Arabic, English and Turkish.
///
/// - A number given under a prefix prints as "B2-152", read left to right
///   also inside an Arabic line; a number without one prints exactly as it
///   always did (the papers are compared word for word).
/// - The cashier's name is printed from what the paper's own row stored,
///   only when the shop switched it on and the license has users.
void main() {
  setUpAll(sqfliteFfiInit);
  tearDown(FeatureGate.reset);

  // LEFT-TO-RIGHT ISOLATE … POP DIRECTIONAL ISOLATE, from their code
  // points: typed into a string they would be invisible here.
  final lri = String.fromCharCode(0x2066);
  final pdi = String.fromCharCode(0x2069);
  String pinned(String number) => '$lri$number$pdi';

  const papers = {
    'en': InvoiceSettings(language: 'en', shopName: 'Al-Baraka'),
    'ar': InvoiceSettings(language: 'ar', shopName: 'بقالة البركة'),
    'tr': InvoiceSettings(language: 'tr', shopName: 'Bereket Market'),
  };
  AppLocalizations texts(String language) =>
      lookupAppLocalizations(Locale(language));

  Invoice invoice({String? prefix, String? cashier}) =>
      sypInvoice().copyWith(seriesPrefix: prefix, cashierName: cashier);

  /// Return no. 12 from invoice 152.
  InvoiceReturn returned({
    String? prefix,
    String? invoicePrefix,
    String? cashier,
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
        refundMinor: 12000,
        refundBaseMinor: 12000,
        method: RefundMethod.cash,
        cashMinor: 12000,
        customerId: 1,
        customerName: 'Ahmad Hasan',
        customerPhone: '0944 123 456',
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
        seriesPrefix: prefix,
        invoiceSeriesPrefix: invoicePrefix,
        cashierName: cashier,
      );

  /// Receipt no. 37.
  DebtEntry payment({String? prefix, String? cashier}) => DebtEntry(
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
        seriesPrefix: prefix,
        cashierName: cashier,
      );

  ReceiptData receipt(DebtEntry entry) => ReceiptData(
        payment: entry,
        customerName: 'Ahmad Hasan',
        customerPhone: '0944 123 456',
        baseCurrencyCode: 'SYP',
      );

  Future<void> pump(WidgetTester tester, Widget paper, InvoiceSettings s) async {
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
  }

  /// Every piece of text on the paper, in the order it is built.
  List<String> wordsOf(WidgetTester tester) => [
        for (final text in tester.widgetList<Text>(find.byType(Text)))
          text.data ?? text.textSpan!.toPlainText(),
      ];

  Widget invoicePaper(Invoice value, InvoiceSettings s) =>
      InvoiceView(invoice: value, settings: s, currencies: testCurrencies);
  Widget returnPaperOf(InvoiceReturn value, InvoiceSettings s) =>
      ReturnView(document: value, settings: s, currencies: testCurrencies);
  Widget receiptPaperOf(DebtEntry value, InvoiceSettings s) => ReceiptView(
        receipt: receipt(value),
        settings: s,
        currencies: testCurrencies,
      );

  group('the helper', () {
    test('no prefix: the number itself, character for character', () {
      expect(documentNumber('152', null), '152');
      expect(documentNumber('152', ''), '152');
      expect(documentNumber('١٥٢', null), '١٥٢');
      expect(documentFileNumber(152, null), '152');
      expect(documentFileNumber(152, ''), '152');
    });

    test('a prefix: "B2-152", pinned left to right; plain in a file name',
        () {
      expect(documentNumber('152', 'B2'), pinned('B2-152'));
      // The prefix is a name: it is not turned into other digits.
      expect(documentNumber('١٥٢', 'K2'), pinned('K2-١٥٢'));
      expect(documentFileNumber(152, 'B2'), 'B2-152');
      expect(
        SyncRepository.displayNumber('152', 'B2'),
        'B2-152',
        reason: 'the one place that says how a prefix and a number join',
      );
    });

    test('the cashier is printed only when switched on, with users in the '
        'license, and with a name on the row', () {
      const on = InvoiceSettings(showCashierName: true);
      expect(printedCashierName(const InvoiceSettings(), 'Sami'), '');
      expect(printedCashierName(on, 'Sami'), 'Sami');
      expect(printedCashierName(on, '  Sami  '), 'Sami');
      expect(printedCashierName(on, null), '');
      expect(printedCashierName(on, '   '), '');
      FeatureGate.applyWithout([Feature.users]);
      expect(printedCashierName(on, 'Sami'), '');
    });

    test('the switch is off by default and is stored like the others', () {
      expect(const InvoiceSettings().showCashierName, isFalse);
      final stored =
          const InvoiceSettings().copyWith(showCashierName: true).toMap();
      expect(stored['show_cashier_name'], '1');
      expect(InvoiceSettings.fromMap(stored).showCashierName, isTrue);
      expect(
        InvoiceSettings.fromMap(const InvoiceSettings().toMap())
            .showCashierName,
        isFalse,
      );
      // A database from before 1.3.0 has no such row.
      expect(InvoiceSettings.fromMap(const {}).showCashierName, isFalse);
    });
  });

  group('the receipt strip', () {
    for (final MapEntry(key: language, value: s) in papers.entries) {
      final l10n = texts(language);

      testWidgets('invoice ($language): the prefix is in its number',
          (tester) async {
        await pump(tester, invoicePaper(invoice(prefix: 'B2'), s), s);
        expect(find.text(l10n.invoiceNoLabel(pinned('B2-7'))), findsOneWidget);
        expect(find.text(l10n.invoiceNoLabel('7')), findsNothing);
      });

      testWidgets('invoice ($language): the cashier, only when switched on',
          (tester) async {
        final sold = invoice(cashier: 'Sami');
        await pump(tester, invoicePaper(sold, s), s);
        expect(find.text('Sami'), findsNothing);
        expect(find.text('${l10n.deviceCashierLabel}:'), findsNothing);

        final on = s.copyWith(showCashierName: true);
        await pump(tester, invoicePaper(sold, on), on);
        expect(find.text('Sami'), findsOneWidget);
        expect(find.text('${l10n.deviceCashierLabel}:'), findsOneWidget);

        // Sold before the shop had users: no name on the row, no line.
        await pump(tester, invoicePaper(invoice(), on), on);
        expect(find.text('${l10n.deviceCashierLabel}:'), findsNothing);

        // The license lost the feature: the line goes with it.
        FeatureGate.applyWithout([Feature.users]);
        await pump(tester, invoicePaper(sold, on), on);
        expect(find.text('Sami'), findsNothing);
      });

      testWidgets('return ($language): its own prefix and the invoice\'s',
          (tester) async {
        await pump(
          tester,
          returnPaperOf(returned(prefix: 'K', invoicePrefix: 'B2'), s),
          s,
        );
        expect(find.text(l10n.returnNoLabel(pinned('K-12'))), findsOneWidget);
        expect(
          find.text(l10n.returnFromInvoice(pinned('B2-152'))),
          findsOneWidget,
        );

        final on = s.copyWith(showCashierName: true);
        await pump(tester, returnPaperOf(returned(cashier: 'Sami'), on), on);
        expect(find.text('Sami'), findsOneWidget);
        expect(find.text('${l10n.deviceCashierLabel}:'), findsOneWidget);
        expect(find.text(l10n.returnNoLabel('12')), findsOneWidget);
        expect(find.text(l10n.returnFromInvoice('152')), findsOneWidget);
      });

      testWidgets('receipt ($language): the prefix, and who took the money',
          (tester) async {
        await pump(tester, receiptPaperOf(payment(prefix: 'B2'), s), s);
        expect(
          find.text(l10n.receiptNoLabel(pinned('B2-37'))),
          findsOneWidget,
        );
        expect(find.text('Sami'), findsNothing);

        final on = s.copyWith(showCashierName: true);
        await pump(tester, receiptPaperOf(payment(cashier: 'Sami'), on), on);
        expect(find.text(l10n.receiptNoLabel('37')), findsOneWidget);
        expect(find.text('Sami'), findsOneWidget);
        expect(find.text('${l10n.deviceCashierLabel}:'), findsOneWidget);
      });

      testWidgets('($language) without a prefix, and with the name not '
          'asked for, every paper is word for word what it was',
          (tester) async {
        // The papers of a shop that never heard of 1.3.0…
        await pump(tester, invoicePaper(sypInvoice(), s), s);
        final plainInvoice = wordsOf(tester);
        await pump(tester, returnPaperOf(returned(), s), s);
        final plainReturn = wordsOf(tester);
        await pump(tester, receiptPaperOf(payment(), s), s);
        final plainReceipt = wordsOf(tester);
        expect(plainInvoice, contains(l10n.invoiceNoLabel('7')));
        expect(plainReturn, contains(l10n.returnNoLabel('12')));
        expect(plainReceipt, contains(l10n.receiptNoLabel('37')));

        // …and of one that has users (a name on every row) and an empty
        // prefix, with "Cashier name" left off.
        await pump(
          tester,
          invoicePaper(invoice(prefix: '', cashier: 'Sami'), s),
          s,
        );
        expect(wordsOf(tester), plainInvoice);
        await pump(
          tester,
          returnPaperOf(
            returned(prefix: '', invoicePrefix: '', cashier: 'Sami'),
            s,
          ),
          s,
        );
        expect(wordsOf(tester), plainReturn);
        await pump(
          tester,
          receiptPaperOf(payment(prefix: '', cashier: 'Sami'), s),
          s,
        );
        expect(wordsOf(tester), plainReceipt);
      });

      testWidgets('($language) fits a 58 mm paper at the largest font, a '
          'long prefix and a long name', (tester) async {
        final narrow = s.copyWith(
          paperWidthMm: 58,
          baseFontSize: InvoiceSettings.maxFontSize,
          showCashierName: true,
        );
        const name = 'Abdurrahman Süleymanoğlu عبد الرحمن';
        await pump(
          tester,
          invoicePaper(invoice(prefix: 'WX99', cashier: name), narrow),
          narrow,
        );
        await pump(
          tester,
          returnPaperOf(
            returned(prefix: 'WX99', invoicePrefix: 'WX99', cashier: name),
            narrow,
          ),
          narrow,
        );
        await pump(
          tester,
          receiptPaperOf(payment(prefix: 'WX99', cashier: name), narrow),
          narrow,
        );
      });
    }

    testWidgets('the words themselves: English, Arabic, Turkish',
        (tester) async {
      final sold = invoice(prefix: 'B2', cashier: 'Sami');
      for (final (language, number, cashier) in [
        ('en', 'Invoice no. ${pinned('B2-7')}', 'Cashier:'),
        ('ar', 'فاتورة رقم ${pinned('B2-7')}', 'الكاشير:'),
        ('tr', 'Fiş no ${pinned('B2-7')}', 'Kasiyer:'),
      ]) {
        final on = papers[language]!.copyWith(showCashierName: true);
        await pump(tester, invoicePaper(sold, on), on);
        expect(find.text(number), findsOneWidget, reason: language);
        expect(find.text(cashier), findsOneWidget, reason: language);
        expect(find.text('Sami'), findsOneWidget, reason: language);
      }
    });
  });

  group('the account\'s own words (statement lines, the ledger, shares)', () {
    DebtEntry entry(
      DebtEntryType type, {
      int? invoiceNo,
      int? receiptNo,
      int? returnNo,
      String? prefix,
      DebtEntryType? reversedType,
      int? reversedReceiptNo,
      int? reversedInvoiceNo,
    }) =>
        DebtEntry(
          id: 1,
          customerId: 1,
          type: type,
          direction: 1,
          amountBaseMinor: 1000,
          invoiceNo: invoiceNo,
          receiptNo: receiptNo,
          returnNo: returnNo,
          reversesId: type == DebtEntryType.reversal ? 7 : null,
          reversedType: reversedType,
          reversedReceiptNo: reversedReceiptNo,
          reversedInvoiceNo: reversedInvoiceNo,
          seriesPrefix: prefix,
          createdAt: DateTime(2026, 11, 5),
          recordedAt: DateTime(2026, 11, 5),
        );

    test('an invoice, a receipt and a return are named with their prefix',
        () {
      final en = texts('en');
      String say(DebtEntry e) => describeEntry(en, e, locale: 'en');
      expect(
        say(entry(DebtEntryType.debt, invoiceNo: 152, prefix: 'B2')),
        'Invoice ${pinned('B2-152')}',
      );
      expect(
        say(entry(DebtEntryType.payment, receiptNo: 37, prefix: 'B2')),
        'Receipt ${pinned('B2-37')}',
      );
      expect(
        say(entry(
          DebtEntryType.saleReturn,
          invoiceNo: 152,
          returnNo: 12,
          prefix: 'K',
        )),
        'Return no. ${pinned('K-12')}',
      );
      // Without one: as they always read.
      expect(say(entry(DebtEntryType.debt, invoiceNo: 152)), 'Invoice 152');
      expect(say(entry(DebtEntryType.payment, receiptNo: 37)), 'Receipt 37');
      expect(
        say(entry(DebtEntryType.saleReturn, invoiceNo: 152, returnNo: 12)),
        'Return no. 12',
      );
      // An entry with no document behind it has nothing to prefix.
      expect(say(entry(DebtEntryType.manualDebt, prefix: 'B2')),
          en.entryManualDebt);
    });

    test('a reversal names what it cancels with THAT entry\'s prefix', () {
      final en = texts('en');
      final reversal = entry(
        DebtEntryType.reversal,
        reversedType: DebtEntryType.payment,
        reversedReceiptNo: 37,
        prefix: 'B2',
      );
      expect(
        describeEntry(en, reversal, locale: 'en'),
        en.entryReversalOf('Receipt ${pinned('B2-37')}'),
      );
      expect(
        describeReversedOriginal(en, reversal, locale: 'en'),
        'Receipt ${pinned('B2-37')}',
      );
      final plain = entry(
        DebtEntryType.reversal,
        reversedType: DebtEntryType.debt,
        reversedInvoiceNo: 152,
      );
      expect(describeReversedOriginal(en, plain, locale: 'en'), 'Invoice 152');
    });

    test('Arabic and Turkish', () {
      final debt = entry(DebtEntryType.debt, invoiceNo: 152, prefix: 'B2');
      expect(
        describeEntry(texts('ar'), debt, locale: 'ar'),
        'فاتورة ${pinned('B2-152')}',
      );
      expect(
        describeEntry(texts('tr'), debt, locale: 'tr'),
        'Fiş ${pinned('B2-152')}',
      );
    });
  });

  group('file names and captions', () {
    test('a return', () {
      final paper = returnPaper(returned(prefix: 'K', invoicePrefix: 'B2'));
      expect(paper.fileName, 'return-K-12');
      expect(
        paper.caption(texts('en')),
        'Return no. ${pinned('K-12')} — From invoice ${pinned('B2-152')}',
      );
      final plain = returnPaper(returned());
      expect(plain.fileName, 'return-12');
      expect(plain.caption(texts('en')), 'Return no. 12 — From invoice 152');
      expect(plain.caption(texts('ar')), 'مرتجع رقم 12 — من فاتورة 152');
    });

    test('a receipt', () {
      final paper = receiptPaper(receipt(payment(prefix: 'B2')));
      expect(paper.fileName, 'receipt-B2-37');
      expect(paper.caption(texts('en')), 'Receipt no. ${pinned('B2-37')}');
      final plain = receiptPaper(receipt(payment()));
      expect(plain.fileName, 'receipt-37');
      expect(plain.caption(texts('en')), 'Receipt no. 37');
    });

    test('an A4 invoice', () {
      final paper = invoiceA4Paper(invoice(prefix: 'B2'));
      expect(paper.fileName, 'invoice-B2-7');
      expect(paper.caption(texts('tr')), 'Fiş no ${pinned('B2-7')}');
      final plain = invoiceA4Paper(invoice());
      expect(plain.fileName, 'invoice-7');
      expect(plain.caption(texts('en')), 'Invoice no. 7');
    });
  });

  group('A4', () {
    late A4Probe probe;
    setUpAll(() => probe = A4Probe(a4RealFonts()));

    A4Context contextOf(InvoiceSettings settings, ReportFonts fonts) =>
        A4Context(
          settings: settings,
          currencies: testCurrencies,
          fonts: fonts,
        );
    Future<A4Capture> invoiceOn(InvoiceSettings s, Invoice value) =>
        A4Capture.of(
          (fonts) => buildA4Invoice(
            value,
            context: contextOf(s, fonts),
            copy: false,
          ),
        );
    Future<A4Capture> returnOn(InvoiceSettings s, InvoiceReturn value) =>
        A4Capture.of(
          (fonts) => buildA4Return(
            value,
            context: contextOf(s, fonts),
            copy: false,
          ),
        );
    Future<A4Capture> receiptOn(InvoiceSettings s, DebtEntry value) =>
        A4Capture.of(
          (fonts) => buildA4Receipt(
            receipt(value),
            context: contextOf(s, fonts),
            copy: false,
          ),
        );

    test('English: the three documents with a prefix and the cashier',
        () async {
      final s = papers['en']!.copyWith(showCashierName: true);
      final sold =
          await invoiceOn(s, invoice(prefix: 'B2', cashier: 'Sami Haddad'));
      expect(sold.warnings, isEmpty);
      expect(sold.text, contains('Invoice no. B2-7'));
      expect(sold.text, contains('Cashier: Sami Haddad'));

      final back = await returnOn(
        s,
        returned(prefix: 'K', invoicePrefix: 'B2', cashier: 'Sami Haddad'),
      );
      expect(back.warnings, isEmpty);
      expect(back.text, contains('Return no. K-12 From invoice B2-152'));
      expect(back.text, contains('Cashier: Sami Haddad'));

      final paid =
          await receiptOn(s, payment(prefix: 'B2', cashier: 'Sami Haddad'));
      expect(paid.warnings, isEmpty);
      expect(paid.text, contains('Receipt no. B2-37'));
      expect(paid.text, contains('Cashier: Sami Haddad'));
    });

    test('Turkish', () async {
      final s = papers['tr']!.copyWith(showCashierName: true);
      final sold = await invoiceOn(s, invoice(prefix: 'B2', cashier: 'Çağla'));
      expect(sold.warnings, isEmpty);
      expect(sold.text, contains('Fiş no B2-7'));
      expect(sold.text, contains('Kasiyer: Çağla'));
      final paid = await receiptOn(s, payment(prefix: 'B2', cashier: 'Çağla'));
      expect(paid.text, contains('Makbuz no B2-37'));
      expect(paid.text, contains('Kasiyer: Çağla'));
    });

    test('Arabic: the number stays "B2-7" — letter, dash, digits — and the '
        'cashier\'s name is shaped', () async {
      final s = papers['ar']!.copyWith(showCashierName: true);
      final sold = await invoiceOn(s, invoice(prefix: 'B2', cashier: 'سامي'));
      expect(sold.warnings, isEmpty);
      expect(sold.words, containsAll(probe.shaped('فاتورة رقم')));
      expect(sold.words, containsAll(probe.shaped('الكاشير:')));
      expect(sold.words, containsAll(probe.shaped('سامي')));
      expect(sold.text, contains('B2-7'));
      expect(sold.text, isNot(contains('7-B2')));

      final back = await returnOn(
        s,
        returned(prefix: 'K', invoicePrefix: 'B2', cashier: 'سامي'),
      );
      expect(back.warnings, isEmpty);
      expect(back.text, contains('K-12'));
      expect(back.text, contains('B2-152'));
      expect(back.text, isNot(contains('152-B2')));

      final paid = await receiptOn(s, payment(prefix: 'B2', cashier: 'سامي'));
      expect(paid.warnings, isEmpty);
      expect(paid.text, contains('B2-37'));
    });

    for (final MapEntry(key: language, value: s) in papers.entries) {
      test('($language) without a prefix, and with the name not asked for, '
          'every document is word for word what it was', () async {
        expect(
          (await invoiceOn(s, invoice(prefix: '', cashier: 'Sami'))).words,
          (await invoiceOn(s, sypInvoice())).words,
        );
        expect(
          (await returnOn(
            s,
            returned(prefix: '', invoicePrefix: '', cashier: 'Sami'),
          ))
              .words,
          (await returnOn(s, returned())).words,
        );
        expect(
          (await receiptOn(s, payment(prefix: '', cashier: 'Sami'))).words,
          (await receiptOn(s, payment())).words,
        );
        // Switched on, but no name on the row: nothing more either.
        final on = s.copyWith(showCashierName: true);
        expect(
          (await invoiceOn(on, sypInvoice())).words,
          (await invoiceOn(s, sypInvoice())).words,
        );
      });
    }
  });

  group('from a real sale to its paper', () {
    late TestShop shop;

    setUp(() async => shop = await TestShop.open());
    tearDown(() => shop.close());

    test('the invoice the sale screen prints right after Save already '
        'carries the prefix and the cashier', () async {
      final users = UserRepository(shop.db);
      await PinRepository(SettingsRepository(shop.db)).set('1234');
      final owner = await users.createPrimaryOwner(name: 'Tarek');
      final sync = SyncRepository(shop.db);
      await sync.setCurrentUser(owner.id);
      await sync.setNumberPrefix('B2');

      final sale = await shop.sell([shop.sugar()], customer: true, paid: 0);
      expect(sale.seriesPrefix, 'B2');
      expect(sale.cashierName, 'Tarek');
      final read = (await shop.invoices.getById(sale.id!))!;
      expect(read.seriesPrefix, 'B2');
      expect(read.cashierName, 'Tarek');

      final payment = await shop.debts.recordPayment(
        customerId: shop.ahmad,
        amountMinor: 1000,
        currencyCode: 'SYP',
        currencyDecimals: 0,
        baseCode: 'SYP',
        baseDecimals: 0,
      );
      expect(payment.seriesPrefix, 'B2');
      expect(payment.cashierName, 'Tarek');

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
      expect(back.seriesPrefix, 'B2');
      expect(back.invoiceSeriesPrefix, 'B2');
      expect(back.cashierName, 'Tarek');

      // Renamed later: the papers keep the name they were written under.
      await users.updateUser(owner.id!, name: 'Tarek H.', roleId: owner.roleId);
      expect((await shop.invoices.getById(sale.id!))!.cashierName, 'Tarek');
    });

    test('a shop without users and without a prefix: the saved invoice has '
        'neither', () async {
      final sale = await shop.sell([shop.sugar()]);
      expect(sale.seriesPrefix, isNull);
      expect(sale.cashierName, isNull);
    });
  });
}
