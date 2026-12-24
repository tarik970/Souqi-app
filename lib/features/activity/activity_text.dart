import 'package:material_ui/material_ui.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/format/document_number.dart';
import '../../core/format/region_format.dart';
import '../../core/l10n/languages.dart';
import '../../core/money/exchange.dart' show RateFraction;
import '../../core/money/money_format.dart';
import '../../core/utils/bidi.dart';
import '../../core/utils/voucher_format.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/invoice_settings.dart' show DrawerOpening;
import '../../domain/models/product.dart';
import '../../domain/models/transfer.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../currencies/rate_text.dart';
import '../customers/customer_merge_text.dart';
import '../expenses/expense_text.dart';
import '../invoice/drawer_text.dart';
import '../purchases/purchase_providers.dart' show AnyMoney;
import '../purchases/purchase_text.dart';
import '../stock/stock_text.dart';
import '../sync/hand_in_review.dart';
import '../sync/hub_change_widgets.dart' show hubmAuditFacts;
import '../year_archive/archive_sync_widgets.dart' show archAuditFacts;
import '../security/audit_user_facts.dart';

/// THE WORDS OF THE ACTIVITY LOG: what an action is called, its picture, and
/// — [ActivityText] — what its line says, on the screen and in an exported
/// file alike.

/// The words for one logged action.
String auditActionLabel(AppLocalizations l10n, String action) =>
    switch (AuditAction.fromDb(action)) {
      AuditAction.codeImport => l10n.auditCodeImport,
      AuditAction.codeReveal => l10n.auditCodeReveal,
      AuditAction.codeLookup => l10n.auditCodeLookup,
      AuditAction.codeVoid => l10n.auditCodeVoid,
      AuditAction.codeRestore => l10n.auditCodeRestore,
      AuditAction.codeExport => l10n.auditCodeExport,
      AuditAction.codeExpiryChange => l10n.auditCodeExpiryChange,
      AuditAction.batchDelete => l10n.auditBatchDelete,
      AuditAction.invoiceReprint => l10n.auditInvoiceReprint,
      AuditAction.pinSet => l10n.auditPinSet,
      AuditAction.pinChange => l10n.auditPinChange,
      AuditAction.pinRemove => l10n.auditPinRemove,
      AuditAction.recoveryCodeCreate => l10n.auditRecoveryCodeCreate,
      AuditAction.pinRecover => l10n.auditPinRecover,
      AuditAction.pinResetSigned => l10n.auditPinResetSigned,
      AuditAction.debtReversal => l10n.auditDebtReversal,
      AuditAction.debtAdjustment => l10n.auditDebtAdjustment,
      AuditAction.creditLimitOverride => l10n.auditCreditLimitOverride,
      AuditAction.debtReportOn => l10n.auditDebtReportOn,
      AuditAction.debtReportOff => l10n.auditDebtReportOff,
      AuditAction.debtReportFolder => l10n.auditDebtReportFolder,
      AuditAction.priceBulkChange => l10n.auditPriceBulkChange,
      AuditAction.priceBulkUndo => l10n.auditPriceBulkUndo,
      AuditAction.backupCreate => l10n.auditBackupCreate,
      AuditAction.backupRestore => l10n.auditBackupRestore,
      AuditAction.backupAutoOn => l10n.auditBackupAutoOn,
      AuditAction.backupAutoOff => l10n.auditBackupAutoOff,
      AuditAction.backupPasswordChange => l10n.auditBackupPasswordChange,
      AuditAction.licenseActivate => l10n.auditLicenseActivate,
      AuditAction.barcodeDedup => l10n.auditBarcodeDedup,
      AuditAction.linkRepair => l10n.auditLinkRepair,
      AuditAction.invoiceVoid => l10n.auditInvoiceVoid,
      AuditAction.invoiceReturn => l10n.auditInvoiceReturn,
      AuditAction.voidAgeLimit => l10n.auditVoidAgeLimit,
      AuditAction.adminLockOn => l10n.auditAdminLockOn,
      AuditAction.adminLockOff => l10n.auditAdminLockOff,
      AuditAction.paymentQrSet => l10n.auditPaymentQrSet,
      AuditAction.paymentQrRemove => l10n.auditPaymentQrRemove,
      AuditAction.paymentQrOn => l10n.auditPaymentQrOn,
      AuditAction.paymentQrOff => l10n.auditPaymentQrOff,
      AuditAction.paymentQrText => l10n.auditPaymentQrText,
      AuditAction.customerPriceSet => l10n.specialPriceAuditSet,
      AuditAction.customerPriceRemove => l10n.specialPriceAuditRemove,
      AuditAction.priceLevelChange => l10n.priceLevelAuditChange,
      AuditAction.productMerge => l10n.auditProductMerge,
      AuditAction.legalFooterChange => l10n.auditLegalFooterChange,
      AuditAction.costBulkChange => l10n.auditCostBulkChange,
      AuditAction.costBulkUndo => l10n.auditCostBulkUndo,
      AuditAction.expenseEdit => l10n.auditExpenseEdit,
      AuditAction.expenseDelete => l10n.auditExpenseDelete,
      AuditAction.archiveYear => l10n.auditArchiveYear,
      AuditAction.dailySummaryOn => l10n.auditDailySummaryOn,
      AuditAction.dailySummaryOff => l10n.auditDailySummaryOff,
      AuditAction.userCreate => l10n.auditUserCreate,
      AuditAction.userUpdate => l10n.auditUserUpdate,
      AuditAction.userPinSet => l10n.auditUserPinSet,
      AuditAction.userDeactivate => l10n.auditUserDeactivate,
      AuditAction.userActivate => l10n.auditUserActivate,
      AuditAction.userRemove => l10n.auditUserRemove,
      AuditAction.usersPinReset => l10n.sfxAuditUsersPinReset,
      AuditAction.roleChange => l10n.auditRoleChange,
      AuditAction.managerOverride => l10n.auditManagerOverride,
      AuditAction.shiftOpen => l10n.auditShiftOpen,
      AuditAction.shiftClose => l10n.auditShiftClose,
      AuditAction.cashIn => l10n.auditCashIn,
      AuditAction.cashOut => l10n.auditCashOut,
      AuditAction.shiftAdjustment => l10n.auditShiftAdjustment,
      AuditAction.shiftSettings => l10n.auditShiftSettings,
      AuditAction.deviceIdentity => l10n.auditDeviceIdentity,
      AuditAction.deviceHub => l10n.auditDeviceHub,
      AuditAction.devicePair => l10n.auditDevicePair,
      AuditAction.deviceRevoke => l10n.auditDeviceRevoke,
      AuditAction.deviceJoin => l10n.auditDeviceJoin,
      AuditAction.deviceLeave => l10n.auditDeviceLeave,
      AuditAction.syncConflict => l10n.auditSyncConflict,
      AuditAction.syncDuplicate => l10n.auditSyncDuplicate,
      AuditAction.syncDropped => l10n.auditSyncDropped,
      AuditAction.syncOverLimit => l10n.auditSyncOverLimit,
      AuditAction.hubAbsenceExtend => l10n.auditHubAbsenceExtend,
      AuditAction.backupHandover => l10n.auditBackupHandover,
      AuditAction.deviceUnsentLost => l10n.auditDeviceUnsentLost,
      AuditAction.codeLease => l10n.auditCodeLease,
      AuditAction.codeLeaseReturn => l10n.auditCodeLeaseReturn,
      AuditAction.codeLeaseRecall => l10n.auditCodeLeaseRecall,
      AuditAction.codeLeaseFrozen => l10n.auditCodeLeaseFrozen,
      AuditAction.codeLeaseRelease => l10n.auditCodeLeaseRelease,
      AuditAction.codeLeaseKeep => l10n.auditCodeLeaseKeep,
      AuditAction.codeLeaseHand => l10n.prodAuditHand,
      AuditAction.productRelinked => l10n.prodAuditRelinked,
      AuditAction.codeLateSale => l10n.auditCodeLateSale,
      AuditAction.codeSoldTwice => l10n.auditCodeSoldTwice,
      AuditAction.syncProductKept => l10n.auditSyncProductKept,
      AuditAction.syncSoldDeleted => l10n.auditSyncSoldDeleted,
      AuditAction.syncCustomerTwin => l10n.custAuditTwin,
      AuditAction.customerMerge => l10n.custAuditMerge,
      AuditAction.customerMergeUndo => l10n.custAuditMergeUndo,
      AuditAction.syncDoubleRenewal => l10n.custAuditDoubleRenewal,
      AuditAction.syncHandedIn => l10n.handinAuditHandedIn,
      AuditAction.deviceHandIn => l10n.handinAuditDeviceHandIn,
      AuditAction.syncReconcile => l10n.reconAuditReconcile,
      AuditAction.hubMove => l10n.auditHubMove,
      AuditAction.hubPromote => l10n.auditHubPromote,
      AuditAction.deviceReplace => l10n.auditDeviceReplace,
      AuditAction.deviceField => l10n.auditDeviceField,
      AuditAction.codeKeyImport => l10n.auditCodeKeyImport,
      AuditAction.hubRestore => l10n.auditHubRestore,
      AuditAction.codeWriteOff => l10n.auditCodeWriteOff,
      AuditAction.syncLateSale => l10n.auditSyncLateSale,
      AuditAction.syncDeleteKept => l10n.hubrAuditDeleteKept,
      AuditAction.syncOverpaid => l10n.fixAuditOverpaid,
      AuditAction.reviewDecision => l10n.auditReviewDecision,
      AuditAction.stockWriteOff => l10n.stkAuditWriteOff,
      AuditAction.stockWriteOffCancel => l10n.stkAuditWriteOffCancel,
      AuditAction.stockSettings => l10n.stkAuditSettings,
      AuditAction.stockRestZero => l10n.stkAuditRestZero,
      AuditAction.stockBelowZero => l10n.stkAuditBelowZero,
      AuditAction.syncOversold => l10n.stkAuditOversold,
      AuditAction.syncCountAgain => l10n.stkAuditCountAgain,
      AuditAction.purchaseVoid => l10n.purAuditVoid,
      AuditAction.purchaseVoidAnyway => l10n.purAuditVoidAnyway,
      AuditAction.purchaseCorrectAnyway => l10n.purAuditCorrectAnyway,
      AuditAction.purchaseReturn => l10n.purAuditReturn,
      AuditAction.supplierReversal => l10n.purAuditReversal,
      AuditAction.supplierAdjustment => l10n.purAuditAdjustment,
      AuditAction.supplierMerge => l10n.purAuditMerge,
      AuditAction.supplierMergeUndo => l10n.purAuditMergeUndo,
      AuditAction.costSet => l10n.purAuditCostSet,
      AuditAction.purchaseSettings => l10n.purAuditSettings,
      AuditAction.syncSameDelivery => l10n.purAuditSameDelivery,
      AuditAction.syncSameSupplier => l10n.purAuditSameSupplier,
      AuditAction.stockLocation => l10n.locAuditPlaces,
      AuditAction.stocktakeApplied => l10n.locAuditStocktakeApplied,
      AuditAction.stocktakeCancelled => l10n.locAuditStocktakeCancelled,
      AuditAction.syncTransferTwice => l10n.locAuditTransferTwice,
      AuditAction.syncTransferExtra => l10n.locAuditTransferExtra,
      AuditAction.syncLateCount => l10n.locAuditLateCount,
      AuditAction.sale => l10n.actSale,
      AuditAction.saleDiscount => l10n.actSaleDiscount,
      AuditAction.saleBelowCost => l10n.actSaleBelowCost,
      AuditAction.invoiceDelete => l10n.actInvoiceDelete,
      AuditAction.priceChange => l10n.actPriceChange,
      AuditAction.costChange => l10n.actCostChange,
      AuditAction.productCreate => l10n.actProductCreate,
      AuditAction.productEdit => l10n.actProductEdit,
      AuditAction.productOff => l10n.actProductOff,
      AuditAction.productOn => l10n.actProductOn,
      AuditAction.productDelete => l10n.actProductDelete,
      AuditAction.customerCreate => l10n.actCustomerCreate,
      AuditAction.customerEdit => l10n.actCustomerEdit,
      AuditAction.customerOff => l10n.actCustomerOff,
      AuditAction.customerOn => l10n.actCustomerOn,
      AuditAction.debtPayment => l10n.actDebtPayment,
      AuditAction.debtAdd => l10n.actDebtAdd,
      AuditAction.expenseAdd => l10n.actExpenseAdd,
      AuditAction.stockCount => l10n.actStockCount,
      AuditAction.stocktakeOpen => l10n.actStocktakeOpen,
      AuditAction.purchaseReceive => l10n.actPurchaseReceive,
      AuditAction.transferSend => l10n.actTransferSend,
      AuditAction.transferReceive => l10n.actTransferReceive,
      AuditAction.transferCancel => l10n.actTransferCancel,
      AuditAction.vanDayEnd => l10n.actVanDayEnd,
      AuditAction.supplierPayment => l10n.actSupplierPayment,
      AuditAction.supplierSave => l10n.actSupplierSave,
      AuditAction.signIn => l10n.actSignIn,
      AuditAction.signOut => l10n.actSignOut,
      AuditAction.pinFailed => l10n.actPinFailed,
      AuditAction.settingChange => l10n.actSettingChange,
      AuditAction.rateChange => l10n.actRateChange,
      AuditAction.currencyChange => l10n.actCurrencyChange,
      AuditAction.drawerOpen => l10n.drwAuditOpen,
      AuditAction.orderSend => l10n.actOrderSend,
      AuditAction.orderCancel => l10n.actOrderCancel,
      AuditAction.productImport => l10n.actProductImport,
      AuditAction.productImportUndo => l10n.actProductImportUndo,
      // Written by a newer version of the app: show what was stored.
      null => action,
    };

