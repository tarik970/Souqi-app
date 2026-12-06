import '../../domain/models/permission.dart';
import '../../l10n/generated/app_localizations.dart';

/// What a permission is called, in the app's language.
String permissionLabel(AppLocalizations l10n, Permission permission) =>
    switch (permission) {
      Permission.sell => l10n.permSell,
      Permission.discount => l10n.permDiscount,
      Permission.changePrice => l10n.permChangePrice,
      Permission.sellBelowCost => l10n.permSellBelowCost,
      Permission.sellOnCredit => l10n.permSellOnCredit,
      Permission.debtPayments => l10n.permDebtPayments,
      Permission.debtAdjust => l10n.permDebtAdjust,
      Permission.returns => l10n.permReturns,
      Permission.voidInvoices => l10n.permVoidInvoices,
      Permission.deleteInvoices => l10n.permDeleteInvoices,
      Permission.viewCostProfit => l10n.permViewCostProfit,
      Permission.viewStatistics => l10n.permViewStatistics,
      Permission.viewArchive => l10n.permViewArchive,
      Permission.manageProducts => l10n.permManageProducts,
      Permission.bulkPriceCost => l10n.permBulkPriceCost,
      Permission.manageCustomers => l10n.permManageCustomers,
      Permission.cardCodes => l10n.permCardCodes,
      Permission.expenses => l10n.permExpenses,
      Permission.shifts => l10n.permShifts,
      Permission.cashInOut => l10n.permCashInOut,
      Permission.manageShifts => l10n.permManageShifts,
      Permission.settings => l10n.permSettings,
      Permission.backupRestore => l10n.permBackupRestore,
      Permission.manageUsers => l10n.permManageUsers,
    };

/// A role's name: the shop's own, or — for a preset the shop never renamed —
/// the built-in one in the app's language.
String roleLabel(AppLocalizations l10n, Role? role) {
  if (role == null) return '';
  final own = role.name?.trim() ?? '';
  if (own.isNotEmpty) return own;
  return switch (role.presetKey) {
    RolePreset.owner => l10n.roleOwner,
    RolePreset.manager => l10n.roleManager,
    RolePreset.cashier => l10n.roleCashier,
    _ => '',
  };
}
