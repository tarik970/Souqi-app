/// The sale cart: an immutable value object plus the pure math that turns it
/// into totals. No Flutter, no database — everything here is unit-testable.
///
/// Money is INTEGER minor units of its own currency, quantities are INTEGER
/// thousandths. Every line keeps its price in the PRODUCT's currency; the
/// conversion to the invoice currency happens in [computeCartTotals] using the
/// currencies' current exact rates, so updating a rate re-prices the whole
/// cart with no stored state to refresh.
library;

import '../../core/money/exchange.dart';
import '../../core/money/quantity.dart';
import '../../core/utils/normalize.dart';
import 'currency.dart';
import 'pricing.dart';
import 'product.dart';
import 'tax.dart';

enum DiscountType {
  amount('AMOUNT'),
  percent('PERCENT');

  const DiscountType(this.db);

  final String db;

  static DiscountType fromDb(String value) =>
      values.firstWhere((t) => t.db == value);
}

/// A per-invoice discount: either a fixed amount in the invoice currency's
/// minor units, or a percentage in basis points (1000 = 10.00%).
class Discount {
  const Discount.amount(this.value)
      : type = DiscountType.amount,
        assert(value >= 0, 'discount amount must be >= 0');

  const Discount.percent(this.value)
      : type = DiscountType.percent,
        assert(value >= 0 && value <= 10000, 'basis points must be 0..10000');

  const Discount._(this.type, this.value);

  final DiscountType type;

  /// Minor units for [DiscountType.amount], basis points for
  /// [DiscountType.percent].
  final int value;

  static Discount fromDb(String type, int value) =>
      Discount._(DiscountType.fromDb(type), value);

  bool get isZero => value == 0;

  @override
  bool operator ==(Object other) =>
      other is Discount && other.type == type && other.value == value;

  @override
  int get hashCode => Object.hash(type, value);
}

/// One cart line. [id] is assigned by [Cart.add]; callers build lines with the
/// default id of 0.
class CartLine {
  const CartLine({
    this.id = 0,
    this.productId,
    required this.name,
    this.code,
    this.kind = ProductKind.goods,
    this.unitId,
    this.unitName,
    required this.unitPriceMinor,
    required this.priceCurrencyCode,
    required this.qtyThousandths,
    this.saveAsProduct = false,
    this.listPriceMinor,
    this.listCurrencyCode,
    this.listUnitId,
    this.requiresAccount = false,
    this.codeStock = false,
    this.barcode,
    this.packageId,
    this.packageFactorThousandths,
    this.baseUnitName,
    this.priceSource,
    this.listSource,
    this.alsoSetRetail = false,
    this.taxRateBp,
    this.locationId,
  });

  /// The place THIS LINE takes its goods from (app 2.0.5), chosen on the
  /// line; null = where the sale takes them from.
  final int? locationId;

  /// The product's own tax rate in basis points (2000 = 20 %), or null for
  /// the shop's default rate — and for every line while the tax is off
  /// (see lib/domain/models/tax.dart).
  final int? taxRateBp;

  // --- Wholesale (all null / false unless the features are on) ------------

  /// The package this line sells ("كرتونة" of 12), or null for the base
  /// unit. [unitId] / [unitName] are then the package's unit, the quantity
  /// is in packages and the price is for one package.
  final int? packageId;

  /// Base units in one package, in thousandths. Null without a package.
  final int? packageFactorThousandths;

  /// The product's own unit ("قطعة") — what the quantity of a package line
  /// is counted in for the statistics.
  final String? baseUnitName;

  /// Where [unitPriceMinor] came from. Null = not tracked (price levels
  /// off): the invoice then stores nothing about it.
  final PriceSource? priceSource;

  /// Where [listPriceMinor] came from: a level's price, or the customer's
  /// special price — which a price typed over it is never written back to.
  final PriceSource? listSource;

  /// For a typed item sold at a level above Retail: the product made on
  /// save gets this price as its Retail price too.
  final bool alsoSetRetail;

