import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/utils/date_ranges.dart';
import '../../core/utils/shop_clock.dart';
import '../../core/widgets/load_error_view.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_output.dart';
import '../debts/receipt_screen.dart' show StatementPeriod;
import '../invoice/invoice_providers.dart';
import '../stock/location_providers.dart';
import 'order_providers.dart';
import 'purchase_papers.dart';
import 'purchase_providers.dart';

/// THE PAPERS OF PURCHASES ON THE SCREEN (app 2.0.1): exactly as they print,
/// with Print / Share / WhatsApp / Save above them. [copy] as everywhere:
/// false right after the thing was saved, true when it is opened again.

/// A purchase as a paper.
class PurchasePaperScreen extends ConsumerWidget {
  const PurchasePaperScreen({
    super.key,
    required this.purchaseId,
    this.copy = true,
  });

  final int purchaseId;
  final bool copy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final prices = ref.watch(seesCostsProvider);
    // Where they came in: only in a shop with several places (app 2.0.2).
    final places = featureOn(Feature.multiLocation)
        ? ref.watch(allPlacesProvider).value
        : null;
    return _PaperPage<GoodsPaper>(
      title: l10n.purPaperPurchase,
      copy: copy,
      data: ref.watch(purchaseProvider(purchaseId)).whenData(
            (purchase) => purchase == null
                ? null
                : GoodsPaper.purchase(
                    purchase,
                    prices: prices,
                    place: places?[purchase.locationId],
                    supplier:
                        ref.watch(supplierProvider(purchase.supplierId)).value,
                  ),
          ),
      paper: goodsPaper,
    );
  }
}

/// Goods that went back to a supplier.
class PurchaseReturnPaperScreen extends ConsumerWidget {
  const PurchaseReturnPaperScreen({
    super.key,
    required this.returnId,
    this.copy = false,
  });

  final int returnId;
  final bool copy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final prices = ref.watch(seesCostsProvider);
    final places = featureOn(Feature.multiLocation)
        ? ref.watch(allPlacesProvider).value
        : null;
    final from = ref.watch(purchaseReturnProvider(returnId)).value?.purchaseId;
    final place = places == null || from == null
        ? null
        : places[ref.watch(purchaseProvider(from)).value?.locationId];
    return _PaperPage<GoodsPaper>(
      title: l10n.purPaperReturn,
      copy: copy,
      data: ref.watch(purchaseReturnProvider(returnId)).whenData(
            (document) => document == null
                ? null
                : GoodsPaper.goodsBack(
                    document,
                    prices: prices,
                    place: place,
                    supplier:
                        ref.watch(supplierProvider(document.supplierId)).value,
                  ),
          ),
      paper: goodsPaper,
    );
  }
}

/// An order (app 2.0.6): what is sent to the supplier. Never marked "copy" —
/// it is the same request however often it is sent.
class OrderPaperScreen extends ConsumerWidget {
  const OrderPaperScreen({super.key, required this.orderId});

  final int orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prices = ref.watch(seesCostsProvider);
    return _PaperPage<GoodsPaper>(
      title: AppLocalizations.of(context).ordPaperTitle,
      copy: false,
      data: ref.watch(orderProvider(orderId)).whenData(
            (order) => order == null
                ? null
                : GoodsPaper.order(
                    order,
                    prices: prices,
                    supplier:
                        ref.watch(supplierProvider(order.supplierId)).value,
                  ),
          ),
      paper: goodsPaper,
    );
  }
}

/// What the receipt of entry [id] prints; null when there is no such entry.
final supplierReceiptProvider = FutureProvider.autoDispose
    .family<SupplierReceiptData?, int>((ref, id) async {
  // (Read again when something about the supplier changes.)
  ref.watch(owedToSuppliersProvider);
  final repository = ref.watch(supplierRepositoryProvider);
  final entry = await repository.entryById(id);
  if (entry == null) return null;
  final supplier = await repository.byId(entry.supplierId);
  if (supplier == null) return null;
  final around =
      supplier.isCash ? null : await repository.balanceAround(entry.id);
  return SupplierReceiptData(
    entry: entry,
    supplier: supplier,
    beforeMinor: around?.before,
    afterMinor: around?.after,
  );
});

/// The receipt of a payment to a supplier.
class SupplierReceiptScreen extends ConsumerWidget {
  const SupplierReceiptScreen({
    super.key,
    required this.entryId,
    this.copy = false,
  });

