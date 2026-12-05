import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/cost_change_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/domain/models/cost_change.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';
import 'db_test_utils.dart';

/// BULK COST CHANGE and its one-step undo (app 1.2.0): the supplier's new
/// price list — every saved cost up or down by one percentage.
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late CostChangeRepository costs;
  late ProductRepository products;
  late int sugar, bread, oil, tea, rice;
  late int cartonId, packId;

  Future<void> cost(int id, int? minor, [String currency = 'SYP']) =>
      database.db.update(
        'products',
        {
          'cost_minor': minor,
          'cost_currency_code': minor == null ? null : currency,
        },
        where: 'id = ?',
        whereArgs: [id],
      );

  Future<int?> costOf(int id) async => (await products.getById(id))!.costMinor;

  Future<int?> packageCost(int id) async => (await database.db.query(
        'product_packages',
        where: 'id = ?',
        whereArgs: [id],
      ))
          .single['cost_minor'] as int?;

  Future<List<Map<String, Object?>>> audit() async => [
        for (final row in await database.db.query('audit_log', orderBy: 'id'))
          {
            'action': row['action'],
            ...(jsonDecode(row['details'] as String) as Map<String, Object?>),
          },
      ];

  setUp(() async {
    database = await openTestDb();
    costs = CostChangeRepository(database.db);
    products = ProductRepository(database.db);
    final piece = await insertUnit(database.db);
    Future<int> unit(String name) => database.db.insert('units', {
          'name_ar': name,
          'name_en': name,
          'is_preset': 0,
          'is_active': 1,
          'sort_order': 50,
        });
    final carton = await unit('carton');
    final pack = await unit('pack');
    sugar = await insertProduct(database.db,
        name: 'Sugar', code: '1', unitId: piece);
    bread = await insertProduct(database.db, name: 'Bread', code: '2');
    oil = await insertProduct(database.db, name: 'Oil', code: '3');
    tea = await insertProduct(database.db, name: 'Tea', code: '4');
    rice = await insertProduct(database.db, name: 'Rice', code: '5');
    await cost(sugar, 2600);
    await cost(bread, 1000);
    await cost(oil, 1299, 'USD'); // 12.99 USD
    await cost(rice, 0); // free to the shop: a cost, and it stays zero
    // Tea has no cost.
    final saved = await PricingRepository(database.db).savePackages(sugar, [
      // A carton with a cost of its own.
      ProductPackage(
        productId: sugar,
        unitId: carton,
        factorThousandths: 12000,
        costMinor: 30000,
      ),
      // A pack costed as 6 × the product: it follows the product.
      ProductPackage(productId: sugar, unitId: pack, factorThousandths: 6000),
    ]);
    cartonId = saved[0].id!;
    packId = saved[1].id!;
  });

  tearDown(() => database.close());

  test('preview: all, one cost currency, a chosen few — the products '
      'without a cost are counted, nothing is written', () async {
    final all = await costs.preview(
      basisPoints: 1000,
      rounding: PriceRounding.none,
      scope: PriceChangeScope.all,
    );
    // By name; a product's own cost, then its packages' own costs.
    expect(
      [for (final line in all.lines) (line.name, line.packageId)],
      [
        ('Bread', 0),
        ('Oil', 0),
        ('Rice', 0),
        ('Sugar', 0),
        ('Sugar', cartonId),
      ],
    );
    expect(all.lines[1].currencyCode, 'USD');
    expect(
      [for (final line in all.changing) line.newPriceMinor],
      [1100, 1429, 2860, 33000],
    );
    expect(all.withoutCost, 1, reason: 'tea');

    final usd = await costs.preview(
      basisPoints: 1000,
      rounding: PriceRounding.none,
      scope: PriceChangeScope.currency,
      currencyCode: 'USD',
    );
    expect(usd.lines.map((l) => l.productId), [oil]);
    expect(usd.scopeCurrency, 'USD');
    expect(usd.withoutCost, 0);

    final chosen = await costs.preview(
      basisPoints: -1000,
      rounding: PriceRounding.nearest100,
      scope: PriceChangeScope.selected,
      productIds: {sugar, tea, rice},
    );
    expect(
      [for (final line in chosen.lines) (line.productId, line.packageId)],
      [(rice, 0), (sugar, 0), (sugar, cartonId)],
    );
    // 2,340 → 2,300; 27,000.
    expect(
      [for (final line in chosen.changing) line.newPriceMinor],
      [2300, 27000],
    );
    expect(chosen.withoutCost, 1);

    final none = await costs.preview(
      basisPoints: 1000,
      rounding: PriceRounding.none,
      scope: PriceChangeScope.selected,
    );
    expect(none.lines, isEmpty);
    expect(none.withoutCost, 0);

    expect(await costOf(sugar), 2600);
    expect(await database.db.query('cost_changes'), isEmpty);
    expect(await database.db.query('audit_log'), isEmpty);
  });

  test('apply: every cost, the undo record and the audit line together — '
      'no price is touched', () async {
    final plan = await costs.preview(
      basisPoints: 1000,
      rounding: PriceRounding.nearest50,
      scope: PriceChangeScope.all,
    );
    final at = DateTime.utc(2026, 12, 1, 9);
    expect(await costs.apply(plan, now: at), 4); // rice is 0 and stays 0
    expect(await costOf(sugar), 2850); // 2,860 → 2,850
    expect(await costOf(bread), 1100);
    expect(await costOf(oil), 1450); // 14.29 → 14.50
    expect(await costOf(rice), 0);
    expect(await costOf(tea), isNull, reason: 'unknown stays unknown');
    expect(await packageCost(cartonId), 33000);
    expect(await packageCost(packId), isNull, reason: 'follows its product');
    for (final id in [sugar, bread, oil, tea, rice]) {
      final product = (await products.getById(id))!;
      expect(product.priceMinor, 1000, reason: product.name);
    }
    expect((await products.getById(oil))!.costCurrencyCode, 'USD');

    final record = (await costs.lastUndoable())!;
    expect(record.basisPoints, 1000);
    expect(record.rounding, PriceRounding.nearest50);
    expect(record.scope, PriceChangeScope.all);
    expect(record.scopeCurrency, isNull);
    expect(record.costCount, 4);
    expect(record.createdAt, at);
    final items = await database.db.query(
      'cost_change_items',
      orderBy: 'product_id, package_id',
    );
    expect(
      [
        for (final item in items)
          (
            item['product_id'],
            item['package_id'],
            item['currency_code'],
            item['old_cost_minor'],
            item['new_cost_minor'],
          ),
      ],
      [
        (sugar, 0, 'SYP', 2600, 2850),
        (sugar, cartonId, 'SYP', 30000, 33000),
        (bread, 0, 'SYP', 1000, 1100),
        (oil, 0, 'USD', 1299, 1450),
      ],
    );

    final line = (await audit()).single;
    expect(line['action'], 'COST_BULK_CHANGE');
    expect(line['percent'], '+10 %');
    expect(line['rounding'], 50);
    expect(line['scope'], 'ALL');
    expect(line['products'], 4);
    expect(line['packages'], 1);
    expect(line['skipped'], 1, reason: 'tea has no cost');
  });

  test('one cost currency: only the products costed in it', () async {
    final plan = await costs.preview(
      basisPoints: -500,
      rounding: PriceRounding.none,
      scope: PriceChangeScope.currency,
      currencyCode: 'USD',
    );
    expect(await costs.apply(plan), 1);
    expect(await costOf(oil), 1234); // 12.99 − 5 % = 12.3405
    expect(await costOf(sugar), 2600);
    expect(await packageCost(cartonId), 30000);
    final line = (await audit()).single;
    expect(line['percent'], '−5 %');
    expect(line['currency'], 'USD');
    expect(line['products'], 1);
    expect(line.containsKey('skipped'), isFalse);
    expect(line.containsKey('packages'), isFalse);
  });

  test('a cost changed between preview and apply is scaled from its '
      'current value; one cleared meanwhile is left unknown', () async {
    final plan = await costs.preview(
      basisPoints: 1000,
      rounding: PriceRounding.none,
      scope: PriceChangeScope.selected,
      productIds: {sugar, bread},
    );
    await cost(sugar, 3000);
    await cost(bread, null);
    expect(await costs.apply(plan), 2); // sugar and its carton
    expect(await costOf(sugar), 3300);
    expect(await costOf(bread), isNull);
  });

  test('undo puts the old costs back, once, and leaves alone a cost '
      'changed again since', () async {
    final plan = await costs.preview(
      basisPoints: 1000,
      rounding: PriceRounding.none,
      scope: PriceChangeScope.all,
    );
    await costs.apply(plan);
    // The owner typed a newer cost for bread afterwards, and cleared the
    // carton's.
    await cost(bread, 1250);
    await database.db.update('product_packages', {'cost_minor': null},
        where: 'id = ?', whereArgs: [cartonId]);

    final undone = (await costs.undoLast())!;
    expect(undone.restored, 2);
    expect(undone.skipped, 2);
    expect(await costOf(sugar), 2600);
    expect(await costOf(oil), 1299);
    expect(await costOf(bread), 1250, reason: 'the newer decision stays');
    expect(await packageCost(cartonId), isNull);

    // One step: nothing more to undo.
    expect(await costs.lastUndoable(), isNull);
    expect(await costs.undoLast(), isNull);
    final lines = await audit();
    expect(
      [for (final line in lines) line['action']],
      ['COST_BULK_CHANGE', 'COST_BULK_UNDO'],
    );
    expect(lines[1]['percent'], '+10 %');
    expect(lines[1]['products'], 2);
    expect(lines[1]['skipped'], 2);
  });

  test('undo leaves a cost that moved to another currency', () async {
    await costs.apply(await costs.preview(
      basisPoints: 1000,
      rounding: PriceRounding.none,
      scope: PriceChangeScope.selected,
      productIds: {bread},
    ));
    expect(await costOf(bread), 1100);
    // Same number, now in dollars: not the cost the change set.
    await cost(bread, 1100, 'USD');
    final undone = (await costs.undoLast())!;
    expect(undone.restored, 0);
    expect(undone.skipped, 1);
    expect(await costOf(bread), 1100);
    expect((await products.getById(bread))!.costCurrencyCode, 'USD');
  });

  test('a second change replaces the undo record: one step only', () async {
    Future<CostChangePlan> plan(int bp) => costs.preview(
          basisPoints: bp,
          rounding: PriceRounding.none,
          scope: PriceChangeScope.selected,
          productIds: {bread},
        );
    await costs.apply(await plan(1000)); // 1,100
    await costs.apply(await plan(1000)); // 1,210
    expect(await database.db.query('cost_changes'), hasLength(1));
    expect(await database.db.query('cost_change_items'), hasLength(1));
    await costs.undoLast();
    expect(await costOf(bread), 1100, reason: 'only the last change is undone');
    expect(await costs.undoLast(), isNull);
  });

  test('a change that changes nothing leaves nothing to undo', () async {
    final plan = await costs.preview(
      basisPoints: 1000,
      rounding: PriceRounding.none,
      scope: PriceChangeScope.selected,
      productIds: {tea, rice},
    );
    expect(plan.changing, isEmpty);
    expect(plan.withoutCost, 1);
    expect(await costs.apply(plan), 0);
    expect(await costs.lastUndoable(), isNull);
  });

  test('a product deleted after the change: undo restores the others',
      () async {
    await costs.apply(await costs.preview(
      basisPoints: 1000,
      rounding: PriceRounding.none,
      scope: PriceChangeScope.all,
    ));
    await database.db.delete('products', where: 'id = ?', whereArgs: [bread]);
    final undone = (await costs.undoLast())!;
    expect(undone.restored, 3);
    expect(undone.skipped, 1);
    expect(await costOf(sugar), 2600);
    expect(await packageCost(cartonId), 30000);
  });

  test('a sale keeps the cost it was made at, through a change and its undo',
      () async {
    final shop = await TestShop.open();
    addTearDown(shop.close);
    final shopCosts = CostChangeRepository(shop.db);
    await shop.db.update(
      'products',
      {'cost_minor': 1000, 'cost_currency_code': 'SYP'},
      where: 'id = ?',
      whereArgs: [shop.teaId],
    );
    Future<Object?> sell() async {
      final invoice = await shop.sell([shop.tea(qty: 2000)]);
      return (await shop.db.query(
        'invoice_items',
        where: 'invoice_id = ?',
        whereArgs: [invoice.id],
      ))
          .single['cost_base_minor'];
    }

    expect(await sell(), 2000);
    await shopCosts.apply(await shopCosts.preview(
      basisPoints: 2500,
      rounding: PriceRounding.none,
      scope: PriceChangeScope.all,
    ));
    expect(await sell(), 2500);
    await shopCosts.undoLast();
    expect(await sell(), 2000);
    expect(
      [
        for (final row in await shop.db.query('invoice_items', orderBy: 'id'))
          row['cost_base_minor'],
      ],
      [2000, 2500, 2000],
    );
  });

  test('saving a product\'s packages again keeps what the undo points at',
      () async {
    await costs.apply(await costs.preview(
      basisPoints: 1000,
      rounding: PriceRounding.none,
      scope: PriceChangeScope.all,
    ));
    // The product form saves the packages again (same units).
    final pricing = PricingRepository(database.db);
    final current = await pricing.packagesOf(sugar);
    await pricing.savePackages(sugar, current);
    expect(await packageCost(cartonId), 33000);
    final undone = (await costs.undoLast())!;
    expect(undone.skipped, 0);
    expect(await packageCost(cartonId), 30000);
  });
}
