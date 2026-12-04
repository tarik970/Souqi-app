import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/price_change_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/data/repositories/unit_repository.dart';
import 'package:souqi/domain/models/price_change.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// The bulk price change per PRICE LEVEL and with PACKAGES (wholesale,
/// schema version 10). The Retail change without packages — all there is
/// while the features are off — is `price_change_repository_test.dart`,
/// unchanged.
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late Database db;
  late PriceChangeRepository prices;
  late PricingRepository pricing;
  late int piece, carton, pack;
  late int sugar, bread, oil, tea;
  late int sugarCarton, sugarPack, breadCarton, oilCarton;

  Future<int> priceOf(int id) async => (await db.query('products',
          columns: ['price_minor'], where: 'id = ?', whereArgs: [id]))
      .first['price_minor'] as int;

  Future<ProductPackage> packageOf(int productId, int unitId) async =>
      (await pricing.packagesOf(productId))
          .firstWhere((k) => k.unitId == unitId);

  ProductPackage package(
    int productId,
    int unitId,
    int factor, {
    int? price,
    Map<int, int> levelPrices = const {},
  }) =>
      ProductPackage(
        productId: productId,
        unitId: unitId,
        factorThousandths: factor,
        priceMinor: price,
        levelPrices: levelPrices,
      );

  setUp(() async {
    database = await openTestDb();
    db = database.db;
    prices = PriceChangeRepository(db);
    pricing = PricingRepository(db);
    final units = UnitRepository(db);
    piece = await units.insertCustom('piece-x');
    carton = await units.insertCustom('carton');
    pack = await units.insertCustom('pack');
    sugar = await insertProduct(db, name: 'Sugar', code: '1', unitId: piece);
    bread = await insertProduct(db, name: 'Bread', code: '2', unitId: piece);
    oil = await insertProduct(db,
        name: 'Oil', code: '3', unitId: piece, currency: 'USD');
    tea = await insertProduct(db, name: 'Tea', code: '4', unitId: piece);
    Future<void> price(int id, int minor) => db.update(
          'products',
          {'price_minor': minor},
          where: 'id = ?',
          whereArgs: [id],
        );
    await price(sugar, 1000);
    await price(bread, 500);
    await price(oil, 1299); // 12.99 USD
    await price(tea, 2000);

    // Wholesale (level 2) prices: Sugar and Oil have their own, Bread and
    // Tea fall back to Retail. Level 3: Sugar only.
    await pricing.setLevelPrice(sugar, 2, 900);
    await pricing.setLevelPrice(oil, 2, 1100);
    await pricing.setLevelPrice(sugar, 3, 850);

    // Sugar: a carton with its own Retail price and its own Wholesale
    // price, and a pack priced as unit price × quantity (no price of its
    // own at Retail) with a Wholesale price.
    await pricing.savePackages(sugar, [
      package(sugar, carton, 12000, price: 11000, levelPrices: {2: 10000}),
      package(sugar, pack, 6000, levelPrices: {2: 5200}),
    ]);
    // Bread: a carton with its own Retail price only. Oil: the same, USD.
    await pricing.savePackages(bread, [
      package(bread, carton, 10000, price: 4800),
    ]);
    await pricing.savePackages(oil, [
      package(oil, carton, 6000, price: 7500),
    ]);
    sugarCarton = (await packageOf(sugar, carton)).id!;
    sugarPack = (await packageOf(sugar, pack)).id!;
    breadCarton = (await packageOf(bread, carton)).id!;
    oilCarton = (await packageOf(oil, carton)).id!;
  });

  tearDown(() => database.close());

  /// (product, package) → new price, of the lines that change.
  Map<(int, int), int> changes(PriceChangePlan plan) => {
        for (final line in plan.changing)
          (line.productId, line.packageId): line.newPriceMinor,
      };

  group('Retail', () {
    test('without packages it is the change it always was: products only, '
        'and nothing else moves', () async {
      final plan = await prices.preview(
        basisPoints: 1000,
        rounding: PriceRounding.none,
        scope: PriceChangeScope.all,
      );
      expect(plan.levelId, retailLevelId);
      expect(plan.lines.map((l) => l.name), ['Bread', 'Oil', 'Sugar', 'Tea']);
      expect(plan.lines.every((l) => l.packageId == 0), isTrue);

      expect(await prices.apply(plan), 4);
      expect(await priceOf(sugar), 1100);
      // The packages' own prices and every level price are where they were.
      expect((await packageOf(sugar, carton)).priceMinor, 11000);
      expect((await packageOf(bread, carton)).priceMinor, 4800);
      expect(await pricing.levelPricesOf(sugar), {2: 900, 3: 850});
      expect((await packageOf(sugar, carton)).levelPrices, {2: 10000});

      final change = (await db.query('price_changes')).single;
      expect(change['level_id'], retailLevelId);
      final items = await db.query('price_change_items');
      expect(items.every((i) => i['package_id'] == 0), isTrue);
      // The audit line reads as before: no level, no packages.
      final audit = (await AuditRepository(db).list()).first;
      expect(audit.action, AuditAction.priceBulkChange.db);
      expect(audit.details.containsKey('level'), isFalse);
      expect(audit.details.containsKey('packages'), isFalse);
      expect(audit.details['products'], 4);

      expect((await prices.lastUndoable())!.levelId, retailLevelId);
      final undone = await prices.undoLast();
      expect(undone!.restored, 4);
      expect(await priceOf(sugar), 1000);
    });

    test('with packages: the prices GIVEN to packages change too, each '
        'under its product; a package priced by its product is not listed',
        () async {
      final plan = await prices.preview(
        basisPoints: 1000,
        rounding: PriceRounding.nearest100,
        scope: PriceChangeScope.all,
        includePackages: true,
      );
      // By product name, each product's own price first, then its packages.
      expect(
        plan.lines.map((l) => (l.name, l.packageId)),
        [
          ('Bread', 0),
          ('Bread', breadCarton),
          ('Oil', 0),
          ('Oil', oilCarton),
          ('Sugar', 0),
          ('Sugar', sugarCarton),
          ('Tea', 0),
        ],
      );
      expect(
        plan.lines.firstWhere((l) => l.packageId == sugarCarton).unitId,
        carton,
      );
      expect(changes(plan), {
        (bread, 0): 600, // 550 → 600
        (bread, breadCarton): 5300, // 5280 → 5300
        (oil, 0): 1400, // 1428.9 → 1400
        (oil, oilCarton): 8300, // 8250 → 8300 (half-up)
        (sugar, 0): 1100,
        (sugar, sugarCarton): 12100,
        (tea, 0): 2200,
      });

      expect(await prices.apply(plan), 7);
      expect(await priceOf(bread), 600);
      expect((await packageOf(bread, carton)).priceMinor, 5300);
      expect((await packageOf(sugar, carton)).priceMinor, 12100);
      // Still priced by its product; its Wholesale price is another level.
      expect((await packageOf(sugar, pack)).priceMinor, isNull);
      expect((await packageOf(sugar, pack)).levelPrices, {2: 5200});
      expect(await pricing.levelPricesOf(sugar), {2: 900, 3: 850});

      final items = await db.query('price_change_items',
          where: 'product_id = ?', whereArgs: [sugar], orderBy: 'package_id');
      expect(items.map((i) => i['package_id']), [0, sugarCarton]);
      final audit = (await AuditRepository(db).list()).first;
      expect(audit.details['products'], 7);
      expect(audit.details['packages'], 3);
      expect(audit.details.containsKey('level'), isFalse);
    });

    test('undo puts back exactly what the change set — product or package '
        '— and leaves alone what was changed again since', () async {
      final plan = await prices.preview(
        basisPoints: 1000,
        rounding: PriceRounding.none,
        scope: PriceChangeScope.all,
        includePackages: true,
      );
      expect(await prices.apply(plan), 7);
      // Since then: Bread's carton was repriced by hand, Sugar's carton was
      // made "unit price × quantity", and Oil's carton was removed.
      await db.update('product_packages', {'price_minor': 6000},
          where: 'id = ?', whereArgs: [breadCarton]);
      await db.update('product_packages', {'price_minor': null},
          where: 'id = ?', whereArgs: [sugarCarton]);
      await pricing.savePackages(oil, const []);

      final undone = await prices.undoLast();
      expect(undone!.restored, 4);
      expect(undone.skipped, 3);
      expect(await priceOf(bread), 500);
      expect(await priceOf(sugar), 1000);
      expect(await priceOf(oil), 1299);
      expect((await packageOf(bread, carton)).priceMinor, 6000);
      expect((await packageOf(sugar, carton)).priceMinor, isNull);
      expect(await prices.lastUndoable(), isNull);
      expect(await prices.undoLast(), isNull);
    });

    test('the scope still holds for packages: one currency, a chosen few',
        () async {
      final usd = await prices.preview(
        basisPoints: 1000,
        rounding: PriceRounding.none,
        scope: PriceChangeScope.currency,
        currencyCode: 'USD',
        includePackages: true,
      );
      expect(usd.lines.map((l) => (l.productId, l.packageId)),
          [(oil, 0), (oil, oilCarton)]);
      expect(usd.scopeCurrency, 'USD');

      final chosen = await prices.preview(
        basisPoints: -1000,
        rounding: PriceRounding.none,
        scope: PriceChangeScope.selected,
        productIds: {bread, tea},
        includePackages: true,
      );
      expect(chosen.lines.map((l) => (l.productId, l.packageId)),
          [(bread, 0), (bread, breadCarton), (tea, 0)]);

      final none = await prices.preview(
        basisPoints: 1000,
        rounding: PriceRounding.none,
        scope: PriceChangeScope.selected,
        includePackages: true,
      );
      expect(none.lines, isEmpty);

      // A product moved to another currency after the preview is no longer
      // in scope — and neither is its package.
      await db.update('products', {'currency_code': 'SYP'},
          where: 'id = ?', whereArgs: [oil]);
      expect(await prices.apply(usd), 0);
      expect((await packageOf(oil, carton)).priceMinor, 7500);
    });
  });

  group('a level above Retail', () {
    test('only the prices that were SET for the level change; Retail and '
        'the other levels do not move', () async {
      final plan = await prices.preview(
        basisPoints: 1000,
        rounding: PriceRounding.none,
        scope: PriceChangeScope.all,
        levelId: 2,
      );
      expect(plan.levelId, 2);
      // Bread and Tea have no Wholesale price: they follow Retail.
      expect(plan.lines.map((l) => (l.name, l.packageId)),
          [('Oil', 0), ('Sugar', 0)]);
      expect(changes(plan), {(oil, 0): 1210, (sugar, 0): 990});

      final at = DateTime.utc(2026, 12, 4, 9);
      expect(await prices.apply(plan, now: at), 2);
      expect(await pricing.levelPricesOf(sugar), {2: 990, 3: 850});
      expect(await pricing.levelPricesOf(oil), {2: 1210});
      expect(await pricing.levelPricesOf(bread), isEmpty);
      for (final (id, retail) in [
        (sugar, 1000),
        (bread, 500),
        (oil, 1299),
        (tea, 2000),
      ]) {
        expect(await priceOf(id), retail);
      }
      // Without packages in the change, theirs stay.
      expect((await packageOf(sugar, carton)).levelPrices, {2: 10000});
      expect((await packageOf(sugar, carton)).priceMinor, 11000);

      final record = (await prices.lastUndoable())!;
      expect(record.levelId, 2);
      expect(record.productCount, 2);
      final audit = (await AuditRepository(db).list()).first;
      expect(audit.action, AuditAction.priceBulkChange.db);
      expect(audit.details['level'], 2);
      expect(audit.details['level_ar'], 'جملة');
      expect(audit.details['level_en'], 'Wholesale');
      expect(audit.details['percent'], '+10 %');
      expect(audit.details['products'], 2);
    });

    test('with packages: the packages\' prices at that level too',
        () async {
      final plan = await prices.preview(
        basisPoints: -1000,
        rounding: PriceRounding.nearest100,
        scope: PriceChangeScope.all,
        levelId: 2,
        includePackages: true,
      );
      expect(
        plan.lines.map((l) => (l.name, l.packageId)),
        [
          ('Oil', 0),
          ('Sugar', 0),
          ('Sugar', sugarCarton),
          ('Sugar', sugarPack),
        ],
      );
      expect(changes(plan), {
        (oil, 0): 1000, // 990 → 1000
        (sugar, 0): 800, // 810 → 800
        (sugar, sugarCarton): 9000,
        (sugar, sugarPack): 4700, // 4680 → 4700
      });
      expect(await prices.apply(plan), 4);
      expect((await packageOf(sugar, carton)).levelPrices, {2: 9000});
      expect((await packageOf(sugar, pack)).levelPrices, {2: 4700});
      // The packages' Retail prices are another level's business.
      expect((await packageOf(sugar, carton)).priceMinor, 11000);
      expect((await packageOf(sugar, pack)).priceMinor, isNull);
      expect(await pricing.levelPricesOf(sugar), {2: 800, 3: 850});
      expect((await AuditRepository(db).list()).first.details['packages'], 2);
    });

    test('undo restores the level\'s prices where they still are what the '
        'change set', () async {
      final plan = await prices.preview(
        basisPoints: 1000,
        rounding: PriceRounding.none,
        scope: PriceChangeScope.all,
        levelId: 2,
        includePackages: true,
      );
      expect(await prices.apply(plan), 4);
      expect(await pricing.levelPricesOf(sugar), {2: 990, 3: 850});
      expect((await packageOf(sugar, carton)).levelPrices, {2: 11000});

      // Since then: Oil's Wholesale price was removed (it follows Retail
      // again), and Sugar's pack was repriced at Wholesale by a sale.
      await pricing.setLevelPrice(oil, 2, null);
      await pricing.updatePriceFromSale(
        sugar,
        packageId: sugarPack,
        levelId: 2,
        priceMinor: 6000,
        currencyCode: 'SYP',
      );
      // A Retail price that happens to equal what the change set at
      // Wholesale is not the change's to touch.
      await db.update('products', {'price_minor': 990},
          where: 'id = ?', whereArgs: [sugar]);

      final undone = await prices.undoLast();
      expect(undone!.restored, 2);
      expect(undone.skipped, 2);
      expect(await pricing.levelPricesOf(sugar), {2: 900, 3: 850});
      expect((await packageOf(sugar, carton)).levelPrices, {2: 10000});
      expect((await packageOf(sugar, pack)).levelPrices, {2: 6000});
      expect(await pricing.levelPricesOf(oil), isEmpty);
      expect(await priceOf(sugar), 990);

      final audit = (await AuditRepository(db).list()).first;
      expect(audit.action, AuditAction.priceBulkUndo.db);
      expect(audit.details['level_en'], 'Wholesale');
      expect(audit.details['products'], 2);
      expect(audit.details['skipped'], 2);
    });

    test('each level is its own: level 3 changes level 3', () async {
      final plan = await prices.preview(
        basisPoints: 2000,
        rounding: PriceRounding.none,
        scope: PriceChangeScope.all,
        levelId: 3,
        includePackages: true,
      );
      expect(plan.lines.map((l) => (l.productId, l.packageId)), [(sugar, 0)]);
      expect(await prices.apply(plan), 1);
      expect(await pricing.levelPricesOf(sugar), {2: 900, 3: 1020});

      // A price changed after the preview is written from what it is NOW.
      final again = await prices.preview(
        basisPoints: 1000,
        rounding: PriceRounding.none,
        scope: PriceChangeScope.selected,
        productIds: {sugar},
        levelId: 3,
      );
      await pricing.setLevelPrice(sugar, 3, 2000);
      expect(await prices.apply(again), 1);
      expect(await pricing.levelPricesOf(sugar), {2: 900, 3: 2200});
      // And one whose level price was removed meanwhile is skipped.
      await pricing.setLevelPrice(sugar, 3, null);
      expect(await prices.apply(again), 0);
      expect(await pricing.levelPricesOf(sugar), {2: 900});
    });

    test('a currency scope at a level', () async {
      final plan = await prices.preview(
        basisPoints: 1000,
        rounding: PriceRounding.none,
        scope: PriceChangeScope.currency,
        currencyCode: 'SYP',
        levelId: 2,
        includePackages: true,
      );
      expect(plan.lines.every((l) => l.productId == sugar), isTrue);
      expect(plan.lines, hasLength(3));
      expect(await prices.apply(plan), 3);
      expect(await pricing.levelPricesOf(oil), {2: 1100});
    });
  });
}
