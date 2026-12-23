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
      Permission.sellPartial => l10n.prmPermSellPartial,
      Permission.viewDebts => l10n.prmPermViewDebts,
      Permission.viewCustomers => l10n.prmPermViewCustomers,
      Permission.addCustomers => l10n.prmPermAddCustomers,
      Permission.addProducts => l10n.prmPermAddProducts,
      Permission.editPrices => l10n.prmPermEditPrices,
      Permission.manageExpenses => l10n.prmPermManageExpenses,
      Permission.closeShift => l10n.prmPermCloseShift,
      Permission.manageDevices => l10n.prmPermManageDevices,
      Permission.correctOthers => l10n.fixPermCorrectOthers,
      Permission.viewStock => l10n.stkPermView,
      Permission.countStock => l10n.stkPermCount,
      Permission.adjustStock => l10n.stkPermAdjust,
      Permission.sellBelowStock => l10n.stkPermSellBelow,
      Permission.receivePurchases => l10n.purPermReceive,
      Permission.manageSuppliers => l10n.purPermSuppliers,
      Permission.paySuppliers => l10n.purPermPay,
      Permission.transferStock => l10n.locPermTransfer,
      Permission.approveStocktake => l10n.locPermApprove,
      Permission.viewActivityLog => l10n.actPerm,
      Permission.openDrawer => l10n.drwPerm,
    };

/// The heading of a group of permissions in the role editor.
String permissionGroupLabel(AppLocalizations l10n, PermissionGroup group) =>
    switch (group) {
      PermissionGroup.selling => l10n.prmGroupSelling,
      PermissionGroup.invoices => l10n.prmGroupInvoices,
      PermissionGroup.debts => l10n.prmGroupDebts,
      PermissionGroup.customers => l10n.prmGroupCustomers,
      PermissionGroup.products => l10n.prmGroupProducts,
      PermissionGroup.stock => l10n.licenseFeatureInventory,
      PermissionGroup.cards => l10n.prmGroupCards,
      PermissionGroup.expenses => l10n.prmGroupExpenses,
      PermissionGroup.shifts => l10n.prmGroupShifts,
      PermissionGroup.reports => l10n.prmGroupReports,
      PermissionGroup.admin => l10n.prmGroupAdmin,
    };

/// A list a role may see in part.
String scopeAreaLabel(AppLocalizations l10n, ScopeArea area) => switch (area) {
      ScopeArea.invoices => l10n.prmScopeInvoices,
      ScopeArea.returns => l10n.prmScopeReturns,
      ScopeArea.payments => l10n.prmScopePayments,
      ScopeArea.shifts => l10n.prmScopeShifts,
      ScopeArea.expenses => l10n.prmScopeExpenses,
      ScopeArea.stock => l10n.locScopeStock,
    };

/// How much of a list a role sees.
String dataScopeLabel(AppLocalizations l10n, DataScope scope) =>
    switch (scope) {
      DataScope.all => l10n.prmScopeAll,
      DataScope.device => l10n.prmScopeDevice,
      DataScope.own => l10n.prmScopeOwn,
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
