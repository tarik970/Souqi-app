import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/document_number.dart';
import '../../core/providers.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/save_guard.dart';
import '../../core/widgets/sideways.dart';
import '../../data/repositories/order_repository.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/purchase.dart';
import '../../domain/models/purchase_order.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_widgets.dart' show DebtBadge, formatDay;
import '../security/audit_providers.dart';
import '../stock/stock_text.dart' show stockQty;
import '../sync/sync_providers.dart' show clientRuntimeProvider;
import '../users/authorize.dart';
import 'order_edit_screen.dart';
import 'order_providers.dart';
import 'purchase_detail_screen.dart';
import 'purchase_dialogs.dart';
import 'purchase_form_screen.dart';
import 'purchase_paper_screens.dart';
import 'purchase_providers.dart';
import 'purchase_text.dart';
import 'supplier_account_screen.dart';

/// Opens "What to order" — behind `receivePurchases`, like receiving.
Future<void> openWhatToOrder(BuildContext context) async {
  final navigator = Navigator.of(context);
  if (!await authorize(
    context,
    Permission.receivePurchases,
    opensAScreen: true,
  )) {
    return;
  }
  if (!navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => const WhatToOrderScreen()),
  );
}

/// WHAT TO ORDER (app 2.0.6, docs/inventory-design.md §11.2): how long an
/// order should last, then the suppliers something is to be ordered from —
/// for the whole shop, all its places together. A supplier opens the list.
class WhatToOrderScreen extends ConsumerWidget {
  const WhatToOrderScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final cover = ref.watch(orderCoverDaysProvider).value;
    final list = ref.watch(orderSuppliersProvider);
    final suppliers = list.value;

    void open(OrderEditScreen page) => unawaited(
          Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => page)),
        );
    Widget hint(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(text, style: theme.textTheme.bodySmall),
        );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.ordWhatTitle)),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('order-new'),
        heroTag: null,
        onPressed: () => open(const OrderEditScreen(suggest: false)),
        icon: const Icon(Icons.add),
        label: Text(l10n.ordNew),
      ),
      body: ListView(
        key: const ValueKey('what-to-order'),
        padding: EdgeInsets.only(
          top: 8,
          bottom: 88 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.ordCover, style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final days in {...orderCoverChoices, ?cover}.toList()
                      ..sort())
                      ChoiceChip(
                        key: ValueKey('order-cover-$days'),
                        label: Text(l10n.daysCount(days)),
                        selected: days == cover,
                        onSelected: (_) => setOrderCoverDays(
                          ProviderScope.containerOf(context, listen: false),
                          days,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (suppliers == null)
            list.hasError
                ? LoadErrorView(list.error!, list.stackTrace)
                : const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  )
          else ...[
            if (suppliers.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  l10n.ordNothing,
                  key: const ValueKey('order-nothing'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.colorScheme.outline),
                ),
              ),
            for (final supplier in suppliers)
              ListTile(
                key: ValueKey('order-from-${supplier.id ?? 'none'}'),
                leading: Icon(
                  supplier.id == null
                      ? Icons.help_outline
                      : Icons.local_shipping_outlined,
                ),
                title: Text(
                  supplier.id == null ? l10n.ordNoSupplier : supplier.name,
                ),
                subtitle: Text(l10n.purLineCount(supplier.products)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(OrderEditScreen(supplierId: supplier.id)),
              ),
          ],
          const Divider(height: 1),
          hint(l10n.ordWhatHint),
          hint(l10n.ordSoldHint),
          hint(l10n.ordNotCountedHint),
        ],
      ),
    );
  }
}

String orderStateText(AppLocalizations l10n, OrderState state) =>
    switch (state) {
      OrderState.open => l10n.ordStateOpen,
      OrderState.partly => l10n.ordStatePartly,
      OrderState.received => l10n.ordStateReceived,
      OrderState.cancelled => l10n.ordStateCancelled,
      OrderState.restCancelled => l10n.ordStateRest,
    };

/// THE ORDERS THAT WERE SENT (app 2.0.6), newest first; those something is
/// still expected of on top of the choice.
class OrdersScreen extends ConsumerStatefulWidget {
  const OrdersScreen({super.key});

