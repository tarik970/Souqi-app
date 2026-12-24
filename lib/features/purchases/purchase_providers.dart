import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../data/repositories/currency_book.dart';
import '../../data/repositories/purchase_repository.dart';
import '../../data/repositories/purchase_switch.dart';
import '../../data/repositories/supplier_repository.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/purchase.dart';
import '../../domain/models/supplier.dart';
import '../products/cost_providers.dart';
import '../shifts/shift_providers.dart';
import '../stock/stock_providers.dart';
import '../stock/stock_report_screens.dart' show refreshStockReports;
import '../users/user_session.dart';
import 'order_providers.dart';

/// PURCHASES AND SUPPLIERS ON THE SCREENS (app 2.0.1,
/// docs/inventory-design.md §8). Everything here is empty — and reads
/// nothing — while the shop does not enter what it buys.

final supplierRepositoryProvider = Provider<SupplierRepository>(
  (ref) => SupplierRepository(
    ref.watch(databaseProvider).db,
    guard: ref.watch(sellingGuardProvider),
  ),
);

final purchaseRepositoryProvider = Provider<PurchaseRepository>(
  (ref) => PurchaseRepository(
    ref.watch(databaseProvider).db,
    guard: ref.watch(sellingGuardProvider),
  ),
);

final purchaseSwitchProvider = Provider<PurchaseSwitch>(
  (ref) => PurchaseSwitch(ref.watch(databaseProvider).db),
);

/// "Tax is part of the cost" for the next purchase.
final purchaseTaxInCostProvider = FutureProvider<bool>(
  (ref) => PurchaseSwitch.taxInCost(ref.watch(databaseProvider).db),
);

/// Whether the signed-in user sees what things cost (always, in a shop
/// without users).
final seesCostsProvider = Provider<bool>(
  (ref) => ref.watch(
    userSessionProvider
        .select((session) => session.allows(Permission.viewCostProfit)),
  ),
);

// ---- Suppliers -----------------------------------------------------------------

typedef SupplierQuery = ({String query, bool withInactive});

final suppliersProvider = FutureProvider.autoDispose
    .family<List<SupplierAccount>, SupplierQuery>(
  (ref, query) => !featureOn(Feature.purchases)
      ? const <SupplierAccount>[]
      : ref.watch(supplierRepositoryProvider).list(
            query: query.query,
            withInactive: query.withInactive,
          ),
);

final supplierProvider = FutureProvider.autoDispose.family<Supplier?, int>(
  (ref, id) => ref.watch(supplierRepositoryProvider).byId(id),
);

final supplierBalancesProvider =
    FutureProvider.autoDispose.family<List<MoneyOf>, int>(
  (ref, id) => ref.watch(supplierRepositoryProvider).balancesOf(id),
);

final supplierEntriesProvider = FutureProvider.autoDispose
    .family<List<SupplierEntry>, ({int supplierId, int limit})>(
  (ref, key) => ref
      .watch(supplierRepositoryProvider)
      .entries(key.supplierId, limit: key.limit),
);

/// What is still to pay: of one supplier, or of all of them (null).
final toPayProvider = FutureProvider.autoDispose.family<List<ToPay>, int?>(
  (ref, supplierId) => !featureOn(Feature.purchases)
      ? const <ToPay>[]
      : ref.watch(supplierRepositoryProvider).toPay(supplierId: supplierId),
);

/// What the shop owes all its suppliers, per currency.
final owedToSuppliersProvider = FutureProvider.autoDispose<List<MoneyOf>>(
  (ref) => !featureOn(Feature.purchases)
      ? const <MoneyOf>[]
      : ref.watch(supplierRepositoryProvider).owed(),
);

// ---- Purchases -----------------------------------------------------------------

typedef PurchaseQuery = ({
  PurchaseFilter filter,
  String query,
  int? supplierId,
  int limit,
});

final purchasesProvider = FutureProvider.autoDispose
    .family<List<Purchase>, PurchaseQuery>(
  (ref, query) => !featureOn(Feature.purchases)
      ? const <Purchase>[]
      : ref.watch(purchaseRepositoryProvider).list(
            filter: query.filter,
            query: query.query,
            supplierId: query.supplierId,
            limit: query.limit,
          ),
);

final purchaseDraftsProvider = FutureProvider.autoDispose<List<SavedDraft>>(
  (ref) => !featureOn(Feature.purchases)
      ? const <SavedDraft>[]
      : ref.watch(purchaseRepositoryProvider).drafts(),
);

