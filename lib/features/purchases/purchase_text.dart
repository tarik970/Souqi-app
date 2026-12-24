import '../../core/money/money_format.dart';
import '../../core/utils/bidi.dart';
import '../../data/repositories/supplier_repository.dart';
import '../../domain/models/purchase.dart';
import '../../domain/models/supplier.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import 'purchase_providers.dart' show AnyMoney;

/// THE WORDS OF PURCHASES AND SUPPLIERS (app 2.0.1).

/// What a supplier is called: the built-in one by the app's own words.
String supplierName(AppLocalizations l10n, Supplier supplier) =>
    supplier.isCash ? l10n.purCashSupplier : supplier.name;

String purchaseSupplierName(AppLocalizations l10n, Purchase purchase) =>
    purchase.supplierIsCash ? l10n.purCashSupplier : purchase.supplierName;

/// "B-12" of a paper, its digits in the shapes of the language and its
/// letters in their order inside an Arabic sentence.
String paperNo(
  AppLocalizations l10n,
  int seriesNo,
  String? prefix, {
  String? locale,
}) =>
    isolateForRtl(
      l10n.localeName,
      '${prefix == null || prefix.isEmpty ? '' : '$prefix-'}'
      '${localizeDigits('$seriesNo', locale ?? l10n.localeName)}',
    );

/// What is owed, in words: "We owe 1,000 $" / "They owe us 20 $".
String owedInWords(AppLocalizations l10n, MoneyOf balance, AnyMoney money) =>
    balance.minor >= 0
        ? l10n.purWeOwe(money.of(balance))
        : l10n.purTheyOwe(money(-balance.minor, balance.currencyCode));

/// What an entry of a supplier's account is.
String supplierEntryText(
  AppLocalizations l10n,
  SupplierEntry entry, {
  String? locale,
}) {
  final doc = entry.docNo;
  final number = doc == null
      ? ''
      : ' ${isolateForRtl(l10n.localeName, localizeDigitShapes(doc, locale ?? l10n.localeName))}';
  return switch (entry.type) {
    SupplierEntryType.purchase => '${l10n.purEntryPurchase}$number',
    SupplierEntryType.payment => l10n.purEntryPayment,
    SupplierEntryType.purchaseReturn => '${l10n.purEntryReturn}$number',
    SupplierEntryType.opening => l10n.purEntryOpening,
    // (With a number: what was open of a merged supplier's purchase.)
    SupplierEntryType.adjustment => '${l10n.purEntryAdjustment}$number',
    SupplierEntryType.reversal => l10n.purEntryReversal,
    SupplierEntryType.refund => '${l10n.purEntryRefund}$number',
    null => l10n.purEntryOther,
  };
}

/// Why a purchase was not received, voided or returned from.
String purchaseProblemText(AppLocalizations l10n, PurchaseException problem) {
  final name = problem.name ?? '';
  return switch (problem.why) {
    PurchaseBlocker.alreadyVoided => l10n.purErrVoided,
    PurchaseBlocker.hasReturns => l10n.purErrReturned,
    PurchaseBlocker.tooMuch => l10n.purErrTooMuch,
    PurchaseBlocker.nothing => l10n.purErrNothing,
    PurchaseBlocker.cashMustBePaid => l10n.purErrCash,
    PurchaseBlocker.paidTooMuch => l10n.purErrPaidTooMuch,
    PurchaseBlocker.gone =>
      name.isEmpty ? l10n.purErrSupplierGone : l10n.purErrGone(name),
    PurchaseBlocker.noRate => l10n.purErrNoRate(name),
    PurchaseBlocker.waiting => l10n.purErrWaiting(name),
  };
}

/// Why an entry of an account was not cancelled.
String supplierProblemText(AppLocalizations l10n, SupplierEntryException _) =>
    l10n.purErrEntry;

/// A name in the log; '' is the built-in cash purchase.
String? _named(AppLocalizations l10n, Object? value) =>
    value is! String ? null : (value.isEmpty ? l10n.purCashSupplier : value);

/// "12,500 $" from the details of a line of the log.
String? auditCash(AuditEntry line, AnyMoney money) {
  final amount = line.details['cash_amount'];
  final currency = line.details['currency'];
  return amount is int && currency is String ? money(amount, currency) : null;
}

