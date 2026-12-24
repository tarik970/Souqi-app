/// Prepaid card codes ("vouchers"): batches, stock counts and the views of a
/// code the screens are allowed to hold.
///
/// Nothing in this file carries a code in the clear except [InvoiceCode.code]
/// — the one value built for the printer — and it never has a `toString` that
/// would put it into a log.
library;

import '../../core/format/series_number.dart';
import 'product.dart';

enum VoucherStatus {
  available('AVAILABLE'),
  sold('SOLD'),
  voided('VOID');

  const VoucherStatus(this.db);

  final String db;

  static VoucherStatus fromDb(String value) =>
      values.firstWhere((s) => s.db == value);
}

/// An expiry is a DAY: the card can be sold up to and including it. It is
/// stored as the local midnight that ENDS that day (the start of the next),
/// so "still sellable" is simply `now < expiry_at`.
DateTime expiryFromDate(DateTime lastValidDay) =>
    DateTime(lastValidDay.year, lastValidDay.month, lastValidDay.day + 1);

/// The last day a card with this stored expiry can be sold on.
DateTime expiryLastDay(DateTime expiryAt) {
  final local = expiryAt.toLocal();
  return DateTime(local.year, local.month, local.day - 1);
}

/// The stock of one "sold from code stock" product.
class ProductStock {
  const ProductStock({
    required this.product,
    required this.available,
    required this.expired,
    required this.sold,
    required this.voided,
  });

  final Product product;

  /// Can be sold right now: AVAILABLE and not past expiry.
  final int available;

  /// Still marked AVAILABLE but past expiry — never sold automatically.
  final int expired;
  final int sold;
  final int voided;

  bool get isOut => available == 0;

  /// At or under the product's threshold. A product without a threshold is
  /// only ever "out", never "low".
  bool get isLow {
    final threshold = product.lowStockThreshold;
    return threshold != null && available <= threshold;
  }

  /// Shown in the warnings at the top of the stock screen and counted by the
  /// home screen badge.
  bool get needsAttention => product.isActive && (isOut || isLow);
}

/// One loaded batch with what is left of it.
class VoucherBatch {
  const VoucherBatch({
    required this.id,
    required this.productId,
    required this.createdAt,
    required this.codeCount,
    this.costPerCardMinor,
    this.costCurrencyCode,
    this.expiryAt,
    this.note,
    this.available = 0,
    this.expired = 0,
    this.sold = 0,
    this.voided = 0,
  });

  final int id;
  final int productId;
  final DateTime createdAt;

  /// How many codes the batch was loaded with.
  final int codeCount;
  final int? costPerCardMinor;
  final String? costCurrencyCode;
  final DateTime? expiryAt;
  final String? note;

  final int available;
  final int expired;
  final int sold;
  final int voided;

  /// Nothing of it was ever sold or voided after a sale: it can be deleted.
  bool get isUnsold => sold == 0;

  /// The codes it holds now, in every status.
  int get total => available + expired + sold + voided;
}

/// A product that holds unsold codes past their expiry, with HOW MANY —
/// counted by the database over all of them, however many a screen lists.
class ExpiredProduct {
  const ExpiredProduct({
    required this.productId,
    required this.productName,
    required this.count,
  });

  final int productId;
  final String productName;
  final int count;
}

/// A code as a screen may show it: masked, with its status and — once sold —
/// the snapshots of the sale. The secret itself is not in here.
class VoucherCodeView {
  const VoucherCodeView({
    required this.id,
    required this.productId,
    required this.productName,
    required this.batchId,
    required this.masked,
    required this.unreadable,
    this.serial,
    this.expiryAt,
    required this.status,
    this.statusChangedAt,
    this.statusNote,
    this.soldAt,
    this.invoiceId,
    this.invoiceItemId,
    this.soldInvoiceNo,
    this.soldInvoicePrefix,
    this.soldCustomerName,
    this.soldAccountNumber,
  });

  final int id;
  final int productId;
  final String productName;
  final int batchId;

