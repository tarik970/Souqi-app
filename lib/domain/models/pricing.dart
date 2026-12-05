/// WHOLESALE PRICING: price levels, packages and the ONE place a price is
/// worked out from them ([resolvePrice]).
///
/// Pure — no Flutter, no database — so the order of the rules is unit-tested
/// directly. Money is INTEGER minor units of the product's own currency,
/// quantities and package factors are INTEGER thousandths, percentages are
/// basis points; every computed price is rounded ONCE, half-up.
///
/// THE ORDER (the first that applies):
///
/// 1. the customer's SPECIAL price for exactly what is sold (the product's
///    base unit, or that package);
/// 2. the price of the sale's LEVEL — the product's own price at that level,
///    else the level's rule off the Retail price, else the Retail price;
/// 3. RETAIL (level 1): `products.price_minor`, the price every product has.
///
/// A PACKAGE is priced by its own price (at the level, or at Retail with
/// the level's rule), and when it has none: the base unit's price — worked
/// out by the rules above, special price included — times its factor.
library;

import '../../core/money/rounding.dart';
import 'product.dart';
import '../../core/l10n/languages.dart';

/// Level 1: the price a product always has.
const int retailLevelId = 1;

/// The level slots a shop has.
const int maxPriceLevels = 5;

/// The packages one product may have.
const int maxPackagesPerProduct = 4;

/// One price level ("Retail", "Wholesale").
class PriceLevel {
  const PriceLevel({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    this.isActive = true,
    this.sortOrder = 0,
    this.ruleBasisPoints,
  });

  final int id;
  final String nameAr;
  final String nameEn;
  final bool isActive;
  final int sortOrder;

  /// The fallback for a product with no price of its own at this level:
  /// the Retail price changed by this many basis points (−1000 = −10 %).
  /// Null = the Retail price itself.
  final int? ruleBasisPoints;

  bool get isRetail => id == retailLevelId;

  String nameFor(String languageCode) =>
      localizedName(ar: nameAr, en: nameEn, languageCode: languageCode);

  PriceLevel copyWith({
    String? nameAr,
    String? nameEn,
    bool? isActive,
    int? Function()? ruleBasisPoints,
  }) => PriceLevel(
    id: id,
    nameAr: nameAr ?? this.nameAr,
    nameEn: nameEn ?? this.nameEn,
    isActive: isActive ?? this.isActive,
    sortOrder: sortOrder,
    ruleBasisPoints: ruleBasisPoints != null
        ? ruleBasisPoints()
        : this.ruleBasisPoints,
  );

  static PriceLevel fromMap(Map<String, Object?> map) => PriceLevel(
    id: map['id'] as int,
    nameAr: map['name_ar'] as String,
    nameEn: map['name_en'] as String,
    isActive: map['is_active'] == 1,
    sortOrder: (map['sort_order'] as int?) ?? 0,
    ruleBasisPoints: map['rule_bp'] as int?,
  );
}

/// One package of a product: a carton of 12, a 0.5 kg bag.
class ProductPackage {
  const ProductPackage({
    this.id,
    required this.productId,
    required this.unitId,
    required this.factorThousandths,
    this.barcode,
    this.priceMinor,
    this.roundPrice = false,
    this.sortOrder = 0,
    this.levelPrices = const {},
    this.costMinor,
  });

  /// COST (app 1.2.0): what ONE package costs the shop, in the product's
  /// cost currency (`Product.costCurrencyCode`). Null = the product's cost
  /// × the factor.
  final int? costMinor;

  final int? id;
  final int productId;

  /// The unit the package is named after ("كرتونة").
  final int unitId;

  /// Base units in one package, in thousandths (12 pieces = 12000).
  final int factorThousandths;
  final String? barcode;

  /// The Retail price of ONE package, in the product's currency. Null = the
  /// base unit's price × the factor.
  final int? priceMinor;

  /// Only for a computed price: round it to the currency's price step.
  final bool roundPrice;
  final int sortOrder;

  /// Its own price at each level above Retail (level id → minor units).
  final Map<int, int> levelPrices;

  ProductPackage copyWith({
    int? Function()? id,
    int? productId,
    int? unitId,
    int? factorThousandths,
    String? Function()? barcode,
    int? Function()? priceMinor,
    bool? roundPrice,
    int? sortOrder,
    Map<int, int>? levelPrices,
    int? Function()? costMinor,
  }) => ProductPackage(
    id: id != null ? id() : this.id,
    productId: productId ?? this.productId,
    unitId: unitId ?? this.unitId,
    factorThousandths: factorThousandths ?? this.factorThousandths,
    barcode: barcode != null ? barcode() : this.barcode,
    priceMinor: priceMinor != null ? priceMinor() : this.priceMinor,
    roundPrice: roundPrice ?? this.roundPrice,
    sortOrder: sortOrder ?? this.sortOrder,
    levelPrices: levelPrices ?? this.levelPrices,
    costMinor: costMinor != null ? costMinor() : this.costMinor,
  );

