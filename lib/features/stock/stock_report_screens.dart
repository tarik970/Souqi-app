import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../core/money/rounding.dart';
import '../../core/providers.dart';
import '../../core/reports/xlsx_writer.dart';
import '../../core/utils/date_ranges.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/debt.dart' show AgingBucket;
import '../../domain/models/product.dart';
import '../../domain/models/stock_reports.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_providers.dart' show baseMoneyProvider;
import '../debts/debt_text.dart' show agingBucketLabel;
import '../debts/debt_widgets.dart' show DateRow, formatDay;
import '../products/product_picker_screen.dart';
import '../purchases/purchase_detail_screen.dart';
import '../purchases/purchase_providers.dart';
import '../purchases/purchase_text.dart' show supplierName;
import '../purchases/supplier_account_screen.dart';
import '../security/admin_lock.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';
import 'expiry_screen.dart';
import 'location_providers.dart';
import 'stock_report_kit.dart';
import 'stock_text.dart';

/// Opens the list of the reports — behind `viewStock`.
Future<void> openStockReports(BuildContext context) async {
  final navigator = Navigator.of(context);
  if (!await authorize(context, Permission.viewStock, opensAScreen: true)) {
    return;
  }
  if (!navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => const StockReportsScreen()),
  );
}

/// Opens a report about nothing but what goods cost.
Future<void> _openCostReport(BuildContext context, Widget page) async {
  final navigator = Navigator.of(context);
  if (!await requireAdminAccess(
    context,
    permission: Permission.viewCostProfit,
  )) {
    return;
  }
  if (!navigator.mounted) return;
  await navigator.push(MaterialPageRoute<void>(builder: (_) => page));
}

/// What a product cost each time it was bought, from its own page too.
Future<void> openPriceHistory(BuildContext context, {Product? product}) =>
    _openCostReport(context, PriceHistoryScreen(product: product));

/// THE REPORTS OF STOCK AND PURCHASES (app 2.0.6,
/// docs/inventory-design.md §19.1). Those about purchases only in a shop
/// that enters them.
class StockReportsScreen extends StatelessWidget {
  const StockReportsScreen({super.key});

  Future<void> _owed(BuildContext context) async {
    final navigator = Navigator.of(context);
    if (!await authorize(
      context,
      Permission.paySuppliers,
      opensAScreen: true,
    )) {
      return;
    }
    if (!navigator.mounted) return;
    await navigator.push(
      MaterialPageRoute<void>(builder: (_) => const OwedReportScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    void push(Widget page) => Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page));
    Widget tile(
      String name,
      IconData icon,
      String title,
      String hint,
      VoidCallback onTap,
    ) =>
        ListTile(
          key: ValueKey('report-$name'),
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(hint),
          trailing: const Icon(Icons.chevron_right),
          onTap: onTap,
        );
    final buys = featureOn(Feature.purchases);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.repTitle)),
      body: ListView(
        key: const ValueKey('stock-reports'),
        padding: EdgeInsets.only(
          bottom: 16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          // (Both need the deliveries or the stock of the whole shop: a
          // distributor's phone has neither, app 2.0.7.)
          if (!DeviceGate.isField) ...[
            tile(
              'expiry',
              Icons.event_busy_outlined,
              l10n.expTitle,
              l10n.repExpiryHint,
              () => openExpiry(context),
            ),
            tile(
              'slow',
              Icons.hourglass_bottom,
              l10n.repSlow,
              l10n.repSlowHint,
              () => push(const SlowMoversScreen()),
            ),
          ],
          tile(
            'past',
            Icons.history,
            l10n.repPast,
            l10n.repPastHint,
            () => push(const PastStockScreen()),
          ),
          if (buys) ...[
            tile(
              'purchases',
              Icons.shopping_cart_outlined,
              l10n.repPurchases,
              l10n.repPurchasesHint,
              () => _openCostReport(context, const PurchasesReportScreen()),
            ),
            tile(
              'prices',
              Icons.trending_up,
              l10n.repPrices,
              l10n.repPricesHint,
              () => openPriceHistory(context),
            ),
            tile(
              'owed',
              Icons.account_balance_wallet_outlined,
              l10n.repOwed,
              l10n.repOwedHint,
              () => _owed(context),
            ),
          ],
        ],
      ),
    );
  }
}