  /// The invoice LINE that sold it, while that invoice still exists — which
  /// is how a return finds the cards of the line being returned.
  final int? invoiceItemId;

  /// "•••• •••• 3456".
  final String masked;

  /// The stored bytes cannot be decrypted on this device.
  final bool unreadable;
  final String? serial;
  final DateTime? expiryAt;
  final VoucherStatus status;
  final DateTime? statusChangedAt;

  /// The reason given when it was voided or returned to stock.
  final String? statusNote;
  final DateTime? soldAt;

  /// The live invoice, while it still exists in the archive.
  final int? invoiceId;

  /// The invoice number, kept after the invoice itself is deleted — the
  /// number the invoice was STORED under.
  final int? soldInvoiceNo;

  /// The number a person sees (app 1.4.0): the invoice's number in its
  /// device's own series. See `Invoice.seriesNo`.
  int? get soldInvoiceSeriesNo => seriesNumberOrNull(soldInvoiceNo);

  /// The prefix that invoice is shown with (app 1.4.1) — the one its device
  /// stamped on it, found when the code is read
  /// (`DocumentPrefixRepository`: the invoice may be deleted by now); null
  /// = none.
  final String? soldInvoicePrefix;
  final String? soldCustomerName;
  final String? soldAccountNumber;

  bool isExpired(DateTime now) =>
      status == VoucherStatus.available &&
      expiryAt != null &&
      !now.isBefore(expiryAt!);
}

/// A sold code on its way to the paper (or, masked, to the screen).
class InvoiceCode {
  const InvoiceCode({
    required this.id,
    this.invoiceItemId,
    required this.productName,
    required this.code,
    required this.masked,
    this.unreadable = false,
    this.serial,
    this.expiryAt,
  });

  final int id;
  final int? invoiceItemId;
  final String productName;

  /// The code itself. Null when this value was built for the screen, or when
  /// the stored bytes cannot be decrypted on this device.
  final String? code;
  final String masked;

  /// The stored bytes cannot be decrypted on this device: the paper says so
  /// instead of printing nothing where the customer expects a code.
  final bool unreadable;
  final String? serial;
  final DateTime? expiryAt;

  /// The same card with the secret dropped — what the on-screen preview gets.
  InvoiceCode get hidden => InvoiceCode(
        id: id,
        invoiceItemId: invoiceItemId,
        productName: productName,
        code: null,
        masked: masked,
        unreadable: unreadable,
        serial: serial,
        expiryAt: expiryAt,
      );
}

/// What loading a batch did, for the "120 added, 3 duplicates skipped,
/// 1 empty line" report.
class ImportReport {
  const ImportReport({
    required this.added,
    this.duplicatesInBatch = 0,
    this.duplicatesExisting = 0,
    this.emptyLines = 0,
    this.invalidLines = 0,
    this.batchId,
  });

  final int added;

  /// The same code twice in the text being loaded.
  final int duplicatesInBatch;

  /// Codes this product already has, in any status.
  final int duplicatesExisting;
  final int emptyLines;
  final int invalidLines;

  /// Null when nothing was added (and so no batch was created).
  final int? batchId;

  int get duplicates => duplicatesInBatch + duplicatesExisting;
}

/// Not enough sellable codes for a line of the sale. Thrown inside the
/// invoice transaction, which is then rolled back: nothing is sold.
class InsufficientCodeStockException implements Exception {
  const InsufficientCodeStockException({
    required this.productName,
    required this.requested,
    required this.available,
  });

  final String productName;
  final int requested;
  final int available;

  @override
  String toString() => 'InsufficientCodeStockException: "$productName" '
      'needs $requested, has $available';
}

/// A card product was put on the invoice with a quantity that is not a whole
/// number of cards.
class CodeQuantityException implements Exception {
  const CodeQuantityException(this.productName);

  final String productName;

  @override
  String toString() =>
      'CodeQuantityException: "$productName" is sold in whole cards';
}

/// One row of the "was this card sold, and to whom?" answer.
typedef CodeLookupResult = VoucherCodeView;

