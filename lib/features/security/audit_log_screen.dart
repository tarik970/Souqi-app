import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/load_error_view.dart';
import '../../core/format/document_number.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/utils/bidi.dart';
import '../../core/utils/voucher_format.dart';
import '../../data/repositories/archive_repository.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customer_merge_text.dart';
import '../purchases/purchase_providers.dart' show anyMoneyProvider;
import '../purchases/purchase_text.dart';
import '../stock/stock_text.dart';
import '../sync/hand_in_review.dart';
import 'audit_providers.dart';
import 'audit_user_facts.dart';
import 'pin_session.dart';
import '../year_archive/archive_sync_widgets.dart' show archAuditFacts;
import '../sync/hub_change_widgets.dart' show hubmAuditFacts;
import '../../core/format/region_format.dart';
import '../../core/l10n/languages.dart';

/// The log of sensitive actions: when, what, on which product. Opened from
/// the settings after the PIN (the caller asks for it — this screen only
/// shows).
class AuditLogScreen extends ConsumerWidget {
  const AuditLogScreen({super.key});

  static const List<ArchivePeriod> periods = [
    ArchivePeriod.all,
    ArchivePeriod.today,
    ArchivePeriod.thisWeek,
    ArchivePeriod.thisMonth,
    ArchivePeriod.custom,
  ];

  static String _periodLabel(AppLocalizations l10n, ArchivePeriod period) =>
      switch (period) {
        ArchivePeriod.all => l10n.periodAll,
        ArchivePeriod.today => l10n.periodToday,
        ArchivePeriod.yesterday => l10n.periodYesterday,
        ArchivePeriod.thisWeek => l10n.periodThisWeek,
        ArchivePeriod.thisMonth => l10n.periodThisMonth,
        ArchivePeriod.custom => l10n.periodCustom,
      };

