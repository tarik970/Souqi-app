import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/providers.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/repositories/purchase_repository.dart' show PurchaseFilter;
import '../../data/repositories/supplier_repository.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/supplier.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_widgets.dart' show DebtBadge, formatDay;
import '../users/authorize.dart';
import '../users/user_session.dart';
import 'purchase_dialogs.dart';
import 'purchase_detail_screen.dart';
import 'purchase_form_screen.dart';
import 'purchase_paper_screens.dart';
import 'purchase_providers.dart';
import 'purchase_text.dart';
import 'supplier_form_screen.dart';
import 'supplier_merge_actions.dart';
import 'supplier_payment_screen.dart';
import 'to_pay_screen.dart';

/// ONE SUPPLIER (app 2.0.1, docs/inventory-design.md §8.4): what the shop
/// owes them — one balance per currency —, what is still to pay, and every
/// entry of the account with the balance after it, newest first.
///
/// Balances and payments are behind `paySuppliers`; whoever only receives
/// goods sees who the supplier is and what came from them.
class SupplierAccountScreen extends ConsumerStatefulWidget {
  const SupplierAccountScreen({super.key, required this.supplierId});

  final int supplierId;

  @override
  ConsumerState<SupplierAccountScreen> createState() =>
      _SupplierAccountScreenState();
}

enum _AccountMenu { edit, statement, opening, adjust, merge }

class _SupplierAccountScreenState extends ConsumerState<SupplierAccountScreen> {
  static const int _page = 50;

  int _limit = _page;
  List<SupplierEntry>? _shown;

  int get _id => widget.supplierId;