// ---- Slow movers -----------------------------------------------------------------------

final slowMoversProvider =
    FutureProvider.autoDispose.family<List<SlowLine>, int>(
  (ref, days) => ref.watch(stockReportsProvider).slow(days: days),
);

/// IN STOCK, NOT SOLD FOR 30 / 60 / 90 DAYS, by value.
class SlowMoversScreen extends ConsumerStatefulWidget {
  const SlowMoversScreen({super.key});

  @override
  ConsumerState<SlowMoversScreen> createState() => _SlowMoversScreenState();
}

class _SlowMoversScreenState extends ConsumerState<SlowMoversScreen> {
  int _days = 30;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final costs = ref.watch(allowsProvider(Permission.viewCostProfit));
    final money = ref.watch(baseMoneyProvider);
    return ReportPage<List<SlowLine>>(
      title: l10n.repSlow,
      value: ref.watch(slowMoversProvider(_days)),
      isEmpty: (lines) => lines.isEmpty,
      controls: [
        ReportChips<int>(
          choices: [
            for (final days in const [30, 60, 90]) (days, l10n.daysCount(days)),
          ],
          selected: _days,
          nameOf: (days) => 'slow-$days',
          onSelected: (days) => setState(() => _days = days),
        ),
      ],
      head: (lines) => costs && lines.isNotEmpty
          ? _Total(
              label: l10n.stkValueTotal,
              text: money(
                lines.fold(0, (sum, line) => sum + (line.valueBaseMinor ?? 0)),
              ),
              note: _unknown(
                l10n,
                locale,
                lines.where((line) => line.valueBaseMinor == null).length,
              ),
            )
          : null,
      lines: (lines) => (
        lines.length,
        (index) {
          final line = lines[index];
          return ListTile(
            key: ValueKey('slow-line-${line.productId}'),
            dense: true,
            title: Text(line.name),
            subtitle: Text(
              [
                stockQty(
                  line.qtyThousandths,
                  reportUnit(line.unitAr, line.unitEn, locale),
                  locale: locale,
                ),
                if (line.lastSaleAt case final at?)
                  l10n.stkLastSale(formatDay(at, locale))
                else
                  l10n.repNeverSold,
              ].join(' · '),
            ),
            trailing: !costs
                ? null
                : ReportAmount(
                    line.valueBaseMinor == null
                        ? '–'
                        : money(line.valueBaseMinor!),
                  ),
          );
        },
      ),
      table: (lines) => ReportTable(
        title: l10n.repSlow,
        fileName: 'slow-movers',
        about: '${l10n.repNotSoldFor} ${l10n.daysCount(_days)}',
        columns: [
          l10n.repColProduct,
          l10n.repColQty,
          l10n.repColUnit,
          l10n.repColLastSale,
          if (costs) l10n.repColValue,
        ],
        rows: [
          for (final line in lines)
            [
              XlsxText(line.name),
              XlsxNumber(line.qtyThousandths, decimals: 3),
              XlsxText(reportUnit(line.unitAr, line.unitEn, locale)),
              if (line.lastSaleAt case final at?)
                XlsxDate(at.toLocal())
              else
                XlsxText(l10n.repNeverSold),
              if (costs)
                line.valueBaseMinor == null
                    ? null
                    : XlsxMoney(line.valueBaseMinor!, decimals: money.decimals),
            ],
        ],
      ),
    );
  }
}

/// "Without a cost, not in the total: 3"; null = none is.
String? _unknown(AppLocalizations l10n, String locale, int count) => count == 0
    ? null
    : l10n.stkValueUnknown(formatMinor(count, decimals: 0, locale: locale));

