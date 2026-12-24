import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/format/region_format.dart';
import '../../core/logging/error_log.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/utils/bidi.dart';
import '../../core/widgets/hub_only_notice.dart';
import '../../core/widgets/load_error_view.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/product.dart';
import '../../domain/models/stock.dart';
import '../../domain/models/supplier.dart';
import '../../l10n/generated/app_localizations.dart';
import '../purchases/order_providers.dart';
import '../purchases/purchase_providers.dart';
import '../purchases/suppliers_screen.dart';
import '../security/audit_providers.dart';
import '../users/authorize.dart';
import 'stock_dialogs.dart';
import 'stock_providers.dart';
import 'stock_report_screens.dart' show openPriceHistory;
import 'stock_text.dart';

/// THE STOCK OF ONE PRODUCT (app 2.0.0, docs/inventory-design.md §6.3): how
/// many there are, "I counted…", "Write off", its minimum, and everything
/// that ever moved it — newest first, each line with what was left after it.
///
/// Counting and writing off happen at once, on any device, offline. The
/// minimum is the shop's rule: the main device's.
class StockProductScreen extends ConsumerStatefulWidget {
  const StockProductScreen({super.key, required this.product});

  final Product product;

  @override
  ConsumerState<StockProductScreen> createState() => _StockProductScreenState();
}

class _StockProductScreenState extends ConsumerState<StockProductScreen> {
  static const int _page = 50;

  int _limit = _page;
  List<StockMovement>? _shown;

  int get _id => widget.product.id!;