/// One sensitive action, as the audit log screen lists it.
class AuditEntry {
  const AuditEntry({
    required this.id,
    required this.createdAt,
    required this.action,
    this.productId,
    this.productName,
    this.details = const {},
    this.userId,
    this.userName,
    this.documentPrefixes = const {},
    this.entityType,
    this.entityId,
    this.customerId,
    this.amountMinor,
    this.deviceNo = 0,
  });

  final int id;
  final DateTime createdAt;

  /// THE PREFIXES OF THE DOCUMENTS THE LINE NAMES (app 1.4.1), by the key
  /// of [details] that holds the document's stored number: "invoice_no",
  /// "return_no", "receipt_no", "shift_no". The log keeps the number alone;
  /// the list looks the prefix up when it reads the lines
  /// (`DocumentPrefixRepository`), so the screen says "B-17" — the paper
  /// of ONE device — and never a bare 17. A key that is not in here has no
  /// prefix.
  final Map<String, String> documentPrefixes;

  /// WHO DID IT (app 1.3.0): the user who was signed in when the line was
  /// written (`audit_log.created_by_user_id`) and their name as it is
  /// today. Both null in a shop without users, and on every line from
  /// before it had them.
  final int? userId;
  final String? userName;

  /// What the line is about, and the customer it belongs to (app 2.0.4): what
  /// a tap opens. The row may be gone — deleted, or in an archived year.
  final String? entityType;
  final int? entityId;
  final int? customerId;

  /// The line's amount in the base currency, where it has one.
  final int? amountMinor;

  /// The device it was done on (0 = the first device of the shop).
  final int deviceNo;

  /// One of [AuditAction]'s `db` values; kept as text so a row written by a
  /// newer version of the app still lists.
  final String action;
  final int? productId;
  final String? productName;

  /// Small facts about the action (a count, an invoice number, the reason).
  /// Never a code.
  final Map<String, Object?> details;

  /// The prefix of the document whose stored number is under [key] in
  /// [details]; null = none.
  String? documentPrefix(String key) {
    final prefix = documentPrefixes[key];
    return prefix == null || prefix.isEmpty ? null : prefix;
  }

  /// The same line with [prefixes] as its [documentPrefixes].
  AuditEntry withDocumentPrefixes(Map<String, String> prefixes) => AuditEntry(
        id: id,
        createdAt: createdAt,
        action: action,
        productId: productId,
        productName: productName,
        details: details,
        userId: userId,
        userName: userName,
        documentPrefixes: prefixes,
        entityType: entityType,
        entityId: entityId,
        customerId: customerId,
        amountMinor: amountMinor,
        deviceNo: deviceNo,
      );
}

/// The actions the audit log records.
enum AuditAction {
  codeImport('CODE_IMPORT'),
  codeReveal('CODE_REVEAL'),
  codeLookup('CODE_LOOKUP'),
  codeVoid('CODE_VOID'),
  codeRestore('CODE_RESTORE'),
  codeExport('CODE_EXPORT'),
  codeExpiryChange('CODE_EXPIRY_CHANGE'),
  batchDelete('BATCH_DELETE'),
  invoiceReprint('INVOICE_REPRINT'),
  pinSet('PIN_SET'),
  pinChange('PIN_CHANGE'),
  pinRemove('PIN_REMOVE'),

  /// A recovery code made for the current PIN (which did not have one).
  recoveryCodeCreate('RECOVERY_CODE_CREATE'),

  /// A forgotten PIN replaced with the recovery code.
  pinRecover('PIN_RECOVER'),

  /// A forgotten PIN replaced with a developer-signed reset code (phase 5b).
  pinResetSigned('PIN_RESET_SIGNED'),

  /// A ledger entry cancelled by a REVERSAL entry (PIN + reason).
  debtReversal('DEBT_REVERSAL'),

  /// A manual correction of a customer's balance (PIN + reason).
  debtAdjustment('DEBT_ADJUSTMENT'),

