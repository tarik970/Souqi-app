import 'voucher.dart';

/// THE TYPES the activity log is narrowed to (app 2.0.4) — a shop owner's
/// words, not the log's: every [AuditAction] is in at least one (a test keeps
/// it so), and [deletes] crosses all of them.
enum ActivityKind {
  sales,
  voids,
  discounts,
  prices,
  products,
  customers,
  debts,
  cash,
  stock,
  purchases,
  cards,
  deletes,
  signIns,
  users,
  settings,
  devices,
  backups;

  Set<AuditAction> get actions => _actions[this]!;

  static const Map<ActivityKind, Set<AuditAction>> _actions = {
    sales: {
      AuditAction.sale,
      AuditAction.saleDiscount,
      AuditAction.saleBelowCost,
      AuditAction.creditLimitOverride,
      AuditAction.invoiceReprint,
      AuditAction.syncLateSale,
      AuditAction.syncDuplicate,
      AuditAction.managerOverride,
    },
    voids: {
      AuditAction.invoiceVoid,
      AuditAction.invoiceReturn,
      AuditAction.debtReversal,
      AuditAction.purchaseVoid,
      AuditAction.purchaseVoidAnyway,
      AuditAction.purchaseCorrectAnyway,
      AuditAction.purchaseReturn,
      AuditAction.orderCancel,
      AuditAction.supplierReversal,
      AuditAction.stockWriteOffCancel,
      AuditAction.transferCancel,
      AuditAction.stocktakeCancelled,
    },
    discounts: {AuditAction.saleDiscount, AuditAction.saleBelowCost},
    prices: {
      AuditAction.priceChange,
      AuditAction.costChange,
      AuditAction.priceBulkChange,
      AuditAction.priceBulkUndo,
      AuditAction.costBulkChange,
      AuditAction.costBulkUndo,
      AuditAction.costSet,
      AuditAction.customerPriceSet,
      AuditAction.customerPriceRemove,
      AuditAction.priceLevelChange,
      AuditAction.rateChange,
      AuditAction.currencyChange,
    },
    products: {
      AuditAction.productCreate,
      AuditAction.productEdit,
      AuditAction.productOff,
      AuditAction.productOn,
      AuditAction.productDelete,
      AuditAction.productMerge,
      AuditAction.productImport,
      AuditAction.productImportUndo,
      AuditAction.productRelinked,
      AuditAction.barcodeDedup,
      AuditAction.syncProductKept,
      AuditAction.syncSoldDeleted,
    },
    customers: {
      AuditAction.customerCreate,
      AuditAction.customerEdit,
      AuditAction.customerOff,
      AuditAction.customerOn,
      AuditAction.customerMerge,
      AuditAction.customerMergeUndo,
      AuditAction.customerPriceSet,
      AuditAction.customerPriceRemove,
      AuditAction.syncCustomerTwin,
      AuditAction.syncDoubleRenewal,
    },
    debts: {
      AuditAction.debtPayment,
      AuditAction.debtAdd,
      AuditAction.debtReversal,
      AuditAction.debtAdjustment,
      AuditAction.creditLimitOverride,
      AuditAction.syncOverLimit,
      AuditAction.syncOverpaid,
      AuditAction.debtReportOn,
      AuditAction.debtReportOff,
      AuditAction.debtReportFolder,
    },
    cash: {
      AuditAction.shiftOpen,
      AuditAction.shiftClose,
      AuditAction.cashIn,
      AuditAction.cashOut,
      AuditAction.drawerOpen,
      AuditAction.shiftAdjustment,
      AuditAction.shiftSettings,
      AuditAction.expenseAdd,
      AuditAction.expenseEdit,
      AuditAction.expenseDelete,
    },
    stock: {
      AuditAction.stockCount,
      AuditAction.stockWriteOff,
      AuditAction.stockWriteOffCancel,
      AuditAction.stockSettings,
      AuditAction.stockRestZero,
      AuditAction.stockBelowZero,
      AuditAction.syncOversold,
      AuditAction.syncCountAgain,
      AuditAction.stockLocation,
      AuditAction.stocktakeOpen,
      AuditAction.stocktakeApplied,
      AuditAction.stocktakeCancelled,
      AuditAction.transferSend,
      AuditAction.transferReceive,
      AuditAction.transferCancel,
      AuditAction.vanDayEnd,
      AuditAction.syncTransferTwice,
      AuditAction.syncTransferExtra,
      AuditAction.syncLateCount,
    },
    purchases: {
      AuditAction.purchaseReceive,
      AuditAction.purchaseVoid,
      AuditAction.purchaseVoidAnyway,
      AuditAction.purchaseCorrectAnyway,
      AuditAction.purchaseReturn,
      AuditAction.orderSend,
      AuditAction.orderCancel,
      AuditAction.supplierPayment,
      AuditAction.supplierSave,
      AuditAction.supplierReversal,
      AuditAction.supplierAdjustment,
      AuditAction.supplierMerge,
      AuditAction.supplierMergeUndo,
      AuditAction.costSet,
      AuditAction.purchaseSettings,
      AuditAction.syncSameDelivery,
      AuditAction.syncSameSupplier,
    },
    cards: {
      AuditAction.codeImport,
      AuditAction.codeReveal,
      AuditAction.codeLookup,
      AuditAction.codeVoid,
      AuditAction.codeRestore,
      AuditAction.codeExport,
      AuditAction.codeExpiryChange,
      AuditAction.batchDelete,
      AuditAction.codeLease,
      AuditAction.codeLeaseReturn,
      AuditAction.codeLeaseRecall,
      AuditAction.codeLeaseFrozen,
      AuditAction.codeLeaseRelease,
      AuditAction.codeLeaseKeep,
      AuditAction.codeLeaseHand,
      AuditAction.codeLateSale,
      AuditAction.codeSoldTwice,
      AuditAction.codeKeyImport,
      AuditAction.codeWriteOff,
    },
    deletes: {
      AuditAction.invoiceDelete,
      AuditAction.productDelete,
      AuditAction.batchDelete,
      AuditAction.expenseDelete,
      AuditAction.customerOff,
      AuditAction.productOff,
      AuditAction.userRemove,
      AuditAction.archiveYear,
      AuditAction.customerPriceRemove,
      AuditAction.paymentQrRemove,
      AuditAction.syncDeleteKept,
      AuditAction.linkRepair,
    },
    signIns: {
      AuditAction.signIn,
      AuditAction.signOut,
      AuditAction.pinFailed,
      AuditAction.pinSet,
      AuditAction.pinChange,
      AuditAction.pinRemove,
      AuditAction.recoveryCodeCreate,
      AuditAction.pinRecover,
      AuditAction.pinResetSigned,
      AuditAction.userPinSet,
      AuditAction.usersPinReset,
      AuditAction.adminLockOn,
      AuditAction.adminLockOff,
    },
    users: {
      AuditAction.userCreate,
      AuditAction.userUpdate,
      AuditAction.userPinSet,
      AuditAction.userDeactivate,
      AuditAction.userActivate,
      AuditAction.userRemove,
      AuditAction.usersPinReset,
      AuditAction.roleChange,
      AuditAction.managerOverride,
    },
    settings: {
      AuditAction.settingChange,
      AuditAction.voidAgeLimit,
      AuditAction.paymentQrSet,
      AuditAction.paymentQrRemove,
      AuditAction.paymentQrOn,
      AuditAction.paymentQrOff,
      AuditAction.paymentQrText,
      AuditAction.legalFooterChange,
      AuditAction.dailySummaryOn,
      AuditAction.dailySummaryOff,
      AuditAction.debtReportOn,
      AuditAction.debtReportOff,
      AuditAction.debtReportFolder,
      AuditAction.shiftSettings,
      AuditAction.stockSettings,
      AuditAction.purchaseSettings,
      AuditAction.stockLocation,
      AuditAction.priceLevelChange,
      AuditAction.rateChange,
      AuditAction.currencyChange,
      AuditAction.licenseActivate,
    },
    devices: {
      AuditAction.deviceIdentity,
      AuditAction.deviceHub,
      AuditAction.devicePair,
      AuditAction.deviceRevoke,
      AuditAction.deviceJoin,
      AuditAction.deviceLeave,
      AuditAction.deviceUnsentLost,
      AuditAction.deviceHandIn,
      AuditAction.deviceReplace,
      AuditAction.deviceField,
      AuditAction.hubAbsenceExtend,
      AuditAction.hubMove,
      AuditAction.hubPromote,
      AuditAction.syncConflict,
      AuditAction.syncDuplicate,
      AuditAction.syncDropped,
      AuditAction.syncHandedIn,
      AuditAction.syncReconcile,
      AuditAction.syncDeleteKept,
      AuditAction.reviewDecision,
    },
    backups: {
      AuditAction.backupCreate,
      AuditAction.backupRestore,
      AuditAction.backupAutoOn,
      AuditAction.backupAutoOff,
      AuditAction.backupPasswordChange,
      AuditAction.backupHandover,
      AuditAction.hubRestore,
      AuditAction.archiveYear,
    },
  };
}