  /// The seller typed this line's price: it survives a change of customer
  /// or price level.
  bool get isManualPrice => priceSource == PriceSource.manual;

  /// The quantity in BASE units (a line sold by the package), or the
  /// quantity itself.
  int get baseQtyThousandths => packageFactorThousandths == null
      ? qtyThousandths
      : baseQuantityThousandths(qtyThousandths, packageFactorThousandths!);

  /// Stable identity inside one cart (not a database id).
  final int id;

  /// Null for an item typed directly into the sale ("type-to-sell") that is
  /// not a saved product yet.
  final int? productId;

  final String name;
  final String? code;
  final ProductKind kind;

  /// The unit behind [unitName]. Only needed for an item typed into the sale,
  /// so the product created from it gets the same unit.
  final int? unitId;
  final String? unitName;

  /// Unit price in minor units of [priceCurrencyCode]. Editable per sale.
  final int unitPriceMinor;
  final String priceCurrencyCode;
  final int qtyThousandths;

  /// For a typed item ([productId] null): save it as a product when the
  /// invoice is saved. False = sold once, nothing is added to the catalog.
  final bool saveAsProduct;

  /// The saved product's price and currency when the line was added. Null for
  /// a typed item. Lets the cart tell a price the seller changed from one
  /// that simply is the product's price.
  final int? listPriceMinor;
  final String? listCurrencyCode;

  /// The unit the product's saved price is FOR (null = the product has
  /// none). A price typed for another unit — the same sugar by the bag
  /// instead of by the kilo — is this sale's price, never the product's.
  final int? listUnitId;

  /// The product is marked "requires customer account": the sale cannot be
  /// saved until a customer's card / account is attached to it.
  final bool requiresAccount;

  /// The product is "sold from code stock": every unit sold takes one
  /// prepaid card code when the invoice is saved. Such a line is sold in
  /// whole cards and never beyond what is in stock.
  final bool codeStock;

  /// For a typed item started from an unknown barcode ("new product with
  /// this barcode"): the product created on save gets it.
  final String? barcode;

  /// A typed item that becomes a product when the invoice is saved.
  bool get createsProduct => productId == null && saveAsProduct;

  /// The seller changed the unit price of a saved product, still in the
  /// product's own currency. With "update product price from sales" on, this
  /// price replaces the product's saved one when the invoice is saved.
  ///
  /// A price of zero never counts: giving an item away must not wipe the
  /// price the shop normally sells it for.
  bool get hasPriceOverride =>
      productId != null &&
      listPriceMinor != null &&
      listCurrencyCode == priceCurrencyCode &&
      // A price typed over a customer's SPECIAL price is this sale's.
      listSource != PriceSource.special &&
      (listUnitId == null || unitId == listUnitId) &&
      unitPriceMinor != listPriceMinor &&
      unitPriceMinor > 0;

  /// Same saved product, same unit, same unit price, same currency →
  /// quantities merge.
  ///
  /// Typed items that become a product on save merge the same way when their
  /// names are the same name ([normalizeName]: "أرز" and "ارز", "قهوة" and
  /// "قهوه"): they are going to be ONE product, so they are one line. Typed
  /// items sold once and not saved (a quick item, "don't save") never merge.
  ///
  /// The unit is part of it because the quantity sheet can change it per line:
  /// 2 bags and 3 kg of the same sugar are two rows, not five of something.
  bool mergesWith(CartLine other) {
    if (other.unitId != unitId ||
        other.packageId != packageId ||
        other.locationId != locationId ||
        other.unitPriceMinor != unitPriceMinor ||
        other.priceCurrencyCode != priceCurrencyCode) {
      return false;
    }
    if (productId != null) return other.productId == productId;
    return other.productId == null &&
        createsProduct &&
        other.createsProduct &&
        other.kind == kind &&
        (barcode == null || other.barcode == null || barcode == other.barcode) &&
        isSameName(other.name);
  }

