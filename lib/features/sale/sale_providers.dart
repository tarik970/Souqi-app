import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/features.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/providers.dart';
import '../../core/utils/barcode.dart';
import '../../core/utils/normalize.dart';
import '../../data/repositories/product_repository.dart';
import '../../domain/models/cart.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/product.dart';
import '../../domain/models/unit.dart';
import '../invoice/invoice_providers.dart';
import '../vouchers/voucher_providers.dart';

/// Up to two extra currencies shown under the invoice total. One source of
/// truth: the invoice settings (edited there, or by the sale screen's
/// "secondary total" shortcut).
final extraTotalCurrenciesProvider = FutureProvider<List<String>>(
  (ref) async {
    // One currency only: no "≈" totals in others.
    if (!featureOn(Feature.multiCurrency)) return const <String>[];
    return ref.watch(
      invoiceSettingsProvider
          .selectAsync((settings) => settings.extraCurrencies),
    );
  },
);

/// Currency table + base code + extra display currencies, everything the cart
/// math needs. Rebuilt whenever a rate changes.
final currencyContextProvider = FutureProvider<CurrencyContext>((ref) async {
  final currencies = await ref.watch(currenciesProvider.future);
  final baseCode = await ref.watch(baseCurrencyCodeProvider.future);
  final extras = await ref.watch(extraTotalCurrenciesProvider.future);
  return CurrencyContext.of(currencies, baseCode: baseCode, extraCodes: extras);
});

/// Active currencies that can be picked as the invoice currency: the base
/// currency plus every active currency whose rate has been entered.
///
/// Without the multi-currency feature that is the base currency alone —
/// and with one currency to offer, every picker that reads this list (the
/// invoice currency, the price currency of a typed item, the currency of a
/// payment) is simply not shown. A product priced in another currency
/// before still sells: the conversion needs no picker.
final sellableCurrenciesProvider = Provider<List<Currency>>((ref) {
  final ctx = ref.watch(currencyContextProvider).value;
  if (ctx == null) return const [];
  if (!featureOn(Feature.multiCurrency)) return [ctx.base];
  return [
    for (final c in ctx.byCode.values)
      if (c.isActive && ctx.hasUsableRate(c.code)) c,
  ]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
});

/// The cash the customer handed over for the sale in progress, typed into
/// the optional "cash received" field of the totals panel — only ever used
/// to show the change to give back; it is not stored with the invoice.
class CashReceived {
  const CashReceived({required this.amountMinor, required this.currencyCode});

  /// In minor units of [currencyCode] — the invoice currency it was typed
  /// in. Changing the invoice currency makes it meaningless, and the panel
  /// then shows the field empty again.
  final int amountMinor;
  final String currencyCode;
}

class CashReceivedNotifier extends Notifier<CashReceived?> {
  @override
  CashReceived? build() => null;

  void set(CashReceived? value) => state = value;

  void clear() => state = null;
}

final cashReceivedProvider =
    NotifierProvider<CashReceivedNotifier, CashReceived?>(
  CashReceivedNotifier.new,
);

class CartNotifier extends Notifier<Cart> {
  @override
  Cart build() => const Cart();

  void add(CartLine line) => state = state.add(line);

  void replace(CartLine line) => state = state.replace(line);

  void setQuantity(int lineId, int qtyThousandths) =>
      state = state.setQuantity(lineId, qtyThousandths);

  void remove(int lineId) => state = state.remove(lineId);

  void clear() {
    state = state.clear();
    // The money on the counter belonged to that cart.
    ref.read(cashReceivedProvider.notifier).clear();
  }

  void setDiscount(Discount? discount) =>
      state = state.withDiscount(featureOn(Feature.discount) ? discount : null);

  void setInvoiceCurrency(String? code) =>
      state = state.withInvoiceCurrency(code);

  /// Starts a brand-new sale: no lines, no discount, invoice currency back to
  /// the base currency.
  void reset() {
    state = const Cart();
    ref.read(cashReceivedProvider.notifier).clear();
  }
}