/// WHICH LINES of the activity log: everything that is set must hold.
class ActivityFilter {
  const ActivityFilter({
    this.from,
    this.to,
    this.kind,
    this.actions = const {},
    this.userId,
    this.deviceNo,
    this.productId,
    this.customerId,
    this.minAmount,
    this.maxAmount,
    this.text = '',
  });

  static const ActivityFilter none = ActivityFilter();

  /// Inclusive.
  final DateTime? from;

  /// Exclusive.
  final DateTime? to;

  final ActivityKind? kind;

  /// Exactly these (an alert opens the lines it is about); empty = [kind]
  /// decides.
  final Set<AuditAction> actions;

  final int? userId;
  final int? deviceNo;
  final int? productId;
  final int? customerId;

  /// The amount of a line without its sign (a shortage of 5,000 is an amount
  /// of 5,000), in base minor units; both inclusive.
  final int? minAmount;
  final int? maxAmount;

  /// What was typed.
  final String text;

  /// The stored names of the actions to show; null = all.
  Set<String>? get wanted {
    final set = actions.isNotEmpty ? actions : kind?.actions;
    return set == null ? null : {for (final action in set) action.db};
  }

  /// How many choices are made beside the text and the dates.
  int get chosen => [
        kind ?? (actions.isEmpty ? null : actions),
        userId,
        deviceNo,
        productId,
        customerId,
        minAmount ?? maxAmount,
      ].nonNulls.length;