  /// A sale on credit saved although it takes the customer over their
  /// credit limit.
  creditLimitOverride('CREDIT_LIMIT_OVERRIDE'),

  /// The daily debt report (names, phones, balances) turned on or off.
  debtReportOn('DEBT_REPORT_ON'),
  debtReportOff('DEBT_REPORT_OFF'),

  /// The folder the daily debt report is written to was changed.
  debtReportFolder('DEBT_REPORT_FOLDER'),

  /// Many saved prices changed by one percentage (phase 5), and its undo.
  priceBulkChange('PRICE_BULK_CHANGE'),
  priceBulkUndo('PRICE_BULK_UNDO'),

  /// A backup file made (everything, card-code keys included, behind the
  /// backup password) and a backup restored over the shop's data.
  backupCreate('BACKUP_CREATE'),
  backupRestore('BACKUP_RESTORE'),

  /// The daily automatic backup turned on or off, and its password changed.
  backupAutoOn('BACKUP_AUTO_ON'),
  backupAutoOff('BACKUP_AUTO_OFF'),
  backupPasswordChange('BACKUP_PASSWORD_CHANGE'),

  /// An activation code accepted (phase 5b): which license, for which shop.
  licenseActivate('LICENSE_ACTIVATE'),

  /// Written by the version-7 migration when it found the same barcode on
  /// several products and cleared it on all but one (MigrationV7).
  barcodeDedup('BARCODE_DEDUP'),

  /// Written once by app 1.4.1 (by migration 14, or at the first start on
  /// a database that was at 14 already) when it cleared links that pointed
  /// at no row or at a wrong one — an old log line whose product or batch
  /// of cards was deleted, and whose number a later one took: how many
  /// links, of which kind (`SoftLinkRepair`).
  linkRepair('LINK_REPAIR'),

  /// An invoice voided (phase 7): its number, total and reason, what was
  /// reversed on the customer's account and what became of its card codes.
  invoiceVoid('INVOICE_VOID'),

  /// A return saved: the invoice, the return number, the refund and how it
  /// was given back.
  invoiceReturn('INVOICE_RETURN'),

  /// The "void invoices up to N days old" setting was changed.
  voidAgeLimit('VOID_AGE_LIMIT'),

  /// "PIN to open settings, archive and statistics" turned on or off.
  adminLockOn('ADMIN_LOCK_ON'),
  adminLockOff('ADMIN_LOCK_OFF'),

  /// The payment QR printed on the papers — where customers send money —
  /// chosen or replaced (its text, shortened, or "image"), removed, turned
  /// on or off, and the lines above and under it changed.
  paymentQrSet('PAYMENT_QR_SET'),
  paymentQrRemove('PAYMENT_QR_REMOVE'),
  paymentQrOn('PAYMENT_QR_ON'),
  paymentQrOff('PAYMENT_QR_OFF'),
  paymentQrText('PAYMENT_QR_TEXT'),

  /// A customer's SPECIAL price for a product (or one of its packages) set
  /// or changed, and removed (wholesale, version 1.1.0): the customer, the
  /// product, the old and the new price.
  customerPriceSet('CUSTOMER_PRICE_SET'),
  customerPriceRemove('CUSTOMER_PRICE_REMOVE'),

  /// A price level renamed, switched on or off, or given another rule
  /// (wholesale, version 1.1.0): the level as it now is, and what it was.
  priceLevelChange('PRICE_LEVEL_CHANGE'),

  /// Products with the same name under two spellings merged into one
  /// (Products → Merge duplicates): the kept product, the ones deactivated.
  productMerge('PRODUCT_MERGE'),

  /// The legal footer line of the papers ("not a fiscal document") turned
  /// on or off, or rewritten (app 1.1.1, Settings → Invoice → Legal & tax).
  legalFooterChange('LEGAL_FOOTER_CHANGE'),

  /// Many saved COSTS changed by one percentage (app 1.2.0), and its undo.
  costBulkChange('COST_BULK_CHANGE'),
  costBulkUndo('COST_BULK_UNDO'),

