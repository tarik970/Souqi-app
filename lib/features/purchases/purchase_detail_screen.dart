import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/providers.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/repositories/purchase_repository.dart' show SavedDraft;
import '../../data/sync/correction_claims.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/purchase.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_text.dart' show paymentMethodLabel;
import '../debts/debt_widgets.dart' show DebtBadge, formatDay;
import '../returns/correction_claim.dart';
import '../security/pin_dialogs.dart' show requireOwnerPin;
import '../stock/stock_text.dart' show stockQty;
import '../sync/sync_providers.dart' show clientRuntimeProvider;
import '../users/authorize.dart';
import '../users/user_session.dart';
import '../vouchers/add_batch_screen.dart';
import 'changed_costs_screen.dart';
import 'purchase_dialogs.dart';
import 'purchase_form_screen.dart';
import 'purchase_paper_screens.dart';
import 'purchase_providers.dart';
import 'purchase_return_screen.dart';
import 'purchase_text.dart';
import 'supplier_account_screen.dart';

/// Asks the main device for the purchase before it is corrected, where it
/// has it (`CorrectionClaims`); null = not now, and it was said why.
///
/// [whole]: it is to be voided or corrected, which waits until everything of
/// it has arrived (app 2.0.3, `PurchaseRest`) — said before anything is
/// typed. Goods can be sent back all the same.
Future<InvoiceClaim?> claimPurchase({
  required ProviderContainer container,
  required ScaffoldMessengerState messenger,
  required AppLocalizations l10n,
  required int purchaseId,
  required bool whole,
}) async {
  final repository = container.read(purchaseRepositoryProvider);
  void waits(String device) {
    if (!messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${l10n.purErrWaiting(device)}\n${l10n.purWaitHint}'),
        ),
      );
  }

  // (A counter that has to ask gets what is missing with the answer.)
  if (whole && await repository.needsClaim(purchaseId) == null) {
    if (await repository.waitingFor(purchaseId) case final device?) {
      waits(device);
      return null;
    }
  }
  final claim = await claimCorrection(
    container: container,
    messenger: messenger,
    l10n: l10n,
    kind: CorrectionClaims.purchase,
    refusal: () => repository.clientRefusal(purchaseId),
    correctingDevice: () => repository.correctingDevice(purchaseId),
    needsClaim: () => repository.needsClaim(purchaseId),
    onDone: () => refreshAfterPurchase(container),
    doneText: l10n.purErrVoided,
  );
  if (claim == null || !whole) return claim;
  final device = claim.waitingFor ?? await repository.waitingFor(purchaseId);
  if (device == null) return claim;
  await claim.letGo();
  waits(device);
  return null;
}

/// A KEPT CORRECTION OPENED FROM THE LIST (app 2.0.2): the purchase is
/// claimed again — the main device's yes, as when the correction began —
/// and the page opens where it was left. A purchase that was voided or is
/// gone meanwhile takes its draft along.
Future<void> openCorrectionDraft(BuildContext context, SavedDraft kept) async {
  final purchaseId = kept.draft.correctsId;
  if (purchaseId == null) return;
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  if (!await authorize(context, Permission.receivePurchases)) return;
  final repository = container.read(purchaseRepositoryProvider);
  final why = await repository.blockerOf(purchaseId);
  if (why == PurchaseBlocker.alreadyVoided || why == PurchaseBlocker.gone) {
    await repository.deleteDraft(kept.id);
    container.invalidate(purchaseDraftsProvider);
    messenger.showSnackBar(
      SnackBar(content: Text(purchaseProblemText(l10n, PurchaseException(why!)))),
    );
    return;
  }
  final claim = await claimPurchase(
    container: container,
    messenger: messenger,
    l10n: l10n,
    purchaseId: purchaseId,
    whole: true,
  );
  if (claim == null) return;
  if (!navigator.mounted) return claim.letGo();
  await navigator.push(
    MaterialPageRoute<void>(
      builder: (_) => PurchaseFormScreen(
        draftId: kept.id,
        claim: claim,
        reason: kept.draft.correctionReason ?? '',
      ),
    ),
  );
}

