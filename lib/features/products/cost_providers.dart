import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/features.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/providers.dart';
import '../../data/repositories/cost_change_repository.dart';
import '../../data/repositories/sale_costing.dart';
import '../../domain/models/cart.dart';
import '../../domain/models/cost_change.dart';
import '../../domain/models/profit.dart';
import '../sale/sale_providers.dart';
import '../security/audit_providers.dart';
import 'products_providers.dart';

/// COST PRICES (app 1.2.0) — the providers of the product form's cost
/// field, the bulk cost change and the sale screen's "below cost" note.
/// Nothing here is read while the profit feature is off.

/// Bulk cost changes and their undo. Takes the Database itself: each is one
/// transaction.
final costChangeRepositoryProvider = Provider<CostChangeRepository>(
  (ref) => CostChangeRepository(ref.watch(databaseProvider).db),
);

/// The bulk cost change "undo" would take back, if any.
final lastCostChangeProvider = FutureProvider<CostChangeRecord?>(
  (ref) => ref.watch(costChangeRepositoryProvider).lastUndoable(),
);

/// What the catalog knows about the cost of a product — and of one of its
/// packages, when the line sells one. Read once per product while a sale is
/// open; thrown away when a cost is saved ([refreshCosts]).
final productCostProvider = FutureProvider.autoDispose
    .family<ProductCost, ({int productId, int? packageId})>(
  (ref, key) => SaleCosting.costOf(
    ref.watch(databaseProvider).db,
    key.productId,
    packageId: key.packageId,
  ),
);

/// Settings → Profit & expenses → "Warn when selling below cost". Off by
/// default.
final warnBelowCostProvider = FutureProvider<bool>(
  (ref) => ref
      .watch(settingsRepositoryProvider)
      .getBool(SettingsKeys.warnBelowCost),
);

/// After costs changed: everything that shows or compares them.
void refreshCosts(ProviderContainer container) {
  container
    ..invalidate(productsListProvider)
    ..invalidate(productCostProvider)
    ..invalidate(lastCostChangeProvider)
    ..invalidate(auditLogProvider);
}

/// Whether [line] is priced BELOW what the catalog says it costs.
///
/// Exact, across currencies (`isBelowCost`): the line's unit price at its
/// currency's rate against the cost at the cost currency's rate. A package
/// line is compared with the package's own cost, or — when it has none —
/// with the product's cost × the package's quantity. With prices that
/// INCLUDE the tax, the price is compared without it.
///
/// False whenever the cost is unknown: no cost, a typed item, or a currency
/// on either side that has no exchange rate yet — a warning worked out with
/// a made-up rate is worse than none.
bool isLineBelowCost({
  required CartLine line,
  required ProductCost cost,
  required CurrencyContext ctx,
}) {
  if (line.productId == null) return false;
  final picked = cost.costFor(packageId: line.packageId);
  final costCode = cost.currencyCode;
  if (picked == null || costCode == null) return false;
  final costCurrency = ctx.lookup(costCode);
  final priceCurrency = ctx.lookup(line.priceCurrencyCode);
  if (costCurrency == null ||
      priceCurrency == null ||
      !ctx.hasUsableRate(costCode) ||
      !ctx.hasUsableRate(line.priceCurrencyCode)) {
    return false;
  }
  // The cost of ONE of what the line sells. A package without a cost of its
  // own costs its product's cost × its quantity: both sides are multiplied
  // out (price × 1000 against cost × factor), so nothing is rounded.
  // An average is compared as exactly as it is kept (millionths).
  var priceMinor = line.unitPriceMinor;
  final unit = cost.averageE6 ?? picked.unitMinor;
  var costMinor = unit;
  final factor = line.packageFactorThousandths;
  if (picked.basis == CostBasis.base && factor != null) {
    priceMinor = line.unitPriceMinor * 1000;
    costMinor = unit * factor;
  }
  final tax = ctx.tax;
  return isBelowCost(
    priceMinor: priceMinor,
    priceDecimals: priceCurrency.decimalPlaces,
    priceRate: priceCurrency.rate,
    costMinor: costMinor,
    costDecimals: cost.averageE6 == null
        ? costCurrency.decimalPlaces
        : costCurrency.decimalPlaces + ProductCost.averageDecimals,
    costRate: costCurrency.rate,
    includedTaxRateBp: tax.enabled && tax.pricesIncludeTax
        ? tax.rateFor(line.taxRateBp)
        : 0,
  );
}

/// THE SALE SCREEN'S NOTE: the ids of the cart lines priced below their
/// cost. Empty — and nothing is read — unless the profit feature is on and
/// the owner asked for the warning.
///
/// It is a note on the line and nothing more: Save stays one tap.
final belowCostLinesProvider = FutureProvider.autoDispose<Set<int>>((
  ref,
) async {
  if (!featureOn(Feature.profit)) return const {};
  if (!await ref.watch(warnBelowCostProvider.future)) return const {};
  final lines = ref.watch(cartProvider.select((cart) => cart.lines));
  if (lines.isEmpty) return const {};
  final ctx = await ref.watch(currencyContextProvider.future);
  final below = <int>{};
  for (final line in lines) {
    final productId = line.productId;
    if (productId == null) continue;
    final cost = await ref.watch(
      productCostProvider((
        productId: productId,
        packageId: line.packageId,
      )).future,
    );
    if (isLineBelowCost(line: line, cost: cost, ctx: ctx)) below.add(line.id);
  }
  return below;
});
