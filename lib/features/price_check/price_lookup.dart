import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/features.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/money/exchange.dart';
import '../../core/providers.dart';
import '../../data/repositories/pricing_repository.dart';
import '../../data/repositories/product_repository.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/pricing.dart';
import '../../domain/models/product.dart';
import '../sale/sale_providers.dart';

/// PRICE CHECK (app 1.2.0): scan or type a product and SEE what it costs —
/// at every price level, by every package, and for the customer of the sale
/// in progress. Nothing is sold: this file only READS (the catalog, the
/// price tables), and every price in it comes out of [resolvePrice], the one
/// function that prices a line of a sale. A second way to work a price out
/// would be a second answer to "how much is it?".

/// The shop's switch (Settings → Selling → "Price check"), off until the
/// shop turns it on: the home tile and the item in the sale menu are only
/// there while it is on.
class PriceCheckEnabledNotifier extends AsyncNotifier<bool> {
  @override
  Future<bool> build() => ref
      .watch(settingsRepositoryProvider)
      .getBool(SettingsKeys.priceCheckEnabled);

  /// The switch moves at once; the setting is stored behind it.
  Future<void> set(bool on) async {
    state = AsyncData(on);
    await ref
        .read(settingsRepositoryProvider)
        .setBool(SettingsKeys.priceCheckEnabled, on);
  }
}

final priceCheckEnabledProvider =
    AsyncNotifierProvider<PriceCheckEnabledNotifier, bool>(
      PriceCheckEnabledNotifier.new,
    );

/// What a scanned or typed text turned out to be.
sealed class PriceLookup {
  const PriceLookup();
}

/// One product — and, when the text was the barcode of a PACKAGE, which one.
class PriceLookupFound extends PriceLookup {
  const PriceLookupFound(this.product, {this.packageId});

  final Product product;
  final int? packageId;
}

/// Several products contain the typed text: the seller picks one.
class PriceLookupMatches extends PriceLookup {
  const PriceLookupMatches(this.query, this.products);

  final String query;
  final List<Product> products;
}

class PriceLookupNotFound extends PriceLookup {
  const PriceLookupNotFound(this.query);

  final String query;
}

/// Finds what [raw] means, in the order the sale screen does for a scan or
/// for Enter on its search box (`_submitSearch`) — so a code that sells a
/// product there shows that product here:
///
/// 1. the short code or the barcode of an active product;
/// 2. the barcode of a package (a carton has its own) — packages on only;
/// 3. the product whose name is the text, spelling aside;
/// 4. the barcode of a product the shop put away: the sale would bring it
///    back and sell it, so its price is shown (and nothing is changed);
/// 5. the products that contain the text: the only one, or a list.
Future<PriceLookup> lookUpPrice({
  required ProductRepository products,
  required PricingRepository pricing,
  required String raw,
}) async {
  final query = cleanSaleQuery(raw);
  if (query.isEmpty) return const PriceLookupNotFound('');
  final byCode = await products.getByExactCode(query);
  if (byCode != null) return PriceLookupFound(byCode);
  if (featureOn(Feature.packages)) {
    final hit = await pricing.packageByBarcode(query);
    if (hit != null) {
      return PriceLookupFound(hit.product, packageId: hit.package.id);
    }
  }
  final results = await searchForSale(products, query);
  final exact = results.exactMatch;
  if (exact != null) return PriceLookupFound(exact);
  final hidden = await products.findByBarcode(query);
  if (hidden != null) return PriceLookupFound(hidden);
  if (results.products.length == 1) {
    return PriceLookupFound(results.products.single);
  }
  if (results.products.isNotEmpty) {
    return PriceLookupMatches(query, results.products);
  }
  return PriceLookupNotFound(query);
}

/// The prices of ONE unit a product is sold by: its own unit, or a package.
class PriceQuoteUnit {
  const PriceQuoteUnit({
    this.packageId,
    this.unitName,
    this.factorThousandths,
    required this.priceByLevel,
  });

