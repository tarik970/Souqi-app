import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/document_number.dart';
import '../../core/format/region_format.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/utils/bidi.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/sync/code_leases.dart';
import '../../data/sync/review_list.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customer_merge_actions.dart';
import '../customers/customer_merge_text.dart';
import '../purchases/supplier_merge_actions.dart' show supplierMergeNotesOf;
import '../security/pin_dialogs.dart';
import '../purchases/purchase_text.dart';
import '../stock/stock_text.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';
import '../vouchers/voucher_providers.dart';
import '../year_archive/archive_sync_widgets.dart' show lateSaleText;
import 'sync_dialogs.dart';
import '../../data/sync/hand_in.dart';
import 'hand_in_review.dart';
import 'sync_providers.dart';
import 'sync_refresh.dart';

/// THE OWNER'S REVIEW LIST (app 1.4.2; `ReviewList`): what the merge of the
/// devices' work decided on its own. One card per decision — what
/// happened, which device, when — and one tap to leave it as it is or to
/// put back what lost. On the main device only.
///
/// - [HomeReviewCard]: the line on the home screen with the count; no
///   height at all while nothing waits and on every other device.
/// - [ReviewListScreen]: the list.
/// - [decideFrozenCodes]: the one decision that needs the owner's PIN — the
///   card codes frozen with a removed device — shared with the card stock
///   screen.

/// What a card of the list says.
class ReviewText {
  const ReviewText({
    required this.title,
    required this.body,
    this.restore,
    this.keep,
  });

  final String title;
  final String body;

  /// The label of "put back"; null = there is nothing to put back.
  final String? restore;

  /// The label of "leave it"; null = the ordinary one.
  final String? keep;
}

String _money(
  Object? minor,
  Object? currencyCode,
  List<Currency> currencies,
  String locale,
) {
  if (minor is! int) return '';
  Currency? currency;
  for (final known in currencies) {
    if (known.code == currencyCode) currency = known;
  }
  return formatMinor(
    minor,
    decimals: currency?.decimalPlaces ?? 0,
    locale: locale,
    symbol: currency == null
        ? ''
        : (currency.symbol.isEmpty ? currency.code : currency.symbol),
  );
}

String _quoted(Object? value) {
  final text = '$value'.trim();
  return '«${text.length > 40 ? '${text.substring(0, 40)}…' : text}»';
}

/// The values that lost, as a person reads them: "Price 1,500, Name «X»".
/// Columns nobody knows by name are one "other details" at the end.
String reviewLostText(
  AppLocalizations l10n,
  AuditEntry line, {
  required String locale,
  required List<Currency> currencies,
  required String baseCode,
}) {
  final lost = line.details['lost'];
  if (lost is! Map) return '';
  final parts = <String>[];
  var other = false;
  for (final MapEntry(:key, :value) in lost.entries) {
    switch ('$key') {
      case 'name':
        parts.add('${l10n.reviewFieldName} ${_quoted(value)}');
      case 'price_minor':
        parts.add(
          '${l10n.reviewFieldPrice} '
          '${_money(value, line.details['price_currency'], currencies, locale)}'
              .trim(),
        );
      case 'cost_minor':
        parts.add(
          '${l10n.reviewFieldCost} '
          '${_money(value, line.details['cost_currency'], currencies, locale)}'
              .trim(),
        );
      case 'credit_limit_base_minor':
        parts.add(
          '${l10n.reviewFieldLimit} '
          '${_money(value, baseCode, currencies, locale)}'
              .trim(),
        );
      case 'barcode':
        parts.add('${l10n.reviewFieldBarcode} ${ltrIsolate('$value')}');
      case 'code':
        parts.add('${l10n.reviewFieldCode} ${ltrIsolate('$value')}');
      case 'phone':
        parts.add('${l10n.reviewFieldPhone} ${ltrIsolate('$value')}');
      // Kept in step with the value above them: not facts of their own.
      case 'name_norm' ||
            'phone_norm' ||
            'currency_code' ||
            'cost_currency_code':
        break;
      default:
        other = true;
    }
  }
  if (other || parts.isEmpty) parts.add(l10n.reviewFieldOther);
  return parts.join(l10n.reviewListSeparator);
}