  /// [name] is this line's name once spelling is ignored ([normalizeName]).
  bool isSameName(String name) {
    final mine = normalizeName(this.name);
    return mine.isNotEmpty && mine == normalizeName(name);
  }

  CartLine copyWith({
    int? id,
    int? Function()? productId,
    String? name,
    String? Function()? code,
    ProductKind? kind,
    int? Function()? unitId,
    String? Function()? unitName,
    int? unitPriceMinor,
    String? priceCurrencyCode,
    int? qtyThousandths,
    bool? saveAsProduct,
    String? Function()? barcode,
    int? Function()? packageId,
    int? Function()? packageFactorThousandths,
    String? Function()? baseUnitName,
    PriceSource? Function()? priceSource,
    bool? alsoSetRetail,
    int? Function()? locationId,
  }) {
    return CartLine(
      id: id ?? this.id,
      productId: productId != null ? productId() : this.productId,
      name: name ?? this.name,
      code: code != null ? code() : this.code,
      kind: kind ?? this.kind,
      unitId: unitId != null ? unitId() : this.unitId,
      unitName: unitName != null ? unitName() : this.unitName,
      unitPriceMinor: unitPriceMinor ?? this.unitPriceMinor,
      priceCurrencyCode: priceCurrencyCode ?? this.priceCurrencyCode,
      qtyThousandths: qtyThousandths ?? this.qtyThousandths,
      saveAsProduct: saveAsProduct ?? this.saveAsProduct,
      listPriceMinor: listPriceMinor,
      listCurrencyCode: listCurrencyCode,
      listUnitId: listUnitId,
      requiresAccount: requiresAccount,
      codeStock: codeStock,
      barcode: barcode != null ? barcode() : this.barcode,
      packageId: packageId != null ? packageId() : this.packageId,
      packageFactorThousandths: packageFactorThousandths != null
          ? packageFactorThousandths()
          : this.packageFactorThousandths,
      baseUnitName: baseUnitName != null ? baseUnitName() : this.baseUnitName,
      priceSource: priceSource != null ? priceSource() : this.priceSource,
      listSource: listSource,
      alsoSetRetail: alsoSetRetail ?? this.alsoSetRetail,
      taxRateBp: taxRateBp,
      locationId: locationId != null ? locationId() : this.locationId,
    );
  }

  /// This line with a new LIST price — the price the catalog gives it now,
  /// for the sale's level and customer. [keepPrice]: the seller's own price
  /// stays (a manual line), only what it is compared with changes.
  CartLine withListPrice(
    ResolvedPrice list, {
    required String currencyCode,
    required int? unitId,
    bool keepPrice = false,
  }) =>
      CartLine(
        id: id,
        productId: productId,
        name: name,
        code: code,
        kind: kind,
        unitId: this.unitId,
        unitName: unitName,
        unitPriceMinor: keepPrice ? unitPriceMinor : list.priceMinor,
        priceCurrencyCode: keepPrice ? priceCurrencyCode : currencyCode,
        qtyThousandths: qtyThousandths,
        saveAsProduct: saveAsProduct,
        listPriceMinor: list.priceMinor,
        listCurrencyCode: currencyCode,
        listUnitId: unitId,
        requiresAccount: requiresAccount,
        codeStock: codeStock,
        barcode: barcode,
        packageId: packageId,
        packageFactorThousandths: packageFactorThousandths,
        baseUnitName: baseUnitName,
        priceSource: keepPrice ? PriceSource.manual : list.source,
        listSource: list.source,
        alsoSetRetail: alsoSetRetail,
        taxRateBp: taxRateBp,
        locationId: locationId,
      );

  /// [other] folded into this line: the quantities add up. A typed item
  /// keeps its own name (the spelling the seller typed first) and takes the
  /// other line's barcode when it had none.
  CartLine absorb(CartLine other) => copyWith(
        qtyThousandths: qtyThousandths + other.qtyThousandths,
        barcode: barcode == null && other.barcode != null
            ? () => other.barcode
            : null,
      );
}

