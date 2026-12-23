import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/data/repositories/product_group_repository.dart';
import 'package:souqi/data/repositories/purchase_switch.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/supplier_merge_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/domain/models/supplier.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/products/product_form_screen.dart';
import 'package:souqi/features/products/product_groups_screen.dart';
import 'package:souqi/features/products/products_screen.dart';
import 'package:souqi/features/profit/profit_screen.dart';
import 'package:souqi/features/purchases/changed_costs_screen.dart';
import 'package:souqi/features/purchases/purchase_detail_screen.dart';
import 'package:souqi/features/purchases/purchase_form_screen.dart';
import 'package:souqi/features/purchases/purchase_line_screen.dart';
import 'package:souqi/features/purchases/purchase_paper_screens.dart';
import 'package:souqi/features/purchases/purchase_return_screen.dart';
import 'package:souqi/features/purchases/purchase_settings.dart';
import 'package:souqi/features/purchases/purchases_screen.dart';
import 'package:souqi/features/purchases/supplier_account_screen.dart';
import 'package:souqi/features/purchases/supplier_form_screen.dart';
import 'package:souqi/features/purchases/supplier_payment_screen.dart';
import 'package:souqi/features/purchases/suppliers_screen.dart';
import 'package:souqi/features/purchases/to_pay_screen.dart';
import 'package:souqi/features/stock/stock_count_screen.dart';
import 'package:souqi/features/stock/stock_list_screen.dart';
import 'package:souqi/features/stock/stock_value_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../permissions/permissions_test_kit.dart' show PermShop;
import '../sync_test_kit.dart' show admit, makeHub, pairRequest;
import 'purchase_test_kit.dart';

