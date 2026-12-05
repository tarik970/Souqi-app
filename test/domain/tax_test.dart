import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/currency.dart';
import 'package:souqi/domain/models/tax.dart';

/// THE TAX MATH (app 1.1.1, lib/domain/models/tax.dart): per rate GROUP,
/// one half-up rounding per group, the discount shared between the groups
/// to the last minor unit.
void main() {
  TaxBreakdown included(
    List<(int, int)> lines, {
    int discount = 0,
  }) =>
      computeTax(
        mode: TaxMode.included,
        lines: lines,
        subtotalMinor: lines.fold(0, (sum, line) => sum + line.$2),
        discountMinor: discount,
      );

  TaxBreakdown excluded(
    List<(int, int)> lines, {
    int discount = 0,
  }) =>
      computeTax(
        mode: TaxMode.excluded,
        lines: lines,
        subtotalMinor: lines.fold(0, (sum, line) => sum + line.$2),
        discountMinor: discount,
      );

  TaxGroup group_(int rate, int base, int tax) =>
      TaxGroup(rateBp: rate, baseMinor: base, taxMinor: tax);

  group('prices INCLUDE the tax', () {
    test('120.00 at 20 % is 100.00 + 20.00', () {
      final tax = included([(2000, 12000)]);
      expect(tax.groups, [group_(2000, 10000, 2000)]);
      expect(tax.baseMinor, 10000);
      expect(tax.taxMinor, 2000);
      expect(tax.grossMinor, 12000);
    });

    test('the base is rounded half-up, and the tax is the rest', () {
      // 1.00 / 1.20 = 0.8333… → 0.83; the tax is what is left: 0.17.
      expect(included([(2000, 100)]).groups, [group_(2000, 83, 17)]);
      // 0.99 / 1.20 = 0.825 → 0.83 (half-up), tax 0.16.
      expect(included([(2000, 99)]).groups, [group_(2000, 83, 16)]);
      // 0.21 / 1.10 = 0.1909… → 0.19.
      expect(included([(1000, 21)]).groups, [group_(1000, 19, 2)]);
      // 0.03 / 1.01 = 0.0297 → 0.03, tax 0.
      expect(included([(100, 3)]).groups, [group_(100, 3, 0)]);
    });

    test('ONE rounding per group, not one per line', () {
      // Three lines of 0.33 at 20 %. Per line: 0.33 / 1.2 = 0.275 → 0.28,
      // three times = 0.84. Per group: 0.99 / 1.2 = 0.825 → 0.83.
      final tax = included([(2000, 33), (2000, 33), (2000, 33)]);
      expect(tax.groups, [group_(2000, 83, 16)]);
    });

    test('the total never moves: base + tax is what the lines add up to',
        () {
      final lines = [(0, 1999), (100, 4999), (1000, 12345), (2000, 98765)];
      final tax = included(lines);
      expect(tax.grossMinor, 1999 + 4999 + 12345 + 98765);
      for (final group in tax.groups) {
        final amount =
            lines.firstWhere((line) => line.$1 == group.rateBp).$2;
        expect(group.grossMinor, amount, reason: '${group.rateBp}');
      }
    });

    test('a rate of 0 % is a group of its own, with no tax', () {
      expect(included([(0, 500)]).groups, [group_(0, 500, 0)]);
    });
  });

  group('prices EXCLUDE the tax', () {
    test('100.00 at 20 % is 100.00 + 20.00', () {
      final tax = excluded([(2000, 10000)]);
      expect(tax.groups, [group_(2000, 10000, 2000)]);
      expect(tax.grossMinor, 12000);
    });

    test('the tax is rounded half-up', () {
      expect(excluded([(1000, 25)]).groups, [group_(1000, 25, 3)]); // 2.5
      expect(excluded([(1000, 24)]).groups, [group_(1000, 24, 2)]); // 2.4
      expect(excluded([(1000, 5)]).groups, [group_(1000, 5, 1)]); // 0.5
      expect(excluded([(1000, 4)]).groups, [group_(1000, 4, 0)]); // 0.4
      expect(excluded([(100, 12345)]).groups, [group_(100, 12345, 123)]);
    });

    test('ONE rounding per group, not one per line', () {
      // Three lines of 0.33 at 1 %: per line 0.0033 → 0 each; per group
      // 0.99 × 1 % = 0.0099 → 0.01.
      expect(
        excluded([(100, 33), (100, 33), (100, 33)]).groups,
        [group_(100, 99, 1)],
      );
      // Four lines of 0.13 at 10 %: per line 0.013 → 0.01 each = 0.04; per
      // group 0.52 × 10 % = 0.052 → 0.05.
      expect(
        excluded([(1000, 13), (1000, 13), (1000, 13), (1000, 13)]).groups,
        [group_(1000, 52, 5)],
      );
    });
  });

  group('groups', () {
    test('come out ascending by rate, each rate once', () {
      final tax = excluded([
        (2000, 1000),
        (0, 500),
        (1000, 300),
        (2000, 200),
        (0, 100),
      ]);
      expect(tax.groups, [
        group_(0, 600, 0),
        group_(1000, 300, 30),
        group_(2000, 1200, 240),
      ]);
      expect(tax.baseMinor, 2100);
      expect(tax.taxMinor, 270);
    });

    test('a rate whose lines add up to nothing is left out', () {
      expect(included([(2000, 0), (1000, 500)]).groups.single.rateBp, 1000);
    });

    test('no lines: no groups, no tax', () {
      final tax = included([]);
      expect(tax.groups, isEmpty);
      expect(tax.taxMinor, 0);
      expect(tax.baseMinor, 0);
    });
  });

  group('the invoice discount', () {
    // 3.33 + 3.33 + 3.34 = 10.00, discount 1.00. Cumulative shares:
    // 0.333 → 0.33; 0.666 → 0.67 (so 0.34 for the second); the rest, 0.33.
    const lines = [(0, 333), (1000, 333), (2000, 334)];

    test('is shared in proportion, to the last minor unit — included', () {
      final tax = included(lines, discount: 100);
      expect(tax.groups, [
        group_(0, 300, 0),
        group_(1000, 272, 27), // 2.99 / 1.1 = 2.718…
        group_(2000, 251, 50), // 3.01 / 1.2 = 2.508…
      ]);
      expect(tax.grossMinor, 900, reason: 'subtotal − discount, exactly');
    });

    test('is shared in proportion, to the last minor unit — excluded', () {
      final tax = excluded(lines, discount: 100);
      expect(tax.groups, [
        group_(0, 300, 0),
        group_(1000, 299, 30), // 29.9
        group_(2000, 301, 60), // 60.2
      ]);
      expect(tax.baseMinor, 900, reason: 'subtotal − discount, exactly');
      expect(tax.grossMinor, 990);
    });

    test('a discount of the whole subtotal leaves no tax', () {
      for (final tax in [
        included(lines, discount: 1000),
        excluded(lines, discount: 1000),
      ]) {
        expect(tax.taxMinor, 0);
        expect(tax.baseMinor, 0);
      }
    });

    test('whatever the cart: the groups add up to subtotal − discount', () {
      final random = Random(20261205);
      const rates = [0, 100, 800, 1000, 1800, 2000];
      for (var round = 0; round < 500; round++) {
        final lines = [
          for (var i = 0; i < 1 + random.nextInt(8); i++)
            (rates[random.nextInt(rates.length)], random.nextInt(200000)),
        ];
        final subtotal = lines.fold(0, (sum, line) => sum + line.$2);
        final discount = subtotal == 0 ? 0 : random.nextInt(subtotal + 1);
        final inc = included(lines, discount: discount);
        final exc = excluded(lines, discount: discount);
        expect(inc.grossMinor, subtotal - discount, reason: '$lines');
        expect(exc.baseMinor, subtotal - discount, reason: '$lines');
        for (final group in [...inc.groups, ...exc.groups]) {
          expect(group.baseMinor, greaterThanOrEqualTo(0));
          expect(group.taxMinor, greaterThanOrEqualTo(0));
        }
        // Excluded: each group's tax is its own base at its own rate,
        // within the half minor unit one rounding can cost.
        for (final group in exc.groups) {
          final exact = group.baseMinor * group.rateBp / 10000;
          expect((group.taxMinor - exact).abs(), lessThanOrEqualTo(0.5));
        }
      }
    });
  });

  group('the stored snapshot', () {
    test('encode / decode gives the same breakdown back', () {
      final tax = excluded(
        [(0, 500), (1000, 300), (2000, 1200)],
        discount: 100,
      );
      final stored = tax.encode();
      expect(stored, startsWith('[['));
      expect(TaxBreakdown.decode(TaxMode.excluded, stored), tax);
    });

    test('an unreadable column is "no breakdown", never an error', () {
      expect(TaxBreakdown.decode(TaxMode.included, null), isNull);
      expect(TaxBreakdown.decode(TaxMode.included, ''), isNull);
      expect(TaxBreakdown.decode(TaxMode.included, 'garbage'), isNull);
      expect(TaxBreakdown.decode(TaxMode.included, '[[1,2]]'), isNull);
      expect(TaxBreakdown.decode(TaxMode.included, '{"a":1}'), isNull);
      expect(TaxBreakdown.decode(null, '[[2000,100,20]]'), isNull);
    });

    test('the mode is stored by name', () {
      expect(TaxMode.fromDb('INCLUDED'), TaxMode.included);
      expect(TaxMode.fromDb('EXCLUDED'), TaxMode.excluded);
      expect(TaxMode.fromDb(null), isNull);
      expect(TaxMode.fromDb('SOMETIMES'), isNull);
    });
  });

  group('taxShareMinor', () {
    test('the same proportion of a part, rounded once', () {
      // An invoice of 120.00 holding 20.00 of tax; half of it refunded.
      expect(
        taxShareMinor(partMinor: 6000, taxMinor: 2000, totalMinor: 12000),
        1000,
      );
      expect(taxShareMinor(partMinor: 1, taxMinor: 1, totalMinor: 2), 1);
      expect(taxShareMinor(partMinor: 1, taxMinor: 1, totalMinor: 3), 0);
    });

    test('nothing of nothing', () {
      expect(taxShareMinor(partMinor: 0, taxMinor: 5, totalMinor: 10), 0);
      expect(taxShareMinor(partMinor: 5, taxMinor: 0, totalMinor: 10), 0);
      expect(taxShareMinor(partMinor: 5, taxMinor: 5, totalMinor: 0), 0);
    });
  });

  group('TaxConfig', () {
    test('a shop that never opened the page: off, safe defaults', () {
      final config = TaxConfig.fromMap(const {});
      expect(config.enabled, isFalse);
      expect(config.mode, isNull);
      expect(config.pricesIncludeTax, isTrue);
      expect(config.ratesBp, [0, 100, 1000, 2000]);
      expect(config.defaultRateBp, 2000);
      expect(config, TaxConfig.off);
    });

    test('on: included unless the owner says excluded', () {
      final on = TaxConfig.fromMap(const {SettingsKeys.taxEnabled: '1'});
      expect(on.mode, TaxMode.included);
      final excluded = TaxConfig.fromMap(const {
        SettingsKeys.taxEnabled: '1',
        SettingsKeys.taxPricesInclude: '0',
      });
      expect(excluded.mode, TaxMode.excluded);
    });

    test('toMap / fromMap round trip', () {
      const config = TaxConfig(
        enabled: true,
        pricesIncludeTax: false,
        defaultRateBp: 1800,
        ratesBp: [0, 500, 1800],
      );
      expect(TaxConfig.fromMap(config.toMap()), config);
    });

    test('stored rows written by hand are read safely', () {
      final config = TaxConfig.fromMap(const {
        SettingsKeys.taxRatesBp: '2000, 100,abc,-5,100,20000,,1000',
        SettingsKeys.taxDefaultRateBp: '99999',
      });
      expect(config.ratesBp, [100, 1000, 2000]);
      expect(config.defaultRateBp, 2000, reason: 'the highest of the list');
      final empty = TaxConfig.fromMap(const {SettingsKeys.taxRatesBp: 'x'});
      expect(empty.ratesBp, defaultTaxRatesBp);
    });

    test('a product without a rate is taxed at the default', () {
      const config = TaxConfig(enabled: true, defaultRateBp: 1000);
      expect(config.rateFor(null), 1000);
      expect(config.rateFor(0), 0, reason: '0 % is a rate, not "none"');
      expect(config.rateFor(2000), 2000);
    });

    test('the choices of a picker: the list, the default, the own rate', () {
      const config = TaxConfig(defaultRateBp: 1800, ratesBp: [0, 1000]);
      expect(config.choices(), [0, 1000, 1800]);
      expect(config.choices(also: 800), [0, 800, 1000, 1800]);
      expect(config.choices(also: 1000), [0, 1000, 1800]);
    });
  });

  group('the cart', () {
    Currency currency(String code, int decimals, RateFraction rate) =>
        Currency(
          code: code,
          nameAr: code,
          nameEn: code,
          decimalPlaces: decimals,
          rate: rate,
          rateUpdatedAt: DateTime.utc(2026, 1, 1),
        );
    final lira = currency('TRY', 2, RateFraction.one);
    final usd = currency('USD', 2, const RateFraction(40, 1));

    CurrencyContext ctx(TaxConfig tax) => CurrencyContext.of(
          [lira, usd],
          baseCode: 'TRY',
          tax: tax,
        );

    CartLine line(
      String name,
      int priceMinor, {
      int qty = 1000,
      int? rate,
      String currencyCode = 'TRY',
    }) =>
        CartLine(
          name: name,
          unitPriceMinor: priceMinor,
          priceCurrencyCode: currencyCode,
          qtyThousandths: qty,
          taxRateBp: rate,
        );

    final cart = const Cart()
        .add(line('Ekmek', 1000, qty: 3000, rate: 100)) // 30.00 at 1 %
        .add(line('Çay', 12000)) // 120.00 at the default rate
        .add(line('Süt', 4400, rate: 1000)) // 44.00 at 10 %
        .add(line('Şeker', 6000, rate: 2000)); // 60.00 at 20 %

    test('tax off: no breakdown, and the total is what it always was', () {
      final totals = computeCartTotals(cart, ctx(TaxConfig.off));
      expect(totals.tax, isNull);
      expect(totals.taxMinor, 0);
      expect(totals.subtotalMinor, 25400);
      expect(totals.totalMinor, 25400);
      expect([for (final l in totals.lines) l.taxRateBp], everyElement(0));
    });

    test('included: the same total, with the tax shown inside it', () {
      final totals = computeCartTotals(
        cart,
        ctx(const TaxConfig(enabled: true)),
      );
      expect(totals.totalMinor, 25400, reason: 'switching it on moves nothing');
      expect(totals.tax!.mode, TaxMode.included);
      expect(totals.tax!.groups, [
        group_(100, 2970, 30), // 30.00 / 1.01 = 29.70
        group_(1000, 4000, 400), // 44.00 / 1.10
        group_(2000, 15000, 3000), // 180.00 / 1.20 (default + own 20 %)
      ]);
      expect(totals.taxMinor, 3430);
      expect([for (final l in totals.lines) l.taxRateBp],
          [100, 2000, 1000, 2000]);
    });

    test('excluded: the tax is added on top', () {
      final totals = computeCartTotals(
        cart,
        ctx(const TaxConfig(enabled: true, pricesIncludeTax: false)),
      );
      expect(totals.subtotalMinor, 25400);
      expect(totals.tax!.groups, [
        group_(100, 3000, 30),
        group_(1000, 4400, 440),
        group_(2000, 18000, 3600),
      ]);
      expect(totals.totalMinor, 25400 + 4070);
      expect(totals.totalBaseMinor, 25400 + 4070);
    });

    test('excluded with a discount: the tax is on the discounted amounts',
        () {
      final discounted =
          cart.withDiscount(const Discount.percent(1000)); // 10 %
      final totals = computeCartTotals(
        discounted,
        ctx(const TaxConfig(enabled: true, pricesIncludeTax: false)),
      );
      expect(totals.discountMinor, 2540);
      expect(totals.tax!.baseMinor, 25400 - 2540);
      expect(totals.tax!.groups, [
        group_(100, 2700, 27),
        group_(1000, 3960, 396),
        group_(2000, 16200, 3240),
      ]);
      expect(totals.totalMinor, 22860 + 3663);
      // The discount sheet previews exactly this before it is applied.
      final plain = computeCartTotals(
        cart,
        ctx(const TaxConfig(enabled: true, pricesIncludeTax: false)),
      );
      expect(plain.totalWithDiscount(2540), totals.totalMinor);
      expect(plain.totalWithDiscount(0), plain.totalMinor);
    });

    test('the preview of the discount sheet without tax, and included', () {
      final off = computeCartTotals(cart, ctx(TaxConfig.off));
      expect(off.totalWithDiscount(400), 25000);
      final inc = computeCartTotals(cart, ctx(const TaxConfig(enabled: true)));
      expect(inc.totalWithDiscount(400), 25000);
    });

    test('an invoice in another currency: the tax is in that currency', () {
      final inDollars = const Cart()
          .add(line('Çay', 12000)) // 120.00 TRY = 3.00 USD
          .withInvoiceCurrency('USD');
      final totals = computeCartTotals(
        inDollars,
        ctx(const TaxConfig(enabled: true, pricesIncludeTax: false)),
      );
      expect(totals.currency.code, 'USD');
      expect(totals.subtotalMinor, 300);
      expect(totals.tax!.groups, [group_(2000, 300, 60)]);
      expect(totals.totalMinor, 360);
      expect(totals.totalBaseMinor, 14400); // 3.60 USD × 40
    });
  });
}