/// Everything the cart math needs to know about currencies: the live table,
/// which code is base, and up to two optional extra display currencies.
class CurrencyContext {
  const CurrencyContext({
    required this.byCode,
    required this.baseCode,
    this.extraCodes = const [],
    this.tax = TaxConfig.off,
  });

  CurrencyContext.of(
    Iterable<Currency> currencies, {
    required this.baseCode,
    this.extraCodes = const [],
    this.tax = TaxConfig.off,
  }) : byCode = {for (final c in currencies) c.code: c};

  /// The shop's tax settings (app 1.1.1): off unless the owner turned the
  /// tax display on. Travels with the currencies because the cart math
  /// needs both, and nothing else.
  final TaxConfig tax;

  final Map<String, Currency> byCode;
  final String baseCode;

  /// Extra currencies shown under the main total (max 2, see invoice settings).
  final List<String> extraCodes;

  Currency get base => require(baseCode);

  Currency? lookup(String code) => byCode[code];

  Currency require(String code) {
    final currency = byCode[code];
    if (currency == null) {
      throw ArgumentError.value(code, 'code', 'unknown currency');
    }
    return currency;
  }

  /// A currency may be used in a sale only once its rate has been entered.
  /// The base currency is always usable (its rate is 1/1 by definition).
  bool hasUsableRate(String code) {
    if (code == baseCode) return true;
    return byCode[code]?.rateUpdatedAt != null;
  }
}

/// The cart. Every mutator returns a new instance.
class Cart {
  const Cart({
    this.lines = const [],
    this.discount,
    this.invoiceCurrencyCode,
    this.nextLineId = 1,
    this.priceLevelId,
  });

  /// The price level of this sale (wholesale). Null = Retail — and always
  /// null while price levels are off.
  final int? priceLevelId;

  final List<CartLine> lines;

  /// Null when no discount is set (or the discount feature is off).
  final Discount? discount;

  /// Null means "follow the base currency", which is the default per sale.
  final String? invoiceCurrencyCode;

  final int nextLineId;

  bool get isEmpty => lines.isEmpty;
  bool get isNotEmpty => lines.isNotEmpty;

  String effectiveCurrencyCode(CurrencyContext ctx) =>
      invoiceCurrencyCode ?? ctx.baseCode;

  /// The lines that cannot be sold without a customer account attached
  /// (products marked "requires customer account"). While this is not empty
  /// and the sale has no account, the sale must not be saved.
  List<CartLine> get linesRequiringAccount =>
      [for (final line in lines) if (line.requiresAccount) line];

  /// Whole cards each "sold from code stock" product has in this cart, by
  /// product id — summed over its lines, because the same card at two
  /// prices is two lines drawing on one stock.
  Map<int, int> get codeStockQuantities {
    final wanted = <int, int>{};
    for (final line in lines) {
      final id = line.productId;
      if (!line.codeStock || id == null) continue;
      // Rounded up: half a card still needs a whole one to exist.
      wanted[id] = (wanted[id] ?? 0) + (line.qtyThousandths + 999) ~/ 1000;
    }
    return wanted;
  }

  CartLine? lineById(int id) {
    for (final line in lines) {
      if (line.id == id) return line;
    }
    return null;
  }

  /// Adds [line], merging into an existing line when [CartLine.mergesWith]
  /// says they are the same product at the same price.
  Cart add(CartLine line) {
    if (line.qtyThousandths <= 0) {
      throw ArgumentError.value(
          line.qtyThousandths, 'qtyThousandths', 'must be > 0');
    }
    final index = lines.indexWhere((l) => l.mergesWith(line));
    if (index >= 0) {
      return _copy(lines: [...lines]..[index] = lines[index].absorb(line));
    }
    return _copy(
      lines: [...lines, line.copyWith(id: nextLineId)],
      nextLineId: nextLineId + 1,
    );
  }

