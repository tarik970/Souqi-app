import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/data/repositories/currency_repository.dart';
import 'package:souqi/data/repositories/sale_costing.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/supplier_merge_repository.dart';
import 'package:souqi/data/repositories/supplier_repository.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/domain/models/supplier.dart';
import 'package:souqi/domain/models/product_import.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/products/import_screen.dart';
import 'package:souqi/features/products/correct_cost.dart';
import 'package:souqi/features/products/package_edit_screen.dart';
import 'package:souqi/features/products/product_form_screen.dart';
import 'package:souqi/features/products/product_groups_screen.dart';
import 'package:souqi/features/products/products_screen.dart';
import 'package:souqi/features/profit/profit_screen.dart';
import 'package:souqi/features/purchases/changed_costs_screen.dart';
import 'package:souqi/features/purchases/order_edit_screen.dart';
import 'package:souqi/features/purchases/order_screens.dart';
import 'package:souqi/features/purchases/purchase_detail_screen.dart';
import 'package:souqi/features/purchases/purchase_form_screen.dart';
import 'package:souqi/features/purchases/purchase_paper_screens.dart';
import 'package:souqi/features/purchases/purchase_return_screen.dart';
import 'package:souqi/features/purchases/purchase_settings.dart';
import 'package:souqi/features/purchases/purchases_screen.dart';
import 'package:souqi/features/purchases/supplier_account_screen.dart';
import 'package:souqi/features/purchases/supplier_form_screen.dart';
import 'package:souqi/features/purchases/supplier_payment_screen.dart';
import 'package:souqi/features/purchases/suppliers_screen.dart';
import 'package:souqi/features/purchases/to_pay_screen.dart';
import 'package:souqi/features/stats/stats_screen.dart';
import 'package:souqi/features/stock/expiry_screen.dart';
import 'package:souqi/features/stock/stock_count_screen.dart';
import 'package:souqi/features/stock/stock_list_screen.dart';
import 'package:souqi/features/stock/stock_product_screen.dart';
import 'package:souqi/features/stock/stock_report_screens.dart';
import 'package:souqi/features/stock/stock_value_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../landscape/landscape_seed.dart';
import '../turkish_test_kit.dart' show loadAppFonts;
import 'purchase_test_kit.dart';

/// What a file would do, its rows of [kind] on screen.
Widget _preview(ImportKind kind) => Scaffold(
      body: ImportPreview(
        check: busyImport,
        fileName: 'قائمة الأسعار الجديدة كانون الأول 2026 (النسخة الأخيرة).xlsx',
        places: const {1: 'المستودع الكبير خلف سوق الهال'},
        shown: kind,
        create: false,
        update: false,
        onShown: (_) {},
        onCreate: (_) {},
        onUpdate: (_) {},
      ),
    );

