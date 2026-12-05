import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/vouchers/code_import.dart';
import 'package:souqi/data/repositories/archive_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/data/repositories/profit_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/domain/models/profit.dart';
import 'package:souqi/domain/models/tax.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';
import 'db_test_utils.dart';

/// COST SNAPSHOTS AND PROFIT (app 1.2.0, schema version 12) through the
/// REAL sale, return and void — `InvoiceRepository.save`,
/// `InvoiceCorrectionRepository.saveReturn` / `voidInvoice` — against
/// figures worked out by hand.
///
/// The shop of these tests ([TestShop]): sugar and tea (goods), a card sold
/// from code stock, an ADSL package (service), the customer Ahmad, the
/// pound as base and dollars at 13,000. Sales are dated 25 November 2026.
void main() {
  setUpAll(sqfliteFfiInit);

  late TestShop shop;
  late ProfitRepository profit;
  setUp(() async {
    shop = await TestShop.open();
    profit = ProfitRepository(shop.db);
  });
  tearDown(() async {
    FeatureGate.reset();
    await shop.close();
  });

  final november = (from: DateTime(2026, 11), to: DateTime(2026, 12));
  final december = (from: DateTime(2026, 12), to: DateTime(2027));

  Future<void> setCost(int productId, int? minor, [String? currency = 'SYP']) =>
      shop.db.update(
        'products',
        {
          'cost_minor': minor,
          'cost_currency_code': minor == null ? null : currency,
        },
        where: 'id = ?',
        whereArgs: [productId],
      );

  Future<List<Map<String, Object?>>> itemRows(Invoice invoice) => shop.db.query(
        'invoice_items',
        where: 'invoice_id = ?',
        whereArgs: [invoice.id],
        orderBy: 'sort_order, id',
      );

  Future<Invoice> reread(Invoice invoice) async =>
      (await ArchiveRepository(shop.db).getById(invoice.id!))!;

  Future<InvoiceReturn> giveBack(
    Invoice invoice,
    Map<int, int> quantities, {
    DateTime? at,
    Map<int, Map<int, CodeDisposal>> codes = const {},
  }) =>
      shop.corrections.saveReturn(
        ReturnDraft(
          invoiceId: invoice.id!,
          method: RefundMethod.cash,
          lines: [
            for (final entry in quantities.entries)
              ReturnLineRequest(
                invoiceItemId: invoice.items[entry.key].id!,
                qtyThousandths: entry.value,
                codes: codes[entry.key] ?? const {},
              ),
          ],
        ),
        now: at ?? DateTime(2026, 11, 27, 16, 30),
      );

  Future<List<Map<String, Object?>>> returnItemRows() =>
      shop.db.query('invoice_return_items', orderBy: 'id');

  Future<ProfitFigures> figures([
    ({DateTime from, DateTime to})? period,
  ]) =>
      profit.summary(
        from: (period ?? november).from,
        to: (period ?? november).to,
      );

  /// The lines of an invoice add up to its total without the tax.
  Future<void> expectLinesAddUp(Invoice invoice) async {
    final row = (await shop.db.query(
      'invoices',
      where: 'id = ?',
      whereArgs: [invoice.id],
    ))
        .single;
    final nets = [
      for (final item in await itemRows(invoice)) item['net_base_minor'] as int,
    ];
    expect(
      nets.fold<int>(0, (a, b) => a + b),
      (row['total_base_minor'] as int) - (row['tax_base_minor'] as int),
      reason: 'the lines of invoice ${invoice.invoiceNo}: $nets',
    );
  }

  group('the cost snapshot of a sale', () {
    test('a line keeps the cost of its product, its currency and that '
        'day\'s rate — whether or not the shop uses the profit reports',
        () async {
      // The shop's own switch is off (the default): the snapshot is taken
      // all the same, so the day the owner switches the reports on, the
      // sales made since version 1.2.0 are in them.
      expect(featureOn(Feature.profit), isFalse);
      await setCost(shop.sugarId, 6000);
      final invoice = await shop.sell([shop.sugar(qty: 2000)]);

      final row = (await itemRows(invoice)).single;
      expect(row['cost_unit_minor'], 6000);
      expect(row['cost_currency_code'], 'SYP');
      expect(row['cost_rate_num'], 1);
      expect(row['cost_rate_den'], 1);
      expect(row['cost_basis'], 'UNIT');
      // 2 kg at 6,000.
      expect(row['cost_base_minor'], 12000);
      // 2 kg at 8,000.
      expect(row['net_base_minor'], 16000);

      // What the save returns and what is read back agree.
      for (final item in [
        invoice.items.single,
        (await reread(invoice)).items.single,
      ]) {
        expect(item.cost!.unitMinor, 6000);
        expect(item.cost!.basis, CostBasis.unit);
        expect(item.cost!.baseMinor, 12000);
        expect(item.netBaseMinor, 16000);
        expect(item.profitBaseMinor, 4000);
      }
    });

    test('is FROZEN: a cost changed later rewrites no sale', () async {
      await setCost(shop.sugarId, 6000);
      final before = await shop.sell([shop.sugar(qty: 2000)]);
      await setCost(shop.sugarId, 7500);
      final after = await shop.sell([shop.sugar(qty: 2000)]);

      expect((await itemRows(before)).single['cost_base_minor'], 12000);
      expect((await itemRows(after)).single['cost_base_minor'], 15000);
      // 32,000 sold, 27,000 of cost.
      expect(
        await figures(),
        const ProfitFigures(
          netSalesBaseMinor: 32000,
          coveredNetBaseMinor: 32000,
          cogsBaseMinor: 27000,
        ),
      );
      // The cost removed altogether: the old sales still know theirs.
      await setCost(shop.sugarId, null);
      expect((await figures()).cogsBaseMinor, 27000);
    });

    test('a price the seller lowered is what the line earned', () async {
      await setCost(shop.sugarId, 6000);
      // List 8,000; sold at 7,000 and at 5,000 (below its cost).
      final invoice = await shop.sell([
        shop.sugar(qty: 2000, price: 7000),
        shop.sugar(qty: 1000, price: 5000),
      ]);
      final rows = await itemRows(invoice);
      expect(rows[0]['net_base_minor'], 14000);
      expect(rows[0]['cost_base_minor'], 12000);
      expect(rows[1]['net_base_minor'], 5000);
      expect(rows[1]['cost_base_minor'], 6000);
      final f = await figures();
      expect(f.grossProfitBaseMinor, 2000 - 1000);
      expect(f.marginBp, ratioBp(1000, 19000));
    });

    test('no cost, a typed item, a product made by the sale: unknown — '
        'NULL, never zero', () async {
      await setCost(shop.sugarId, 6000);
      final invoice = await shop.sell([
        shop.sugar(),
        shop.tea(), // a product without a cost
        const CartLine(
          name: 'Quick item',
          unitPriceMinor: 1000,
          priceCurrencyCode: 'SYP',
          qtyThousandths: 1000,
        ),
        const CartLine(
          name: 'New product',
          unitPriceMinor: 2000,
          priceCurrencyCode: 'SYP',
          qtyThousandths: 1000,
          saveAsProduct: true,
        ),
      ]);
      final rows = await itemRows(invoice);
      expect(rows[0]['cost_base_minor'], 6000);
      for (final row in rows.skip(1)) {
        for (final column in [
          'cost_unit_minor',
          'cost_currency_code',
          'cost_rate_num',
          'cost_rate_den',
          'cost_basis',
          'cost_base_minor',
        ]) {
          expect(row[column], isNull, reason: '${row['product_name']}.$column');
        }
        // What it earned is known all the same.
        expect(row['net_base_minor'], isNotNull);
      }
      expect(rows[3]['product_id'], isNotNull, reason: 'the product was made');
      expect(invoice.items[1].cost, isNull);
      expect(invoice.items[1].profitBaseMinor, isNull);
      await expectLinesAddUp(invoice);

      // COVERAGE, by hand: 8,000 of 8,000 + 3,000 + 1,000 + 2,000 = 14,000
      // → 57.14 %.
      final f = await figures();
      expect(f.netSalesBaseMinor, 14000);
      expect(f.coveredNetBaseMinor, 8000);
      expect(f.cogsBaseMinor, 6000);
      expect(f.grossProfitBaseMinor, 2000);
      expect(f.coverageBp, 5714);
      expect(f.isFullyCovered, isFalse);
    });

    test('"profit covers 87 % of sales"', () async {
      await setCost(shop.sugarId, 5000);
      await shop.sell([
        shop.sugar(price: 8700),
        shop.tea(price: 1300),
      ]);
      final f = await figures();
      expect(f.coverageBp, 8700);
      expect(f.grossProfitBaseMinor, 3700);
      // Margin on what is covered: 3,700 ÷ 8,700 = 42.53 %.
      expect(f.marginBp, 4253);
    });

    test('a cost of zero is a cost: covered, and all of it profit', () async {
      await setCost(shop.sugarId, 0);
      await shop.sell([shop.sugar()]);
      final f = await figures();
      expect(f.coverageBp, 10000);
      expect(f.cogsBaseMinor, 0);
      expect(f.grossProfitBaseMinor, 8000);
    });
  });

  group('discounts', () {
    test('the invoice discount comes off each line pro rata', () async {
      await setCost(shop.sugarId, 6000);
      await setCost(shop.teaId, 2000);
      // 16,000 + 3,000 = 19,000, less 10 % = 17,100.
      final invoice = await shop.sell(
        [shop.sugar(qty: 2000), shop.tea()],
        discount: const Discount.percent(1000),
      );
      expect(invoice.totalMinor, 17100);
      final rows = await itemRows(invoice);
      expect(rows[0]['net_base_minor'], 14400);
      expect(rows[1]['net_base_minor'], 2700);
      await expectLinesAddUp(invoice);

      // Profit = 17,100 − (12,000 + 2,000).
      final f = await figures();
      expect(f.netSalesBaseMinor, 17100);
      expect(f.grossProfitBaseMinor, 3100);
      expect(f.isFullyCovered, isTrue);
    });

    test('a fixed discount that does not divide: the lines still add up',
        () async {
      await setCost(shop.sugarId, 6000);
      await setCost(shop.teaId, 2000);
      // 8,000 + 3,000 + 3,000 = 14,000, less 1,000 = 13,000. (The third
      // line is sugar at another price: the cart keeps it a line of its own.)
      final invoice = await shop.sell(
        [shop.sugar(), shop.tea(), shop.sugar(price: 3000)],
        discount: const Discount.amount(1000),
      );
      final rows = await itemRows(invoice);
      // 8/14 of 13,000 = 7,428.57 → 7,429; 11/14 = 10,214.29 → 10,214.
      expect(
        [for (final row in rows) row['net_base_minor']],
        [7429, 10214 - 7429, 13000 - 10214],
      );
      await expectLinesAddUp(invoice);
      // Cost: 6,000 + 2,000 + 6,000.
      expect((await figures()).grossProfitBaseMinor, 13000 - 14000);
    });

    test('a 100 % discount: nothing earned, the cost is still a cost',
        () async {
      await setCost(shop.sugarId, 6000);
      final invoice = await shop.sell(
        [shop.sugar()],
        discount: const Discount.percent(10000),
      );
      expect((await itemRows(invoice)).single['net_base_minor'], 0);
      final f = await figures();
      expect(f.netSalesBaseMinor, 0);
      expect(f.grossProfitBaseMinor, -6000);
    });
  });

  group('returns and void', () {
    test('a return takes back its share of the cost and of the revenue; in '
        'parts they add up to exactly the line', () async {
      await setCost(shop.sugarId, 6000);
      // 3 kg at 8,000 less 1,000: 23,000 earned, 18,000 of cost.
      final invoice = await shop.sell(
        [shop.sugar(qty: 3000)],
        discount: const Discount.amount(1000),
      );
      expect((await itemRows(invoice)).single['net_base_minor'], 23000);

      await giveBack(invoice, {0: 1000});
      // A third of 23,000 = 7,666.67 → 7,667; a third of 18,000.
      var rows = await returnItemRows();
      expect(rows.last['net_base_minor'], 7667);
      expect(rows.last['cost_base_minor'], 6000);
      var f = await figures();
      expect(f.coveredNetBaseMinor, 23000 - 7667);
      expect(f.cogsBaseMinor, 12000);

      await giveBack(invoice, {0: 1000});
      // Two thirds = 15,333.33 → 15,333, less the 7,667 already given.
      rows = await returnItemRows();
      expect(rows.last['net_base_minor'], 7666);
      expect(rows.last['cost_base_minor'], 6000);

      await giveBack(invoice, {0: 1000});
      rows = await returnItemRows();
      expect(rows.last['net_base_minor'], 7667);
      expect(rows.last['cost_base_minor'], 6000);

      // Everything came back: nothing sold, nothing earned, no cost.
      expect(
        [for (final row in rows) row['net_base_minor'] as int]
            .fold<int>(0, (a, b) => a + b),
        23000,
      );
      f = await figures();
      expect(f.netSalesBaseMinor, 0);
      expect(f.coveredNetBaseMinor, 0);
      expect(f.cogsBaseMinor, 0);
      expect(f.grossProfitBaseMinor, 0);
      final ofInvoice = await profit.ofInvoice(invoice.id!);
      expect(ofInvoice.figures, ProfitFigures.zero);
      expect(ofInvoice.hasSnapshots, isTrue);
    });

    test('a return counts on the day of the RETURN', () async {
      await setCost(shop.sugarId, 6000);
      final invoice = await shop.sell([shop.sugar(qty: 2000)]);
      await giveBack(invoice, {0: 1000}, at: DateTime(2026, 12, 2, 10));

      // November: the whole sale. December: what came back.
      expect(
        await figures(november),
        const ProfitFigures(
          netSalesBaseMinor: 16000,
          coveredNetBaseMinor: 16000,
          cogsBaseMinor: 12000,
        ),
      );
      expect(
        await figures(december),
        const ProfitFigures(
          netSalesBaseMinor: -8000,
          coveredNetBaseMinor: -8000,
          cogsBaseMinor: -6000,
        ),
      );
      expect((await figures(december)).grossProfitBaseMinor, -2000);
      // The two months together: one kilo sold.
      final both = await figures((from: november.from, to: december.to));
      expect(both.grossProfitBaseMinor, 2000);
      // The invoice itself, whenever its returns were.
      final ofInvoice = await profit.ofInvoice(invoice.id!);
      expect(ofInvoice.figures.netSalesBaseMinor, 8000);
      expect(ofInvoice.figures.cogsBaseMinor, 6000);
      expect(ofInvoice.figures.grossProfitBaseMinor, 2000);
    });

    test('a line without a cost returns no cost', () async {
      await setCost(shop.sugarId, 6000);
      final invoice = await shop.sell([shop.sugar(), shop.tea(qty: 2000)]);
      await giveBack(invoice, {1: 1000});
      final row = (await returnItemRows()).single;
      expect(row['cost_base_minor'], isNull);
      expect(row['net_base_minor'], 3000);
      final f = await figures();
      // 8,000 + 6,000 − 3,000.
      expect(f.netSalesBaseMinor, 11000);
      expect(f.coveredNetBaseMinor, 8000);
      expect(f.cogsBaseMinor, 6000);
    });

    test('a voided invoice counts nowhere', () async {
      await setCost(shop.sugarId, 6000);
      final kept = await shop.sell([shop.sugar()]);
      final voided = await shop.sell([shop.sugar(qty: 5000, price: 1000)]);
      await shop.corrections.voidInvoice(voided.id!, reason: 'wrong customer');

      expect(
        await figures(),
        const ProfitFigures(
          netSalesBaseMinor: 8000,
          coveredNetBaseMinor: 8000,
          cogsBaseMinor: 6000,
        ),
      );
      // Not in the tables, not in "sold below cost" (5 kg at 1,000 was).
      final products = await profit.byProduct(
        from: november.from,
        to: november.to,
      );
      expect(products.single.figures.netSalesBaseMinor, 8000);
      expect(products.single.lineCount, 1);
      expect(
        await profit.belowCost(from: november.from, to: november.to),
        isEmpty,
      );
      expect((await profit.ofInvoice(voided.id!)).figures, ProfitFigures.zero);
      expect(
        (await profit.ofInvoice(kept.id!)).figures.grossProfitBaseMinor,
        2000,
      );
      // The snapshot itself is still on the voided invoice's line.
      expect((await itemRows(voided)).single['cost_base_minor'], 30000);
    });
  });

  group('KDV / VAT', () {
    const included = TaxConfig(enabled: true, defaultRateBp: 2000);
    const excluded =
        TaxConfig(enabled: true, pricesIncludeTax: false, defaultRateBp: 2000);

    CartLine sugar({int qty = 1000, int? rate}) => CartLine(
          productId: shop.sugarId,
          name: 'Sugar',
          unitName: 'kg',
          unitPriceMinor: 12000,
          priceCurrencyCode: 'SYP',
          qtyThousandths: qty,
          taxRateBp: rate,
        );

    CartLine tea({int? rate = 1000}) => CartLine(
          productId: shop.teaId,
          name: 'Tea',
          unitPriceMinor: 5500,
          priceCurrencyCode: 'SYP',
          qtyThousandths: 1000,
          taxRateBp: rate,
        );

    test('prices INCLUDE the tax: the tax is not the shop\'s', () async {
      await setCost(shop.sugarId, 8000);
      await setCost(shop.teaId, 4000);
      // 12,000 with 20 % in it and 5,500 with 10 %: 10,000 + 5,000.
      final invoice = await shop.sell([sugar(), tea()], tax: included);
      expect(invoice.totalMinor, 17500);
      expect(invoice.taxBaseMinor, 2500);
      final rows = await itemRows(invoice);
      expect(rows[0]['net_base_minor'], 10000);
      expect(rows[1]['net_base_minor'], 5000);
      await expectLinesAddUp(invoice);

      final f = await figures();
      expect(f.netSalesBaseMinor, 15000);
      expect(f.cogsBaseMinor, 12000);
      expect(f.grossProfitBaseMinor, 3000);
      expect(f.isFullyCovered, isTrue);
    });

    test('prices EXCLUDE the tax: the price is what the shop earns',
        () async {
      await setCost(shop.sugarId, 8000);
      // 12,000 + 20 % = 14,400 paid.
      final invoice = await shop.sell([sugar()], tax: excluded);
      expect(invoice.totalMinor, 14400);
      expect(invoice.taxBaseMinor, 2400);
      expect((await itemRows(invoice)).single['net_base_minor'], 12000);
      final f = await figures();
      expect(f.netSalesBaseMinor, 12000);
      expect(f.grossProfitBaseMinor, 4000);
    });

    test('with a discount and a return: still without the tax, still '
        'adding up', () async {
      await setCost(shop.sugarId, 8000);
      await setCost(shop.teaId, 4000);
      // 24,000 (20 %) + 5,500 (10 %) = 29,500, less 10 % = 26,550.
      final invoice = await shop.sell(
        [sugar(qty: 2000), tea()],
        tax: included,
        discount: const Discount.percent(1000),
      );
      await expectLinesAddUp(invoice);
      final rows = await itemRows(invoice);
      // 20,000 and 5,000 without tax, less 10 %.
      expect(rows[0]['net_base_minor'], 18000);
      expect(rows[1]['net_base_minor'], 4500);
      expect(invoice.totalBaseMinor - invoice.taxBaseMinor, 22500);

      // One of the two kilos comes back: half the line's revenue and cost.
      await giveBack(invoice, {0: 1000});
      final returned = (await returnItemRows()).single;
      expect(returned['net_base_minor'], 9000);
      expect(returned['cost_base_minor'], 8000);
      final f = await figures();
      expect(f.coveredNetBaseMinor, 13500);
      expect(f.cogsBaseMinor, 12000);
      expect(f.grossProfitBaseMinor, 1500);
      // The tax BOOKS give a return the invoice's own proportion of the tax
      // (app 1.1.1, refundTaxBaseMinor): 10,800 × 4,050 ÷ 26,550 = 1,647,
      // not the 1,800 that was in the sugar. The PROFIT reports tell what
      // came back by the returned LINE — its own rate — so what is sold and
      // what is returned are the same lines: net sales 22,500 − 9,000, and
      // a period whose every line has a cost is covered 100 %, exactly.
      final returnRow = (await shop.db.query('invoice_returns')).single;
      expect(returnRow['refund_base_minor'], 10800);
      expect(returnRow['tax_base_minor'], 1647);
      expect(f.netSalesBaseMinor, 22500 - 9000);
      expect(f.netSalesBaseMinor, f.coveredNetBaseMinor);
      expect(f.coverageBp, 10000);
      expect(f.isFullyCovered, isTrue);
    });
  });

  group('more than one currency', () {
    test('a cost in dollars, a sale in pounds: converted at the rate of the '
        'day, kept with the line', () async {
      await setCost(shop.sugarId, 50, 'USD'); // 0.50 USD
      final invoice = await shop.sell([shop.sugar(qty: 2000)]);
      final row = (await itemRows(invoice)).single;
      expect(row['cost_unit_minor'], 50);
      expect(row['cost_currency_code'], 'USD');
      expect(row['cost_rate_num'], 13000);
      expect(row['cost_rate_den'], 1);
      // 2 × 0.50 USD × 13,000.
      expect(row['cost_base_minor'], 13000);

      // The dollar moves: the old sale does not.
      await shop.db.update('currencies', {'rate_num': 14000},
          where: 'code = ?', whereArgs: ['USD']);
      final later = await shop.sell([shop.sugar(qty: 2000)]);
      expect((await itemRows(invoice)).single['cost_base_minor'], 13000);
      final laterRow = (await itemRows(later)).single;
      expect(laterRow['cost_rate_num'], 14000);
      expect(laterRow['cost_base_minor'], 14000);
      expect((await figures()).cogsBaseMinor, 27000);
    });

    test('an exact rate fraction: one rounding, at the end', () async {
      // 1 USD = 13,333⅓ pounds, stored as 40,000 / 3.
      await shop.db.update(
          'currencies', {'rate_num': 40000, 'rate_den': 3},
          where: 'code = ?', whereArgs: ['USD']);
      await setCost(shop.sugarId, 75, 'USD'); // 0.75 USD = 10,000 exactly
      await setCost(shop.teaId, 1, 'USD'); // 0.01 USD = 133.33
      final invoice = await shop.sell([
        shop.sugar(),
        shop.tea(qty: 3000), // 3 × 133.33 = 400 exactly (not 3 × 133)
        // (At another price: a line of its own.)
        shop.tea(qty: 500, price: 2900), // 66.67 → 67
      ]);
      final rows = await itemRows(invoice);
      expect(rows[0]['cost_base_minor'], 10000);
      expect(rows[0]['cost_rate_num'], 40000);
      expect(rows[0]['cost_rate_den'], 3);
      expect(rows[1]['cost_base_minor'], 400);
      expect(rows[2]['cost_base_minor'], 67);
    });

    test('a sale in dollars, a cost in pounds', () async {
      await setCost(shop.sugarId, 6000);
      // 2 kg at 8,000 pounds on an invoice in dollars.
      final invoice = await shop.sell([shop.sugar(qty: 2000)], currency: 'USD');
      expect(invoice.currencyCode, 'USD');
      final row = (await itemRows(invoice)).single;
      // The cost never went through the dollar: 2 × 6,000.
      expect(row['cost_base_minor'], 12000);
      expect(row['cost_currency_code'], 'SYP');
      // What it earned is the invoice's own total in the base currency.
      expect(row['net_base_minor'], invoice.totalBaseMinor);
      await expectLinesAddUp(invoice);
      final f = await figures();
      expect(f.netSalesBaseMinor, invoice.totalBaseMinor);
      expect(f.grossProfitBaseMinor, invoice.totalBaseMinor - 12000);
    });

    test('a cost in a currency without a rate is unknown — not a guess',
        () async {
      await shop.db.update('currencies', {'rate_updated_at': null},
          where: 'code = ?', whereArgs: ['USD']);
      await setCost(shop.sugarId, 50, 'USD');
      final invoice = await shop.sell([shop.sugar()]);
      final row = (await itemRows(invoice)).single;
      expect(row['cost_base_minor'], isNull);
      expect(row['cost_currency_code'], isNull);
      expect((await figures()).coverageBp, 0);
    });
  });

  group('packages', () {
    late int cartonId;
    late int packId;

    setUp(() async {
      FeatureGate.switchOn([Feature.packages]);
      final piece = await insertUnit(shop.db);
      Future<int> unit(String name) => shop.db.insert('units', {
            'name_ar': name,
            'name_en': name,
            'is_preset': 0,
            'is_active': 1,
            'sort_order': 50,
          });
      final carton = await unit('carton');
      final pack = await unit('pack');
      await shop.db.update('products', {'unit_id': piece},
          where: 'id = ?', whereArgs: [shop.sugarId]);
      final saved = await PricingRepository(shop.db).savePackages(shop.sugarId, [
        // A carton of 12 that costs 66,000 (not 12 × 6,000).
        ProductPackage(
          productId: shop.sugarId,
          unitId: carton,
          factorThousandths: 12000,
          costMinor: 66000,
        ),
        // A pack of 6 without a cost of its own.
        ProductPackage(
          productId: shop.sugarId,
          unitId: pack,
          factorThousandths: 6000,
        ),
      ]);
      cartonId = saved[0].id!;
      packId = saved[1].id!;
      await setCost(shop.sugarId, 6000);
    });

    CartLine packageLine(int packageId, int factor, {int qty = 1000, int price = 90000}) =>
        CartLine(
          productId: shop.sugarId,
          name: 'Sugar',
          unitName: 'carton',
          unitPriceMinor: price,
          priceCurrencyCode: 'SYP',
          qtyThousandths: qty,
          packageId: packageId,
          packageFactorThousandths: factor,
          baseUnitName: 'piece',
        );

    test('a package with a cost of its own; one without: the product\'s '
        'cost × what is in it', () async {
      final invoice = await shop.sell([
        packageLine(cartonId, 12000, qty: 2000), // 2 cartons at 90,000
        packageLine(packId, 6000, qty: 3000, price: 50000), // 3 packs
        shop.sugar(qty: 500), // half a piece at 8,000
      ]);
      final rows = await itemRows(invoice);
      // 2 × 66,000, counted on the cartons.
      expect(rows[0]['cost_basis'], 'UNIT');
      expect(rows[0]['cost_unit_minor'], 66000);
      expect(rows[0]['cost_base_minor'], 132000);
      expect(rows[0]['net_base_minor'], 180000);
      // 3 packs of 6 = 18 pieces at 6,000, counted on the base quantity.
      expect(rows[1]['cost_basis'], 'BASE');
      expect(rows[1]['cost_unit_minor'], 6000);
      expect(rows[1]['base_qty_thousandths'], 18000);
      expect(rows[1]['cost_base_minor'], 108000);
      expect(rows[1]['net_base_minor'], 150000);
      // The base unit itself.
      expect(rows[2]['cost_basis'], 'UNIT');
      expect(rows[2]['cost_base_minor'], 3000);

      final f = await figures();
      expect(f.netSalesBaseMinor, 334000);
      expect(f.cogsBaseMinor, 243000);
      expect(f.grossProfitBaseMinor, 91000);

      // One of the two cartons comes back.
      await giveBack(invoice, {0: 1000});
      final returned = (await returnItemRows()).single;
      expect(returned['cost_base_minor'], 66000);
      expect(returned['net_base_minor'], 90000);
      // Per product, in BASE units: 24 + 18 + 0.5 − 12 pieces.
      final row = (await profit.byProduct(
        from: november.from,
        to: november.to,
      ))
          .single;
      expect(row.qtyThousandths, 30500);
      expect(row.lineCount, 3);
      expect(row.figures.grossProfitBaseMinor, 91000 - 24000);
    });

    test('only the package has a cost: the product\'s own line is unknown',
        () async {
      await shop.db.update('products', {'cost_minor': null},
          where: 'id = ?', whereArgs: [shop.sugarId]);
      final invoice = await shop.sell([
        packageLine(cartonId, 12000),
        packageLine(packId, 6000, price: 50000),
        shop.sugar(),
      ]);
      final rows = await itemRows(invoice);
      expect(rows[0]['cost_base_minor'], 66000);
      expect(rows[1]['cost_base_minor'], isNull);
      expect(rows[2]['cost_base_minor'], isNull);
    });
  });

  group('prepaid cards', () {
    Future<void> load(String codes, {int? cost, String? currency}) =>
        shop.vouchers.addBatch(
          productId: shop.cardId,
          parsed: parseCodeList(codes, columns: CodeColumns.codeOnly),
          costPerCardMinor: cost,
          costCurrencyCode: cost == null ? null : (currency ?? 'SYP'),
          now: DateTime(2026, 11, 1),
        );

    test('a card line costs what its cards\' batches cost', () async {
      await load('1111222233334444\n2222333344445555', cost: 4000);
      // A second batch bought in dollars: 0.35 USD = 4,550.
      await load('3333444455556666', cost: 35, currency: 'USD');
      final invoice = await shop.sell([shop.card(cards: 3)]);

      final row = (await itemRows(invoice)).single;
      expect(row['cost_basis'], 'CODES');
      expect(row['cost_unit_minor'], isNull);
      expect(row['cost_currency_code'], 'SYP');
      expect(row['cost_base_minor'], 4000 + 4000 + 4550);
      expect(row['net_base_minor'], 15000);
      // Exactly what the cards themselves kept.
      final codes = await shop.db.rawQuery(
        'SELECT SUM(sold_cost_base_minor) AS cost FROM voucher_codes '
        'WHERE invoice_item_id = ?',
        [row['id']],
      );
      expect(codes.single['cost'], row['cost_base_minor']);
      expect((await figures()).grossProfitBaseMinor, 15000 - 12550);

      // A card comes back (its code voided): a third of the line.
      final ids = [
        for (final code in await shop.db.query('voucher_codes',
            where: 'invoice_item_id = ?', whereArgs: [row['id']], orderBy: 'id'))
          code['id'] as int,
      ];
      await giveBack(
        invoice,
        {0: 1000},
        codes: {
          0: {ids[0]: CodeDisposal.voidCode},
        },
      );
      final returned = (await returnItemRows()).single;
      // 12,550 ÷ 3 = 4,183.33 → 4,183.
      expect(returned['cost_base_minor'], 4183);
      expect(returned['net_base_minor'], 5000);
      // The line's own snapshot does not move.
      expect((await itemRows(invoice)).single['cost_base_minor'], 12550);
    });

    test('a batch without a cost falls back to the product\'s cost; without '
        'that the line is unknown', () async {
      await load('1111222233334444', cost: 4000);
      await load('2222333344445555\n3333444455556666\n4444555566667777');

      // No product cost: one card of the two has no cost → unknown.
      final unknown = await shop.sell([shop.card(cards: 2)]);
      final first = (await itemRows(unknown)).single;
      expect(first['cost_base_minor'], isNull);
      expect(first['cost_basis'], isNull);
      expect(first['net_base_minor'], 10000);

      // With a product cost: the cards without a batch cost take it.
      await setCost(shop.cardId, 4200);
      final known = await shop.sell([shop.card(cards: 2)]);
      final second = (await itemRows(known)).single;
      expect(second['cost_basis'], 'CODES');
      expect(second['cost_base_minor'], 8400);

      final f = await figures();
      expect(f.netSalesBaseMinor, 20000);
      expect(f.coveredNetBaseMinor, 10000);
      expect(f.cogsBaseMinor, 8400);
      expect(f.coverageBp, 5000);
    });

    test('a service that is not sold from code stock is costed like any '
        'product', () async {
      await setCost(shop.packageId, 30000);
      final invoice = await shop.sell(
        [shop.package()],
        withAccount: true,
      );
      final row = (await itemRows(invoice)).single;
      expect(row['cost_basis'], 'UNIT');
      expect(row['cost_base_minor'], 30000);
      expect(row['net_base_minor'], 35000);
    });
  });

  group('the reports', () {
    test('per product, per customer, per kind — net of returns, by hand',
        () async {
      await setCost(shop.sugarId, 6000);
      await setCost(shop.packageId, 30000);
      // Ahmad: 2 kg sugar (16,000 / 12,000) + ADSL (35,000 / 30,000).
      final ahmad = await shop.sell(
        [shop.sugar(qty: 2000), shop.package()],
        withAccount: true,
      );
      // Nobody: 1 kg sugar at 7,000 (6,000 of cost) + tea 3,000 (no cost).
      await shop.sell([shop.sugar(price: 7000), shop.tea()]);
      // Ahmad brings one kilo back.
      await giveBack(ahmad, {0: 1000});

      final products = await profit.byProduct(
        from: november.from,
        to: november.to,
      );
      // By profit: ADSL 5,000; sugar (8,000 + 7,000) − 12,000 = 3,000; tea
      // has no cost.
      expect([for (final row in products) row.name], ['ADSL', 'Sugar', 'Tea']);
      expect(products[0].figures.grossProfitBaseMinor, 5000);
      expect(products[0].entityId, shop.packageId);
      expect(products[1].figures.netSalesBaseMinor, 15000);
      expect(products[1].figures.cogsBaseMinor, 12000);
      expect(products[1].figures.grossProfitBaseMinor, 3000);
      expect(products[1].qtyThousandths, 2000);
      expect(products[1].lineCount, 2);
      expect(products[2].figures.hasCost, isFalse);
      expect(products[2].figures.netSalesBaseMinor, 3000);
      expect(products[2].figures.coverageBp, 0);

      // "Most profitable": only what has a cost.
      final known = await profit.byProduct(
        from: november.from,
        to: november.to,
        costKnownOnly: true,
      );
      expect([for (final row in known) row.name], ['ADSL', 'Sugar']);
      // By margin: sugar 3,000 ÷ 15,000 = 20 % beats ADSL 5,000 ÷ 35,000.
      final byMargin = await profit.byProduct(
        from: november.from,
        to: november.to,
        ranking: ProfitRanking.margin,
        costKnownOnly: true,
      );
      expect([for (final row in byMargin) row.name], ['Sugar', 'ADSL']);
      expect(byMargin[0].figures.marginBp, 2000);
      expect(byMargin[1].figures.marginBp, 1429);
      // By sales.
      final bySales = await profit.byProduct(
        from: november.from,
        to: november.to,
        ranking: ProfitRanking.sales,
        limit: 1,
      );
      expect(bySales.single.name, 'ADSL');

      // Per customer: Ahmad alone (the other sale has no customer).
      final customers = await profit.byCustomer(
        from: november.from,
        to: november.to,
      );
      final ahmadRow = customers.single;
      expect(ahmadRow.name, 'Ahmad');
      expect(ahmadRow.entityId, shop.ahmad);
      // 16,000 + 35,000 − 8,000 back.
      expect(ahmadRow.figures.netSalesBaseMinor, 43000);
      expect(ahmadRow.figures.cogsBaseMinor, 12000 + 30000 - 6000);
      expect(ahmadRow.figures.grossProfitBaseMinor, 7000);

      // Per kind.
      final kinds = {
        for (final row in await profit.byKind(
          from: november.from,
          to: november.to,
        ))
          row.groupKey: row.figures,
      };
      expect(kinds['SERVICE']!.grossProfitBaseMinor, 5000);
      expect(kinds['GOODS']!.netSalesBaseMinor, 18000);
      expect(kinds['GOODS']!.coveredNetBaseMinor, 15000);
      expect(kinds['GOODS']!.grossProfitBaseMinor, 3000);

      // The period: the rows add up to it.
      final f = await figures();
      expect(f.netSalesBaseMinor, 53000);
      expect(f.coveredNetBaseMinor, 50000);
      expect(f.cogsBaseMinor, 42000);
      expect(f.grossProfitBaseMinor, 8000);
      // 50,000 of 53,000 = 94.34 %.
      expect(f.coverageBp, 9434);
      final sum = products.fold(ProfitFigures.zero, (a, row) => a + row.figures);
      expect(sum, f);

      // Days and months, each a period of its own.
      final series = await profit.series([
        (from: DateTime(2026, 11, 25), to: DateTime(2026, 11, 26)),
        (from: DateTime(2026, 11, 26), to: DateTime(2026, 11, 27)),
        (from: DateTime(2026, 11, 27), to: DateTime(2026, 11, 28)),
      ]);
      // The 25th: both sales. The 26th: nothing. The 27th: the return.
      expect(series[0].grossProfitBaseMinor, 4000 + 5000 + 1000);
      expect(series[1], ProfitFigures.zero);
      expect(series[2].grossProfitBaseMinor, -2000);
    });

    test('sold below cost: the biggest loss first; a line that came back '
        'whole is not in it', () async {
      await setCost(shop.sugarId, 6000);
      await setCost(shop.teaId, 2000);
      final first = await shop.sell([
        shop.sugar(qty: 2000, price: 5500), // loses 1,000
        shop.tea(), // earns 1,000
        shop.sugar(price: 6000), // at cost: not below
      ]);
      // A discount pushes a line under its cost: 6,500 less 10 % = 5,850.
      final second = await shop.sell(
        [shop.sugar(price: 6500)],
        discount: const Discount.percent(1000),
      );
      // Below cost, then returned whole.
      final third = await shop.sell([shop.tea(price: 500)]);
      await giveBack(third, {0: 1000});
      // Below cost, half returned: still on the list.
      final fourth = await shop.sell([shop.tea(qty: 2000, price: 1900)]);
      await giveBack(fourth, {0: 1000});

      final lines = await profit.belowCost(
        from: november.from,
        to: november.to,
      );
      expect(
        [for (final line in lines) (line.invoiceNo, line.lossBaseMinor)],
        [
          (first.invoiceNo, 1000),
          (fourth.invoiceNo, 200),
          (second.invoiceNo, 150),
        ],
      );
      expect(lines.first.productName, 'Sugar');
      expect(lines.first.productId, shop.sugarId);
      expect(lines.first.qtyThousandths, 2000);
      expect(lines.first.unitName, 'kg');
      expect(lines.first.netBaseMinor, 11000);
      expect(lines.first.costBaseMinor, 12000);
      expect(lines.first.invoiceId, first.id);
      // Another month: nothing.
      expect(
        await profit.belowCost(from: december.from, to: december.to),
        isEmpty,
      );
    });

    test('a sale from before 1.2.0 is in the sales and in no profit',
        () async {
      await setCost(shop.sugarId, 6000);
      // A line as version 1.1.1 wrote it: no snapshot at all.
      final at = DateTime(2026, 11, 20, 9).toUtc().millisecondsSinceEpoch;
      final old = await insertInvoice(shop.db, invoiceNo: 900);
      await shop.db.update(
          'invoices',
          {'created_at': at, 'total_minor': 4000, 'total_base_minor': 4000},
          where: 'id = ?',
          whereArgs: [old]);
      await insertInvoiceItem(shop.db,
          invoiceId: old, productId: shop.sugarId, unitPriceMinor: 4000);
      await shop.sell([shop.sugar()]);

      final f = await figures();
      expect(f.netSalesBaseMinor, 12000);
      expect(f.coveredNetBaseMinor, 8000);
      expect(f.cogsBaseMinor, 6000);
      expect(f.coverageBp, 6667);
      expect((await profit.ofInvoice(old)).hasSnapshots, isFalse);
      // The tables know only what has a snapshot.
      final products = await profit.byProduct(
        from: november.from,
        to: november.to,
      );
      expect(products.single.figures.netSalesBaseMinor, 8000);
    });

    test('the profit of one invoice: its lines, less what came back',
        () async {
      await setCost(shop.sugarId, 6000);
      final invoice = await shop.sell(
        [shop.sugar(qty: 2000), shop.tea()],
        discount: const Discount.percent(1000),
      );
      var ofInvoice = await profit.ofInvoice(invoice.id!);
      expect(ofInvoice.hasSnapshots, isTrue);
      expect(ofInvoice.lineCount, 2);
      expect(ofInvoice.unknownCostLines, 1);
      expect(ofInvoice.figures.netSalesBaseMinor, 17100);
      expect(ofInvoice.figures.coveredNetBaseMinor, 14400);
      expect(ofInvoice.figures.cogsBaseMinor, 12000);
      expect(ofInvoice.figures.grossProfitBaseMinor, 2400);

      await giveBack(invoice, {0: 500, 1: 1000});
      ofInvoice = await profit.ofInvoice(invoice.id!);
      // A quarter of the sugar (3,600 / 3,000) and all the tea (2,700).
      expect(ofInvoice.figures.netSalesBaseMinor, 17100 - 3600 - 2700);
      expect(ofInvoice.figures.coveredNetBaseMinor, 10800);
      expect(ofInvoice.figures.cogsBaseMinor, 9000);
      expect(ofInvoice.figures.grossProfitBaseMinor, 1800);
    });

    test('archived days are part of a period, and say so', () async {
      await setCost(shop.sugarId, 6000);
      await shop.sell([shop.sugar()]);
      expect((await figures()).includesArchived, isFalse);

      // What archiving a year leaves behind for one of its days.
      final run = await shop.db.insert('archive_runs', {
        'created_at': 1,
        'range_from': 0,
        'range_to': 1,
        'label': '2026',
        'file_name': 'x.souqi-archive',
        'completed_at': 2,
      });
      await shop.db.insert('archived_days', {
        'archive_id': run,
        'day_start': DateTime(2026, 11, 3).toUtc().millisecondsSinceEpoch,
        'invoice_count': 4,
        'total_base_minor': 50000,
        'tax_base_minor': 5000,
        'return_count': 1,
        'returns_base_minor': 11000,
        'returns_tax_base_minor': 1000,
        'returns_net_base_minor': 10000,
        'covered_net_base_minor': 30000,
        'cogs_base_minor': 21000,
        'returned_net_base_minor': 10000,
        'returned_cogs_base_minor': 7000,
      });
      final f = await figures();
      expect(f.includesArchived, isTrue);
      // Live 8,000 + archived (50,000 − 5,000) − (11,000 − 1,000).
      expect(f.netSalesBaseMinor, 8000 + 35000);
      expect(f.coveredNetBaseMinor, 8000 + 20000);
      expect(f.cogsBaseMinor, 6000 + 14000);
      // Another month does not have them.
      expect((await figures(december)).includesArchived, isFalse);
      expect((await figures(december)).netSalesBaseMinor, 0);
    });
  });
}