IconData auditActionIcon(String action) => switch (AuditAction.fromDb(action)) {
      AuditAction.codeImport => Icons.playlist_add,
      AuditAction.codeReveal => Icons.visibility_outlined,
      AuditAction.codeLookup => Icons.search,
      AuditAction.codeVoid => Icons.block,
      AuditAction.codeRestore => Icons.undo,
      AuditAction.codeExport => Icons.ios_share,
      AuditAction.codeExpiryChange => Icons.event,
      AuditAction.batchDelete => Icons.delete_outline,
      AuditAction.invoiceReprint => Icons.print_outlined,
      AuditAction.pinSet ||
      AuditAction.pinChange ||
      AuditAction.pinRemove =>
        Icons.lock_outline,
      AuditAction.recoveryCodeCreate => Icons.key_outlined,
      AuditAction.pinRecover || AuditAction.pinResetSigned => Icons.lock_reset,
      AuditAction.debtReversal => Icons.undo,
      AuditAction.debtAdjustment => Icons.tune,
      AuditAction.creditLimitOverride => Icons.report_gmailerrorred_outlined,
      AuditAction.debtReportOn || AuditAction.debtReportOff =>
        Icons.summarize_outlined,
      AuditAction.debtReportFolder => Icons.folder_outlined,
      AuditAction.priceBulkChange => Icons.price_change_outlined,
      AuditAction.priceBulkUndo => Icons.undo,
      AuditAction.backupCreate ||
      AuditAction.backupAutoOn ||
      AuditAction.backupAutoOff =>
        Icons.backup_outlined,
      AuditAction.backupRestore => Icons.settings_backup_restore,
      AuditAction.backupPasswordChange => Icons.password,
      AuditAction.licenseActivate => Icons.verified_outlined,
      AuditAction.barcodeDedup => Icons.qr_code_2,
      AuditAction.linkRepair => Icons.cleaning_services_outlined,
      AuditAction.invoiceVoid => Icons.block,
      AuditAction.invoiceReturn => Icons.assignment_return_outlined,
      AuditAction.voidAgeLimit => Icons.event_busy,
      AuditAction.adminLockOn || AuditAction.adminLockOff => Icons.lock_outline,
      AuditAction.paymentQrSet ||
      AuditAction.paymentQrRemove ||
      AuditAction.paymentQrOn ||
      AuditAction.paymentQrOff ||
      AuditAction.paymentQrText =>
        Icons.qr_code_2,
      AuditAction.customerPriceSet ||
      AuditAction.customerPriceRemove =>
        Icons.sell_outlined,
      AuditAction.priceLevelChange => Icons.layers_outlined,
      AuditAction.productMerge => Icons.merge_type,
      AuditAction.legalFooterChange => Icons.gavel_outlined,
      AuditAction.costBulkChange => Icons.price_change_outlined,
      AuditAction.costBulkUndo => Icons.undo,
      AuditAction.expenseEdit => Icons.edit_outlined,
      AuditAction.expenseDelete => Icons.delete_outline,
      AuditAction.archiveYear => Icons.inventory_2_outlined,
      AuditAction.dailySummaryOn ||
      AuditAction.dailySummaryOff =>
        Icons.summarize_outlined,
      AuditAction.userCreate ||
      AuditAction.userUpdate ||
      AuditAction.userActivate =>
        Icons.person_outline,
      AuditAction.userPinSet => Icons.password,
      AuditAction.userDeactivate ||
      AuditAction.userRemove =>
        Icons.person_off_outlined,
      AuditAction.usersPinReset => Icons.group_remove_outlined,
      AuditAction.roleChange => Icons.admin_panel_settings_outlined,
      AuditAction.managerOverride => Icons.verified_user_outlined,
      AuditAction.shiftOpen => Icons.login,
      AuditAction.shiftClose => Icons.logout,
      AuditAction.cashIn => Icons.south_west,
      AuditAction.cashOut => Icons.north_east,
      AuditAction.shiftAdjustment => Icons.tune,
      AuditAction.shiftSettings => Icons.point_of_sale,
      AuditAction.deviceIdentity => Icons.phone_android,
      AuditAction.deviceHub => Icons.hub_outlined,
      AuditAction.devicePair => Icons.add_link,
      AuditAction.deviceRevoke => Icons.link_off,
      AuditAction.deviceJoin => Icons.add_link,
      AuditAction.deviceLeave => Icons.link_off,
      AuditAction.syncConflict => Icons.call_merge,
      AuditAction.syncDuplicate => Icons.content_copy_outlined,
      AuditAction.syncDropped => Icons.block,
      AuditAction.syncOverLimit => Icons.warning_amber_outlined,
      AuditAction.hubAbsenceExtend => Icons.more_time,
      AuditAction.backupHandover => Icons.cloud_sync_outlined,
      AuditAction.deviceUnsentLost => Icons.link_off,
      AuditAction.codeLease => Icons.phonelink_outlined,
      AuditAction.codeLeaseReturn => Icons.keyboard_return,
      AuditAction.codeLeaseRecall => Icons.phonelink_erase_outlined,
      AuditAction.codeLeaseFrozen => Icons.ac_unit,
      AuditAction.codeLeaseRelease => Icons.lock_open_outlined,
      AuditAction.codeLeaseKeep => Icons.ac_unit,
      AuditAction.codeLeaseHand => Icons.back_hand_outlined,
      AuditAction.productRelinked => Icons.link,
      AuditAction.codeLateSale => Icons.history,
      AuditAction.codeSoldTwice => Icons.report_gmailerrorred_outlined,
      AuditAction.syncProductKept => Icons.inventory_2_outlined,
      AuditAction.syncSoldDeleted => Icons.remove_shopping_cart_outlined,
      AuditAction.syncCustomerTwin => Icons.people_outline,
      AuditAction.customerMerge => Icons.call_merge,
      AuditAction.customerMergeUndo => Icons.call_split,
      AuditAction.syncDoubleRenewal => Icons.autorenew,
      AuditAction.syncHandedIn => Icons.move_to_inbox_outlined,
      AuditAction.deviceHandIn => Icons.phonelink_erase_outlined,
      AuditAction.syncReconcile => Icons.compare_arrows,
      AuditAction.hubMove => Icons.swap_horiz,
      AuditAction.hubPromote => Icons.star_outline,
      AuditAction.deviceReplace => Icons.phonelink_setup_outlined,
      AuditAction.deviceField => Icons.local_shipping_outlined,
      AuditAction.codeKeyImport => Icons.key_outlined,
      AuditAction.hubRestore => Icons.settings_backup_restore,
      AuditAction.codeWriteOff => Icons.money_off_outlined,
      AuditAction.syncLateSale => Icons.history_toggle_off,
      AuditAction.syncDeleteKept => Icons.restore_page_outlined,
      AuditAction.syncOverpaid => Icons.price_check_outlined,
      AuditAction.reviewDecision => Icons.fact_check_outlined,
      AuditAction.stockWriteOff => Icons.delete_sweep_outlined,
      AuditAction.stockWriteOffCancel => Icons.undo,
      AuditAction.stockSettings => Icons.inventory_2_outlined,
      AuditAction.stockRestZero => Icons.exposure_zero,
      AuditAction.stockBelowZero => Icons.production_quantity_limits,
      AuditAction.syncOversold => Icons.production_quantity_limits,
      AuditAction.syncCountAgain => Icons.pin_outlined,
      AuditAction.purchaseVoid || AuditAction.purchaseVoidAnyway => Icons.block,
      AuditAction.purchaseCorrectAnyway => Icons.edit_outlined,
      AuditAction.purchaseReturn => Icons.assignment_return_outlined,
      AuditAction.supplierReversal => Icons.undo,
      AuditAction.supplierAdjustment => Icons.tune,
      AuditAction.supplierMerge => Icons.call_merge,
      AuditAction.supplierMergeUndo => Icons.call_split,
      AuditAction.costSet => Icons.price_change_outlined,
      AuditAction.purchaseSettings => Icons.local_shipping_outlined,
      AuditAction.syncSameDelivery => Icons.content_copy_outlined,
      AuditAction.syncSameSupplier => Icons.people_outline,
      AuditAction.stockLocation => Icons.store_mall_directory_outlined,
      AuditAction.stocktakeApplied => Icons.task_alt,
      AuditAction.stocktakeCancelled => Icons.cancel_outlined,
      AuditAction.syncTransferTwice => Icons.content_copy_outlined,
      AuditAction.syncTransferExtra => Icons.add_box_outlined,
      AuditAction.syncLateCount => Icons.schedule,
      AuditAction.sale => Icons.point_of_sale,
      AuditAction.saleDiscount => Icons.percent,
      AuditAction.saleBelowCost => Icons.trending_down,
      AuditAction.invoiceDelete ||
      AuditAction.productDelete =>
        Icons.delete_outline,
      AuditAction.priceChange => Icons.sell_outlined,
      AuditAction.costChange => Icons.price_change_outlined,
      AuditAction.productCreate => Icons.add_box_outlined,
      AuditAction.productEdit => Icons.edit_outlined,
      AuditAction.productOff => Icons.visibility_off_outlined,
      AuditAction.productOn => Icons.inventory_2_outlined,
      AuditAction.customerCreate => Icons.person_add_alt,
      AuditAction.customerEdit => Icons.manage_accounts_outlined,
      AuditAction.customerOff => Icons.person_off_outlined,
      AuditAction.customerOn => Icons.person_outline,
      AuditAction.debtPayment => Icons.payments_outlined,
      AuditAction.debtAdd => Icons.post_add,
      AuditAction.expenseAdd => Icons.receipt_long_outlined,
      AuditAction.stockCount => Icons.pin_outlined,
      AuditAction.stocktakeOpen => Icons.checklist,
      AuditAction.purchaseReceive => Icons.local_shipping_outlined,
      AuditAction.transferSend => Icons.outbox_outlined,
      AuditAction.transferReceive => Icons.move_to_inbox_outlined,
      AuditAction.transferCancel => Icons.cancel_outlined,
      AuditAction.vanDayEnd => Icons.local_shipping_outlined,
      AuditAction.supplierPayment => Icons.payments_outlined,
      AuditAction.supplierSave => Icons.store_outlined,
      AuditAction.signIn => Icons.login,
      AuditAction.signOut => Icons.logout,
      AuditAction.pinFailed => Icons.gpp_maybe_outlined,
      AuditAction.settingChange => Icons.settings_outlined,
      AuditAction.rateChange => Icons.currency_exchange,
      AuditAction.currencyChange => Icons.monetization_on_outlined,
      AuditAction.drawerOpen => Icons.point_of_sale,
      AuditAction.orderSend => Icons.shopping_cart_checkout,
      AuditAction.orderCancel => Icons.remove_shopping_cart_outlined,
      AuditAction.productImport => Icons.upload_file_outlined,
      AuditAction.productImportUndo => Icons.undo,
      null => Icons.info_outline,
    };

