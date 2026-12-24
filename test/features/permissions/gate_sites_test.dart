import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/domain/models/permission.dart';

/// EVERY GATE NAMES ITS PERMISSION (app 1.3.0).
///
/// In a shop with users, a gate that names no permission is the Owner's
/// alone — right for the PIN itself and the audit log, wrong for a return
/// or a backup. This reads the source of the screens and holds each gate
/// to the permission it was given: `requirePin` / `requirePinIfSet` /
/// `ensurePinIsSet`, `authorize`, and the screen locks. A gate that is
/// added, removed or pointed at another permission fails here until the
/// table says so too — the table IS the permission matrix of the code.
///
/// A gate that names SEVERAL permissions (app 1.4.5: one or the other,
/// by what is being done — a new customer or a change to one) is written
/// `a+b`, in the order the code names them.
///
/// What a gate DOES with its permission is `authorize_matrix_test.dart`.
void main() {
  // file (under lib/features) → the gates in it, top to bottom.
  // `-` = names no permission: Owner only (or a gate of its own kind, or
  // one that is handed its permission by its caller).
  const table = <String, List<String>>{
    // ---- Selling ----------------------------------------------------------
    'sale/sale_screen.dart': [
      'authorize:changePrice', // a new item's price is typed
      'authorize:addProducts', // …with a barcode: a product is made
      'authorize:manageProducts', // a barcode onto a saved product
      'authorize:changePrice', // quick item
      'authorize:discount', // above the role's maximum
      'authorize:sell', // Save
      'authorize:sellOnCredit', // Credit asked for with neither credit right
      'authorize:sellBelowCost', // Save, a line below its cost
      'authorizeBy:sellBelowStock', // Save, more than in stock (2.0.0)
      'requirePin:-', // …in a shop without users: its PIN
      'authorize:expenses', // "Record an expense" from the sale
      'authorize:changePrice', // another price level for the sale
    ],
    'invoice/cash_drawer.dart': ['authorizeBy:openDrawer'], // by hand (2.0.5)
    'sale/quantity_sheet.dart': ['authorize:changePrice'],
    'sale/payment_sheet.dart': [
      'authorizeBy:sellOnCredit+sellPartial', // fully on credit / a part
      'requirePin:manageCustomers', // over the customer's limit
    ],
    'currencies/update_rate_dialog.dart': ['authorize:editPrices'],
    // ---- Debts ------------------------------------------------------------
    'debts/debt_providers.dart': ['requirePin:viewDebts'], // opening them
    'debts/payment_form_screen.dart': [
      'authorize:debtPayments', // taking a payment
      'DebtLockGate:-',
    ],
    'debts/debt_actions.dart': ['requirePin:debtAdjust'], // reverse
    'debts/entry_form_screen.dart': [
      'requirePin:debtAdjust', // adjustment
      'authorize:debtAdjust', // manual debt, opening balance
      'DebtLockGate:-',
    ],
    'debts/opening_balances_screen.dart': [
      'authorize:debtAdjust',
      'DebtLockGate:-',
    ],
    'debts/payments_screen.dart': ['DebtLockGate:-'],
    'debts/debt_settings.dart': ['ensurePinIsSet:settings', 'requirePin:settings'],
    'debts/report/debt_report_settings_screen.dart': ['requirePin:settings'],
    // ---- Returns, voids, deleting -----------------------------------------
    'returns/return_items_screen.dart': ['requirePinIfSet:returns'],
    'returns/void_flow.dart': ['requirePinIfSet:voidInvoices'],
    // Another user's sale, in front of either (app 1.4.6).
    'returns/others_sale.dart': ['authorizeBy:correctOthers'],
    'returns/void_settings.dart': ['requirePinIfSet:settings'],
    'archive/archive_screen.dart': [
      'AdminLockGate:viewArchive',
      'authorize:deleteInvoices',
    ],
    'archive/invoice_detail_screen.dart': ['authorize:deleteInvoices'],
    'settings/retention_tile.dart': ['authorize:deleteInvoices'],
    'year_archive/year_archive_screen.dart': [
      'requirePinIfSet:deleteInvoices', // archive a year
      'authorize:backupRestore', // open an archive file
    ],
    // ---- The owner's figures ----------------------------------------------
    'profit/profit_screen.dart': ['AdminLockGate:viewCostProfit'],
    'profit/invoice_profit_tile.dart': [
      'requireAdminAccess:viewCostProfit',
      'adminSessionOf:viewCostProfit',
    ],
    'stats/stats_screen.dart': ['AdminLockGate:viewStatistics'],
    'daily_summary/daily_summary_screen.dart': [
      'requireAdminAccess:viewStatistics',
      'AdminLockGate:viewStatistics',
    ],
    'daily_summary/daily_summary_settings_section.dart': [
      'requirePinIfSet:settings',
    ],
    // ---- Products and prices ----------------------------------------------
    'products/product_form_screen.dart': [
      'authorize:addProducts', // a new product
      'authorize:editPrices', // a price of a saved one
      'authorize:manageProducts', // anything else of a saved one
      'adminSessionOf:viewCostProfit',
    ],
    'products/products_screen.dart': [
      'authorize:manageProducts', // favourite
      'authorize:manageProducts', // delete
    ],
    'products/package_edit_screen.dart': ['authorize:manageProducts'],
    'products/merge_duplicates_screen.dart': ['requirePinIfSet:manageProducts'],
    'units/units_screen.dart': [
      'authorize:manageProducts',
      'authorize:manageProducts',
    ],
    'pricing/price_levels_screen.dart': ['requirePinIfSet:manageProducts'],
    'products/bulk_price_screen.dart': [
      'requirePinIfSet:bulkPriceCost',
      'requirePinIfSet:bulkPriceCost',
    ],
    'products/bulk_cost_screen.dart': [
      'requireAdminAccess:bulkPriceCost',
      'requirePinIfSet:bulkPriceCost',
      'requirePinIfSet:bulkPriceCost',
    ],
    // ---- Stock (app 2.0.0) -------------------------------------------------
    'stock/stock_list_screen.dart': [
      'authorize:viewStock', // the tile, the home card
      'authorize:countStock', // "Count"
      'requireAdminAccess:viewCostProfit', // the stock value
    ],
    'stock/stock_product_screen.dart': [
      'authorize:adjustStock', // "I counted…"
      'authorizeBy:adjustStock', // a write-off
      'authorizeBy:adjustStock', // …taken back
      'authorize:adjustStock', // the minimum
      'authorize:manageProducts', // its supplier, chosen (2.0.6)…
      'authorize:manageProducts', // …or none
    ],
    'stock/stock_count_screen.dart': [
      'authorize:manageProducts', // a barcode onto a saved product
      'requireAdminAccess:viewCostProfit', // the cost…
      'authorize:manageProducts', // …is the product edited
    ],
    'stock/stock_value_screen.dart': ['AdminLockGate:viewCostProfit'],
    // ---- Several locations (app 2.0.2) ------------------------------------
    'stock/transfer_screens.dart': [
      'authorize:viewStock', // the transfers
      'authorize:transferStock', // "Send"
      'authorize:transferStock', // receive, cancel, what became of it
    ],
    'stock/stocktake_screens.dart': [
      'authorize:viewStock', // the stocktakes
      'authorize:approveStocktake', // "New stocktake"
      'authorize:countStock', // "Count"
      'authorize:approveStocktake', // the review
      'authorize:approveStocktake', // cancel
    ],
    'stock/place_report_screen.dart': ['authorize:viewStock'],
    'stock/location_screens.dart': [], // inside the settings
    // ---- Orders, expiry, reports, the import (app 2.0.6) -------------------
    'purchases/order_screens.dart': [
      'authorize:receivePurchases', // "What to order"
      'authorizeBy:receivePurchases', // an order cancelled
    ],
    'purchases/order_edit_screen.dart': [], // behind "What to order"
    'stock/expiry_screen.dart': [
      'authorize:viewStock', // "Expires soon"
      'authorizeBy:adjustStock', // "Write off"
    ],
    'stock/stock_report_screens.dart': [
      'authorize:viewStock', // the reports
      'requireAdminAccess:viewCostProfit', // purchases, price history
      'authorize:paySuppliers', // what is owed
    ],
    'products/import_screen.dart': [
      'authorize:manageProducts', // the page
      'requirePinIfSet:bulkPriceCost', // the import
      'requirePinIfSet:bulkPriceCost', // …taken back
      'requirePinIfSet:bulkPriceCost', // …gone on with
    ],
    // ---- Groups, purchases, suppliers (app 2.0.1) --------------------------
    'products/product_groups_screen.dart': ['authorize:manageProducts'],
    'products/correct_cost.dart': [
      'requireAdminAccess:viewCostProfit',
      'authorize:manageProducts',
    ],
    'purchases/purchases_screen.dart': [
      'authorize:receivePurchases', // …unless the user may pay suppliers
    ],
    'purchases/purchase_form_screen.dart': [
      'authorize:receivePurchases',
      'authorize:manageProducts', // a barcode onto a saved product
    ],
    'purchases/purchase_detail_screen.dart': [
      'authorize:receivePurchases', // a kept correction goes on (2.0.2)
      'authorizeBy:receivePurchases', // void, correct, return
      'requireOwnerPin:-', // "Void anyway": the owner alone (2.0.4)
      'requireOwnerPin:-', // "Correct anyway" (2.0.5)
      'authorize:cardCodes', // the codes of the cards that came
    ],
    'purchases/changed_costs_screen.dart': ['authorize:editPrices'],
    'purchases/supplier_form_screen.dart': ['authorize:manageSuppliers'],
    'purchases/supplier_account_screen.dart': [
      'authorize:paySuppliers', // "Pay"
      'authorizeBy:manageSuppliers', // the balance
      'authorizeBy:paySuppliers+manageSuppliers', // an entry cancelled
      'authorize:paySuppliers', // the statement
    ],
    'purchases/supplier_merge_actions.dart': [
      'authorizeBy:manageSuppliers', // a merge and its undo
      'requirePinIfSet:-', // …the owner's PIN in a shop without users
    ],
    'purchases/to_pay_screen.dart': ['authorize:paySuppliers'],
    // ---- Customers --------------------------------------------------------
    'home/home_screen.dart': [
      'requireAdminAccess:-', // the tile's own permission, handed on
      'authorize:viewCustomers', // the customers tile
      'requireAdminAccess:settings', // "to review" opens the settings' list
    ],
    // new / a change
    'customers/customer_form_screen.dart': [
      'authorize:addCustomers+manageCustomers',
    ],
    'customers/account_form_screen.dart': [
      'authorize:addCustomers+manageCustomers',
    ],
    'customers/customer_detail_screen.dart': [
      'authorize:manageCustomers',
      'DebtLockGate:-',
    ],
    'customers/special_prices_screen.dart': [
      'requirePinIfSet:manageCustomers',
      'requirePinIfSet:manageCustomers',
    ],
    // ---- Card codes -------------------------------------------------------
    'vouchers/add_batch_screen.dart': ['ensurePinIsSet:cardCodes'],
    'vouchers/card_stock_screen.dart': ['requirePin:cardCodes'],
    'vouchers/code_widgets.dart': ['requirePin:cardCodes', 'requirePin:cardCodes'],
    'vouchers/expired_codes_screen.dart': ['requirePin:cardCodes'],
    'vouchers/product_stock_screen.dart': [
      'requirePin:cardCodes',
      'requirePin:cardCodes',
      'requirePin:cardCodes',
    ],
    'invoice/invoice_actions.dart': ['requirePin:cardCodes'], // reprint codes
    'settings/about_screen.dart': ['ensurePinIsSet:cardCodes'],
    // ---- Expenses ---------------------------------------------------------
    'expenses/expenses_screen.dart': [
      'requirePinIfSet:manageExpenses', // edit
      'requirePinIfSet:manageExpenses', // delete
      'authorize:manageExpenses', // the categories, the monthly list
      'AdminLockGate:expenses',
    ],
    // ---- Settings, backup -------------------------------------------------
    'settings/settings_screen.dart': ['AdminLockGate:settings'],
    'invoice/legal_settings_screen.dart': ['requirePinIfSet:settings'],
    'backup/backup_screen.dart': [
      'requirePinIfSet:backupRestore',
      'requirePinIfSet:backupRestore',
      'requirePinIfSet:backupRestore',
      'requirePin:backupRestore',
      'requirePinIfSet:backupRestore',
    ],
    // ---- The Owner's alone ------------------------------------------------
    // Changing the shop PIN.
    'security/security_settings.dart': ['requirePin:-'],
    // ---- The activity log (app 2.0.4) -------------------------------------
    'security/audit_log_screen.dart': [
      'authorizeBy:viewActivityLog', // a shop with users
      'requirePin:-', // …and one without: its PIN
    ],
    'activity/activity_alerts_screen.dart': [
      'requirePinIfSet:viewActivityLog', // the card of the home page
      'requirePinIfSet:settings',
    ],
    'activity/alert_notifier.dart': [
      'requirePinIfSet:viewActivityLog', // a tap on a notification (2.0.5)
    ],
    // Leaving a shop while the main device has not got everything (1.4b).
    // Opening "Devices & sync" is "manage the shop's devices" (app 1.4.5).
    'sync/devices_screen.dart': ['requirePinIfSet:manageDevices'],
    // "Leave the shop" (app 1.4.5: also on "This phone was removed"): the
    // PIN only before work that was never sent is given up — no permission
    // named, an Owner's in a shop with users.
    'sync/leave_shop.dart': ['requirePinIfSet:-'],
    // "Ask for a PIN when the app opens" (app 1.4.5): switched with the PIN.
    'security/app_open_lock.dart': ['ensurePinIsSet:-', 'requirePin:-'],
  };

  final gate = RegExp(
    r'(?<![\w.])(requirePinIfSet|requirePin|requireOwnerPin|ensurePinIsSet|'
    r'authorizeBy|'
    r'authorize|requireAdminAccess|adminSessionOf|AdminLockGate|'
    r'DebtLockGate)\s*\(',
  );
  final declaration = RegExp(r'(Future<[\w?<>]*>|class|>)\s+$');
  final named = RegExp(r'Permission\.(\w+)');

  /// The permissions an entry of the table names (`-` = none).
  Iterable<String> permissionsOf(String entry) =>
      entry.split(':').last.split('+').where((name) => name != '-');

  /// The gates CALLED in [source], with the permission each names.
  List<String> gatesOf(String source) {
    final code = source
        .split(RegExp(r'\r?\n'))
        .map((line) => line.replaceFirst(RegExp(r'//.*$'), ''))
        .join('\n');
    final found = <String>[];
    for (final match in gate.allMatches(code)) {
      final before = code.substring(
        match.start < 40 ? 0 : match.start - 40,
        match.start,
      );
      if (declaration.hasMatch(before)) continue;
      final after = code.substring(
        match.start,
        match.start + 40 > code.length ? code.length : match.start + 40,
      );
      // `const AdminLockGate({` — the constructor, not a use of it.
      if (RegExp(r'const\s+$').hasMatch(before) && after.contains('{')) {
        continue;
      }
      var depth = 0;
      var end = match.end - 1;
      for (; end < code.length; end++) {
        if (code[end] == '(') depth++;
        if (code[end] == ')' && --depth == 0) break;
      }
      final arguments = code.substring(match.end - 1, end + 1);
      final permissions = [
        for (final name in named.allMatches(arguments)) name.group(1)!,
      ];
      found.add(
        '${match.group(1)}:'
        '${permissions.isEmpty ? '-' : permissions.join('+')}',
      );
    }
    return found;
  }

  test('the scanner reads a gate, its permission, and skips declarations',
      () {
    expect(
      gatesOf('''
Future<bool> requirePin(BuildContext context) async => true;
class AdminLockGate extends StatelessWidget {
  const AdminLockGate({super.key});
}
void f() async {
  // requirePin(context) in a comment
  if (!await requirePinIfSet(
    context,
    reason: l10n.x(a(b)),
    permission: Permission.returns,
  )) return;
  await authorize(context, Permission.sell);
  await requirePin(context);
  const AdminLockGate(permission: Permission.settings, child: x);
  await authorize(
    context,
    isNew ? Permission.addCustomers : Permission.manageCustomers,
  );
}
'''),
      [
        'requirePinIfSet:returns',
        'authorize:sell',
        'requirePin:-',
        'AdminLockGate:settings',
        'authorize:addCustomers+manageCustomers',
      ],
    );
  });

  for (final MapEntry(key: file, value: expected) in table.entries) {
    test('gates of $file', () {
      final source = File('lib/features/$file').readAsStringSync();
      expect(gatesOf(source), expected);
    });
  }

  test('every permission a gate can name is one of the matrix', () {
    final names = {for (final p in Permission.values) p.name};
    for (final gates in table.values) {
      for (final entry in gates) {
        for (final permission in permissionsOf(entry)) {
          expect(names, contains(permission));
        }
      }
    }
  });

  test('every permission of the matrix that belongs to a screen action has '
      'a gate (shifts and users are in their own features)', () {
    final gated = {
      for (final gates in table.values)
        for (final entry in gates) ...permissionsOf(entry),
    };
    const elsewhere = {
      // lib/features/shifts
      Permission.shifts,
      Permission.closeShift,
      Permission.cashInOut,
      Permission.manageShifts,
      // lib/features/users
      Permission.manageUsers,
    };
    for (final permission in Permission.values) {
      if (elsewhere.contains(permission)) continue;
      expect(gated, contains(permission.name), reason: permission.name);
    }
  });
}
