import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/pricing.dart';

/// WHOLESALE: the one place a price is worked out ([resolvePrice]), the
/// package arithmetic and what a change of level or customer does to a cart.
/// Pure — no database, no widgets.
void main() {
  const retail = PriceLevel(id: 1, nameAr: 'مفرق', nameEn: 'Retail');
  const wholesale =
      PriceLevel(id: 2, nameAr: 'جملة', nameEn: 'Wholesale', sortOrder: 1);
  const half = PriceLevel(
    id: 3,
    nameAr: 'نص جملة',
    nameEn: 'Half wholesale',
    sortOrder: 2,
    // Retail − 10 %.
    ruleBasisPoints: -1000,
  );
  const off = PriceLevel(
    id: 4,
    nameAr: 'موزع',
    nameEn: 'Distributor',
    isActive: false,
    ruleBasisPoints: -5000,
  );
  const levels = {1: retail, 2: wholesale, 3: half, 4: off};

  const carton = ProductPackage(
    id: 7,
    productId: 1,
    unitId: 20,
    factorThousandths: 12000,
  );

  ProductPricing pricing({
    int retailMinor = 1000,
    Map<int, int> levelPrices = const {},
    List<ProductPackage> packages = const [],
    Map<int, int> special = const {},
    int step = 1,
  }) =>
      ProductPricing(
        productId: 1,
        retailMinor: retailMinor,
        currencyCode: 'SYP',
        baseUnitId: 10,
        roundStepMinor: step,
        levelPrices: levelPrices,
        packages: packages,
        specialPrices: special,
      );

  ResolvedPrice price(
    ProductPricing pricing, {
    int? level,
    int? package,
  }) =>
      resolvePrice(
        pricing: pricing,
        levels: levels,
        levelId: level,
        packageId: package,
      );

  group('the order: special price > the level > Retail', () {
    test('Retail is the product price, and what no level means', () {
      expect(price(pricing()), const ResolvedPrice(1000, PriceSource.level));
      expect(
        price(pricing(), level: retailLevelId),
        const ResolvedPrice(1000, PriceSource.level),
      );
    });

    test('a level uses the product\'s own price at that level', () {
      final p = pricing(levelPrices: {2: 850, 3: 870});
      expect(price(p, level: 2), const ResolvedPrice(850, PriceSource.level));
      expect(price(p, level: 3), const ResolvedPrice(870, PriceSource.level));
      // Another level's price is nobody else's.
      expect(price(p), const ResolvedPrice(1000, PriceSource.level));
    });

    test('a level with no price of its own falls back to Retail…', () {
      expect(
        price(pricing(), level: 2),
        const ResolvedPrice(1000, PriceSource.level),
      );
    });

    test('…or to the level\'s rule off Retail (Retail − 10 %)', () {
      expect(
        price(pricing(), level: 3),
        const ResolvedPrice(900, PriceSource.level),
      );
      // The product's own price at the level still comes first.
      expect(
        price(pricing(levelPrices: {3: 950}), level: 3),
        const ResolvedPrice(950, PriceSource.level),
      );
    });

    test('the rule is rounded once, half-up, to the currency\'s step', () {
      // 1,255 − 10 % = 1,129.5 → 1,130 with no step.
      expect(price(pricing(retailMinor: 1255), level: 3).priceMinor, 1130);
      // To a step of 50: 1,129.5 → 1,150 (22.59 steps → 23).
      expect(
        price(pricing(retailMinor: 1255, step: 50), level: 3).priceMinor,
        1150,
      );
      // To a step of 100: 1,129.5 → 1,100.
      expect(
        price(pricing(retailMinor: 1255, step: 100), level: 3).priceMinor,
        1100,
      );
      // Never rounded down to nothing…
      expect(price(pricing(retailMinor: 20, step: 100), level: 3).priceMinor,
          100);
      // …and a product with no price has none at any level.
      expect(price(pricing(retailMinor: 0, step: 100), level: 3).priceMinor, 0);
    });

    test('the special price beats the level and Retail', () {
      final p = pricing(levelPrices: {2: 850}, special: {0: 800});
      for (final level in [null, 1, 2, 3]) {
        expect(
          price(p, level: level),
          const ResolvedPrice(800, PriceSource.special),
          reason: 'level $level',
        );
      }
    });

    test('a level that is switched off, or unknown, is Retail', () {
      final p = pricing(levelPrices: {4: 500});
      expect(price(p, level: 4), const ResolvedPrice(1000, PriceSource.level));
      expect(price(p, level: 9), const ResolvedPrice(1000, PriceSource.level));
      expect(effectiveLevelId(levels, 4), retailLevelId);
      expect(effectiveLevelId(levels, 9), retailLevelId);
      expect(effectiveLevelId(levels, null), retailLevelId);
      expect(effectiveLevelId(levels, 2), 2);
    });
  });

  group('packages', () {
    test('no price of its own: the base price × the factor', () {
      final p = pricing(packages: [carton]);
      expect(
        price(p, package: 7),
        const ResolvedPrice(12000, PriceSource.level),
      );
      // …at the sale's level: the base unit's price there, times twelve.
      expect(
        price(pricing(packages: [carton], levelPrices: {2: 850}),
            level: 2, package: 7),
        const ResolvedPrice(10200, PriceSource.level),
      );
      // …by the level's rule: (1,000 − 10 %) × 12.
      expect(price(p, level: 3, package: 7).priceMinor, 10800);
    });

    test('its own Retail price, and its own price per level', () {
      final own = carton.copyWith(
        priceMinor: () => 11500,
        levelPrices: {2: 10000},
      );
      final p = pricing(packages: [own], levelPrices: {2: 850});
      expect(price(p, package: 7).priceMinor, 11500);
      // Its own price at the level — not 850 × 12.
      expect(price(p, level: 2, package: 7).priceMinor, 10000);
      // No price at level 3: the level's rule off the PACKAGE's Retail
      // price (11,500 − 10 %), not off the base unit's.
      expect(price(p, level: 3, package: 7).priceMinor, 10350);
    });

    test('a decimal factor, rounded once', () {
      // Half a kilo of something at 1,255 a kilo: 627.5 → 628.
      const bag = ProductPackage(
        id: 8,
        productId: 1,
        unitId: 21,
        factorThousandths: 500,
      );
      expect(
        price(pricing(retailMinor: 1255, packages: [bag]), package: 8)
            .priceMinor,
        628,
      );
      // With "round the price" it goes to the currency's step instead.
      expect(
        price(
          pricing(
            retailMinor: 1255,
            step: 50,
            packages: [bag.copyWith(roundPrice: true)],
          ),
          package: 8,
        ).priceMinor,
        650,
      );
      // Without it the step is not applied to a package.
      expect(
        price(pricing(retailMinor: 1255, step: 50, packages: [bag]),
            package: 8).priceMinor,
        628,
      );
      expect(packagePriceFromBase(1255, 500), 628);
      expect(packagePriceFromBase(1255, 500, stepMinor: 50), 650);
      expect(packagePriceFromBase(333, 12000), 3996);
      expect(packagePriceFromBase(0, 12000), 0);
      // A priced product never has a free package.
      expect(packagePriceFromBase(1, 100), 1);
      expect(packagePriceFromBase(1, 100, stepMinor: 50), 50);
    });

    test('the special price of the package beats everything; the special '
        'price of the base unit prices the packages that have no price', () {
      final own = carton.copyWith(priceMinor: () => 11500);
      // For the carton itself.
      expect(
        price(pricing(packages: [own], special: {7: 9000}),
            level: 2, package: 7),
        const ResolvedPrice(9000, PriceSource.special),
      );
      // For the piece: a carton priced as 12 pieces follows it…
      expect(
        price(pricing(packages: [carton], special: {0: 800}), package: 7),
        const ResolvedPrice(9600, PriceSource.special),
      );
      // …a carton with a price of its own does not.
      expect(
        price(pricing(packages: [own], special: {0: 800}), package: 7),
        const ResolvedPrice(11500, PriceSource.level),
      );
    });

    test('a package that is gone is priced as the base unit', () {
      expect(
        price(pricing(), package: 99),
        const ResolvedPrice(1000, PriceSource.level),
      );
    });

    test('quantities: packages to base units and back', () {
      // 2 cartons of 12 = 24; 2.5 = 30.
      expect(baseQuantityThousandths(2000, 12000), 24000);
      expect(baseQuantityThousandths(2500, 12000), 30000);
      // 3 half-kilo bags = 1.5 kg.
      expect(baseQuantityThousandths(3000, 500), 1500);
      // One rounding, half-up: 0.333 × 0.5 = 0.1665 → 0.167.
      expect(baseQuantityThousandths(333, 500), 167);
      // "240 pieces = 20 cartons".
      expect(packagesOfBaseQuantity(240000, 12000), 20000);
      expect(packagesOfBaseQuantity(250000, 12000), 20833);
      expect(packagesOfBaseQuantity(-24000, 12000), -2000);
      expect(packagesOfBaseQuantity(1000, 0), 0);
    });

    test('a line returned in parts gives back exactly what it sold', () {
      // 1 package of 0.333 kg sold three at a time: 0.333 + 0.333 + 0.333.
      const factor = 333;
      const sold = 3000;
      var before = 0;
      var total = 0;
      for (final part in [500, 1500, 1000]) {
        total += returnedBaseQuantityThousandths(
          factorThousandths: factor,
          returnedBefore: before,
          returning: part,
        );
        before += part;
      }
      expect(total, baseQuantityThousandths(sold, factor));
      // Part by part the rounded pieces alone would not add up.
      expect(
        [500, 1500, 1000]
            .map((part) => baseQuantityThousandths(part, factor))
            .reduce((a, b) => a + b),
        isNot(total),
      );
    });
  });

  group('re-pricing a cart', () {
    CartLine line(
      int productId, {
      int price = 1000,
      int? packageId,
      int? factor,
      int unitId = 10,
    }) =>
        CartLine(
          productId: productId,
          name: 'Product $productId',
          unitId: unitId,
          unitPriceMinor: price,
          priceCurrencyCode: 'SYP',
          qtyThousandths: 2000,
          listPriceMinor: price,
          listCurrencyCode: 'SYP',
          listUnitId: unitId,
          packageId: packageId,
          packageFactorThousandths: factor,
          priceSource: PriceSource.level,
          listSource: PriceSource.level,
        );

    ProductPricing of(
      int id, {
      int retailMinor = 1000,
      Map<int, int> levelPrices = const {},
      Map<int, int> special = const {},
      List<ProductPackage> packages = const [],
    }) =>
        ProductPricing(
          productId: id,
          retailMinor: retailMinor,
          currencyCode: 'SYP',
          levelPrices: levelPrices,
          specialPrices: special,
          packages: packages,
        );

    test('a change of level re-prices every line the seller did not price',
        () {
      final cart = const Cart()
          .add(line(1))
          .add(line(2, price: 500))
          // Sold by the carton.
          .add(line(3, price: 24000, packageId: 7, factor: 12000, unitId: 20));
      final repriced = cart.repriced(
        levelId: 2,
        levels: levels,
        pricing: {
          1: of(1, levelPrices: {2: 850}),
          // No wholesale price: stays at Retail.
          2: of(2, retailMinor: 500),
          3: of(3, retailMinor: 2000, levelPrices: {2: 1800}, packages: [
            carton.copyWith(productId: 3),
          ]),
        },
      );
      expect(repriced.priceLevelId, 2);
      expect(
        [for (final l in repriced.lines) l.unitPriceMinor],
        [850, 500, 21600],
      );
      expect(
        [for (final l in repriced.lines) l.priceSource],
        everyElement(PriceSource.level),
      );
      // Quantities, units, ids and the order are what they were.
      expect([for (final l in repriced.lines) l.id], [1, 2, 3]);
      expect([for (final l in repriced.lines) l.qtyThousandths],
          everyElement(2000));
      expect(repriced.lines[2].packageId, 7);
      expect(repriced.lines[2].baseQtyThousandths, 24000);
      // Nothing is "changed by the seller" afterwards.
      expect(repriced.lines.any((l) => l.hasPriceOverride), isFalse);
    });

    test('a line priced by hand keeps its price, and is still marked', () {
      final manual = line(1).withListPrice(
        const ResolvedPrice(1000, PriceSource.level),
        currencyCode: 'SYP',
        unitId: 10,
        keepPrice: true,
      );
      final typed = CartLine(
        id: manual.id,
        productId: 1,
        name: manual.name,
        unitId: 10,
        unitPriceMinor: 925,
        priceCurrencyCode: 'SYP',
        qtyThousandths: 2000,
        listPriceMinor: 1000,
        listCurrencyCode: 'SYP',
        listUnitId: 10,
        priceSource: PriceSource.manual,
        listSource: PriceSource.level,
      );
      expect(manual.isManualPrice, isTrue);
      final cart = const Cart().add(typed).add(line(2, price: 500));
      final pricing = {
        1: of(1, levelPrices: {2: 850}),
        2: of(2, retailMinor: 500, levelPrices: {2: 400}),
      };
      final wholesaleCart =
          cart.repriced(levelId: 2, levels: levels, pricing: pricing);
      expect(wholesaleCart.lines[0].unitPriceMinor, 925);
      expect(wholesaleCart.lines[0].priceSource, PriceSource.manual);
      // What it is compared with moved to the level's price: saving the
      // sale writes 925 back as the WHOLESALE price, not as Retail.
      expect(wholesaleCart.lines[0].listPriceMinor, 850);
      expect(wholesaleCart.lines[0].hasPriceOverride, isTrue);
      expect(wholesaleCart.lines[1].unitPriceMinor, 400);

      // Back to Retail: the manual line is untouched again.
      final back = wholesaleCart.repriced(
        levelId: null,
        levels: levels,
        pricing: pricing,
      );
      expect(back.priceLevelId, isNull);
      expect(back.lines[0].unitPriceMinor, 925);
      expect(back.lines[0].isManualPrice, isTrue);
      expect(back.lines[1].unitPriceMinor, 500);
    });

    test('a change of customer: their special prices come in, and go', () {
      final cart = const Cart().add(line(1)).add(line(2, price: 500));
      final withCustomer = cart.repriced(
        levelId: 2,
        levels: levels,
        pricing: {
          1: of(1, levelPrices: {2: 850}, special: {0: 790}),
          2: of(2, retailMinor: 500, levelPrices: {2: 400}),
        },
      );
      expect(withCustomer.lines[0].unitPriceMinor, 790);
      expect(withCustomer.lines[0].priceSource, PriceSource.special);
      expect(withCustomer.lines[1].unitPriceMinor, 400);
      expect(withCustomer.lines[1].priceSource, PriceSource.level);

      // The customer is removed: Retail, nobody's special price.
      final without = withCustomer.repriced(
        levelId: null,
        levels: levels,
        pricing: {
          1: of(1, levelPrices: {2: 850}),
          2: of(2, retailMinor: 500, levelPrices: {2: 400}),
        },
      );
      expect([for (final l in without.lines) l.unitPriceMinor], [1000, 500]);
      expect([for (final l in without.lines) l.priceSource],
          everyElement(PriceSource.level));
    });

    test('a price typed over a special price is this sale\'s: it is never '
        'written back to the product', () {
      final special = line(1).withListPrice(
        const ResolvedPrice(790, PriceSource.special),
        currencyCode: 'SYP',
        unitId: 10,
      );
      expect(special.unitPriceMinor, 790);
      expect(special.hasPriceOverride, isFalse);
      final typed = CartLine(
        productId: 1,
        name: 'Product 1',
        unitId: 10,
        unitPriceMinor: 760,
        priceCurrencyCode: 'SYP',
        qtyThousandths: 1000,
        listPriceMinor: 790,
        listCurrencyCode: 'SYP',
        listUnitId: 10,
        priceSource: PriceSource.manual,
        listSource: PriceSource.special,
      );
      expect(typed.isManualPrice, isTrue);
      expect(typed.hasPriceOverride, isFalse);
    });

    test('typed items, quick items and unknown products are left alone', () {
      const typed = CartLine(
        name: 'New thing',
        unitPriceMinor: 300,
        priceCurrencyCode: 'SYP',
        qtyThousandths: 1000,
        saveAsProduct: true,
      );
      final cart = const Cart()
          .withDiscount(const Discount.percent(500))
          .add(typed)
          .add(line(5, price: 700))
          // Its package was removed from the product since.
          .add(line(6, price: 9000, packageId: 70, factor: 6000, unitId: 20));
      final repriced = cart.repriced(
        levelId: 2,
        levels: levels,
        pricing: {
          6: of(6, retailMinor: 1500, levelPrices: {2: 1200}),
        },
      );
      expect(
        [for (final l in repriced.lines) l.unitPriceMinor],
        [300, 700, 9000],
      );
      expect(repriced.lines[0].priceSource, isNull);
      // The rest of the cart is carried over.
      expect(repriced.discount, const Discount.percent(500));
      expect(repriced.nextLineId, cart.nextLineId);
    });

    test('lines sold by the piece and by the carton never merge', () {
      final cart = const Cart()
          .add(line(1))
          .add(line(1, packageId: 7, factor: 12000, unitId: 20))
          .add(line(1));
      expect(cart.lines, hasLength(2));
      expect(cart.lines[0].qtyThousandths, 4000);
      expect(cart.lines[1].packageId, 7);
    });
  });
}