/// One thing a line says was changed: [before] and [after] as they are shown;
/// null = there is nothing to show of that side (a picture, a list).
class ActivityChange {
  const ActivityChange({this.label, this.before, this.after});

  /// Null: the line's title says it (a price).
  final String? label;
  final String? before;
  final String? after;
}

/// WHAT A LINE OF THE LOG SAYS, in the app's language: its title, its facts,
/// what was changed. Pure: the screen, the file and the tests read the same.
class ActivityText {
  ActivityText({
    required this.l10n,
    required this.locale,
    required this.currencies,
    required this.base,
    required this.seesCosts,
  }) : money = AnyMoney.of(currencies, locale: locale);

  final AppLocalizations l10n;
  final String locale;
  final List<Currency> currencies;
  final Currency? base;

  /// A cost is said only to those who may see costs.
  final bool seesCosts;
  final AnyMoney money;

  static const Set<String> _costActions = {
    'COST_CHANGE',
    'COST_SET',
    'COST_BULK_CHANGE',
  };

  String title(AuditEntry entry) {
    final kind = entry.details['kind'];
    if (entry.action == AuditAction.transferReceive.db) {
      if (kind == ReceiptKind.lost.db) return l10n.actTransferLost;
      if (kind == ReceiptKind.returned.db) return l10n.actTransferReturned;
    }
    return handInAuditTitle(l10n, entry) ??
        auditActionLabel(l10n, entry.action);
  }