/// The words of one line of the review list.
ReviewText reviewText(
  AppLocalizations l10n,
  AuditEntry line, {
  required String locale,
  required List<Currency> currencies,
  required String baseCode,
}) {
  final details = line.details;
  String number(int value) => formatMinor(value, decimals: 0, locale: locale);
  String name(Object? value, [String? orElse]) {
    final text = value is String ? value.trim() : '';
    return text.isEmpty ? (orElse ?? l10n.reviewNameless) : text;
  }

  // A removed device's hand-in (app 1.4.3, `hand_in_review.dart`).
  final handIn = handInReviewText(
    l10n,
    line,
    locale: locale,
    currencies: currencies,
    baseCode: baseCode,
  );
  if (handIn != null) return handIn;
  final label = name(details['label'] ?? line.productName);
  switch (AuditAction.fromDb(line.action)) {
    case AuditAction.syncConflict:
      return ReviewText(
        title: l10n.reviewConflictTitle(label),
        body: l10n.reviewConflictText(
          reviewLostText(
            l10n,
            line,
            locale: locale,
            currencies: currencies,
            baseCode: baseCode,
          ),
        ),
        restore: ReviewList.canRestore(line) ? l10n.reviewConflictRestore : null,
      );
    case AuditAction.syncDuplicate:
      final field = switch (details['column']) {
        'barcode' => l10n.reviewFieldBarcode,
        'code' => l10n.reviewFieldCode,
        'name' || 'name_norm' => l10n.reviewFieldName,
        _ => l10n.reviewFieldOther,
      };
      return ReviewText(
        title: l10n.reviewDuplicateTitle(label),
        body: l10n.reviewDuplicateText(
          field,
          details['value'] == null ? '' : ltrIsolate('${details['value']}'),
        ),
        restore:
            ReviewList.canRestore(line) ? l10n.reviewDuplicateRestore : null,
      );
    case AuditAction.syncOverLimit:
      return ReviewText(
        title: l10n.reviewOverLimitTitle(name(details['customer'])),
        body: l10n.reviewOverLimitText(
          _money(details['new_balance'], baseCode, currencies, locale),
          _money(details['limit'], baseCode, currencies, locale),
        ),
      );
    // A payment of more than the customer still owed (app 1.4.6).
    case AuditAction.syncOverpaid:
      return ReviewText(
        title: l10n.fixOverpaidTitle(name(details['customer'])),
        body: l10n.fixOverpaidText(
          _money(details['paid'], baseCode, currencies, locale),
          _money(details['amount'], baseCode, currencies, locale),
        ),
        restore: ReviewList.canRestore(line)
            ? l10n.fixOverpaidRefund(
                _money(details['amount'], baseCode, currencies, locale),
              )
            : null,
        keep: l10n.fixOverpaidKeep,
      );
    case AuditAction.syncProductKept:
      return ReviewText(
        title: l10n.reviewProductKeptTitle(label),
        body: l10n.reviewProductKeptText,
        restore:
            ReviewList.canRestore(line) ? l10n.reviewProductKeptRestore : null,
      );
    case AuditAction.syncSoldDeleted:
      // "Bring it back" (app 1.4.3, `ProductRevival`): the product is made
      // again — or found — and what was sold of it is linked to it.
      final back = ReviewList.canRestore(line);
      return ReviewText(
        title: l10n.reviewSoldDeletedTitle(name(details['names'], label)),
        body: back ? l10n.prodSoldDeletedText : l10n.reviewSoldDeletedText,
        // The product by the name it had (the line's own name when the
        // main device no longer remembers it).
        restore: back
            ? l10n.prodBringBackName(
                name(details['name'] ?? details['names'], label),
              )
            : null,
      );
    case AuditAction.hubAbsenceExtend:
      final until = details['until'];
      final by = details['approved_by'];
      return ReviewText(
        title: l10n.reviewExtendTitle(name(details['device_name'])),
        body: [
          if (until is int)
            l10n.reviewExtendText(
              shortDateFormat(locale).format(
                DateTime.fromMillisecondsSinceEpoch(until, isUtc: true)
                    .toLocal(),
              ),
            ),
          if (by is String && by.isNotEmpty) l10n.reviewApprovedBy(by),
        ].join(' '),
      );
    case AuditAction.codeLeaseFrozen:
      final count = details['count'];
      return ReviewText(
        title: l10n.reviewFrozenTitle(name(details['device_name'])),
        body: l10n.leaseFrozenText(number(count is int ? count : 0)),
        // ONE button (app 1.4.3): the question that follows has "Keep
        // frozen" first and chosen, and says the risk before the PIN.
        keep: l10n.handinFrozenDecide,
      );
    case AuditAction.codeSoldTwice:
      String paper(String key, String? prefix) {
        final stored = details[key];
        return stored is int
            ? ltrIsolate(
                documentNumber(number(seriesNumberOf(stored)), prefix),
              )
            : '';
      }
      return ReviewText(
        title: l10n.reviewTwiceTitle(label),
        body: l10n.reviewTwiceText(
          paper('invoice_no', line.documentPrefix('invoice_no')),
          paper(
            'other_invoice_no',
            details['other_invoice_prefix'] as String?,
          ),
        ),
      );
    // Customers across devices (app 1.4.3, `customer_merge_text.dart`).
    case AuditAction.syncCustomerTwin:
      final twin = custTwinText(l10n, line);
      return ReviewText(
        title: twin.title,
        body: twin.body,
        restore: ReviewList.canRestore(line) ? twin.merge : null,
        keep: twin.keep,
      );
    case AuditAction.syncDoubleRenewal:
      final renewed = custRenewedTwiceText(l10n, line, locale: locale);
      return ReviewText(title: renewed.title, body: renewed.body);
    // A sale of an archived year (app 1.4.3, `archive_sync_widgets.dart`).
    case AuditAction.syncLateSale:
      final stored = details['invoice_no'];
      final late = lateSaleText(
        l10n,
        line,
        locale: locale,
        number: stored is int
            ? ltrIsolate(documentNumber(
                number(seriesNumberOf(stored)),
                line.documentPrefix('invoice_no'),
              ))
            : '',
        amount: _money(details['amount'], baseCode, currencies, locale),
      );
      return ReviewText(title: late.title, body: late.body);
    // An invoice a replaced old main device deleted while it was away
    // (app 1.4.4): kept here — and the returns that went with it there.
    case AuditAction.syncDeleteKept:
      final kept = deleteKeptText(
        l10n,
        line,
        locale: locale,
        currencies: currencies,
        baseCode: baseCode,
      );
      return ReviewText(
        title: kept.title,
        body: kept.body,
        restore: ReviewList.canRestore(line) ? l10n.hubrDeleteIt : null,
      );
    // Stock (app 2.0.0, `stock_text.dart`).
    case AuditAction.syncOversold || AuditAction.syncCountAgain:
      final stock = stockReviewText(l10n, line, name: label, locale: locale);
      return ReviewText(title: stock.title, body: stock.body);
    // Several places (app 2.0.2, `stock_text.dart`).
    case AuditAction.syncTransferTwice ||
          AuditAction.syncTransferExtra ||
          AuditAction.syncLateCount:
      final place = placeReviewText(l10n, line, locale: locale);
      return ReviewText(title: place.title, body: place.body);
    // Purchases (app 2.0.1, `purchase_text.dart`).
    case AuditAction.syncSameDelivery || AuditAction.syncSameSupplier:
      final twice = purchaseReviewText(l10n, line);
      final delivery = line.action == AuditAction.syncSameDelivery.db;
      return ReviewText(
        title: twice.title,
        body: twice.body,
        restore: !ReviewList.canRestore(line)
            ? null
            : delivery
                ? l10n.purReviewVoidOne
                : l10n.purReviewOneSupplier,
        keep: delivery ? l10n.purReviewTwo : l10n.purReviewTwoSuppliers,
      );
    default:
      return ReviewText(title: label, body: '');
  }
}