final cartProvider = NotifierProvider<CartNotifier, Cart>(CartNotifier.new);

/// The customer (and card / account) attached to the sale in progress, or
/// null. Lives beside the cart and for exactly as long: set from the sale
/// screen's Customer chip or by "Renew", cleared when the sale is saved.
class SaleCustomerNotifier extends Notifier<SaleCustomer?> {
  @override
  SaleCustomer? build() => null;

  void attach(SaleCustomer customer) =>
      state = featureOn(Feature.customers) ? customer : null;

  void clear() => state = null;
}

final saleCustomerProvider =
    NotifierProvider<SaleCustomerNotifier, SaleCustomer?>(
  SaleCustomerNotifier.new,
);

/// The first product in the cart that cannot be sold yet because it is
/// marked "requires customer account" and no account is attached. Null when
/// the sale may be saved as far as accounts are concerned.
final accountBlockerProvider = Provider<CartLine?>((ref) {
  if (!featureOn(Feature.accounts)) return null;
  if (ref.watch(saleCustomerProvider)?.hasAccount ?? false) return null;
  return ref.watch(cartProvider).linesRequiringAccount.firstOrNull;
});

/// A card product in the cart that the code stock cannot cover.
class CodeStockShortage {
  const CodeStockShortage({
    required this.productId,
    required this.name,
    required this.wanted,
    required this.available,
  });

  final int productId;
  final String name;

  /// Cards of this product in the cart, over all its lines.
  final int wanted;
  final int available;
}

/// The first product in the cart that asks for more cards than there are
/// codes to sell. Null when the sale may be saved as far as stock goes.
///
/// The sheet that sets the quantity already refuses to go over; this is for
/// what gets past it — a renewal that drops its package straight into the
/// cart, a code typed with Enter, stock sold from under an open cart. And
/// whatever gets past this is stopped by the save itself, in its
/// transaction.
final codeStockShortageProvider = Provider<CodeStockShortage?>((ref) {
  if (!featureOn(Feature.vouchers)) return null;
  final cart = ref.watch(cartProvider);
  final wanted = cart.codeStockQuantities;
  if (wanted.isEmpty) return null;
  final stock = ref.watch(voucherAvailabilityProvider).value;
  if (stock == null) return null; // still loading: the save decides
  for (final line in cart.lines) {
    final id = line.productId;
    if (!line.codeStock || id == null) continue;
    final have = stock[id] ?? 0;
    if (wanted[id]! > have) {
      return CodeStockShortage(
        productId: id,
        name: line.name,
        wanted: wanted[id]!,
        available: have,
      );
    }
  }
  return null;
});

/// A saved product as a cart line. [unitName] is the unit's name snapshot in
/// the app language (GOODS only).
CartLine cartLineForProduct(
  Product product, {
  String? unitName,
  int qtyThousandths = 1000,
}) =>
    CartLine(
      productId: product.id,
      name: product.name,
      code: product.code,
      kind: product.kind,
      unitId: product.unitId,
      unitName: product.unitId == null ? null : unitName,
      unitPriceMinor: product.priceMinor,
      priceCurrencyCode: product.currencyCode,
      qtyThousandths: qtyThousandths,
      // What the product costs right now, so the cart can tell when the
      // seller changes the price ("remember last price").
      listPriceMinor: product.priceMinor,
      listCurrencyCode: product.currencyCode,
      listUnitId: product.unitId,
      requiresAccount: featureOn(Feature.accounts) && product.requiresAccount,
      codeStock: featureOn(Feature.vouchers) &&
          product.kind == ProductKind.service &&
          product.soldFromCodeStock,
    );

/// The computed cart. Null while the currency table is still loading.
final cartTotalsProvider = Provider<CartTotals?>((ref) {
  final ctx = ref.watch(currencyContextProvider).value;
  if (ctx == null) return null;
  return computeCartTotals(ref.watch(cartProvider), ctx);
});

