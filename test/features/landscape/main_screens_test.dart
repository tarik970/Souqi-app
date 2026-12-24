import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/data/repositories/supplier_merge_repository.dart';
import 'package:souqi/features/archive/archive_screen.dart';
import 'package:souqi/features/currencies/currencies_screen.dart';
import 'package:souqi/features/customers/customers_screen.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/invoice/invoice_settings_screen.dart';
import 'package:souqi/domain/models/product_import.dart';
import 'package:souqi/features/products/import_screen.dart';
import 'package:souqi/features/products/product_groups_screen.dart';
import 'package:souqi/features/products/products_screen.dart';
import 'package:souqi/features/purchases/changed_costs_screen.dart';
import 'package:souqi/features/purchases/order_edit_screen.dart';
import 'package:souqi/features/purchases/order_screens.dart';
import 'package:souqi/features/purchases/purchase_detail_screen.dart';
import 'package:souqi/features/purchases/purchase_form_screen.dart';
import 'package:souqi/features/purchases/purchase_paper_screens.dart';
import 'package:souqi/features/purchases/purchase_return_screen.dart';
import 'package:souqi/features/purchases/purchases_screen.dart';
import 'package:souqi/features/purchases/supplier_account_screen.dart';
import 'package:souqi/features/purchases/supplier_form_screen.dart';
import 'package:souqi/features/purchases/supplier_payment_screen.dart';
import 'package:souqi/features/purchases/suppliers_screen.dart';
import 'package:souqi/features/purchases/to_pay_screen.dart';
import 'package:souqi/features/settings/about_screen.dart';
import 'package:souqi/features/settings/settings_screen.dart';
import 'package:souqi/features/setup/setup_screen.dart';
import 'package:souqi/features/stats/stats_screen.dart';
import 'package:souqi/features/stock/stock_count_screen.dart';
import 'package:souqi/features/stock/stock_list_screen.dart';
import 'package:souqi/features/stock/expiry_screen.dart';
import 'package:souqi/features/stock/stock_product_screen.dart';
import 'package:souqi/features/stock/stock_report_screens.dart';
import 'package:souqi/features/stock/stock_value_screen.dart';
import 'package:souqi/features/units/units_screen.dart';

import '../hub_only_test_kit.dart' show As, become;
import '../sync_test_kit.dart' show admit, makeClient, makeHub, pairRequest;
import 'landscape_kit.dart';
import 'landscape_seed.dart';