class _Total extends StatelessWidget {
  const _Total({required this.label, required this.text, this.note});

  final String label;
  final String text;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        children: [
          Text(label, style: theme.textTheme.titleSmall),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              text,
              key: const ValueKey('report-total'),
              style: theme.textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
          if (note != null)
            Text(
              note!,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}

// ---- Stock on a past date -----------------------------------------------------------------

typedef _PastKey = ({DateTime day, int? locationId});

final pastStockProvider =
    FutureProvider.autoDispose.family<PastStock, _PastKey>(
  (ref, key) => ref
      .watch(stockReportsProvider)
      .onDay(key.day, locationId: key.locationId),
);

/// HOW MANY THERE WERE AT THE END OF A DAY, of one place or of all.
class PastStockScreen extends ConsumerStatefulWidget {
  const PastStockScreen({super.key});

  @override
  ConsumerState<PastStockScreen> createState() => _PastStockScreenState();
}

class _PastStockScreenState extends ConsumerState<PastStockScreen> {
  // The end of last month is what is asked for most.
  late DateTime _day = () {
    final now = ShopClock.now().toLocal();
    return DateTime(now.year, now.month, 0);
  }();
  int? _place;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final costs = ref.watch(allowsProvider(Permission.viewCostProfit));
    final money = ref.watch(baseMoneyProvider);
    final places = ref.watch(knownPlacesProvider).value ?? const [];
    final place = places.where((place) => place.id == _place).firstOrNull;

    Widget row(PastStockLine line, {bool below = false}) => ListTile(
          key: ValueKey('past-line-${line.productId}'),
          dense: true,
          title: Text(line.name),
          subtitle: Text(
            stockQty(
              line.qtyThousandths,
              reportUnit(line.unitAr, line.unitEn, locale),
              locale: locale,
            ),
            style: below ? TextStyle(color: theme.colorScheme.error) : null,
          ),
          trailing: !costs || below
              ? null
              : ReportAmount(
                  line.valueBaseMinor == null
                      ? '–'
                      : money(line.valueBaseMinor!),
                ),
        );
    List<XlsxCell?> cells(PastStockLine line) => [
          XlsxText(line.name),
          XlsxNumber(line.qtyThousandths, decimals: 3),
          XlsxText(reportUnit(line.unitAr, line.unitEn, locale)),
          if (costs)
            line.valueBaseMinor == null
                ? null
                : XlsxMoney(line.valueBaseMinor!, decimals: money.decimals),
        ];

    return ReportPage<PastStock>(
      title: l10n.repPast,
      value: ref.watch(
        pastStockProvider((
          day: _day,
          // A distributor's phone adds up its own place only.
          locationId: DeviceGate.isField ? places.firstOrNull?.id : _place,
        )),
      ),
      isEmpty: (stock) => stock.lines.isEmpty && stock.belowZero.isEmpty,
      controls: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: DateRow(
            key: const ValueKey('past-day'),
            label: l10n.repDay,
            value: _day,
            lastDate: ShopClock.now().toLocal(),
            onChanged: (day) => setState(() => _day = day),
          ),
        ),
        if (places.length > 1)
          ReportChips<int?>(
            choices: [
              (null, l10n.locReportAllPlaces),
              for (final place in places) (place.id, placeName(l10n, place)),
            ],
            selected: _place,
            nameOf: (id) => 'past-place-${id ?? 'all'}',
            onSelected: (id) => setState(() => _place = id),
          ),
      ],
      head: (stock) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (stock.before || stock.archivedUntil != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                stock.archivedUntil == null
                    ? l10n.repPastBefore
                    : l10n.repPastArchived(
                        formatDay(stock.archivedUntil!.toLocal(), locale),
                      ),
                key: const ValueKey('past-before'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          if (costs && stock.lines.isNotEmpty)
            _Total(
              label: l10n.stkValueTotal,
              text: money(stock.valueBaseMinor),
              note: [
                ?_unknown(l10n, locale, stock.unknownCost),
                l10n.repPastRates,
              ].join('\n'),
            ),
        ],
      ),
      lines: (stock) {
        final below = stock.belowZero;
        return (
          stock.lines.length + (below.isEmpty ? 0 : below.length + 1),
          (index) {
            if (index < stock.lines.length) return row(stock.lines[index]);
            final at = index - stock.lines.length;
            if (at > 0) return row(below[at - 1], below: true);
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(
                l10n.stkValueBelow,
                style: theme.textTheme.titleSmall
                    ?.copyWith(color: theme.colorScheme.error),
              ),
            );
          },
        );
      },
      table: (stock) => ReportTable(
        title: l10n.repPast,
        fileName: 'stock-on-date',
        about: [
          formatDay(_day, locale),
          if (places.length > 1)
            place == null ? l10n.locReportAllPlaces : placeName(l10n, place),
        ].join(' · '),
        columns: [
          l10n.repColProduct,
          l10n.repColQty,
          l10n.repColUnit,
          if (costs) l10n.repColValue,
        ],
        rows: [
          for (final line in stock.lines) cells(line),
          if (stock.belowZero.isNotEmpty) ...[
            [XlsxText(l10n.stkValueBelow, style: XlsxStyle.bold)],
            for (final line in stock.belowZero) cells(line),
          ],
        ],
      ),
    );
  }
}