/// The "type-to-sell" switches from the Settings screen. All on by default.
class SaleSettings {
  const SaleSettings({
    this.saveNewItems = true,
    this.updatePrices = true,
    this.autoFavorites = true,
    this.cashReceivedField = false,
  });

  /// An item typed during a sale becomes a product when the invoice is saved.
  final bool saveNewItems;

  /// A unit price changed during a sale becomes the product's saved price.
  final bool updatePrices;

  /// The favorites bar is topped up with the best sellers of the last 30 days.
  final bool autoFavorites;

  /// The totals panel shows a small "cash received" field that works out the
  /// change to give back. Off by default.
  final bool cashReceivedField;

  SaleSettings copyWith({
    bool? saveNewItems,
    bool? updatePrices,
    bool? autoFavorites,
    bool? cashReceivedField,
  }) =>
      SaleSettings(
        saveNewItems: saveNewItems ?? this.saveNewItems,
        updatePrices: updatePrices ?? this.updatePrices,
        autoFavorites: autoFavorites ?? this.autoFavorites,
        cashReceivedField: cashReceivedField ?? this.cashReceivedField,
      );
}

class SaleSettingsNotifier extends AsyncNotifier<SaleSettings> {
  @override
  Future<SaleSettings> build() async {
    final settings = ref.watch(settingsRepositoryProvider);
    return SaleSettings(
      saveNewItems:
          await settings.getBool(SettingsKeys.saveNewItemsAsProducts),
      updatePrices:
          await settings.getBool(SettingsKeys.updateProductPriceFromSales),
      autoFavorites: await settings.getBool(SettingsKeys.autoFavorites),
      cashReceivedField: await settings.getBool(SettingsKeys.showCashReceived),
    );
  }

  /// Applies the change to the state first (the switch moves at once), then
  /// persists it.
  Future<void> change(SaleSettings Function(SaleSettings current) update) async {
    final next = update(await future);
    state = AsyncData(next);
    await ref.read(settingsRepositoryProvider).setMany({
      SettingsKeys.saveNewItemsAsProducts: next.saveNewItems ? '1' : '0',
      SettingsKeys.updateProductPriceFromSales: next.updatePrices ? '1' : '0',
      SettingsKeys.autoFavorites: next.autoFavorites ? '1' : '0',
      SettingsKeys.showCashReceived: next.cashReceivedField ? '1' : '0',
    });
  }
}

final saleSettingsProvider =
    AsyncNotifierProvider<SaleSettingsNotifier, SaleSettings>(
  SaleSettingsNotifier.new,
);

/// The favorites bar: starred products first, then (unless switched off) the
/// most-sold products of the last 30 days, up to 12 buttons.
///
/// Auto-dispose, like the search results below: both are reloaded every time
/// the sale screen opens, so a product starred, renamed or just sold never
/// shows stale here.
final favoriteProductsProvider =
    FutureProvider.autoDispose<List<Product>>((ref) async {
  final auto = await ref.watch(
    saleSettingsProvider.selectAsync((settings) => settings.autoFavorites),
  );
  return ref.watch(productRepositoryProvider).favoritesBar(includeAuto: auto);
});

/// The unit a new typed item starts with: the one used for the previous new
/// item, or the preset "piece" until there is one. Null = no unit.
final newItemUnitProvider = FutureProvider<Unit?>((ref) async {
  final units = await ref.watch(unitsProvider.future);
  final raw = await ref
      .watch(settingsRepositoryProvider)
      .getString(SettingsKeys.lastNewItemUnitId);
  if (raw == '0') return null; // the last new item had no unit
  final id = int.tryParse(raw);
  for (final unit in units) {
    if (unit.id == id) return unit;
  }
  // Never chosen yet (or that unit is gone): the preset "piece".
  for (final unit in units) {
    if (unit.isPreset && unit.nameEn == 'piece') return unit;
  }
  return null;
});