  /// Runs [write], says what went wrong in the seller's words, and shows
  /// the new numbers.
  Future<void> _change(
    Future<void> Function(int placeId) write,
  ) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      final place = await container.read(stockViewPlaceProvider.future);
      if (place == null) return;
      await write(place.id);
    } on Object catch (error, stack) {
      if (!isDeviceRefusal(error)) {
        reportError(error, stack, context: 'stock change');
      }
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              isDeviceRefusal(error)
                  ? deviceRefusalText(l10n, error)
                  : l10n.saveFailedGeneric,
            ),
          ),
        );
    } finally {
      refreshStockData(container);
      container.invalidate(auditLogProvider);
    }
  }

  Future<void> _count(StockOnHand? stock, String unit) async {
    if (!await authorize(context, Permission.adjustStock) || !mounted) return;
    final repository = ref.read(stockRepositoryProvider);
    final counted = await showDialog<CountChoice>(
      context: context,
      builder: (_) => StockCountDialog(
        name: widget.product.name,
        unitName: unit,
        nowThousandths: stock?.isCounted ?? false ? stock!.qtyThousandths : null,
      ),
    );
    if (counted == null || !mounted) return;
    await _change(
      (place) => repository.count(
        productId: _id,
        locationId: place,
        countedThousandths: counted.qtyThousandths,
        expiresAt: counted.expiresAt,
      ),
    );
  }

  Future<void> _writeOff(String unit) async {
    final approval = await authorizeBy(
      context,
      Permission.adjustStock,
      detail: widget.product.name,
    );
    if (approval == null || !mounted) return;
    final repository = ref.read(stockRepositoryProvider);
    final choice = await showDialog<WriteOffChoice>(
      context: context,
      builder: (_) => WriteOffDialog(name: widget.product.name, unitName: unit),
    );
    if (choice == null || !mounted) return;
    await _change(
      (place) => repository.writeOff(
        productId: _id,
        locationId: place,
        qtyThousandths: choice.qtyThousandths,
        reason: choice.reason,
        note: choice.note,
        approvedBy: approval.approvedByName,
      ),
    );
  }

  Future<void> _cancelWriteOff(StockMovement line, String unit) async {
    final approval = await authorizeBy(
      context,
      Permission.adjustStock,
      detail: widget.product.name,
    );
    if (approval == null || !mounted) return;
    final locale = ref.read(appLocaleProvider).languageCode;
    final repository = ref.read(stockRepositoryProvider);
    final sure = await showDialog<bool>(
      context: context,
      builder: (_) => CancelWriteOffDialog(
        qty: stockQty(line.qtyThousandths.abs(), unit, locale: locale),
      ),
    );
    if (sure != true || !mounted) return;
    await _change(
      (_) => repository.cancelWriteOff(
        line.id,
        approvedBy: approval.approvedByName,
      ),
    );
  }

  Future<void> _minimum(StockOnHand? stock, String unit) async {
    if (!await authorize(context, Permission.adjustStock) || !mounted) return;
    final repository = ref.read(stockRepositoryProvider);
    final choice = await showDialog<MinimumChoice>(
      context: context,
      builder: (_) => StockMinimumDialog(
        name: widget.product.name,
        unitName: unit,
        minThousandths: stock?.minThousandths,
        fillToThousandths: stock?.fillToThousandths,
        withFill: featureOn(Feature.purchases),
      ),
    );
    if (choice == null || !mounted) return;
    await _change(
      (place) => repository.setMinimum(
        productId: _id,
        locationId: place,
        minThousandths: choice.minThousandths,
        fillToThousandths: () => choice.fillToThousandths,
      ),
    );
  }

  /// Whom it is ordered from: the shop's rule, like the minimum.
  Future<void> _pickSupplier() async {
    if (!await authorize(context, Permission.manageProducts) || !mounted) {
      return;
    }
    final picked = await Navigator.of(context).push(
      MaterialPageRoute<Supplier>(
        builder: (_) => const SuppliersScreen(pick: true, withoutCash: true),
      ),
    );
    if (picked == null || !mounted) return;
    await _writeSupplier(picked.id);
  }

  Future<void> _setSupplier(int? supplierId) async {
    if (!await authorize(context, Permission.manageProducts) || !mounted) {
      return;
    }
    await _writeSupplier(supplierId);
  }

  Future<void> _writeSupplier(int? supplierId) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final products = container.read(productRepositoryProvider);
    await _change((_) => products.setSupplier(_id, supplierId));
    refreshOrders(container);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final unit = unitNameOf(ref, widget.product.unitId);
    final found = ref.watch(stockOfProductProvider(_id));
    final stock = found.value;
    final history = ref.watch(
      stockHistoryProvider((productId: _id, limit: _limit)),
    );
    final lines = _shown = history.value ?? _shown;

    if (found.hasError) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.product.name)),
        body: LoadErrorView(found.error!, found.stackTrace),
      );
    }
    final counted = stock?.isCounted ?? false;
    final facts = [
      if (stock?.countedAt case final at?)
        l10n.stkCountedOn(paperDateTime(at.toLocal(), language: locale))
      else if (!found.isLoading)
        l10n.stkNotCounted,
      if (stock?.lastSaleAt case final at?)
        l10n.stkLastSale(paperDateTime(at.toLocal(), language: locale)),
    ];

    final minimum = stock?.minThousandths == null
        ? l10n.stkMinimumNone
        : stockQty(stock!.minThousandths!, unit, locale: locale);
    // Whom it is ordered from (app 2.0.6).
    final buys = featureOn(Feature.purchases);
    final supplierId =
        buys ? ref.watch(productSupplierProvider(_id)).value : null;
    final supplier = supplierId == null
        ? null
        : ref.watch(supplierProvider(supplierId)).value;

    return Scaffold(
      appBar: AppBar(title: Text(widget.product.name)),
      body: ListView.builder(
        key: const ValueKey('stock-product'),
        padding: EdgeInsets.only(
          bottom: 16 + MediaQuery.paddingOf(context).bottom,
        ),
        itemCount: 1 + (lines?.length ?? 0),
        itemBuilder: (context, index) {
          if (index > 0) {
            if (index == lines!.length && lines.length >= _limit) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && lines.length >= _limit) {
                  setState(() => _limit += _page);
                }
              });
            }
            final line = lines[index - 1];
            return StockMovementTile(
              line: line,
              unitName: unit,
              onCancel: line.type == StockMovementType.writeOff &&
                      !line.reversed &&
                      line.returnId == null
                  ? () => _cancelWriteOff(line, unit)
                  : null,
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Column(
                  children: [
                    Text(l10n.stkInStock, style: theme.textTheme.titleSmall),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        counted
                            ? stockQty(
                                stock!.qtyThousandths,
                                unit,
                                locale: locale,
                              )
                            : '–',
                        key: const ValueKey('stock-product-qty'),
                        style: theme.textTheme.displaySmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: stock?.isLow ?? false
                              ? theme.colorScheme.error
                              : null,
                        ),
                      ),
                    ),
                    for (final fact in facts)
                      Text(
                        fact,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      key: const ValueKey('stock-product-count'),
                      onPressed: () => _count(stock, unit),
                      icon: const Icon(Icons.checklist),
                      label: Text(l10n.stkICounted),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('stock-product-write-off'),
                      onPressed: () => _writeOff(unit),
                      icon: const Icon(Icons.delete_sweep_outlined),
                      label: Text(l10n.stkWriteOff),
                    ),
                  ],
                ),
              ),
              HubOnly(
                child: ListTile(
                  key: const ValueKey('stock-product-minimum'),
                  leading: const Icon(Icons.notifications_none),
                  title: Text(l10n.stkMinimum),
                  subtitle: Text(
                    stock?.fillToThousandths == null ||
                            !featureOn(Feature.purchases)
                        ? minimum
                        : l10n.stkMinimumFill(
                            minimum,
                            stockQty(
                              stock!.fillToThousandths!,
                              unit,
                              locale: locale,
                            ),
                          ),
                  ),
                  trailing: const Icon(Icons.edit_outlined),
                  enabled: !DeviceGate.isClient,
                  onTap: () => _minimum(stock, unit),
                ),
              ),
              if (buys)
                HubOnly(
                  child: ListTile(
                    key: const ValueKey('stock-product-supplier'),
                    leading: const Icon(Icons.local_shipping_outlined),
                    title: Text(l10n.ordUsualSupplier),
                    subtitle: Text(supplier?.name ?? l10n.ordSupplierAuto),
                    trailing: supplierId == null || DeviceGate.isClient
                        ? const Icon(Icons.edit_outlined)
                        : IconButton(
                            key: const ValueKey('stock-product-supplier-none'),
                            tooltip: l10n.ordSupplierAuto,
                            icon: const Icon(Icons.clear),
                            onPressed: () => _setSupplier(null),
                          ),
                    enabled: !DeviceGate.isClient,
                    onTap: _pickSupplier,
                  ),
                ),
              if (buys && ref.watch(seesCostsProvider))
                ListTile(
                  key: const ValueKey('stock-product-prices'),
                  leading: const Icon(Icons.trending_up),
                  title: Text(l10n.repPrices),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () =>
                      openPriceHistory(context, product: widget.product),
                ),
              const Divider(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Text(
                  l10n.stkHistory,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
              if (lines != null && lines.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    l10n.stkHistoryEmpty,
                    key: const ValueKey('stock-history-empty'),
                    style: TextStyle(color: theme.colorScheme.outline),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// One line of a product's history: what happened, when and by whom, how
/// many it moved, and how many were left.
class StockMovementTile extends ConsumerWidget {
  const StockMovementTile({
    super.key,
    required this.line,
    required this.unitName,
    this.onCancel,
  });

  final StockMovement line;

  /// The product's unit now; a movement keeps the one it was made in.
  final String unitName;

  /// Takes a write-off back; null = nothing to take back.
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final own = line.baseUnitName?.trim() ?? '';
    final qty = line.qtyThousandths;
    final counted = line.countedThousandths;
    final facts = [
      paperDateTime(line.movedAt.toLocal(), language: locale),
      ?line.userName,
      if (line.reason != null) writeOffReasonText(l10n, line.reason),
      ?line.note,
      if (line.reversed) l10n.stkCancelled,
    ];
    final title = [
      if (line.undoesCount)
        l10n.stkMoveCountUndone
      else
        stockMovementText(l10n, line.type),
      if (line.docNo case final no?)
        isolateForRtl(l10n.localeName, localizeDigitShapes(no, locale)),
    ].join(' ');
    final number = counted != null && line.type != StockMovementType.countFix
        // A count says what was counted, not what it changed.
        ? '= ${formatQuantity(counted, locale: locale)}'
        : '${qty > 0 ? '+' : ''}${formatQuantity(qty, locale: locale)}';
    return ListTile(
      key: ValueKey('stock-move-${line.id}'),
      dense: true,
      title: Text(title),
      subtitle: Text(facts.where((f) => f.trim().isNotEmpty).join(' · ')),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.34,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Directionality(
                      // "+2" and "−2" are read left to right everywhere.
                      textDirection: TextDirection.ltr,
                      child: Text(
                        number,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          decoration: line.reversed
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      line.runningThousandths == null
                          ? l10n.stkLeftArchived
                          : l10n.stkLeft(
                              stockQty(
                                line.runningThousandths!,
                                own.isEmpty ? unitName : own,
                                locale: locale,
                              ),
                            ),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (onCancel != null)
            PopupMenuButton<void>(
              key: ValueKey('stock-move-menu-${line.id}'),
              itemBuilder: (_) => [
                PopupMenuItem<void>(
                  key: ValueKey('stock-move-cancel-${line.id}'),
                  onTap: onCancel,
                  child: Text(l10n.stkCancelWriteOff),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