  /// "14 Dec 2026, 15:20".
  String when(AuditEntry entry) =>
      shortDateFormat(locale).add_jm().format(entry.createdAt.toLocal());

  String _number(Object? value) =>
      formatMinor(value as int, decimals: 0, locale: locale);

  /// An amount in the base currency, without its sign.
  String amount(int minor) => formatMinor(
        minor.abs(),
        decimals: base?.decimalPlaces ?? 0,
        locale: locale,
        symbol: base == null
            ? ''
            : (base!.symbol.isEmpty ? base!.code : base!.symbol),
      );

  /// Basis points as a percentage: "10 %", "12.5 %".
  String percent(int bp) => l10n.actFactPercent(
        bp % 100 == 0
            ? _number(bp ~/ 100)
            : formatMinor(bp, decimals: 2, locale: locale),
      );

  /// "45 minutes", "3 hours".
  String minutes(int count) {
    if (count < 120) return l10n.actMinutes(count, _number(count));
    final hours = (count / 60).round();
    return l10n.actHours(hours, _number(hours));
  }

  String _date(Object? ms) => shortDateFormat(locale).format(
        DateTime.fromMillisecondsSinceEpoch(ms! as int, isUtc: true).toLocal(),
      );

  /// A typed text beside others: it keeps its own direction, and the line
  /// keeps its own.
  static String _apart(String text) => '\u2068$text\u2069';

  /// "[from] → [to]", the arrow pointing at what it is now in both
  /// directions of writing.
  String arrow(String from, String to) =>
      '${_apart(from)} ${isRtlLanguage(locale) ? '←' : '→'} ${_apart(to)}';

  /// The amount of a line, for a column of its own; null = it has none, or it
  /// would say a cost to who may not see costs.
  int? amountOf(AuditEntry entry) => !seesCosts &&
          (_costActions.contains(entry.action) ||
              entry.action == AuditAction.saleBelowCost.db)
      ? null
      : entry.amountMinor;

  // ---- What was changed ---------------------------------------------------------

  List<ActivityChange> changes(AuditEntry entry) {
    final details = entry.details;
    final hidden = !seesCosts && _costActions.contains(entry.action);
    if (hidden) return const [];
    switch (AuditAction.fromDb(entry.action)) {
      case AuditAction.priceChange || AuditAction.costChange:
        String? of(Object? minor, Object? currency) => minor is! int
            ? l10n.actValueNone
            : money(minor, currency is String ? currency : base?.code ?? '');
        final currency = details['currency'];
        return [
          ActivityChange(
            before: of(
              details['from'],
              details.containsKey('currency_before')
                  ? details['currency_before'] ?? currency
                  : currency,
            ),
            after: of(details['to'], currency),
          ),
        ];
      case AuditAction.settingChange:
        final key = details['key'];
        if (key is! String) return const [];
        if (_lists(l10n)[key] case final String list) {
          return [
            ActivityChange(
              label: list,
              before: _text(details['from']),
              after: _text(details['to']),
            ),
          ];
        }
        return [
          ActivityChange(
            label: settingLabel(l10n, key),
            before: _setting(key, details['from']),
            after: _setting(key, details['to']),
          ),
        ];
      case AuditAction.rateChange:
        String? rate(Object? of) => switch (of) {
              [final int num, final int den] when den > 0 => rateLine(
                  l10n,
                  '${details['code']}',
                  formatRateValue(RateFraction(num, den), locale: locale),
                  base?.code ?? '',
                ),
              _ => null,
            };
        return [
          ActivityChange(
            before: rate(details['rate_before']) ?? l10n.actValueNone,
            after: rate(details['rate']),
          ),
        ];
      case AuditAction.stockCount:
        String qty(Object? of) => of is int
            ? stockQty(of, _unit(details), locale: locale)
            : l10n.actValueNone;
        return [
          ActivityChange(
            before: qty(details['qty_from']),
            after: qty(details['qty_to']),
          ),
        ];
      default:
        final changes = details['changes'];
        return [
          if (changes is Map)
            for (final MapEntry(key: field, value: pair) in changes.entries)
              if (pair case [final Object? before, final Object? after])
                ActivityChange(
                  label: fieldLabel(l10n, '$field'),
                  before: _field('$field', before),
                  after: _field('$field', after),
                ),
        ];
    }
  }

  String? _unit(Map<String, Object?> details) {
    final ar = details['unit'];
    final en = details['unit_en'];
    if (ar is! String && en is! String) return null;
    return localizedName(
      ar: (ar ?? en)! as String,
      en: (en ?? ar)! as String,
      languageCode: locale,
    );
  }

  String _text(Object? value) => switch (value) {
        null || '' => l10n.actValueNone,
        _ => '$value',
      };

  String _onOff(Object? value) =>
      value == 1 || value == '1' ? l10n.actValueOn : l10n.actValueOff;