/// The facts of a line of the log about purchases (none for every other
/// line).
List<String> purchaseAuditFacts(
  AppLocalizations l10n,
  AuditEntry line,
  AnyMoney money,
) {
  final details = line.details;
  String? doc(String key) => switch (details[key]) {
        final String number when number.isNotEmpty => isolateForRtl(
            l10n.localeName,
            localizeDigitShapes(number, l10n.localeName),
          ),
        _ => null,
      };
  switch (AuditAction.fromDb(line.action)) {
    case AuditAction.purchaseVoid ||
          AuditAction.purchaseVoidAnyway ||
          AuditAction.purchaseCorrectAnyway ||
          AuditAction.purchaseReturn ||
          AuditAction.supplierReversal ||
          AuditAction.supplierAdjustment ||
          AuditAction.orderSend ||
          AuditAction.orderCancel:
      return [
        ?doc('doc'),
        ?_named(l10n, details['supplier']),
        ?auditCash(line, money),
        if (_named(l10n, details['device_name']) case final String device)
          l10n.purAuditMissingFrom(device),
      ];
    case AuditAction.supplierMerge || AuditAction.supplierMergeUndo:
      return [
        ?_named(l10n, details['supplier']),
        if (_named(l10n, details['other_name']) case final String other)
          line.action == AuditAction.supplierMerge.db
              ? l10n.custAuditMergedOne(other)
              : l10n.custAuditOutOf(other),
        if (details['late'] == 1) l10n.custAuditLate,
        if (details['moved'] case final Map moved)
          for (final MapEntry(key: code, value: minor) in moved.entries)
            if (code is String && minor is int) money(minor, code),
      ];
    case AuditAction.syncSameDelivery:
      return [
        ?doc('doc'),
        ?doc('other_doc'),
        ?_named(l10n, details['supplier']),
      ];
    case AuditAction.costSet:
      return [?_named(l10n, details['package']), ?auditCash(line, money)];
    case AuditAction.purchaseSettings:
      return [
        if (details['purchases'] == 1) l10n.purFactOn,
        if (details['purchases'] == 0) l10n.purFactOff,
        if (details['tax_in_cost'] == 1) l10n.purFactTaxIn,
        if (details['tax_in_cost'] == 0) l10n.purFactTaxOut,
      ];
    default:
      return const [];
  }
}

/// The owner's review list: one delivery entered on two devices; one
/// supplier made twice.
({String title, String body}) purchaseReviewText(
  AppLocalizations l10n,
  AuditEntry line,
) {
  String text(String key) =>
      _named(l10n, line.details[key]) ?? l10n.reviewNameless;
  String doc(String key) => switch (line.details[key]) {
        final String number => isolateForRtl(
            l10n.localeName,
            localizeDigitShapes(number, l10n.localeName),
          ),
        _ => '',
      };
  return line.action == AuditAction.syncSameDelivery.db
      ? (
          title: l10n.purReviewDeliveryTitle(text('supplier')),
          body: l10n.purReviewDeliveryText(doc('doc'), doc('other_doc')),
        )
      : (
          title: l10n.purReviewSupplierTitle(text('supplier')),
          body: l10n.purReviewSupplierText,
        );
}

/// A purchase, a return or a payment a removed device handed in.
String? purchaseHandInTitle(
  AppLocalizations l10n,
  AuditEntry line,
  AnyMoney money,
) {
  final details = line.details;
  final supplier = _named(l10n, details['supplier']) ?? l10n.reviewNameless;
  final doc = switch (details['doc']) {
    final String number => isolateForRtl(
        l10n.localeName,
        localizeDigitShapes(number, l10n.localeName),
      ),
    _ => '',
  };
  return switch (details['kind']) {
    'purchase' => l10n.purHandInPurchase(doc, supplier),
    'purchase_void' => l10n.purHandInVoid(doc, supplier),
    'purchase_return' => l10n.purHandInReturn(doc, supplier),
    'order' => l10n.ordHandIn(doc, supplier),
    'order_cancel' => l10n.ordHandInCancel(doc, supplier),
    'supplier_entry' =>
      l10n.purHandInEntry(auditCash(line, money) ?? '', supplier),
    _ => null,
  };
}
