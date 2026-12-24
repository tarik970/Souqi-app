import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/sideways.dart';
import '../../data/repositories/purchase_repository.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/purchase.dart';
import '../../domain/models/supplier.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_widgets.dart' show DebtBadge, formatDay;
import '../users/authorize.dart';
import '../users/user_session.dart';
import 'order_providers.dart';
import 'order_screens.dart';
import 'purchase_detail_screen.dart';
import 'purchase_form_screen.dart';
import 'purchase_providers.dart';
import 'purchase_text.dart';
import 'suppliers_screen.dart';
import 'to_pay_screen.dart';

/// Opens the purchases: whoever receives goods, or pays for them. Everybody
/// else needs somebody's PIN.
Future<void> openPurchases(BuildContext context) async {
  final navigator = Navigator.of(context);
  if (!userMay(context, Permission.paySuppliers) &&
      !await authorize(
        context,
        Permission.receivePurchases,
        opensAScreen: true,
      )) {
    return;
  }
  if (!navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => const PurchasesScreen()),
  );
}

/// PURCHASES (app 2.0.1, docs/inventory-design.md §8): what came, newest
/// first — with the deliveries somebody began to type in on this phone on
/// top —, and the ways to the suppliers and to what is still to pay.
class PurchasesScreen extends ConsumerStatefulWidget {
  const PurchasesScreen({super.key});

  @override
  ConsumerState<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends ConsumerState<PurchasesScreen> {
  // Owned by this page for its whole life.
  final _search = TextEditingController();

  static const int _page = PurchaseRepository.pageSize;

  PurchaseFilter _filter = PurchaseFilter.all;
  String _query = '';
  int _limit = _page;
  List<Purchase>? _shown;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _push(WidgetBuilder builder) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: builder));

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final money = ref.watch(anyMoneyProvider);
    final costs = ref.watch(seesCostsProvider);
    final mayPay = ref.watch(
      userSessionProvider
          .select((session) => session.allows(Permission.paySuppliers)),
    );
    final missing = ref.watch(pricesMissingCountProvider).value ?? 0;
    final openOrders = ref.watch(openOrdersCountProvider).value ?? 0;
    final drafts =
        ref.watch(purchaseDraftsProvider).value ?? const <SavedDraft>[];
    final owed = mayPay
        ? ref.watch(owedToSuppliersProvider).value ?? const <MoneyOf>[]
        : const <MoneyOf>[];
    final list = ref.watch(
      purchasesProvider(
        (filter: _filter, query: _query, supplierId: null, limit: _limit),
      ),
    );
    final purchases = _shown = list.value ?? _shown;
    final showDrafts =
        drafts.isNotEmpty && _query.isEmpty && _filter == PurchaseFilter.all;

    final head = <Widget>[
      if (showDrafts)
        for (final draft in drafts)
          _DraftTile(
            draft: draft,
            locale: locale,
            onTap: () => draft.draft.correctsId == null
                ? openPurchaseForm(context, draftId: draft.id)
                : openCorrectionDraft(context, draft),
          ),
      if (showDrafts) const Divider(),
      if (purchases != null && purchases.isEmpty)
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _query.isEmpty && _filter == PurchaseFilter.all
                ? l10n.purNoPurchases
                : l10n.purNothingFound,
            key: const ValueKey('purchases-empty'),
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.colorScheme.outline),
          ),
        ),
    ];

    final Widget body;
    if (purchases == null && list.hasError) {
      body = LoadErrorView(list.error!, list.stackTrace);
    } else if (purchases == null) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = ListView.builder(
        key: const ValueKey('purchases-list'),
        padding: EdgeInsets.only(
          bottom: 88 + MediaQuery.paddingOf(context).bottom,
        ),
        itemCount: head.length + purchases.length,
        itemBuilder: (context, index) {
          if (index < head.length) return head[index];
          final at = index - head.length;
          if (at == purchases.length - 1 && purchases.length >= _limit) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && purchases.length >= _limit) {
                setState(() => _limit += _page);
              }
            });
          }
          final purchase = purchases[at];
          return PurchaseTile(
            purchase: purchase,
            locale: locale,
            amount: costs && !purchase.pricesMissing
                ? money(purchase.totalMinor, purchase.currencyCode)
                : null,
            onTap: () =>
                _push((_) => PurchaseDetailScreen(purchaseId: purchase.id)),
          );
        },
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(l10n.purTitle)),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('purchase-new'),
        heroTag: null,
        onPressed: () => openPurchaseForm(context),
        icon: const Icon(Icons.add),
        label: Text(l10n.purReceiveGoods),
      ),
      body: FoldingColumn(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('purchases-suppliers'),
                    onPressed: () => _push((_) => const SuppliersScreen()),
                    icon: const Icon(Icons.local_shipping_outlined, size: 18),
                    label: Text(l10n.purSuppliers),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('purchases-to-pay'),
                    onPressed: () => openToPay(context),
                    icon: const Icon(Icons.payments_outlined, size: 18),
                    label: Text(l10n.purToPay),
                  ),
                  // (Without stock there is nothing to work out.)
                  if (featureOn(Feature.inventory))
                    OutlinedButton.icon(
                      key: const ValueKey('purchases-what-to-order'),
                      onPressed: () => openWhatToOrder(context),
                      icon: const Icon(Icons.playlist_add_check, size: 18),
                      label: Text(l10n.ordWhatTitle),
                    ),
                  OutlinedButton.icon(
                    key: const ValueKey('purchases-orders'),
                    onPressed: () => _push((_) => const OrdersScreen()),
                    icon: const Icon(Icons.outbox_outlined, size: 18),
                    label: Text(
                      openOrders > 0
                          ? l10n.ordOrdersOpen(
                              formatMinor(
                                openOrders,
                                decimals: 0,
                                locale: locale,
                              ),
                            )
                          : l10n.ordOrders,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (owed.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(
                width: double.infinity,
                child: Text(
                  l10n.purWeOwe(owed.map(money.of).join(' + ')),
                  key: const ValueKey('purchases-owed'),
                  style: theme.textTheme.titleSmall,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: TextField(
              key: const ValueKey('purchases-search'),
              controller: _search,
              textInputAction: TextInputAction.search,
              onChanged: (text) => setState(() {
                _query = text;
                _limit = _page;
              }),
              decoration: InputDecoration(
                hintText: l10n.purSearchHint,
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                isDense: true,
              ),
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  for (final (filter, label) in [
                    (PurchaseFilter.all, l10n.filterAll),
                    (
                      PurchaseFilter.pricesMissing,
                      l10n.purFilterMissing(
                        formatMinor(missing, decimals: 0, locale: locale),
                      ),
                    ),
                    (PurchaseFilter.voided, l10n.purVoidedBadge),
                  ])
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        key: ValueKey('purchases-filter-${filter.name}'),
                        label: Text(
                          label,
                          style: filter == PurchaseFilter.pricesMissing &&
                                  missing > 0 &&
                                  _filter != filter
                              ? TextStyle(color: theme.colorScheme.error)
                              : null,
                        ),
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
          const SizedBox(height: 4),
          Expanded(child: body),
        ],
      ),
    );
  }
}

/// One purchase in a list.
class PurchaseTile extends StatelessWidget {
  const PurchaseTile({
    super.key,
    required this.purchase,
    required this.locale,
    required this.onTap,
    this.amount,
  });

  final Purchase purchase;
  final String locale;

  /// What it cost; null = not for this user, or not known yet.
  final String? amount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final facts = [
      l10n.purNumber(paperNo(l10n, purchase.seriesNo, purchase.seriesPrefix)),
      formatDay(purchase.purchasedAt, locale),
      if ((purchase.supplierDocNo ?? '').isNotEmpty)
        '${l10n.purDocNo} ${purchase.supplierDocNo}',
    ];
    final badges = [
      if (purchase.isVoided) DebtBadge(l10n.purVoidedBadge),
      if (purchase.pricesMissing && !purchase.isVoided)
        DebtBadge(l10n.purPricesMissingBadge),
      if (purchase.hasReturns) DebtBadge(l10n.purReturnedBadge, alert: false),
    ];
    return ListTile(
      key: ValueKey('purchase-row-${purchase.id}'),
      title: Text(
        purchaseSupplierName(l10n, purchase),
        style: purchase.isVoided
            ? const TextStyle(decoration: TextDecoration.lineThrough)
            : null,
      ),
      subtitle: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(facts.join(' · ')),
          if (badges.isNotEmpty) Wrap(spacing: 6, children: badges),
        ],
      ),
      trailing: amount == null
          ? null
          : ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.36,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(amount!, style: theme.textTheme.titleSmall),
              ),
            ),
      onTap: onTap,
    );
  }
}