  static ProductPackage fromMap(
    Map<String, Object?> map, {
    Map<int, int> levelPrices = const {},
  }) => ProductPackage(
    id: map['id'] as int?,
    productId: map['product_id'] as int,
    unitId: map['unit_id'] as int,
    factorThousandths: map['factor_thousandths'] as int,
    barcode: map['barcode'] as String?,
    priceMinor: map['price_minor'] as int?,
    roundPrice: map['round_price'] == 1,
    sortOrder: (map['sort_order'] as int?) ?? 0,
    levelPrices: levelPrices,
    costMinor: map['cost_minor'] as int?,
  );
}

/// Where a line's unit price came from.
enum PriceSource {
  /// The price of the sale's level (Retail included).
  level('LEVEL'),

  /// The customer's special price for this product.
  special('SPECIAL'),

  /// Typed by the seller for this sale.
  manual('MANUAL');

  const PriceSource(this.db);

  final String db;

  static PriceSource? fromDb(String? value) {
    for (final source in values) {
      if (source.db == value) return source;
    }
    return null;
  }
}

/// Everything [resolvePrice] needs to know about ONE product.
class ProductPricing {
  const ProductPricing({
    required this.productId,
    required this.retailMinor,
    required this.currencyCode,
    this.baseUnitId,
    this.roundStepMinor = 1,
    this.levelPrices = const {},
    this.packages = const [],
    this.specialPrices = const {},
  });

  /// A product with nothing but its Retail price (the wholesale features
  /// off, or simply never set up).
  ProductPricing.plain(Product product)
    : productId = product.id ?? 0,
      retailMinor = product.priceMinor,
      currencyCode = product.currencyCode,
      baseUnitId = product.unitId,
      roundStepMinor = 1,
      levelPrices = const {},
      packages = const [],
      specialPrices = const {};

  final int productId;

  /// `products.price_minor`: the level-1 price.
  final int retailMinor;
  final String currencyCode;

  /// The product's own unit — what its packages are counted in. Null = none.
  final int? baseUnitId;

  /// The currency's price rounding step, in its minor units (1 = none).
  final int roundStepMinor;

  /// The product's own price at each level above Retail.
  final Map<int, int> levelPrices;

  /// In their order on the product form.
  final List<ProductPackage> packages;

  /// The attached customer's special prices for this product: package id →
  /// price, with 0 for the base unit. Empty without a customer.
  final Map<int, int> specialPrices;

  ProductPackage? packageById(int? id) {
    if (id == null) return null;
    for (final package in packages) {
      if (package.id == id) return package;
    }
    return null;
  }

  ProductPackage? packageByUnit(int? unitId) {
    if (unitId == null) return null;
    for (final package in packages) {
      if (package.unitId == unitId) return package;
    }
    return null;
  }

  ProductPricing withSpecialPrices(Map<int, int> prices) => ProductPricing(
    productId: productId,
    retailMinor: retailMinor,
    currencyCode: currencyCode,
    baseUnitId: baseUnitId,
    roundStepMinor: roundStepMinor,
    levelPrices: levelPrices,
    packages: packages,
    specialPrices: prices,
  );
}

/// What a LIST of products costs at one level, for one customer — the
/// favorites bar and the search rows of the sale screen, which show the
/// price a tap will put in the cart. Only what a base unit needs: the
/// level's own prices, the customer's special prices for the base unit and
/// each currency's rounding step. The price itself is [resolvePrice]'s, so
/// the row and the cart line can never disagree.
class ListPriceBook {
  const ListPriceBook({
    required this.levelId,
    required this.levels,
    this.levelPrices = const {},
    this.specialPrices = const {},
    this.roundSteps = const {},
  });

  /// The sale's level (Retail when it is not active).
  final int levelId;
  final Map<int, PriceLevel> levels;

  /// product id → the product's own price at [levelId].
  final Map<int, int> levelPrices;

  /// product id → the customer's special price for the base unit.
  final Map<int, int> specialPrices;

  /// currency code → its price rounding step (minor units).
  final Map<String, int> roundSteps;

  /// The price one base unit of [product] goes into the cart at.
  int priceOf(Product product) {
    final id = product.id;
    if (id == null) return product.priceMinor;
    return resolvePrice(
      pricing: ProductPricing(
        productId: id,
        retailMinor: product.priceMinor,
        currencyCode: product.currencyCode,
        roundStepMinor: roundSteps[product.currencyCode] ?? 1,
        levelPrices: {levelId: ?levelPrices[id]},
        specialPrices: {0: ?specialPrices[id]},
      ),
      levels: levels,
      levelId: levelId,
    ).priceMinor;
  }
}

/// A price and where it came from.
class ResolvedPrice {
  const ResolvedPrice(this.priceMinor, this.source);

  final int priceMinor;
  final PriceSource source;

  @override
  bool operator ==(Object other) =>
      other is ResolvedPrice &&
      other.priceMinor == priceMinor &&
      other.source == source;

  @override
  int get hashCode => Object.hash(priceMinor, source);

  @override
  String toString() => 'ResolvedPrice($priceMinor, ${source.db})';
}