/// The words of a `SYNC_DELETE_KEPT` line (app 1.4.4): the invoice as it
/// is read, and the returns that never reached the shop with their refund.
({String title, String body, String invoice}) deleteKeptText(
  AppLocalizations l10n,
  AuditEntry line, {
  required String locale,
  required List<Currency> currencies,
  required String baseCode,
}) {
  final details = line.details;
  String number(int value) => formatMinor(value, decimals: 0, locale: locale);
  final stored = details['invoice_no'];
  final invoice = stored is int
      ? ltrIsolate(documentNumber(
          number(seriesNumberOf(stored)),
          line.documentPrefix('invoice_no'),
        ))
      : '';
  final returns = details['returns'];
  final prefixes = details['return_prefixes'];
  final lost = <String>[
    if (returns is List)
      for (var i = 0; i < returns.length; i++)
        if (returns[i] case {'return_no': final int no})
          l10n.hubrDeleteKeptReturn(
            ltrIsolate(documentNumber(
              number(seriesNumberOf(no)),
              prefixes is List && i < prefixes.length
                  ? prefixes[i] as String?
                  : null,
            )),
            _money(
              (returns[i] as Map)['amount'],
              baseCode,
              currencies,
              locale,
            ),
          ),
  ];
  final device = details['device_name'];
  return (
    title: l10n.hubrDeleteKeptTitle(invoice),
    body: [
      l10n.hubrDeleteKeptText(
        invoice,
        device is String && device.isNotEmpty ? device : '${details['device']}',
      ),
      if (lost.isNotEmpty)
        l10n.hubrDeleteKeptReturns(lost.join(l10n.reviewListSeparator)),
    ].join(' '),
    invoice: invoice,
  );
}