/// THE PURCHASE SCREENS ON THE SMALLEST PHONE (app 2.0.1): 360×640 at font
/// scale 1.3 with the REAL fonts and the app's theme, in Arabic, English and
/// Turkish, over a supplier with a long name and amounts in the hundred
/// millions — nothing may overflow. (Sideways: test/features/landscape.)
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  late StockShop shop;

  tearDown(() async {
    RegionFormats.reset();
    await shop.close();
  });

  /// [busyOrders], as a [StockShop].
  Future<void> seed(WidgetTester tester) async {
    shop = await onDb(
      tester,
      () => StockShop.open(on: false, features: const [Feature.profit]),
    );
    await onDb(tester, () async {
      await shop.db.delete('products');
      await shop.db.rawDelete(
        "DELETE FROM sqlite_sequence WHERE name = 'products'",
      );
      await busyOrders(shop.database);
      shop.place = (await shop.stock.here())!.id;
      return true;
    });
    FeatureGate.switchOn([
      Feature.inventory,
      Feature.purchases,
      Feature.profit,
      Feature.packages,
    ]);
  }

  Finder vertical() => find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      );

  Future<void> look(
    WidgetTester tester,
    Widget screen,
    String locale, {
    Future<void> Function()? ready,
  }) async {
    await pumpAs(
      tester,
      shop.database,
      screen,
      locale: locale,
      size: const Size(360, 640),
      textScale: 1.3,
      realTheme: true,
    );
    await settle(tester, 12);
    expect(tester.takeException(), isNull, reason: 'first frame, $locale');
    await ready?.call();
    expect(tester.takeException(), isNull, reason: 'ready, $locale');
    if (vertical().evaluate().isEmpty) return;
    for (var i = 0; i < 40; i++) {
      final position =
          tester.state<ScrollableState>(vertical().first).position;
      if (position.pixels >= position.maxScrollExtent) break;
      await tester.drag(vertical().first, const Offset(0, -200));
      await settle(tester, 3);
      expect(tester.takeException(), isNull, reason: '$locale, drag $i');
    }
  }

  for (final locale in ['ar', 'en', 'tr']) {
    group(locale, () {
      for (final (name, build) in <(String, Widget Function())>[
        ('home', () => const HomeScreen()),
        ('the purchases', () => const PurchasesScreen()),
        ('receiving', () => const PurchaseFormScreen(supplierId: 2)),
        ('a kept delivery', () => const PurchaseFormScreen(draftId: 1)),
        ('a purchase', () => const PurchaseDetailScreen(purchaseId: 1)),
        ('a voided one', () => const PurchaseDetailScreen(purchaseId: 3)),
        ('one without prices',
            () => const PurchaseDetailScreen(purchaseId: 6)),
        ('the changed costs', () => const ChangedCostsScreen(purchaseId: 1)),
        ('sending back', () => const PurchaseReturnScreen(purchaseId: 1)),
        ('the paper of a purchase',
            () => const PurchasePaperScreen(purchaseId: 1)),
        ('the paper of a return',
            () => const PurchaseReturnPaperScreen(returnId: 1)),
        ('the statement', () => const SupplierStatementScreen(supplierId: 2)),
        ('the suppliers', () => const SuppliersScreen()),
        ('a new supplier', () => const SupplierFormScreen()),
        ('an account', () => const SupplierAccountScreen(supplierId: 2)),
        ('paying', () => const SupplierPaymentScreen(supplierId: 2)),
        ('what is to be paid', () => const ToPayScreen()),
        ('the groups', () => const ProductGroupsScreen()),
        (
          'a group',
          () => const ProductGroupMembersScreen(
                groupId: 1,
                name: 'Cleaning and household',
              ),
        ),
        ('the products', () => const ProductsScreen()),
        ('the stock', () => const StockListScreen()),
        ('counting', () => const StockCountScreen()),
        ('the stock value', () => const StockValueScreen()),
        // App 2.0.6: what to order, the orders, expiry, the reports, Excel.
        ('what to order', () => const WhatToOrderScreen()),
        ('an order being made', () => const OrderEditScreen(supplierId: 2)),
        ('an empty order', () => const OrderEditScreen(suggest: false)),
        ('the orders', () => const OrdersScreen()),
        ('an order, part of it here', () => const OrderScreen(orderId: 1)),
        ('a cancelled order', () => const OrderScreen(orderId: 2)),
        ('the paper of an order', () => const OrderPaperScreen(orderId: 1)),
        ('expires soon', () => const ExpiryScreen()),
        ('the reports', () => const StockReportsScreen()),
        ('slow movers', () => const SlowMoversScreen()),
        ('stock on a past day', () => const PastStockScreen()),
        ('what was bought', () => const PurchasesReportView()),
        (
          'the prices of a product',
          () => PriceHistoryView(product: sidewaysStockProduct),
        ),
        ('what is owed by age', () => const OwedReportScreen()),
        ('importing', () => const ProductImportScreen()),
        for (final kind in ImportKind.values)
          ('a file, ${kind.name}', () => _preview(kind)),
        (
          'the page of a product',
          () => StockProductScreen(product: sidewaysStockProduct),
        ),
        ('the profit', () => const ProfitScreen()),
        ('the statistics', () => const StatsScreen()),
        ('the product form',
            () => ProductFormScreen(product: sidewaysStockProduct)),
        (
          'the settings',
          () => const Scaffold(
                body: SingleChildScrollView(child: PurchaseSettingsTiles()),
              ),
        ),
      ]) {
        permTest(name, (tester) async {
          await seed(tester);
          await look(tester, build(), locale);
        });
      }

      permTest('a package with an average cost, and correcting it by the '
          'package (app 2.0.5)', (tester) async {
        await seed(tester);
        final (currency, average) = await onDb(tester, () async {
          final cost = await SaleCosting.costOf(shop.db, 1);
          return (
            await CurrencyRepository(shop.db, SettingsRepository(shop.db)).getByCode(cost.currencyCode!),
            cost.averageE6!,
          );
        });
        await look(
          tester,
          PackageEditScreen(
            productId: 1,
            productName: sidewaysProduct(1),
            baseUnitId: 4,
            package: const ProductPackage(
              productId: 1,
              unitId: 1,
              factorThousandths: 1234567,
            ),
            currency: currency!,
            averageCurrency: currency,
          ),
          locale,
          ready: () async {
            await settle(tester, 12);
            await reach(tester, key('package-average-cost'));
          },
        );
        await look(
          tester,
          Scaffold(
            body: CorrectCostDialog(
              name: sidewaysProduct(1),
              currencyCode: 'SYP',
              decimals: 2,
              averageE6: average,
              units: [
                (name: 'قطعة', factorThousandths: null),
                (name: 'كرتونة كبيرة', factorThousandths: 1234567),
              ],
              start: 1,
            ),
          ),
          locale,
        );
      });

      permTest('two suppliers that were merged (app 2.0.5)', (tester) async {
        await seed(tester);
        final kept = await onDb(tester, () async {
          final id = await SupplierRepository(shop.db)
              .save(const Supplier(name: sidewaysSupplier));
          await SupplierMergeRepository(shop.db).merge(keepId: id, mergeId: 2);
          return id;
        });
        for (final id in [kept, 2]) {
          await look(tester, SupplierAccountScreen(supplierId: id), locale);
        }
        await look(
          tester,
          SuppliersScreen(pick: true, mergeOf: kept),
          locale,
        );
      });

      permTest('receiving, everything open, and a line of it', (tester) async {
        await seed(tester);
        await look(
          tester,
          const PurchaseFormScreen(draftId: 1),
          locale,
          ready: () async {
            for (final name in ['purchase-more', 'purchase-paid-now']) {
              await reach(tester, key(name));
              await tester.tap(key(name));
              await animated(tester);
              expect(tester.takeException(), isNull, reason: name);
            }
            // (The lines are at the top: back there first.)
            await tester.drag(vertical().first, const Offset(0, 4000));
            await settle(tester, 3);
            await reach(tester, key('purchase-line-0'));
            await tester.tap(key('purchase-line-0'));
            await animated(tester);
            await settle(tester);
            expect(key('purchase-line'), findsOneWidget);
          },
        );
      });
    });
  }
}