  void _push(WidgetBuilder builder) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: builder));

  Future<void> _pay() async {
    if (!await authorize(context, Permission.paySuppliers) || !mounted) return;
    _push((_) => SupplierPaymentScreen(supplierId: _id));
  }

  /// The opening balance, or a correction of the balance with its reason.
  Future<void> _adjust({required bool opening}) async {
    final approval = await authorizeBy(context, Permission.manageSuppliers);
    if (approval == null || !mounted) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final repository = container.read(supplierRepositoryProvider);
    final supplier = await repository.byId(_id);
    if (supplier == null || !mounted) return;
    final choice = await showDialog<BalanceChoice>(
      context: context,
      builder: (_) => SupplierBalanceDialog(supplier: supplier, opening: opening),
    );
    if (choice == null || !mounted) return;
    await runSave<SupplierEntry>(
      context,
      what: 'supplier balance',
      () => repository.adjust(
        supplierId: _id,
        signedMinor: choice.signedMinor,
        currencyCode: choice.currencyCode,
        opening: opening,
        reason: choice.reason,
        dueAt: choice.dueAt,
        approvedBy: approval.approvedByName,
      ),
    );
    refreshAfterPurchase(container);
  }

  /// "It is another supplier too" (app 2.0.5): on to the one that is kept.
  Future<void> _merge(Supplier supplier) async {
    final navigator = Navigator.of(context);
    final kept = await mergeSupplier(context, supplier);
    if (kept == null || !navigator.mounted) return;
    await navigator.pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => SupplierAccountScreen(supplierId: kept.id),
      ),
    );
  }

  Future<void> _cancel(SupplierEntry entry) async {
    final approval = await authorizeBy(
      context,
      entry.type == SupplierEntryType.payment
          ? Permission.paySuppliers
          : Permission.manageSuppliers,
    );
    if (approval == null || !mounted) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => PurchaseReasonDialog(
        title: l10n.reverseTitle,
        message: entry.fromDrawer
            ? l10n.purCancelDrawer
            : l10n.reverseMessage,
        action: l10n.reverseEntry,
      ),
    );
    if (reason == null || !mounted) return;
    await runSave<bool>(
      context,
      what: 'supplier entry reversal',
      () async {
        try {
          await container.read(supplierRepositoryProvider).reverse(
                entry.id,
                reason: reason,
                approvedBy: approval.approvedByName,
              );
        } on SupplierEntryException catch (problem) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(content: Text(supplierProblemText(l10n, problem))),
            );
        }
        return true;
      },
    );
    refreshAfterPurchase(container);
  }

  Future<void> _openEntry(SupplierEntry entry, Supplier supplier) async {
    final purchase = entry.purchaseId;
    final goodsBack = entry.purchaseReturnId;
    if (entry.type == SupplierEntryType.payment ||
        entry.type == SupplierEntryType.refund && goodsBack == null) {
      _push((_) => SupplierReceiptScreen(entryId: entry.id, copy: true));
    } else if (goodsBack != null) {
      _push((_) => PurchaseReturnPaperScreen(returnId: goodsBack, copy: true));
    } else if (purchase != null) {
      _push((_) => PurchaseDetailScreen(purchaseId: purchase));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final money = ref.watch(anyMoneyProvider);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final found = ref.watch(supplierProvider(_id));
    final supplier = found.value;
    final mayPay = ref.watch(
      userSessionProvider
          .select((session) => session.allows(Permission.paySuppliers)),
    );
    if (supplier == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.purSuppliers)),
        body: found.hasError
            ? LoadErrorView(found.error!, found.stackTrace)
            : found.isLoading
                ? const Center(child: CircularProgressIndicator())
                : Center(child: Text(l10n.purErrSupplierGone)),
      );
    }
    // (Main device: merged into another supplier — nothing new comes here.)
    final mergedAway =
        ref.watch(supplierMergeInfoProvider(_id)).value?.mergedInto != null;
    final balances = mayPay
        ? ref.watch(supplierBalancesProvider(_id)).value
        : const <MoneyOf>[];
    final open = mayPay
        ? ref.watch(toPayProvider(_id)).value ?? const <ToPay>[]
        : const <ToPay>[];
    final entries = mayPay
        ? _shown = ref
                .watch(
                  supplierEntriesProvider((supplierId: _id, limit: _limit)),
                )
                .value ??
            _shown
        : const <SupplierEntry>[];
    final facts = [
      if (supplier.phone case final phone? when phone.isNotEmpty) phone,
      if (supplier.address case final address? when address.isNotEmpty) address,
      if (supplier.deliveryDays case final days?) l10n.purDeliversIn(days),
      if (supplier.notes case final notes? when notes.isNotEmpty) notes,
    ];

    Widget heading(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            text,
            style: theme.textTheme.titleSmall
                ?.copyWith(color: theme.colorScheme.primary),
          ),
        );

    final head = <Widget>[
      SupplierMergeNotice(supplier: supplier),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!supplier.isActive)
              DebtBadge(l10n.purSwitchedOff, alert: false),
            for (final fact in facts) Text(fact),
            if (supplier.isCash) Text(l10n.purCashHint),
            if (mayPay && !supplier.isCash && balances != null) ...[
              const SizedBox(height: 8),
              if (balances.isEmpty)
                Text(
                  l10n.purOweNothing,
                  key: const ValueKey('supplier-balance-none'),
                  style: theme.textTheme.titleLarge,
                ),
              for (final balance in balances)
                Text(
                  owedInWords(l10n, balance, money),
                  key: ValueKey('supplier-balance-${balance.currencyCode}'),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: balance.minor > 0
                        ? theme.colorScheme.error
                        : theme.colorScheme.primary,
                  ),
                ),
            ],
          ],
        ),
      ),
      if (!mergedAway)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!supplier.isCash)
                FilledButton.icon(
                  key: const ValueKey('supplier-pay'),
                  onPressed: _pay,
                  icon: const Icon(Icons.payments_outlined),
                  label: Text(l10n.purPay),
                ),
              OutlinedButton.icon(
                key: const ValueKey('supplier-receive'),
                onPressed: () => openPurchaseForm(context, supplierId: _id),
                icon: const Icon(Icons.add_shopping_cart),
                label: Text(l10n.purReceiveGoods),
              ),
            ],
          ),
        ),
      if (open.isNotEmpty) ...[
        heading(l10n.purToPay),
        for (final line in open)
          ToPayTile(
            line: line,
            withSupplier: false,
            onTap: line.purchaseId == null
                ? null
                : () => _push(
                      (_) => PurchaseDetailScreen(purchaseId: line.purchaseId!),
                    ),
          ),
      ],
      if (mayPay) heading(l10n.purAccount),
      if (entries != null && mayPay && entries.isEmpty)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            l10n.ledgerEmpty,
            key: const ValueKey('supplier-entries-empty'),
            style: TextStyle(color: theme.colorScheme.outline),
          ),
        ),
      if (!mayPay) ...[
        heading(l10n.purTitle),
        _DeliveriesOf(supplierId: _id),
      ],
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(supplierName(l10n, supplier)),
        actions: [
          if (!supplier.isCash)
            PopupMenuButton<_AccountMenu>(
              key: const ValueKey('supplier-menu'),
              onSelected: (choice) async {
                switch (choice) {
                  case _AccountMenu.edit:
                    await openSupplierForm(context, supplier: supplier);
                  case _AccountMenu.statement:
                    if (!await authorize(
                          context,
                          Permission.paySuppliers,
                          opensAScreen: true,
                        ) ||
                        !mounted) {
                      return;
                    }
                    _push((_) => SupplierStatementScreen(supplierId: _id));
                  case _AccountMenu.opening:
                    await _adjust(opening: true);
                  case _AccountMenu.adjust:
                    await _adjust(opening: false);
                  case _AccountMenu.merge:
                    await _merge(supplier);
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  key: const ValueKey('supplier-menu-edit'),
                  value: _AccountMenu.edit,
                  child: Text(l10n.purEditSupplier),
                ),
                PopupMenuItem(
                  key: const ValueKey('supplier-menu-statement'),
                  value: _AccountMenu.statement,
                  child: Text(l10n.accountStatement),
                ),
                PopupMenuItem(
                  key: const ValueKey('supplier-menu-opening'),
                  value: _AccountMenu.opening,
                  child: Text(l10n.openingBalance),
                ),
                PopupMenuItem(
                  key: const ValueKey('supplier-menu-adjust'),
                  value: _AccountMenu.adjust,
                  child: Text(l10n.purCorrectBalance),
                ),
                if (!mergedAway && !DeviceGate.isClient)
                  PopupMenuItem(
                    key: const ValueKey('supplier-menu-merge'),
                    value: _AccountMenu.merge,
                    child: Text(l10n.purMergeMenu),
                  ),
              ],
            ),
        ],
      ),
      body: ListView.builder(
        key: const ValueKey('supplier-account'),
        padding: EdgeInsets.only(
          bottom: 16 + MediaQuery.paddingOf(context).bottom,
        ),
        itemCount: head.length + (entries?.length ?? 0),
        itemBuilder: (context, index) {
          if (index < head.length) return head[index];
          final at = index - head.length;
          if (at == entries!.length - 1 && entries.length >= _limit) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && entries.length >= _limit) {
                setState(() => _limit += _page);
              }
            });
          }
          final entry = entries[at];
          return SupplierEntryTile(
            entry: entry,
            locale: locale,
            onTap: () => _openEntry(entry, supplier),
            onCancel:
                SupplierRepository.canCancel(entry, cashSupplier: supplier.isCash)
                    ? () => _cancel(entry)
                    : null,
          );
        },
      ),
    );
  }
}