/// THE OWNER DECIDES ABOUT THE CARD CODES FROZEN WITH A REMOVED DEVICE:
/// release them to the main device, or keep them frozen. Asked twice on
/// purpose — a question with "Keep frozen" first and chosen that says
/// plainly what releasing risks ([FrozenCodesDialog], app 1.4.3), then the
/// PIN (in a shop with users: the Owner, or a manager's PIN) — and written
/// to the audit log with who allowed it. True when it was decided.
///
/// [line] is the review list's question about that device when it is
/// still open (it is answered with this); without one the codes alone are
/// released (and "keep" changes nothing).
Future<bool> decideFrozenCodes(
  BuildContext context, {
  required int deviceNo,
  required String deviceName,
  AuditEntry? line,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final db = container.read(databaseProvider).db;
  final count = await CodeLeases.frozenWith(db, deviceNo);
  final retired = await HandInDesk.isRetired(db, deviceNo);
  if (!context.mounted) return false;
  final release = await showDialog<bool>(
    context: context,
    builder: (_) => FrozenCodesDialog(
      key: const ValueKey('lease-frozen-dialog'),
      deviceName: deviceName,
      count: count,
      retired: retired,
    ),
  );
  if (release == null || !context.mounted) return false;
  // Kept frozen where there is no question to answer: nothing changes.
  if (!release && line == null && await ReviewList(db).frozenQuestion(deviceNo) == null) {
    return true;
  }
  if (!context.mounted) return false;
  String? approvedBy;
  if (container.read(multiUserProvider)) {
    final approval = await authorizeBy(
      context,
      null,
      detail: release ? l10n.leaseReleaseTitle : l10n.leaseKeepTitle,
    );
    if (approval == null) return false;
    approvedBy = approval.approvedByName;
  } else if (!await requirePinIfSet(context, reason: l10n.leasePinReason)) {
    return false;
  }
  if (!context.mounted) return false;
  final done = await runSave<bool>(
    context,
    () async {
      final list = ReviewList(db);
      final question = line ?? await list.frozenQuestion(deviceNo);
      if (question != null) {
        if (release) {
          await list.restore(question, approvedBy: approvedBy);
        } else {
          await list.keep(question, approvedBy: approvedBy);
        }
      } else if (release) {
        await CodeLeases(db).releaseFrozen(deviceNo, approvedBy: approvedBy);
      }
      return true;
    },
    what: 'frozen codes',
  );
  if (done != true) return false;
  refreshVoucherData(container);
  refreshReview(container);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(release ? l10n.leaseReleasedSnack : l10n.leaseKeptSnack),
      ),
    );
  return true;
}

/// Opens the list — behind the same door as the settings.
void openReviewList(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const ReviewListScreen()),
  );
}

/// The line on the main device's home screen: how many decisions wait.
class HomeReviewCard extends ConsumerWidget {
  const HomeReviewCard({
    super.key,
    required this.onOpen,
    this.padding = const EdgeInsets.fromLTRB(12, 8, 12, 0),
  });

  final VoidCallback onOpen;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(reviewCountProvider).value ?? 0;
    if (count <= 0) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    return Padding(
      padding: padding,
      child: Card(
        margin: EdgeInsets.zero,
        color: theme.colorScheme.secondaryContainer,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: const ValueKey('home-review'),
          leading: Badge(
            key: const ValueKey('home-review-badge'),
            label: Text(formatMinor(count, decimals: 0, locale: locale)),
            child: Icon(
              Icons.rule,
              color: theme.colorScheme.onSecondaryContainer,
            ),
          ),
          title: Text(l10n.reviewTitle),
          subtitle: Text(l10n.reviewHomeText),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpen,
        ),
      ),
    );
  }
}