  /// Replaces the line with the same [CartLine.id]. If the edit makes it
  /// identical to another line, the two fold together at the earlier
  /// position. Unknown ids are ignored.
  Cart replace(CartLine line) {
    if (line.qtyThousandths <= 0) {
      throw ArgumentError.value(
          line.qtyThousandths, 'qtyThousandths', 'must be > 0');
    }
    final index = lines.indexWhere((l) => l.id == line.id);
    if (index < 0) return this;
    final updated = [...lines]..[index] = line;
    final twin = updated.indexWhere(
      (l) => l.id != line.id && l.mergesWith(line),
    );
    if (twin < 0) return _copy(lines: updated);
    updated[twin] = updated[twin].absorb(line);
    updated.removeWhere((l) => l.id == line.id);
    return _copy(lines: updated);
  }

  Cart setQuantity(int lineId, int qtyThousandths) {
    final line = lineById(lineId);
    if (line == null) return this;
    if (qtyThousandths <= 0) return remove(lineId);
    return replace(line.copyWith(qtyThousandths: qtyThousandths));
  }

  Cart remove(int lineId) =>
      _copy(lines: lines.where((l) => l.id != lineId).toList());

  /// Empties the lines and the discount but keeps the chosen invoice currency
  /// and the line-id sequence.
  Cart clear() => Cart(
        invoiceCurrencyCode: invoiceCurrencyCode,
        nextLineId: nextLineId,
        priceLevelId: priceLevelId,
      );

  Cart withDiscount(Discount? discount) => Cart(
        lines: lines,
        discount: discount,
        invoiceCurrencyCode: invoiceCurrencyCode,
        nextLineId: nextLineId,
        priceLevelId: priceLevelId,
      );

  /// The sale moves to another price level ([levelId] null = Retail) and
  /// its lines are priced again from [pricing] (by product id): every line
  /// of a saved product takes the price the catalog gives it at that level
  /// for this customer — EXCEPT the lines whose price the seller typed,
  /// which keep it ([CartLine.isManualPrice]). Lines of products missing
  /// from [pricing], typed items and quick items are left alone.
  ///
  /// Also the way a change of CUSTOMER re-prices the cart: same level or
  /// not, [pricing] then carries the new customer's special prices.
  Cart repriced({
    required int? levelId,
    required Map<int, ProductPricing> pricing,
    required Map<int, PriceLevel> levels,
  }) =>
      Cart(
        lines: [
          for (final line in lines)
            _repricedLine(line, levelId, pricing[line.productId], levels),
        ],
        discount: discount,
        invoiceCurrencyCode: invoiceCurrencyCode,
        nextLineId: nextLineId,
        priceLevelId: levelId,
      );

  static CartLine _repricedLine(
    CartLine line,
    int? levelId,
    ProductPricing? pricing,
    Map<int, PriceLevel> levels,
  ) {
    if (pricing == null || line.productId == null) return line;
    // The package may have been removed from the product since: the line
    // then stays what it was sold as, at its own price.
    if (line.packageId != null &&
        pricing.packageById(line.packageId) == null) {
      return line;
    }
    final list = resolvePrice(
      pricing: pricing,
      levels: levels,
      levelId: levelId,
      packageId: line.packageId,
    );
    return line.withListPrice(
      list,
      currencyCode: pricing.currencyCode,
      unitId: line.listUnitId,
      // A price in another currency than the product's was typed too.
      keepPrice: line.isManualPrice ||
          line.priceCurrencyCode != pricing.currencyCode,
    );
  }

  /// An AMOUNT discount is in the invoice currency and does not survive a
  /// change of it: 5,000 (pounds) read as 50.00 dollars would wipe the
  /// total out. It is dropped — like the cash received — and typed again;
  /// a percentage stays.
  Cart withInvoiceCurrency(String? code) => Cart(
        lines: lines,
        discount: code != invoiceCurrencyCode &&
                discount?.type == DiscountType.amount
            ? null
            : discount,
        invoiceCurrencyCode: code,
        nextLineId: nextLineId,
        priceLevelId: priceLevelId,
      );

