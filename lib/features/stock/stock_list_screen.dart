import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/sideways.dart';
import '../../data/repositories/place_reports.dart';
import '../../domain/models/stock.dart';
import '../../l10n/generated/app_localizations.dart';
import '../products/product_groups.dart';
import '../security/admin_lock.dart';
import '../users/authorize.dart';
import '../vouchers/code_scan_screen.dart';
import 'expiry_screen.dart';
import 'location_providers.dart';
import 'location_screens.dart';
import 'place_report_screen.dart';
import 'stock_count_screen.dart';
import 'stock_product_screen.dart';
import 'stock_providers.dart';
import 'stock_report_screens.dart';
import 'stock_text.dart';
import 'stock_value_screen.dart';
import 'stock_widgets.dart';
import 'stocktake_screens.dart';
import 'transfer_screens.dart';

/// Opens the stock list — behind `viewStock` in a shop with users.
Future<void> openStock(
  BuildContext context, {
  StockFilter filter = StockFilter.all,
}) async {
  final navigator = Navigator.of(context);
  if (!await authorize(context, Permission.viewStock, opensAScreen: true)) {
    return;
  }
  if (!navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => StockListScreen(filter: filter)),
  );
}

/// STOCK (app 2.0.0, docs/inventory-design.md §4.2, §11.1): every product
/// whose stock is kept, with how many there are — "–" until somebody has
/// counted it —, how far the shop is with counting, and what is low.
///
/// Every number is this device's own: nothing here asks another one.
class StockListScreen extends ConsumerStatefulWidget {
  const StockListScreen({super.key, this.filter = StockFilter.all});

  final StockFilter filter;

  @override
  ConsumerState<StockListScreen> createState() => _StockListScreenState();
}

class _StockListScreenState extends ConsumerState<StockListScreen> {
  // Owned by this page for its whole life.
  final _search = TextEditingController();

  static const int _page = 100;

  late StockFilter _filter = widget.filter;
  String _query = '';
  int _limit = _page;

  /// One group of products only (app 2.0.1); null = all.
  int? _group;

  /// What was on screen while the next answer is being read: the list does
  /// not blink at every letter, and more rows join it instead of replacing
  /// it.
  List<StockItem>? _shown;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _setQuery(String text) => setState(() {
        _query = text;
        _limit = _page;
      });

  void _setFilter(StockFilter filter) => setState(() {
        _filter = filter;
        _limit = _page;
        _shown = null;
      });

  void _setGroup(int? groupId) => setState(() {
        _group = groupId;
        _limit = _page;
        _shown = null;
      });

  Future<void> _scan() async {
    final scanned = await scanOneBarcode(context);
    if (scanned == null || !mounted) return;
    _search.text = scanned;
    _setQuery(scanned);
  }

