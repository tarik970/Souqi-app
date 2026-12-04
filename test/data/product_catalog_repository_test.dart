import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/data/repositories/product_catalog_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/unit_repository.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// The product form's Save and the audited save of a price level
/// (wholesale): each is ONE transaction.
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late Database db;
  late ProductCatalogRepository catalog;
  late PricingRepository pricing;
  late ProductRepository products;
  late int piece, carton, pack;

  // One code in its two spellings: the UPC-A and its EAN-13.
  const upcA = '036000291452';
  const ean13 = '0036000291452';
  const otherEan = '4006381333931';

  setUp(() async {
    database = await openTestDb();
    db = database.db;
    catalog = ProductCatalogRepository(db);
    pricing = PricingRepository(db);
    products = ProductRepository(db);
    final units = UnitRepository(db);
    piece = await units.insertCustom('piece-x');
    carton = await units.insertCustom('carton');
    pack = await units.insertCustom('pack');
  });

  tearDown(() => database.close());

  Product sugar({
    int? id,
    String name = 'Sugar',
    String? barcode,
    int price = 1000,
    int? unitId,
    ProductKind kind = ProductKind.goods,
  }) =>
      Product(
        id: id,
        name: name,
        barcode: barcode,
        kind: kind,
        unitId: kind == ProductKind.goods ? unitId ?? piece : null,
        priceMinor: price,
        currencyCode: 'SYP',
      );

  ProductPackage package(
    int unitId,
    int factor, {
    String? barcode,
    int? price,
    bool round = false,
    Map<int, int> levelPrices = const {},
  }) =>
      ProductPackage(
        productId: 0, // the repository puts the product's id in
        unitId: unitId,
        factorThousandths: factor,
        barcode: barcode,
        priceMinor: price,
        roundPrice: round,
        levelPrices: levelPrices,
      );

  group('saveProduct', () {
    test('a new product with its level prices and packages, in one go',
        () async {
      final id = await catalog.saveProduct(
        sugar(barcode: otherEan),
        levelPrices: {2: 900, 3: null},
        packages: [
          package(carton, 12000,
              barcode: upcA, price: 11000, levelPrices: {2: 10000}),
          package(pack, 6000, round: true),
        ],
      );

      final saved = (await products.getById(id))!;
      expect(saved.name, 'Sugar');
      expect(saved.barcode, otherEan);
      expect(await pricing.levelPricesOf(id), {2: 900});
      final packages = await pricing.packagesOf(id);
      expect(packages.map((k) => k.unitId), [carton, pack]);
      expect(packages.map((k) => k.productId), [id, id]);
      // Through the one barcode normalizer: the UPC-A is stored as EAN-13.
      expect(packages.first.barcode, ean13);
      expect(packages.first.priceMinor, 11000);
      expect(packages.first.levelPrices, {2: 10000});
      expect(packages.last.priceMinor, isNull);
      expect(packages.last.roundPrice, isTrue);
    });

    test('ALL OR NOTHING: a refused package leaves the product, its level '
        'prices and its packages exactly as they were', () async {
      final tea = await catalog.saveProduct(sugar(name: 'Tea', barcode: upcA));
      final id = await catalog.saveProduct(
        sugar(),
        levelPrices: {2: 900},
        packages: [package(carton, 12000, price: 11000)],
      );

      // The carton is given the barcode Tea carries (in its other spelling).
      await expectLater(
        catalog.saveProduct(
          sugar(id: id, name: 'Sugar 1 kg', price: 1500),
          levelPrices: {2: 1400},
          packages: [
            package(carton, 12000, barcode: ean13, price: 16000),
            package(pack, 6000),
          ],
        ),
        throwsA(isA<PackageBarcodeTakenException>()
            .having((e) => e.ownerName, 'owner', 'Tea')),
      );
      final after = (await products.getById(id))!;
      expect(after.name, 'Sugar');
      expect(after.priceMinor, 1000);
      expect(await pricing.levelPricesOf(id), {2: 900});
      final packages = await pricing.packagesOf(id);
      expect(packages.single.unitId, carton);
      expect(packages.single.priceMinor, 11000);
      expect(packages.single.barcode, isNull);
      expect((await products.getById(tea))!.barcode, ean13);

      // A NEW product that is refused is not left behind without packages.
      await expectLater(
        catalog.saveProduct(
          sugar(name: 'Rice'),
          packages: [package(carton, 12000, barcode: upcA)],
        ),
        throwsA(isA<PackageBarcodeTakenException>()),
      );
      expect(await products.findActiveByName('Rice'), isNull);

      // The other refusals roll back the same way.
      await expectLater(
        catalog.saveProduct(
          sugar(id: id, price: 1500),
          packages: [
            for (final unit in [
              carton,
              pack,
              for (final name in ['a', 'b', 'c'])
                await UnitRepository(db).insertCustom(name),
            ])
              package(unit, 2000),
          ],
        ),
        throwsA(isA<PackageLimitException>()),
      );
      await expectLater(
        catalog.saveProduct(
          sugar(id: id, price: 1500),
          packages: [package(piece, 12000)], // the product's own unit
        ),
        throwsA(isA<PackageUnitTakenException>()),
      );
      expect((await products.getById(id))!.priceMinor, 1000);
      expect((await pricing.packagesOf(id)).single.unitId, carton);
    });

    test('level prices: only the levels the form showed are written',
        () async {
      final id = await catalog.saveProduct(sugar(), levelPrices: {2: 900});
      // Level 3 was switched on, given a price, and switched off again.
      await pricing.setLevelPrice(id, 3, 800);

      // The form shows level 2 only: level 3 keeps its price.
      await catalog.saveProduct(sugar(id: id), levelPrices: {2: 950});
      expect(await pricing.levelPricesOf(id), {2: 950, 3: 800});

      // Emptied: the product falls back at that level.
      await catalog.saveProduct(sugar(id: id), levelPrices: {2: null});
      expect(await pricing.levelPricesOf(id), {3: 800});

      // Price levels off: the form says nothing about them.
      await catalog.saveProduct(sugar(id: id, price: 1200));
      expect(await pricing.levelPricesOf(id), {3: 800});
      expect((await products.getById(id))!.priceMinor, 1200);

      // Retail is the product itself — never a level row.
      await catalog.saveProduct(sugar(id: id), levelPrices: {1: 5, 2: 900});
      expect(await pricing.levelPricesOf(id), {2: 900, 3: 800});
    });

    test('packages: left alone when the form did not show them — but a '
        'service has none, and the base unit is never a package\'s', () async {
      final id = await catalog.saveProduct(
        sugar(),
        packages: [package(carton, 12000, barcode: upcA)],
      );
      final cartonId = (await pricing.packagesOf(id)).single.id;

      // Packages off: an ordinary edit keeps them, id and barcode.
      await catalog.saveProduct(sugar(id: id, price: 1100));
      final kept = (await pricing.packagesOf(id)).single;
      expect(kept.id, cartonId);
      expect(kept.barcode, ean13);

      // …but the product's unit cannot become the carton.
      await expectLater(
        catalog.saveProduct(sugar(id: id, unitId: carton, price: 1300)),
        throwsA(isA<PackageUnitTakenException>()
            .having((e) => e.unitId, 'unit', carton)),
      );
      expect((await products.getById(id))!.unitId, piece);
      expect((await products.getById(id))!.priceMinor, 1100);

      // Saved again with the packages shown: the same unit is the same
      // package (the id stays), a unit that is gone is removed.
      await catalog.saveProduct(
        sugar(id: id),
        packages: [package(pack, 6000), package(carton, 24000)],
      );
      final two = await pricing.packagesOf(id);
      expect(two.map((k) => k.unitId), [pack, carton]);
      expect(two.last.id, cartonId);
      expect(two.last.factorThousandths, 24000);
      expect(two.last.barcode, isNull);

      // Made a service: packages are for goods.
      await catalog.saveProduct(sugar(id: id, kind: ProductKind.service));
      expect(await pricing.packagesOf(id), isEmpty);
      expect(await db.query('package_level_prices'), isEmpty);
    });

    test('the product and its package exchange barcodes in one save',
        () async {
      final id = await catalog.saveProduct(
        sugar(barcode: otherEan),
        packages: [package(carton, 12000, barcode: upcA)],
      );
      await catalog.saveProduct(
        sugar(id: id, barcode: upcA),
        packages: [package(carton, 12000, barcode: otherEan)],
      );
      expect((await products.getById(id))!.barcode, ean13);
      expect((await pricing.packagesOf(id)).single.barcode, otherEan);
      expect((await pricing.packageByBarcode(otherEan))?.product.id, id);
      expect((await products.findByBarcode(upcA))?.id, id);

      // What one of them carries, the other cannot have as well.
      await expectLater(
        catalog.saveProduct(
          sugar(id: id, barcode: upcA),
          packages: [package(carton, 12000, barcode: ean13)],
        ),
        throwsA(isA<PackageBarcodeTakenException>()
            .having((e) => e.ownerName, 'owner', 'Sugar')),
      );
      expect((await pricing.packagesOf(id)).single.barcode, otherEan);
    });

    test('the database itself refuses a barcode on both sides', () async {
      final id = await catalog.saveProduct(
        sugar(),
        packages: [package(carton, 12000, barcode: upcA)],
      );
      final tea = await catalog.saveProduct(
        sugar(name: 'Tea', barcode: otherEan),
        packages: [package(pack, 6000)],
      );
      final teaPack = (await pricing.packagesOf(tea)).single.id;
      // A product may not take a package's barcode…
      await expectLater(
        insertProduct(db, name: 'Rice')
            .then((rice) => db.update('products', {'barcode': ean13},
                where: 'id = ?', whereArgs: [rice])),
        throwsA(isA<DatabaseException>()),
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      await expectLater(
        db.insert('products', {
          'name': 'Oil',
          'name_norm': 'oil',
          'barcode': ean13,
          'kind': 'GOODS',
          'price_minor': 1,
          'currency_code': 'SYP',
          'created_at': now,
          'updated_at': now,
        }),
        throwsA(isA<DatabaseException>()),
      );
      // …nor a package a product's, or another package's.
      await expectLater(
        db.update('product_packages', {'barcode': otherEan},
            where: 'id = ?', whereArgs: [teaPack]),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.update('product_packages', {'barcode': ean13},
            where: 'id = ?', whereArgs: [teaPack]),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.insert('product_packages', {
          'product_id': tea,
          'unit_id': carton,
          'factor_thousandths': 12000,
          'barcode': otherEan,
          'created_at': now,
        }),
        throwsA(isA<DatabaseException>()),
      );
      expect((await pricing.packagesOf(id)).single.barcode, ean13);
    });
  });

  group('savePriceLevel', () {
    test('the level and its audit line land together', () async {
      final at = DateTime.utc(2026, 12, 4, 10);
      final wholesale = (await pricing.levelById(2))!;
      await catalog.savePriceLevel(
        wholesale.copyWith(
          nameAr: ' جملة كبيرة ',
          nameEn: 'Big wholesale',
          ruleBasisPoints: () => -1000,
        ),
        now: at,
      );
      final saved = (await pricing.levelById(2))!;
      expect(saved.nameAr, 'جملة كبيرة');
      expect(saved.nameEn, 'Big wholesale');
      expect(saved.ruleBasisPoints, -1000);
      expect(saved.isActive, isTrue);

      final entry = (await AuditRepository(db).list()).single;
      expect(entry.action, AuditAction.priceLevelChange.db);
      expect(entry.createdAt, at);
      expect(entry.details, {
        'level': 2,
        'level_ar': 'جملة كبيرة',
        'level_en': 'Big wholesale',
        'active': 1,
        'rule_bp': -1000,
        'was_ar': 'جملة',
        'was_en': 'Wholesale',
        'was_rule_bp': 0,
      });

      // Switched off: the line says what it was.
      await catalog.savePriceLevel(saved.copyWith(isActive: false));
      final off = (await AuditRepository(db).list()).first;
      expect(off.details['active'], 0);
      expect(off.details['was_active'], 1);
      expect((await pricing.levelById(2))!.isActive, isFalse);
    });

    test('Retail stays on and without a rule; a level without a name is '
        'not saved — and not logged', () async {
      final retail = (await pricing.levelById(retailLevelId))!;
      await catalog.savePriceLevel(
        retail.copyWith(
          nameEn: 'Shop price',
          isActive: false,
          ruleBasisPoints: () => -500,
        ),
      );
      final saved = (await pricing.levelById(retailLevelId))!;
      expect(saved.nameEn, 'Shop price');
      expect(saved.isActive, isTrue);
      expect(saved.ruleBasisPoints, isNull);
      expect(await AuditRepository(db).list(), hasLength(1));

      await expectLater(
        catalog.savePriceLevel(saved.copyWith(nameAr: '   ')),
        throwsArgumentError,
      );
      expect((await pricing.levelById(retailLevelId))!.nameAr, 'مفرق');
      expect(await AuditRepository(db).list(), hasLength(1));
    });
  });
}
