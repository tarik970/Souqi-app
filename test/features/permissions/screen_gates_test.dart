import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/domain/models/currency.dart';
import 'package:souqi/features/archive/invoice_detail_screen.dart';
import 'package:souqi/features/currencies/update_rate_dialog.dart';
import 'package:souqi/features/customers/customer_form_screen.dart';
import 'package:souqi/features/expenses/expense_form_screen.dart';
import 'package:souqi/features/products/products_screen.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/features/units/units_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/db_test_utils.dart';
import 'permissions_test_kit.dart';

/// THE GATES OF THE SCREENS (app 1.3.0), a real screen for each kind: the
/// cashier is stopped where the write would happen, a manager's PIN lets
/// that one write through, and the row then carries the CASHIER — the
/// manager allowed it, the cashier did it. (That each gate names the right
/// permission is `gate_sites_test.dart`; the sale is
/// `sale_permissions_test.dart`.)
void main() {
  setUpAll(sqfliteFfiInit);

  late PermShop shop;
  setUp(() async => shop = await PermShop.open());
  tearDown(() async {
    FeatureGate.reset();
    await shop.close();
  });

  Future<List<Map<String, Object?>>> rows(WidgetTester tester, String table) =>
      onDb(tester, () => shop.database.db.query(table, orderBy: 'id'));

  permTest('manage products: deleting a product and starring it',
      (tester) async {
    await tester.runAsync(
      () => insertProduct(shop.database.db, name: 'Tea'),
    );
    await pumpAs(
      tester,
      shop.database,
      const ProductsScreen(),
      userId: shop.cashier.id,
    );
    expect(find.text('Tea'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.star_border));
    await animated(tester);
    expect(overrideDialog, findsOneWidget);
    await cancelOverride(tester);
    expect((await rows(tester, 'products')).single['is_favorite'], 0);

    // The product's own menu (the app bar has one too).
    await tester.tap(
      find.descendant(
        of: find.byType(ListTile),
        matching: find.byType(PopupMenuButton<void>),
      ),
    );
    await animated(tester);
    await tester.tap(find.text('Delete'));
    await animated(tester);
    // "Ask a manager" comes BEFORE "Delete this product?".
    expect(overrideDialog, findsOneWidget);
    expect(find.text('Delete product?'), findsNothing);
    await cancelOverride(tester);
    expect(await rows(tester, 'products'), hasLength(1));

    // The product's own menu (the app bar has one too).
    await tester.tap(
      find.descendant(
        of: find.byType(ListTile),
        matching: find.byType(PopupMenuButton<void>),
      ),
    );
    await animated(tester);
    await tester.tap(find.text('Delete'));
    await animated(tester);
    await approve(tester, managerPin, approverName: 'Mona');
    // Now the app's own question, as always.
    expect(find.byType(AlertDialog), findsOneWidget);
    final log = await onDb(tester, shop.overrides);
    expect(log.single['permission'], 'manageProducts');
  });

  permTest('manage products: a new unit', (tester) async {
    await pumpAs(
      tester,
      shop.database,
      const UnitsScreen(),
      userId: shop.cashier.id,
    );
    final before = (await rows(tester, 'units')).length;
    await tester.tap(find.byType(FloatingActionButton));
    await animated(tester);
    expect(overrideDialog, findsOneWidget);
    expect(find.byType(TextField), findsOneWidget); // the PIN, no name yet
    await cancelOverride(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(await rows(tester, 'units'), hasLength(before));
    await unpump(tester);

    // The Manager's role has it: straight to the name.
    await pumpAs(
      tester,
      shop.database,
      const UnitsScreen(),
      userId: shop.manager.id,
    );
    await tester.tap(find.byType(FloatingActionButton));
    await animated(tester);
    expect(overrideDialog, findsNothing);
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  permTest('add customers (its own permission since app 1.4.5): a new '
      'customer is the cashier\'s row, allowed by the manager', (tester) async {
    await pumpAs(
      tester,
      shop.database,
      const CustomerFormScreen(),
      userId: shop.cashier.id,
    );
    await tester.enterText(
      find.byKey(const ValueKey('customer-name-field')),
      'Ahmad',
    );
    await reach(tester, find.byKey(const ValueKey('customer-save')));
    await tester.tap(find.byKey(const ValueKey('customer-save')));
    await animated(tester);
    expect(overrideDialog, findsOneWidget);
    await cancelOverride(tester);
    expect(await rows(tester, 'customers'), isEmpty);

    await tester.tap(find.byKey(const ValueKey('customer-save')));
    await animated(tester);
    await approve(tester, managerPin, approverName: 'Mona');
    await settle(tester, 30);
    final customer = (await rows(tester, 'customers')).single;
    expect(customer['name'], 'Ahmad');
    expect(customer['created_by_user_id'], shop.cashier.id);
    // Whoever is signed in did not change with the manager's PIN.
    expect(
      await onDb(
        tester,
        () async =>
            (await SyncRepository(shop.database.db).currentUserId()) ?? -1,
      ),
      shop.cashier.id,
    );
    final log = await onDb(tester, shop.overrides);
    expect(log.single['permission'], 'addCustomers');
    expect(log.single['approved_by'], 'Mona');
  });

  permTest('"Add customers" without "Edit customers": a new customer is '
      'saved unasked; changing one asks a manager, by its own name',
      (tester) async {
    final nameField = find.byKey(const ValueKey('customer-name-field'));
    final save = find.byKey(const ValueKey('customer-save'));
    await tester.runAsync(
      () => shop.setRole(RolePreset.cashier, add: {Permission.addCustomers}),
    );
    await pumpAs(
      tester,
      shop.database,
      const CustomerFormScreen(),
      userId: shop.cashier.id,
    );
    await tester.enterText(nameField, 'Ahmad');
    await reach(tester, save);
    await tester.tap(save);
    await settle(tester, 30);
    expect(overrideDialog, findsNothing);
    final added = (await rows(tester, 'customers')).single;
    expect(added['name'], 'Ahmad');
    expect(added['created_by_user_id'], shop.cashier.id);
    expect(await onDb(tester, shop.overrides), isEmpty);
    await unpump(tester);

    // The same cashier changes the name: that is "Edit customers".
    final customer = await onDb(
      tester,
      () async => (await CustomerRepository(shop.database.db)
          .getById(added['id']! as int))!,
    );
    await pumpAs(
      tester,
      shop.database,
      CustomerFormScreen(customer: customer),
      userId: shop.cashier.id,
    );
    await tester.enterText(nameField, 'Ahmad Ali');
    await reach(tester, save);
    await tester.tap(save);
    await animated(tester);
    expect(overrideDialog, findsOneWidget);
    await cancelOverride(tester);
    expect((await rows(tester, 'customers')).single['name'], 'Ahmad');

    await tester.tap(save);
    await animated(tester);
    await approve(tester, managerPin, approverName: 'Mona');
    await settle(tester, 30);
    expect((await rows(tester, 'customers')).single['name'], 'Ahmad Ali');
    final log = await onDb(tester, shop.overrides);
    expect(log.single['permission'], 'manageCustomers');
  });

  permTest('delete invoices: one invoice from its page — the Manager is '
      'stopped too (the default matrix), the Owner is not', (tester) async {
    final id = await tester.runAsync(() async {
      final id = await insertInvoice(shop.database.db, invoiceNo: 1);
      await insertInvoiceItem(shop.database.db, invoiceId: id);
      return id;
    });
    await pumpAs(
      tester,
      shop.database,
      InvoiceDetailScreen(invoiceId: id!),
      userId: shop.manager.id,
    );
    await tester.tap(find.byIcon(Icons.delete_outline));
    await animated(tester);
    expect(overrideDialog, findsOneWidget);
    expect(find.byKey(const ValueKey('delete-invoice-dialog')), findsNothing);
    // Only the Owner can allow it.
    expect(find.textContaining('Tarek ·'), findsOneWidget);
    await cancelOverride(tester);
    expect(await rows(tester, 'invoices'), hasLength(1));
    await unpump(tester);

    await pumpAs(
      tester,
      shop.database,
      InvoiceDetailScreen(invoiceId: id),
      userId: shop.owner.id,
    );
    await tester.tap(find.byIcon(Icons.delete_outline));
    await animated(tester);
    expect(overrideDialog, findsNothing);
    expect(find.byKey(const ValueKey('delete-invoice-dialog')), findsOneWidget);
  });

  permTest('a rate is a price: the cashier asks, whoever manages products '
      'or is in the settings by right does not', (tester) async {
    const usd = Currency(
      code: 'USD',
      nameAr: 'دولار',
      nameEn: 'Dollar',
      symbol: r'$',
      decimalPlaces: 2,
      rate: RateFraction(15000, 1),
    );
    const home = Scaffold(key: ValueKey('host'), body: SizedBox.expand());
    BuildContext host() => tester.element(find.byKey(const ValueKey('host')));

    await pumpAs(tester, shop.database, home, userId: shop.cashier.id);
    bool? saved;
    showUpdateRateDialog(host(), currency: usd, baseCode: 'SYP')
        .then((value) => saved = value);
    await animated(tester);
    expect(overrideDialog, findsOneWidget);
    expect(find.byType(UpdateRateDialog), findsNothing);
    await cancelOverride(tester);
    expect(saved, isFalse);
    await unpump(tester);

    await pumpAs(tester, shop.database, home, userId: shop.manager.id);
    showUpdateRateDialog(host(), currency: usd, baseCode: 'SYP');
    await animated(tester);
    expect(overrideDialog, findsNothing);
    expect(find.byType(UpdateRateDialog), findsOneWidget);
  });

  permTest('"Record an expense" in the sale\'s menu', (tester) async {
    FeatureGate.switchOn([Feature.profit]);
    await pumpAs(
      tester,
      shop.database,
      const SaleScreen(),
      userId: shop.cashier.id,
    );
    await tester.tap(find.byType(PopupMenuButton<void>));
    await animated(tester);
    await tester.tap(find.byKey(const ValueKey('sale-menu-expense')));
    await animated(tester);
    expect(overrideDialog, findsOneWidget);
    expect(find.byType(ExpenseFormScreen), findsNothing);
    await approve(tester, managerPin, approverName: 'Mona');
    await animated(tester);
    expect(find.byType(ExpenseFormScreen), findsOneWidget);
  });

  permTest('what was written after an override is still the cashier\'s: an '
      'invoice, a payment', (tester) async {
    await pumpAs(
      tester,
      shop.database,
      const CustomerFormScreen(),
      userId: shop.cashier.id,
    );
    await tester.enterText(
      find.byKey(const ValueKey('customer-name-field')),
      'Ahmad',
    );
    await reach(tester, find.byKey(const ValueKey('customer-save')));
    await tester.tap(find.byKey(const ValueKey('customer-save')));
    await animated(tester);
    await approve(tester, ownerPin, approverName: 'Tarek');
    await settle(tester, 30);
    final customerId = (await rows(tester, 'customers')).single['id']! as int;

    // The next rows of this session, written the way the app writes them
    // (the database stamps whoever is signed in).
    await tester.runAsync(() async {
      final db = shop.database.db;
      final now = DateTime.now().millisecondsSinceEpoch;
      await insertInvoice(db, invoiceNo: 1);
      await db.insert('debt_transactions', {
        'customer_id': customerId,
        'type': 'PAYMENT',
        'direction': -1,
        'amount_base_minor': 500,
        'payment_method': 'CASH',
        'receipt_no': 1,
        'created_at': now,
        'recorded_at': now,
      });
    });
    expect(
      (await rows(tester, 'invoices')).single['created_by_user_id'],
      shop.cashier.id,
    );
    expect((await rows(tester, 'invoices')).single['cashier_name'], 'Sami');
    final payment = (await rows(tester, 'debt_transactions')).single;
    expect(payment['created_by_user_id'], shop.cashier.id);
    expect(payment['cashier_name'], 'Sami');
  });
}