  /// The value of a field of a product, a customer, an account, a supplier, a
  /// currency.
  String _field(String field, Object? value) => switch (field) {
        'is_active' || 'requires_account' => _onOff(value),
        'track_stock' || 'sold_from_code_stock' =>
          value == null ? l10n.actValueAuto : _onOff(value),
        _ when value == null || value == '' => l10n.actValueNone,
        'kind' => value == ProductKind.goods.db
            ? l10n.kindGoods
            : l10n.kindService,
        'tax_rate_bp' when value is int => percent(value),
        'min_thousandths' ||
        'fill_to_thousandths' ||
        'package_factor' when value is int =>
          formatQuantity(value, locale: locale),
        'credit_limit_base_minor' when value is int => amount(value),
        'next_due_at' when value is int => _date(value),
        'phone' ||
        'account_number' ||
        'barcode' ||
        'code' =>
          ltrIsolate('$value'),
        _ when value is int => _number(value),
        _ => '$value',
      };

  // ---- Settings -------------------------------------------------------------------

  /// The shop's own lists, logged as settings.
  static Map<String, String> _lists(AppLocalizations l10n) => {
        'unit': l10n.actListUnit,
        'expense_category': l10n.actListExpenseCategory,
        'recurring_expense': l10n.actListRecurring,
        'product_group': l10n.actListGroup,
      };

  /// Settings whose value is a list, a picture or a table: that it changed is
  /// said, not the text it is stored as.
  static const Set<String> _unshown = {
    SettingsKeys.shopLogoBase64,
    SettingsKeys.contacts,
    SettingsKeys.printerLanguages,
    SettingsKeys.printerOffsets,
    SettingsKeys.extraTotalCurrencies,
    SettingsKeys.cashDenominations,
  };

  /// Settings that are numbers although their default is 0 or 1.
  static const Set<String> _counts = {
    SettingsKeys.autoDeleteDays,
    SettingsKeys.alertShortage,
    SettingsKeys.alertVoids,
    SettingsKeys.alertPin,
  };

  String? _setting(String key, Object? value) {
    if (_unshown.contains(key)) return null;
    final text = value == null ? '' : '$value';
    final number = int.tryParse(text);
    if (_alerts.contains(key)) {
      if (text.isEmpty) return l10n.actValueOff;
      if (number != null) {
        if (key == SettingsKeys.alertDiscountBp) return percent(number);
        if (key == SettingsKeys.alertDiscountAmount ||
            key == SettingsKeys.alertShortage) {
          return amount(number);
        }
      }
    }
    if (key == SettingsKeys.cashDrawer) {
      return drawerOpeningLabel(l10n, DrawerOpening.fromDb(text));
    }
    if (text.isEmpty) return l10n.actValueNone;
    final fallback = SettingsKeys.defaults[key];
    if ((fallback == '0' || fallback == '1') &&
        (text == '0' || text == '1') &&
        !_counts.contains(key)) {
      return _onOff(text);
    }
    if (key == SettingsKeys.taxRatesBp || key == SettingsKeys.taxDefaultRateBp) {
      return [
        for (final part in text.split(','))
          if (int.tryParse(part) case final bp?) percent(bp),
      ].join(listSeparator(locale));
    }
    if (key == SettingsKeys.debtReportMinute && number != null) {
      String two(int of) => '$of'.padLeft(2, '0');
      return ltrIsolate(
        localizeDigits('${two(number ~/ 60)}:${two(number % 60)}', locale),
      );
    }
    return switch (text) {
      'ar' => 'العربية',
      'en' => 'English',
      'tr' => 'Türkçe',
      'PRINT' => l10n.outputModePrint,
      'SHARE' => l10n.outputModeShare,
      'BOTH' when key == SettingsKeys.outputMode => l10n.outputModeBoth,
      'BOTH' => l10n.shopTypeBoth,
      'GROCERY' => l10n.shopTypeGrocery,
      'CARDS' => l10n.shopTypeCards,
      'WHOLESALE' => l10n.shopTypeWholesale,
      'SYMBOL' => l10n.currencyDisplaySymbol,
      'CODE' => l10n.currencyDisplayCode,
      'THERMAL' => l10n.docFormatThermal,
      'list' => l10n.invoiceItemsLayoutList,
      'table' => l10n.invoiceItemsLayoutTable,
      'ALWAYS' => l10n.paymentQrWhenAlways,
      'HEADER' => l10n.contactsPositionHeader,
      'FOOTER' => l10n.contactsPositionFooter,
      SettingsKeys.creditOfflineWarn => l10n.creditOfflineRuleWarn,
      SettingsKeys.creditOfflineStrict => l10n.creditOfflineRuleStrict,
      _ when number != null && !text.startsWith('0') || text == '0' =>
        _number(number),
      _ => text,
    };
  }

  static const Set<String> _alerts = {
    SettingsKeys.alertVoids,
    SettingsKeys.alertDiscountBp,
    SettingsKeys.alertDiscountAmount,
    SettingsKeys.alertShortage,
    SettingsKeys.alertPriceBack,
    SettingsKeys.alertOffline,
    SettingsKeys.alertPin,
  };

  // ---- The facts --------------------------------------------------------------------

  /// Everything the line says, each its own piece. [withChanges] false: the
  /// changes are shown apart (the details page).
  List<String> facts(AuditEntry entry, {bool withChanges = true}) {
    final action = AuditAction.fromDb(entry.action);
    final said = <String>{
      ...switch (action) {
        // (Who it was is said below every line.)
        AuditAction.signIn || AuditAction.signOut => [
            if (entry.details['idle'] == true || entry.details['idle'] == 1)
              l10n.actFactIdle,
          ],
        _ when !seesCosts && _costActions.contains(entry.action) => [
            ?entry.productName,
          ],
        _ => _facts(entry),
      },
      if (withChanges)
        for (final change in changes(entry)) changeLine(change),
      ..._newFacts(entry, action),
    }..remove('');
    return said.toList();
  }

  /// "Price: 100 → 120", "Logo".
  String changeLine(ActivityChange change) {
    final from = change.before;
    final to = change.after;
    final pair = from == null || to == null ? to ?? from : arrow(from, to);
    return [?change.label, ?pair].join(': ');
  }