  Cart _copy({List<CartLine>? lines, int? nextLineId}) => Cart(
        lines: lines ?? this.lines,
        discount: discount,
        invoiceCurrencyCode: invoiceCurrencyCode,
        nextLineId: nextLineId ?? this.nextLineId,
        priceLevelId: priceLevelId,
      );
}

/// One line priced into the invoice currency.
class LineTotals {
  const LineTotals({
    required this.line,
    required this.unitPriceMinor,
    required this.lineTotalMinor,
    required this.origDecimals,
    required this.origRate,
    this.taxRateBp = 0,
  });

  final CartLine line;

  /// The tax rate this line is taxed at, in basis points: the product's own
  /// or the shop's default. 0 while the tax is off.
  final int taxRateBp;

  /// Unit price converted into the invoice currency's minor units, rounded on
  /// its own. DISPLAY ONLY — [lineTotalMinor] is not derived from it.
  final int unitPriceMinor;

  /// The line total in the invoice currency: price × quantity × rate with a
  /// single rounding step, so the per-unit rounding error is not multiplied
  /// by the quantity. Equals `round(price * qty / 1000)` when the line's
  /// currency is already the invoice currency.
  final int lineTotalMinor;

  /// Snapshot of the original currency's decimals and rate to base.
  final int origDecimals;
  final RateFraction origRate;
}

/// The invoice total expressed in one extra display currency.
class ExtraTotal {
  const ExtraTotal({required this.currency, required this.totalMinor});

  final Currency currency;
  final int totalMinor;
}

/// The fully computed cart.
class CartTotals {
  const CartTotals({
    required this.currency,
    required this.baseCurrency,
    required this.lines,
    required this.subtotalMinor,
    required this.discountMinor,
    required this.totalMinor,
    required this.totalBaseMinor,
    required this.extraTotals,
    required this.currenciesNeedingRate,
    this.tax,
  });

  /// The tax of this sale, per rate; null while the tax is off. With
  /// prices that EXCLUDE the tax, [totalMinor] is subtotal − discount + the
  /// tax; with prices that include it the total is what it always was.
  final TaxBreakdown? tax;

  int get taxMinor => tax?.taxMinor ?? 0;

  /// The total this cart would have with [discountMinor] in place of its
  /// own discount — the live preview of the discount sheet. With prices
  /// that EXCLUDE the tax, the tax is worked out again on the discounted
  /// amounts, exactly as [computeCartTotals] does.
  int totalWithDiscount(int discountMinor) {
    final net = subtotalMinor - discountMinor;
    final own = tax;
    if (own == null || own.mode != TaxMode.excluded) return net;
    return net +
        computeTax(
          mode: own.mode,
          lines: [
            for (final line in lines) (line.taxRateBp, line.lineTotalMinor),
          ],
          subtotalMinor: subtotalMinor,
          discountMinor: discountMinor,
        ).taxMinor;
  }

  /// The invoice currency.
  final Currency currency;
  final Currency baseCurrency;
  final List<LineTotals> lines;
  final int subtotalMinor;

  /// Never larger than [subtotalMinor], so [totalMinor] is never negative.
  final int discountMinor;
  final int totalMinor;
  final int totalBaseMinor;
  final List<ExtraTotal> extraTotals;

  /// Currencies used by this cart whose rate has never been entered. While
  /// this is not empty the sale must not be saved.
  final List<Currency> currenciesNeedingRate;

  bool get isEmpty => lines.isEmpty;
  bool get isNotEmpty => lines.isNotEmpty;
}

