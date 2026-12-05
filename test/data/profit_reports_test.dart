import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/utils/date_ranges.dart';
import 'package:souqi/data/repositories/profit_repository.dart';
import 'package:souqi/domain/models/profit.dart';
import 'package:souqi/features/profit/profit_providers.dart';
import 'package:souqi/features/stats/stats_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';
import 'profit_test_kit.dart';

/// THE PROFIT REPORTS against a month worked out by hand (the table in
/// profit_test_kit.dart): the headline with its net profit, the days, the
/// kinds, the tables of products and customers in each order, the list of
/// what was sold below cost, the months of the chart — and archived days,
/// which stay in every figure and are marked.
///
/// The math of one line (snapshots, discounts, tax, currencies) is tested
/// where it lives: profit_math_test.dart and cost_snapshot_test.dart.
void main() {
  setUpAll(sqfliteFfiInit);

  late TestShop shop;
  late ProviderContainer container;

  setUp(() async {
    shop = await TestShop.open();
    FeatureGate.switchOn([Feature.profit]);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(shop.database),
        profitClockProvider.overrideWithValue(() => ProfitScenario.today),
      ],
    );
  });

  tearDown(() async {
    // The reports follow the statistics: let those finish before the
    // database goes.
    await container.read(statsReportProvider.future);
    container.dispose();
    FeatureGate.reset();
    await shop.close();
  });

  /// Reads an auto-dispose report to its end.
  Future<T> load<T>(ProviderListenable<Future<T>> provider) async {
    final subscription = container.listen(provider, (_, _) {});
    try {
      return await subscription.read();
    } finally {
      subscription.close();
    }
  }

  void show((DateTime, DateTime) period) => container
      .read(statsPeriodProvider.notifier)
      .setCustomRange(period.$1, period.$2);

  ProfitFigures figures(int net, int covered, int cogs) => ProfitFigures(
        netSalesBaseMinor: net,
        coveredNetBaseMinor: covered,
        cogsBaseMinor: cogs,
      );

  group('the pieces a period is told in', () {
    test('up to 31 days: day by day, each a calendar day', () {
      final month = profitBuckets(
        DateRange(DateTime(2026, 12), DateTime(2027)),
      );
      expect(month.monthly, isFalse);
      expect(month.ranges, hasLength(31));
      expect(month.ranges.first,
          DateRange(DateTime(2026, 12), DateTime(2026, 12, 2)));
      expect(month.ranges.last,
          DateRange(DateTime(2026, 12, 31), DateTime(2027)));

      final today = profitBuckets(
        DateRange(DateTime(2026, 12, 5), DateTime(2026, 12, 6)),
      );
      expect(today.ranges, [
        DateRange(DateTime(2026, 12, 5), DateTime(2026, 12, 6)),
      ]);
    });

    test('longer: month by month, the first and the last cut to the period',
        () {
      final pieces = profitBuckets(
        DateRange(DateTime(2026, 11, 15), DateTime(2027, 1, 11)),
      );
      expect(pieces.monthly, isTrue);
      expect(pieces.ranges, [
        DateRange(DateTime(2026, 11, 15), DateTime(2026, 12)),
        DateRange(DateTime(2026, 12), DateTime(2027)),
        DateRange(DateTime(2027), DateTime(2027, 1, 11)),
      ]);
      // 32 days is the first length told by month.
      expect(
        profitBuckets(DateRange(DateTime(2026, 12), DateTime(2027, 1, 2)))
            .monthly,
        isTrue,
      );
    });

    test('the months of the chart: twelve, ending with this one, across a '
        'new year', () {
      final months = lastMonths(DateTime(2027, 2, 14));
      expect(months, hasLength(12));
      expect(months.first, DateRange(DateTime(2026, 3), DateTime(2026, 4)));
      expect(months[9], DateRange(DateTime(2026, 12), DateTime(2027)));
      expect(months.last, DateRange(DateTime(2027, 2), DateTime(2027, 3)));
    });
  });

  group('the report of a month', () {
    test('the headline: net sales, cost, gross profit, margin, coverage, '
        'expenses — and net profit = gross profit − expenses', () async {
      await ProfitScenario.seed(shop);
      show(ProfitScenario.november);
      final report = await load(profitReportProvider.future);

      expect(report.baseCurrency.code, 'SYP');
      expect(report.figures, figures(51000, 50000, 43500));
      expect(report.figures.grossProfitBaseMinor, 6500);
      expect(report.figures.marginBp, 1300);
      // 50,000 of 51,000: the bag has no cost.
      expect(report.figures.coverageBp, 9804);
      expect(report.figures.isFullyCovered, isFalse);
      expect(report.figures.includesArchived, isFalse);
      expect(report.expenses.totalBaseMinor, 3000);
      expect(report.expenses.count, 1);
      expect(report.netProfitBaseMinor, 3500);
    });

    test('day by day: only the days something happened on, a return on the '
        'day of the return', () async {
      await ProfitScenario.seed(shop);
      show(ProfitScenario.november);
      final report = await load(profitReportProvider.future);

      expect(report.monthlyBuckets, isFalse);
      expect(
        {
          for (final bucket in report.buckets)
            bucket.range.from: bucket.figures,
        },
        {
          DateTime(2026, 11, 10): figures(24000, 23000, 19500),
          DateTime(2026, 11, 12): figures(35000, 35000, 30000),
          // The kilo that came back: it takes its sale and its cost with it.
          DateTime(2026, 11, 15): figures(-8000, -8000, -6000),
        },
      );
      expect(report.buckets[2].figures.grossProfitBaseMinor, -2000);
    });

    test('a long period is told month by month', () async {
      await ProfitScenario.seed(shop);
      show((DateTime(2026, 10), DateTime(2026, 11, 30)));
      final report = await load(profitReportProvider.future);

      expect(report.monthlyBuckets, isTrue);
      expect(
        {
          for (final bucket in report.buckets)
            bucket.range.from: bucket.figures.grossProfitBaseMinor,
        },
        {DateTime(2026, 10): 2000, DateTime(2026, 11): 6500},
      );
      expect(report.figures.grossProfitBaseMinor, 8500);
      expect(report.expenses.totalBaseMinor, 5500);
      expect(report.netProfitBaseMinor, 3000);
    });

    test('by kind — what stands in for categories — and the most '
        'profitable products', () async {
      await ProfitScenario.seed(shop);
      show(ProfitScenario.november);
      final report = await load(profitReportProvider.future);

      expect(
        {for (final row in report.byKind) row.groupKey: row.figures},
        {
          'SERVICE': figures(35000, 35000, 30000),
          'GOODS': figures(16000, 15000, 13500),
        },
      );
      // Only what has a cost, the biggest profit first — a loss last.
      expect(
        [
          for (final row in report.mostProfitable)
            (row.name, row.figures.grossProfitBaseMinor),
        ],
        [('ADSL', 5000), ('Sugar', 2000), ('Tea', -500)],
      );
    });

    test('a month nothing was sold in: all zero, and nothing to list',
        () async {
      await ProfitScenario.seed(shop);
      show((DateTime(2026, 8), DateTime(2026, 8, 31)));
      final report = await load(profitReportProvider.future);
      expect(report.figures, ProfitFigures.zero);
      expect(report.figures.hasCost, isFalse);
      expect(report.netProfitBaseMinor, 0);
      expect(report.buckets, isEmpty);
      expect(report.byKind, isEmpty);
      expect(report.mostProfitable, isEmpty);
    });
  });

  group('the tables', () {
    Future<List<String>> products(ProfitRanking ranking) async {
      container.read(profitRankingProvider.notifier).set(ranking);
      return [
        for (final row in await load(profitProductsProvider.future)) row.name,
      ];
    }

    test('products by profit, by margin and by sales; "cost unknown" is a '
        'row too, and never ranked as a profit of zero', () async {
      await ProfitScenario.seed(shop);
      show(ProfitScenario.november);
      // Keeps the order chosen between the reads below.
      final keep = container.listen(profitRankingProvider, (_, _) {});
      addTearDown(keep.close);

      final rows = await load(profitProductsProvider.future);
      expect([for (final row in rows) row.name],
          ['ADSL', 'Sugar', 'Tea', 'Bag']);
      final byName = {for (final row in rows) row.name: row};
      expect(byName['Sugar']!.figures, figures(8000, 8000, 6000));
      expect(byName['Sugar']!.qtyThousandths, 1000,
          reason: '2 kg sold, 1 kg returned');
      expect(byName['Tea']!.figures, figures(7000, 7000, 7500));
      expect(byName['Tea']!.figures.grossProfitBaseMinor, -500);
      // The bag: sold, in the sales, and without a profit of any kind.
      expect(byName['Bag']!.figures, figures(1000, 0, 0));
      expect(byName['Bag']!.figures.hasCost, isFalse);
      expect(byName['Bag']!.entityId, isNull);
      expect(byName['ADSL']!.entityId, shop.packageId);

      // Sugar 25 %, ADSL 14.3 %, tea −7.1 %.
      expect(await products(ProfitRanking.margin),
          ['Sugar', 'ADSL', 'Tea', 'Bag']);
      expect(await products(ProfitRanking.sales),
          ['ADSL', 'Sugar', 'Tea', 'Bag']);
      expect(await products(ProfitRanking.profit),
          ['ADSL', 'Sugar', 'Tea', 'Bag']);
    });

    test('customers: the invoices with a customer on them, net of what he '
        'returned', () async {
      await ProfitScenario.seed(shop);
      show(ProfitScenario.november);
      final rows = await load(profitCustomersProvider.future);
      expect(rows, hasLength(1));
      expect(rows.single.name, 'Ahmad');
      expect(rows.single.entityId, shop.ahmad);
      // A and C, less the kilo of sugar.
      expect(rows.single.figures, figures(46000, 46000, 38500));
      expect(rows.single.figures.grossProfitBaseMinor, 7500);
    });

    test('sold below cost: the line that earned less than it cost, with '
        'its invoice — gone once it came back whole', () async {
      final scenario = await ProfitScenario.seed(shop);
      show(ProfitScenario.november);
      final lines = await load(profitBelowCostProvider.future);
      expect(lines, hasLength(1));
      final line = lines.single;
      expect(line.productName, 'Tea');
      expect(line.invoiceId, scenario.b.id);
      expect(line.invoiceNo, scenario.b.invoiceNo);
      expect(line.soldAt, DateTime(2026, 11, 10, 15));
      expect(line.qtyThousandths, 2000);
      expect(line.netBaseMinor, 4000);
      expect(line.costBaseMinor, 5000);
      expect(line.lossBaseMinor, 1000);

      // Both come back: the line is no longer something sold.
      await shop.corrections.saveReturn(
        returnOfLine(scenario.b, 0, 2000),
        now: DateTime(2026, 11, 16),
      );
      container.invalidate(statsReportProvider);
      await container.pump();
      expect(await load(profitBelowCostProvider.future), isEmpty);
    });
  });

  group('the statistics screen', () {
    test('the gross profit of the period on screen; nothing is read while '
        'the reports are off', () async {
      await ProfitScenario.seed(shop);
      show(ProfitScenario.november);
      expect(await load(periodProfitProvider.future),
          figures(51000, 50000, 43500));

      FeatureGate.reset();
      container
        ..invalidate(periodProfitProvider)
        ..invalidate(netProfitMonthsProvider);
      expect(await load(periodProfitProvider.future), isNull);
      expect(await load(netProfitMonthsProvider.future), isEmpty);
    });

    test('net profit month by month: twelve months ending with this one, a '
        'month that lost money is negative', () async {
      await ProfitScenario.seed(shop);
      final months = await load(netProfitMonthsProvider.future);
      expect(months, hasLength(12));
      expect(months.first.month, DateTime(2025, 12));
      expect(months.last.month, DateTime(2026, 11));

      final november = months.last;
      expect(november.figures.grossProfitBaseMinor, 6500);
      expect(november.expensesBaseMinor, 3000);
      expect(november.netBaseMinor, 3500);

      final october = months[10];
      expect(october.month, DateTime(2026, 10));
      expect(october.figures.grossProfitBaseMinor, 2000);
      expect(october.expensesBaseMinor, 2500);
      expect(october.netBaseMinor, -500);

      for (final month in months.take(10)) {
        expect(month.isEmpty, isTrue, reason: '${month.month}');
        expect(month.netBaseMinor, 0);
      }
    });

    test('a sale refreshes the reports with the statistics', () async {
      await ProfitScenario.seed(shop);
      show(ProfitScenario.november);
      final keep = container.listen(periodProfitProvider, (_, _) {});
      addTearDown(keep.close);
      expect((await container.read(periodProfitProvider.future))!
          .grossProfitBaseMinor, 6500);
      // The statistics screen is on screen, loaded.
      await container.read(statsReportProvider.future);

      await shop.sell([shop.sugar()], at: DateTime(2026, 11, 20, 9));
      // What the sale screen does when a sale is saved.
      container.invalidate(statsReportProvider);
      await container.pump();
      expect((await container.read(periodProfitProvider.future))!
          .grossProfitBaseMinor, 8500);
    });
  });

  group('archived days', () {
    test('stay in the figures of their period, and the figures say so',
        () async {
      await ProfitScenario.seed(shop);
      await ProfitScenario.archiveSeptember(shop);
      show((DateTime(2026, 9), DateTime(2026, 9, 30)));

      final report = await load(profitReportProvider.future);
      expect(report.figures, figures(95000, 85000, 57000));
      expect(report.figures.grossProfitBaseMinor, 28000);
      expect(report.figures.includesArchived, isTrue);
      // The day is a row of the report like any other.
      expect(report.buckets.single.range.from, DateTime(2026, 9, 14));
      expect(report.buckets.single.figures.includesArchived, isTrue);
      // What only the removed invoices knew is not made up.
      expect(report.byKind, isEmpty);
      expect(report.mostProfitable, isEmpty);

      // The sales statistics count them too, marked.
      final stats = await container.read(statsReportProvider.future);
      expect(stats.current.includesArchived, isTrue);
      expect(stats.current.invoiceCount, 4);
      expect(stats.current.totalBaseMinor, 100000);
      expect(stats.current.returnsBaseMinor, 5000);
      expect(stats.current.netBaseMinor, 95000);

      // …and the month of the chart.
      final months = await load(netProfitMonthsProvider.future);
      final september = months[9];
      expect(september.month, DateTime(2026, 9));
      expect(september.netBaseMinor, 28000);
      expect(september.figures.includesArchived, isTrue);
    });

    test('a period without archived days is not marked', () async {
      await ProfitScenario.seed(shop);
      await ProfitScenario.archiveSeptember(shop);
      show(ProfitScenario.november);
      final report = await load(profitReportProvider.future);
      expect(report.figures.includesArchived, isFalse);
      expect(report.figures, figures(51000, 50000, 43500));
      final stats = await container.read(statsReportProvider.future);
      expect(stats.current.includesArchived, isFalse);
    });
  });

  group('the profit of one invoice', () {
    test('as it stands: net of what came back; lines without a cost are '
        'counted; a voided invoice made nothing', () async {
      final scenario = await ProfitScenario.seed(shop);

      // A: 19,000 at a cost of 14,500, less the kilo of sugar.
      final a = await load(invoiceProfitProvider(scenario.a.id!).future);
      expect(a.hasSnapshots, isTrue);
      expect(a.figures, figures(11000, 11000, 8500));
      expect(a.figures.grossProfitBaseMinor, 2500);
      expect(a.unknownCostLines, 0);

      // B: the tea lost 1,000; the bag is not in the profit.
      final b = await load(invoiceProfitProvider(scenario.b.id!).future);
      expect(b.figures, figures(5000, 4000, 5000));
      expect(b.figures.grossProfitBaseMinor, -1000);
      expect(b.lineCount, 2);
      expect(b.unknownCostLines, 1);

      await shop.corrections.voidInvoice(scenario.c.id!, reason: 'mistake');
      final c = await load(invoiceProfitProvider(scenario.c.id!).future);
      expect(c.figures, ProfitFigures.zero);
    });
  });
}