/// [minor] rounded half-up to a multiple of [step] (minor units). A price
/// that was not zero never becomes zero: it stops at one step.
int roundToPriceStep(int minor, int step) {
  if (step <= 1 || minor <= 0) return minor;
  final rounded = divRoundHalfUp(BigInt.from(minor), BigInt.from(step)) * step;
  return rounded < step ? step : rounded;
}

/// A level's rule: `retail × (1 + bp/10000)`, rounded ONCE, half-up, to the
/// currency's price step. Zero stays zero ("no price" is not a price to
/// scale); anything else never becomes zero.
int ruledPrice(int retailMinor, int basisPoints, {int stepMinor = 1}) {
  if (retailMinor <= 0) return retailMinor;
  final step = stepMinor < 1 ? 1 : stepMinor;
  final scaled = divRoundHalfUp(
    BigInt.from(retailMinor) * BigInt.from(10000 + basisPoints),
    BigInt.from(10000) * BigInt.from(step),
  );
  final result = scaled * step;
  return result < step ? step : result;
}

/// The price of one package worked out from the base unit's price:
/// `base × factor`, rounded ONCE half-up to a minor unit — or, with
/// [stepMinor] above 1, to that step.
int packagePriceFromBase(
  int baseMinor,
  int factorThousandths, {
  int stepMinor = 1,
}) {
  if (baseMinor <= 0) return 0;
  final step = stepMinor < 1 ? 1 : stepMinor;
  final scaled = divRoundHalfUp(
    BigInt.from(baseMinor) * BigInt.from(factorThousandths),
    BigInt.from(1000) * BigInt.from(step),
  );
  final result = scaled * step;
  // A priced product never has a free package: it stops at one step.
  return result < step ? step : result;
}

/// A quantity of packages in BASE units: `qty × factor`, both in
/// thousandths, rounded half-up to a thousandth (2.5 cartons of 12 = 30).
int baseQuantityThousandths(int qtyThousandths, int factorThousandths) =>
    divRoundHalfUp(
      BigInt.from(qtyThousandths) * BigInt.from(factorThousandths),
      BigInt.from(1000),
    );

/// The base units a RETURN of [returning] packages gives back, when
/// [returnedBefore] packages of the line were returned earlier: the
/// difference of the two running totals, so the returns of a line add up to
/// exactly what was sold however it is returned in parts.
int returnedBaseQuantityThousandths({
  required int factorThousandths,
  required int returnedBefore,
  required int returning,
}) =>
    baseQuantityThousandths(returnedBefore + returning, factorThousandths) -
    baseQuantityThousandths(returnedBefore, factorThousandths);

/// A quantity of base units as packages — for "240 pieces = 20 cartons".
/// Rounded half-up to a thousandth of a package.
int packagesOfBaseQuantity(int baseQtyThousandths, int factorThousandths) {
  if (factorThousandths <= 0) return 0;
  final negative = baseQtyThousandths < 0;
  final value = divRoundHalfUp(
    BigInt.from(baseQtyThousandths.abs()) * BigInt.from(1000),
    BigInt.from(factorThousandths),
  );
  return negative ? -value : value;
}

/// The level actually in force: [levelId] when it is one of [levels] and
/// active, otherwise Retail.
int effectiveLevelId(Map<int, PriceLevel> levels, int? levelId) {
  if (levelId == null) return retailLevelId;
  final level = levels[levelId];
  return level == null || !level.isActive ? retailLevelId : levelId;
}

/// THE PRICE of one base unit ([packageId] null) or of one package of a
/// product, at [levelId], for the customer whose special prices are in
/// [pricing]. See the library comment for the order.
ResolvedPrice resolvePrice({
  required ProductPricing pricing,
  required Map<int, PriceLevel> levels,
  int? levelId,
  int? packageId,
}) {
  final level = effectiveLevelId(levels, levelId);
  final rule = level == retailLevelId ? null : levels[level]?.ruleBasisPoints;
  final step = pricing.roundStepMinor;

  /// [retail] moved to the sale's level by its rule, when it has one.
  int atLevel(int retail) =>
      rule == null ? retail : ruledPrice(retail, rule, stepMinor: step);

  ResolvedPrice base() {
    final special = pricing.specialPrices[0];
    if (special != null) return ResolvedPrice(special, PriceSource.special);
    final own = level == retailLevelId ? null : pricing.levelPrices[level];
    return ResolvedPrice(
      own ?? atLevel(pricing.retailMinor),
      PriceSource.level,
    );
  }

  final package = pricing.packageById(packageId);
  if (package == null) return base();

  final special = pricing.specialPrices[package.id];
  if (special != null) return ResolvedPrice(special, PriceSource.special);
  final own = level == retailLevelId ? null : package.levelPrices[level];
  if (own != null) return ResolvedPrice(own, PriceSource.level);
  final retail = package.priceMinor;
  if (retail != null) return ResolvedPrice(atLevel(retail), PriceSource.level);
  final unit = base();
  return ResolvedPrice(
    packagePriceFromBase(
      unit.priceMinor,
      package.factorThousandths,
      stepMinor: package.roundPrice ? step : 1,
    ),
    unit.source,
  );
}