  Future<void> _count() async {
    final navigator = Navigator.of(context);
    if (!await authorize(context, Permission.countStock)) return;
    if (!navigator.mounted) return;
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => StockCountScreen(groupId: _group),
      ),
    );
  }

  Future<void> _value() async {
    final navigator = Navigator.of(context);
    if (!await requireAdminAccess(
      context,
      permission: Permission.viewCostProfit,
    )) {
      return;
    }
    if (!navigator.mounted) return;
    await navigator.push(
      MaterialPageRoute<void>(builder: (_) => const StockValueScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    String number(int value) => formatMinor(value, decimals: 0, locale: locale);
    final group = _group;
    final progress = ref
        .watch(
          group == null
              ? stockProgressProvider
              : stockGroupProgressProvider(group),
        )
        .value;
    final query =
        (filter: _filter, query: _query, groupId: group, limit: _limit);
    final list = ref.watch(stockListProvider(query));
    // Several places (app 2.0.2): where what is low here still is.
    final elsewhere = _filter == StockFilter.low
        ? ref.watch(stockElsewhereProvider(query)).value ?? const {}
        : const <int, List<StockElsewhere>>{};
    final places = featureOn(Feature.multiLocation);
    final waiting = places ? ref.watch(transfersWaitingProvider).value ?? 0 : 0;
    final items = _shown = list.value ?? _shown;

    final filters = <(StockFilter, String, int?)>[
      (StockFilter.all, l10n.filterAll, null),
      (
        StockFilter.low,
        l10n.stkFilterLow(number(progress?.low ?? 0)),
        progress?.low,
      ),
      (
        StockFilter.notCounted,
        l10n.stkFilterNotCounted(
          number((progress?.products ?? 0) - (progress?.counted ?? 0)),
        ),
        null,
      ),
      // Only when there is something to look at: it is a mistake to find.
      if ((progress?.belowZero ?? 0) > 0 || _filter == StockFilter.belowZero)
        (
          StockFilter.belowZero,
          l10n.stkFilterBelow(number(progress?.belowZero ?? 0)),
          progress?.belowZero,
        ),
    ];

    final Widget body;
    if (items == null && list.hasError) {
      body = LoadErrorView(list.error!, list.stackTrace);
    } else if (items == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (items.isEmpty) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            l10n.stkListEmpty,
            key: const ValueKey('stock-empty'),
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.colorScheme.outline),
          ),
        ),
      );
    } else {
      body = ListView.builder(
        key: const ValueKey('stock-list'),
        // Room under the last product for the button.
        padding: EdgeInsets.only(
          bottom: 88 + MediaQuery.paddingOf(context).bottom,
        ),
        itemCount: items.length,
        itemBuilder: (context, index) {
          if (index == items.length - 1 && items.length >= _limit) {
            // The last row is being drawn: read the next hundred.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && items.length >= _limit) {
                setState(() => _limit += _page);
              }
            });
          }
          return _StockTile(
            item: items[index],
            locale: locale,
            elsewhere: elsewhere[items[index].product.id] ?? const [],
          );
        },
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.stkTitle),
        actions: [
          // SEVERAL PLACES (app 2.0.2): transfers, stocktakes, the places.
          if (places)
            IconButton(
              key: const ValueKey('stock-transfers'),
              tooltip: l10n.xfrTitle,
              icon: Badge(
                isLabelVisible: waiting > 0,
                label: Text(number(waiting)),
                child: const Icon(Icons.swap_horiz),
              ),
              onPressed: () => openTransfers(context),
            ),
          // What the goods are worth: only where a cost can be known.
          if (costsOn)
            IconButton(
              key: const ValueKey('stock-value'),
              tooltip: l10n.stkValueTitle,
              icon: const Icon(Icons.account_balance_outlined),
              onPressed: _value,
            ),
          PopupMenuButton<String>(
            key: const ValueKey('stock-more'),
            onSelected: (what) => switch (what) {
              'stocktakes' => openStocktakes(context),
              'report' => openPlaceReport(context),
              'expiry' => openExpiry(context),
              _ => openStockReports(context),
            },
            itemBuilder: (_) => [
              if (places) ...[
                PopupMenuItem(
                  key: const ValueKey('stock-more-stocktakes'),
                  value: 'stocktakes',
                  child: Text(l10n.sttTitle),
                ),
                PopupMenuItem(
                  key: const ValueKey('stock-more-report'),
                  value: 'report',
                  child: Text(l10n.locReportTitle),
                ),
              ],
              // (App 2.0.6.)
              if (!DeviceGate.isField)
                PopupMenuItem(
                  key: const ValueKey('stock-more-expiry'),
                  value: 'expiry',
                  child: Text(l10n.expTitle),
                ),
              PopupMenuItem(
                key: const ValueKey('stock-more-reports'),
                value: 'reports',
                child: Text(l10n.repTitle),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('stock-count'),
        heroTag: null,
        onPressed: _count,
        icon: const Icon(Icons.checklist),
        label: Text(l10n.stkCountAction),
      ),
      body: FoldingColumn(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('stock-search'),
                    controller: _search,
                    onChanged: _setQuery,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: l10n.searchProductsHint,
                      prefixIcon: const Icon(Icons.search),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      isDense: true,
                    ),
                  ),
                ),
                if (featureOn(Feature.barcode)) ...[
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    key: const ValueKey('stock-scan'),
                    tooltip: l10n.scanBarcodeTitle,
                    icon: const Icon(Icons.qr_code_scanner),
                    onPressed: _scan,
                  ),
                ],
              ],
            ),
          ),
          const StockPlaceBar(),
          if (progress != null) StockProgressLine(progress: progress),
          SizedBox(
            width: double.infinity,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  for (final (filter, label, count) in filters)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        key: ValueKey('stock-filter-${filter.name}'),
                        label: Text(
                          label,
                          style: (count ?? 0) > 0 && _filter != filter
                              ? TextStyle(color: theme.colorScheme.error)
                              : null,
                        ),
                        selected: _filter == filter,
                        onSelected: (_) => _setFilter(filter),
                      ),
                    ),
                ],
              ),
            ),
          ),
          ProductGroupBar(selected: group, onSelected: _setGroup),
          const SizedBox(height: 4),
          Expanded(child: body),
        ],
      ),
    );
  }
}

class _StockTile extends ConsumerWidget {
  const _StockTile({
    required this.item,
    required this.locale,
    this.elsewhere = const [],
  });

  final StockItem item;
  final String locale;

  /// Places that still have it, when it is low here (app 2.0.2).
  final List<StockElsewhere> elsewhere;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final stock = item.stock;
    final unit = unitNameOf(ref, item.product.unitId);
    final min = stock.minThousandths;
    final there = [
      for (final place in elsewhere.take(2))
        place.moveThousandths == null
            ? l10n.locElsewhere(
                placeName(l10n, place.place),
                stockQty(place.qtyThousandths, unit, locale: locale),
              )
            : l10n.locElsewhereMove(
                placeName(l10n, place.place),
                stockQty(place.qtyThousandths, unit, locale: locale),
                stockQty(place.moveThousandths!, unit, locale: locale),
              ),
    ];
    final lines = [
      if (!stock.isCounted)
        l10n.stkNotCounted
      else if (min != null)
        l10n.stkMinimumIs(stockQty(min, unit, locale: locale)),
      ...there,
    ];
    return ListTile(
      key: ValueKey('stock-row-${item.product.id}'),
      title: Text(item.product.name),
      subtitle: lines.isEmpty
          ? null
          : Text(
              lines.join('\n'),
              key: there.isEmpty
                  ? null
                  : ValueKey('stock-elsewhere-${item.product.id}'),
            ),
      trailing: StockQtyText(
        stock.isCounted
            ? stockQty(stock.qtyThousandths, unit, locale: locale)
            : '–',
        key: ValueKey('stock-qty-${item.product.id}'),
        color: stock.isLow ? Theme.of(context).colorScheme.error : null,
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => StockProductScreen(product: item.product),
        ),
      ),
    );
  }
}