  final int entryId;
  final bool copy;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _PaperPage(
        title: AppLocalizations.of(context).purPaperVoucher,
        copy: copy,
        data: ref.watch(supplierReceiptProvider(entryId)),
        paper: supplierReceiptPaper,
      );
}

typedef _StatementKey = ({int supplierId, DateTime? from, DateTime? to});

final supplierStatementProvider = FutureProvider.autoDispose
    .family<SupplierStatementData?, _StatementKey>((ref, key) async {
  ref.watch(owedToSuppliersProvider);
  final repository = ref.watch(supplierRepositoryProvider);
  if (await repository.byId(key.supplierId) == null) return null;
  return SupplierStatementData(
    statement: await repository.statement(
      key.supplierId,
      from: key.from,
      to: key.to,
    ),
    printedAt: ShopClock.now(),
  );
});

/// The statement of a supplier's account: the period, then the paper.
class SupplierStatementScreen extends ConsumerStatefulWidget {
  const SupplierStatementScreen({super.key, required this.supplierId});

  final int supplierId;

  @override
  ConsumerState<SupplierStatementScreen> createState() =>
      _SupplierStatementScreenState();
}

class _SupplierStatementScreenState
    extends ConsumerState<SupplierStatementScreen> {
  StatementPeriod _period = StatementPeriod.thisMonth;
  DateRange? _custom;

  _StatementKey get _key {
    final now = ShopClock.now().toLocal();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final (from, to) = switch (_period) {
      StatementPeriod.thisMonth => (startOfMonth(now), tomorrow),
      StatementPeriod.last30 => (
          DateTime(now.year, now.month, now.day - 29),
          tomorrow,
        ),
      StatementPeriod.all => (null, null),
      StatementPeriod.custom => (_custom?.from, _custom?.to),
    };
    return (supplierId: widget.supplierId, from: from, to: to);
  }

  Future<void> _select(StatementPeriod period) async {
    if (period != StatementPeriod.custom) {
      setState(() => _period = period);
      return;
    }
    final now = ShopClock.now().toLocal();
    final current = _custom;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 20),
      lastDate: DateTime(now.year + 1),
      initialDateRange: current == null
          ? null
          : DateTimeRange(
              start: current.from,
              end: current.to.subtract(const Duration(days: 1)),
            ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _custom = customRange(picked.start, picked.end);
      _period = StatementPeriod.custom;
    });
  }

  String _label(AppLocalizations l10n, StatementPeriod period) =>
      switch (period) {
        StatementPeriod.thisMonth => l10n.periodThisMonth,
        StatementPeriod.last30 => l10n.statementLast30,
        StatementPeriod.all => l10n.statementWholeAccount,
        StatementPeriod.custom => l10n.periodCustom,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return _PaperPage<SupplierStatementData>(
      title: l10n.accountStatement,
      copy: false,
      data: ref.watch(supplierStatementProvider(_key)),
      paper: supplierStatementPaper,
      above: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Row(
          children: [
            for (final period in StatementPeriod.values) ...[
              if (period != StatementPeriod.values.first)
                const SizedBox(width: 8),
              ChoiceChip(
                key: ValueKey('supplier-statement-${period.name}'),
                label: Text(_label(l10n, period)),
                selected: _period == period,
                onSelected: (_) => _select(period),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A paper with its buttons.
class _PaperPage<T extends Object> extends ConsumerWidget {
  const _PaperPage({
    required this.title,
    required this.copy,
    required this.data,
    required this.paper,
    this.above,
  });

  final String title;
  final bool copy;

  /// Null in it = there is no such paper.
  final AsyncValue<T?> data;
  final LedgerPaper Function(T data) paper;
  final Widget? above;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final render = ref.watch(invoiceRenderContextProvider).value;
    final page = data.when(
      skipLoadingOnReload: true,
      loading: () => const SizedBox.shrink(),
      error: LoadErrorView.new,
      data: (found) {
        if (found == null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(l10n.ledgerEmpty, textAlign: TextAlign.center),
            ),
          );
        }
        final made = paper(found);
        return ListView(
          key: const ValueKey('purchase-paper'),
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            16 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            PaperActions(paper: made, copy: copy),
            const SizedBox(height: 16),
            if (render != null)
              LedgerPaperPreview(
                key: const ValueKey('purchase-paper-preview'),
                paper: made,
                context_: render,
                copy: copy,
              ),
          ],
        );
      },
    );
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: above == null
          ? page
          : Column(children: [above!, Expanded(child: page)]),
    );
  }
}
