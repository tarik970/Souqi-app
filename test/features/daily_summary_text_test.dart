import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/money/money_format.dart';
import 'package:souqi/core/platform/report_platform.dart';
import 'package:souqi/data/repositories/stats_repository.dart';
import 'package:souqi/domain/models/activity.dart';
import 'package:souqi/domain/models/daily_summary.dart';
import 'package:souqi/domain/models/debt_report.dart';
import 'package:souqi/domain/models/profit.dart';
import 'package:souqi/features/daily_summary/daily_summary_settings.dart';
import 'package:souqi/features/daily_summary/daily_summary_text.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';

/// THE WORDS OF THE DAILY SUMMARY: the notification in the three languages
/// with and without the profit (and what the lock screen may show), the text
/// the owner shares, the day a run summarizes, and the setting's storage.
///
/// The figures are the hand-computed day of
/// test/data/daily_summary_repository_test.dart.
void main() {
  setUp(RegionFormats.reset);
  tearDown(RegionFormats.reset);

  const syp = ReportCurrency(code: 'SYP', symbol: 'ل.س', decimals: 0);
  const lira = ReportCurrency(code: 'TRY', symbol: '₺', decimals: 2);
  const profit = ProfitFigures(
    netSalesBaseMinor: 42750,
    coveredNetBaseMinor: 41250,
    cogsBaseMinor: 20500,
  );
  final day = DateTime(2026, 11, 25);

  ProductStat product(String name, int amount) => ProductStat(
        groupKey: 'n$name',
        name: name,
        productId: null,
        salesCount: 1,
        qtyThousandths: 1000,
        amountBaseMinor: amount,
      );

  DailySummary theDay({
    ProfitFigures? profit,
    ReportCurrency currency = syp,
  }) =>
      DailySummary(
        day: day,
        currency: currency,
        invoiceCount: 3,
        salesBaseMinor: 69300,
        returnCount: 2,
        returnsBaseMinor: 18000,
        profit: profit,
        expenseCount: 2,
        expensesBaseMinor: 41500,
        cashSalesBaseMinor: 48800,
        cashRefundsBaseMinor: 24000,
        cashExpensesBaseMinor: 1500,
        cashPaymentsBaseMinor: 5000,
        newDebtBaseMinor: 20500,
        collectedBaseMinor: 7000,
        topProducts: [
          product('Sugar', 43500),
          product('Tea', 6000),
          product('Bag', 1200),
        ],
      );

  AppLocalizations l10nOf(String language) =>
      lookupAppLocalizations(Locale(language));

  ReportNotice notice(
    String language,
    DailySummary summary, {
    DateTime? now,
  }) {
    final l10n = l10nOf(language);
    return dailySummaryNotice(
      l10n,
      summary,
      now: now ?? DateTime(2026, 11, 25, 22),
      language: language,
      channelName: l10n.dailySummaryTitle,
    );
  }

  String money(int minor, String language, [ReportCurrency currency = syp]) =>
      formatMinor(
        minor,
        decimals: currency.decimals,
        locale: language,
        symbol: currency.label,
      );

  group('the notification', () {
    test('English, with the profit: "Today: sales X, profit Y, cash Z"', () {
      final n = notice('en', theDay(profit: profit));
      expect(n.title, 'Daily summary');
      expect(
        n.text,
        'Today: sales 51,300 ل.س, profit 20,750 ل.س, cash 28,300 ل.س',
      );
    });

    test('English, without the profit', () {
      final n = notice('en', theDay());
      expect(n.text, 'Today: sales 51,300 ل.س, cash 28,300 ل.س');
      expect(n.text, isNot(contains('profit')));
    });

    test('Turkish, with and without the profit', () {
      expect(
        notice('tr', theDay(profit: profit, currency: lira)).text,
        'Bugün: satış 513,00 ₺, kâr 207,50 ₺, kasa 283,00 ₺',
      );
      expect(
        notice('tr', theDay(currency: lira)).text,
        'Bugün: satış 513,00 ₺, kasa 283,00 ₺',
      );
      expect(notice('tr', theDay()).title, 'Günlük özet');
    });

    test('Arabic, with and without the profit', () {
      final sales = money(51300, 'ar');
      final gross = money(20750, 'ar');
      final cash = money(28300, 'ar');
      expect(
        notice('ar', theDay(profit: profit)).text,
        'اليوم: المبيعات $sales، الربح $gross، الصندوق $cash',
      );
      expect(
        notice('ar', theDay()).text,
        'اليوم: المبيعات $sales، الصندوق $cash',
      );
      expect(notice('ar', theDay()).title, 'الملخص اليومي');
    });

    test('a day none of whose sales has a cost tells no profit', () {
      const unknown = ProfitFigures(netSalesBaseMinor: 42750);
      for (final language in ['ar', 'en', 'tr']) {
        expect(
          notice(language, theDay(profit: unknown)).text,
          notice(language, theDay()).text,
          reason: language,
        );
      }
    });

    test('the sales it tells are the NET sales, the cash the expected cash',
        () {
      final s = theDay();
      expect(s.netSalesBaseMinor, 51300);
      expect(s.expectedCashBaseMinor, 28300);
    });

    test('a loss and a drawer that paid out more than it took are negative',
        () {
      const loss = ProfitFigures(
        netSalesBaseMinor: 1000,
        coveredNetBaseMinor: 1000,
        cogsBaseMinor: 1500,
      );
      final s = DailySummary(
        day: day,
        currency: syp,
        invoiceCount: 1,
        salesBaseMinor: 1000,
        profit: loss,
        cashSalesBaseMinor: 1000,
        cashExpensesBaseMinor: 3000,
      );
      expect(
        notice('en', s).text,
        'Today: sales 1,000 ل.س, profit -500 ل.س, cash -2,000 ل.س',
      );
    });

    test('THE LOCK SCREEN shows the title and nothing of the figures', () {
      for (final language in ['ar', 'en', 'tr']) {
        final n = notice(language, theDay(profit: profit));
        final l10n = l10nOf(language);
        expect(n.publicTitle, l10n.dailySummaryTitle, reason: language);
        expect(n.publicTitle, isNot(contains(RegExp(r'[0-9٠-٩]'))));
        // What goes to Android: the public version has no text at all.
        final args = n.toArgs();
        expect(args['publicTitle'], l10n.dailySummaryTitle);
        expect(args.keys.where((k) => k.startsWith('public')), ['publicTitle']);
      }
    });

    test('its own notification, channel and tap — not the debt report\'s',
        () {
      final n = notice('en', theDay());
      expect(n.slot, ReportNoticeSlot.summary);
      final args = n.toArgs();
      expect(args['notificationId'], 4811);
      expect(args['channelId'], 'daily_summary');
      expect(args['tapAction'], 'summary');
      expect(args['channelName'], 'Daily summary');
      // No "Share" / "Open folder" buttons: there is no file.
      expect(n.shareLabel, isNull);
      expect(n.openFolderLabel, isNull);

      // The debt report's own stays what it was.
      const report = ReportNotice(
        channelName: 'c',
        title: 't',
        text: 'x',
        publicTitle: 't',
      );
      expect(report.slot, ReportNoticeSlot.report);
      expect(report.toArgs()['notificationId'], 4810);
      expect(report.toArgs()['channelId'], 'debt_reports');
      expect(report.toArgs()['tapAction'], 'debtors');
      expect(
        ReportNoticeSlot.summary.notificationId,
        isNot(ReportNoticeSlot.report.notificationId),
      );
    });

    test('a summary of an earlier day is told by its date, not "Today"', () {
      // The catch-up of the next morning.
      final next = DateTime(2026, 11, 26, 8);
      expect(
        notice('en', theDay(), now: next).text,
        '2026/11/25: sales 51,300 ل.س, cash 28,300 ل.س',
      );
      expect(
        notice('tr', theDay(), now: next).text,
        startsWith('25.11.2026: satış '),
      );
      expect(
        notice('ar', theDay(), now: next).text,
        startsWith('2026/11/25: المبيعات '),
      );
    });
  });

  group('the shared text', () {
    test('English, everything on', () {
      final text = dailySummaryText(
        l10nOf('en'),
        theDay(profit: profit),
        language: 'en',
        debtOn: true,
        shopName: ' Al-Noor Market ',
      );
      expect(text, '''
Al-Noor Market — Daily summary
2026/11/25

Sales: 69,300 ل.س
Returns: 18,000 ل.س
Net sales: 51,300 ل.س
Invoices: 3
Gross profit: 20,750 ل.س
Margin 50%
Profit covers 96% of sales
Expenses: 41,500 ل.س

Expected cash in drawer: 28,300 ل.س
Cash sales: 48,800 ل.س
Debt payments in cash: 5,000 ل.س
Cash refunds: -24,000 ل.س
Expenses from the drawer: -1,500 ل.س

New debt: 20,500 ل.س
Payments collected: 7,000 ل.س

Top products:
1. Sugar — 43,500 ل.س
2. Tea — 6,000 ل.س
3. Bag — 1,200 ل.س'''
          .trimLeft());
    });

    test('THE ALERTS (app 2.0.4) come last, one line each; a day without '
        'any says nothing', () {
      final summary = DailySummary(
        day: day,
        currency: syp,
        alerts: [
          ActivityAlert(
            kind: ActivityAlertKind.voids,
            day: day,
            newestId: 9,
            at: day,
            count: 3,
            userName: 'Ahmad',
          ),
          ActivityAlert(
            kind: ActivityAlertKind.shortage,
            day: day,
            newestId: 8,
            at: day,
            amountMinor: -5000,
            deviceNo: 1,
            deviceName: 'B · Counter 2',
          ),
        ],
      );
      for (final language in ['en', 'ar', 'tr']) {
        final l10n = l10nOf(language);
        final text = dailySummaryText(
          l10n,
          summary,
          language: language,
          debtOn: false,
        );
        final lines = text.split('\n');
        final at = lines.indexOf('${l10n.actAlertsTitle}:');
        expect(at, greaterThan(0), reason: text);
        final said = lines.sublist(at + 1);
        expect(said, hasLength(2), reason: text);
        expect(said.first, allOf(startsWith('• '), contains('Ahmad')));
        expect(said.last, contains('Counter 2'));
        expect(said.last, isNot(contains('-')));
        expect(
          dailySummaryText(
            l10n,
            theDay(),
            language: language,
            debtOn: false,
          ),
          isNot(contains(l10n.actAlertsTitle)),
        );
      }
      expect(
        dailySummaryText(l10nOf('en'), summary, language: 'en', debtOn: false),
        endsWith('• 3 voids by Ahmad\n'
            '• Cash short by 5,000 ل.س on B · Counter 2'),
      );
    });

    test('without the profit, the ledger and the shop\'s name', () {
      final quiet = DailySummary(
        day: day,
        currency: syp,
        invoiceCount: 1,
        salesBaseMinor: 5000,
        cashSalesBaseMinor: 5000,
        topProducts: [product('Tea', 5000)],
      );
      final text = dailySummaryText(
        l10nOf('en'),
        quiet,
        language: 'en',
        debtOn: false,
      );
      expect(text, '''
Daily summary
2026/11/25

Sales: 5,000 ل.س
Net sales: 5,000 ل.س
Invoices: 1

Expected cash in drawer: 5,000 ل.س
Cash sales: 5,000 ل.س

Top products:
1. Tea — 5,000 ل.س'''
          .trimLeft());
      expect(text, isNot(contains('profit')));
      expect(text, isNot(contains('debt')));
    });

    test('the profit reports on but no cost known: "Cost unknown"', () {
      final text = dailySummaryText(
        l10nOf('en'),
        theDay(profit: const ProfitFigures(netSalesBaseMinor: 42750)),
        language: 'en',
        debtOn: true,
      );
      expect(text, contains('Gross profit: Cost unknown'));
      expect(text, isNot(contains('Margin')));
      expect(text, isNot(contains('covers')));
    });

    test('Turkish: its own words, date and numbers', () {
      final text = dailySummaryText(
        l10nOf('tr'),
        theDay(profit: profit, currency: lira),
        language: 'tr',
        debtOn: true,
        shopName: 'Işık Market',
      );
      final lines = text.split('\n');
      expect(lines[0], 'Işık Market — Günlük özet');
      expect(lines[1], '25.11.2026');
      expect(text, contains('Satış: 693,00 ₺'));
      expect(text, contains('Net satış: 513,00 ₺'));
      expect(text, contains('Brüt kâr: 207,50 ₺'));
      expect(text, contains('Marj %50'));
      expect(text, contains('Kâr, satışların %96 kadarını kapsıyor'));
      expect(text, contains('Kasada beklenen nakit: 283,00 ₺'));
      expect(text, contains('Nakit iadeler: -240,00 ₺'));
      expect(text, contains('Yeni veresiye: 205,00 ₺'));
      expect(text, contains('En çok satanlar:'));
      expect(text, contains('1. Sugar — 435,00 ₺'));
    });

    test('Arabic: its own words; every figure of the day is in it', () {
      final text = dailySummaryText(
        l10nOf('ar'),
        theDay(profit: profit),
        language: 'ar',
        debtOn: true,
        shopName: 'سوق النور',
      );
      final lines = text.split('\n');
      expect(lines[0], 'سوق النور — الملخص اليومي');
      expect(lines[1], '2026/11/25');
      for (final (label, minor) in [
        ('المبيعات', 69300),
        ('المرتجعات', 18000),
        ('صافي المبيعات', 51300),
        ('إجمالي الربح', 20750),
        ('المصاريف', 41500),
        ('النقد المتوقع في الصندوق', 28300),
        ('مبيعات نقدية', 48800),
        ('تحصيل ديون نقداً', 5000),
        ('مبالغ مردودة نقداً', -24000),
        ('مصاريف من الصندوق', -1500),
        ('ديون جديدة', 20500),
        ('المبالغ المحصّلة', 7000),
      ]) {
        expect(lines, contains('$label: ${money(minor, 'ar')}'), reason: label);
      }
      expect(lines, contains('الأكثر مبيعاً:'));
    });

    test('the same lines in the three languages (nothing lost in one)', () {
      final counts = {
        for (final language in ['ar', 'en', 'tr'])
          language: dailySummaryText(
            l10nOf(language),
            theDay(profit: profit),
            language: language,
            debtOn: true,
            shopName: 'X',
          ).split('\n').length,
      };
      expect(counts.values.toSet(), hasLength(1), reason: '$counts');
    });
  });

  group('the lines of the screen and the paper', () {
    test('a part of the cash that is zero is left out', () {
      final s = DailySummary(
        day: day,
        currency: syp,
        invoiceCount: 1,
        salesBaseMinor: 5000,
        cashSalesBaseMinor: 5000,
      );
      final lines =
          SummaryLines(l10nOf('en'), s, language: 'en', debtOn: true);
      expect([for (final l in lines.cashParts) l.label], ['Cash sales']);
      expect(lines.expectedCash.value, '5,000 ل.س');
      // The ledger is on: its two lines are there even with nothing in them.
      expect([for (final l in lines.debts) l.label],
          ['New debt', 'Payments collected']);
      expect(
        SummaryLines(l10nOf('en'), s, language: 'en', debtOn: false).debts,
        isEmpty,
      );
      expect(lines.margin, isNull);
      expect(lines.coverage, isNull);
    });

    test('a profit that covers every sale says nothing about coverage', () {
      const full = ProfitFigures(
        netSalesBaseMinor: 10000,
        coveredNetBaseMinor: 10000,
        cogsBaseMinor: 7500,
      );
      final lines = SummaryLines(
        l10nOf('en'),
        theDay(profit: full),
        language: 'en',
        debtOn: true,
      );
      expect(lines.margin, 'Margin 25%');
      expect(lines.coverage, isNull);
    });
  });

  group('the day a run summarizes', () {
    const utc = Duration.zero;
    const tenPm = 22 * 60;
    DateTime at(int d, int h, [int m = 0]) => DateTime.utc(2026, 11, d, h, m);

    test('the run of the chosen time tells today', () {
      expect(summaryDayFor(at(25, 22), tenPm, utcOffset: utc),
          DateTime(2026, 11, 25));
      expect(summaryDayFor(at(25, 22, 30), tenPm, utcOffset: utc),
          DateTime(2026, 11, 25));
    });

    test('a run a few minutes early is still tonight\'s', () {
      expect(summaryDayFor(at(25, 21, 50), tenPm, utcOffset: utc),
          DateTime(2026, 11, 25));
      // Further away than the tolerance: last night's.
      expect(summaryDayFor(at(25, 21, 30), tenPm, utcOffset: utc),
          DateTime(2026, 11, 24));
    });

    test('a run held back past midnight, and the catch-up of the morning, '
        'tell the day that was due', () {
      expect(summaryDayFor(at(26, 0, 20), tenPm, utcOffset: utc),
          DateTime(2026, 11, 25));
      expect(summaryDayFor(at(26, 8), tenPm, utcOffset: utc),
          DateTime(2026, 11, 25));
    });

    test('a time early in the day: that day from then on', () {
      const sixAm = 6 * 60;
      expect(summaryDayFor(at(26, 6), sixAm, utcOffset: utc),
          DateTime(2026, 11, 26));
      expect(summaryDayFor(at(26, 5), sixAm, utcOffset: utc),
          DateTime(2026, 11, 25));
    });

    test('the shop\'s own clock decides, not UTC', () {
      // 20:30 UTC is 23:30 in a shop three hours ahead.
      const ahead = Duration(hours: 3);
      expect(summaryDayFor(at(25, 20, 30), tenPm, utcOffset: ahead),
          DateTime(2026, 11, 25));
      // 22:30 UTC is 01:30 of the 26th there: the 25th was due.
      expect(summaryDayFor(at(25, 22, 30), tenPm, utcOffset: ahead),
          DateTime(2026, 11, 25));
      // 18:30 UTC is 21:30 there: tonight's is not due yet.
      expect(summaryDayFor(at(25, 18, 30), tenPm, utcOffset: ahead),
          DateTime(2026, 11, 24));
    });

    test('with the machine\'s own zone', () {
      expect(summaryDayFor(DateTime(2026, 11, 25, 22, 5), tenPm),
          DateTime(2026, 11, 25));
      expect(summaryDayFor(DateTime(2026, 11, 26, 9), tenPm),
          DateTime(2026, 11, 25));
    });
  });

  group('the setting', () {
    test('is off until the owner turns it on', () {
      final s = DailySummarySettings.fromMap(const {});
      expect(s.enabled, isFalse);
      expect(s.enabledAt, isNull);
      expect(SettingsKeys.defaults[SettingsKeys.dailySummaryEnabled], '0');
    });

    test('is stored and read back', () {
      final on = DailySummarySettings(
        enabled: true,
        enabledAt: DateTime.utc(2026, 11, 25, 9),
      );
      final map = on.toMap();
      expect(map[SettingsKeys.dailySummaryEnabled], '1');
      final back = DailySummarySettings.fromMap(map);
      expect(back.enabled, isTrue);
      expect(back.enabledAt, DateTime.utc(2026, 11, 25, 9));
      // Off keeps when it was last turned on.
      final off = DailySummarySettings.fromMap(
        back.copyWith(enabled: false).toMap(),
      );
      expect(off.enabled, isFalse);
      expect(off.enabledAt, DateTime.utc(2026, 11, 25, 9));
    });
  });
}
