import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/printing/raster.dart';
import 'package:souqi/core/printing/widget_capture.dart';
import 'package:souqi/domain/models/debt.dart' show PaymentMethod;
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/domain/models/purchase_order.dart';
import 'package:souqi/domain/models/supplier.dart';
import 'package:souqi/features/a4/a4_layout.dart';
import 'package:souqi/features/debts/debt_output.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/purchases/purchase_papers.dart';

import '../a4_test_kit.dart';
import '../invoice_test_utils.dart';

/// THE PAPERS OF PURCHASES (app 2.0.1, docs/inventory-design.md §13.1) —
/// goods received, goods sent back, the voucher of a payment and the
/// supplier's statement — as a receipt strip and as A4: what they say, that
/// what things cost is not on a paper for somebody who may not see it, and
/// that a strip is exactly as wide as the printer.
void main() {
  const english = InvoiceSettings(language: 'en', shopName: 'Al-Baraka');
  const arabic = InvoiceSettings(language: 'ar', shopName: 'بقالة البركة');
  const turkish = InvoiceSettings(language: 'tr', shopName: 'Bereket');

  const ahmad = Supplier(id: 2, name: 'Ahmad Trading', phone: '0933 111 222');

  GoodsPaper goods({
    GoodsPaperKind kind = GoodsPaperKind.purchase,
    bool prices = true,
    bool voided = false,
    int lines = 2,
  }) {
    final received = kind == GoodsPaperKind.purchase;
    return GoodsPaper(
      kind: kind,
      no: 12,
      prefix: 'B',
      ofNo: received ? null : 7,
      ofPrefix: received ? null : 'B',
      at: DateTime(2026, 12, 20, 14, 35),
      supplierName: ahmad.name,
      supplierIsCash: false,
      supplierPhone: ahmad.phone,
      supplierDocNo: received ? 'F-991' : null,
      currencyCode: 'SYP',
      prices: prices,
      lines: [
        for (var i = 0; i < lines; i++)
          i == 0
              ? const GoodsPaperLine(
                  name: 'Rice',
                  unitName: 'carton',
                  qtyThousandths: 10000,
                  freeThousandths: 1000,
                  packageFactorThousandths: 12000,
                  baseUnitName: 'piece',
                  unitPriceMinor: 60000,
                  totalMinor: 600000,
                )
              : GoodsPaperLine(
                  name: 'Item $i',
                  unitName: 'piece',
                  qtyThousandths: 3000,
                  unitPriceMinor: 4321,
                  totalMinor: 12963,
                ),
      ],
      subtotalMinor: 612963,
      discountMinor: received ? 2963 : 0,
      totalMinor: received ? 610000 : 612963,
      paidMinor: 110000,
      voided: voided,
    );
  }

  SupplierReceiptData voucher() => SupplierReceiptData(
        supplier: ahmad,
        beforeMinor: 50000,
        afterMinor: 37000,
        entry: SupplierEntry(
          id: 5,
          supplierId: 2,
          type: SupplierEntryType.payment,
          direction: -1,
          amountMinor: 13000,
          currencyCode: 'SYP',
          datedAt: DateTime(2026, 12, 20, 16),
          method: PaymentMethod.cash,
          fromDrawer: true,
          paidMinor: 100,
          paidCurrencyCode: 'USD',
          receiptNo: 4,
          seriesPrefix: 'B',
        ),
      );

  SupplierStatementData statement({int entries = 2}) {
    var running = 15000;
    final list = <SupplierEntry>[];
    for (var i = 0; i < entries; i++) {
      final debt = i.isEven;
      running += debt ? 8000 : -3000;
      list.add(SupplierEntry(
        id: i + 1,
        supplierId: 2,
        type: debt ? SupplierEntryType.purchase : SupplierEntryType.payment,
        direction: debt ? 1 : -1,
        amountMinor: debt ? 8000 : 3000,
        currencyCode: 'SYP',
        datedAt: DateTime(2026, 12, 1).add(Duration(hours: i)),
        balanceAfterMinor: running,
      ));
    }
    return SupplierStatementData(
      printedAt: DateTime(2026, 12, 20, 18),
      statement: SupplierStatement(
        supplier: ahmad,
        from: DateTime(2026, 12),
        to: DateTime(2027),
        parts: [
          SupplierStatementPart(
            currencyCode: 'SYP',
            openingMinor: 15000,
            entries: list,
            closingMinor: running,
          ),
        ],
      ),
    );
  }

  /// Order B-9 (app 2.0.6): 10 cartons of rice and 3 of something without a
  /// price.
  PurchaseOrder order({String? currency = 'SYP', DateTime? cancelled}) =>
      PurchaseOrder(
        id: 9,
        orderNo: 9,
        seriesPrefix: 'B',
        supplierId: 2,
        supplierName: ahmad.name,
        supplierPhone: ahmad.phone,
        orderedAt: DateTime(2026, 12, 20, 14, 35),
        currencyCode: currency,
        note: 'before noon please',
        cancelledAt: cancelled,
        lineCount: 2,
        items: [
          PurchaseOrderItem(
            id: 1,
            productId: 1,
            name: 'Rice',
            unitName: 'carton',
            baseUnitName: 'piece',
            qtyThousandths: 10000,
            packageFactorThousandths: 12000,
            baseThousandths: 120000,
            unitPriceMinor: currency == null ? null : 60000,
          ),
          const PurchaseOrderItem(
            id: 2,
            productId: 2,
            name: 'Tea',
            unitName: 'piece',
            baseUnitName: 'piece',
            qtyThousandths: 3000,
            baseThousandths: 3000,
          ),
        ],
      );
  LedgerPaper orderPaper({String? currency = 'SYP', DateTime? cancelled}) =>
      goodsPaper(
        GoodsPaper.order(
          order(currency: currency, cancelled: cancelled),
          supplier: ahmad,
          prices: currency != null,
        ),
      );

  Map<String, LedgerPaper> papers() => {
        'an order': orderPaper(),
        'an order without prices': orderPaper(currency: null),
        'a purchase': goodsPaper(goods()),
        'a purchase without prices': goodsPaper(goods(prices: false)),
        'goods back': goodsPaper(goods(kind: GoodsPaperKind.goodsBack)),
        'a voucher': supplierReceiptPaper(voucher()),
        'a statement': supplierStatementPaper(statement()),
      };

  InvoiceRenderContext contextOf(InvoiceSettings settings) =>
      InvoiceRenderContext(
        settings: settings,
        currencies: testCurrencies,
        logo: null,
      );

  Future<void> pump(
    WidgetTester tester,
    LedgerPaper paper,
    InvoiceSettings settings, {
    bool copy = false,
  }) async {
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
              width: settings.printableDots.toDouble(),
              child: paper.build(contextOf(settings), copy: copy),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  }

  // (A number with a letter is wrapped in invisible direction marks.)
  final marks = RegExp('[\u2066-\u2069]');
  Finder saying(String text) => find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            (widget.data ?? widget.textSpan?.toPlainText() ?? '')
                .replaceAll(marks, '')
                .contains(text),
        description: 'a text with "$text"',
      );

  Future<A4Capture> onA4(
    LedgerPaper paper,
    InvoiceSettings settings, {
    bool copy = false,
  }) =>
      A4Capture.of(
        (fonts) => paper.a4!(
          A4Context(
            settings: settings,
            currencies: testCurrencies,
            fonts: fonts,
          ),
          copy: copy,
        ),
      );

  group('the strip', () {
    testWidgets('goods received: the number with its letter, the supplier, '
        'free goods, what is paid and what is still owed', (tester) async {
      await pump(tester, goodsPaper(goods()), english);
      for (final text in [
        'Al-Baraka',
        'Goods received',
        'Purchase B-12',
        'Ahmad Trading',
        'F-991',
        '+ 1 carton free',
        '610,000',
        '110,000',
        'Still owed',
        '500,000',
      ]) {
        expect(saying(text), findsWidgets, reason: text);
      }
      expect(find.text('COPY'), findsNothing);
      await pump(tester, goodsPaper(goods()), english, copy: true);
      expect(find.text('COPY'), findsOneWidget);
    });

    testWidgets('an order: what is wanted, a price only where there is one, '
        'nothing paid and nothing owed (app 2.0.6)', (tester) async {
      await pump(tester, orderPaper(), english);
      for (final text in ['Order', 'B-9', 'Ahmad Trading', '10 carton', '600,000', 'before noon please']) {
        expect(saying(text), findsWidgets, reason: text);
      }
      expect(saying('Still owed'), findsNothing);
      expect(saying('Goods received'), findsNothing);
      await pump(tester, orderPaper(currency: null), english);
      expect(saying('3 piece'), findsWidgets);
      expect(saying('600,000'), findsNothing);
      await pump(tester, orderPaper(cancelled: DateTime(2026, 12, 21)), english);
      expect(find.text('CANCELLED'), findsOneWidget);
    });

    testWidgets('a paper without prices has no amount on it', (tester) async {
      await pump(tester, goodsPaper(goods(prices: false)), english);
      expect(saying('Rice'), findsWidgets);
      expect(saying('10 carton'), findsWidgets);
      for (final text in ['60,000', '600,000', '610,000', '110,000', 'ل.س']) {
        expect(saying(text), findsNothing, reason: text);
      }
    });

    testWidgets('a voided purchase says so and claims no payment',
        (tester) async {
      await pump(tester, goodsPaper(goods(voided: true)), english);
      expect(find.text('CANCELLED'), findsOneWidget);
      expect(saying('Still owed'), findsNothing);
    });

    testWidgets('goods sent back name their purchase; the rest comes off the '
        'debt', (tester) async {
      await pump(
        tester,
        goodsPaper(goods(kind: GoodsPaperKind.goodsBack)),
        english,
      );
      for (final text in [
        'Goods sent back B-12',
        'From purchase B-7',
        'Money back',
        'Taken off the debt',
        '502,963',
      ]) {
        expect(saying(text), findsWidgets, reason: text);
      }
    });

    testWidgets('a voucher: both amounts, the balance before and after',
        (tester) async {
      await pump(tester, supplierReceiptPaper(voucher()), english);
      for (final text in [
        'Payment to a supplier',
        'Voucher B-4',
        'Ahmad Trading',
        '50,000',
        '13,000',
        '37,000',
        r'1.00 $',
      ]) {
        expect(saying(text), findsWidgets, reason: text);
      }
    });

    testWidgets('a statement: opening, every entry, closing', (tester) async {
      await pump(tester, supplierStatementPaper(statement()), english);
      for (final text in ['15,000', '8,000', '3,000', '23,000', '20,000']) {
        expect(saying(text), findsWidgets, reason: text);
      }
    });

    for (final settings in [english, arabic, turkish]) {
      testWidgets('fits 58 mm at the largest font (${settings.language})',
          (tester) async {
        final narrow = settings.copyWith(paperWidthMm: 58, baseFontSize: 40);
        for (final paper in papers().values) {
          await pump(tester, paper, narrow, copy: true);
        }
      });

      testWidgets('is exactly as wide as the printer, with ink on it '
          '(${settings.language})', (tester) async {
        for (final MapEntry(:key, :value) in papers().entries) {
          final RgbaImage image = (await tester.runAsync(
            () => captureWidget(
              value.build(contextOf(settings), copy: false),
              logicalWidth: settings.printableDots,
            ),
          ))!;
          expect(image.width, settings.printableDots, reason: key);
          expect(image.height, greaterThan(200), reason: key);
          var ink = false;
          for (var i = 0; i < image.rgba.length && !ink; i += 4) {
            ink = image.rgba[i] < 128;
          }
          expect(ink, isTrue, reason: key);
        }
      });
    }
  });

  group('A4', () {
    for (final settings in [english, arabic, turkish]) {
      test('every paper is an A4 page in ${settings.language}, no letter '
          'missing', () async {
        for (final MapEntry(:key, :value) in papers().entries) {
          final capture = await onA4(value, settings);
          expect(capture.warnings, isEmpty, reason: key);
          expect(capture.pageCount, 1, reason: key);
          expect(
            capture.words.any((w) => w.runes.any(isUnshapedArabicLetter)),
            isFalse,
            reason: key,
          );
        }
      });
    }

    test('the same figures as the strip', () async {
      final purchase = await onA4(goodsPaper(goods()), english);
      for (final text in ['B-12', 'F-991', '610,000', '500,000']) {
        expect(purchase.text, contains(text), reason: text);
      }
      final paid = await onA4(supplierReceiptPaper(voucher()), english);
      for (final text in ['B-4', '13,000', '50,000', '37,000', '1.00']) {
        expect(paid.text, contains(text), reason: text);
      }
      final account = await onA4(supplierStatementPaper(statement()), english);
      for (final text in ['15,000', '23,000', '20,000']) {
        expect(account.text, contains(text), reason: text);
      }
    });

    test('without prices no amount is on the page', () async {
      final capture = await onA4(goodsPaper(goods(prices: false)), english);
      expect(capture.text, contains('Rice'));
      for (final text in ['60,000', '610,000', '110,000', '500,000']) {
        expect(capture.text, isNot(contains(text)), reason: text);
      }
    });

    test('a long delivery and a long account run over several pages, nothing '
        'lost', () async {
      final delivery = await onA4(goodsPaper(goods(lines: 120)), english);
      expect(delivery.pageCount, greaterThan(1));
      expect(delivery.count('119'), greaterThan(0), reason: 'the last line');
      final account = await onA4(
        supplierStatementPaper(statement(entries: 200)),
        english,
      );
      expect(account.pageCount, greaterThan(1));
      // 15,000 + 100 × 8,000 − 100 × 3,000.
      expect(account.text, contains('515,000'));
    });
  });
}