class ReviewListScreen extends ConsumerWidget {
  const ReviewListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final items = ref.watch(reviewItemsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.reviewTitle)),
      body: items.when(
        loading: () => const SizedBox.shrink(),
        error: (e, stack) => LoadErrorView(e, stack),
        data: (lines) => lines.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    l10n.reviewEmpty,
                    key: const ValueKey('review-empty'),
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : ListView(
                key: const ValueKey('review-list'),
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                    child: Text(
                      l10n.reviewIntro,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  // "OK for all of «device»" (app 1.4.3): a removed
                  // device's whole backlog in one tap.
                  HandInGroups(lines: lines),
                  for (final line in lines)
                    _ReviewCard(key: ValueKey('review-item-${line.id}'), line: line),
                ],
              ),
      ),
    );
  }
}

class _ReviewCard extends ConsumerStatefulWidget {
  const _ReviewCard({super.key, required this.line});

  final AuditEntry line;

  @override
  ConsumerState<_ReviewCard> createState() => _ReviewCardState();
}

class _ReviewCardState extends ConsumerState<_ReviewCard> {
  bool _busy = false;

  bool get _isFrozen =>
      AuditAction.fromDb(widget.line.action) == AuditAction.codeLeaseFrozen;

  void _say(String message) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _frozen() async {
    final line = widget.line;
    final device = line.details['device'];
    if (device is! int) return;
    setState(() => _busy = true);
    try {
      await decideFrozenCodes(
        context,
        deviceNo: device,
        deviceName: (line.details['device_name'] as String?) ?? '',
        line: line,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _keep() async {
    if (_isFrozen) return _frozen();
    final l10n = AppLocalizations.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final db = ref.read(databaseProvider).db;
    setState(() => _busy = true);
    try {
      final done = await runSave<bool>(
        context,
        () async {
          await ReviewList(db).keep(widget.line);
          return true;
        },
        what: 'review keep',
      );
      if (done != true) return;
      refreshReview(container);
      if (mounted) _say(l10n.reviewKeptSnack);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// "Delete it" (app 1.4.4): the invoice a replaced old main device
  /// deleted goes here too — behind the permission to delete invoices and
  /// the same question as on the invoice's own page.
  Future<bool> _mayDeleteKept() async {
    final l10n = AppLocalizations.of(context);
    if (!await authorize(context, Permission.deleteInvoices)) return false;
    if (!mounted) return false;
    final kept = deleteKeptText(
      l10n,
      widget.line,
      locale: ref.read(appLocaleProvider).languageCode,
      currencies: ref.read(currenciesProvider).value ?? const [],
      baseCode: ref.read(baseCurrencyProvider).value?.code ?? '',
    );
    final yes = await showDialog<bool>(
      context: context,
      builder: (_) => SyncConfirmDialog(
        key: const ValueKey('hubr-delete-kept-dialog'),
        title: l10n.deleteInvoiceTitle,
        message: '${l10n.deleteInvoiceMessage(kept.invoice)}\n\n'
            '${l10n.hubrDeleteKeptConfirm}',
        confirm: l10n.delete,
        danger: true,
      ),
    );
    return yes == true && mounted;
  }

  Future<void> _restore() async {
    if (_isFrozen) return _frozen();
    final deleting =
        AuditAction.fromDb(widget.line.action) == AuditAction.syncDeleteKept;
    if (deleting && !await _mayDeleteKept()) return;
    if (!mounted) return;
    // "Refund" (app 1.4.6) takes a payment back: what reversing one asks.
    final refunding =
        AuditAction.fromDb(widget.line.action) == AuditAction.syncOverpaid;
    if (refunding &&
        !await requirePin(
          context,
          reason: AppLocalizations.of(context).pinReasonReverse,
          permission: Permission.debtAdjust,
        )) {
      return;
    }
    if (!mounted) return;
    // One delivery entered twice, one supplier made twice (app 2.0.1).
    final purchasing = switch (AuditAction.fromDb(widget.line.action)) {
      AuditAction.syncSameDelivery => Permission.receivePurchases,
      AuditAction.syncSameSupplier => Permission.manageSuppliers,
      _ => null,
    };
    if (purchasing != null && !await authorize(context, purchasing)) return;
    if (!mounted) return;
    if (AuditAction.fromDb(widget.line.action) ==
        AuditAction.syncCustomerTwin) {
      // "They are one — merge": behind the PIN, with words for the ledger.
      setState(() => _busy = true);
      try {
        await mergeCustomerTwins(context, widget.line);
      } finally {
        if (mounted) setState(() => _busy = false);
      }
      return;
    }
    final l10n = AppLocalizations.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final db = ref.read(databaseProvider).db;
    final table = widget.line.details['table'];
    // A deleted product is brought back (app 1.4.3).
    final broughtBack = widget.line.action == AuditAction.syncSoldDeleted.db;
    setState(() => _busy = true);
    try {
      final result = await runSave<ReviewRestore>(
        context,
        () => ReviewList(db).restore(
          widget.line,
          refundNote: l10n.fixOverpaidNote,
          voidNote: l10n.purReviewVoidNote,
          mergeNotes:
              widget.line.action == AuditAction.syncSameSupplier.db
                  ? supplierMergeNotesOf(l10n, widget.line)
                  : null,
        ),
        what: 'review restore',
      );
      if (result == null) return;
      final waitsFor = result == ReviewRestore.refused
          ? await ReviewList(db).waitingFor(widget.line)
          : null;
      // What was put back shows at once on this device's own screens.
      SyncRefresher.now(container, {
        'audit_log',
        if (table is String) table,
        if (deleting) ...{'invoice_items', 'invoice_returns'},
        if (refunding) 'debt_transactions',
        if (purchasing != null) ...{
          'purchases',
          'suppliers',
          'supplier_transactions',
          'stock_movements',
        },
        if (widget.line.productId != null || broughtBack) 'products',
      });
      refreshReview(container);
      if (!mounted) return;
      _say(switch (result) {
        ReviewRestore.done when broughtBack => l10n.prodBroughtBackSnack(
            '${widget.line.details['name'] ?? widget.line.details['names'] ?? ''}',
          ),
        ReviewRestore.done when deleting => l10n.invoiceDeletedMessage(
            deleteKeptText(
              l10n,
              widget.line,
              locale: ref.read(appLocaleProvider).languageCode,
              currencies: const [],
              baseCode: '',
            ).invoice,
          ),
        ReviewRestore.done when refunding => l10n.fixOverpaidRefunded(
            _money(
              widget.line.details['amount'],
              ref.read(baseCurrencyProvider).value?.code ?? '',
              ref.read(currenciesProvider).value ?? const [],
              ref.read(appLocaleProvider).languageCode,
            ),
          ),
        ReviewRestore.done => l10n.reviewRestoredSnack,
        ReviewRestore.gone => l10n.reviewGoneSnack,
        ReviewRestore.refused when waitsFor != null =>
          l10n.purErrWaiting(waitsFor),
        ReviewRestore.refused => l10n.reviewRefusedSnack,
        ReviewRestore.notPossible => l10n.reviewRefusedSnack,
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final line = widget.line;
    final text = reviewText(
      l10n,
      line,
      locale: locale,
      currencies: ref.watch(currenciesProvider).value ?? const [],
      baseCode: ref.watch(baseCurrencyProvider).value?.code ?? '',
    );
    final device = line.details['device_name'];
    final small = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(text.title, style: theme.textTheme.titleMedium),
            if (text.body.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(text.body),
            ],
            const SizedBox(height: 6),
            Text(
              [
                if (device is String && device.isNotEmpty)
                  l10n.reviewDeviceLine(device),
                shortDateFormat(locale)
                    .add_jm()
                    .format(line.createdAt.toLocal()),
              ].join(' · '),
              key: ValueKey('review-when-${line.id}'),
              style: small,
            ),
            const SizedBox(height: 4),
            // A Wrap: two long labels (Arabic, a large font) go on two
            // lines instead of overflowing the card.
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: [
                if (text.restore != null)
                  TextButton(
                    key: ValueKey('review-restore-${line.id}'),
                    onPressed: _busy ? null : _restore,
                    child: Text(text.restore!),
                  ),
                FilledButton.tonal(
                  key: ValueKey('review-keep-${line.id}'),
                  onPressed: _busy ? null : _keep,
                  child: Text(
                    text.keep ??
                        (text.restore == null
                            ? l10n.reviewSeen
                            : l10n.reviewKeep),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