  /// An expense edited or deleted (app 1.2.0): its category, its amount in
  /// the base currency — and, for an edit, what the amount was.
  expenseEdit('EXPENSE_EDIT'),
  expenseDelete('EXPENSE_DELETE'),

  /// A year (or a date range) of invoices exported to an archive file and
  /// removed from the database: the period, how many invoices, the file.
  archiveYear('ARCHIVE_YEAR'),

  /// The daily summary notification (sales, profit, cash) turned on or off.
  dailySummaryOn('DAILY_SUMMARY_ON'),
  dailySummaryOff('DAILY_SUMMARY_OFF'),

  // ---- Users & permissions (app 1.3.0) ----------------------------------
  /// A user added (the first one is the Owner), edited (name, role, colour),
  /// given a new PIN by someone who manages users, switched off or on, and
  /// removed from the lists.
  userCreate('USER_CREATE'),
  userUpdate('USER_UPDATE'),
  userPinSet('USER_PIN_SET'),
  userDeactivate('USER_DEACTIVATE'),
  userActivate('USER_ACTIVATE'),
  userRemove('USER_REMOVE'),

  /// A PHONE THAT HAD LEFT ITS SHOP was made a shop of its own (app 1.4.5,
  /// "Reset users and PIN"): every user but the Owner taken off the lists
  /// and the shop's PIN removed in one step, after a full backup — how many
  /// users, whether there was a PIN, the backup's file.
  usersPinReset('USERS_PIN_RESET'),

  /// A role added, renamed, removed, or given other permissions: what was
  /// switched on and off, and the discount limit.
  roleChange('ROLE_CHANGE'),

  /// "Ask a manager": someone without a permission did the action once on
  /// the PIN of someone who has it — both names and the permission.
  managerOverride('MANAGER_OVERRIDE'),

  // ---- Shifts & the cash drawer (app 1.3.0) -----------------------------
  /// A shift opened (the float per currency) and closed (expected, counted
  /// and over/short per currency).
  shiftOpen('SHIFT_OPEN'),
  shiftClose('SHIFT_CLOSE'),

  /// Cash put into or taken out of the drawer during a shift, with its
  /// reason; and a correction of a CLOSED shift.
  cashIn('CASH_IN'),
  cashOut('CASH_OUT'),
  shiftAdjustment('SHIFT_ADJUSTMENT'),

  /// "Use shifts" and the shift settings (blind close, selling without a
  /// shift) changed.
  shiftSettings('SHIFT_SETTINGS'),

  /// This device's name or number prefix changed.
  deviceIdentity('DEVICE_IDENTITY'),

  /// THE DEVICES OF THE SHOP (app 1.4.0): this device became the shop's
  /// main device (or stopped being it), a device was added, a device was
  /// removed, this device joined a shop, this device left it.
  deviceHub('DEVICE_HUB'),
  devicePair('DEVICE_PAIR'),
  deviceRevoke('DEVICE_REVOKE'),
  deviceJoin('DEVICE_JOIN'),
  deviceLeave('DEVICE_LEAVE'),

  /// WHAT THE MAIN DEVICE DECIDED WHEN ANOTHER DEVICE'S WORK ARRIVED (app
  /// 1.4.1): two devices changed the same thing and one change lost; a
  /// barcode or code that was already taken was left out; a row was not
  /// kept because what it belonged to had been deleted here; a sale on
  /// credit made on another device took a customer past the limit.
  syncConflict('SYNC_CONFLICT'),
  syncDuplicate('SYNC_DUPLICATE'),
  syncDropped('SYNC_DROPPED'),
  syncOverLimit('SYNC_OVER_LIMIT'),

  /// ON A DEVICE OF A SHOP (app 1.4.1): the owner let it go on selling
  /// although the main device had not been seen for too long; the
  /// automatic backup was handed over to the main device; the device left
  /// the shop, or was removed, with work that had not been uploaded.
  hubAbsenceExtend('HUB_ABSENCE_EXTEND'),
  backupHandover('BACKUP_HANDOVER'),
  deviceUnsentLost('DEVICE_UNSENT_LOST'),