/// What came from a supplier, for whoever may not see the money.
class _DeliveriesOf extends ConsumerWidget {
  const _DeliveriesOf({required this.supplierId});

  final int supplierId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final purchases = ref
            .watch(
              purchasesProvider(
                (
                  filter: PurchaseFilter.all,
                  query: '',
                  supplierId: supplierId,
                  limit: 50,
                ),
              ),
            )
            .value ??
        const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final purchase in purchases)
          ListTile(
            key: ValueKey('supplier-purchase-${purchase.id}'),
            title: Text(
              l10n.purNumber(
                paperNo(l10n, purchase.seriesNo, purchase.seriesPrefix),
              ),
            ),
            subtitle: Text(formatDay(purchase.purchasedAt, locale)),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PurchaseDetailScreen(purchaseId: purchase.id),
              ),
            ),
          ),
      ],
    );
  }
}

/// One entry of a supplier's account.
class SupplierEntryTile extends ConsumerWidget {
  const SupplierEntryTile({
    super.key,
    required this.entry,
    required this.locale,
    this.onTap,
    this.onCancel,
  });

  final SupplierEntry entry;
  final String locale;
  final VoidCallback? onTap;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final money = ref.watch(anyMoneyProvider);
    final paid = entry.paidMinor;
    final paidCode = entry.paidCurrencyCode;
    final after = entry.balanceAfterMinor;
    final facts = [
      formatDay(entry.datedAt, locale),
      if (entry.receiptSeriesNo != null &&
          entry.type == SupplierEntryType.payment)
        l10n.receiptNoLabel(
          paperNo(l10n, entry.receiptSeriesNo!, entry.seriesPrefix),
        ),
      if (paid != null && paidCode != null)
        l10n.purPaidAs(money(paid, paidCode)),
      if (entry.fromDrawer) l10n.purFromDrawer,
      ?entry.userName,
      if (entry.note case final note? when note.trim().isNotEmpty) note.trim(),
      if (entry.reversed) l10n.entryReversed,
    ];
    final sign = entry.direction > 0 ? '+' : '−';
    return ListTile(
      key: ValueKey('supplier-entry-${entry.id}'),
      title: Text(
        supplierEntryText(l10n, entry, locale: locale),
        style: entry.reversed
            ? const TextStyle(decoration: TextDecoration.lineThrough)
            : null,
      ),
      subtitle: Text(facts.join(' · ')),
      onTap: onTap,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.36,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '$sign ${money(entry.amountMinor, entry.currencyCode)}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: entry.reversed
                            ? theme.colorScheme.outline
                            : entry.direction > 0
                                ? theme.colorScheme.error
                                : theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ),
                if (after != null)
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '= ${money(after, entry.currencyCode)}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (onCancel != null)
            PopupMenuButton<void>(
              key: ValueKey('supplier-entry-menu-${entry.id}'),
              itemBuilder: (_) => [
                PopupMenuItem<void>(
                  key: ValueKey('supplier-entry-cancel-${entry.id}'),
                  onTap: onCancel,
                  child: Text(l10n.reverseEntry),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