/// RECEIVING GOODS AND PAYING SUPPLIERS ON SCREEN (app 2.0.1), over a real
/// database: the switch, a delivery from the supplier to the changed costs,
/// the draft that is kept, putting it right, the account and its payments,
/// the groups, and what every other screen says because of it.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late BuyingShop shop;

  tearDown(() => shop.shop.close());

  Future<void> open(
    WidgetTester tester, {
    bool on = true,
    List<Feature> features = const [],
  }) async {
    shop = await onDb(
      tester,
      () => BuyingShop.open(on: on, features: features),
    );
  }

  /// The same shop with an Owner, a manager and a cashier.
  Future<PermShop> openWithUsers(
    WidgetTester tester, {
    List<Feature> features = const [],
  }) async {
    final users = await onDb(tester, PermShop.open);
    shop = await onDb(
      tester,
      () => BuyingShop.open(database: users.database, features: features),
    );
    return users;
  }

  Future<void> show(WidgetTester tester, Widget screen, {int? userId}) async {
    await pumpAs(tester, shop.shop.database, screen, userId: userId);
    await settle(tester);
  }

  /// Types [text] into the field [name].
  Future<void> type(WidgetTester tester, String name, String text) async {
    final field = find.descendant(
      of: key(name),
      matching: find.byType(EditableText),
      matchRoot: true,
    );
    await reach(tester, field);
    await tester.enterText(field, text);
    await settle(tester, 3);
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await reach(tester, key(name));
    await tester.tap(key(name));
    await animated(tester);
    await settle(tester, 4);
  }

  /// Searches [query] on the receiving page and opens the line of [product].
  Future<void> pick(WidgetTester tester, String query, int product) async {
    await type(tester, 'purchase-search', query);
    await settle(tester);
    await tester.tap(key('purchase-match-$product'));
    await animated(tester);
    await settle(tester);
    expect(find.byType(PurchaseLineScreen), findsOneWidget);
  }

  Future<bool> isOn(WidgetTester tester) =>
      onDb(tester, () => PurchaseSwitch.isOn(shop.shop.db));

  /// How many there are; −999 = not counted.
  Future<num> has(WidgetTester tester, int id) =>
      onDb(tester, () async => (await shop.shop.has(id)) ?? -999);

  group('Settings', () {
    permTest('switched on it says that buying is no expense; the tax switch '
        'shows', (tester) async {
      await open(tester, on: false);
      const section = Scaffold(
        body: SingleChildScrollView(child: PurchaseSettingsTiles()),
      );
      await show(tester, section);
      expect(key('setting-purchases-tax'), findsNothing);
      await tap(tester, 'setting-purchases');
      expect(key('purchase-switch-expenses'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await animated(tester);
      expect(await isOn(tester), isFalse);
      await tap(tester, 'setting-purchases');
      await tester.tap(key('purchase-switch-yes'));
      await animated(tester);
      await settle(tester);
      expect(await isOn(tester), isTrue);
      expect(FeatureGate.isOn(Feature.purchases), isTrue);

      await show(tester, section);
      await tap(tester, 'setting-purchases-tax');
      expect(
        await onDb(tester, () => PurchaseSwitch.taxInCost(shop.shop.db)),
        isFalse,
      );
    });
  });

  group('receiving goods', () {
    permTest('search, quantity, price, a part paid now: then the changed costs '
        'with the price that keeps the margin, and the purchase',
        (tester) async {
      await open(tester, features: const [Feature.profit]);
      await onDb(tester, () => shop.shop.db.update(
            'products',
            {'cost_minor': 800, 'cost_currency_code': 'SYP'},
            where: 'id = ?',
            whereArgs: [shop.shop.sugar],
          ));
      await show(tester, PurchaseFormScreen(supplierId: shop.ahmad));
      expect(key('purchase-no-lines'), findsOneWidget);
      await pick(tester, 'Sug', shop.shop.sugar);
      // Never counted: "on the shelf before" is asked.
      expect(key('purchase-shelf'), findsOneWidget);
      await type(tester, 'purchase-qty', '10');
      await type(tester, 'purchase-price', '880');
      expect(
        find.descendant(
          of: key('purchase-line-total'),
          matching: find.textContaining('8,800'),
          matchRoot: true,
        ),
        findsOneWidget,
      );
      await tap(tester, 'purchase-line-save');
      expect(key('purchase-line-0'), findsOneWidget);
      await tap(tester, 'purchase-paid-now');
      await type(tester, 'supplier-payment-amount', '3000');
      await tap(tester, 'purchase-receive');
      await settle(tester);

      expect(await onDb(tester, shop.owed), 5800);
      expect(await has(tester, shop.shop.sugar), -999,
          reason: 'still not counted');
      expect(find.byType(ChangedCostsScreen), findsOneWidget);
      await tap(tester, 'changed-keep-${shop.shop.sugar}-0');
      final product =
          await onDb(tester, () => shop.shop.product(shop.shop.sugar));
      expect(product.priceMinor, 1100, reason: 'the margin stays');
      await tester.pageBack();
      await animated(tester);
      expect(find.byType(PurchaseDetailScreen), findsOneWidget);
      expect(key('purchase-unpaid'), findsOneWidget);
    });

    permTest('"on the shelf before" counts the product', (tester) async {
      await open(tester);
      await show(tester, PurchaseFormScreen(supplierId: shop.ahmad));
      await pick(tester, 'Tea', shop.shop.tea);
      await type(tester, 'purchase-qty', '10');
      await type(tester, 'purchase-price', '5');
      await type(tester, 'purchase-shelf', '4');
      await tap(tester, 'purchase-line-save');
      await tap(tester, 'purchase-receive');
      await settle(tester);
      expect(await has(tester, shop.shop.tea), 14);
    });

    permTest('a supplier has to be chosen; the cash purchase is paid in full',
        (tester) async {
      await open(tester);
      await show(tester, const PurchaseFormScreen());
      await pick(tester, 'Sug', shop.shop.sugar);
      await type(tester, 'purchase-qty', '2');
      await type(tester, 'purchase-price', '50');
      await tap(tester, 'purchase-line-save');
      await tap(tester, 'purchase-receive');
      expect(find.byType(SuppliersScreen), findsOneWidget);
      await tester.tap(find.text('Cash purchase (no supplier)'));
      await animated(tester);
      await settle(tester);
      expect(key('purchase-paid-now'), findsNothing);
      await tap(tester, 'purchase-receive');
      await settle(tester);
      expect(find.byType(PurchaseDetailScreen), findsOneWidget);
      final rows = await onDb(tester, () => shop.shop.db.query('purchases'));
      expect((rows.single['total_minor'], rows.single['paid_minor']),
          (100, 100));
    });

    permTest('leaving the page keeps the draft; it opens again from the list '
        'and can be thrown away', (tester) async {
      await open(tester);
      await show(tester, const PurchasesScreen());
      expect(key('purchases-empty'), findsOneWidget);
      await tap(tester, 'purchase-new');
      await pick(tester, 'Sug', shop.shop.sugar);
      await type(tester, 'purchase-qty', '7');
      await tap(tester, 'purchase-line-save');
      await tester.pageBack();
      await animated(tester);
      await settle(tester);
      final drafts = await onDb(tester, shop.purchases.drafts);
      expect(drafts.single.draft.lines.single.qtyThousandths, 7000);
      final id = drafts.single.id;
      await tap(tester, 'purchase-draft-$id');
      expect(key('purchase-line-0'), findsOneWidget);
      await tester.pageBack();
      await animated(tester);
      await settle(tester);
      await tap(tester, 'purchase-draft-delete-$id');
      await tester.tap(key('purchase-draft-delete'));
      await animated(tester);
      await settle(tester);
      expect(await onDb(tester, shop.purchases.drafts), isEmpty);
      expect(
        await onDb(tester, () => shop.shop.db.query('purchases')),
        isEmpty,
      );
    });

    permTest("the number on the supplier's paper a second time asks first",
        (tester) async {
      await open(tester);
      await onDb(
        tester,
        () => shop.receive([shop.line(shop.shop.sugar, 1)], docNo: '77'),
      );
      await show(tester, PurchaseFormScreen(supplierId: shop.ahmad));
      await pick(tester, 'Sug', shop.shop.sugar);
      await type(tester, 'purchase-qty', '1');
      await type(tester, 'purchase-price', '1000');
      await tap(tester, 'purchase-line-save');
      await type(tester, 'purchase-doc-no', '77');
      await tap(tester, 'purchase-receive');
      expect(key('same-delivery-dialog'), findsOneWidget);
      await tester.tap(key('same-delivery-back'));
      await animated(tester);
      expect(await onDb(tester, shop.owed), 1000);
    });

    permTest('who may not see costs receives without prices; whoever may '
        'fills them in', (tester) async {
      final users =
          await openWithUsers(tester, features: const [Feature.profit]);
      await onDb(tester, () async {
        await users.setRole(
          RolePreset.cashier,
          add: {Permission.receivePurchases},
        );
        return true;
      });
      await show(
        tester,
        PurchaseFormScreen(supplierId: shop.ahmad),
        userId: users.cashier.id,
      );
      await pick(tester, 'Sug', shop.shop.sugar);
      expect(key('purchase-price'), findsNothing);
      await type(tester, 'purchase-qty', '5');
      await tap(tester, 'purchase-line-save');
      expect(key('purchase-paid-now'), findsNothing);
      await tap(tester, 'purchase-receive');
      await settle(tester);
      expect(find.byType(PurchaseDetailScreen), findsOneWidget);
      expect(key('purchase-detail-total'), findsNothing);
      final id = (await onDb(tester, () => shop.shop.db.query('purchases')))
          .single['id']! as int;

      await show(
        tester,
        PurchaseDetailScreen(purchaseId: id),
        userId: users.owner.id,
      );
      await tap(tester, 'purchase-fill-prices');
      await settle(tester);
      expect(find.byType(PurchaseFormScreen), findsOneWidget);
      await tap(tester, 'purchase-line-0');
      await type(tester, 'purchase-price', '40');
      await tap(tester, 'purchase-line-save');
      await tap(tester, 'purchase-receive');
      await settle(tester);
      expect(await onDb(tester, shop.owed), 200);
    });
  });

  group('putting it right', () {
    Future<void> menu(WidgetTester tester, String item) async {
      await tester.tap(key('purchase-menu'));
      await animated(tester);
      await tester.tap(key(item));
      await animated(tester);
      await settle(tester, 4);
    }

    permTest('void: a reason is required; the goods, the debt and the payment '
        'go back', (tester) async {
      await open(tester);
      final id = await onDb(tester, () async {
        await shop.shop.count(shop.shop.sugar, 3);
        return shop.receive([shop.line(shop.shop.sugar, 5)], paid: 2000);
      });
      await show(tester, PurchaseDetailScreen(purchaseId: id));
      await menu(tester, 'purchase-void');
      expect(find.textContaining('is cancelled too'), findsOneWidget);
      await tester.tap(key('purchase-reason-ok'));
      await animated(tester);
      expect(key('purchase-reason-dialog'), findsOneWidget);
      await type(tester, 'purchase-reason', 'twice');
      await tester.tap(key('purchase-reason-ok'));
      await animated(tester);
      await settle(tester);
      expect(find.text('Voided'), findsOneWidget);
      expect(await onDb(tester, shop.owed), 0);
      expect(await has(tester, shop.shop.sugar), 3);
    });

    /// A purchase of Counter 2, a line of which is still to come.
    Future<int> waiting(WidgetTester tester) => onDb(tester, () async {
        final db = shop.shop.db;
        await makeHub(shop.shop.database);
        final counter = await admit(
          shop.shop.database,
          pairRequest(name: 'Counter 2'),
        );
        final id = await shop.receive([shop.line(shop.shop.sugar, 5)]);
        // As if Counter 2 had made it and a line of it were still to come.
        await db.update(
          'purchases',
          {
            'purchase_no': counter.deviceNo * SyncSchema.numberSpan + 1,
            'subtotal_minor': 7000,
          },
          where: 'id = ?',
          whereArgs: [id],
        );
        return id;
      });

    permTest('not all of it has arrived here (app 2.0.3): correct and void '
        'say which device has the rest and ask whether to wait',
        (tester) async {
      await open(tester);
      final id = await waiting(tester);
      await show(tester, PurchaseDetailScreen(purchaseId: id));
      await menu(tester, 'purchase-correct');
      expect(key('purchase-waiting-dialog'), findsOneWidget);
      expect(find.textContaining('you can correct the purchase anyway'),
          findsOneWidget);
      await tester.tap(key('purchase-wait'));
      await animated(tester);
      expect(key('purchase-waiting-dialog'), findsNothing);
      expect(key('pin-entry-dialog'), findsNothing);

      await menu(tester, 'purchase-void');
      expect(key('purchase-waiting-dialog'), findsOneWidget);
      expect(find.textContaining('Counter 2 still has the rest'),
          findsOneWidget);
      await tester.tap(key('purchase-wait'));
      await animated(tester);
      expect(key('purchase-waiting-dialog'), findsNothing);
      expect(key('pin-entry-dialog'), findsNothing);
      expect(find.text('Voided'), findsNothing);
      // Goods can go back all the same.
      await menu(tester, 'purchase-return');
      expect(find.byType(PurchaseReturnScreen), findsOneWidget);
    });

    permTest('VOID ANYWAY (app 2.0.4): the PIN — also when it was entered a '
        'moment ago —, the warning, a reason; then it is voided and the '
        'activity log says so', (tester) async {
      await open(tester);
      final id = await waiting(tester);
      await onDb(tester, () async {
        await PinRepository(SettingsRepository(shop.shop.db)).set('1234');
        return true;
      });
      await show(tester, PurchaseDetailScreen(purchaseId: id));

      Future<void> enter(String pin) async {
        await tester.enterText(
          find.descendant(
            of: key('pin-entry-dialog'),
            matching: find.byType(EditableText),
          ),
          pin,
        );
        await tester.tap(key('pin-entry-ok'));
        await animated(tester);
        await settle(tester, 20);
      }

      Future<bool> isVoided() => onDb(
            tester,
            () async =>
                (await shop.purchases.byId(id))!.isVoided,
          );

      await menu(tester, 'purchase-void');
      await tester.tap(key('purchase-void-anyway'));
      await animated(tester);
      expect(key('pin-entry-dialog'), findsOneWidget);
      // The wrong one gets nowhere.
      await enter('9999');
      expect(key('pin-entry-dialog'), findsOneWidget);
      expect(await isVoided(), isFalse);
      await enter('1234');
      expect(key('purchase-reason-dialog'), findsOneWidget);
      expect(find.textContaining('This cannot be undone'), findsOneWidget);
      // Without a reason nothing happens.
      await tester.tap(key('purchase-reason-ok'));
      await animated(tester);
      expect(await isVoided(), isFalse);
      await tester.tap(find.text('Cancel'));
      await animated(tester);
      expect(await isVoided(), isFalse);

      // Again: the PIN is asked again.
      await menu(tester, 'purchase-void');
      await tester.tap(key('purchase-void-anyway'));
      await animated(tester);
      expect(key('pin-entry-dialog'), findsOneWidget);
      await enter('1234');
      await type(tester, 'purchase-reason', 'the phone is lost');
      await tester.tap(key('purchase-reason-ok'));
      await animated(tester);
      await settle(tester, 20);
      expect(await isVoided(), isTrue);
      expect(find.text('Voided'), findsOneWidget);
      final line = await onDb(
        tester,
        () async => (await AuditRepository(shop.shop.db).list())
            .firstWhere((e) => e.action == AuditAction.purchaseVoidAnyway.db),
      );
      expect(line.details['device_name'], 'Counter 2');
      expect(line.details['reason'], 'the phone is lost');
      expect(jsonEncode(line.details), isNot(contains('1234')));
    });

    permTest('CORRECT ANYWAY (app 2.0.5): the PIN, the reason, the page with '
        'what arrived and a word about the rest; then the corrected one '
        'stands and the activity log says so', (tester) async {
      await open(tester);
      final id = await waiting(tester);
      await onDb(tester, () async {
        await PinRepository(SettingsRepository(shop.shop.db)).set('1234');
        return true;
      });
      await show(tester, PurchaseDetailScreen(purchaseId: id));
      await menu(tester, 'purchase-correct');
      await tester.tap(key('purchase-correct-anyway'));
      await animated(tester);
      expect(key('pin-entry-dialog'), findsOneWidget);
      await tester.enterText(
        find.descendant(
          of: key('pin-entry-dialog'),
          matching: find.byType(EditableText),
        ),
        '1234',
      );
      await tester.tap(key('pin-entry-ok'));
      await animated(tester);
      await settle(tester, 20);
      expect(find.textContaining('Only what arrived is filled in'),
          findsOneWidget);
      await type(tester, 'purchase-reason', 'the phone is lost');
      await tester.tap(key('purchase-reason-ok'));
      await animated(tester);
      await settle(tester, 20);
      expect(key('purchase-incomplete'), findsOneWidget);
      expect(find.textContaining('The old purchase was for'), findsOneWidget);
      await tap(tester, 'purchase-line-0');
      await type(tester, 'purchase-qty', '7');
      await tap(tester, 'purchase-line-save');
      await tap(tester, 'purchase-receive');
      await settle(tester, 20);
      expect(await onDb(tester, shop.owed), 7000);
      final line = await onDb(
        tester,
        () async => (await AuditRepository(shop.shop.db).list()).firstWhere(
            (e) => e.action == AuditAction.purchaseCorrectAnyway.db),
      );
      expect(line.details['device_name'], 'Counter 2');
      expect(line.details['reason'], 'the phone is lost');
    });

    permTest('correct: the old lines are there; the old one leads to the new '
        'one', (tester) async {
      await open(tester);
      final id = await onDb(
        tester,
        () => shop.receive([shop.line(shop.shop.sugar, 5)]),
      );
      await show(tester, PurchaseDetailScreen(purchaseId: id));
      await menu(tester, 'purchase-correct');
      await type(tester, 'purchase-reason', 'it was six');
      await tester.tap(key('purchase-reason-ok'));
      await animated(tester);
      await settle(tester);
      await tap(tester, 'purchase-line-0');
      await type(tester, 'purchase-qty', '6');
      await tap(tester, 'purchase-line-save');
      await tap(tester, 'purchase-receive');
      await settle(tester);
      expect(await onDb(tester, shop.owed), 6000);
      await tap(tester, 'purchase-corrects');
      await settle(tester);
      expect(key('purchase-corrected-by'), findsOneWidget);
    });

    permTest('goods go back: not more than came; the paper shows; after that '
        'it can no longer be voided', (tester) async {
      await open(tester);
      final id = await onDb(
        tester,
        () => shop.receive([shop.line(shop.shop.sugar, 5)]),
      );
      final item = await onDb(
        tester,
        () async => (await shop.purchases.byId(id))!.items.single.id,
      );
      await show(tester, PurchaseReturnScreen(purchaseId: id));
      await type(tester, 'return-qty-$item', '6');
      expect(
        tester.widget<FilledButton>(key('return-save')).onPressed,
        isNull,
      );
      await type(tester, 'return-qty-$item', '2');
      await tap(tester, 'return-save');
      await settle(tester);
      expect(find.byType(PurchaseReturnPaperScreen), findsOneWidget);
      expect(await onDb(tester, shop.owed), 3000);

      await show(tester, PurchaseDetailScreen(purchaseId: id));
      await menu(tester, 'purchase-void');
      expect(key('purchase-reason-dialog'), findsNothing);
      expect(find.textContaining('can no longer be voided'), findsOneWidget);
    });
  });

  group('suppliers', () {
    permTest('a new one; the same phone again is noticed', (tester) async {
      await open(tester);
      await show(tester, const SuppliersScreen());
      expect(key('supplier-${shop.ahmad}'), findsOneWidget);
      await tap(tester, 'supplier-new');
      await type(tester, 'supplier-name', 'Ahmad Trading');
      await type(tester, 'supplier-phone', '0933111222');
      await tap(tester, 'supplier-save');
      expect(key('same-supplier-dialog'), findsOneWidget);
      await tester.tap(key('same-supplier-no'));
      await animated(tester);
      await settle(tester);
      final rows = await onDb(
        tester,
        () => shop.shop.db.query('suppliers', where: 'is_cash = 0'),
      );
      expect(rows, hasLength(2));
    });

    permTest('a balance at the start, a payment in another currency, '
        'cancelled again', (tester) async {
      await open(tester);
      await show(tester, SupplierAccountScreen(supplierId: shop.ahmad));
      expect(key('supplier-balance-none'), findsOneWidget);
      await tap(tester, 'supplier-menu');
      await tester.tap(key('supplier-menu-opening'));
      await animated(tester);
      await settle(tester);
      await tester.tap(key('balance-currency-USD'));
      await settle(tester);
      await type(tester, 'balance-amount', '20');
      await tester.tap(key('balance-save'));
      await animated(tester);
      await settle(tester);
      expect(await onDb(tester, () => shop.owed('USD')), 2000);
      expect(key('supplier-balance-USD'), findsOneWidget);

      await tap(tester, 'supplier-pay');
      expect(find.byType(SupplierPaymentScreen), findsOneWidget);
      await type(tester, 'supplier-payment-amount', '5');
      await tap(tester, 'supplier-paid-with-SYP');
      await type(tester, 'supplier-paid-amount', '51000');
      await tap(tester, 'supplier-payment-save');
      await settle(tester);
      expect(find.byType(SupplierReceiptScreen), findsOneWidget);
      expect(await onDb(tester, () => shop.owed('USD')), 1500);
      final paid = (await onDb(
        tester,
        () => shop.shop.db
            .query('supplier_transactions', where: "type = 'PAYMENT'"),
      ))
          .single;
      expect((paid['paid_minor'], paid['paid_currency_code']), (51000, 'SYP'));

      await tester.pageBack();
      await animated(tester);
      await settle(tester);
      await tap(tester, 'supplier-entry-menu-${paid['id']}');
      await tester.tap(key('supplier-entry-cancel-${paid['id']}'));
      await animated(tester);
      await settle(tester, 4);
      await type(tester, 'purchase-reason', 'wrong man');
      await tester.tap(key('purchase-reason-ok'));
      await animated(tester);
      await settle(tester);
      expect(await onDb(tester, () => shop.owed('USD')), 2000);
    });

    permTest('"To pay": the oldest first, what was due is said; a tap leads '
        'to the account', (tester) async {
      await open(tester);
      await onDb(tester, () async {
        final now = DateTime.now();
        await shop.receive(
          [shop.line(shop.shop.sugar, 2)],
          at: now.subtract(const Duration(days: 9)),
          due: now.subtract(const Duration(days: 2)),
        );
        await shop.receive([shop.line(shop.shop.tea, 3, name: 'Tea')]);
        return true;
      });
      await show(tester, const ToPayScreen());
      expect(key('to-pay-1'), findsOneWidget);
      expect(
        find.descendant(
          of: key('to-pay-0'),
          matching: find.textContaining('Was due'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: key('to-pay-total'),
          matching: find.textContaining('5,000'),
          matchRoot: true,
        ),
        findsWidgets,
      );
      await tap(tester, 'to-pay-0');
      await settle(tester);
      expect(find.byType(SupplierAccountScreen), findsOneWidget);
    });

    permTest('the built-in one has no account to pay', (tester) async {
      await open(tester);
      final cash = await onDb(
        tester,
        () async => (await shop.shop.db
                .query('suppliers', where: 'is_cash = 1'))
            .single['id']! as int,
      );
      await show(tester, SupplierAccountScreen(supplierId: cash));
      expect(key('supplier-pay'), findsNothing);
    });

    permTest('"Merge with another supplier" (app 2.0.5): who it really is, '
        'one question, the kept account — and back', (tester) async {
      await open(tester);
      final twin = await onDb(tester, () async {
        final id = await shop.suppliers.save(const Supplier(name: 'Ahmed'));
        await shop.receive([shop.line(shop.shop.sugar, 3)], from: id);
        return id;
      });
      await show(tester, SupplierAccountScreen(supplierId: twin));
      expect(key('supplier-merge-notice'), findsNothing);
      await tap(tester, 'supplier-menu');
      await tester.tap(key('supplier-menu-merge'));
      await animated(tester);
      await settle(tester);
      // Neither itself nor the built-in one, and nobody new.
      expect(key('supplier-$twin'), findsNothing);
      expect(key('supplier-1'), findsNothing);
      expect(key('supplier-new'), findsNothing);
      await tap(tester, 'supplier-${shop.ahmad}');
      expect(key('supplier-merge-dialog'), findsOneWidget);
      await tester.tap(key('sync-confirm-yes'));
      await animated(tester);
      await settle(tester, 24);
      expect(await onDb(tester, shop.owed), 3000);
      expect(
        tester
            .widget<SupplierAccountScreen>(find.byType(SupplierAccountScreen))
            .supplierId,
        shop.ahmad,
      );
      await tap(tester, 'supplier-undo-merge-$twin');
      expect(key('supplier-undo-merge-dialog'), findsOneWidget);
      await tester.tap(key('sync-confirm-yes'));
      await animated(tester);
      await settle(tester, 24);
      expect(await onDb(tester, shop.owed), 0);
      expect(key('supplier-merge-notice'), findsNothing);
    });

    permTest('the account of a merged supplier: no payment and no goods, a '
        'line that says where it went', (tester) async {
      await open(tester);
      final twin = await onDb(tester, () async {
        final id = await shop.suppliers.save(const Supplier(name: 'Ahmed'));
        await SupplierMergeRepository(shop.shop.db)
            .merge(keepId: shop.ahmad, mergeId: id);
        return id;
      });
      await show(tester, SupplierAccountScreen(supplierId: twin));
      expect(key('supplier-undo-merge'), findsOneWidget);
      expect(key('supplier-pay'), findsNothing);
    });

    permTest('a supplier that is switched off is not offered', (tester) async {
      await open(tester);
      await show(
        tester,
        SupplierFormScreen(supplier: Supplier(id: shop.ahmad, name: 'Ahmad')),
      );
      await tap(tester, 'supplier-active');
      await tap(tester, 'supplier-save');
      await settle(tester);
      await show(tester, const SuppliersScreen());
      expect(key('supplier-${shop.ahmad}'), findsNothing);
      await tap(tester, 'suppliers-all');
      expect(key('supplier-${shop.ahmad}'), findsOneWidget);
    });
  });

  group('product groups', () {
    permTest('made and filled; the products, the stock and the count are '
        'filtered by it', (tester) async {
      await open(tester);
      await show(tester, const ProductGroupsScreen());
      await tap(tester, 'product-group-new');
      await type(tester, 'product-group-name', 'Drinks');
      await tester.tap(key('product-group-save'));
      await animated(tester);
      await settle(tester);
      final id = (await onDb(
        tester,
        () => ProductGroupRepository(shop.shop.db).list(),
      ))
          .single
          .id;
      if (find.byType(ProductGroupMembersScreen).evaluate().isEmpty) {
        await tap(tester, 'product-group-row-$id');
      }
      await settle(tester);
      await tap(tester, 'group-member-${shop.shop.tea}');
      await tap(tester, 'group-members-save');
      await settle(tester);
      expect(
        (await onDb(tester, () => shop.shop.product(shop.shop.tea))).groupId,
        id,
      );

      for (final screen in <Widget>[
        const ProductsScreen(),
        const StockListScreen(),
      ]) {
        await show(tester, screen);
        expect(find.text('Sugar'), findsWidgets);
        await tester.tap(
          find.descendant(
            of: key('product-group-bar'),
            matching: find.text('Drinks'),
          ),
        );
        await settle(tester);
        expect(find.text('Sugar'), findsNothing, reason: '$screen');
        expect(find.text('Tea'), findsWidgets, reason: '$screen');
      }
      // A part of the shop is counted: the group.
      await show(tester, StockCountScreen(groupId: id));
      expect(key('count-open-${shop.shop.tea}'), findsOneWidget);
      expect(key('count-open-${shop.shop.sugar}'), findsNothing);
    });

    permTest('no group, no bar', (tester) async {
      await open(tester);
      await show(tester, const ProductsScreen());
      expect(key('product-group-bar'), findsNothing);
    });
  });

  group('what things cost', () {
    permTest('the product form says the average; "Correct the cost" starts it '
        'again', (tester) async {
      await open(tester, features: const [Feature.profit]);
      await onDb(
        tester,
        () => shop.receive([shop.line(shop.shop.sugar, 5, price: 300)]),
      );
      final product =
          await onDb(tester, () => shop.shop.product(shop.shop.sugar));
      await show(tester, ProductFormScreen(product: product));
      await reach(tester, key('product-average-cost'));
      expect(
        find.descendant(
          of: key('product-average-cost'),
          matching: find.textContaining('300'),
        ),
        findsWidgets,
      );
      await tap(tester, 'product-correct-cost');
      await type(tester, 'correct-cost-field', '350');
      await type(tester, 'correct-cost-reason', 'new price list');
      await tester.tap(key('correct-cost-save'));
      await animated(tester);
      await settle(tester);
      final cost = await onDb(
        tester,
        () => shop.shop.db.query('stock_movements', where: "type = 'COST'"),
      );
      expect(cost.single['unit_cost_e6'], 350 * 1000000);
    });

    permTest('a package has no average of its own: it says what it costs, and '
        'may be corrected by the package (app 2.0.5)', (tester) async {
      await open(tester, features: const [Feature.profit, Feature.packages]);
      final product = await onDb(tester, () async {
        final db = shop.shop.db;
        await PricingRepository(db).savePackages(shop.shop.sugar, [
          ProductPackage(
            productId: shop.shop.sugar,
            unitId: await db.insert('units', {
              'name_ar': 'كرتونة',
              'name_en': 'Carton',
              'is_preset': 0,
              'is_active': 1,
              'sort_order': 99,
            }),
            factorThousandths: 12000,
          ),
        ]);
        await shop.receive([shop.line(shop.shop.sugar, 24, price: 90)]);
        return shop.shop.product(shop.shop.sugar);
      });
      await show(tester, ProductFormScreen(product: product));
      await tap(tester, 'package-row-0');
      await settle(tester);
      await reach(tester, key('package-average-cost'));
      Finder says(String text) => find.descendant(
            of: key('package-average-cost'),
            matching: find.textContaining(text),
          );
      expect(says('1,080'), findsOneWidget);
      expect(key('package-cost'), findsNothing);
      await tap(tester, 'package-correct-cost');
      await settle(tester);
      expect(key('correct-cost-dialog'), findsOneWidget);
      expect(key('correct-cost-unit'), findsOneWidget);
      expect(
        tester.widget<TextField>(key('correct-cost-field')).controller!.text,
        '1080',
      );
      await type(tester, 'correct-cost-field', '1200');
      expect(find.textContaining('About'), findsOneWidget);
      // For the piece: what was typed stays.
      await tester.tap(key('correct-cost-unit'));
      await animated(tester);
      await tester.tap(find.textContaining('Carton').last);
      await animated(tester);
      await type(tester, 'correct-cost-reason', 'price list');
      await tester.tap(key('correct-cost-save'));
      await animated(tester);
      await settle(tester, 24);
      expect(says('1,200'), findsOneWidget);
      final cost = await onDb(
        tester,
        () => shop.shop.db.query('stock_movements', where: "type = 'COST'"),
      );
      expect(cost.single['unit_cost_e6'], 100 * 1000000);
    });

    permTest('losses are a line of the profit, the check a line of the stock '
        'value', (tester) async {
      await open(tester, features: const [Feature.profit]);
      await onDb(tester, () async {
        await shop.shop.count(shop.shop.sugar, 0);
        await shop.receive([shop.line(shop.shop.sugar, 10, price: 100)]);
        await Future<void>.delayed(const Duration(milliseconds: 5));
        // Two are missing.
        await shop.shop.count(shop.shop.sugar, 8);
        return true;
      });
      await show(tester, const ProfitScreen());
      await reach(tester, key('profit-losses'));
      expect(
        find.descendant(
          of: key('profit-losses'),
          matching: find.textContaining('200'),
          matchRoot: true,
        ),
        findsWidgets,
      );
      await show(tester, const StockValueScreen());
      await reach(tester, key('stock-cost-check'));
      expect(key('stock-cost-check'), findsOneWidget);
    });
  });

  group('the home screen', () {
    permTest('a tile with purchases, none without', (tester) async {
      await open(tester);
      await show(tester, const HomeScreen());
      expect(find.text('Purchases'), findsOneWidget);
      FeatureGate.reset();
      FeatureGate.switchOn([Feature.inventory]);
      await show(tester, const HomeScreen());
      expect(find.text('Purchases'), findsNothing);
    });

    permTest('not for a cashier without the permission', (tester) async {
      final users = await openWithUsers(tester);
      await show(tester, const HomeScreen(), userId: users.cashier.id);
      expect(find.text('Purchases'), findsNothing);
      await show(tester, const HomeScreen(), userId: users.owner.id);
      expect(find.text('Purchases'), findsOneWidget);
    });
  });
}