/// A delivery that was begun on this phone and not received yet.
class _DraftTile extends ConsumerWidget {
  const _DraftTile({
    required this.draft,
    required this.locale,
    required this.onTap,
  });

  final SavedDraft draft;
  final String locale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final id = draft.draft.supplierId;
    final supplier = id == null ? null : ref.watch(supplierProvider(id)).value;
    // A correction kept as a draft (app 2.0.2) says so.
    final what = draft.draft.correctsId == null
        ? l10n.purDraft
        : l10n.purCorrectTitle;
    return ListTile(
      key: ValueKey('purchase-draft-${draft.id}'),
      leading: Icon(
        draft.draft.correctsId == null ? Icons.edit_note : Icons.edit_document,
      ),
      title: Text(
        supplier == null ? what : '$what: ${supplierName(l10n, supplier)}',
      ),
      subtitle: Text(
        [
          l10n.purLineCount(draft.draft.lines.length),
          formatDay(draft.updatedAt, locale),
        ].join(' · '),
      ),
      trailing: IconButton(
        key: ValueKey('purchase-draft-delete-${draft.id}'),
        tooltip: l10n.purDraftDelete,
        icon: const Icon(Icons.delete_outline),
        onPressed: () => _delete(context),
      ),
      onTap: onTap,
    );
  }

  Future<void> _delete(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('purchase-draft-dialog'),
        scrollable: true,
        title: Text(l10n.purDraftDelete),
        content: Text(l10n.purDraftDeleteText),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey('purchase-draft-delete'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await container.read(purchaseRepositoryProvider).deleteDraft(draft.id);
    container.invalidate(purchaseDraftsProvider);
  }
}