// ---- Purchases -------------------------------------------------------------------------------

typedef _PurchasesKey = ({DateRange range, PurchaseGrouping by});

final purchaseSumsProvider =
    FutureProvider.autoDispose.family<List<PurchaseSumLine>, _PurchasesKey>(
  (ref, key) => ref.watch(stockReportsProvider).purchases(
        from: key.range.from,
        to: key.range.to,
        by: key.by,
      ),
);

enum _Period { thisMonth, last30, custom }

/// THE PURCHASES OF A PERIOD by supplier, by product or by month — behind
/// "see costs", like every cost.
class PurchasesReportScreen extends StatelessWidget {
  const PurchasesReportScreen({super.key});

  @override
  Widget build(BuildContext context) => AdminLockGate(
        permission: Permission.viewCostProfit,
        title: AppLocalizations.of(context).repPurchases,
        child: const PurchasesReportView(),
      );
}

class PurchasesReportView extends ConsumerStatefulWidget {
  const PurchasesReportView({super.key});

  @override
  ConsumerState<PurchasesReportView> createState() =>
      _PurchasesReportViewState();
}

class _PurchasesReportViewState extends ConsumerState<PurchasesReportView> {
  PurchaseGrouping _by = PurchaseGrouping.supplier;
  _Period _period = _Period.thisMonth;
  DateRange? _custom;

  DateRange get _range {
    final now = ShopClock.now().toLocal();
    final today = startOfDay(now);
    final month = DateRange(startOfMonth(now), startOfNextDay(today));
    return switch (_period) {
      _Period.thisMonth => month,
      _Period.last30 => DateRange(
          DateTime(today.year, today.month, today.day - 29),
          startOfNextDay(today),
        ),
      _Period.custom => _custom ?? month,
    };
  }