  /// Null = the product's own (base) unit.
  final int? packageId;

  /// The unit's name in the app language; null for a product without one.
  final String? unitName;

  /// How many base units one package holds (thousandths); null for the base
  /// unit.
  final int? factorThousandths;

  /// level id → the price of one of this unit at that level, for every level
  /// of [PriceQuote.levels].
  final Map<int, int> priceByLevel;

  int get retailMinor => priceByLevel[retailLevelId] ?? 0;
}

/// What the customer of the sale in progress pays for one unit.
class CustomerUnitPrice {
  const CustomerUnitPrice({
    this.packageId,
    required this.priceMinor,
    required this.isSpecial,
  });

  final int? packageId;
  final int priceMinor;

  /// It is this customer's own agreed price, not the price of a level.
  final bool isSpecial;
}

/// The note of a price check opened from a sale with a customer on it.
class CustomerQuote {
  const CustomerQuote({
    required this.name,
    this.level,
    required this.prices,
  });

  final String name;

  /// The price level the sale is on (the customer's own, unless the seller
  /// moved it). Null while price levels are off.
  final PriceLevel? level;

  /// One per [PriceQuote.units], in the same order.
  final List<CustomerUnitPrice> prices;

  CustomerUnitPrice? priceOf(int? packageId) {
    for (final price in prices) {
      if (price.packageId == packageId) return price;
    }
    return null;
  }
}

/// A price in another currency, for the "≈" lines.
class ApproxPrice {
  const ApproxPrice(this.currency, this.amountMinor);

  final Currency currency;
  final int amountMinor;
}

/// Everything the price check shows about one product.
class PriceQuote {
  const PriceQuote({
    required this.product,
    required this.currencyCode,
    this.currency,
    required this.levels,
    required this.units,
    this.scannedPackageId,
    this.customer,
    this.approx = const [],
  });

  final Product product;

  /// The currency of every price here: the product's own.
  final String currencyCode;
  final Currency? currency;

  /// The levels shown, Retail first: only Retail while price levels are off.
  final List<PriceLevel> levels;

  /// The base unit first, then the packages (packages on only).
  final List<PriceQuoteUnit> units;

  /// The barcode scanned was this package's: it is the unit shown big.
  final int? scannedPackageId;

  final CustomerQuote? customer;

  /// The headline price in the base currency and in the extra currencies
  /// the sale shows its total in.
  final List<ApproxPrice> approx;

  PriceQuoteUnit get baseUnit => units.first;

  /// The unit shown big: the scanned package, else the product's own unit.
  PriceQuoteUnit get headlineUnit {
    for (final unit in units) {
      if (unit.packageId != null && unit.packageId == scannedPackageId) {
        return unit;
      }
    }
    return units.first;
  }

  /// The price shown big: Retail, of [headlineUnit].
  int get headlineMinor => headlineUnit.retailMinor;

  /// There is more than one price to tell: a table under the big one.
  bool get hasTable => levels.length > 1 || units.length > 1;
}