  /// CARD CODES ON SEVERAL DEVICES (app 1.4.2): the main device handed a
  /// device codes to sell, a device gave unsold codes back, the owner took
  /// a device's cards back (or gives it cards again); a device was removed
  /// while it held codes — they are frozen —, and what the owner decided
  /// about them (released to the main device, or kept frozen); a removed
  /// device came back and said what it had sold; a code turned out to have
  /// been sold on two devices.
  codeLease('CODE_LEASE'),
  codeLeaseReturn('CODE_LEASE_RETURN'),
  codeLeaseRecall('CODE_LEASE_RECALL'),
  codeLeaseFrozen('CODE_LEASE_FROZEN'),
  codeLeaseRelease('CODE_LEASE_RELEASE'),
  codeLeaseKeep('CODE_LEASE_KEEP'),
  codeLateSale('CODE_LATE_SALE'),
  codeSoldTwice('CODE_SOLD_TWICE'),

  /// MORE OF WHAT THE MAIN DEVICE DECIDED (app 1.4.2): a device deleted a
  /// product that had been sold elsewhere — it was switched off instead; a
  /// device sold a product the main device had deleted — the sale stands
  /// without it; and what the owner answered to a line of the review list.
  syncProductKept('SYNC_PRODUCT_KEPT'),
  syncSoldDeleted('SYNC_SOLD_DELETED'),
  reviewDecision('REVIEW_DECISION'),

  /// A REMOVED DEVICE CAME BACK (app 1.4.3): one line per document it handed
  /// in (a sale, a return, a void, a payment, a ledger entry, an expense, a
  /// shift, a card sale) — each is on the owner's review list —, and one
  /// line when it had handed in everything and was retired for good.
  syncHandedIn('SYNC_HANDED_IN'),
  deviceHandIn('DEVICE_HAND_IN'),

  /// CUSTOMERS ACROSS DEVICES (app 1.4.3): two devices made the same
  /// customer while apart (on the review list); the owner merged two
  /// customers into one, or took a merge back.
  syncCustomerTwin('SYNC_CUSTOMER_TWIN'),
  customerMerge('CUSTOMER_MERGE'),
  customerMergeUndo('CUSTOMER_MERGE_UNDO'),

  /// Two devices renewed the same account while apart: both sales stand,
  /// the account was extended twice (on the review list).
  syncDoubleRenewal('SYNC_DOUBLE_RENEWAL'),

  /// A product that had been deleted was made again: the sales that had
  /// lost their link to it point at it again.
  productRelinked('PRODUCT_RELINKED'),

  /// The owner handed a device a number of cards by hand.
  codeLeaseHand('CODE_LEASE_HAND'),

  /// THE MAIN DEVICE CHANGES (app 1.4.3): it was moved to another device,
  /// a device was made the main device because the old one is gone, a
  /// device was replaced by a new phone, a device compared everything it
  /// holds with the main device after such a change, the key of the old
  /// main device's card codes was brought in from a backup, the main
  /// device was restored from a backup while other devices are in the shop.
  hubMove('HUB_MOVE'),
  hubPromote('HUB_PROMOTE'),
  deviceReplace('DEVICE_REPLACE'),

  /// A device was made a distributor's phone, or an ordinary one again (app
  /// 2.0.7): what it holds of the shop's books changes.
  deviceField('DEVICE_FIELD'),
  syncReconcile('SYNC_RECONCILE'),
  codeKeyImport('CODE_KEY_IMPORT'),
  hubRestore('HUB_RESTORE'),

  /// The unsold cards of an old main device whose key is lost were written
  /// off (app 1.4.3).
  codeWriteOff('CODE_WRITE_OFF'),

  /// A sale dated inside a year that was already archived arrived from a
  /// device (on the review list).
  syncLateSale('SYNC_LATE_SALE'),