  /// The facts of the actions of app 2.0.4 that no older line has.
  List<String> _newFacts(AuditEntry entry, AuditAction? action) {
    final details = entry.details;
    String? text(String key) => switch (details[key]) {
          final String value when value.isNotEmpty => value,
          _ => null,
        };
    int? number(String key) => switch (details[key]) {
          final int value => value,
          _ => null,
        };
    final note = switch (action) {
      // (Theirs is said with the reason.)
      AuditAction.stockWriteOff || AuditAction.stockWriteOffCancel => null,
      _ => text('note'),
    };
    return [
      if (number('items') case final n?) l10n.actFactItems(n, _number(n)),
      if (number('discount_bp') case final bp?) percent(bp),
      if (action == AuditAction.saleBelowCost) ...[
        if (number('sold_for') case final sold?)
          l10n.actFactSoldFor(amount(sold)),
        if (number('cost') case final cost? when seesCosts)
          l10n.actFactCost(amount(cost)),
      ],
      if (number('unpaid') case final owed?) l10n.actFactUnpaid(amount(owed)),
      if (number('offline_minutes') case final away?)
        l10n.actFactOffline(minutes(away)),
      if (action == AuditAction.deviceField)
        details['on'] == 1 ? l10n.fieldOn : l10n.fieldOff,
      if (action == AuditAction.invoiceDelete) ...[
        if (number('from_at') case final from?)
          if (number('to_at') case final to?)
            l10n.periodRangeLabel(_date(from), _date(to))
          else
            l10n.actFactOf(_date(from)),
        if (details['voided'] == 1 || details['voided'] == true)
          l10n.actFactVoided,
      ],
      if (action == AuditAction.productCreate) ...[
        if (number('to') case final price?)
          money(price, text('currency') ?? base?.code ?? ''),
        if (text('barcode') case final code?) ltrIsolate(code),
      ],
      if (action == AuditAction.debtPayment)
        if (details['paid'] case final int paid)
          if (text('currency') case final code? when code != base?.code)
            l10n.actFactPaidIn(money(paid, code)),
      if (details['counted'] case final Map<Object?, Object?> counted
          when counted.isNotEmpty)
        l10n.actFactCounted([
          for (final MapEntry(key: code, value: minor) in counted.entries)
            if (minor is int) money(minor, '$code'),
        ].join(listSeparator(locale))),
      if (action == AuditAction.expenseAdd)
        if (text('category_key') case final key?)
          expensePresetLabel(l10n, key) ?? '',
      if (action == AuditAction.stocktakeOpen) ?text('name'),
      ?text('package'),
      if (_newSupplier(action)) ...[
        if (text('doc') case final doc?)
          isolateForRtl(l10n.localeName, localizeDigitShapes(doc, locale)),
        if (details['supplier'] case final String supplier)
          supplier.isEmpty ? l10n.purCashSupplier : supplier,
      ],
      if (action == AuditAction.transferSend ||
          action == AuditAction.transferReceive ||
          action == AuditAction.transferCancel) ...[
        if (text('doc') case final doc?)
          isolateForRtl(l10n.localeName, localizeDigitShapes(doc, locale)),
        if (text('from_name') case final from?)
          if (text('to_name') case final to?) arrow(from, to),
      ],
      if (action == AuditAction.vanDayEnd) ...[
        ?text('name'),
        if (details['back'] case final int back when back > 0)
          l10n.actFactVanBack(_number(back)),
        if (details['damaged'] case final int damaged when damaged > 0)
          l10n.actFactVanDamaged(_number(damaged)),
        if (details['missing'] case final int missing when missing > 0)
          l10n.actFactVanMissing(_number(missing)),
      ],
      if (action == AuditAction.drawerOpen)
        if (details['by_hand'] == 1) l10n.drwFactByHand,
      if (action == AuditAction.currencyChange) ?text('code'),
      if (details['added'] == 1 || details['account_added'] == 1)
        l10n.actFactNew,
      if (details['corrects'] != null) l10n.actFactCorrects,
      if (action == AuditAction.pinFailed) ...[
        if (details['recovery'] == 1 || details['recovery'] == true)
          l10n.actFactRecovery,
        if (number('attempts') case final n?)
          l10n.actFactAttempts(n, _number(n)),
        if (number('locked_minutes') case final locked?)
          l10n.actFactLocked(minutes(locked)),
      ],
      if (action == AuditAction.customerCreate)
        if (text('phone') case final phone?) ltrIsolate(phone),
      if (text('location_name') case final place?) l10n.actFactPlace(place),
      ?note,
    ];
  }

  static bool _newSupplier(AuditAction? action) => switch (action) {
        AuditAction.purchaseReceive ||
        AuditAction.supplierPayment ||
        AuditAction.supplierSave =>
          true,
        _ => false,
      };

  /// The facts of the older actions.
  List<String> _facts(AuditEntry entry) {
    final details = entry.details;
    String number(Object? value) => _number(value);
    String amount(Object? value) => this.amount(value! as int);

    /// A document number: the log keeps the one the document is stored
    /// under, a person reads the one of its device's own series — with the
    /// prefix of that device ("B-17"; `AuditEntry.documentPrefixes`), so a
    /// line never names two papers at once. [key] is the key of the details
    /// the stored number is under.
    String documentNo(String key) => documentNumber(
          number(seriesNumberOf(details[key]! as int)),
          entry.documentPrefix(key),
        );
    return [
      if (entry.productName != null) entry.productName!,
      if (details['customer'] is String) details['customer'] as String,
      // The device the main device's decision was about (app 1.4.1).
      if (details['device_name'] is String) details['device_name'] as String,
      // A device compared everything with the main device (app 1.4.3):
      // how many rows went each way.
      if (entry.action == AuditAction.syncReconcile.db &&
          details['rows_up'] is int)
        l10n.reconAuditRows(
          number(details['rows_up']),
          number(details['rows_down'] is int ? details['rows_down'] : 0),
        ),
      // A restore on the main device; a sale of an archived year (1.4.3).
      if (entry.action == AuditAction.hubRestore.db ||
          entry.action == AuditAction.syncLateSale.db)
        ...archAuditFacts(l10n, entry, locale: locale),
      // The main device changed (app 1.4.3): the step, the copy's age.
      ...hubmAuditFacts(l10n, entry, locale: locale),
      // An activation: the shop the license was issued to.
      if (details['shop'] is String) details['shop'] as String,
      // An expense: its category as it was called, and — below — its amount.
      if (details['category'] is String) details['category'] as String,
      // An archived period ("2025").
      if (details['label'] is String) details['label'] as String,
      if (details['amount'] is int &&
          entry.action != AuditAction.saleBelowCost.db)
        amount(details['amount']),
      // An edited expense: what its amount was.
      if (details['was'] is int) l10n.auditDetailWas(amount(details['was'])),
      if (details['receipt_no'] is int)
        l10n.receiptNoLabel(documentNo('receipt_no')),
      if (details['new_balance'] is int && details['limit'] is int)
        '${l10n.newBalanceLabel}: ${amount(details['new_balance'])} · '
            '${l10n.creditLimitLabel}: ${amount(details['limit'])}',
      // The approval was the shop's rule for a device that is out of touch
      // (app 1.4.1), over the limit or not.
      if (details['offline'] == 1) l10n.auditDetailOfflineRule,
      // Until when the Owner let a device sell without the main device.
      if (details['until'] is int)
        l10n.auditDetailUntil(
          shortDateFormat(locale).format(
            DateTime.fromMillisecondsSinceEpoch(
              details['until'] as int,
              isUtc: true,
            ).toLocal(),
          ),
        ),
      // (A device's unsent work is counted in records — below.)
      if (details['count'] is int &&
          entry.action != AuditAction.deviceUnsentLost.db)
        l10n.cardsCount(details['count'] as int, number(details['count'])),
      // Cards handed to a device by hand (app 1.4.3): fewer than asked for;
      // a device whose cards had been taken back.
      if (details['asked'] is int) l10n.prodAuditAsked(number(details['asked'])),
      if (details['again'] == 1) l10n.prodAuditGivenAgain,
      // Sales of a deleted product linked to the product made again.
      if (details['lines'] is int) l10n.prodAuditLines(number(details['lines'])),
      if (details['was_name'] is String)
        l10n.auditDetailWas(details['was_name'] as String),
      if (details['made'] == 1) l10n.prodAuditMade,
      if (details['on_sale_again'] == 1) l10n.prodAuditOnSaleAgain,
      if (details['twin'] is String) l10n.prodAuditTwin,
      if (details['found'] is int)
        l10n.auditDetailFound(number(details['found'])),
      if (details['tail'] is String && (details['tail'] as String).isNotEmpty)
        ltrIsolate(maskWithTail(details['tail'] as String)),
      if (details['serial'] is String)
        l10n.serialLabel(ltrIsolate(details['serial'] as String)),
      if (details['return_no'] is int)
        l10n.returnNoLabel(documentNo('return_no')),
      if (details['invoice_no'] is int)
        l10n.invoiceNoLabel(documentNo('invoice_no')),
      // The age limit of a void, as it was set (0 = none).
      if (details['days'] is int)
        details['days'] == 0
            ? l10n.voidAgeNoLimit
            : l10n.daysCount(details['days'] as int),
      // The card or line account whose renewal dates a void put back.
      if (details['account'] is String)
        ltrIsolate(details['account'] as String),
      if (details['folder'] is String)
        l10n.auditDetailFolder(details['folder'] as String),
      // The price level a bulk change or a level's settings were about.
      if (details['level_ar'] is String || details['level_en'] is String)
        localizedName(
          ar: (details['level_ar'] ?? details['level_en']) as String,
          en: (details['level_en'] ?? details['level_ar']) as String,
          languageCode: locale,
        ),
      // Bulk price changes and backups.
      if (details['percent'] is String) ltrIsolate(details['percent'] as String),
      if (details['products'] is int)
        l10n.auditDetailProducts(
          details['products'] as int,
          number(details['products']),
        ),
      // The products a version-7 upgrade took a duplicate barcode from.
      if (details['names'] is String && (details['names'] as String).isNotEmpty)
        details['names'] as String,
      if (details['skipped'] is int)
        l10n.auditDetailSkipped(number(details['skipped'])),
      // Old links an update cleared (`AuditAction.linkRepair`).
      if (details['links'] is int)
        l10n.auditDetailLinks(
          details['links'] as int,
          number(details['links']),
        ),
      if (details['backup_at'] is int)
        l10n.auditDetailBackupDate(shortDateFormat(locale).add_jm().format(
              DateTime.fromMillisecondsSinceEpoch(
                details['backup_at'] as int,
                isUtc: true,
              ).toLocal(),
            )),
      if (details['invoices'] is int)
        l10n.auditDetailInvoices(
          details['invoices'] as int,
          number(details['invoices']),
        ),
      if (details['file'] is String) ltrIsolate(details['file'] as String),
      // Products from an Excel file, and that taken back (app 2.0.6).
      if (entry.action == AuditAction.productImport.db ||
          entry.action == AuditAction.productImportUndo.db)
        for (final (key, text) in [
          ('created', l10n.impFactCreated),
          ('updated', l10n.impFactUpdated),
          ('counted', l10n.impFactCounted),
          ('failed', l10n.impFactFailed),
          ('deleted', l10n.impFactDeleted),
          ('switched_off', l10n.impFactOff),
          ('restored', l10n.impFactRestored),
          ('kept', l10n.impFactKept),
        ])
          if (details[key] is int) text(number(details[key])),
      // The payment QR: what it says (shortened), or that it is a picture;
      // a changed line above or under it, as it now reads.
      if (details['qr'] is String) ltrIsolate(details['qr'] as String),
      if (details['qr_image'] == 1) l10n.paymentQrImageKind,
      if (details['field'] is String)
        details['field'] == 'note'
            ? l10n.paymentQrNoteLabel
            : l10n.paymentQrCaptionLabel,
      if (details['text'] is String)
        (details['text'] as String).isEmpty
            ? l10n.paymentQrTextNone
            : details['text'] as String,
      // "Reset users and PIN" on a phone that had left its shop (app 1.4.5):
      // how many users went, and that there was a PIN. (Their names and the
      // backup's file are said above.)
      if (details['users_removed'] is int)
        l10n.sfxAuditUsersRemoved(details['users_removed'] as int),
      if (details['pin_cleared'] == 1) l10n.sfxAuditPinCleared,
      // Users, roles, "allowed by a manager", shifts and cash (app 1.3.0).
      ...auditUserFacts(
        l10n,
        entry,
        locale: locale,
        currencies: currencies,
      ),
      // Customers across devices (app 1.4.3): who was merged with whom,
      // until when a twice-renewed account is paid.
      ...custAuditFacts(l10n, entry, locale: locale),
      // A removed device's hand-in (app 1.4.3): what came, how much.
      ...handInAuditFacts(l10n, entry, locale: locale),
      // Stock (app 2.0.0): how many, in which unit, why.
      ...stockAuditFacts(l10n, entry, locale: locale),
      // Purchases and suppliers (app 2.0.1): which paper, whose, how much.
      ...purchaseAuditFacts(l10n, entry, money),
      if (!isStockAudit(entry) &&
          details['reason'] is String &&
          (details['reason'] as String).isNotEmpty)
        l10n.auditDetailReason(details['reason'] as String),
    ];
  }
}

