import '../../core/l10n/languages.dart';
import '../../core/money/money_format.dart';
import '../../domain/models/stock.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';

/// THE WORDS OF STOCK (app 2.0.0, docs/inventory-design.md): a quantity with
/// its unit, why goods were written off, and what the audit log and the
/// owner's review list say.

/// "12 piece" — a quantity in thousandths with its unit, when it has one.
String stockQty(int thousandths, String? unit, {required String locale}) {
  final number = formatQuantity(thousandths, locale: locale);
  final name = unit?.trim() ?? '';
  return name.isEmpty ? number : '$number $name';
}

String writeOffReasonText(AppLocalizations l10n, WriteOffReason? reason) =>
    switch (reason) {
      WriteOffReason.damaged => l10n.stkReasonDamaged,
      WriteOffReason.expired => l10n.stkReasonExpired,
      WriteOffReason.ownUse => l10n.stkReasonOwnUse,
      WriteOffReason.theft => l10n.stkReasonTheft,
      WriteOffReason.other || null => l10n.stkReasonOther,
    };

/// What a line of a product's history was.
String stockMovementText(AppLocalizations l10n, StockMovementType? type) =>
    switch (type) {
      StockMovementType.opening => l10n.stkMoveOpening,
      StockMovementType.sale => l10n.stkMoveSale,
      StockMovementType.saleVoid => l10n.stkMoveSaleVoid,
      StockMovementType.customerReturn => l10n.stkMoveReturn,
      StockMovementType.purchase => l10n.stkMovePurchase,
      StockMovementType.purchaseVoid => l10n.stkMovePurchaseVoid,
      StockMovementType.purchaseReturn => l10n.stkMovePurchaseReturn,
      StockMovementType.transferOut => l10n.stkMoveTransferOut,
      StockMovementType.transferIn => l10n.stkMoveTransferIn,
      StockMovementType.count => l10n.stkMoveCount,
      StockMovementType.countFix => l10n.stkMoveCountFix,
      StockMovementType.writeOff => l10n.stkMoveWriteOff,
      StockMovementType.merge => l10n.stkMoveMerge,
      StockMovementType.cost => l10n.stkMoveCost,
      StockMovementType.reversal => l10n.stkMoveReversal,
      null => l10n.stkMoveOther,
    };

String belowZeroText(AppLocalizations l10n, BelowZero mode) => switch (mode) {
      BelowZero.warn => l10n.stkBelowWarn,
      BelowZero.forbid => l10n.stkBelowForbid,
      BelowZero.off => l10n.stkBelowOff,
    };

/// The unit a line of the log names, in the language of the screen.
String _unit(AuditEntry line, String locale, [String key = 'unit']) {
  final ar = line.details[key];
  final en = line.details['${key}_en'];
  if (ar is! String && en is! String) return '';
  return localizedName(
    ar: (ar ?? en)! as String,
    en: (en ?? ar)! as String,
    languageCode: locale,
  );
}

String _qty(AuditEntry line, String locale) {
  final qty = line.details['qty'];
  return qty is int
      ? stockQty(qty.abs(), _unit(line, locale), locale: locale)
      : '';
}

/// The owner's review list: more sold than there was; a product recorded in
/// a unit it does not have any more.
({String title, String body}) stockReviewText(
  AppLocalizations l10n,
  AuditEntry line, {
  required String name,
  required String locale,
}) {
  if (line.action == AuditAction.syncOversold.db) {
    return (
      title: l10n.stkReviewOversoldTitle(name),
      body: l10n.stkReviewOversoldText(_qty(line, locale)),
    );
  }
  final was = line.details['old_unit'];
  return (
    title: l10n.stkReviewCountAgainTitle(name),
    body: l10n.stkReviewCountAgainText(
      was is String ? was : '',
      _unit(line, locale),
    ),
  );
}

/// A count or a write-off a removed device handed in.
String stockHandInTitle(
  AppLocalizations l10n,
  AuditEntry line, {
  required String locale,
}) {
  final label = line.details['label'];
  final name = label is String ? label : l10n.reviewNameless;
  return switch (StockMovementType.fromDb(line.details['movement'])) {
    StockMovementType.opening ||
    StockMovementType.count =>
      l10n.stkHandInCount(name, _qty(line, locale)),
    StockMovementType.writeOff =>
      l10n.stkHandInWriteOff(name, _qty(line, locale)),
    _ => l10n.stkHandInOther(name),
  };
}

/// Whether the audit line [entry] is about stock: its reason is one of a
/// list, not words somebody typed.
bool isStockAudit(AuditEntry entry) => switch (AuditAction.fromDb(entry.action)) {
      AuditAction.stockWriteOff || AuditAction.stockWriteOffCancel => true,
      _ => false,
    };

/// The facts of an audit line about stock (none for every other line).
List<String> stockAuditFacts(
  AppLocalizations l10n,
  AuditEntry entry, {
  required String locale,
}) {
  final details = entry.details;
  switch (AuditAction.fromDb(entry.action)) {
    case AuditAction.stockWriteOff || AuditAction.stockWriteOffCancel:
      final note = details['note'];
      return [
        _qty(entry, locale),
        writeOffReasonText(l10n, WriteOffReason.fromDb(details['reason'])),
        if (note is String && note.isNotEmpty) note,
      ];
    case AuditAction.syncOversold || AuditAction.stockBelowZero:
      final qty = _qty(entry, locale);
      return [if (qty.isNotEmpty) qty];
    case AuditAction.syncCountAgain:
      final was = details['old_unit'];
      return [
        if (was is String) '$was → ${_unit(entry, locale)}',
      ];
    case AuditAction.stockSettings:
      return [
        if (details['inventory'] == 1) l10n.stkFactOn,
        if (details['inventory'] == 0) l10n.stkFactOff,
        if (details['below_zero'] is String)
          l10n.stkFactBelow(
            belowZeroText(l10n, BelowZero.fromDb(details['below_zero'])),
          ),
        if (details['counters'] == 1) l10n.stkFactCountersOn,
        if (details['counters'] == 0) l10n.stkFactCountersOff,
      ];
    default:
      return const [];
  }
}