  /// A replaced old main device handed in the delete of an invoice the
  /// main device keeps (app 1.4.4; on the review list, with the returns
  /// that went with the delete there).
  syncDeleteKept('SYNC_DELETE_KEPT'),

  /// A payment that arrived from a device took a customer past what they
  /// owed, and whoever took it did not know (app 1.4.6): two devices had
  /// taken the same debt while they were apart (on the review list).
  syncOverpaid('SYNC_OVERPAID'),

  // ---- Stock (app 2.0.0) --------------------------------------------------
  /// Goods written off (damaged, expired, own use, theft): the product, how
  /// many, why; and a write-off that was cancelled.
  stockWriteOff('STOCK_WRITE_OFF'),
  stockWriteOffCancel('STOCK_WRITE_OFF_CANCEL'),

  /// Inventory switched on or off, what a place does about selling below
  /// zero, whether the other devices count.
  stockSettings('STOCK_SETTINGS'),

  /// "Everything that was not counted is 0": how many products.
  stockRestZero('STOCK_REST_ZERO'),

  /// More sold than there was, where the shop forbids it, on a manager's
  /// yes.
  stockBelowZero('STOCK_BELOW_ZERO'),

  /// Two devices sold the last piece where selling below zero is forbidden:
  /// both sales stand (on the review list).
  syncOversold('SYNC_OVERSOLD'),

  /// A device sold or counted a product in a unit it does not have any more
  /// (on the review list: count it again).
  syncCountAgain('SYNC_COUNT_AGAIN'),

  // ---- Purchases and suppliers (app 2.0.1) ---------------------------------
  /// A purchase voided (also as the first half of a correction): its number,
  /// supplier, total and why; goods sent back to the supplier.
  purchaseVoid('PURCHASE_VOID'),

  /// "Void anyway" (app 2.0.4): a purchase of which a part never arrived,
  /// because the device that has it does not come back — voided by the owner
  /// on the main device; `device_name` is whose part is missing.
  purchaseVoidAnyway('PURCHASE_VOID_ANYWAY'),

  /// "Correct anyway" (app 2.0.5): the same, and a corrected purchase took
  /// its place.
  purchaseCorrectAnyway('PURCHASE_CORRECT_ANYWAY'),
  purchaseReturn('PURCHASE_RETURN'),

  /// An order kept as sent to a supplier (app 2.0.6): its number, how many
  /// products; and an order, or what was still open of it, cancelled.
  orderSend('ORDER_SEND'),
  orderCancel('ORDER_CANCEL'),

  /// Products and opening stock taken from an Excel file (app 2.0.6): the
  /// file, how many were made, changed, skipped and counted — ONE line for
  /// the whole file; and the undo of it.
  productImport('PRODUCT_IMPORT'),
  productImportUndo('PRODUCT_IMPORT_UNDO'),

  /// An entry of a supplier's account cancelled, a starting balance or a
  /// correction written.
  supplierReversal('SUPPLIER_REVERSAL'),
  supplierAdjustment('SUPPLIER_ADJUSTMENT'),

  /// Two suppliers merged into one, or a merge taken back (app 2.0.5): both
  /// names, what moved per currency, how many purchases.
  supplierMerge('SUPPLIER_MERGE'),
  supplierMergeUndo('SUPPLIER_MERGE_UNDO'),

  /// The cost of a product set by hand where the shop works with average
  /// costs: what it was, what it is, why.
  costSet('COST_SET'),

  /// Purchases switched on or off, "tax is part of the cost".
  purchaseSettings('PURCHASE_SETTINGS'),

  /// ON THE MAIN DEVICE, for the review list: two devices entered the same
  /// paper of a supplier; two devices added the same supplier.
  syncSameDelivery('SYNC_SAME_DELIVERY'),
  syncSameSupplier('SYNC_SAME_SUPPLIER'),

  // ---- Several locations (app 2.0.2) ----------------------------------------
  /// Several locations switched on or off; a location added, renamed,
  /// switched off or on, told to receive with or without confirmation; where
  /// a device sells from.
  stockLocation('STOCK_LOCATION'),