/// Builds the quote of [product]. With [forSale] the customer and the price
/// level of the sale in progress are read (the price check was opened from
/// the sale screen): their note is exactly what a tap on the product would
/// put in the cart.
///
/// Reads only. [container] is read before the first await and never
/// written to.
Future<PriceQuote> buildPriceQuote(
  ProviderContainer container, {
  required Product product,
  int? packageId,
  required String languageCode,
  bool forSale = false,
}) async {
  final pricingRepository = container.read(pricingRepositoryProvider);
  final unitsFuture = container.read(saleUnitsProvider.future);
  final contextFuture = container.read(currencyContextProvider.future);
  final allLevelsFuture = container.read(priceLevelsProvider.future);
  final activeLevelsFuture = container.read(activePriceLevelsProvider.future);
  final saleCustomer = forSale && featureOn(Feature.customers)
      ? container.read(saleCustomerProvider)
      : null;
  final saleLevelId = forSale ? container.read(cartProvider).priceLevelId : null;
  // With a customer: the catalog as the SALE reads it — their special
  // prices in it. Asked for here, before the first await.
  final salePricingFuture = saleCustomer == null
      ? null
      : salePricingFor(container, product.id);

  // The catalog's word on the product, without anybody's special prices —
  // or, with price levels and packages both off, just its own price: what
  // the sale puts on a line then.
  final pricing = wholesalePricingOn && product.id != null
      ? await pricingRepository.pricingFor(product.id!) ??
            ProductPricing.plain(product)
      : ProductPricing.plain(product);
  final allLevels = wholesalePricingOn
      ? await allLevelsFuture
      : const <int, PriceLevel>{};
  final levels = featureOn(Feature.priceLevels)
      ? await activeLevelsFuture
      : [
          allLevels[retailLevelId] ??
              const PriceLevel(id: retailLevelId, nameAr: '', nameEn: ''),
        ];
  final units = await unitsFuture;
  final ctx = await contextFuture;

  String? unitName(int? unitId) => units[unitId]?.nameFor(languageCode);

  PriceQuoteUnit unitOf(ProductPackage? package) => PriceQuoteUnit(
    packageId: package?.id,
    unitName: unitName(package == null ? pricing.baseUnitId : package.unitId),
    factorThousandths: package?.factorThousandths,
    priceByLevel: {
      for (final level in levels)
        level.id: resolvePrice(
          pricing: pricing,
          levels: allLevels,
          levelId: level.id,
          packageId: package?.id,
        ).priceMinor,
    },
  );

  final quoteUnits = [
    unitOf(null),
    if (featureOn(Feature.packages))
      for (final package in pricing.packages) unitOf(package),
  ];
  final scanned = featureOn(Feature.packages)
      ? pricing.packageById(packageId)?.id
      : null;

  CustomerQuote? customer;
  final salePricing = await salePricingFuture;
  if (saleCustomer != null && salePricing != null) {
    final level = featureOn(Feature.priceLevels)
        ? salePricing.levels[effectiveLevelId(salePricing.levels, saleLevelId)]
        : null;
    customer = CustomerQuote(
      name: saleCustomer.name,
      level: level,
      prices: [
        for (final unit in quoteUnits)
          () {
            final price = resolvePrice(
              pricing: salePricing.pricing,
              levels: salePricing.levels,
              levelId: saleLevelId,
              packageId: unit.packageId,
            );
            return CustomerUnitPrice(
              packageId: unit.packageId,
              priceMinor: price.priceMinor,
              isSpecial: price.source == PriceSource.special,
            );
          }(),
      ],
    );
  }

  // The big price in the base currency and in the sale's extra currencies,
  // converted the way the cart converts a unit price (`convertMinor`): one
  // rounding.
  final currency = ctx.lookup(pricing.currencyCode);
  final headline = quoteUnits
      .firstWhere(
        (unit) => unit.packageId == scanned,
        orElse: () => quoteUnits.first,
      )
      .retailMinor;
  final approx = <ApproxPrice>[];
  if (currency != null &&
      headline > 0 &&
      ctx.hasUsableRate(currency.code)) {
    for (final code in {ctx.baseCode, ...ctx.extraCodes}) {
      final other = ctx.lookup(code);
      if (other == null ||
          other.code == currency.code ||
          !ctx.hasUsableRate(other.code)) {
        continue;
      }
      approx.add(
        ApproxPrice(
          other,
          convertMinor(
            amountMinor: headline,
            fromDecimals: currency.decimalPlaces,
            fromRate: currency.rate,
            toDecimals: other.decimalPlaces,
            toRate: other.rate,
          ),
        ),
      );
    }
  }

  return PriceQuote(
    product: product,
    currencyCode: pricing.currencyCode,
    currency: currency,
    levels: levels,
    units: quoteUnits,
    scannedPackageId: scanned,
    customer: customer,
    approx: approx,
  );
}