  Future<void> _select(_Period period) async {
    if (period != _Period.custom) {
      setState(() => _period = period);
      return;
    }
    final now = ShopClock.now().toLocal();
    final current = _range;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 20),
      lastDate: DateTime(now.year + 1),
      initialDateRange: DateTimeRange(
        start: current.from,
        end: DateTime(current.to.year, current.to.month, current.to.day - 1),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _custom = customRange(picked.start, picked.end);
      _period = _Period.custom;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final money = ref.watch(baseMoneyProvider);
    final range = _range;
    final from = formatDay(range.from, locale);
    final to = formatDay(
      DateTime(range.to.year, range.to.month, range.to.day - 1),
      locale,
    );
    String nameOf(PurchaseSumLine line) {
      if (line.month case final month?) {
        return DateFormat.yMMMM(locale).format(month);
      }
      // (Only "Cash purchase" has no name.)
      return line.name.isEmpty ? l10n.purCashSupplier : line.name;
    }

    final byProduct = _by == PurchaseGrouping.product;
    return ReportPage<List<PurchaseSumLine>>(
      title: l10n.repPurchases,
      value: ref.watch(purchaseSumsProvider((range: range, by: _by))),
      isEmpty: (lines) => lines.isEmpty,
      controls: [
        ReportChips<_Period>(
          choices: [
            (_Period.thisMonth, l10n.periodThisMonth),
            (_Period.last30, l10n.statementLast30),
            (
              _Period.custom,
              _period == _Period.custom
                  ? l10n.periodRangeLabel(from, to)
                  : l10n.periodCustom,
            ),
          ],
          selected: _period,
          nameOf: (period) => 'purchases-${period.name}',
          onSelected: _select,
        ),
        ReportChips<PurchaseGrouping>(
          choices: [
            (PurchaseGrouping.supplier, l10n.repBySupplier),
            (PurchaseGrouping.product, l10n.repByProduct),
            (PurchaseGrouping.month, l10n.repByMonth),
          ],
          selected: _by,
          nameOf: (by) => 'purchases-by-${by.name}',
          onSelected: (by) => setState(() => _by = by),
        ),
      ],
      head: (lines) => lines.isEmpty
          ? null
          : _Total(
              label: l10n.repPurchases,
              text: money(
                lines.fold(0, (sum, line) => sum + line.netBaseMinor),
              ),
            ),
      lines: (lines) => (
        lines.length,
        (index) {
          final line = lines[index];
          return ListTile(
            key: ValueKey('purchases-line-$index'),
            dense: true,
            title: Text(nameOf(line)),
            subtitle: Text(
              [
                if (line.qtyThousandths case final qty?)
                  stockQty(
                    qty,
                    reportUnit(line.unitAr, line.unitEn, locale),
                    locale: locale,
                  ),
                l10n.repPurchaseCount(line.purchases),
                if (line.returnedBaseMinor > 0)
                  l10n.repSentBack(money(line.returnedBaseMinor)),
                if (line.pricesMissing > 0)
                  l10n.repPricesMissing(line.pricesMissing),
              ].join(' · '),
            ),
            trailing: ReportAmount(money(line.netBaseMinor)),
          );
        },
      ),
      table: (lines) => ReportTable(
        title: l10n.repPurchases,
        fileName: 'purchases',
        about: l10n.periodRangeLabel(from, to),
        columns: [
          switch (_by) {
            PurchaseGrouping.supplier => l10n.repColSupplier,
            PurchaseGrouping.product => l10n.repColProduct,
            PurchaseGrouping.month => l10n.repColMonth,
          },
          l10n.repColPurchases,
          if (byProduct) ...[l10n.repColQty, l10n.repColUnit],
          l10n.repColBought,
          l10n.repColReturned,
          l10n.repColNet,
        ],
        rows: [
          for (final line in lines)
            [
              XlsxText(nameOf(line)),
              XlsxInt(line.purchases),
              if (byProduct) ...[
                XlsxNumber(line.qtyThousandths ?? 0, decimals: 3),
                XlsxText(reportUnit(line.unitAr, line.unitEn, locale)),
              ],
              XlsxMoney(line.boughtBaseMinor, decimals: money.decimals),
              XlsxMoney(line.returnedBaseMinor, decimals: money.decimals),
              XlsxMoney(line.netBaseMinor, decimals: money.decimals),
            ],
        ],
      ),
    );
  }
}

// ---- The price history of a product -------------------------------------------------------------