/// What a field of a product, a customer, an account, a supplier or a
/// currency is called.
String fieldLabel(AppLocalizations l10n, String field) => switch (field) {
      'name' => l10n.productName,
      'code' => l10n.showItemCodeLabel,
      'barcode' => l10n.reviewFieldBarcode,
      'kind' => l10n.productKind,
      'tax_rate_bp' => l10n.productTaxRateLabel,
      'low_stock_threshold' => l10n.actFieldLowStock,
      'min_thousandths' => l10n.actFieldMinStock,
      'fill_to_thousandths' => l10n.stkFillTo,
      'supplier' => l10n.ordUsualSupplier,
      'requires_account' => l10n.actFieldNeedsAccount,
      'sold_from_code_stock' => l10n.actFieldFromCodes,
      'track_stock' => l10n.actFieldTracked,
      'unit' => l10n.productUnit,
      'group' => l10n.grpField,
      'package_factor' => l10n.actFieldFactor,
      'phone' => l10n.invoicePhoneLabel,
      'address' => l10n.customerAddressLabel,
      'notes' => l10n.notesLabel,
      'credit_limit_base_minor' => l10n.creditLimitLabel,
      'default_due_days' => l10n.actFieldDueDays,
      'price_level' => l10n.customerLevelLabel,
      'provider' => l10n.accountProviderLabel,
      'account_number' => l10n.showAccountNumberLabel,
      'label' => l10n.productName,
      'next_due_at' => l10n.actFieldNextDue,
      'is_active' => l10n.actFieldActive,
      'currency_code' => l10n.auditCurrencyField,
      'delivery_days' => l10n.actFieldDeliveryDays,
      'name_ar' => l10n.actFieldNameAr,
      'name_en' => l10n.actFieldNameEn,
      'symbol' => l10n.currencySymbol,
      'decimal_places' => l10n.actFieldDecimals,
      'price_round_minor' => l10n.actFieldRound,
      // Written by a newer version of the app.
      _ => field,
    };

