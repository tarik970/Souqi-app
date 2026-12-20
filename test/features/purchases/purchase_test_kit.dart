import 'package:souqi/config/features.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/purchase_repository.dart';
import 'package:souqi/data/repositories/purchase_switch.dart';
import 'package:souqi/data/repositories/supplier_repository.dart';
import 'package:souqi/domain/models/purchase.dart';
import 'package:souqi/domain/models/supplier.dart';

import '../stock/stock_test_kit.dart';

export '../stock/stock_test_kit.dart';

/// What the PURCHASE widget tests share (app 2.0.1): the small shop of the
/// stock tests that buys from Ahmad, with the dollar at 10,000.
class BuyingShop {
  BuyingShop._(this.shop);

  final StockShop shop;

  /// "Ahmad".
  late int ahmad;

  PurchaseRepository get purchases => PurchaseRepository(shop.db);
  SupplierRepository get suppliers => SupplierRepository(shop.db);

  static Future<BuyingShop> open({
    bool on = true,
    AppDatabase? database,
    List<Feature> features = const [],
  }) async {
    final stock = await StockShop.open(
      database: database,
      features: [if (on) Feature.purchases, ...features],
    );
    await stock.db.update(
      'currencies',
      {'rate_num': 10000, 'rate_den': 1, 'rate_updated_at': 1},
      where: "code = 'USD'",
    );
    final buying = BuyingShop._(stock);
    if (on) {
      await PurchaseSwitch(stock.db).on();
      buying.ahmad = await buying.suppliers.save(
        const Supplier(name: 'Ahmad', phone: '0933 111 222', deliveryDays: 2),
      );
    }
    return buying;
  }

  PurchaseLine line(
    int product,
    int qty, {
    int? price = 1000,
    String name = 'Sugar',
  }) =>
      PurchaseLine(
        productId: product,
        name: name,
        unitName: 'piece',
        baseUnitName: 'piece',
        qtyThousandths: qty * 1000,
        priceMinor: price,
      );

  Future<int> receive(
    List<PurchaseLine> lines, {
    int? from,
    int paid = 0,
    String currency = 'SYP',
    String? docNo,
    DateTime? due,
    DateTime? at,
  }) =>
      purchases.receive(PurchaseDraft(
        supplierId: from ?? ahmad,
        supplierDocNo: docNo,
        currencyCode: currency,
        lines: lines,
        dueAt: due,
        purchasedAt: at,
        payment: paid == 0 ? null : PurchasePayment(amountMinor: paid),
      ));

  Future<int> owed([String currency = 'SYP']) async =>
      (await suppliers.balancesOf(ahmad))
          .where((balance) => balance.currencyCode == currency)
          .fold<int>(0, (sum, balance) => sum + balance.minor);
}
