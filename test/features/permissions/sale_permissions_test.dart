import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/sale/discount_sheet.dart';
import 'package:souqi/features/sale/payment_sheet.dart';
import 'package:souqi/features/sale/quantity_sheet.dart';
import 'package:souqi/features/sale/sale_invoice_screen.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/features/users/user_session.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'permissions_test_kit.dart';

/// THE SALE SCREEN IN A SHOP WITH USERS (app 1.3.0), driven for real: what
/// a cashier does without a word, what stops them, what a manager's PIN
/// lets through, and whose name the invoice carries afterwards.
///
/// THE RULE ABOVE ALL: a cash sale by someone who may sell is ONE tap on
/// Save — no dialog, no sheet.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late PermShop shop;
  setUp(() async => shop = await PermShop.open());
  tearDown(() async {
    FeatureGate.reset();
    await shop.close();
  });

  Future<int> product(
    String name, {
    required int priceMinor,
    int? costMinor,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return shop.database.db.insert('products', {
      'name': name,
      'name_norm': name.toLowerCase(),
      'kind': 'GOODS',
      'price_minor': priceMinor,
      'currency_code': 'SYP',
      'cost_minor': costMinor,
      'cost_currency_code': costMinor == null ? null : 'SYP',
      'is_favorite': 1,
      'is_active': 1,
      'created_at': now,
      'updated_at': now,
    });
  }

  Future<void> pumpSale(WidgetTester tester, {required int? userId}) =>
      pumpAs(
        tester,
        shop.database,
        const SaleScreen(),
        userId: userId,
        size: const Size(600, 1200),
      );

  Future<List<Map<String, Object?>>> rows(WidgetTester tester, String table) =>
      onDb(tester, () => shop.database.db.query(table, orderBy: 'id'));

  /// One of [name] into the cart, through the sheet, untouched.
  Future<void> addOne(WidgetTester tester, String name) async {
    await tester.tap(find.text(name));
    await animated(tester);
    expect(find.byType(QuantitySheet), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await animated(tester);
  }

  final save = find.byKey(const ValueKey('sale-save'));

  Future<void> tapSave(WidgetTester tester) async {
    await tester.tap(save);
    await settle(tester, 30);
  }

  Future<void> tapKeys(WidgetTester tester, String digits) async {
    for (final digit in digits.split('')) {
      await tester.tap(find.byKey(ValueKey('keypad-$digit')));
      await tester.pump();
    }
    await settle(tester, 4);
  }

  group('selling', () {
    permTest('a cashier\'s cash sale is ONE tap: no dialog, and the invoice '
        'carries their name', (tester) async {
      await tester.runAsync(() => product('Tea', priceMinor: 1000));
      await pumpSale(tester, userId: shop.cashier.id);
      await addOne(tester, 'Tea');

      await tapSave(tester);
      expect(overrideDialog, findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SaleInvoiceScreen), findsOneWidget);

      final invoice = (await rows(tester, 'invoices')).single;
      expect(invoice['total_minor'], 1000);
      expect(invoice['created_by_user_id'], shop.cashier.id);
      expect(invoice['cashier_name'], 'Sami');
      expect(await onDb(tester, shop.overrides), isEmpty);
    });

    permTest('a user whose role may not sell: Save asks a manager; refused '
        'saves nothing, allowed saves THEIR invoice', (tester) async {
      await tester.runAsync(() async {
        await product('Tea', priceMinor: 1000);
        await shop.setRole(RolePreset.cashier, remove: {Permission.sell});
      });
      await pumpSale(tester, userId: shop.cashier.id);
      await addOne(tester, 'Tea');

      await tapSave(tester);
      expect(overrideDialog, findsOneWidget);
      await cancelOverride(tester);
      expect(find.byType(SaleInvoiceScreen), findsNothing);
      expect(await rows(tester, 'invoices'), isEmpty);

      await tapSave(tester);
      await approve(tester, managerPin, approverName: 'Mona');
      await settle(tester, 30);
      expect(find.byType(SaleInvoiceScreen), findsOneWidget);
      final invoice = (await rows(tester, 'invoices')).single;
      // Allowed by Mona, made by Sami.
      expect(invoice['created_by_user_id'], shop.cashier.id);
      expect(invoice['cashier_name'], 'Sami');
      final log = await onDb(tester, shop.overrides);
      expect(log.single['permission'], 'sell');
      expect(log.single['user'], 'Sami');
      expect(log.single['approved_by'], 'Mona');
    });

    permTest('the Owner and the Manager sell, discount, change a price and '
        'sell on credit without ever being asked', (tester) async {
      await tester.runAsync(() => product('Tea', priceMinor: 1000));
      for (final user in [shop.owner, shop.manager]) {
        await pumpSale(tester, userId: user.id);
        await tester.tap(find.text('Tea'));
        await animated(tester);
        await tester.tap(find.text('Unit price'));
        await settle(tester, 4);
        expect(overrideDialog, findsNothing);
        await tapKeys(tester, '900');
        await tester.tap(find.widgetWithText(FilledButton, 'Add'));
        await animated(tester);
        expect(find.text('1 × 900 ل.س'), findsOneWidget);

        await tester.tap(find.text('Invoice discount'));
        await animated(tester);
        // No limit of their own: nothing is said about one.
        expect(find.byKey(const ValueKey('discount-limit')), findsNothing);
        await tester.tap(find.text('Percent'));
        await settle(tester, 4);
        await tester.enterText(
          find.descendant(
            of: find.byType(DiscountSheet),
            matching: find.byType(TextField),
          ),
          '50',
        );
        await settle(tester, 4);
        await tester.tap(
          find.descendant(
            of: find.byType(DiscountSheet),
            matching: find.widgetWithText(FilledButton, 'Save'),
          ),
        );
        await animated(tester);
        expect(overrideDialog, findsNothing);

        await tester.tap(find.byKey(const ValueKey('sale-credit')));
        await animated(tester);
        expect(overrideDialog, findsNothing);
        expect(find.byType(PaymentSheet), findsOneWidget);
        await unpump(tester);
      }
      expect(await onDb(tester, shop.overrides), isEmpty);
    });
  });

  group('the price', () {
    permTest('a cashier cannot change it: tapping it asks a manager; refused '
        'leaves it alone, allowed opens it for this line — and the catalog '
        'keeps its price', (tester) async {
      await tester.runAsync(() => product('Tea', priceMinor: 1000));
      await pumpSale(tester, userId: shop.cashier.id);

      await tester.tap(find.text('Tea'));
      await animated(tester);
      // Nothing says the product's price will follow: it will not.
      expect(
        find.text('A changed price is also saved to the product when the '
            'invoice is saved'),
        findsNothing,
      );
      await tester.tap(find.text('Unit price'));
      await animated(tester);
      expect(overrideDialog, findsOneWidget);
      await cancelOverride(tester);
      // Still the quantity that is typed into.
      await tapKeys(tester, '2');
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await animated(tester);
      expect(find.text('2 × 1,000 ل.س'), findsOneWidget);

      // The line again, from the cart.
      await tester.tap(
        find.descendant(
          of: find.byType(ListTile),
          matching: find.text('Tea'),
        ),
      );
      await animated(tester);
      await tester.tap(find.text('Unit price'));
      await animated(tester);
      await approve(tester, managerPin, approverName: 'Mona');
      await tapKeys(tester, '800');
      await tester.tap(find.widgetWithText(FilledButton, 'Update'));
      await animated(tester);
      expect(find.text('2 × 800 ل.س'), findsOneWidget);

      await tapSave(tester);
      expect(overrideDialog, findsNothing);
      expect(find.byType(SaleInvoiceScreen), findsOneWidget);
      expect((await rows(tester, 'products')).single['price_minor'], 1000);
      final log = await onDb(tester, shop.overrides);
      expect(log.single['permission'], 'changePrice');
    });

    permTest('a new item typed into the sale is a typed price: asked before '
        'the sheet opens, and it does not become a product', (tester) async {
      await pumpSale(tester, userId: shop.cashier.id);
      await tester.enterText(find.byType(TextField), 'Olives');
      await settle(tester);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await animated(tester);
      expect(overrideDialog, findsOneWidget);
      expect(find.byType(QuantitySheet), findsNothing);
      await cancelOverride(tester);
      expect(find.byType(QuantitySheet), findsNothing);

      // Typed again, as the seller would after fetching the manager.
      await tester.enterText(find.byType(TextField), 'Olives');
      await settle(tester);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await animated(tester);
      await approve(tester, managerPin, approverName: 'Mona');
      expect(find.byType(QuantitySheet), findsOneWidget);
      // The price is open at once — no second question.
      await tapKeys(tester, '700');
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await animated(tester);
      expect(overrideDialog, findsNothing);
      await tapSave(tester);
      expect(find.byType(SaleInvoiceScreen), findsOneWidget);
      // Sold, and no product made of it: that is "manage products".
      expect(await rows(tester, 'products'), isEmpty);
      expect((await rows(tester, 'invoice_items')).single['product_name'],
          'Olives');
    });

    // PERMISSIONS V2 (app 1.4.5): what a new item typed at the sale becomes
    // is "Add products" — until 1.4.4 it was part of "manage products", and
    // a shop had no place to give it without giving the whole catalogue.
    permTest('with "Add products" a new item typed at the sale IS saved as '
        'a product — nothing else of the catalogue is theirs',
        (tester) async {
      await tester.runAsync(
        () => shop.setRole(
          RolePreset.cashier,
          add: {Permission.changePrice, Permission.addProducts},
        ),
      );
      final container = await pumpAs(
        tester,
        shop.database,
        const SaleScreen(),
        userId: shop.cashier.id,
        size: const Size(600, 1200),
      );
      await tester.enterText(find.byType(TextField), 'Olives');
      await settle(tester);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await animated(tester);
      expect(overrideDialog, findsNothing);
      expect(find.byType(QuantitySheet), findsOneWidget);
      await tapKeys(tester, '700');
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await animated(tester);
      await tapSave(tester);
      expect(overrideDialog, findsNothing);
      expect(find.byType(SaleInvoiceScreen), findsOneWidget);

      final made = (await rows(tester, 'products')).single;
      expect(made['name'], 'Olives');
      expect(made['price_minor'], 700);
      expect(made['created_by_user_id'], shop.cashier.id);
      expect(await onDb(tester, shop.overrides), isEmpty);
      final session = container.read(userSessionProvider);
      expect(session.allows(Permission.addProducts), isTrue);
      expect(session.allows(Permission.manageProducts), isFalse);
      expect(session.allows(Permission.editPrices), isFalse);
    });

    permTest('a Manager\'s new item is a product as it always was (the '
        'mapping of the old "manage products")', (tester) async {
      await pumpSale(tester, userId: shop.manager.id);
      await tester.enterText(find.byType(TextField), 'Olives');
      await settle(tester);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await animated(tester);
      expect(overrideDialog, findsNothing);
      await tapKeys(tester, '700');
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await animated(tester);
      await tapSave(tester);
      expect(find.byType(SaleInvoiceScreen), findsOneWidget);
      expect((await rows(tester, 'products')).single['name'], 'Olives');
    });
  });

  group('the discount', () {
    Future<void> openDiscount(WidgetTester tester) async {
      // The button reads "Invoice discount" until there is one, then
      // "Discount − 50 …".
      final unset = find.text('Invoice discount');
      await tester.tap(
        unset.evaluate().isNotEmpty
            ? unset
            : find.textContaining('Discount − '),
      );
      await animated(tester);
      expect(find.byType(DiscountSheet), findsOneWidget);
    }

    Future<void> typePercent(WidgetTester tester, String percent) async {
      await tester.tap(find.text('Percent'));
      await settle(tester, 4);
      await tester.enterText(
        find.descendant(
          of: find.byType(DiscountSheet),
          matching: find.byType(TextField),
        ),
        percent,
      );
      await settle(tester, 4);
    }

    Future<void> saveDiscount(WidgetTester tester) async {
      await tester.tap(
        find.descendant(
          of: find.byType(DiscountSheet),
          matching: find.widgetWithText(FilledButton, 'Save'),
        ),
      );
      await animated(tester);
    }

    String limitText(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const ValueKey('discount-limit')))
        .data!;

    permTest('within the role\'s maximum nothing is asked; above it a '
        'manager allows THAT discount, and Save does not ask again',
        (tester) async {
      await tester.runAsync(() async {
        await product('Tea', priceMinor: 1000);
        await shop.setRole(
          RolePreset.cashier,
          add: {Permission.discount},
          discountMaxBp: 500,
        );
      });
      await pumpSale(tester, userId: shop.cashier.id);
      await addOne(tester, 'Tea');

      await openDiscount(tester);
      expect(limitText(tester), 'Your limit: 5%');
      await typePercent(tester, '5');
      expect(limitText(tester), 'Your limit: 5%');
      await saveDiscount(tester);
      expect(overrideDialog, findsNothing);
      expect(find.textContaining('Discount − 50'), findsOneWidget);

      await openDiscount(tester);
      await typePercent(tester, '10');
      expect(limitText(tester),
          'Above your limit (5%). A manager must allow it.');
      await saveDiscount(tester);
      expect(overrideDialog, findsOneWidget);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('manager-override-detail')),
            )
            .data,
        'Discount 10%',
      );
      // Refused: the 5 % stays.
      await cancelOverride(tester);
      expect(find.textContaining('Discount − 50'), findsOneWidget);

      await openDiscount(tester);
      await typePercent(tester, '10');
      await saveDiscount(tester);
      await approve(tester, managerPin, approverName: 'Mona');
      expect(find.textContaining('Discount − 100'), findsOneWidget);

      await tapSave(tester);
      expect(overrideDialog, findsNothing);
      expect(find.byType(SaleInvoiceScreen), findsOneWidget);
      final invoice = (await rows(tester, 'invoices')).single;
      expect(invoice['discount_minor'], 100);
      expect(invoice['created_by_user_id'], shop.cashier.id);
      final log = await onDb(tester, shop.overrides);
      expect(log.single['permission'], 'discount');
      expect(log.single['discount_bp'], 1000);
    });

    permTest('an AMOUNT that became too large when a line was removed is '
        'asked about on Save', (tester) async {
      await tester.runAsync(() async {
        await product('Tea', priceMinor: 1000);
        await product('Rice', priceMinor: 3000);
        await shop.setRole(
          RolePreset.cashier,
          add: {Permission.discount},
          discountMaxBp: 1000,
        );
      });
      await pumpSale(tester, userId: shop.cashier.id);
      await addOne(tester, 'Tea');
      await addOne(tester, 'Rice');

      // 400 of 4,000 is 10 %: within the maximum.
      await openDiscount(tester);
      await tester.enterText(
        find.descendant(
          of: find.byType(DiscountSheet),
          matching: find.byType(TextField),
        ),
        '400',
      );
      await settle(tester, 4);
      await saveDiscount(tester);
      expect(overrideDialog, findsNothing);

      // Without the rice it is 400 of 1,000: 40 %.
      await tester.tap(find.byTooltip('Remove').last);
      await animated(tester);
      await tapSave(tester);
      expect(overrideDialog, findsOneWidget);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('manager-override-detail')),
            )
            .data,
        'Discount 40%',
      );
      await cancelOverride(tester);
      expect(await rows(tester, 'invoices'), isEmpty);
    });

    permTest('no discount permission: the sheet says a manager is needed',
        (tester) async {
      await tester.runAsync(() => product('Tea', priceMinor: 1000));
      await pumpSale(tester, userId: shop.cashier.id);
      await addOne(tester, 'Tea');
      await openDiscount(tester);
      expect(limitText(tester), 'A manager must allow a discount.');
      await typePercent(tester, '1');
      await saveDiscount(tester);
      expect(overrideDialog, findsOneWidget);
      await cancelOverride(tester);
      expect(find.text('Invoice discount'), findsOneWidget);
    });
  });

  group('below cost', () {
    permTest('asked on Save only where a cost is known and the price is '
        'under it; a product without a cost never asks', (tester) async {
      FeatureGate.switchOn([Feature.profit]);
      await tester.runAsync(() async {
        await product('Tea', priceMinor: 1000, costMinor: 1500);
        await product('Rice', priceMinor: 3000);
        await product('Salt', priceMinor: 500, costMinor: 300);
      });
      await pumpSale(tester, userId: shop.cashier.id);

      // No cost, and a price above the cost: one tap.
      await addOne(tester, 'Rice');
      await addOne(tester, 'Salt');
      await tapSave(tester);
      expect(overrideDialog, findsNothing);
      expect(find.byType(SaleInvoiceScreen), findsOneWidget);
      await unpump(tester);

      await pumpSale(tester, userId: shop.cashier.id);
      await addOne(tester, 'Tea');
      await tapSave(tester);
      expect(overrideDialog, findsOneWidget);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('manager-override-detail')),
            )
            .data,
        'Tea',
      );
      await cancelOverride(tester);
      expect(await rows(tester, 'invoices'), hasLength(1));

      await tapSave(tester);
      await approve(tester, managerPin, approverName: 'Mona');
      await settle(tester, 30);
      expect(find.byType(SaleInvoiceScreen), findsOneWidget);
      expect(await rows(tester, 'invoices'), hasLength(2));
      final log = await onDb(tester, shop.overrides);
      expect(log.single['permission'], 'sellBelowCost');
      await unpump(tester);

      // The Manager's role has it: one tap.
      await pumpSale(tester, userId: shop.manager.id);
      await addOne(tester, 'Tea');
      await tapSave(tester);
      expect(overrideDialog, findsNothing);
      expect(await rows(tester, 'invoices'), hasLength(3));
    });
  });

  group('credit', () {
    permTest('"Credit / Partial" asks before the payment sheet opens',
        (tester) async {
      await tester.runAsync(() => product('Tea', priceMinor: 1000));
      await pumpSale(tester, userId: shop.cashier.id);
      await addOne(tester, 'Tea');

      await tester.tap(find.byKey(const ValueKey('sale-credit')));
      await animated(tester);
      expect(overrideDialog, findsOneWidget);
      expect(find.byType(PaymentSheet), findsNothing);
      await cancelOverride(tester);
      expect(find.byType(PaymentSheet), findsNothing);

      await tester.tap(find.byKey(const ValueKey('sale-credit')));
      await animated(tester);
      await approve(tester, managerPin, approverName: 'Mona');
      await animated(tester);
      expect(find.byType(PaymentSheet), findsOneWidget);
      final log = await onDb(tester, shop.overrides);
      expect(log.single['permission'], 'sellOnCredit');
    });

    // ---- permissions v2 (app 1.4.5): credit and part payment are two ----

    final sheet = find.byType(PaymentSheet);
    Finder key(String value) => find.byKey(ValueKey(value));

    /// Tea in the cart, the payment sheet open with Ahmad chosen and his
    /// balance on the screen.
    Future<void> sheetForAhmad(
      WidgetTester tester, {
      required Set<Permission> cashierMay,
    }) async {
      late int ahmad;
      await tester.runAsync(() async {
        await product('Tea', priceMinor: 1000);
        ahmad = await CustomerRepository(shop.database.db)
            .insert(const Customer(name: 'Ahmad'));
        await shop.setRole(RolePreset.cashier, add: cashierMay);
      });
      await pumpSale(tester, userId: shop.cashier.id);
      await addOne(tester, 'Tea');
      await tester.tap(key('sale-credit'));
      await animated(tester);
      // One of the two is enough to open the sheet unasked.
      expect(overrideDialog, findsNothing);
      expect(sheet, findsOneWidget);
      await tester.tap(key('pay-choose-customer'));
      await animated(tester);
      await tester.enterText(key('quick-search-field'), 'Ahmad');
      await settle(tester);
      await tester.tap(key('quick-hit-$ahmad-0'));
      await animated(tester);
      for (var i = 0;
          i < 80 && key('pay-customer-balance').evaluate().isEmpty;
          i++) {
        await settle(tester, 4);
      }
      expect(key('pay-customer-balance'), findsOneWidget);
    }

    Future<void> paySave(WidgetTester tester) async {
      await tester.ensureVisible(key('pay-save'));
      await settle(tester, 4);
      await tester.tap(key('pay-save'));
      await settle(tester, 30);
    }

    permTest('"Sell on credit" without "part payment": fully on credit goes '
        'through unasked; a part payment asks a manager, by its own name',
        (tester) async {
      await sheetForAhmad(tester, cashierMay: {Permission.sellOnCredit});

      // A part payment: 400 now.
      await tester.tap(key('pay-mode-partial'));
      await settle(tester, 4);
      await tester.enterText(key('pay-amount-paid'), '400');
      await settle(tester, 4);
      await paySave(tester);
      expect(overrideDialog, findsOneWidget);
      await cancelOverride(tester);
      // Refused: the sheet is still there, nothing saved, nothing logged.
      expect(sheet, findsOneWidget);
      expect(await rows(tester, 'invoices'), isEmpty);
      expect(await onDb(tester, shop.overrides), isEmpty);

      // Fully on credit: theirs.
      await tester.tap(key('pay-mode-credit'));
      await settle(tester, 4);
      await paySave(tester);
      expect(overrideDialog, findsNothing);
      expect(find.byType(SaleInvoiceScreen), findsOneWidget);
      final invoice = (await rows(tester, 'invoices')).single;
      expect(invoice['total_minor'], 1000);
      expect(invoice['paid_minor'], 0);
      expect(invoice['created_by_user_id'], shop.cashier.id);
      expect(await onDb(tester, shop.overrides), isEmpty);
    });

    permTest('"Part payment" without "sell on credit": the part payment goes '
        'through unasked; fully on credit asks a manager, and their PIN lets '
        'that one sale through', (tester) async {
      await sheetForAhmad(tester, cashierMay: {Permission.sellPartial});

      // Fully on credit (what the sheet opens with): not theirs.
      await paySave(tester);
      expect(overrideDialog, findsOneWidget);
      await cancelOverride(tester);
      expect(sheet, findsOneWidget);
      expect(await rows(tester, 'invoices'), isEmpty);

      await paySave(tester);
      await approve(tester, managerPin, approverName: 'Mona');
      await settle(tester, 30);
      expect(find.byType(SaleInvoiceScreen), findsOneWidget);
      final invoice = (await rows(tester, 'invoices')).single;
      expect(invoice['paid_minor'], 0);
      expect(invoice['created_by_user_id'], shop.cashier.id);
      final log = await onDb(tester, shop.overrides);
      expect(log.single['permission'], 'sellOnCredit');
      expect(log.single['approved_by'], 'Mona');
    });

    permTest('"Part payment" alone: 400 now and 600 on the account, nobody '
        'asked', (tester) async {
      await sheetForAhmad(tester, cashierMay: {Permission.sellPartial});
      await tester.tap(key('pay-mode-partial'));
      await settle(tester, 4);
      await tester.enterText(key('pay-amount-paid'), '400');
      await settle(tester, 4);
      await paySave(tester);
      expect(overrideDialog, findsNothing);
      expect(find.byType(SaleInvoiceScreen), findsOneWidget);
      final invoice = (await rows(tester, 'invoices')).single;
      expect(invoice['total_minor'], 1000);
      expect(invoice['paid_minor'], 400);
      expect(await onDb(tester, shop.overrides), isEmpty);
    });

    permTest('with neither, one manager\'s PIN before the sheet covers '
        'whichever the sale turns out to be — the sheet asks nothing more',
        (tester) async {
      late int ahmad;
      await tester.runAsync(() async {
        await product('Tea', priceMinor: 1000);
        ahmad = await CustomerRepository(shop.database.db)
            .insert(const Customer(name: 'Ahmad'));
      });
      await pumpSale(tester, userId: shop.cashier.id);
      await addOne(tester, 'Tea');
      await tester.tap(key('sale-credit'));
      await animated(tester);
      await approve(tester, managerPin, approverName: 'Mona');
      await animated(tester);
      expect(sheet, findsOneWidget);
      await tester.tap(key('pay-choose-customer'));
      await animated(tester);
      await tester.enterText(key('quick-search-field'), 'Ahmad');
      await settle(tester);
      await tester.tap(key('quick-hit-$ahmad-0'));
      await animated(tester);
      for (var i = 0;
          i < 80 && key('pay-customer-balance').evaluate().isEmpty;
          i++) {
        await settle(tester, 4);
      }
      await tester.tap(key('pay-mode-partial'));
      await settle(tester, 4);
      await tester.enterText(key('pay-amount-paid'), '400');
      await settle(tester, 4);
      await paySave(tester);
      expect(overrideDialog, findsNothing);
      expect(find.byType(SaleInvoiceScreen), findsOneWidget);
      expect((await rows(tester, 'invoices')).single['paid_minor'], 400);
      // One line in the log: the one PIN.
      expect(await onDb(tester, shop.overrides), hasLength(1));
    });
  });
}