  bool get isNone => chosen == 0 && from == null && to == null && text.isEmpty;

  ActivityFilter copyWith({
    DateTime? Function()? from,
    DateTime? Function()? to,
    ActivityKind? Function()? kind,
    int? Function()? userId,
    int? Function()? deviceNo,
    int? Function()? productId,
    int? Function()? customerId,
    int? Function()? minAmount,
    int? Function()? maxAmount,
    String? text,
  }) =>
      ActivityFilter(
        from: from == null ? this.from : from(),
        to: to == null ? this.to : to(),
        kind: kind == null ? this.kind : kind(),
        // Another type is another question than the alert's.
        actions: kind == null ? actions : const {},
        userId: userId == null ? this.userId : userId(),
        deviceNo: deviceNo == null ? this.deviceNo : deviceNo(),
        productId: productId == null ? this.productId : productId(),
        customerId: customerId == null ? this.customerId : customerId(),
        minAmount: minAmount == null ? this.minAmount : minAmount(),
        maxAmount: maxAmount == null ? this.maxAmount : maxAmount(),
        text: text ?? this.text,
      );

  @override
  bool operator ==(Object other) =>
      other is ActivityFilter &&
      other.from == from &&
      other.to == to &&
      other.kind == kind &&
      other.actions.length == actions.length &&
      other.actions.containsAll(actions) &&
      other.userId == userId &&
      other.deviceNo == deviceNo &&
      other.productId == productId &&
      other.customerId == customerId &&
      other.minAmount == minAmount &&
      other.maxAmount == maxAmount &&
      other.text == text;

  @override
  int get hashCode => Object.hash(from, to, kind, actions.length, userId,
      deviceNo, productId, customerId, minAmount, maxAmount, text);
}

/// The last line of a page: the next one starts below it.
typedef ActivityCursor = ({int at, int id});

class ActivityPage {
  const ActivityPage({required this.entries, this.next});

  static const ActivityPage empty = ActivityPage(entries: []);

  /// Newest first.
  final List<AuditEntry> entries;

  /// Null: there is nothing below.
  final ActivityCursor? next;
}

/// What an alert is about.
enum ActivityAlertKind {
  voids,
  discount,
  belowCost,
  shortage,
  priceBack,
  offline,
  pinFailed,
}

/// ONE THING THE OWNER SHOULD LOOK AT: worked out of the log, never stored.
class ActivityAlert {
  const ActivityAlert({
    required this.kind,
    required this.day,
    required this.newestId,
    required this.at,
    this.count = 1,
    this.userId,
    this.userName,
    this.deviceNo = 0,
    this.deviceName,
    this.amountMinor,
    this.basisPoints,
    this.minutes,
    this.productId,
    this.productName,
  });

  final ActivityAlertKind kind;

  /// The local day it is of.
  final DateTime day;

  /// The newest of its lines: "seen" is a line of the log.
  final int newestId;
  final DateTime at;

  /// How many voids, discounts, sales, wrong PINs.
  final int count;
  final int? userId;
  final String? userName;
  final int deviceNo;

  /// Null in a shop with one device.
  final String? deviceName;

  /// What was missing, what was given away (base minor units, above 0).
  final int? amountMinor;

  /// The largest discount.
  final int? basisPoints;
  final int? minutes;
  final int? productId;
  final String? productName;

  /// The lines it is about.
  ActivityFilter get filter => ActivityFilter(
        from: day,
        to: DateTime(day.year, day.month, day.day + 1),
        actions: switch (kind) {
          ActivityAlertKind.voids => const {AuditAction.invoiceVoid},
          ActivityAlertKind.discount => const {AuditAction.saleDiscount},
          ActivityAlertKind.belowCost => const {AuditAction.saleBelowCost},
          ActivityAlertKind.shortage => const {AuditAction.shiftClose},
          ActivityAlertKind.priceBack => const {AuditAction.priceChange},
          ActivityAlertKind.offline => const {AuditAction.sale},
          ActivityAlertKind.pinFailed => const {AuditAction.pinFailed},
        },
        userId: kind == ActivityAlertKind.priceBack ? null : userId,
        deviceNo: deviceName == null ? null : deviceNo,
        productId: productId,
      );
}
