import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/data/repositories/archive_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/stats_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/domain/models/tax.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';

/// THE TAX IN THE DATABASE (app 1.1.1, schema version 11): a product's own
/// rate, the snapshot an invoice keeps (mode, per-rate groups, the tax in
/// base currency), the tax a return gives back, and "sales excluding tax"
/// in the statistics. With the tax off — every shop until its owner turns
/// the switch — none of it is written.
void main() {
  setUpAll(sqfliteFfiInit);

  late TestShop shop;
  setUp(() async => shop = await TestShop.open());
  tearDown(() => shop.close());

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

  CartLine tea({int qty = 1000, int? rate = 1000}) => CartLine(
        productId: shop.teaId,
        name: 'Tea',
        unitPriceMinor: 5500,
        priceCurrencyCode: 'SYP',
        qtyThousandths: qty,
        taxRateBp: rate,
      );

  Future<Invoice> reread(Invoice invoice) async =>
      (await ArchiveRepository(shop.db).getById(invoice.id!))!;

  Future<PeriodStats> november() => StatsRepository(shop.db).summary(
        from: DateTime(2026, 11),
        to: DateTime(2026, 12),
        baseDecimals: 0,
      );

  Future<InvoiceReturn> giveBack(Invoice invoice, Map<int, int> quantities) =>
      shop.corrections.saveReturn(
        ReturnDraft(
          invoiceId: invoice.id!,
          method: RefundMethod.cash,
          lines: [
            for (final entry in quantities.entries)
              ReturnLineRequest(
                invoiceItemId: invoice.items[entry.key].id!,
                qtyThousandths: entry.value,
              ),
          ],
        ),
        now: DateTime(2026, 11, 27, 16, 30),
      );

  group('a product\'s own rate', () {
    test('is saved, read back, changed and cleared', () async {
      final products = ProductRepository(shop.db);
      final id = await products.insert(const Product(
        name: 'Ekmek',
        kind: ProductKind.goods,
        priceMinor: 1000,
        currencyCode: 'SYP',
        taxRateBp: 100,
      ));
      var bread = (await products.getById(id))!;
      expect(bread.taxRateBp, 100);

      await products.update(bread.copyWith(taxRateBp: () => 0));
      bread = (await products.getById(id))!;
      expect(bread.taxRateBp, 0, reason: '0 % is a rate of its own');

      await products.update(bread.copyWith(taxRateBp: () => null));
      expect((await products.getById(id))!.taxRateBp, isNull,
          reason: 'back to the shop\'s default rate');
    });

    test('a product saved without a rate has none', () async {
      expect(
        (await ProductRepository(shop.db).getById(shop.sugarId))!.taxRateBp,
        isNull,
      );
    });
  });

  group('tax off', () {
    test('a sale stores no tax, exactly as before 1.1.1', () async {
      final invoice = await shop.sell([sugar(), tea()]);
      final row = (await shop.db.query('invoices')).single;
      expect(row['tax_mode'], isNull);
      expect(row['tax_minor'], 0);
      expect(row['tax_base_minor'], 0);
      expect(row['tax_breakdown'], isNull);
      for (final item in await shop.db.query('invoice_items')) {
        expect(item['tax_rate_bp'], isNull);
      }
      final saved = await reread(invoice);
      expect(saved.tax, isNull);
      expect(saved.totalMinor, 17500);

      final stats = await november();
      expect(stats.taxBaseMinor, 0);
      expect(stats.netExTaxBaseMinor, stats.netBaseMinor);
    });
  });

  group('prices include the tax', () {
    test('the invoice keeps the breakdown it was sold with', () async {
      // 12,000 at the default 20 % and 5,500 at 10 %.
      final invoice = await shop.sell([sugar(), tea()], tax: included);
      expect(invoice.totalMinor, 17500, reason: 'the total does not move');

      final saved = await reread(invoice);
      expect(saved.tax, isNotNull);
      expect(saved.tax!.mode, TaxMode.included);
      expect(saved.tax!.groups, const [
        TaxGroup(rateBp: 1000, baseMinor: 5000, taxMinor: 500),
        TaxGroup(rateBp: 2000, baseMinor: 10000, taxMinor: 2000),
      ]);
      expect(saved.taxMinor, 2500);
      expect(saved.taxBaseMinor, 2500);
      expect(
        [for (final item in saved.items) item.taxRateBp],
        [2000, 1000],
        reason: 'each line keeps the rate it was sold at',
      );

      final row = (await shop.db.query('invoices')).single;
      expect(row['tax_mode'], 'INCLUDED');
      expect(row['tax_breakdown'], '[[1000,5000,500],[2000,10000,2000]]');
    });

    test('a SNAPSHOT: changing the settings or the product changes no '
        'saved invoice', () async {
      final invoice = await shop.sell([sugar()], tax: included);
      final products = ProductRepository(shop.db);
      final product = (await products.getById(shop.sugarId))!;
      await products.update(product.copyWith(taxRateBp: () => 100));
      // A later sale under other settings…
      await shop.sell([sugar(rate: 100)], tax: excluded);
      // …and the first invoice still says what was printed.
      final saved = await reread(invoice);
      expect(saved.tax!.mode, TaxMode.included);
      expect(saved.tax!.groups.single,
          const TaxGroup(rateBp: 2000, baseMinor: 10000, taxMinor: 2000));
      expect(saved.items.single.taxRateBp, 2000);
    });

    test('with a discount the breakdown is on what was paid', () async {
      final invoice = await shop.sell(
        [sugar(), tea()],
        discount: const Discount.amount(1750), // 10 %
        tax: included,
      );
      final saved = await reread(invoice);
      expect(saved.totalMinor, 15750);
      expect(saved.tax!.grossMinor, 15750);
      expect(saved.tax!.groups, const [
        TaxGroup(rateBp: 1000, baseMinor: 4500, taxMinor: 450),
        TaxGroup(rateBp: 2000, baseMinor: 9000, taxMinor: 1800),
      ]);
    });
  });

  group('prices exclude the tax', () {
    test('the tax is added to the total and stored', () async {
      final invoice = await shop.sell([sugar(), tea()], tax: excluded);
      final saved = await reread(invoice);
      expect(saved.subtotalMinor, 17500);
      expect(saved.tax!.mode, TaxMode.excluded);
      expect(saved.tax!.groups, const [
        TaxGroup(rateBp: 1000, baseMinor: 5500, taxMinor: 550),
        TaxGroup(rateBp: 2000, baseMinor: 12000, taxMinor: 2400),
      ]);
      expect(saved.totalMinor, 17500 + 2950);
      expect(saved.totalBaseMinor, 20450);
      expect(saved.taxBaseMinor, 2950);
    });

    test('a debt sale owes the total WITH the tax', () async {
      final invoice = await shop.sell(
        [sugar()],
        customer: true,
        paid: 0,
        tax: excluded,
      );
      expect(invoice.totalMinor, 14400);
      expect(await shop.debts.balanceOf(shop.ahmad), 14400);
    });

    test('an invoice in dollars: the tax share in base currency', () async {
      // 12,000 SYP = 0.92 USD at 13,000; + 20 % = 0.18 → 1.10 USD.
      final invoice =
          await shop.sell([sugar()], currency: 'USD', tax: excluded);
      final saved = await reread(invoice);
      expect(saved.currencyCode, 'USD');
      expect(saved.subtotalMinor, 92);
      expect(saved.tax!.groups.single,
          const TaxGroup(rateBp: 2000, baseMinor: 92, taxMinor: 18));
      expect(saved.totalMinor, 110);
      expect(saved.totalBaseMinor, 14300);
      // 14,300 × 18 / 110 = 2,340.
      expect(saved.taxBaseMinor, 2340);
    });
  });

  group('statistics', () {
    test('net sales excluding tax = net sales − the tax inside them',
        () async {
      await shop.sell([sugar(), tea()], tax: included); // 17,500 / 2,500
      await shop.sell([sugar()], tax: excluded); // 14,400 / 2,400
      await shop.sell([tea(rate: 0)], tax: included); // 5,500 / 0
      final stats = await november();
      expect(stats.totalBaseMinor, 17500 + 14400 + 5500);
      expect(stats.taxBaseMinor, 4900);
      expect(stats.netExTaxBaseMinor, 37400 - 4900);
    });

    test('a voided invoice puts no tax in the figures', () async {
      final invoice = await shop.sell([sugar()], tax: included);
      await shop.sell([tea()], tax: included);
      await shop.corrections
          .voidInvoice(invoice.id!, reason: 'wrong customer');
      final stats = await november();
      expect(stats.totalBaseMinor, 5500);
      expect(stats.taxBaseMinor, 500);
    });

    test('a return gives its share of the tax back', () async {
      // Two kilos at 12,000 (20 %) and one tea at 5,500 (10 %): 29,500
      // holding 4,000 + 500 of tax.
      final invoice =
          await shop.sell([sugar(qty: 2000), tea()], tax: included);
      expect((await reread(invoice)).taxBaseMinor, 4500);

      final first = await giveBack(invoice, {0: 1000}); // one kilo: 12,000
      expect(first.refundBaseMinor, 12000);
      final rows = await shop.db.query('invoice_returns', orderBy: 'id');
      // 12,000 × 4,500 / 29,500 = 1,830.5 → 1,831.
      expect(rows.single['tax_base_minor'], 1831);
      var stats = await november();
      expect(stats.returnsBaseMinor, 12000);
      expect(stats.taxBaseMinor, 4500 - 1831);
      expect(stats.netExTaxBaseMinor, (29500 - 12000) - (4500 - 1831));

      // The rest goes back: together the returns take off exactly what the
      // sale put in — never a minor unit more or less.
      await giveBack(invoice, {0: 1000, 1: 1000});
      final all = await shop.db.query('invoice_returns', orderBy: 'id');
      expect(
        all.fold<int>(0, (sum, row) => sum + (row['tax_base_minor']! as int)),
        4500,
      );
      stats = await november();
      expect(stats.netBaseMinor, 0);
      expect(stats.taxBaseMinor, 0);
      expect(stats.netExTaxBaseMinor, 0);
    });

    test('a return of an invoice without tax gives none back', () async {
      final invoice = await shop.sell([sugar(qty: 2000)]);
      await giveBack(invoice, {0: 1000});
      expect(
        (await shop.db.query('invoice_returns')).single['tax_base_minor'],
        0,
      );
    });
  });

  group('refundTaxBaseMinor', () {
    final invoice = Invoice(
      createdAt: DateTime.utc(2026, 11, 25),
      currencyCode: 'SYP',
      baseCurrencyCode: 'SYP',
      rate: RateFraction.one,
      subtotalMinor: 100,
      discountMinor: 0,
      totalMinor: 100,
      totalBaseMinor: 100,
      taxBaseMinor: 17,
      items: const [],
    );

    test('thirds of an invoice give back the whole tax between them', () {
      final parts = [
        refundTaxBaseMinor(
            invoice: invoice, returnedBeforeMinor: 0, returnedAfterMinor: 33),
        refundTaxBaseMinor(
            invoice: invoice, returnedBeforeMinor: 33, returnedAfterMinor: 66),
        refundTaxBaseMinor(
            invoice: invoice, returnedBeforeMinor: 66, returnedAfterMinor: 100),
      ];
      expect(parts, [6, 5, 6]); // 5.61 → 6, 11.22 → 11, 17
      expect(parts.fold<int>(0, (sum, part) => sum + part), 17);
    });
  });
}
