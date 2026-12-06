import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/core/money/money_format.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/features/a4/a4_layout.dart';
import 'package:souqi/features/shifts/shift_paper.dart';
import 'package:souqi/features/shifts/shift_text.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';

import '../a4_test_kit.dart';
import '../invoice_test_utils.dart';
import '../turkish_test_kit.dart';

/// THE SHIFT REPORT (the Z-report) as it is really drawn — on the receipt
/// strip (at the printer's width and at the share width) and on A4, in
/// Arabic, English and Turkish: every figure of the shift is on it, nothing
/// runs off the paper, and the A4 text never falls back to a box.
///
/// THE SHIFT: B-12, Sami's, 5 December 2026 09:05 → 17:30, closed blind by
/// Mona. Pounds: 5,000 + 20,000 − 8,000 + 5,000 − 1,500 + 10,000 − 2,000 =
/// 28,500 expected, 28,000 counted by notes — short 500. Dollars: 20.00 +
/// 2.50 + 0.50 − 5.00 = 18.00 expected, 18.10 counted — over 0.10 = 1,300
/// pounds. 800 over in all; 500 after an adjustment of −300.
void main() {
  setUpAll(loadAppFonts);
  tearDown(RegionFormats.reset);

  const dollar = RateFraction(13000, 1);
  const reasons = {
    'ar': ['فكة من البنك', 'سحب صاحب المحل', 'إلى الصرّاف', 'ورقة عُدّت مرتين'],
    'en': ['change from the bank', 'the owner', 'to the exchange', 'a note counted twice'],
    'tr': ['bankadan bozukluk', 'dükkân sahibi çekti', 'döviz bürosuna', 'iki kez sayılan banknot'],
  };
  const notes = {
    'ar': 'ورقة ممزقة من فئة ٥٠٠٠ بقيت في الدرج',
    'en': 'A torn 5,000 note was left in the drawer',
    'tr': 'Yırtık bir 5.000’lik çekmecede bırakıldı',
  };
  const cashiers = {'ar': 'سامي الحلبي', 'en': 'Sami', 'tr': 'Şükrü Özgür'};
  const closers = {'ar': 'منى', 'en': 'Mona', 'tr': 'Müge Işık'};

  Shift sample(String language, {int extraMoves = 0}) {
    CashMovement move(
      int id,
      CashMovementKind kind,
      int amount,
      String reason, {
      String currency = 'SYP',
      int hour = 11,
    }) =>
        CashMovement(
          id: id,
          shiftId: 12,
          kind: kind,
          amountMinor: amount,
          currencyCode: currency,
          reason: reason,
          createdAt: DateTime(2026, 12, 5, hour, 15),
          userName: cashiers[language],
        );
    final why = reasons[language]!;
    return Shift(
      id: 12,
      shiftNo: 12,
      seriesPrefix: 'B',
      userId: 3,
      userName: cashiers[language],
      openedDeviceId: 'device',
      openedAt: DateTime(2026, 12, 5, 9, 5),
      closedAt: DateTime(2026, 12, 5, 17, 30),
      closedByUserId: 2,
      closedByName: closers[language],
      blindClose: true,
      baseCurrencyCode: 'SYP',
      note: notes[language],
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
          denominations: {5000: 5, 2000: 1, 1000: 1},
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
        move(1, CashMovementKind.cashIn, 10000, why[0]),
        move(2, CashMovementKind.cashOut, 2000, why[1], hour: 12),
        move(3, CashMovementKind.cashOut, 500, why[2],
            currency: 'USD', hour: 13),
        for (var i = 0; i < extraMoves; i++)
          move(10 + i, CashMovementKind.cashIn, 100 + i, '${why[0]} ${i + 1}'),
        move(4, CashMovementKind.adjustment, -300, why[3], hour: 19),
      ],
    );
  }

  InvoiceSettings settingsOf(String language) => InvoiceSettings(
        language: language,
        shopName: switch (language) {
          'ar' => 'متجر الأمل',
          'tr' => 'Umut Market İşletmesi',
          _ => 'Hope Store',
        },
        headerText: 'Baghdad St.\n011 222 3333',
        currencyDisplay: CurrencyDisplay.code,
      );

  String digits(String text, String language) =>
      localizeDigitShapes(text, language);

  group('on the receipt strip', () {
    for (final language in ['ar', 'en', 'tr']) {
      testWidgets('$language: every figure, inside the paper, at the printer '
          'and the share width', (tester) async {
        // The paper is in the INVOICE language of the shop — Arabic here —
        // and the report still speaks the app's.
        final settings = settingsOf(language == 'ar' ? 'en' : 'ar');
        final shift = sample(language);
        final l10n = lookupAppLocalizations(Locale(language));
        for (final width in [settings.printableDots, settings.shareDots]) {
          tester.view.physicalSize = const Size(1400, 9000);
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
                    child: ShiftReportView(
                      shift: shift,
                      settings: settings,
                      currencies: testCurrencies,
                      language: language,
                    ),
                  ),
                ),
              ),
            ),
          );
          expect(tester.takeException(), isNull, reason: 'paper at $width');

          expect(find.text(l10n.shiftReportTitle), findsOneWidget);
          expect(
            find.text(l10n.shiftNumber(digits('B-12', language))),
            findsOneWidget,
          );
          expect(find.text(cashiers[language]!), findsOneWidget);
          expect(find.text(closers[language]!), findsOneWidget);
          expect(find.text(l10n.shiftReportBlind), findsOneWidget);
          // One block per currency.
          for (final label in [
            l10n.shiftOpeningCash,
            l10n.dailySummaryCashSales,
            l10n.shiftExpected,
            l10n.shiftCounted,
            l10n.shiftDifference,
          ]) {
            expect(find.text(label), findsNWidgets(2), reason: label);
          }
          // What only the pounds had.
          for (final label in [
            l10n.dailySummaryCashRefunds,
            l10n.dailySummaryCashExpenses,
            l10n.shiftTotalDifference,
            l10n.shiftReportCreditSales,
            l10n.shiftReportDiscounts,
            l10n.shiftReportMovements,
            l10n.shiftReportAdjustments,
            l10n.shiftAdjustedDifference,
          ]) {
            expect(find.text(label), findsOneWidget, reason: label);
          }
          // The figures, as the money module writes them.
          final words = ShiftWords(
            l10n,
            language: language,
            money: (minor, code) => formatMinor(
              minor,
              decimals: code == 'USD' ? 2 : 0,
              locale: language,
              symbol: code,
            ),
          );
          for (final value in [
            words.money(28500, 'SYP'),
            words.money(28000, 'SYP'),
            words.money(1800, 'USD'),
            words.money(1810, 'USD'),
            words.difference(-500, 'SYP'),
            words.difference(10, 'USD'),
            words.difference(800, 'SYP'),
            // After the adjustment of −300.
            words.difference(500, 'SYP'),
            words.money(69000, 'SYP'),
          ]) {
            expect(find.text(value), findsWidgets, reason: value);
          }
          // The count by notes, the reasons, the note.
          expect(
            find.text('${words.money(5000, 'SYP')} × ${words.count(5)}'),
            findsOneWidget,
          );
          for (final reason in reasons[language]!) {
            expect(find.text(reason), findsOneWidget, reason: reason);
          }
          expect(
            find.text('${l10n.shiftNoteLabel}: ${notes[language]}'),
            findsOneWidget,
          );

          // Every text of the paper is inside the paper.
          for (final element in find.byType(Text).evaluate()) {
            final box = element.renderObject! as RenderBox;
            final left = box.localToGlobal(Offset.zero).dx;
            expect(left, greaterThanOrEqualTo(0));
            expect(left + box.size.width, lessThanOrEqualTo(width + 0.5));
          }
        }
      });
    }

    testWidgets('an open shift of a shop without users: no closing lines',
        (tester) async {
      final settings = settingsOf('en');
      tester.view.physicalSize = const Size(1400, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SingleChildScrollView(
            child: SizedBox(
              width: settings.printableDots.toDouble(),
              child: ShiftReportView(
                shift: Shift(
                  id: 1,
                  shiftNo: 1,
                  openedDeviceId: 'device',
                  openedAt: DateTime(2026, 12, 5, 9, 5),
                  baseCurrencyCode: 'SYP',
                  cash: const [
                    ShiftCash(
                      flow: CashFlow(currencyCode: 'SYP', openingMinor: 5000),
                    ),
                  ],
                ),
                settings: settings,
                currencies: testCurrencies,
                language: 'en',
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Shift 1'), findsOneWidget);
      // The shop's own word where there is no user.
      expect(find.text('Shop'), findsOneWidget);
      expect(find.text('Expected'), findsOneWidget);
      expect(find.text('Counted'), findsNothing);
      expect(find.text('Closed'), findsNothing);
      expect(find.text('Total over / short'), findsNothing);
    });

    test('the paper: its file name and caption', () {
      final paper = shiftReportPaper(sample('en'), language: 'en');
      expect(paper.fileName, 'shift-B-12');
      final a4 = shiftReportA4Paper(sample('tr'), language: 'tr');
      expect(a4.fileName, 'shift-B-12');
    });
  });

  group('on A4', () {
    late A4Probe probe;
    setUpAll(() => probe = A4Probe(a4RealFonts()));

    Future<A4Capture> capture(String language, {int extraMoves = 0}) =>
        A4Capture.of(
          (fonts) => buildA4ShiftReport(
            sample(language, extraMoves: extraMoves),
            context: A4Context(
              // The invoice language is the other one.
              settings: settingsOf(language == 'ar' ? 'en' : 'ar'),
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

    test('English: one page, the drawer one column per currency', () async {
      final report = await capture('en');
      expectClean(report);
      expect(String.fromCharCodes(report.bytes.sublist(0, 5)), '%PDF-');
      expect(report.pageCount, 1);
      final text = report.text;
      expect(text, contains('Shift report'));
      expect(text, contains('Shift B-12'));
      expect(text, contains('Cashier: Sami'));
      expect(text, contains('Closed by: Mona'));
      expect(text, contains('Opened: 2026/12/05 09:05'));
      expect(text, contains('Closed: 2026/12/05 17:30'));
      // The table: the figure, pounds, dollars.
      expect(text, contains('SYP USD'));
      expect(text, contains('Opening cash 5,000 20.00'));
      expect(text, contains('Cash sales 20,000 2.50'));
      expect(text, contains('Cash refunds -8,000 0.00'));
      expect(text, contains('Cash out -2,000 -5.00'));
      expect(text, contains('Expected 28,500 18.00'));
      expect(text, contains('Counted 28,000 18.10'));
      expect(text, contains('Over / short Short 500 SYP Over 0.10 USD'));
      // The count by notes.
      expect(text, contains('5,000 SYP × 5 25,000 SYP'));
      // Movements with their reasons, adjustments apart.
      expect(text, contains('Cash in — change from the bank 10,000 SYP'));
      expect(text, contains('Cash out — to the exchange -5.00 USD'));
      expect(text, contains('Adjustment — a note counted twice -300 SYP'));
      // The figures of the shift and the bottom line.
      expect(text, contains('Invoices 5'));
      expect(text, contains('Sales 69,000 SYP'));
      expect(text, contains('Of which on credit 16,500 SYP'));
      expect(text, contains('Returns (2) 11,000 SYP'));
      expect(text, contains('Total over / short Over 800 SYP'));
      expect(text, contains('Over / short after adjustments Over 500 SYP'));
      expect(text, contains('Blind close'));
      expect(text, contains('A torn 5,000 note was left in the drawer'));
      // An internal paper: nobody signs it.
      expect(text, isNot(contains('Received by')));
    });

    test('Turkish: its own letters and its own numbers', () async {
      final report = await capture('tr');
      expectClean(report);
      final l10n = lookupAppLocalizations(const Locale('tr'));
      final text = report.text;
      expect(text, contains(l10n.shiftReportTitle));
      expect(text, contains(l10n.shiftNumber('B-12')));
      expect(text, contains('Şükrü Özgür'));
      expect(text, contains('Müge Işık'));
      expect(text, contains('${l10n.shiftExpected} 28.500 18,00'));
      expect(text, contains('${l10n.shiftCounted} 28.000 18,10'));
      expect(text, contains('05.12.2026 09:05'));
      expect(text, contains('dükkân sahibi çekti'));
      expect(text, contains(l10n.shiftTotalDifference));
      expect(text, contains(l10n.shiftAdjustedDifference));
    });

    test('Arabic: shaped, right to left, nothing drawn as a box', () async {
      final report = await capture('ar');
      expectClean(report);
      final l10n = lookupAppLocalizations(const Locale('ar'));
      for (final phrase in [
        l10n.shiftReportTitle,
        l10n.shiftOpeningCash,
        l10n.shiftExpected,
        l10n.shiftCounted,
        l10n.shiftTotalDifference,
        l10n.shiftReportMovements,
        l10n.shiftReportAdjustments,
        cashiers['ar']!,
        reasons['ar']![0],
      ]) {
        expect(
          report.words,
          containsAll(probe.shaped(phrase)),
          reason: '"$phrase" is not drawn (shaped)',
        );
      }
      expect(report.pageCount, 1);
    });

    test('a long day: eighty movements run over the pages, nothing lost',
        () async {
      final report = await capture('en', extraMoves: 80);
      expectClean(report);
      expect(report.pageCount, greaterThan(1));
      final text = report.text;
      expect(text, contains('change from the bank 1 100 SYP'));
      expect(text, contains('change from the bank 80 179 SYP'));
      expect(text, contains('Total over / short Over 800 SYP'));
    });
  });
}
