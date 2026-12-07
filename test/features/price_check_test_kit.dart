import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/currency_repository.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/domain/models/product.dart';

/// THE SHOP OF THE PRICE CHECK TESTS: a wholesaler in Syrian pounds (no
/// decimals, computed prices rounded to 50), dollars at 13,000.
///
/// Levels: Retail, 2 "Wholesale" (no rule), 3 "Half wholesale" (−10 %).
///
/// "Sunflower oil 1 L" (code 101, barcode 4006381333931), 1,250 a bottle:
///
///                   Retail   Wholesale   Half wholesale
///   bottle           1,250     1,100*      1,150  (1,125 → 50s)
///   carton × 12     14,000*   12,500*     12,600  (14,000 − 10 %)
///   pack × 6         7,500     6,600       6,900  (base × 6)
///
///   (* a price of its own.)  The carton has the barcode 5901234123457.
///
/// "Phone charger" (code 202): 2.50 USD.  "Old tea" (barcode
/// 036000291452): put away, 900.  "Olive oil 500 ml" and "Olive soap":
/// two more products with "oli" in them.
///
/// Customer "Ahmad Market" is on level 3 and has a special price of 1,000
/// for a bottle of the sunflower oil.
class PriceCheckShop {
  PriceCheckShop._();

  late int oilId;
  late int chargerId;
  late int teaId;
  late int cartonId;
  late int packId;
  late int customerId;
  late Product oil;

  static const oilName = 'Sunflower oil 1 L';
  static const oilCode = '101';
  static const oilBarcode = '4006381333931';
  static const cartonBarcode = '5901234123457';
  static const chargerName = 'Phone charger';
  static const chargerCode = '202';
  static const teaName = 'Old tea';
  static const teaBarcode = '036000291452';
  static const customerName = 'Ahmad Market';

  /// level → price of (bottle, carton, pack).
  static const prices = {
    1: (1250, 14000, 7500),
    2: (1100, 12500, 6600),
    3: (1150, 12600, 6900),
  };

  SaleCustomer get customer => SaleCustomer(
        customerId: customerId,
        name: customerName,
        priceLevelId: 3,
      );

  static Future<PriceCheckShop> seed(
    AppDatabase database, {
    String oilName = PriceCheckShop.oilName,
    String customerName = PriceCheckShop.customerName,
    List<(int id, String ar, String en, int? rule)> levels = const [
      (2, 'جملة', 'Wholesale', null),
      (3, 'نصف جملة', 'Half wholesale', -1000),
    ],
    (String, String) bottle = ('عبوة', 'bottle'),
    (String, String) carton = ('كرتونة', 'carton'),
    (String, String) pack = ('شدّة', 'pack'),
  }) async {
    final shop = PriceCheckShop._();
    final sql = database.db;
    final currencies = CurrencyRepository(sql, SettingsRepository(sql));
    await sql.update(
      'currencies',
      {'rate_num': 13000, 'rate_den': 1, 'rate_updated_at': 1},
      where: 'code = ?',
      whereArgs: ['USD'],
    );
    await currencies.setPriceRounding('SYP', 50);
    final pricing = PricingRepository(sql);
    for (final (id, ar, en, rule) in levels) {
      await pricing.saveLevel(PriceLevel(
        id: id,
        nameAr: ar,
        nameEn: en,
        isActive: true,
        ruleBasisPoints: rule,
      ));
    }
    Future<int> unit((String, String) names) => sql.insert('units', {
          'name_ar': names.$1,
          'name_en': names.$2,
          'is_preset': 0,
          'is_active': 1,
          'sort_order': 90,
        });
    final bottleId = await unit(bottle);
    final products = ProductRepository(sql);
    shop.oilId = await products.insert(Product(
      name: oilName,
      code: oilCode,
      barcode: oilBarcode,
      kind: ProductKind.goods,
      unitId: bottleId,
      priceMinor: 1250,
      currencyCode: 'SYP',
    ));
    await pricing.setLevelPrice(shop.oilId, 2, 1100);
    final saved = await pricing.savePackages(shop.oilId, [
      ProductPackage(
        productId: shop.oilId,
        unitId: await unit(carton),
        factorThousandths: 12000,
        barcode: cartonBarcode,
        priceMinor: 14000,
        levelPrices: const {2: 12500},
      ),
      ProductPackage(
        productId: shop.oilId,
        unitId: await unit(pack),
        factorThousandths: 6000,
        roundPrice: true,
      ),
    ]);
    shop.cartonId = saved[0].id!;
    shop.packId = saved[1].id!;
    shop.oil = (await products.getById(shop.oilId))!;
    shop.chargerId = await products.insert(const Product(
      name: chargerName,
      code: chargerCode,
      kind: ProductKind.goods,
      priceMinor: 250,
      currencyCode: 'USD',
    ));
    shop.teaId = await products.insert(const Product(
      name: teaName,
      barcode: teaBarcode,
      kind: ProductKind.goods,
      priceMinor: 900,
      currencyCode: 'SYP',
    ));
    await products.setActive(shop.teaId, false);
    for (final name in ['Olive oil 500 ml', 'Olive soap']) {
      await products.insert(Product(
        name: name,
        kind: ProductKind.goods,
        priceMinor: 3000,
        currencyCode: 'SYP',
      ));
    }
    shop.customerId = await CustomerRepository(sql).insert(
      Customer(name: customerName, priceLevelId: 3),
    );
    await pricing.setCustomerPrice(
      customerId: shop.customerId,
      productId: shop.oilId,
      priceMinor: 1000,
    );
    return shop;
  }
}

/// Every row of every table, for "nothing was written".
Future<Map<String, List<Map<String, Object?>>>> dumpDatabase(
  AppDatabase database,
) async {
  final tables = await database.db.rawQuery(
      "SELECT name, sql FROM sqlite_master WHERE type = 'table' "
      "AND name NOT LIKE 'sqlite_%' AND name != 'android_metadata' "
      'ORDER BY name');
  return {
    for (final table in tables)
      table['name'] as String: [
        // By rowid — or by key, for the tables schema 14 keeps WITHOUT
        // ROWID (the tombstones, two small local tables).
        for (final row in await database.db.rawQuery(
          'SELECT * FROM ${table['name']} ORDER BY '
          '${'${table['sql']}'.toUpperCase().contains('WITHOUT ROWID') ? '1' : 'rowid'}',
        ))
          Map<String, Object?>.of(row),
      ],
  };
}
