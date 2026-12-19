import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/core/money/money_format.dart';
import 'package:souqi/core/printing/escpos.dart';
import 'package:souqi/core/printing/print_job.dart';
import 'package:souqi/core/printing/raster.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/domain/models/shift_z_report.dart';
import 'package:souqi/features/a4/a4_layout.dart';
import 'package:souqi/features/debts/debt_output.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/shifts/shift_text.dart';
import 'package:souqi/features/shifts/shift_z_paper.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';

import '../a4_test_kit.dart';
import '../invoice_test_utils.dart';
import '../turkish_test_kit.dart';

/// THE Z REPORT OF SEVERAL SHIFTS as it is really drawn on the receipt strip
/// — 58 mm and 80 mm, Arabic, English and Turkish, with the real fonts:
/// every figure is on it, nothing runs off the paper, and it leaves through
/// the one output pipeline in both printer languages.
///
/// THE DAY (5 December 2026), two devices:
///
/// | shift | device        | pounds: expected → counted | dollars        |
/// |-------|---------------|----------------------------|----------------|
/// | A-12  | main          | 28,500 → 28,000 (−500)     | 18.00 → 18.10  |
/// | B-3   | B · Counter 2 | 17,000 → 17,200 (+200)     | —              |
/// | B-4   | B · Counter 2 | still open (float 9,000)   | —              |
///
/// THE SHOP: pounds 45,500 expected, 45,200 counted — short 300; an
/// adjustment of −300 since: short 600. Dollars over 0.10. In base: A-12 is
/// 800 over, B-3 200 over — 1,000 over; 700 after the adjustment. Sales
/// 69,000 + 24,000 = 93,000 in 5 + 3 = 8 invoices. B-4 is in no total.
void main() {
  setUpAll(loadAppFonts);
  tearDown(RegionFormats.reset);

  const dollar = RateFraction(13000, 1);
  const cashiers = {'ar': 'سامي الحلبي', 'en': 'Sami', 'tr': 'Şükrü Özgür'};
  const others = {'ar': 'منى', 'en': 'Mona', 'tr': 'Müge Işık'};
  const counters = {'ar': 'الكاشير الثاني', 'en': 'Counter 2', 'tr': 'Kasa 2'};

  List<ShopDevice> devicesOf(String language) => [
        ShopDevice(
          deviceNo: 0,
          installId: 'install-a',
          name: 'Main',
          prefix: 'A',
          isHub: true,
          pairedAt: DateTime.utc(2026, 11, 1),
        ),
        ShopDevice(
          deviceNo: 1,
          installId: 'install-b',
          name: counters[language]!,
          prefix: 'B',
          isHub: false,
          pairedAt: DateTime.utc(2026, 11, 2),
        ),
      ];

  Shift mainShift(String language) => Shift(
        id: 1,
        shiftNo: 12,
        seriesPrefix: 'A',
        userId: 3,
        userName: cashiers[language],
        openedDeviceId: '0',
        openedAt: DateTime(2026, 12, 5, 8),
        closedAt: DateTime(2026, 12, 5, 16),
        baseCurrencyCode: 'SYP',
        summary: const ShiftSummary(
          invoiceCount: 5,
          salesBaseMinor: 69000,
          creditSalesBaseMinor: 16500,
          discountBaseMinor: 1200,
          returnCount: 2,
          returnsBaseMinor: 11000,
          voidCount: 1,
          voidsBaseMinor: 3000,
          paymentCount: 3,
          paymentsBaseMinor: 13500,
          expenseCount: 2,
          expensesBaseMinor: 41500,
        ),
        differenceBaseMinor: 800,
        adjustmentsBaseMinor: -300,
        cash: const [
          ShiftCash(
            flow: CashFlow(
              currencyCode: 'SYP',
              openingMinor: 5000,
              salesMinor: 20000,
              refundsMinor: 8000,
              paymentsMinor: 5000,
              expensesMinor: 1500,
              cashInMinor: 10000,
              cashOutMinor: 2000,
            ),
            countedMinor: 28000,
            rate: RateFraction.one,
            differenceBaseMinor: -500,
          ),
          ShiftCash(
            flow: CashFlow(
              currencyCode: 'USD',
              openingMinor: 2000,
              salesMinor: 250,
              paymentsMinor: 50,
              cashOutMinor: 500,
            ),
            countedMinor: 1810,
            rate: dollar,
            differenceBaseMinor: 1300,
          ),
        ],
        movements: [
          CashMovement(
            id: 4,
            shiftId: 1,
            kind: CashMovementKind.adjustment,
            amountMinor: -300,
            currencyCode: 'SYP',
            reason: 'a note counted twice',
            createdAt: DateTime(2026, 12, 5, 19, 15),
          ),
        ],
      );

  Shift counterShift(String language, {int id = 2, int shiftNo = 3}) => Shift(
        id: id,
        shiftNo: shiftNo,
        seriesPrefix: 'B',
        userId: 4,
        userName: others[language],
        openedDeviceId: '1',
        openedAt: DateTime(2026, 12, 5, 9),
        closedAt: DateTime(2026, 12, 5, 21),
        baseCurrencyCode: 'SYP',
        summary: const ShiftSummary(
          invoiceCount: 3,
          salesBaseMinor: 24000,
          creditSalesBaseMinor: 8000,
        ),
        differenceBaseMinor: 200,
        cash: const [
          ShiftCash(
            flow: CashFlow(
              currencyCode: 'SYP',
              openingMinor: 1000,
              salesMinor: 16000,
            ),
            countedMinor: 17200,
            rate: RateFraction.one,
            differenceBaseMinor: 200,
          ),
        ],
      );

  Shift openShift(String language) => Shift(
        id: 3,
        shiftNo: 4,
        seriesPrefix: 'B',
        userId: 3,
        userName: cashiers[language],
        openedDeviceId: '1',
        openedAt: DateTime(2026, 12, 5, 21, 5),
        baseCurrencyCode: 'SYP',
        cash: const [
          ShiftCash(flow: CashFlow(currencyCode: 'SYP', openingMinor: 9000)),
        ],
      );

  ZReport shop(String language) => ZReport(
        from: DateTime(2026, 12, 5),
        to: DateTime(2026, 12, 6),
        // Newest first, as the repository hands them over.
        shifts: [
          openShift(language),
          counterShift(language),
          mainShift(language),
        ],
      );

  InvoiceSettings settingsOf(String language, double paperMm) =>
      InvoiceSettings(
        language: language,
        paperWidthMm: paperMm,
        shopName: switch (language) {
          'ar' => 'متجر الأمل',
          'tr' => 'Umut Market İşletmesi',
          _ => 'Hope Store',
        },
        headerText: 'Baghdad St.\n011 222 3333',
        currencyDisplay: CurrencyDisplay.code,
      );

  ShiftWords wordsOf(String language) => ShiftWords(
        lookupAppLocalizations(Locale(language)),
        language: language,
        money: (minor, code) => formatMinor(
          minor,
          decimals: code == 'USD' ? 2 : 0,
          locale: language,
          symbol: code,
        ),
      );

  Future<void> pumpPaper(
    WidgetTester tester,
    ZReport report, {
    required ZReportHeader header,
    required InvoiceSettings settings,
    required String language,
    required int width,
  }) async {
    tester.view.physicalSize = const Size(1400, 30000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SingleChildScrollView(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width.toDouble(),
              child: ShiftZReportView(
                report: report,
                header: header,
                settings: settings,
                currencies: testCurrencies,
                language: language,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Every text of the paper is inside the paper.
  void expectInside(int width) {
    for (final element in find.byType(Text).evaluate()) {
      final box = element.renderObject! as RenderBox;
      final left = box.localToGlobal(Offset.zero).dx;
      final text = (element.widget as Text).data;
      expect(left, greaterThanOrEqualTo(0), reason: '"$text" at $width');
      expect(
        left + box.size.width,
        lessThanOrEqualTo(width + 0.5),
        reason: '"$text" at $width',
      );
    }
  }

  group('the whole shop, on the receipt strip', () {
    for (final language in ['ar', 'en', 'tr']) {
      for (final paperMm in [58.0, 80.0]) {
        testWidgets('$language, ${paperMm.round()} mm: each device\'s part, '
            'the shop\'s total, the shifts — inside the paper',
            (tester) async {
          // The paper is in the INVOICE language of the shop — the other
          // one — and the report still speaks the app's.
          final settings = settingsOf(language == 'ar' ? 'en' : 'ar', paperMm);
          final l10n = lookupAppLocalizations(Locale(language));
          final words = wordsOf(language);
          final devices = devicesOf(language);
          final report = shop(language);
          for (final width in {settings.printableDots, settings.shareDots}) {
            await pumpPaper(
              tester,
              report,
              header: ZReportHeader(devices: devices, tellDevices: true),
              settings: settings,
              language: language,
              width: width,
            );
            expect(tester.takeException(), isNull, reason: 'paper at $width');

            expect(find.text(l10n.shxZTitle), findsOneWidget);
            // One day: its date, not a range.
            expect(
              find.text(
                localizeDigitShapes(
                  paperDate(DateTime(2026, 12, 5), language: language),
                  language,
                ),
              ),
              findsOneWidget,
            );
            expect(find.text(l10n.reportDeviceAll), findsOneWidget);
            expect(find.text(l10n.shxZByOpening), findsOneWidget);

            // The header and each of the two devices count their shifts.
            expect(find.text(l10n.shxZClosedShifts), findsNWidgets(3));
            // One is still open: the header and its device say so, and the
            // paper says what that means.
            expect(find.text(l10n.shxZOpenShifts), findsNWidgets(2));
            expect(find.text(l10n.shxZOpenNote), findsOneWidget);

            // Each device's part, under its name.
            expect(find.text(l10n.shxZByDevice), findsOneWidget);
            expect(find.text('A · ${l10n.syncMainDevice}'), findsOneWidget);
            expect(
              find.text('B · ${counters[language]}'),
              findsOneWidget,
            );
            // The main device's drawers held two currencies: its lines say
            // which.
            for (final value in [
              words.money(28500, 'SYP'),
              words.money(28000, 'SYP'),
              words.difference(-500, 'SYP'),
              words.money(1800, 'USD'),
              words.money(1810, 'USD'),
              words.money(17000, 'SYP'),
              words.money(17200, 'SYP'),
              words.difference(200, 'SYP'),
              words.money(69000, 'SYP'),
              words.money(24000, 'SYP'),
            ]) {
              expect(find.text(value), findsWidgets, reason: value);
            }
            expect(
              find.text('${l10n.shiftExpected} · USD'),
              findsOneWidget,
            );

            // The shop's total: the sums.
            expect(find.text(l10n.shxZShopTotal), findsOneWidget);
            for (final value in [
              // Pounds: floats, cash sales, expected, counted, short 300.
              words.money(6000, 'SYP'),
              words.money(36000, 'SYP'),
              words.money(45500, 'SYP'),
              words.money(45200, 'SYP'),
              words.difference(-300, 'SYP'),
              // …and where the adjustment of −300 leaves it.
              words.money(-300, 'SYP'),
              words.difference(-600, 'SYP'),
              // In base: sales of both, over 1,000, 700 after adjustments.
              words.money(93000, 'SYP'),
              words.money(24500, 'SYP'),
              words.count(8),
              words.difference(1000, 'SYP'),
              words.difference(700, 'SYP'),
            ]) {
              expect(find.text(value), findsWidgets, reason: value);
            }
            // The open shift's float is in no line of the paper.
            expect(find.text(words.money(9000, 'SYP')), findsNothing);
            expect(find.text(words.money(15000, 'SYP')), findsNothing);
            expect(find.text(l10n.shiftTotalDifference), findsOneWidget);

            // The shifts, each with whose it is, where and when.
            expect(find.text(l10n.shxZShiftList), findsOneWidget);
            String digits(String text) => localizeDigitShapes(text, language);
            expect(
              find.text(
                '${l10n.shiftNumber(digits('A-12'))} · ${cashiers[language]}',
              ),
              findsOneWidget,
            );
            expect(
              find.text(
                '${l10n.shiftNumber(digits('B-3'))} · ${others[language]}',
              ),
              findsOneWidget,
            );
            expect(
              find.text(
                '${l10n.shiftNumber(digits('B-4'))} · ${cashiers[language]}',
              ),
              findsOneWidget,
            );
            expect(find.text(l10n.shiftStatusOpen), findsOneWidget);
            expect(
              find.textContaining('B · ${counters[language]} · '),
              findsNWidgets(2),
            );
            expect(find.text(l10n.shxZEmpty), findsNothing);

            expectInside(width);
          }
        });
      }
    }
  });

  group('other shapes of the paper', () {
    testWidgets('one device: its name in the header, no parts and no "Shop '
        'total"', (tester) async {
      final settings = settingsOf('en', 58);
      final report = ZReport(
        from: DateTime(2026, 12, 5),
        to: DateTime(2026, 12, 6),
        deviceNo: 1,
        shifts: [openShift('en'), counterShift('en')],
      );
      await pumpPaper(
        tester,
        report,
        header: ZReportHeader(
          devices: devicesOf('en'),
          tellDevices: true,
          userName: 'Mona',
        ),
        settings: settings,
        language: 'en',
        width: settings.printableDots,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Device: B · Counter 2'), findsOneWidget);
      expect(find.text('All devices'), findsNothing);
      expect(find.text('By device'), findsNothing);
      expect(find.text('Shop total'), findsNothing);
      // The user the report was narrowed to.
      expect(find.text('Cashier:'), findsOneWidget);
      expect(find.text('Mona'), findsOneWidget);
      expect(find.text('Closed shifts'), findsOneWidget);
      expect(find.text('Still open'), findsOneWidget);
      expect(find.text('Expected'), findsOneWidget);
      expect(find.text('Counted'), findsOneWidget);
      // One currency: no currency heading, no device on a shift's line.
      expect(find.textContaining('B · Counter 2 · '), findsNothing);
      expectInside(settings.printableDots);
    });

    testWidgets('a device on its own: nothing about devices, a period of '
        'several days is "first — last"', (tester) async {
      final settings = settingsOf('en', 80);
      final report = ZReport(
        from: DateTime(2026, 12, 1),
        to: DateTime(2026, 12, 6),
        shifts: [mainShift('en')],
      );
      await pumpPaper(
        tester,
        report,
        header: const ZReportHeader(),
        settings: settings,
        language: 'en',
        width: settings.printableDots,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('2026/12/01 — 2026/12/05'), findsOneWidget);
      expect(find.text('All devices'), findsNothing);
      expect(find.textContaining('Device:'), findsNothing);
      expect(find.text('By device'), findsNothing);
      // Every shift is closed: nothing about open ones.
      expect(find.text('Still open'), findsNothing);
      expect(
        find.text('Open shifts are listed, but they are not in the totals.'),
        findsNothing,
      );
      // Two currencies: each under its name.
      for (final code in ['SYP', 'USD']) {
        final name = testCurrencies[code]!.nameFor('en').trim();
        expect(find.text(name.isEmpty ? code : name), findsWidgets);
      }
      expectInside(settings.printableDots);
    });

    testWidgets('a long period: a hundred shifts are listed, the rest are '
        'counted — and all of them are in the totals', (tester) async {
      final settings = settingsOf('en', 58);
      const many = zReportListedShifts + 30;
      final report = ZReport(
        from: DateTime(2026, 12, 1),
        to: DateTime(2026, 12, 6),
        shifts: [
          for (var i = many; i >= 1; i--)
            counterShift('en', id: i, shiftNo: i),
        ],
      );
      await pumpPaper(
        tester,
        report,
        header: const ZReportHeader(),
        settings: settings,
        language: 'en',
        width: settings.printableDots,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Shifts not listed here: 30'), findsOneWidget);
      expect(find.text('Shift B-130 · Mona'), findsOneWidget);
      expect(find.text('Shift B-31 · Mona'), findsOneWidget);
      expect(find.text('Shift B-30 · Mona'), findsNothing);
      // 130 × 17,200 counted.
      expect(find.text('2,236,000 SYP'), findsOneWidget);
      expect(find.text('130'), findsOneWidget);
    });

    testWidgets('no shift in the period: the paper says so', (tester) async {
      final settings = settingsOf('en', 58);
      await pumpPaper(
        tester,
        ZReport(
          from: DateTime(2026, 12, 5),
          to: DateTime(2026, 12, 6),
          shifts: const [],
        ),
        header: const ZReportHeader(),
        settings: settings,
        language: 'en',
        width: settings.printableDots,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('No shifts in this period'), findsOneWidget);
      expect(find.text('Expected'), findsNothing);
    });

    test('the file name and the caption say the period and the device', () {
      final all = shiftZReportPaper(
        shop('en'),
        header: const ZReportHeader(),
        language: 'en',
      );
      expect(all.fileName, 'z-report-20261205');
      expect(
        all.caption(lookupAppLocalizations(const Locale('ar'))),
        'Z report 2026/12/05',
      );
      final range = shiftZReportPaper(
        ZReport(
          from: DateTime(2026, 11, 28),
          to: DateTime(2026, 12, 6),
          deviceNo: 1,
          shifts: const [],
        ),
        header: const ZReportHeader(),
        language: 'tr',
      );
      expect(range.fileName, 'z-report-20261128-20261205-d1');
      expect(
        range.caption(lookupAppLocalizations(const Locale('en'))),
        'Z raporu 28.11.2026 — 05.12.2026',
      );
    });
  });

  group('on A4', () {
    late A4Probe probe;
    setUpAll(() => probe = A4Probe(a4RealFonts()));

    Future<A4Capture> capture(
      String language,
      ZReport report, {
      ZReportHeader? header,
    }) =>
        A4Capture.of(
          (fonts) => buildA4ZReport(
            report,
            header: header ??
                ZReportHeader(
                  devices: devicesOf(language),
                  tellDevices: true,
                ),
            context: A4Context(
              // The invoice language is the other one.
              settings: settingsOf(language == 'ar' ? 'en' : 'ar', 80),
              currencies: testCurrencies,
              fonts: fonts,
            ),
            language: language,
          ),
        );

    void expectClean(A4Capture capture) {
      expect(capture.warnings, isEmpty);
      for (final word in capture.words) {
        expect(
          word.runes.any(isUnshapedArabicLetter),
          isFalse,
          reason: 'unshaped Arabic was drawn: "$word"',
        );
      }
    }

    test('English: each device, the drawers of the shop, the bottom line',
        () async {
      final paper = await capture('en', shop('en'));
      expectClean(paper);
      expect(String.fromCharCodes(paper.bytes.sublist(0, 5)), '%PDF-');
      expect(paper.pageCount, 1);
      final text = paper.text;
      for (final part in [
        'Z report',
        '2026/12/05',
        'Device: All devices',
        // The devices: closed, open, sales, expected, counted, difference.
        'A · Main device 1 0 69,000 SYP 28,500 SYP 28,000 SYP Short 500 SYP',
        '18.00 USD 18.10 USD Over 0.10 USD',
        'B · Counter 2 1 1 24,000 SYP 17,000 SYP 17,200 SYP Over 200 SYP',
        // The shop's drawers, one column per currency.
        'SYP USD',
        'Opening cash 6,000 20.00',
        'Cash sales 36,000 2.50',
        'Cash refunds -8,000 0.00',
        'Expected 45,500 18.00',
        'Counted 45,200 18.10',
        'Over / short Short 300 SYP Over 0.10 USD',
        'Over / short after adjustments Short 600 SYP Over 0.10 USD',
        // In base currency.
        'Invoices 8',
        'Sales 93,000 SYP',
        'Total over / short Over 1,000 SYP',
        'Over / short after adjustments Over 700 SYP',
        // The shifts, the open one said to be open.
        'Shift A-12 · Sami',
        'Shift B-3 · Mona',
        'Shift B-4 · Sami',
      ]) {
        expect(text, contains(part));
      }
      final l10n = lookupAppLocalizations(const Locale('en'));
      expect(text, contains(l10n.shxZByOpening));
      expect(text, contains(l10n.shxZOpenNote));
      expect(text, isNot(contains('Received by')));
    });

    test('Turkish: its own letters and its own numbers', () async {
      final paper = await capture('tr', shop('tr'));
      expectClean(paper);
      final l10n = lookupAppLocalizations(const Locale('tr'));
      for (final part in [
        l10n.shxZTitle,
        '05.12.2026',
        'B · Kasa 2',
        'Şükrü Özgür',
        'Müge Işık',
        '${l10n.shiftExpected} 45.500 18,00',
        '${l10n.shiftCounted} 45.200 18,10',
        l10n.shiftTotalDifference,
      ]) {
        expect(paper.text, contains(part));
      }
    });

    test('Arabic: shaped, right to left, nothing drawn as a box', () async {
      final paper = await capture('ar', shop('ar'));
      expectClean(paper);
      expect(paper.pageCount, 1);
      final l10n = lookupAppLocalizations(const Locale('ar'));
      for (final phrase in [
        l10n.shxZTitle,
        l10n.shxZByDevice,
        l10n.shxZShopTotal,
        l10n.shxZShiftList,
        l10n.shiftExpected,
        l10n.shiftCounted,
        l10n.shiftTotalDifference,
        cashiers['ar']!,
        counters['ar']!,
      ]) {
        expect(
          paper.words,
          containsAll(probe.shaped(phrase)),
          reason: '"$phrase" is not drawn (shaped)',
        );
      }
    });

    test('a device on its own: no word about devices; one person only: the '
        'name is on it', () async {
      final l10n = lookupAppLocalizations(const Locale('en'));
      final paper = await capture(
        'en',
        ZReport(
          from: DateTime(2026, 12, 5),
          to: DateTime(2026, 12, 6),
          userId: 3,
          shifts: [mainShift('en')],
        ),
        header: const ZReportHeader(userName: 'Sami'),
      );
      expectClean(paper);
      expect(paper.text, isNot(contains(l10n.shxZByDevice)));
      expect(paper.text, isNot(contains(l10n.reportDeviceAll)));
      expect(paper.text, contains('${l10n.shiftReportUser}: Sami'));
      expect(paper.text, contains('Expected 28,500 18.00'));
    });

    test('no shift in the period: a page that says zero, no empty table',
        () async {
      final l10n = lookupAppLocalizations(const Locale('en'));
      final paper = await capture(
        'en',
        ZReport(
          from: DateTime(2026, 12, 5),
          to: DateTime(2026, 12, 6),
          shifts: const [],
        ),
      );
      expectClean(paper);
      expect(paper.pageCount, 1);
      expect(paper.text, contains('${l10n.shxZClosedShifts}: 0'));
      expect(paper.text, isNot(contains(l10n.shxZShiftList)));
    });

    test('a whole month: every shift over several pages, and beyond the '
        'limit the paper says how many are not listed', () async {
      final paper = await capture(
        'en',
        ZReport(
          from: DateTime(2026, 12),
          to: DateTime(2027),
          shifts: [
            for (var i = zReportA4ListedShifts + 7; i > 0; i--)
              counterShift('en', id: i, shiftNo: i),
          ],
        ),
      );
      expectClean(paper);
      expect(paper.pageCount, greaterThan(5));
      expect(paper.text, contains('Shift B-507 · Mona'));
      expect(paper.text, contains('Shift B-8 · Mona'));
      expect(paper.text, isNot(contains('Shift B-7 · Mona')));
      expect(paper.text, contains('Shifts not listed here: 7'));
      // 507 × 17,200 counted: in the totals all the same.
      expect(paper.text, contains('8,720,400'));
    });

    test('the file is named like the strip', () {
      final paper = shiftZReportA4Paper(
        shop('en'),
        header: const ZReportHeader(),
        language: 'en',
      );
      expect(paper.fileName, 'z-report-20261205');
    });
  });

  group('through the print / share pipeline', () {
    Future<T> real<T extends Object>(
      WidgetTester tester,
      Future<T> Function() action,
    ) async {
      final result = await tester.runAsync(action);
      if (result == null) throw StateError('runAsync returned no result');
      return result;
    }

    bool hasInk(RgbaImage image) {
      for (var i = 0; i < image.rgba.length; i += 4) {
        if (image.rgba[i] < 128) return true;
      }
      return false;
    }

    for (final paperMm in [58.0, 80.0]) {
      for (final printer in PrinterLanguage.values) {
        testWidgets('${paperMm.round()} mm, ${printer.name}: the strip at '
            'the printer\'s width, and a job in the printer\'s language',
            (tester) async {
          const address = 'AA:BB:CC:DD:EE:FF';
          final settings = settingsOf('ar', paperMm).copyWith(
            printerAddress: () => address,
            printerLanguages: {address: printer},
          );
          expect(settings.printerLanguage, printer);
          final context = InvoiceRenderContext(
            settings: settings,
            currencies: testCurrencies,
            logo: null,
          );
          final container = ProviderContainer();
          addTearDown(container.dispose);
          final output = container.read(ledgerPaperOutputProvider);
          final paper = shiftZReportPaper(
            shop('ar'),
            header: ZReportHeader(devices: devicesOf('ar'), tellDevices: true),
            language: 'ar',
          );

          final printed = await real(
            tester,
            () => output.renderForPrinter(paper, context: context),
          );
          expect(printed.width, settings.printableDots);
          expect(printed.height, greaterThan(600));
          expect(hasInk(printed), isTrue);

          final job = await real(
            tester,
            () => output.printJob(paper, context: context),
          );
          expect(job.length, greaterThan(1000));
          if (printer == PrinterLanguage.tspl) {
            // (A TSPL job opens with an empty line, then its first command.)
            expect(
              String.fromCharCodes(job.take(16)).trimLeft(),
              startsWith('SIZE '),
            );
          } else {
            expect(job.take(2), EscPos.initialize);
          }

          final pdf = await real(
            tester,
            () => output.sharePdf(paper, context: context),
          );
          expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
        });
      }
    }
  });
}