/// What a setting is called: its own words on its screen, else the section it
/// is in.
String settingLabel(AppLocalizations l10n, String key) => switch (key) {
      SettingsKeys.baseCurrencyCode => l10n.settingsCurrencies,
      SettingsKeys.appLanguage => l10n.setupLanguage,
      SettingsKeys.invoiceLanguage => l10n.invoiceLanguageLabel,
      SettingsKeys.shopType => l10n.setupShopType,
      SettingsKeys.shopName => l10n.shopNameLabel,
      SettingsKeys.shopLogoBase64 => l10n.logoLabel,
      SettingsKeys.paperWidthMm => l10n.paperWidthMmLabel,
      SettingsKeys.printerDpi => l10n.printerDpiLabel,
      SettingsKeys.sideMarginMm => l10n.sideMarginLabel,
      SettingsKeys.printableDotsOverride => l10n.printableDotsOverrideLabel,
      SettingsKeys.feedLines => l10n.feedLinesLabel,
      SettingsKeys.cutPaper => l10n.cutPaperLabel,
      SettingsKeys.keepPrinterConnected => l10n.keepPrinterConnectedLabel,
      SettingsKeys.printerLanguages => l10n.printerLanguageLabel,
      SettingsKeys.cashDrawer => l10n.drwTitle,
      SettingsKeys.printerMac ||
      SettingsKeys.printerName ||
      SettingsKeys.printerOffsets ||
      SettingsKeys.escPosImageMode ||
      SettingsKeys.printChunkSize ||
      SettingsKeys.printChunkDelayMs ||
      SettingsKeys.tsplOneIsBlack =>
        l10n.sectionPrinter,
      SettingsKeys.baseFontSize => l10n.baseFontSizeLabel,
      SettingsKeys.headerText => l10n.headerTextLabel,
      SettingsKeys.footerText => l10n.footerTextLabel,
      SettingsKeys.showItemCode => _content(l10n, l10n.showItemCodeLabel),
      SettingsKeys.showUnit => _content(l10n, l10n.showUnitLabel),
      SettingsKeys.showUnitPrice => _content(l10n, l10n.showUnitPriceLabel),
      SettingsKeys.showDateTime => _content(l10n, l10n.showDateTimeLabel),
      SettingsKeys.showInvoiceNumber =>
        _content(l10n, l10n.showInvoiceNumberLabel),
      SettingsKeys.showCustomerName =>
        _content(l10n, l10n.showCustomerNameLabel),
      SettingsKeys.showCustomerPhone =>
        _content(l10n, l10n.showCustomerPhoneLabel),
      SettingsKeys.showAccountNumber =>
        _content(l10n, l10n.showAccountNumberLabel),
      SettingsKeys.maskAccountNumber => _content(l10n, l10n.maskAccountLabel),
      SettingsKeys.showPoweredBy => l10n.showPoweredBy,
      SettingsKeys.invoiceItemsLayout => l10n.invoiceItemsLayoutLabel,
      SettingsKeys.showPaidAmount => _content(l10n, l10n.showPaidAmount),
      SettingsKeys.showRemainingAmount =>
        _content(l10n, l10n.showRemainingAmount),
      SettingsKeys.showPreviousBalance =>
        _content(l10n, l10n.showPreviousBalance),
      SettingsKeys.showNewBalance => _content(l10n, l10n.showNewBalance),
      SettingsKeys.showCashierName =>
        _content(l10n, l10n.deviceShowCashierName),
      SettingsKeys.showPriceLevel => l10n.showPriceLevelLabel,
      SettingsKeys.currencyDisplay => l10n.currencyDisplayLabel,
      SettingsKeys.extraTotalCurrencies => l10n.extraCurrenciesLabel,
      SettingsKeys.outputMode => l10n.sectionOutput,
      SettingsKeys.shareWidthMm => l10n.shareWidthLabel,
      SettingsKeys.defaultCountryCode => l10n.defaultCountryCodeLabel,
      SettingsKeys.saveNewItemsAsProducts => l10n.settingSaveNewItems,
      SettingsKeys.updateProductPriceFromSales => l10n.settingUpdatePrices,
      SettingsKeys.autoFavorites => l10n.settingAutoFavorites,
      SettingsKeys.showCashReceived => l10n.settingCashReceived,
      SettingsKeys.autoDeleteDays => l10n.settingAutoDelete,
      SettingsKeys.printCodeQr => l10n.printCodeQrLabel,
      SettingsKeys.codesOnSeparateSlips => l10n.codesSeparateSlipsLabel,
      SettingsKeys.dueSoonDays => l10n.settingDueSoonDays,
      SettingsKeys.renewalReminderText => l10n.settingReminderText,
      SettingsKeys.pinAutoLockMinutes => l10n.pinAutoLockTitle,
      SettingsKeys.debtDefaultDueDays => l10n.actFieldDueDays,
      SettingsKeys.debtRequirePin => l10n.debtRequirePinTitle,
      SettingsKeys.debtReminderText => l10n.debtReminderTitle,
      SettingsKeys.debtReportMinute => l10n.debtReportTimeLabel,
      SettingsKeys.debtReportFormats => l10n.debtReportFormatsLabel,
      SettingsKeys.debtReportKeepDays => l10n.debtReportKeepLabel,
      SettingsKeys.debtReportNotify => l10n.debtReportNotifyLabel,
      SettingsKeys.backupAutoKeepDays => l10n.backupAutoKeepLabel,
      SettingsKeys.paymentQrWhen => l10n.paymentQrWhenLabel,
      SettingsKeys.paymentQrOnReceipts => l10n.paymentQrOnReceipts,
      SettingsKeys.paymentQrOnStatements => l10n.paymentQrOnStatements,
      SettingsKeys.contactsEnabled => l10n.contactsSwitch,
      SettingsKeys.contacts => l10n.contactsSection,
      SettingsKeys.contactsPosition => l10n.contactsPositionLabel,
      SettingsKeys.wholesalePriceLevels => l10n.wholesaleSwitchPriceLevels,
      SettingsKeys.wholesalePackages => l10n.wholesaleSwitchPackages,
      SettingsKeys.wholesaleA4 => l10n.wholesaleSwitchA4,
      SettingsKeys.docFormatInvoice ||
      SettingsKeys.docFormatReturn ||
      SettingsKeys.docFormatReceipt ||
      SettingsKeys.docFormatStatement ||
      SettingsKeys.docFormatPurchase ||
      SettingsKeys.docFormatTransfer =>
        l10n.a4SectionTitle,
      SettingsKeys.a4Notes => l10n.a4NotesSettingLabel,
      SettingsKeys.a4SignatureLines => l10n.a4SignatureLinesLabel,
      SettingsKeys.country => l10n.regionCountryLabel,
      SettingsKeys.numberFormat => l10n.regionNumberFormat,
      SettingsKeys.dateFormat => l10n.regionDateFormat,
      SettingsKeys.weekStart => l10n.regionWeekStart,
      SettingsKeys.bizTaxNumber => l10n.legalTaxNumberField,
      SettingsKeys.bizTaxOffice => l10n.legalTaxOfficeLabel,
      SettingsKeys.bizMersisNo => l10n.legalMersisLabel,
      SettingsKeys.bizTradeRegistryNo => l10n.legalTradeRegistryLabel,
      SettingsKeys.bizAddress => l10n.legalAddressLabel,
      SettingsKeys.taxEnabled => l10n.taxSwitch,
      SettingsKeys.taxRatesBp => '${l10n.taxSection}: ${l10n.taxRatesLabel}',
      SettingsKeys.taxDefaultRateBp =>
        '${l10n.taxSection}: ${l10n.taxDefaultRate}',
      SettingsKeys.taxPricesInclude => l10n.taxPricesInclude,
      SettingsKeys.profitEnabled => l10n.licenseFeatureProfit,
      SettingsKeys.warnBelowCost => l10n.costSettingsWarn,
      SettingsKeys.priceCheckEnabled => l10n.priceCheckTitle,
      SettingsKeys.cashDenominations => l10n.shiftSettingsDenominations,
      SettingsKeys.syncHubAbsenceDays => l10n.hubAbsenceSettingTitle,
      SettingsKeys.creditOfflineRule => l10n.creditOfflineRuleTitle,
      SettingsKeys.codeLeaseSize => l10n.leaseDevicesTitle,
      SettingsKeys.countersCatalog => l10n.prmCountersCatalogTitle,
      SettingsKeys.askPinOnOpen => l10n.prmAskPinOnOpenTitle,
      SettingsKeys.askWhoEveryTime => l10n.fixAskWhoTitle,
      SettingsKeys.alertVoids => _alert(l10n, l10n.actSetVoids),
      SettingsKeys.alertDiscountBp => _alert(l10n, l10n.actSetDiscount),
      SettingsKeys.alertDiscountAmount =>
        _alert(l10n, l10n.actSetDiscountAmount),
      SettingsKeys.alertBelowCost => _alert(l10n, l10n.actSetBelowCost),
      SettingsKeys.alertShortage => _alert(l10n, l10n.actSetShortage),
      SettingsKeys.alertPriceBack => _alert(l10n, l10n.actSetPriceBack),
      SettingsKeys.alertOffline => _alert(l10n, l10n.actSetOffline),
      SettingsKeys.alertPin => _alert(l10n, l10n.actSetPin),
      SettingsKeys.alertInSummary => _alert(l10n, l10n.actSetSummary),
      SettingsKeys.alertNotify => _alert(l10n, l10n.actNotifyTitle),
      // Written by a newer version of the app — or one with no words here.
      _ => key,
    };

String _content(AppLocalizations l10n, String what) =>
    '${l10n.sectionContent}: $what';

String _alert(AppLocalizations l10n, String what) =>
    '${l10n.actSetTitle}: $what';