/// Prices every line into the invoice currency and sums the cart.
///
/// Per line, two independent numbers — the same two the invoice stores and
/// the receipt prints:
/// - the unit price converted into the invoice currency, rounded on its own,
///   shown to the customer;
/// - the line total, where price × quantity × rate run through ONE BigInt
///   fraction with a single half-up rounding step. The total is never
///   `displayedUnitPrice × qty`: that would multiply the per-unit rounding
///   error by the quantity.
///
/// So a receipt can legitimately read "0.38 × 10 = 3.85" when the line was
/// priced in another currency; the total is the honest conversion of
/// 10 × 5000 SYP, and the unit price is the rounded display of one unit.
CartTotals computeCartTotals(Cart cart, CurrencyContext ctx) {
  final invoice = ctx.require(cart.effectiveCurrencyCode(ctx));
  final base = ctx.base;

  final needRate = <String, Currency>{};
  if (!ctx.hasUsableRate(invoice.code)) {
    needRate[invoice.code] = invoice;
  }

  final lineTotals = <LineTotals>[];
  var subtotal = 0;
  for (final line in cart.lines) {
    final from = ctx.require(line.priceCurrencyCode);
    if (!ctx.hasUsableRate(from.code)) {
      needRate[from.code] = from;
    }
    final unitPrice = convertMinor(
      amountMinor: line.unitPriceMinor,
      fromDecimals: from.decimalPlaces,
      fromRate: from.rate,
      toDecimals: invoice.decimalPlaces,
      toRate: invoice.rate,
    );
    final total = convertLineTotalMinor(
      unitPriceMinor: line.unitPriceMinor,
      qtyThousandths: line.qtyThousandths,
      fromDecimals: from.decimalPlaces,
      fromRate: from.rate,
      toDecimals: invoice.decimalPlaces,
      toRate: invoice.rate,
    );
    subtotal += total;
    lineTotals.add(LineTotals(
      line: line,
      unitPriceMinor: unitPrice,
      lineTotalMinor: total,
      origDecimals: from.decimalPlaces,
      origRate: from.rate,
      taxRateBp: ctx.tax.enabled ? ctx.tax.rateFor(line.taxRateBp) : 0,
    ));
  }

  var discountMinor = 0;
  final discount = cart.discount;
  if (discount != null) {
    discountMinor = switch (discount.type) {
      DiscountType.amount => discount.value,
      DiscountType.percent => percentDiscountMinor(
          subtotalMinor: subtotal,
          basisPoints: discount.value,
        ),
    };
    if (discountMinor > subtotal) discountMinor = subtotal;
  }
  // THE TAX, per rate group, after the discount (lib/domain/models/tax.dart).
  final taxMode = ctx.tax.mode;
  final tax = taxMode == null
      ? null
      : computeTax(
          mode: taxMode,
          lines: [
            for (final line in lineTotals)
              (line.taxRateBp, line.lineTotalMinor),
          ],
          subtotalMinor: subtotal,
          discountMinor: discountMinor,
        );
  final total = subtotal -
      discountMinor +
      (taxMode == TaxMode.excluded ? tax!.taxMinor : 0);

  final totalBase = convertMinor(
    amountMinor: total,
    fromDecimals: invoice.decimalPlaces,
    fromRate: invoice.rate,
    toDecimals: base.decimalPlaces,
    toRate: base.rate,
  );

  final extras = <ExtraTotal>[];
  for (final code in ctx.extraCodes.take(2)) {
    final extra = ctx.lookup(code);
    if (extra == null || extra.code == invoice.code) continue;
    if (!ctx.hasUsableRate(extra.code)) continue;
    extras.add(ExtraTotal(
      currency: extra,
      totalMinor: convertMinor(
        amountMinor: total,
        fromDecimals: invoice.decimalPlaces,
        fromRate: invoice.rate,
        toDecimals: extra.decimalPlaces,
        toRate: extra.rate,
      ),
    ));
  }

  return CartTotals(
    currency: invoice,
    baseCurrency: base,
    lines: lineTotals,
    subtotalMinor: subtotal,
    discountMinor: discountMinor,
    totalMinor: total,
    totalBaseMinor: totalBase,
    extraTotals: extras,
    currenciesNeedingRate: needRate.values.toList(),
    tax: tax,
  );
}