final priceHistoryProvider =
    FutureProvider.autoDispose.family<List<PricePoint>, int>(
  (ref, id) => ref.watch(stockReportsProvider).priceHistory(id),
);

/// WHAT A PRODUCT COST EACH TIME IT WAS BOUGHT.
class PriceHistoryScreen extends StatelessWidget {
  const PriceHistoryScreen({super.key, this.product});

  final Product? product;

  @override
  Widget build(BuildContext context) => AdminLockGate(
        permission: Permission.viewCostProfit,
        title: AppLocalizations.of(context).repPrices,
        child: PriceHistoryView(product: product),
      );
}

class PriceHistoryView extends ConsumerStatefulWidget {
  const PriceHistoryView({super.key, this.product});

  final Product? product;

  @override
  ConsumerState<PriceHistoryView> createState() => _PriceHistoryViewState();
}

class _PriceHistoryViewState extends ConsumerState<PriceHistoryView> {
  late Product? _product = widget.product;

  Future<void> _pick() async {
    final picked = await Navigator.of(context).push(
      MaterialPageRoute<Product>(
        builder: (context) => ProductPickerScreen(
          title: AppLocalizations.of(context).repPickProduct,
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _product = picked);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final money = ref.watch(anyMoneyProvider);
    final product = _product;
    int cost(int e6) => divRoundHalfUp(BigInt.from(e6), BigInt.from(1000000));
    // "+12.5" / "−3".
    String change(int bp) => l10n.percentValue(
          '${bp > 0 ? '+' : bp < 0 ? '−' : ''}'
          '${formatMinor(divRoundHalfUp(BigInt.from(bp.abs()), BigInt.from(10)), decimals: 1, locale: locale)}',
        );
    String supplier(PricePoint point) =>
        point.supplierName.isEmpty ? l10n.purCashSupplier : point.supplierName;

    return ReportPage<List<PricePoint>>(
      title: l10n.repPrices,
      empty: product == null ? l10n.repPickProduct : l10n.repPriceNone,
      value: product == null
          ? const AsyncData([])
          : ref.watch(priceHistoryProvider(product.id!)),
      isEmpty: (points) => points.isEmpty,
      controls: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              key: const ValueKey('prices-product'),
              title: Text(product?.name ?? l10n.repPickProduct),
              trailing: const Icon(Icons.search),
              onTap: _pick,
            ),
          ),
        ),
      ],
      lines: (points) => (
        points.length,
        (index) {
          final point = points[index];
          final code = point.currencyCode;
          final e6 = point.costE6;
          final bp = point.changeBp;
          return ListTile(
            key: ValueKey('prices-line-$index'),
            dense: true,
            title: Text('${formatDay(point.at, locale)} · ${supplier(point)}'),
            subtitle: Text(
              [
                [
                  stockQty(
                    point.qtyThousandths,
                    point.unitName,
                    locale: locale,
                  ),
                  if (point.unitPriceMinor case final price?)
                    '× ${money(price, code)}',
                ].join(' '),
                if (e6 != null) l10n.purCostsEach(money(cost(e6), code)),
              ].join(' · '),
            ),
            trailing: bp == null || bp == 0
                ? null
                : Text(
                    change(bp),
                    textDirection: TextDirection.ltr,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: bp > 0
                          ? theme.colorScheme.error
                          : theme.colorScheme.primary,
                    ),
                  ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    PurchaseDetailScreen(purchaseId: point.purchaseId),
              ),
            ),
          );
        },
      ),
      table: (points) => ReportTable(
        title: l10n.repPrices,
        fileName: 'price-history',
        about: product?.name ?? '',
        columns: [
          l10n.repColDate,
          l10n.repColSupplier,
          l10n.repColQty,
          l10n.repColUnit,
          l10n.repColPrice,
          l10n.repColCostOne,
          l10n.repColCurrency,
          '${l10n.repColChange} %',
        ],
        rows: [
          for (final point in points)
            [
              XlsxDate(point.at.toLocal()),
              XlsxText(supplier(point)),
              XlsxNumber(point.qtyThousandths, decimals: 3),
              XlsxText(point.unitName ?? ''),
              if (point.unitPriceMinor case final price?)
                XlsxNumber(price, decimals: money.decimals(point.currencyCode))
              else
                null,
              if (point.costE6 case final e6?)
                // (A cent's fraction counts for one piece of a carton.)
                XlsxNumber(
                  divRoundHalfUp(BigInt.from(e6), BigInt.from(1000)),
                  decimals: money.decimals(point.currencyCode) + 3,
                )
              else
                null,
              XlsxText(point.currencyCode),
              if (point.changeBp case final bp?)
                XlsxNumber(bp, decimals: 2)
              else
                null,
            ],
        ],
      ),
    );
  }
}