/// How many purchases wait for their prices: the badge of the home tile.
final pricesMissingCountProvider = FutureProvider<int>(
  (ref) async => !featureOn(Feature.purchases)
      ? 0
      : await ref.watch(purchaseRepositoryProvider).pricesMissingCount(),
);

final purchaseProvider = FutureProvider.autoDispose.family<Purchase?, int>(
  (ref, id) => ref.watch(purchaseRepositoryProvider).byId(id),
);

final purchaseReturnsProvider =
    FutureProvider.autoDispose.family<List<PurchaseReturn>, int>(
  (ref, id) => ref.watch(purchaseRepositoryProvider).returnsOf(id),
);

final purchaseReturnProvider =
    FutureProvider.autoDispose.family<PurchaseReturn?, int>(
  (ref, id) => ref.watch(purchaseRepositoryProvider).returnById(id),
);

/// The purchase that corrected this one; null = none did.
final correctedByProvider = FutureProvider.autoDispose.family<int?, int>(
  (ref, id) => ref.watch(purchaseRepositoryProvider).correctedBy(id),
);

/// What is still unpaid of one purchase.
final unpaidOfPurchaseProvider = FutureProvider.autoDispose.family<int, int>(
  (ref, id) => ref.watch(supplierRepositoryProvider).unpaidOfPurchase(id),
);

final changedCostsProvider =
    FutureProvider.autoDispose.family<List<ChangedCost>, int>(
  (ref, id) => ref.watch(purchaseRepositoryProvider).changedCosts(id),
);

// ---- Money ---------------------------------------------------------------------

/// Amounts in ANY currency of the shop, for the app language.
class AnyMoney {
  const AnyMoney({required this.currencies, required this.locale});

  factory AnyMoney.of(List<Currency> currencies, {required String locale}) =>
      AnyMoney(
        currencies: {
          for (final currency in currencies)
            currency.code: (
              decimals: currency.decimalPlaces,
              symbol: currency.symbol,
            ),
        },
        locale: locale,
      );

  final Map<String, ({int decimals, String symbol})> currencies;
  final String locale;

  int decimals(String code) => currencies[code]?.decimals ?? 0;

  /// "ل.س" — or the code, for a currency without a sign.
  String label(String code) {
    final symbol = currencies[code]?.symbol ?? '';
    return symbol.isEmpty ? code : symbol;
  }

  /// "12,500 ل.س".
  String call(int minor, String code) => formatMinor(
        minor,
        decimals: decimals(code),
        locale: locale,
        symbol: label(code),
      );

  String of(MoneyOf money) => call(money.minor, money.currencyCode);

  /// "12,500": beside something that says which currency it is.
  String plain(int minor, String code) =>
      formatMinor(minor, decimals: decimals(code), locale: locale);
}

final anyMoneyProvider = Provider<AnyMoney>(
  (ref) => AnyMoney.of(
    ref.watch(currenciesProvider).value ?? const [],
    locale: ref.watch(appLocaleProvider).languageCode,
  ),
);

/// The currencies and their rates now, as the repositories read them: what
/// one amount is worth in another currency.
final currencyBookProvider = FutureProvider.autoDispose<CurrencyBook>((ref) {
  // (Read again when a rate changes.)
  ref.watch(currenciesProvider);
  return CurrencyBook.load(ref.watch(databaseProvider).db);
});

/// GOODS WERE BOUGHT, a supplier was paid, or rows came from another device:
/// everything that shows a number of it is read again.
void refreshPurchaseData(ProviderContainer container) {
  container
    ..invalidate(suppliersProvider)
    ..invalidate(supplierProvider)
    ..invalidate(supplierBalancesProvider)
    ..invalidate(supplierEntriesProvider)
    ..invalidate(toPayProvider)
    ..invalidate(owedToSuppliersProvider)
    ..invalidate(purchasesProvider)
    ..invalidate(purchaseDraftsProvider)
    ..invalidate(pricesMissingCountProvider)
    ..invalidate(purchaseProvider)
    ..invalidate(purchaseReturnsProvider)
    ..invalidate(purchaseReturnProvider)
    ..invalidate(correctedByProvider)
    ..invalidate(unpaidOfPurchaseProvider)
    ..invalidate(changedCostsProvider)
    ..invalidate(purchaseTaxInCostProvider);
  refreshOrders(container);
  refreshStockReports(container);
}

/// [refreshPurchaseData] with everything a purchase changes elsewhere: the
/// stock, the costs, the open shift and the log.
void refreshAfterPurchase(ProviderContainer container) {
  refreshPurchaseData(container);
  refreshStockData(container);
  // (The log with them.)
  refreshCosts(container);
  refreshShiftFigures(container);
}