/// A PHONE HELD SIDEWAYS (app 1.4.5): the screens a shop lives in — the home
/// screen and what its tiles open — over a shop with something on every list
/// ([busyShop]). What is looked at is in landscape_kit.dart.
///
/// The sale screen has a file of its own (sale_sideways_test.dart); the
/// pages, dialogs and sheets that are opened from these screens are in
/// dialogs_sideways_N_test.dart.
void main() {
  setUpAll(setUpSideways);

  /// Everything a shop can switch on: the home screen and the settings at
  /// their fullest.
  const everything = [
    ...Feature.wholesale,
    Feature.profit,
    Feature.shifts,
    Feature.inventory,
    Feature.purchases,
  ];

  sidewaysScreens([
    SidewaysScreen(
      'home, a grocery',
      seed: busyShop,
      build: () => const HomeScreen(),
    ),
    SidewaysScreen(
      'home, a cards shop with everything switched on',
      seed: busyCardsShop,
      features: everything,
      build: () => const HomeScreen(),
    ),
    SidewaysScreen(
      'home, the main device of a shop',
      seed: (database) async {
        await busyShop(database);
        await makeHub(database);
        become(As.hub);
      },
      features: everything,
      build: () => const HomeScreen(),
    ),
    SidewaysScreen(
      'home, a phone of a shop',
      seed: (database) async {
        await busyShop(database);
        await makeClient(database);
        become(As.client);
      },
      features: everything,
      build: () => const HomeScreen(),
    ),
    SidewaysScreen(
      'home, a shop that keeps stock',
      seed: busyStock,
      features: everything,
      build: () => const HomeScreen(),
    ),
    SidewaysScreen(
      'stock',
      seed: busyStock,
      features: everything,
      build: () => const StockListScreen(),
    ),
    SidewaysScreen(
      'the stock of a product',
      seed: busyStock,
      features: everything,
      build: () => StockProductScreen(product: sidewaysStockProduct),
    ),
    SidewaysScreen(
      'count stock',
      seed: busyStock,
      features: everything,
      build: () => const StockCountScreen(),
    ),
    SidewaysScreen(
      'count stock, a product on the page',
      seed: busyStock,
      features: everything,
      build: () => const StockCountScreen(),
      keyboard: false,
      ready: (tester) async {
        final row = find.byKey(const ValueKey('count-open-6'));
        await tester.scrollUntilVisible(
          row,
          80,
          scrollable: find
              .descendant(
                of: find.byKey(const ValueKey('count-idle')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await sidewaysSettle(tester, 4);
        await tester.tap(row);
        await sidewaysSettle(tester, 26);
      },
    ),
    SidewaysScreen(
      'stock value',
      seed: busyStock,
      features: everything,
      build: () => const StockValueScreen(),
    ),
    SidewaysScreen(
      'home, a shop that buys',
      seed: busyPurchases,
      features: everything,
      build: () => const HomeScreen(),
    ),
    SidewaysScreen(
      'purchases',
      seed: busyPurchases,
      features: everything,
      build: () => const PurchasesScreen(),
    ),
    SidewaysScreen(
      'receive goods',
      seed: busyPurchases,
      features: everything,
      build: () => const PurchaseFormScreen(supplierId: 2),
    ),
    SidewaysScreen(
      'receive goods, the kept delivery',
      seed: busyPurchases,
      features: everything,
      build: () => const PurchaseFormScreen(draftId: 1),
    ),
    SidewaysScreen(
      'a purchase',
      seed: busyPurchases,
      features: everything,
      build: () => const PurchaseDetailScreen(purchaseId: 1),
    ),
    SidewaysScreen(
      'a voided purchase',
      seed: busyPurchases,
      features: everything,
      build: () => const PurchaseDetailScreen(purchaseId: 3),
    ),
    SidewaysScreen(
      'changed costs',
      seed: busyPurchases,
      features: everything,
      build: () => const ChangedCostsScreen(purchaseId: 1),
    ),
    SidewaysScreen(
      'send goods back',
      seed: busyPurchases,
      features: everything,
      build: () => const PurchaseReturnScreen(purchaseId: 1),
    ),
    SidewaysScreen(
      'suppliers',
      seed: busyPurchases,
      features: everything,
      build: () => const SuppliersScreen(),
    ),
    SidewaysScreen(
      'a new supplier',
      seed: busyPurchases,
      features: everything,
      build: () => const SupplierFormScreen(),
    ),
    SidewaysScreen(
      'the account of a supplier',
      seed: busyPurchases,
      features: everything,
      build: () => const SupplierAccountScreen(supplierId: 2),
    ),
    SidewaysScreen(
      'the account of a merged supplier',
      seed: (database) async {
        await busyPurchases(database);
        await SupplierMergeRepository(database.db)
            .merge(keepId: 3, mergeId: 2);
      },
      features: everything,
      build: () => const SupplierAccountScreen(supplierId: 2),
    ),
    SidewaysScreen(
      'pay a supplier',
      seed: busyPurchases,
      features: everything,
      build: () => const SupplierPaymentScreen(supplierId: 2),
    ),
    SidewaysScreen(
      'to pay',
      seed: busyPurchases,
      features: everything,
      build: () => const ToPayScreen(),
    ),
    SidewaysScreen(
      'product groups',
      seed: busyPurchases,
      features: everything,
      build: () => const ProductGroupsScreen(),
    ),
    SidewaysScreen(
      'products of a shop with groups',
      seed: busyPurchases,
      features: everything,
      build: () => const ProductsScreen(),
    ),
    SidewaysScreen(
      'stock of a shop with groups',
      seed: busyPurchases,
      features: everything,
      build: () => const StockListScreen(),
    ),
    SidewaysScreen(
      'what to order',
      seed: busyOrders,
      features: everything,
      build: () => const WhatToOrderScreen(),
    ),
    SidewaysScreen(
      'an order being made',
      seed: busyOrders,
      features: everything,
      build: () => const OrderEditScreen(supplierId: 2),
    ),
    SidewaysScreen(
      'the orders',
      seed: busyOrders,
      features: everything,
      build: () => const OrdersScreen(),
    ),
    SidewaysScreen(
      'an order',
      seed: busyOrders,
      features: everything,
      build: () => const OrderScreen(orderId: 1),
    ),
    SidewaysScreen(
      'the paper of an order',
      seed: busyOrders,
      features: everything,
      build: () => const OrderPaperScreen(orderId: 1),
    ),
    SidewaysScreen(
      'expires soon',
      seed: busyOrders,
      features: everything,
      build: () => const ExpiryScreen(),
    ),
    SidewaysScreen(
      'the reports of stock',
      seed: busyOrders,
      features: everything,
      build: () => const StockReportsScreen(),
    ),
    SidewaysScreen(
      'slow movers',
      seed: busyOrders,
      features: everything,
      build: () => const SlowMoversScreen(),
    ),
    SidewaysScreen(
      'stock on a past day',
      seed: busyOrders,
      features: everything,
      build: () => const PastStockScreen(),
    ),
    SidewaysScreen(
      'what was bought',
      seed: busyOrders,
      features: everything,
      build: () => const PurchasesReportView(),
    ),
    SidewaysScreen(
      'the prices of a product',
      seed: busyOrders,
      features: everything,
      build: () => PriceHistoryView(product: sidewaysStockProduct),
    ),
    SidewaysScreen(
      'what is owed by age',
      seed: busyOrders,
      features: everything,
      build: () => const OwedReportScreen(),
    ),
    SidewaysScreen(
      'products from Excel',
      seed: busyOrders,
      features: everything,
      build: () => const ProductImportScreen(),
    ),
    SidewaysScreen(
      'what an Excel file would do',
      seed: busyShop,
      features: everything,
      build: () => Scaffold(
        body: ImportPreview(
          check: busyImport,
          fileName: 'list.xlsx',
          places: const {1: 'المستودع'},
          shown: ImportKind.update,
          create: true,
          update: true,
          onShown: (_) {},
          onCreate: (_) {},
          onUpdate: (_) {},
        ),
      ),
    ),
    SidewaysScreen(
      'settings, a shop that keeps stock',
      seed: busyStock,
      features: everything,
      build: () => const SettingsScreen(),
    ),
    SidewaysScreen(
      'settings',
      seed: busyShop,
      features: everything,
      build: () => const SettingsScreen(),
    ),
    SidewaysScreen(
      'settings, the main device of a shop',
      seed: (database) async {
        await busyShop(database);
        await makeHub(database);
        await admit(database, pairRequest());
        become(As.hub);
      },
      features: everything,
      build: () => const SettingsScreen(),
    ),
    SidewaysScreen(
      'settings, a phone of a shop',
      seed: (database) async {
        await busyShop(database);
        await makeClient(database);
        become(As.client);
      },
      features: everything,
      build: () => const SettingsScreen(),
    ),
    SidewaysScreen(
      'invoice settings',
      seed: busyShop,
      features: everything,
      build: () => const InvoiceSettingsScreen(),
    ),
    SidewaysScreen(
      'archive',
      seed: busyShop,
      build: () => const ArchiveScreen(),
    ),
    SidewaysScreen(
      'statistics',
      seed: busyShop,
      features: everything,
      build: () => const StatsScreen(),
    ),
    SidewaysScreen(
      'products',
      seed: busyShop,
      features: everything,
      build: () => const ProductsScreen(),
    ),
    SidewaysScreen(
      'customers',
      seed: busyShop,
      build: () => const CustomersScreen(),
    ),
    SidewaysScreen(
      'currencies',
      seed: busyShop,
      build: () => const CurrenciesScreen(),
    ),
    SidewaysScreen(
      'units',
      seed: busyShop,
      build: () => const UnitsScreen(),
    ),
    SidewaysScreen('first-run setup', build: () => const SetupScreen()),
    SidewaysScreen(
      'about',
      seed: busyShop,
      build: () => const AboutScreen(showDeveloperTools: false),
    ),
    SidewaysScreen(
      'about, with the developer tools of a debug build',
      seed: busyShop,
      build: () => const AboutScreen(),
    ),
  ]);

  // The kit is told apart from a screen that passes for no reason: a screen
  // that IS broken sideways has to be caught.
  group('the kit catches', () {
    Future<SidewaysProblems> lookAt(WidgetTester tester, Widget home) async {
      resetSidewaysAtEnd(tester);
      turnSideways(tester, smallSideways);
      await tester.pumpWidget(MaterialApp(home: home));
      final problems = SidewaysProblems();
      await checkSideways(tester, problems, language: 'en');
      return problems;
    }

    testWidgets('a column taller than the screen', (tester) async {
      final problems = await lookAt(
        tester,
        Scaffold(
          body: Column(
            children: [
              // (With a width: a column that is 0 wide draws nothing, and
              // says nothing either.)
              for (var i = 0; i < 12; i++)
                const SizedBox(width: 200, height: 60),
            ],
          ),
        ),
      );
      expect(problems.isEmpty, isFalse);
      expect(problems.toString(), contains('overflowed'));
    });

    testWidgets('a button below the bottom of the screen that nothing '
        'scrolls to', (tester) async {
      final problems = await lookAt(
        tester,
        Scaffold(
          body: Stack(
            children: [
              Positioned(
                top: 400,
                left: 20,
                child: FilledButton(onPressed: () {}, child: const Text('Save')),
              ),
            ],
          ),
        ),
      );
      expect(problems.toString(), contains('cannot be reached'));
      expect(problems.toString(), contains('Save'));
    });

    testWidgets('a button under the keyboard', (tester) async {
      final problems = await lookAt(
        tester,
        Scaffold(
          resizeToAvoidBottomInset: false,
          body: Column(
            children: [
              const TextField(),
              const Spacer(),
              FilledButton(onPressed: () {}, child: const Text('Save')),
            ],
          ),
        ),
      );
      expect(problems.toString(), contains('keyboard'));
      expect(problems.toString(), contains('cannot be reached'));
    });

    testWidgets('a button under the phone\'s own buttons at the side',
        (tester) async {
      final problems = await lookAt(
        tester,
        Scaffold(
          // (No SideSafeArea above it: the page reaches under the three
          // buttons, 48 dp at the right — and so does a button 48 wide.)
          body: Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              onPressed: () {},
              icon: const Icon(Icons.save),
            ),
          ),
        ),
      );
      expect(problems.toString(), contains('cannot be reached'));
    });

    testWidgets('a list squeezed to nothing', (tester) async {
      final problems = await lookAt(
        tester,
        Scaffold(
          body: Column(
            children: [
              const SizedBox(height: 330),
              Expanded(
                child: ListView(
                  children: [
                    for (var i = 0; i < 12; i++) ListTile(title: Text('$i')),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      expect(problems.toString(), contains('squeezed'));
    });

    testWidgets('nothing on a page that scrolls', (tester) async {
      final problems = await lookAt(
        tester,
        Scaffold(
          appBar: AppBar(title: const Text('A page')),
          body: SafeArea(
            child: ListView(
              children: [
                const TextField(),
                for (var i = 0; i < 12; i++)
                  ListTile(title: Text('$i'), onTap: () {}),
                FilledButton(onPressed: () {}, child: const Text('Save')),
              ],
            ),
          ),
        ),
      );
      problems.expectNone();
    });
  });
}