// ---- What we owe -----------------------------------------------------------------------------------

final owedByAgeProvider = FutureProvider.autoDispose<List<OwedByAge>>(
  (ref) => ref.watch(stockReportsProvider).owedByAge(),
);

/// WHAT WE OWE, BY AGE: each supplier and currency, and what of it is past
/// its day.
class OwedReportScreen extends ConsumerWidget {
  const OwedReportScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final money = ref.watch(anyMoneyProvider);
    return ReportPage<List<OwedByAge>>(
      title: l10n.repOwed,
      value: ref.watch(owedByAgeProvider),
      isEmpty: (lines) => lines.isEmpty,
      head: (lines) {
        final sums = <String, int>{};
        for (final line in lines) {
          sums[line.currencyCode] =
              (sums[line.currencyCode] ?? 0) + line.totalMinor;
        }
        return lines.isEmpty
            ? null
            : Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Text(
                  l10n.purWeOwe(
                    [
                      for (final MapEntry(key: code, value: minor)
                          in sums.entries)
                        money(minor, code),
                    ].join(' + '),
                  ),
                  key: const ValueKey('report-total'),
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              );
      },
      lines: (lines) => (
        lines.length,
        (index) {
          final line = lines[index];
          return ListTile(
            key: ValueKey('owed-line-$index'),
            title: Text(supplierName(l10n, line.supplier)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final bucket in AgingBucket.values)
                  if (line.byAge[bucket.index] != 0)
                    Text(
                      '${agingBucketLabel(l10n, bucket)}: '
                      '${money(line.byAge[bucket.index], line.currencyCode)}',
                    ),
                if (line.overdueMinor > 0)
                  Text(
                    l10n.repOverdue(
                      money(line.overdueMinor, line.currencyCode),
                    ),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
              ],
            ),
            trailing: ReportAmount(money(line.totalMinor, line.currencyCode)),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    SupplierAccountScreen(supplierId: line.supplier.id),
              ),
            ),
          );
        },
      ),
      table: (lines) => ReportTable(
        title: l10n.repOwed,
        fileName: 'suppliers-owed',
        columns: [
          l10n.repColSupplier,
          l10n.repColCurrency,
          for (final bucket in AgingBucket.values)
            agingBucketLabel(l10n, bucket),
          l10n.totalLabel,
          l10n.repColOverdue,
        ],
        rows: [
          for (final line in lines)
            [
              XlsxText(supplierName(l10n, line.supplier)),
              XlsxText(line.currencyCode),
              for (final minor in [
                ...line.byAge,
                line.totalMinor,
                line.overdueMinor,
              ])
                XlsxNumber(minor, decimals: money.decimals(line.currencyCode)),
            ],
        ],
      ),
    );
  }
}

/// STOCK OR PURCHASES CHANGED: a report on the screen is read again.
void refreshStockReports(ProviderContainer container) {
  container
    ..invalidate(expiringProvider)
    ..invalidate(slowMoversProvider)
    ..invalidate(pastStockProvider)
    ..invalidate(purchaseSumsProvider)
    ..invalidate(priceHistoryProvider)
    ..invalidate(owedByAgeProvider);
}