  @override
  ConsumerState<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends ConsumerState<OrdersScreen> {
  static const int _page = OrderRepository.pageSize;

  OrderFilter _filter = OrderFilter.open;
  int _limit = _page;
  List<PurchaseOrder>? _shown;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final list = ref.watch(
      ordersProvider((filter: _filter, supplierId: null, limit: _limit)),
    );
    final orders = _shown = list.value ?? _shown;

    final Widget body;
    if (orders == null && list.hasError) {
      body = LoadErrorView(list.error!, list.stackTrace);
    } else if (orders == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (orders.isEmpty) {
      body = ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              l10n.ordNone,
              key: const ValueKey('orders-empty'),
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.colorScheme.outline),
            ),
          ),
        ],
      );
    } else {
      body = ListView.builder(
        key: const ValueKey('orders-list'),
        padding: EdgeInsets.only(
          bottom: 16 + MediaQuery.paddingOf(context).bottom,
        ),
        itemCount: orders.length,
        itemBuilder: (context, index) {
          if (index == orders.length - 1 && orders.length >= _limit) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && orders.length >= _limit) {
                setState(() => _limit += _page);
              }
            });
          }
          final order = orders[index];
          return ListTile(
            key: ValueKey('order-row-${order.id}'),
            title: Text(order.supplierName),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  [
                    l10n.ordNumber(
                      paperNo(l10n, order.seriesNo, order.seriesPrefix),
                    ),
                    formatDay(order.orderedAt, locale),
                    l10n.purLineCount(order.lineCount),
                  ].join(' · '),
                ),
                DebtBadge(orderStateText(l10n, order.state), alert: false),
              ],
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => OrderScreen(orderId: order.id),
              ),
            ),
          );
        },
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(l10n.ordOrders)),
      body: FoldingColumn(
        children: [
          SizedBox(
            width: double.infinity,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  for (final (filter, label) in [
                    (OrderFilter.open, l10n.ordFilterOpen),
                    (OrderFilter.all, l10n.filterAll),
                    (OrderFilter.cancelled, l10n.ordFilterCancelled),
                  ])
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        key: ValueKey('orders-filter-${filter.name}'),
                        label: Text(label),
                        selected: _filter == filter,
                        onSelected: (_) => setState(() {
                          _filter = filter;
                          _limit = _page;
                          _shown = null;
                        }),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

/// ONE ORDER: what was asked for, how much of it came and with which
/// purchases — received from here (what is taken off the delivery stays
/// open), sent again, or cancelled.
class OrderScreen extends ConsumerStatefulWidget {
  const OrderScreen({super.key, required this.orderId});

  final int orderId;

  @override
  ConsumerState<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends ConsumerState<OrderScreen> {
  bool _busy = false;

  int get _id => widget.orderId;

  void _push(WidgetBuilder builder) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: builder));

  /// RECEIVING STARTS FROM THE ORDER. A delivery of it that was begun on
  /// this phone and not received yet is opened again, not begun twice.
  Future<void> _receive(PurchaseOrder order) async {
    if (_busy) return;
    setState(() => _busy = true);
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      final purchases = container.read(purchaseRepositoryProvider);
      final lines = {for (final item in order.items) item.id};
      final kept = (await purchases.drafts())
          .where(
            (draft) =>
                draft.draft.correctsId == null &&
                draft.draft.lines
                    .any((line) => lines.contains(line.orderItemId)),
          )
          .firstOrNull;
      PurchaseDraft? draft;
      if (kept == null) {
        final base = await container.read(baseCurrencyProvider.future);
        final supplier = await container
            .read(supplierRepositoryProvider)
            .byId(order.supplierId);
        final made =
            await container.read(orderRepositoryProvider).draftToReceive(
                  _id,
                  currencyCode: supplier?.currencyCode ?? base.code,
                );
        final costs = container.read(seesCostsProvider);
        draft = made.copyWith(
          taxInCost: await container.read(purchaseTaxInCostProvider.future),
          // (Whoever sees no prices does not receive with prices unseen: the
          // purchase waits for them.)
          lines: costs
              ? null
              : [
                  for (final line in made.lines)
                    line.copyWith(priceMinor: () => null),
                ],
        );
      }
      if (!mounted) return;
      await openPurchaseForm(context, draftId: kept?.id, draft: draft);
      refreshOrders(container);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel(PurchaseOrder order) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final approval = await authorizeBy(
      context,
      Permission.receivePurchases,
      detail: order.supplierName,
    );
    if (approval == null || !mounted) return;
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => PurchaseReasonDialog(
        title: order.state == OrderState.partly
            ? l10n.ordCancelRest
            : l10n.ordCancel,
        message: l10n.ordCancelText,
        action: order.state == OrderState.partly
            ? l10n.ordCancelRest
            : l10n.ordCancel,
        back: l10n.ordKeep,
        optional: true,
      ),
    );
    if (reason == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await runSave<bool>(
        context,
        what: 'order cancel',
        () => container
            .read(orderRepositoryProvider)
            .cancel(_id, reason: reason, approvedBy: approval.approvedByName),
      );
      container.read(clientRuntimeProvider)?.pushNow();
    } finally {
      refreshOrders(container);
      container.invalidate(auditLogProvider);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final found = ref.watch(orderProvider(_id));
    final order = found.value;
    if (order == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.ordPaperTitle)),
        body: found.hasError
            ? LoadErrorView(found.error!, found.stackTrace)
            : found.isLoading
                ? const Center(child: CircularProgressIndicator())
                : Center(child: Text(l10n.purErrNotFound)),
      );
    }
    final money = ref.watch(anyMoneyProvider);
    final costs = ref.watch(seesCostsProvider) && order.currencyCode != null;
    final deliveries = ref.watch(orderDeliveriesProvider(_id)).value ?? const [];
    Widget fact(String text) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
          child: Text(text),
        );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.ordNumber(paperNo(l10n, order.seriesNo, order.seriesPrefix)),
        ),
        actions: [
          IconButton(
            key: const ValueKey('order-paper-open'),
            tooltip: l10n.ordSendPrint,
            icon: const Icon(Icons.send),
            onPressed: () => _push((_) => OrderPaperScreen(orderId: _id)),
          ),
        ],
      ),
      body: ListView(
        key: const ValueKey('order-detail'),
        padding: EdgeInsets.only(
          top: 8,
          bottom: 16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          ListTile(
            key: const ValueKey('order-supplier-open'),
            leading: const Icon(Icons.local_shipping_outlined),
            title: Text(order.supplierName),
            subtitle: Text(
              [
                formatDay(order.orderedAt, locale),
                ?order.userName,
              ].join(' · '),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _push(
              (_) => SupplierAccountScreen(supplierId: order.supplierId),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Wrap(
              children: [
                DebtBadge(
                  orderStateText(l10n, order.state),
                  key: const ValueKey('order-state'),
                  alert: order.cancelledAt != null,
                ),
              ],
            ),
          ),
          if ((order.cancelReason ?? '').isNotEmpty)
            fact('${l10n.reasonLabel}: ${order.cancelReason}'),
          if ((order.note ?? '').isNotEmpty) fact(order.note!),
          if (order.state.isOpen)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: const ValueKey('order-receive'),
                    onPressed: _busy ? null : () => _receive(order),
                    icon: const Icon(Icons.move_to_inbox),
                    label: Text(l10n.purReceiveGoods),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('order-cancel'),
                    onPressed: _busy ? null : () => _cancel(order),
                    icon: const Icon(Icons.block),
                    label: Text(
                      order.state == OrderState.partly
                          ? l10n.ordCancelRest
                          : l10n.ordCancel,
                    ),
                  ),
                ],
              ),
            ),
          const Divider(),
          for (final item in order.items)
            ListTile(
              key: ValueKey('order-item-${item.id}'),
              title: Text(item.name),
              subtitle: Text(
                [
                  [
                    stockQty(
                      item.qtyThousandths,
                      item.unitName,
                      locale: locale,
                    ),
                    if (costs && item.unitPriceMinor != null)
                      '× ${money.plain(item.unitPriceMinor!, order.currencyCode!)}',
                  ].join(' '),
                  if (item.receivedThousandths > 0)
                    l10n.ordCame(
                      stockQty(
                        item.receivedThousandths,
                        item.baseUnitName ?? item.unitName,
                        locale: locale,
                      ),
                      stockQty(
                        item.baseThousandths,
                        item.baseUnitName ?? item.unitName,
                        locale: locale,
                      ),
                    ),
                ].join(' · '),
              ),
              trailing: item.openThousandths == 0
                  ? Icon(Icons.check, color: theme.colorScheme.primary)
                  : null,
            ),
          if (costs && (order.totalMinor ?? 0) > 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                children: [
                  Text(l10n.ordPaperTotal),
                  Text(
                    money(order.totalMinor!, order.currencyCode!),
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          if (deliveries.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(
                l10n.ordDeliveries,
                style: theme.textTheme.titleSmall
                    ?.copyWith(color: theme.colorScheme.primary),
              ),
            ),
            for (final delivery in deliveries)
              ListTile(
                key: ValueKey('order-delivery-${delivery.id}'),
                title: Text(
                  l10n.purNumber(
                    paperNo(
                      l10n,
                      seriesNumberOf(delivery.purchaseNo),
                      delivery.prefix,
                    ),
                  ),
                ),
                subtitle: Text(formatDay(delivery.at, locale)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _push(
                  (_) => PurchaseDetailScreen(purchaseId: delivery.id),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