/// ONE PURCHASE (app 2.0.1, docs/inventory-design.md §8.2–§8.3): what came,
/// from whom, what it cost and what of it is still unpaid — and what can be
/// done with it: void, correct, send goods back, fill in the prices.
///
/// What things cost is shown to whoever may see it; everybody else sees
/// what came.
class PurchaseDetailScreen extends ConsumerStatefulWidget {
  const PurchaseDetailScreen({
    super.key,
    required this.purchaseId,
    this.justReceived = false,
  });

  final int purchaseId;

  /// Opened by "Receive": its paper is the original, not a copy.
  final bool justReceived;

  @override
  ConsumerState<PurchaseDetailScreen> createState() =>
      _PurchaseDetailScreenState();
}

class _PurchaseDetailScreenState extends ConsumerState<PurchaseDetailScreen> {
  bool _busy = false;

  int get _id => widget.purchaseId;

  void _push(WidgetBuilder builder) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: builder));

  static void _say(ScaffoldMessengerState messenger, String text) {
    if (!messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// What every correction begins with: the permission, then nothing that
  /// blocks it, then the main device's yes. Null = not now. [whole]: see
  /// [claimPurchase].
  Future<({Approval approval, InvoiceClaim claim})?> _begin({
    bool whole = true,
  }) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final approval = await authorizeBy(context, Permission.receivePurchases);
    if (approval == null) return null;
    final why = await container.read(purchaseRepositoryProvider).blockerOf(_id);
    if (why == PurchaseBlocker.alreadyVoided || why == PurchaseBlocker.gone) {
      _say(messenger, purchaseProblemText(l10n, PurchaseException(why!)));
      return null;
    }
    final claim = await claimPurchase(
      container: container,
      messenger: messenger,
      l10n: l10n,
      purchaseId: _id,
      whole: whole,
    );
    return claim == null ? null : (approval: approval, claim: claim);
  }

  /// Void and "correct" are refused once something went back.
  bool _refusedByReturns(Purchase purchase) {
    if (!purchase.hasReturns) return false;
    _say(
      ScaffoldMessenger.of(context),
      AppLocalizations.of(context).purErrReturned,
    );
    return true;
  }

  Future<void> _guarded(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _void(Purchase purchase) => _guarded(() async {
        if (_refusedByReturns(purchase)) return;
        final l10n = AppLocalizations.of(context);
        final messenger = ScaffoldMessenger.of(context);
        final container = ProviderScope.containerOf(context, listen: false);
        final missing =
            await container.read(purchaseRepositoryProvider).voidableAnyway(_id);
        if (missing != null) return _voidAnyway(purchase, missing);
        if (!mounted) return;
        final start = await _begin();
        if (start == null) return;
        if (!mounted) return start.claim.letGo();
        final reason = await showDialog<String>(
          context: context,
          builder: (_) => PurchaseReasonDialog(
            title: l10n.purVoidTitle(
              paperNo(l10n, purchase.seriesNo, purchase.seriesPrefix),
            ),
            message:
                purchase.paidMinor > 0 ? l10n.purVoidTextPaid : l10n.purVoidText,
            action: l10n.purVoid,
          ),
        );
        if (reason == null || !mounted) return start.claim.letGo();
        final done = await runSave<bool>(
          context,
          what: 'purchase void',
          () async {
            try {
              await container.read(purchaseRepositoryProvider).voidPurchase(
                    _id,
                    reason: reason,
                    approvedBy: start.approval.approvedByName,
                  );
              return true;
            } on PurchaseException catch (problem) {
              _say(messenger, purchaseProblemText(l10n, problem));
              return false;
            }
          },
        );
        if (done != true) return start.claim.letGo();
        container.read(clientRuntimeProvider)?.pushNow();
        refreshAfterPurchase(container);
      });

  /// "VOID ANYWAY" (app 2.0.4): [device] has the rest of the purchase and may
  /// never come back. The choice, the owner's PIN — asked however long ago
  /// it was entered —, the warning, the reason.
  Future<void> _voidAnyway(Purchase purchase, String device) async {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final go = await showDialog<bool>(
      context: context,
      builder: (_) => PurchaseWaitingDialog(device: device),
    );
    if (go != true || !mounted) return;
    final approval = await requireOwnerPin(context, reason: l10n.ownerPinReason);
    if (approval == null || !mounted) return;
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => PurchaseReasonDialog(
        title: l10n.purVoidTitle(
          paperNo(l10n, purchase.seriesNo, purchase.seriesPrefix),
        ),
        message: l10n.purAnywayWarning(device),
        action: l10n.purAnywayDo,
      ),
    );
    if (reason == null || !mounted) return;
    await runSave<bool>(context, what: 'purchase void anyway', () async {
      try {
        await container.read(purchaseRepositoryProvider).voidPurchaseAnyway(
              _id,
              reason: reason,
              approvedBy: approval.approvedByName,
            );
        return true;
      } on PurchaseException catch (problem) {
        _say(messenger, purchaseProblemText(l10n, problem));
        return false;
      }
    });
    refreshAfterPurchase(container);
  }

  /// "Correct", or "Fill in the prices" ([prices]): the same page with the
  /// same lines; receiving it voids this one in the same step.
  Future<void> _correct(Purchase purchase, {bool prices = false}) =>
      _guarded(() async {
        if (_refusedByReturns(purchase)) return;
        final l10n = AppLocalizations.of(context);
        final navigator = Navigator.of(context);
        final container = ProviderScope.containerOf(context, listen: false);
        final repository = container.read(purchaseRepositoryProvider);
        final missing = await repository.voidableAnyway(_id);
        if (missing != null) return _correctAnyway(purchase, missing);
        if (!mounted) return;
        final start = await _begin();
        if (start == null) return;
        if (!mounted) return start.claim.letGo();
        // A correction begun before and kept (app 2.0.2) goes on where it
        // was left.
        final kept = await repository.correctionDraftOf(_id);
        if (kept != null) {
          if (!navigator.mounted) return start.claim.letGo();
          unawaited(
            navigator.push(
              MaterialPageRoute<void>(
                builder: (_) => PurchaseFormScreen(
                  draftId: kept.id,
                  claim: start.claim,
                  reason: kept.draft.correctionReason ?? '',
                ),
              ),
            ),
          );
          return;
        }
        if (!mounted) return start.claim.letGo();
        final reason = prices
            ? l10n.purReasonPrices
            : await showDialog<String>(
                context: context,
                builder: (_) => PurchaseReasonDialog(
                  title: l10n.purCorrectTitle,
                  message: l10n.purCorrectText,
                  action: l10n.purCorrect,
                ),
              );
        if (reason == null) return start.claim.letGo();
        // (The purchase as it is NOW: the claim brought its newest state.)
        final newest = await repository.byId(_id);
        if (newest == null || newest.isVoided || !navigator.mounted) {
          return start.claim.letGo();
        }
        final draft = await repository.draftToCorrect(newest);
        if (!navigator.mounted) return start.claim.letGo();
        unawaited(
          navigator.push(
            MaterialPageRoute<void>(
              builder: (_) => PurchaseFormScreen(
                draft: draft,
                claim: start.claim,
                reason: reason,
              ),
            ),
          ),
        );
      });

  /// "CORRECT ANYWAY" (app 2.0.5): like [_voidAnyway], and then the page of a
  /// correction with what did arrive. One that was begun and kept goes on
  /// where it was left — with the PIN again.
  Future<void> _correctAnyway(Purchase purchase, String device) async {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final repository = container.read(purchaseRepositoryProvider);
    final go = await showDialog<bool>(
      context: context,
      builder: (_) => PurchaseWaitingDialog(device: device, correct: true),
    );
    if (go != true || !mounted) return;
    final approval = await requireOwnerPin(context, reason: l10n.ownerPinReason);
    if (approval == null) return;
    final kept = await repository.correctionDraftOf(_id);
    if (!mounted) return;
    final reason = kept != null
        ? kept.draft.correctionReason ?? ''
        : await showDialog<String>(
            context: context,
            builder: (_) => PurchaseReasonDialog(
              title: l10n.purCorrectTitle,
              message: l10n.purAnywayCorrectWarning(device),
              action: l10n.purAnywayCorrect,
            ),
          );
    if (reason == null) return;
    final newest = await repository.byId(_id);
    if (newest == null || newest.isVoided) return;
    final draft = kept == null
        ? await repository.draftToCorrect(newest, incomplete: true)
        : null;
    if (!navigator.mounted) return;
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => PurchaseFormScreen(
            draftId: kept?.id,
            draft: draft,
            reason: reason,
            anyway: (
              approvedBy: approval.approvedByName,
              oldTotalMinor: newest.totalMinor,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _return(Purchase purchase) => _guarded(() async {
        final navigator = Navigator.of(context);
        final start = await _begin(whole: false);
        if (start == null) return;
        if (!navigator.mounted) return start.claim.letGo();
        unawaited(
          navigator.push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  PurchaseReturnScreen(purchaseId: _id, claim: start.claim),
            ),
          ),
        );
      });

  /// Card codes that came with a line and are not loaded yet.
  Future<void> _loadCodes(PurchaseItem item) async {
    final navigator = Navigator.of(context);
    final products = ref.read(productRepositoryProvider);
    if (!await authorize(context, Permission.cardCodes)) return;
    final product = await products.getById(item.productId!);
    if (product == null || !navigator.mounted) return;
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) =>
            AddBatchScreen(product: product, purchaseItemId: item.id),
      ),
    );
    if (mounted) ref.invalidate(purchaseProvider(_id));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final found = ref.watch(purchaseProvider(_id));
    final purchase = found.value;
    if (purchase == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.purTitle)),
        body: found.hasError
            ? LoadErrorView(found.error!, found.stackTrace)
            : found.isLoading
                ? const Center(child: CircularProgressIndicator())
                : Center(child: Text(l10n.purErrNotFound)),
      );
    }
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final money = ref.watch(anyMoneyProvider);
    final costs = ref.watch(seesCostsProvider);
    final mayPay = ref.watch(
      userSessionProvider
          .select((session) => session.allows(Permission.paySuppliers)),
    );
    final code = purchase.currencyCode;
    final returns = ref.watch(purchaseReturnsProvider(_id)).value ??
        const <PurchaseReturn>[];
    final correctedBy =
        purchase.isVoided ? ref.watch(correctedByProvider(_id)).value : null;
    final unpaid = mayPay && !purchase.isVoided && !purchase.supplierIsCash
        ? ref.watch(unpaidOfPurchaseProvider(_id)).value ?? 0
        : 0;
    final changed =
        costs && featureOn(Feature.profit) && !purchase.isVoided
            ? ref.watch(changedCostsProvider(_id)).value ?? const []
            : const <ChangedCost>[];
    final mayReturn = !purchase.isVoided &&
        purchase.items.any((item) => item.returnableThousandths > 0);

    Widget fact(String text, {Key? key, TextStyle? style}) => Padding(
          key: key,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
          child: Text(text, style: style),
        );
    Widget amount(String label, int minor, {bool bold = false, Key? key}) {
      final style = bold
          ? theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)
          : null;
      return Padding(
        key: key,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          children: [
            Text(label, style: style),
            Text(money(minor, code), style: style),
          ],
        ),
      );
    }

    final badges = [
      if (purchase.isVoided) DebtBadge(l10n.purVoidedBadge),
      if (purchase.pricesMissing && !purchase.isVoided)
        DebtBadge(l10n.purPricesMissingBadge),
      if (purchase.hasReturns) DebtBadge(l10n.purReturnedBadge, alert: false),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.purNumber(
            paperNo(l10n, purchase.seriesNo, purchase.seriesPrefix),
          ),
        ),
        actions: [
          IconButton(
            key: const ValueKey('purchase-paper-open'),
            tooltip: l10n.purPaperPurchase,
            icon: const Icon(Icons.receipt_long_outlined),
            onPressed: () => _push(
              (_) => PurchasePaperScreen(
                purchaseId: _id,
                copy: !widget.justReceived,
              ),
            ),
          ),
          if (!purchase.isVoided)
            PopupMenuButton<void Function()>(
              key: const ValueKey('purchase-menu'),
              enabled: !_busy,
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  key: const ValueKey('purchase-correct'),
                  value: () => _correct(purchase),
                  child: Text(l10n.purCorrect),
                ),
                if (mayReturn)
                  PopupMenuItem(
                    key: const ValueKey('purchase-return'),
                    value: () => _return(purchase),
                    child: Text(l10n.purReturnGoods),
                  ),
                PopupMenuItem(
                  key: const ValueKey('purchase-void'),
                  value: () => _void(purchase),
                  child: Text(l10n.purVoid),
                ),
              ],
            ),
        ],
      ),
      body: ListView(
        key: const ValueKey('purchase-detail'),
        padding: EdgeInsets.only(
          top: 8,
          bottom: 16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          ListTile(
            key: const ValueKey('purchase-supplier-open'),
            leading: Icon(
              purchase.supplierIsCash
                  ? Icons.storefront_outlined
                  : Icons.local_shipping_outlined,
            ),
            title: Text(purchaseSupplierName(l10n, purchase)),
            subtitle: Text(
              [
                formatDay(purchase.purchasedAt, locale),
                ?purchase.userName,
              ].join(' · '),
            ),
            trailing: purchase.supplierIsCash
                ? null
                : const Icon(Icons.chevron_right),
            onTap: purchase.supplierIsCash
                ? null
                : () => _push(
                      (_) => SupplierAccountScreen(
                        supplierId: purchase.supplierId,
                      ),
                    ),
          ),
          if (badges.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Wrap(spacing: 8, runSpacing: 4, children: badges),
            ),
          if (purchase.isVoided && (purchase.voidReason ?? '').isNotEmpty)
            fact('${l10n.reasonLabel}: ${purchase.voidReason}'),
          if (correctedBy != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const ValueKey('purchase-corrected-by'),
                onPressed: () => _push(
                  (_) => PurchaseDetailScreen(purchaseId: correctedBy),
                ),
                child: Text(l10n.purCorrectedBy),
              ),
            ),
          if (purchase.correctsId case final old?)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const ValueKey('purchase-corrects'),
                onPressed: () =>
                    _push((_) => PurchaseDetailScreen(purchaseId: old)),
                child: Text(l10n.purCorrects),
              ),
            ),
          if ((purchase.supplierDocNo ?? '').isNotEmpty)
            fact('${l10n.purDocNo}: ${purchase.supplierDocNo}'),
          if (purchase.supplierDocAt case final day?)
            fact('${l10n.purDocDay}: ${formatDay(day, locale)}'),
          if (purchase.dueAt case final day?)
            fact('${l10n.dueDateLabel}: ${formatDay(day, locale)}'),
          if ((purchase.note ?? '').isNotEmpty) fact(purchase.note!),
          if (unpaid > 0)
            fact(
              l10n.purUnpaid(money(unpaid, code)),
              key: const ValueKey('purchase-unpaid'),
              style: TextStyle(
                color: theme.colorScheme.error,
                fontWeight: FontWeight.bold,
              ),
            ),
          if (costs && purchase.pricesMissing && !purchase.isVoided)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: FilledButton.icon(
                key: const ValueKey('purchase-fill-prices'),
                onPressed:
                    _busy ? null : () => _correct(purchase, prices: true),
                icon: const Icon(Icons.edit_outlined),
                label: Text(l10n.purFillPrices),
              ),
            ),
          if (changed.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: OutlinedButton.icon(
                key: const ValueKey('purchase-changed-costs'),
                onPressed: () =>
                    _push((_) => ChangedCostsScreen(purchaseId: _id)),
                icon: const Icon(Icons.trending_up),
                label: Text(l10n.purChangedCosts(changed.length)),
              ),
            ),
          const Divider(),
          for (final item in purchase.items) ...[
            _ItemTile(item: item, currencyCode: code, costs: costs),
            if (!purchase.isVoided &&
                item.codesMissing > 0 &&
                item.productId != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: TextButton.icon(
                    key: ValueKey('purchase-codes-${item.id}'),
                    onPressed: () => _loadCodes(item),
                    icon: const Icon(Icons.qr_code_2, size: 18),
                    label: Text(
                      l10n.purCodesMissing(item.codesMissing),
                      textAlign: TextAlign.start,
                    ),
                  ),
                ),
              ),
          ],
          const Divider(),
          if (costs) ...[
            if (purchase.discountMinor > 0 ||
                purchase.transportMinor > 0 ||
                purchase.taxMinor > 0)
              amount(l10n.subtotalLabel, purchase.subtotalMinor),
            if (purchase.discountMinor > 0)
              amount(l10n.purDiscount, -purchase.discountMinor),
            if (purchase.transportMinor > 0)
              amount(
                purchase.transportElsewhere
                    ? l10n.purTransportApart
                    : l10n.purTransport,
                purchase.transportMinor,
              ),
            if (purchase.taxMinor > 0)
              amount(
                purchase.taxInCost
                    ? l10n.purTax
                    : '${l10n.purTax} (${l10n.purTaxNotInCost})',
                purchase.taxMinor,
              ),
            amount(
              l10n.totalLabel,
              purchase.totalMinor,
              bold: true,
              key: const ValueKey('purchase-detail-total'),
            ),
            if (purchase.paidMinor > 0)
              amount(l10n.purPaidNow, purchase.paidMinor),
          ],
          if (returns.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(
                l10n.purSentBack,
                style: theme.textTheme.titleSmall
                    ?.copyWith(color: theme.colorScheme.primary),
              ),
            ),
            for (final document in returns)
              ListTile(
                key: ValueKey('purchase-return-${document.id}'),
                title: Text(
                  l10n.purPaperReturnNo(
                    paperNo(l10n, document.seriesNo, document.seriesPrefix),
                  ),
                ),
                subtitle: Text(
                  [
                    formatDay(document.returnedAt, locale),
                    if (costs) money(document.totalMinor, code),
                    if (costs && document.cashMinor > 0)
                      l10n.purCameBack(money(document.cashMinor, code)),
                    if (document.refundMethod case final method?)
                      paymentMethodLabel(l10n, method),
                  ].join(' · '),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _push(
                  (_) => PurchaseReturnPaperScreen(
                    returnId: document.id,
                    copy: true,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _ItemTile extends ConsumerWidget {
  const _ItemTile({
    required this.item,
    required this.currencyCode,
    required this.costs,
  });

  final PurchaseItem item;
  final String currencyCode;
  final bool costs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final money = ref.watch(anyMoneyProvider);
    final price = item.unitPriceMinor;
    final total = item.totalMinor;
    final cost = item.costTotalMinor;
    final base = item.baseThousandths;
    final facts = [
      [
        stockQty(item.qtyThousandths, item.unitName, locale: locale),
        if (costs && price != null) '× ${money.plain(price, currencyCode)}',
      ].join(' '),
      if (item.freeThousandths > 0)
        l10n.purFreeCount(
          stockQty(item.freeThousandths, item.unitName, locale: locale),
        ),
      if (item.packageFactorThousandths != null)
        l10n.stkIsInAll(stockQty(base, item.baseUnitName, locale: locale)),
      if (item.expiresAt case final day?)
        l10n.purExpiresOn(formatDay(day, locale)),
      if (item.returnedThousandths > 0)
        l10n.purReturnedCount(
          stockQty(
            item.returnedThousandths,
            item.baseUnitName,
            locale: locale,
          ),
        ),
      // What ONE piece really cost, with its share of discount, transport
      // and tax: what the stock is worth now.
      if (costs && cost != null && base > 0)
        l10n.purCostsEach(
          money((cost * 1000 / base).round(), currencyCode),
        ),
    ];
    return ListTile(
      key: ValueKey('purchase-item-${item.id}'),
      title: Text(item.name),
      subtitle: Text(facts.join(' · ')),
      trailing: !costs
          ? null
          : ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.36,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  total == null
                      ? l10n.purPriceMissing
                      : money(total, currencyCode),
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: total == null ? theme.colorScheme.error : null,
                  ),
                ),
              ),
            ),
    );
  }
}
