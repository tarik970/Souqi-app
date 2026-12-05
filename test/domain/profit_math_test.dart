import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/domain/models/profit.dart';
import 'package:souqi/domain/models/tax.dart';

/// THE PROFIT MATH (app 1.2.0, lib/domain/models/profit.dart) against
/// numbers worked out by hand. Everything here is pure: integers in minor
/// units, exact rate fractions, one half-up rounding per figure.
void main() {
  const usd = RateFraction(13000, 1);

  group('the net revenue of each line (allocateNetBase)', () {
    test('no discount, no tax: every line earns its total', () {
      expect(
        allocateNetBase(
          lines: const [(1000, 0), (2000, 0), (3000, 0)],
          netBaseMinor: 6000,
        ),
        [1000, 2000, 3000],
      );
    });

    test('an invoice discount comes off each line pro rata', () {
      // 10 % off 6,000.
      expect(
        allocateNetBase(
          lines: const [(1000, 0), (2000, 0), (3000, 0)],
          netBaseMinor: 5400,
        ),
        [900, 1800, 2700],
      );
    });

    test('the shares add up to the whole, whatever the rounding', () {
      // A third each of 100: 33.33 → 33, then 66.67 → 67 (so 34), then 100.
      expect(
        allocateNetBase(
          lines: const [(1, 0), (1, 0), (1, 0)],
          netBaseMinor: 100,
        ),
        [33, 34, 33],
      );
      for (final net in [0, 1, 7, 99, 100, 101, 12345, 999999]) {
        for (final totals in [
          [1, 1, 1],
          [3, 7, 11, 13],
          [999, 1, 500],
          [0, 5, 0, 5],
          [123456, 654321, 1],
        ]) {
          final shares = allocateNetBase(
            lines: [for (final total in totals) (total, 0)],
            netBaseMinor: net,
          );
          expect(shares, hasLength(totals.length));
          expect(shares.fold<int>(0, (a, b) => a + b), net,
              reason: '$totals → $net');
          expect(shares.every((share) => share >= 0), isTrue,
              reason: '$totals → $net: $shares');
        }
      }
    });

    test('in another currency the whole is still the invoice\'s base net',
        () {
      // 2.00 + 1.00 USD at 13,000: 39,000 SYP, 2 : 1.
      expect(
        allocateNetBase(
          lines: const [(200, 0), (100, 0)],
          netBaseMinor: 39000,
        ),
        [26000, 13000],
      );
    });

    test('prices that INCLUDE the tax: a line is worth its total ÷ (1 + its '
        'rate)', () {
      // 1,200 at 20 % and 1,100 at 10 % are both worth 1,000 without tax.
      expect(
        allocateNetBase(
          lines: const [(1200, 2000), (1100, 1000)],
          netBaseMinor: 2000,
          taxMode: TaxMode.included,
        ),
        [1000, 1000],
      );
      // The same total at 20 % and at 0 % does not earn the same:
      // 1,200 ÷ 1.2 = 1,000 and 1,200 ÷ 1 = 1,200.
      expect(
        allocateNetBase(
          lines: const [(1200, 2000), (1200, 0)],
          netBaseMinor: 2200,
          taxMode: TaxMode.included,
        ),
        [1000, 1200],
      );
      // Three rates, with a discount: 10 % off (1,000 + 1,000 + 500).
      expect(
        allocateNetBase(
          lines: const [(1200, 2000), (1100, 1000), (505, 100)],
          netBaseMinor: 2250,
          taxMode: TaxMode.included,
        ),
        [900, 900, 450],
      );
    });

    test('prices that EXCLUDE the tax (or no tax): by the line totals', () {
      for (final mode in [TaxMode.excluded, null]) {
        // 1,200 : 1,100 of 2,000 → 1,043.48 → 1,043, and the rest.
        expect(
          allocateNetBase(
            lines: const [(1200, 2000), (1100, 1000)],
            netBaseMinor: 2000,
            taxMode: mode,
          ),
          [1043, 957],
          reason: '$mode',
        );
      }
    });

    test('an invoice of free lines; no lines at all', () {
      expect(
        allocateNetBase(lines: const [(0, 0), (0, 0)], netBaseMinor: 0),
        [0, 0],
      );
      // Nothing to share by: the (impossible) rest sits on the first line,
      // so the lines still add up to the invoice.
      expect(
        allocateNetBase(lines: const [(0, 0), (0, 0)], netBaseMinor: 5),
        [5, 0],
      );
      expect(allocateNetBase(lines: const [], netBaseMinor: 0), isEmpty);
    });
  });

  group('the cost of a line', () {
    test('cost × quantity × rate, rounded once', () {
      // 2.50 USD × 3 at 13,000 = 97,500 SYP.
      expect(
        lineCostBaseMinor(
          costUnitMinor: 250,
          qtyThousandths: 3000,
          costDecimals: 2,
          costRate: usd,
          baseDecimals: 0,
        ),
        97500,
      );
      // 2.50 USD × 0.333 = 0.8325 USD = 10,822.5 SYP → 10,823 (half up):
      // rounding the 0.83 first would give 10,790.
      expect(
        lineCostBaseMinor(
          costUnitMinor: 250,
          qtyThousandths: 333,
          costDecimals: 2,
          costRate: usd,
          baseDecimals: 0,
        ),
        10823,
      );
      // A rate that is a fraction: 3 units at 1/3 are exactly 1.
      expect(
        lineCostBaseMinor(
          costUnitMinor: 3,
          qtyThousandths: 1000,
          costDecimals: 0,
          costRate: const RateFraction(1, 3),
          baseDecimals: 0,
        ),
        1,
      );
    });

    test('snapshot: the unit, a package with its own cost, a package '
        'without', () {
      const cost = ProductCost(
        costMinor: 100,
        currencyCode: 'SYP',
        packageCosts: {7: 1100},
      );
      CostSnapshot? snapshot({int? packageId, int qty = 1000, int? baseQty}) =>
          snapshotCost(
            cost: cost,
            packageId: packageId,
            qtyThousandths: qty,
            baseQtyThousandths: baseQty,
            costDecimals: 0,
            costRate: RateFraction.one,
            baseDecimals: 0,
          );

      // 1.5 units at 100.
      final unit = snapshot(qty: 1500)!;
      expect(unit.basis, CostBasis.unit);
      expect(unit.unitMinor, 100);
      expect(unit.baseMinor, 150);
      expect(unit.currencyCode, 'SYP');

      // 2 cartons that cost 1,100 each (not 12 × 100).
      final own = snapshot(packageId: 7, qty: 2000, baseQty: 24000)!;
      expect(own.basis, CostBasis.unit);
      expect(own.unitMinor, 1100);
      expect(own.baseMinor, 2200);

      // 2 packs of 6 without a cost of their own: 12 units at 100.
      final base = snapshot(packageId: 8, qty: 2000, baseQty: 12000)!;
      expect(base.basis, CostBasis.base);
      expect(base.unitMinor, 100);
      expect(base.baseMinor, 1200);

      // The columns of the line.
      expect(base.toRow(), {
        'cost_unit_minor': 100,
        'cost_currency_code': 'SYP',
        'cost_rate_num': 1,
        'cost_rate_den': 1,
        'cost_basis': 'BASE',
        'cost_base_minor': 1200,
      });
      final back = CostSnapshot.fromRow(base.toRow())!;
      expect(back.basis, CostBasis.base);
      expect(back.baseMinor, 1200);
    });

    test('unknown is unknown — never zero', () {
      CostSnapshot? snapshot(ProductCost cost, {int? packageId}) =>
          snapshotCost(
            cost: cost,
            packageId: packageId,
            qtyThousandths: 1000,
            baseQtyThousandths: 12000,
            costDecimals: 0,
            costRate: RateFraction.one,
            baseDecimals: 0,
          );
      expect(snapshot(ProductCost.unknown), isNull);
      expect(ProductCost.unknown.isKnown, isFalse);
      // Only a package has a cost: the product itself is unknown, and so is
      // another package of it.
      const onlyPackage =
          ProductCost(currencyCode: 'SYP', packageCosts: {7: 900});
      expect(snapshot(onlyPackage), isNull);
      expect(snapshot(onlyPackage, packageId: 8), isNull);
      expect(snapshot(onlyPackage, packageId: 7)!.baseMinor, 900);
      // A cost of ZERO is a cost: the line is covered and all profit.
      const free = ProductCost(costMinor: 0, currencyCode: 'SYP');
      expect(snapshot(free)!.baseMinor, 0);
      expect(CostSnapshot.fromRow(const {'cost_base_minor': null}), isNull);
    });
  });

  group('a return takes back its share (returnedShareMinor)', () {
    test('in parts, the parts add up to exactly the line', () {
      // 1,000 on 3 units, returned one at a time: 333, 334, 333.
      int part(int before, int returning) => returnedShareMinor(
            totalMinor: 1000,
            soldQty: 3000,
            returnedBefore: before,
            returning: returning,
          );
      expect(part(0, 1000), 333);
      expect(part(1000, 1000), 334);
      expect(part(2000, 1000), 333);
      expect(part(0, 3000), 1000);
      expect(part(0, 1500), 500);
      expect(part(1500, 1500), 500);
    });

    test('whatever the pieces', () {
      for (final total in [1, 7, 999, 1000, 123457]) {
        for (final pieces in [
          [250, 250, 500],
          [1, 998, 1],
          [333, 333, 334],
          [1000],
        ]) {
          var before = 0;
          var given = 0;
          for (final piece in pieces) {
            final share = returnedShareMinor(
              totalMinor: total,
              soldQty: 1000,
              returnedBefore: before,
              returning: piece,
            );
            expect(share, greaterThanOrEqualTo(0));
            given += share;
            before += piece;
          }
          expect(given, total, reason: '$total in $pieces');
        }
      }
    });

    test('nothing sold, nothing returned, more than was sold', () {
      expect(
        returnedShareMinor(
            totalMinor: 500, soldQty: 0, returnedBefore: 0, returning: 1000),
        0,
      );
      expect(
        returnedShareMinor(
            totalMinor: 500, soldQty: 1000, returnedBefore: 0, returning: 0),
        0,
      );
      expect(
        returnedShareMinor(
            totalMinor: 500, soldQty: 1000, returnedBefore: 0, returning: 5000),
        500,
      );
    });
  });

  group('sold below cost (isBelowCost)', () {
    bool below({
      required int price,
      required int cost,
      int priceDecimals = 0,
      RateFraction priceRate = RateFraction.one,
      int costDecimals = 0,
      RateFraction costRate = RateFraction.one,
      int tax = 0,
    }) =>
        isBelowCost(
          priceMinor: price,
          priceDecimals: priceDecimals,
          priceRate: priceRate,
          costMinor: cost,
          costDecimals: costDecimals,
          costRate: costRate,
          includedTaxRateBp: tax,
        );

    test('the same currency: below, not at', () {
      expect(below(price: 99, cost: 100), isTrue);
      expect(below(price: 100, cost: 100), isFalse);
      expect(below(price: 101, cost: 100), isFalse);
      expect(below(price: 0, cost: 1), isTrue);
      expect(below(price: 0, cost: 0), isFalse);
    });

    test('across currencies, exactly', () {
      // A cost of 1.00 USD at 13,000 is 13,000 SYP.
      expect(
        below(price: 12999, cost: 100, costDecimals: 2, costRate: usd),
        isTrue,
      );
      expect(
        below(price: 13000, cost: 100, costDecimals: 2, costRate: usd),
        isFalse,
      );
      // The other way round: priced 1.00 USD, costs 13,001 SYP.
      expect(
        below(price: 100, priceDecimals: 2, priceRate: usd, cost: 13001),
        isTrue,
      );
      expect(
        below(price: 100, priceDecimals: 2, priceRate: usd, cost: 13000),
        isFalse,
      );
      // A rate that no decimal number holds: 3 at 1/3 are exactly 1.
      const third = RateFraction(1, 3);
      expect(below(price: 3, priceRate: third, cost: 1), isFalse);
      expect(below(price: 2, priceRate: third, cost: 1), isTrue);
    });

    test('with prices that include the tax, the shop does not keep the tax',
        () {
      // 12,000 with 20 % in it is 10,000 for the shop.
      expect(below(price: 12000, cost: 10000, tax: 2000), isFalse);
      expect(below(price: 12000, cost: 10001, tax: 2000), isTrue);
      expect(below(price: 11999, cost: 10000, tax: 2000), isTrue);
    });
  });

  group('ratios and the figures of a period', () {
    test('ratioBp: half-up, both signs, nothing to divide by', () {
      expect(ratioBp(1, 3), 3333);
      expect(ratioBp(2, 3), 6667);
      expect(ratioBp(1, 8), 1250);
      expect(ratioBp(-1, 3), -3333);
      expect(ratioBp(-2, 3), -6667);
      expect(ratioBp(5, 0), isNull);
      expect(ratioBp(5, -1), isNull);
      expect(ratioBp(0, 10), 0);
    });

    test('"profit covers 87 % of sales"', () {
      const figures = ProfitFigures(
        netSalesBaseMinor: 1000,
        coveredNetBaseMinor: 870,
        cogsBaseMinor: 600,
      );
      expect(figures.grossProfitBaseMinor, 270);
      // 270 ÷ 870 = 31.03 %.
      expect(figures.marginBp, 3103);
      expect(figures.coverageBp, 8700);
      expect(figures.isFullyCovered, isFalse);
      expect(figures.hasCost, isTrue);
      // Net profit: the gross profit less the expenses of the period.
      expect(figures.netProfitBaseMinor(100), 170);
      expect(figures.netProfitBaseMinor(500), -230);
    });

    test('everything covered; nothing covered; nothing sold', () {
      const all = ProfitFigures(
        netSalesBaseMinor: 1000,
        coveredNetBaseMinor: 1000,
        cogsBaseMinor: 1200,
      );
      expect(all.isFullyCovered, isTrue);
      expect(all.coverageBp, 10000);
      expect(all.grossProfitBaseMinor, -200, reason: 'a loss is a figure');
      expect(all.marginBp, -2000);

      const none = ProfitFigures(netSalesBaseMinor: 1000);
      expect(none.hasCost, isFalse);
      expect(none.coverageBp, 0);
      expect(none.isFullyCovered, isFalse);
      expect(none.grossProfitBaseMinor, 0);
      expect(none.marginBp, isNull);

      expect(ProfitFigures.zero.coverageBp, isNull);
      expect(ProfitFigures.zero.marginBp, isNull);
      expect(ProfitFigures.zero.hasCost, isFalse);
      expect(ProfitFigures.zero.isFullyCovered, isTrue);
    });

    test('the coverage stays between 0 and 100 %', () {
      // A minor unit of rounding between the invoice totals and the lines.
      expect(
        const ProfitFigures(netSalesBaseMinor: 1000, coveredNetBaseMinor: 1001)
            .coverageBp,
        10000,
      );
      // A period of returns only.
      expect(
        const ProfitFigures(netSalesBaseMinor: 500, coveredNetBaseMinor: -200)
            .coverageBp,
        0,
      );
      // 99,999 of 100,000 is told as fully covered (99.999 % → 100.00 %).
      expect(
        const ProfitFigures(
          netSalesBaseMinor: 100000,
          coveredNetBaseMinor: 99999,
        ).isFullyCovered,
        isTrue,
      );
    });

    test('figures add up; "archived" is carried and is not what they are',
        () {
      const a = ProfitFigures(
        netSalesBaseMinor: 100,
        coveredNetBaseMinor: 80,
        cogsBaseMinor: 50,
      );
      const b = ProfitFigures(
        netSalesBaseMinor: 10,
        coveredNetBaseMinor: 10,
        cogsBaseMinor: 4,
        includesArchived: true,
      );
      final sum = a + b;
      expect(
        sum,
        const ProfitFigures(
          netSalesBaseMinor: 110,
          coveredNetBaseMinor: 90,
          cogsBaseMinor: 54,
        ),
      );
      expect(sum.includesArchived, isTrue);
      expect((a + a).includesArchived, isFalse);
      expect(sum.grossProfitBaseMinor, 36);
    });
  });
}
