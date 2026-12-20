import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';


import '../../core/providers.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/save_guard.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/purchase.dart';
import '../../l10n/generated/app_localizations.dart';
import '../invoice/invoice_text.dart' show formatBasisPoints;
import '../products/products_providers.dart';
import '../sale/sale_providers.dart' show favoriteProductsProvider;
import '../sync/sync_providers.dart' show clientRuntimeProvider;
import '../users/authorize.dart';
import 'purchase_dialogs.dart';
import 'purchase_providers.dart';

/// WHAT COSTS MORE, OR LESS, SINCE A DELIVERY (app 2.0.1,
/// docs/inventory-design.md §8.2): the cost before and now, what is left of
/// today's price, and the price that keeps the margin there was. Nothing
/// changes by itself: each price is set by a tap, or typed — behind
/// `editPrices`.
class ChangedCostsScreen extends ConsumerStatefulWidget {
  const ChangedCostsScreen({super.key, required this.purchaseId});

  final int purchaseId;

  @override
  ConsumerState<ChangedCostsScreen> createState() => _ChangedCostsScreenState();
}

class _ChangedCostsScreenState extends ConsumerState<ChangedCostsScreen> {
  /// What was set here: (product, package) → the new price.
  final _set = <(int, int?), int>{};

  /// As it was when the page opened: a price that was set keeps its line.
  List<ChangedCost>? _lines;

  Future<void> _apply(ChangedCost line, int priceMinor) async {
    if (!await authorize(context, Permission.editPrices) || !mounted) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final done = await runSave<bool>(
      context,
      what: 'price after a purchase',
      () => container.read(pricingRepositoryProvider).updatePriceFromSale(
            line.productId,
            packageId: line.packageId,
            priceMinor: priceMinor,
            currencyCode: line.priceCurrencyCode,
          ),
    );
    if (done != true) return;
    container.read(clientRuntimeProvider)?.pushNow();
    container
      ..invalidate(productsListProvider)
      ..invalidate(favoriteProductsProvider);
    if (mounted) {
      setState(() => _set[(line.productId, line.packageId)] = priceMinor);
    }
  }

  Future<void> _type(ChangedCost line, String name) async {
    final l10n = AppLocalizations.of(context);
    final money = ref.read(anyMoneyProvider);
    final price = await showDialog<int>(
      context: context,
      builder: (_) => PriceDialog(
        name: name,
        label: l10n.purSellingPrice,
        currencyLabel: money.label(line.priceCurrencyCode),
        decimals: money.decimals(line.priceCurrencyCode),
        priceMinor: line.suggestedMinor ?? line.priceMinor,
      ),
    );
    if (price != null && mounted) await _apply(line, price);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final found = ref.watch(changedCostsProvider(widget.purchaseId));
    final lines = _lines ??= found.value;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.purChangedTitle)),
      body: lines == null
          ? found.hasError
              ? LoadErrorView(found.error!, found.stackTrace)
              : const Center(child: CircularProgressIndicator())
          : ListView(
              key: const ValueKey('changed-costs'),
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                16 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                Text(lines.isEmpty ? l10n.purNoChanges : l10n.purChangedHint),
                const SizedBox(height: 8),
                for (final line in lines) _card(l10n, line),
              ],
            ),
    );
  }

  Widget _card(AppLocalizations l10n, ChangedCost line) {
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final money = ref.watch(anyMoneyProvider);
    final unit = line.packageId == null
        ? null
        : ref.watch(unitMapProvider).value?[line.unitId]?.nameFor(locale);
    final name = unit == null ? line.name : '${line.name} ($unit)';
    final key = '${line.productId}-${line.packageId ?? 0}';
    String cost(int e6) => money(minorOfE6(e6), line.costCurrencyCode);
    final old = line.oldCostE6;
    final margin = line.marginBp;
    final set = _set[(line.productId, line.packageId)];
    final suggested = line.suggestedMinor;
    final offer = suggested != null && suggested != line.priceMinor;
    return Card(
      key: ValueKey('changed-$key'),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (old != null) ...[
                  Text(l10n.purCostWas(cost(old))),
                  Icon(
                    line.wentUp ? Icons.trending_up : Icons.trending_down,
                    size: 18,
                    color: line.wentUp
                        ? theme.colorScheme.error
                        : theme.colorScheme.primary,
                  ),
                ],
                Text(
                  l10n.purCostNow(cost(line.newCostE6)),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
            Text(
              [
                l10n.purPriceToday(
                  money(line.priceMinor, line.priceCurrencyCode),
                ),
                if (margin != null)
                  l10n.purMarginLeft(
                    '${margin < 0 ? '−' : ''}'
                    '${formatBasisPoints(margin.abs(), locale: locale)}%',
                  ),
              ].join(' · '),
              style: margin != null && margin < 0
                  ? TextStyle(color: theme.colorScheme.error)
                  : null,
            ),
            const SizedBox(height: 4),
            if (set != null)
              Text(
                l10n.purPriceSet(money(set, line.priceCurrencyCode)),
                key: ValueKey('changed-done-$key'),
                style: TextStyle(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            Wrap(
              spacing: 8,
              children: [
                if (offer && set == null)
                  FilledButton.tonal(
                    key: ValueKey('changed-keep-$key'),
                    onPressed: () => _apply(line, suggested),
                    child: Text(
                      l10n.purSetPrice(
                        money(suggested, line.priceCurrencyCode),
                      ),
                    ),
                  ),
                TextButton(
                  key: ValueKey('changed-type-$key'),
                  onPressed: () => _type(line, name),
                  child: Text(l10n.purOtherPrice),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