  Future<void> _select(
    BuildContext context,
    WidgetRef ref,
    ArchivePeriod value,
  ) async {
    if (value != ArchivePeriod.custom) {
      ref.read(auditPeriodProvider.notifier).setPreset(value);
      return;
    }
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 1, now.month, now.day),
    );
    if (picked == null || !context.mounted) return;
    ref
        .read(auditPeriodProvider.notifier)
        .setCustomRange(picked.start, picked.end);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final period = ref.watch(auditPeriodProvider);
    final log = ref.watch(auditLogProvider);
    final range = period.range;
    final locale = ref.watch(appLocaleProvider).languageCode;
    final dates = shortDateFormat(locale);

    return PinGuardedRoute(
      child: Scaffold(
      appBar: AppBar(title: Text(l10n.auditLogTitle)),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(
              children: [
                for (final value in periods) ...[
                  if (value != periods.first) const SizedBox(width: 8),
                  ChoiceChip(
                    key: ValueKey('audit-period-${value.name}'),
                    label: Text(_periodLabel(l10n, value)),
                    selected: period.preset == value,
                    onSelected: (_) => _select(context, ref, value),
                  ),
                ],
              ],
            ),
          ),
          // Whose lines (app 1.3.0) — only in a shop that has users.
          const _AuditUserFilter(),
          if (range != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  l10n.periodRangeLabel(
                    dates.format(range.from),
                    dates.format(range.to.subtract(const Duration(days: 1))),
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
          Expanded(
            child: log.when(
              skipLoadingOnReload: true,
              loading: () => const SizedBox.shrink(),
              error: (e, stack) => LoadErrorView(e, stack),
              data: (data) => data.entries.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          l10n.auditEmpty,
                          key: const ValueKey('audit-empty'),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : ListView.separated(
                      key: const ValueKey('audit-list'),
                      padding: const EdgeInsets.only(bottom: 24),
                      itemCount: data.entries.length + (data.hasMore ? 1 : 0),
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        if (index >= data.entries.length) {
                          return Padding(
                            padding: const EdgeInsets.all(12),
                            child: OutlinedButton(
                              key: const ValueKey('audit-load-more'),
                              onPressed: () => ref
                                  .read(auditLogProvider.notifier)
                                  .loadMore(),
                              child: Text(l10n.loadMore),
                            ),
                          );
                        }
                        return _AuditTile(entry: data.entries[index]);
                      },
                    ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}

/// "All users" and one chip per user the shop has or had. Not there at all
/// in a shop without users.
class _AuditUserFilter extends ConsumerWidget {
  const _AuditUserFilter();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final users = ref.watch(auditUsersProvider).value ?? const [];
    if (users.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final selected = ref.watch(auditUserFilterProvider);
    void select(int? userId) =>
        ref.read(auditUserFilterProvider.notifier).select(userId);
    return SingleChildScrollView(
      key: const ValueKey('audit-user-filter'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(
        children: [
          ChoiceChip(
            key: const ValueKey('audit-user-all'),
            label: Text(l10n.auditUserFilterAll),
            selected: selected == null,
            onSelected: (_) => select(null),
          ),
          for (final user in users) ...[
            const SizedBox(width: 8),
            ChoiceChip(
              key: ValueKey('audit-user-${user.id}'),
              label: Text(user.name),
              selected: selected == user.id,
              onSelected: (_) => select(user.id),
            ),
          ],
        ],
      ),
    );
  }
}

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
      AuditAction.purchaseReturn => l10n.purAuditReturn,
      AuditAction.supplierReversal => l10n.purAuditReversal,
      AuditAction.supplierAdjustment => l10n.purAuditAdjustment,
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
      // Written by a newer version of the app: show what was stored.
      null => action,
    };

IconData _auditIcon(String action) => switch (AuditAction.fromDb(action)) {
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
      AuditAction.purchaseVoid => Icons.block,
      AuditAction.purchaseReturn => Icons.assignment_return_outlined,
      AuditAction.supplierReversal => Icons.undo,
      AuditAction.supplierAdjustment => Icons.tune,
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
      null => Icons.info_outline,
    };

class _AuditTile extends ConsumerWidget {
  const _AuditTile({required this.entry});

  final AuditEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);
    final details = entry.details;
    String number(Object? value) =>
        formatMinor(value as int, decimals: 0, locale: locale);
    // A document number: the log keeps the one the document is stored
    // under, a person reads the one of its device's own series — with the
    // prefix of that device ("B-17"; `AuditEntry.documentPrefixes`), so a
    // line never names two papers at once. [key] is the key of the details
    // the stored number is under.
    String documentNo(String key) => documentNumber(
          number(seriesNumberOf(details[key] as int)),
          entry.documentPrefix(key),
        );

    // Small facts, each its own piece: a count, the card's last digits, the
    // invoice, the reason that was typed.
    // Debt actions carry the customer and base-currency amounts.
    final base = ref.watch(baseCurrencyProvider).value;
    String amount(Object? value) => formatMinor(
          (value as int).abs(),
          decimals: base?.decimalPlaces ?? 0,
          locale: locale,
          symbol: base == null
              ? ''
              : (base.symbol.isEmpty ? base.code : base.symbol),
        );
    final facts = <String>[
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
      if (details['amount'] is int) amount(details['amount']),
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
        currencies: ref.watch(currenciesProvider).value ?? const [],
      ),
      // Customers across devices (app 1.4.3): who was merged with whom,
      // until when a twice-renewed account is paid.
      ...custAuditFacts(l10n, entry, locale: locale),
      // A removed device's hand-in (app 1.4.3): what came, how much.
      ...handInAuditFacts(l10n, entry, locale: locale),
      // Stock (app 2.0.0): how many, in which unit, why.
      ...stockAuditFacts(l10n, entry, locale: locale),
      // Purchases and suppliers (app 2.0.1): which paper, whose, how much.
      ...purchaseAuditFacts(l10n, entry, ref.watch(anyMoneyProvider)),
      if (!isStockAudit(entry) &&
          details['reason'] is String &&
          (details['reason'] as String).isNotEmpty)
        l10n.auditDetailReason(details['reason'] as String),
    ];

    return ListTile(
      key: ValueKey('audit-${entry.id}'),
      leading: Icon(_auditIcon(entry.action)),
      title: Text(
        handInAuditTitle(l10n, entry) ?? auditActionLabel(l10n, entry.action),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (facts.isNotEmpty) Text(facts.join(' · ')),
          // WHO (app 1.3.0): the user who was signed in, in a shop that has
          // users; a line from before it had them says only when.
          Text(
            [
              shortDateFormat(locale)
                  .add_jm()
                  .format(entry.createdAt.toLocal()),
              if (entry.userName case final name?) l10n.auditUserBy(name),
            ].join(' · '),
            key: ValueKey('audit-${entry.id}-when'),
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        ],
      ),
    );
  }
}
