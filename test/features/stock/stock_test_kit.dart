import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/domain/models/stock.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/db_test_utils.dart';

export '../catalog_test_kit.dart' show settle, animated, onDb, reach, reachAndTap;
export '../permissions/permissions_test_kit.dart' show pumpAs, permTest, unpump;

/// What the STOCK widget tests share (app 2.0.0): a small shop that keeps
/// stock, and its numbers read straight from the database.
class StockShop {
  StockShop._(this.database, this.unit, this.box);

  final AppDatabase database;

  Database get db => database.db;
  StockRepository get stock => StockRepository(db);

  /// The preset units "piece" and "box".
  final int unit;
  final int box;

  late int sugar;
  late int tea;
  late int oil;

  /// The shop's own place; 0 while stock is off.
  int place = 0;

  /// Sugar, Tea and Oil, none of them counted. [on] false: the shop keeps no
  /// stock (the feature is off).
  static Future<StockShop> open({
    bool on = true,
    AppDatabase? database,
    List<Feature> features = const [],
  }) async {
    final app = database ?? await openTestDb();
    final units = {
      for (final row in await app.db.query('units'))
        row['name_en']! as String: row['id']! as int,
    };
    final shop = StockShop._(app, units['piece']!, units['box']!);
    shop
      ..sugar = await insertProduct(app.db, name: 'Sugar', unitId: shop.unit)
      ..tea = await insertProduct(app.db, name: 'Tea', unitId: shop.unit)
      ..oil = await insertProduct(app.db, name: 'Oil', unitId: shop.unit);
    if (on) await shop.switchOn();
    FeatureGate.switchOn([if (on) Feature.inventory, ...features]);
    return shop;
  }

  Future<void> switchOn() async {
    await stock.switchOn();
    place = (await stock.here())!.id;
  }

  Future<void> close() async {
    FeatureGate.reset();
    await database.close();
  }

  Future<Product> product(int id) async =>
      (await ProductRepository(db).getById(id))!;

  Future<void> count(int id, int pieces) => stock.count(
        productId: id,
        locationId: place,
        countedThousandths: pieces * 1000,
      );

  /// How many there are, in pieces; null = not counted.
  Future<num?> has(int id) async {
    final found = (await stock.stockOf([id], locationId: place))[id];
    return found == null || !found.isCounted
        ? null
        : found.qtyThousandths / 1000;
  }

  Future<void> belowZero(BelowZero mode) => stock.setBelowZero(place, mode);

  Future<List<Map<String, Object?>>> moves(int id) => db.query(
        'stock_movements',
        where: 'product_id = ?',
        whereArgs: [id],
        orderBy: 'id',
      );

  Future<int> sales() async => (await db.query('invoices')).length;

  Future<List<Map<String, Object?>>> audit(String action) =>
      db.query('audit_log', where: 'action = ?', whereArgs: [action]);
}

Finder key(String value) => find.byKey(ValueKey(value));

/// The text of a widget found by its key (a [Text], or a widget around one).
String textOf(WidgetTester tester, String name) {
  final found = find.descendant(
    of: key(name),
    matching: find.byType(Text),
    matchRoot: true,
  );
  return tester.widget<Text>(found.first).data!;
}

CartLine lineOf(Product product, {int pieces = 1}) => CartLine(
      productId: product.id,
      name: product.name,
      unitId: product.unitId,
      unitName: 'piece',
      unitPriceMinor: product.priceMinor,
      priceCurrencyCode: 'SYP',
      qtyThousandths: pieces * 1000,
    );

/// The container of the app on screen.
ProviderContainer appOf(WidgetTester tester) => ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
      listen: false,
    );
