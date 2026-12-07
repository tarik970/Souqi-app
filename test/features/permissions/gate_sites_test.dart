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
/// What a gate DOES with its permission is `authorize_matrix_test.dart`.
void main() {
  // file (under lib/features) → the gates in it, top to bottom.
  // `-` = names no permission: Owner only (or a gate of its own kind).
  const table = <String, List<String>>{
    // ---- Selling ----------------------------------------------------------
    'sale/sale_screen.dart': [
      'authorize:changePrice', // a new item's price is typed
      'authorize:manageProducts', // …with a barcode: a product is made
      'authorize:manageProducts', // a barcode onto a saved product
      'authorize:changePrice', // quick item
      'authorize:discount', // above the role's maximum
      'authorize:sell', // Save
      'authorize:sellOnCredit', // Credit / Partial
      'authorize:sellBelowCost', // Save, a line below its cost
      'authorize:expenses', // "Record an expense" from the sale
      'authorize:changePrice', // another price level for the sale
    ],
    'sale/quantity_sheet.dart': ['authorize:changePrice'],
    'sale/payment_sheet.dart': ['requirePin:manageCustomers'], // over limit
    'currencies/update_rate_dialog.dart': ['authorize:manageProducts'],
    // ---- Debts ------------------------------------------------------------
    'debts/debt_providers.dart': ['requirePin:debtPayments'],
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
    'debts/debt_settings.dart': ['ensurePinIsSet:settings', 'requirePin:settings'],
    'debts/report/debt_report_settings_screen.dart': ['requirePin:settings'],
    // ---- Returns, voids, deleting -----------------------------------------
    'returns/return_items_screen.dart': ['requirePinIfSet:returns'],
    'returns/void_flow.dart': ['requirePinIfSet:voidInvoices'],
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
      'authorize:manageProducts',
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
    // ---- Customers --------------------------------------------------------
    'customers/customer_form_screen.dart': ['authorize:manageCustomers'],
    'customers/account_form_screen.dart': ['authorize:manageCustomers'],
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
      'requirePinIfSet:expenses',
      'requirePinIfSet:expenses',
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
    // Changing the shop PIN; opening the audit log.
    'security/security_settings.dart': ['requirePin:-', 'requirePin:-'],
    // The shop's devices: opening "Devices & sync", and leaving a shop
    // while the main device has not got everything (app 1.4b).
    'sync/devices_screen.dart': ['requirePinIfSet:-', 'requirePinIfSet:-'],
  };

  final gate = RegExp(
    r'(?<![\w.])(requirePinIfSet|requirePin|ensurePinIsSet|authorizeBy|'
    r'authorize|requireAdminAccess|adminSessionOf|AdminLockGate|'
    r'DebtLockGate)\s*\(',
  );
  final declaration = RegExp(r'(Future<[\w?<>]*>|class|>)\s+$');
  final named = RegExp(r'Permission\.(\w+)');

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
      final permission = named.firstMatch(arguments)?.group(1);
      found.add('${match.group(1)}:${permission ?? '-'}');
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
}
'''),
      [
        'requirePinIfSet:returns',
        'authorize:sell',
        'requirePin:-',
        'AdminLockGate:settings',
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
        final permission = entry.split(':').last;
        if (permission != '-') expect(names, contains(permission));
      }
    }
  });

  test('every permission of the matrix that belongs to a screen action has '
      'a gate (shifts and users are in their own features)', () {
    final gated = {
      for (final gates in table.values)
        for (final entry in gates) entry.split(':').last,
    };
    const elsewhere = {
      // lib/features/shifts
      Permission.shifts,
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