  /// A stocktake applied (how many products, the difference by value) or
  /// cancelled.
  stocktakeApplied('STOCKTAKE_APPLIED'),
  stocktakeCancelled('STOCKTAKE_CANCELLED'),

  /// ON THE MAIN DEVICE, for the review list: a paper about a transfer was
  /// taken back (received twice, cancelled at one end and received at the
  /// other, more than was still on the way); more was received than was
  /// sent (the sender's stock was corrected); a line counted after its
  /// stocktake was finished.
  syncTransferTwice('SYNC_TRANSFER_TWICE'),
  syncTransferExtra('SYNC_TRANSFER_EXTRA'),
  syncLateCount('SYNC_LATE_COUNT'),

  // ---- The activity log (app 2.0.4) -------------------------------------------
  /// EVERY SALE: its number, total, customer and discount; on a counter that
  /// had not reached the main device for a while, for how many minutes. Its
  /// discount and every line sold below cost have a line of their own.
  sale('SALE'),
  saleDiscount('SALE_DISCOUNT'),
  saleBelowCost('SALE_BELOW_COST'),

  /// One invoice deleted (its number, total, customer), or many at once (how
  /// many, up to which day, or by the automatic clean-up).
  invoiceDelete('INVOICE_DELETE'),

  /// One saved price or cost changed, by hand or by a sale: what it was and
  /// what it is, and of what (the product, one of its packages, a level).
  priceChange('PRICE_CHANGE'),
  costChange('COST_CHANGE'),

  /// A product or a customer added, changed (`changes`: field → what it was,
  /// what it is), switched off or on, deleted.
  productCreate('PRODUCT_CREATE'),
  productEdit('PRODUCT_EDIT'),
  productOff('PRODUCT_OFF'),
  productOn('PRODUCT_ON'),
  productDelete('PRODUCT_DELETE'),
  customerCreate('CUSTOMER_CREATE'),
  customerEdit('CUSTOMER_EDIT'),
  customerOff('CUSTOMER_OFF'),
  customerOn('CUSTOMER_ON'),

  /// A payment taken from a customer; a debt or a starting balance written
  /// down by hand.
  debtPayment('DEBT_PAYMENT'),
  debtAdd('DEBT_ADD'),

  expenseAdd('EXPENSE_ADD'),

  /// Goods counted, a stocktake begun, goods received, sent to another place,
  /// received there, called back; a supplier paid, added or changed.
  stockCount('STOCK_COUNT'),
  stocktakeOpen('STOCKTAKE_OPEN'),
  purchaseReceive('PURCHASE_RECEIVE'),
  transferSend('TRANSFER_SEND'),
  transferReceive('TRANSFER_RECEIVE'),
  transferCancel('TRANSFER_CANCEL'),
  supplierPayment('SUPPLIER_PAYMENT'),
  supplierSave('SUPPLIER_SAVE'),

  /// Who signed in and out, and every wrong PIN: whose, and which one in a
  /// row. Never what was typed.
  signIn('SIGN_IN'),
  signOut('SIGN_OUT'),
  pinFailed('PIN_FAILED'),

  /// A setting that has no action of its own: which, what it was, what it is.
  settingChange('SETTING_CHANGE'),

  /// An exchange rate; a currency added, changed, switched on or off.
  rateChange('RATE_CHANGE'),
  currencyChange('CURRENCY_CHANGE'),

  // ---- The cash drawer (app 2.0.5) ----------------------------------------
  /// The drawer was opened by the app: with a sale (`invoice_no`) or by hand
  /// (`by_hand`), on which device and by whom.
  drawerOpen('DRAWER_OPEN'),

  // ---- Vans (app 2.0.7) -----------------------------------------------------
  /// The day of a van ended: how many products went back to the shop, were
  /// damaged, were missing.
  vanDayEnd('VAN_DAY_END');

  const AuditAction(this.db);

  final String db;

  static AuditAction? fromDb(String value) {
    for (final action in values) {
      if (action.db == value) return action;
    }
    return null;
  }
}