class SaleSearchNotifier extends Notifier<String> {
  @override
  String build() => '';

  void set(String query) => state = query;

  void clear() => state = '';
}

final saleSearchProvider =
    NotifierProvider<SaleSearchNotifier, String>(SaleSearchNotifier.new);

/// What the sale screen shows for the typed text.
class SaleSearchResults {
  const SaleSearchResults({
    this.query = '',
    this.products = const [],
    this.exactMatch,
    this.pendingMatch,
  });

  /// The typed text, trimmed, with runs of spaces collapsed — also the name
  /// a new item gets.
  final String query;

  /// Best match first (see [ProductRepository.list]).
  final List<Product> products;

  /// The product whose code, barcode or normalized name IS the typed text.
  final Product? exactMatch;

  /// No saved product has the typed name, but a NEW item of this sale does:
  /// a line typed earlier that becomes a product when the invoice is saved
  /// ("أرز" in the cart, "ارز" typed now). It is the same product-to-be, so
  /// it is offered instead of "+ Add" — a second spelling must not start a
  /// second product.
  final CartLine? pendingMatch;

  /// "+ Add «typed text»" is offered whenever the text is not already a
  /// product (saved, or new in this cart) — also when other products merely
  /// contain it, so "سكر خشن" can be added although "سكر" exists.
  bool get offersNewItem =>
      query.isNotEmpty && exactMatch == null && pendingMatch == null;
}

/// The search box's text the way it is searched and the way a new item is
/// named: trimmed, runs of spaces collapsed.
String cleanSaleQuery(String raw) => raw.trim().replaceAll(RegExp(r'\s+'), ' ');

/// The new item of [lines] — typed into this sale, becoming a product on save
/// — whose name is [name] once spelling is ignored ([normalizeName]).
CartLine? pendingItemNamed(Iterable<CartLine> lines, String name) {
  for (final line in lines) {
    if (line.createsProduct && line.isSameName(name)) return line;
  }
  return null;
}

/// Runs the sale search. Shared by the results list and by Enter on the
/// search box, so both always agree on what the top row is.
///
/// The exact match compares NORMALIZED names ([normalizeName]): "ارز" is the
/// saved "أرز". [cart] is the sale in progress: with no saved product of
/// that name, a new item already in it counts as the match
/// ([SaleSearchResults.pendingMatch]).
Future<SaleSearchResults> searchForSale(
  ProductRepository repository,
  String rawQuery, {
  Iterable<CartLine> cart = const [],
}) async {
  final query = cleanSaleQuery(rawQuery);
  if (query.isEmpty) return const SaleSearchResults();
  final products = await repository.list(query: query);
  final code = normalizeCode(query);
  final barcodes = barcodeLookupKeys(query);
  final name = normalizeName(query);
  Product? exact;
  for (final product in products) {
    if (product.code == code ||
        (product.barcode != null && barcodes.contains(product.barcode)) ||
        (name.isNotEmpty && normalizeName(product.name) == name)) {
      exact = product;
      break;
    }
  }
  return SaleSearchResults(
    query: query,
    products: products,
    exactMatch: exact,
    pendingMatch: exact == null ? pendingItemNamed(cart, query) : null,
  );
}

/// Products matching the sale screen's search box. Empty query → no results
/// (the favorites bar and the cart stay visible instead).
final saleSearchResultsProvider =
    FutureProvider.autoDispose<SaleSearchResults>((ref) {
  final query = ref.watch(saleSearchProvider);
  final cart = ref.watch(cartProvider);
  return searchForSale(
    ref.watch(productRepositoryProvider),
    query,
    cart: cart.lines,
  );
});

/// Units by id, for the unit name snapshot on each cart line.
final saleUnitsProvider = FutureProvider<Map<int, Unit>>((ref) async {
  final units = await ref.watch(unitsProvider.future);
  return {for (final u in units) u.id!: u};
});
