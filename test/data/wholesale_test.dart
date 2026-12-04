import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/repositories/currency_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/stats_repository.dart';
import 'package:souqi/data/repositories/unit_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';

/// WHOLESALE in the database: the level and package tables, one barcode for
/// one thing to sell, what a sale by the package stores, what "remember the
/// last price" writes at a level, returns and void of packages, and the
/// statistics in base units.
void main() {
  setUpAll(sqfliteFfiInit);

  late TestShop shop;
  late Database db;
  late PricingRepository pricing;
  late ProductRepository products;
  late int piece;
  late int carton;
  late int pack;

  Future<int> unit(String ar, String en) => db.insert('units', {
        'name_ar': ar,
        'name_en': en,
        'is_preset': 0,
        'is_active': 1,
        'sort_order': 50,
      });

  setUp(() async {
    shop = await TestShop.open();
    db = shop.db;
    pricing = PricingRepository(db);
    products = ProductRepository(db);
    piece = await unit('قطعة', 'piece-x');
    carton = await unit('كرتونة', 'carton');
    pack = await unit('شدّة', 'pack');
    // Sugar: sold by the piece at 1,000.
    await db.update('products', {'unit_id': piece, 'price_minor': 1000},
        where: 'id = ?', whereArgs: [shop.sugarId]);
  });

  tearDown(() => shop.close());

  ProductPackage package(
    int unitId,
    int factor, {
    String? barcode,
    int? price,
    bool round = false,
    Map<int, int> levelPrices = const {},
  }) =>
      ProductPackage(
        productId: shop.sugarId,
        unitId: unitId,
        factorThousandths: factor,
        barcode: barcode,
        priceMinor: price,
        roundPrice: round,
        levelPrices: levelPrices,
      );

  /// A cart line of the sugar priced by the catalog, the way the sale screen
  /// builds it.
  Future<CartLine> sugarLine({
    int? packageId,
    int? levelId,
    int? customerId,
    int qty = 1000,
    int? typedPrice,
  }) async {
    final p = (await pricing.pricingFor(shop.sugarId, customerId: customerId))!;
    final levels = await pricing.levelMap();
    final pkg = p.packageById(packageId);
    final list = resolvePrice(
      pricing: p,
      levels: levels,
      levelId: levelId,
      packageId: packageId,
    );
    final line = CartLine(
      productId: shop.sugarId,
      name: 'Sugar',
      unitId: pkg?.unitId ?? piece,
      unitName: pkg == null ? 'قطعة' : 'كرتونة',
      unitPriceMinor: typedPrice ?? list.priceMinor,
      priceCurrencyCode: 'SYP',
      qtyThousandths: qty,
      packageId: pkg?.id,
      packageFactorThousandths: pkg?.factorThousandths,
      baseUnitName: pkg == null ? null : 'قطعة',
    );
    return line.withListPrice(
      list,
      currencyCode: 'SYP',
      unitId: pkg?.unitId ?? piece,
      keepPrice: typedPrice != null,
    );
  }

  Future<Invoice> sell(
    List<CartLine> lines, {
    int? levelId,
    bool updatePrices = true,
    bool customer = false,
    DateTime? at,
  }) async {
    var cart = const Cart();
    for (final line in lines) {
      cart = cart.add(line);
    }
    final levels = await pricing.levelMap();
    return shop.invoices.save(Invoice.fromCart(
      cart: cart,
      ctx: shop.ctx,
      createdAt: (at ?? TestShop.saleTime).toUtc(),
      updateProductPrices: updatePrices,
      customerId: customer ? shop.ahmad : null,
      customerName: customer ? 'Ahmad' : null,
      priceLevel: levels[effectiveLevelId(levels, levelId)],
      priceLevelName: levels[effectiveLevelId(levels, levelId)]!.nameAr,
      customerAddress: customer ? 'Damascus, Mazzeh' : null,
    ));
  }

  group('price levels', () {
    test('five slots: Retail and Wholesale in use, the rest to switch on',
        () async {
      final all = await pricing.levels();
      expect(all.map((l) => l.id), [1, 2, 3, 4, 5]);
      expect(all.map((l) => l.nameAr).take(4),
          ['مفرق', 'جملة', 'نص جملة', 'موزع']);
      expect(all.map((l) => l.nameEn).take(2), ['Retail', 'Wholesale']);
      expect(
        (await pricing.levels(activeOnly: true)).map((l) => l.id),
        [1, 2],
      );
      expect(all.every((l) => l.ruleBasisPoints == null), isTrue);
    });

    test('a level is renamed, switched on and given a rule; Retail never '
        'goes off and never has one', () async {
      await pricing.saveLevel(
        (await pricing.levelById(3))!.copyWith(
          nameAr: 'نصف جملة',
          isActive: true,
          ruleBasisPoints: () => -1000,
        ),
      );
      final half = (await pricing.levelById(3))!;
      expect(half.nameAr, 'نصف جملة');
      expect(half.isActive, isTrue);
      expect(half.ruleBasisPoints, -1000);

      await pricing.saveLevel(
        (await pricing.levelById(1))!.copyWith(
          nameAr: 'قطاعي',
          isActive: false,
          ruleBasisPoints: () => -500,
        ),
      );
      final retail = (await pricing.levelById(1))!;
      expect(retail.nameAr, 'قطاعي');
      expect(retail.isActive, isTrue);
      expect(retail.ruleBasisPoints, isNull);
      // The table itself refuses it too.
      await expectLater(
        db.update('price_levels', {'is_active': 0}, where: 'id = 1'),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        pricing.saveLevel(retail.copyWith(nameEn: '  ')),
        throwsArgumentError,
      );
    });

    test('a product\'s price per level; Retail is the product itself',
        () async {
      await pricing.setLevelPrice(shop.sugarId, 2, 850);
      await pricing.setLevelPrice(shop.sugarId, 2, 860);
      await pricing.setLevelPrice(shop.sugarId, 3, 900);
      expect(await pricing.levelPricesOf(shop.sugarId), {2: 860, 3: 900});
      await pricing.setLevelPrice(shop.sugarId, 3, null);
      expect(await pricing.levelPricesOf(shop.sugarId), {2: 860});
      await expectLater(
        pricing.setLevelPrice(shop.sugarId, 1, 5),
        throwsArgumentError,
      );
      await pricing.setLevelPrices(shop.sugarId, {2: null, 4: 700, 1: 3});
      expect(await pricing.levelPricesOf(shop.sugarId), {4: 700});
      // A deleted product takes its level prices along.
      await db.delete('products', where: 'id = ?', whereArgs: [shop.teaId]);
      await pricing.setLevelPrices(shop.sugarId, {});
      expect(await shop.count('product_level_prices'), 0);
    });

    test('what the resolver is given: the price, the currency\'s rounding '
        'step, the levels, the packages, the customer\'s special prices',
        () async {
      await CurrencyRepository(db, SettingsRepository(db))
          .setPriceRounding('SYP', 50);
      await pricing.setLevelPrice(shop.sugarId, 2, 850);
      final saved = await pricing.savePackages(shop.sugarId, [
        package(carton, 12000, levelPrices: {2: 9900}),
      ]);
      await pricing.setCustomerPrice(
        customerId: shop.ahmad,
        productId: shop.sugarId,
        priceMinor: 790,
      );
      await pricing.setCustomerPrice(
        customerId: shop.ahmad,
        productId: shop.sugarId,
        packageId: saved.single.id!,
        priceMinor: 9000,
      );

      final plain = (await pricing.pricingFor(shop.sugarId))!;
      expect(plain.retailMinor, 1000);
      expect(plain.currencyCode, 'SYP');
      expect(plain.baseUnitId, piece);
      expect(plain.roundStepMinor, 50);
      expect(plain.levelPrices, {2: 850});
      expect(plain.packages.single.levelPrices, {2: 9900});
      expect(plain.specialPrices, isEmpty);

      final ahmads =
          (await pricing.pricingFor(shop.sugarId, customerId: shop.ahmad))!;
      expect(ahmads.specialPrices, {0: 790, saved.single.id!: 9000});
      expect(await pricing.customerPriceCount(shop.ahmad), 2);
      final listed = await pricing.customerPrices(shop.ahmad);
      expect(listed.map((p) => p.priceMinor), [790, 9000]);
      expect(listed.map((p) => p.unitId), [piece, carton]);

      // Removing the package removes the special price set for it.
      await pricing.savePackages(shop.sugarId, const []);
      expect(await pricing.customerPriceCount(shop.ahmad), 1);
      await pricing.setCustomerPrice(
        customerId: shop.ahmad,
        productId: shop.sugarId,
        priceMinor: null,
      );
      expect(await pricing.customerPriceCount(shop.ahmad), 0);
      expect(await pricing.pricingFor(987654), isNull);
    });
  });

  group('packages', () {
    test('saved in their order, with a decimal factor, and saved again '
        'under the same ids', () async {
      final first = await pricing.savePackages(shop.sugarId, [
        package(carton, 12000, barcode: '6221234567895', price: 11500),
        package(pack, 2500, round: true),
      ]);
      expect(first.map((p) => p.unitId), [carton, pack]);
      expect(first.map((p) => p.sortOrder), [0, 1]);
      expect(first[1].factorThousandths, 2500);

      // Reordered, the carton re-priced, a level price added: the same
      // rows (an invoice or a special price points at their ids).
      final second = await pricing.savePackages(shop.sugarId, [
        package(pack, 2500),
        package(carton, 12000,
            barcode: '6221234567895', levelPrices: {2: 10000}),
      ]);
      expect(second.map((p) => p.id), [first[1].id, first[0].id]);
      final read = await pricing.packagesOf(shop.sugarId);
      expect(read.map((p) => p.unitId), [pack, carton]);
      expect(read[1].priceMinor, isNull);
      expect(read[1].levelPrices, {2: 10000});
      expect(read[1].barcode, '6221234567895');
      // "Round" only means something for a computed price.
      expect(first[1].roundPrice, isTrue);
      final priced = await pricing.savePackages(shop.sugarId, [
        package(pack, 2500, price: 2400, round: true),
      ]);
      expect((await pricing.packagesOf(shop.sugarId)).single.roundPrice,
          isFalse);
      expect(priced.single.id, first[1].id);
      expect(await shop.count('package_level_prices'), 0);
    });

    test('what is refused: a fifth package, the base unit, the same unit '
        'twice, a factor of nothing, a service', () async {
      final units = [
        carton,
        pack,
        await unit('علبة', 'box'),
        await unit('كيس', 'bag'),
        await unit('طبلية', 'pallet'),
      ];
      await expectLater(
        pricing.savePackages(
            shop.sugarId, [for (final u in units) package(u, 2000)]),
        throwsA(isA<PackageLimitException>()),
      );
      await expectLater(
        pricing.savePackages(shop.sugarId, [package(piece, 12000)]),
        throwsA(isA<PackageUnitTakenException>()),
      );
      await expectLater(
        pricing.savePackages(
            shop.sugarId, [package(carton, 12000), package(carton, 24000)]),
        throwsA(isA<PackageUnitTakenException>()),
      );
      await expectLater(
        pricing.savePackages(shop.sugarId, [package(carton, 0)]),
        throwsArgumentError,
      );
      await expectLater(
        pricing.savePackages(shop.cardId, [
          ProductPackage(
              productId: shop.cardId, unitId: carton, factorThousandths: 10000),
        ]),
        throwsA(isA<PackageKindException>()),
      );
      // Nothing of any of it was written.
      expect(await shop.count('product_packages'), 0);
      // Four is fine.
      await pricing.savePackages(
          shop.sugarId, [for (final u in units.take(4)) package(u, 2000)]);
      expect(await shop.count('product_packages'), 4);
      // A unit that names a package cannot be deleted from under it.
      expect(await UnitRepository(db).countProductsUsing(carton), 1);
    });

    test('ONE BARCODE, ONE THING TO SELL: the normalizer, the lookup, and '
        'neither a product nor another package may take it', () async {
      // Typed with spaces as a UPC-A: stored in the one canonical form.
      final saved = await pricing.savePackages(shop.sugarId, [
        package(carton, 12000, barcode: ' 0360-0029 1452 '),
      ]);
      expect(saved.single.barcode, '0036000291452');
      // Found however the scanner spells it.
      for (final scan in ['036000291452', '0036000291452', '00036000291452']) {
        final hit = await pricing.packageByBarcode(scan);
        expect(hit?.package.id, saved.single.id, reason: scan);
        expect(hit?.product.id, shop.sugarId);
      }
      expect(await pricing.packageByBarcode('6221234567895'), isNull);
      expect(await pricing.packageByBarcode('   '), isNull);
      // It is not a PRODUCT's barcode: the product lookups do not see it…
      expect(await products.getByExactCode('036000291452'), isNull);
      expect(await products.findByBarcode('036000291452'), isNull);
      // …but it is taken, for a product…
      expect(await products.isBarcodeTaken('036000291452'), isTrue);
      expect((await products.barcodeOwner('0036000291452'))?.id, shop.sugarId);
      expect(
        await products.assignBarcode(shop.teaId, '036000291452'),
        BarcodeAssignResult.takenByOther,
      );
      // …for another product's package…
      await db.update('products', {'unit_id': piece},
          where: 'id = ?', whereArgs: [shop.teaId]);
      await expectLater(
        pricing.savePackages(shop.teaId, [
          ProductPackage(
            productId: shop.teaId,
            unitId: carton,
            factorThousandths: 6000,
            barcode: '036000291452',
          ),
        ]),
        throwsA(isA<PackageBarcodeTakenException>()
            .having((e) => e.ownerName, 'owner', 'Sugar')),
      );
      // …and twice in one product.
      await expectLater(
        pricing.savePackages(shop.sugarId, [
          package(carton, 12000, barcode: '036000291452'),
          package(pack, 6000, barcode: '0036000291452'),
        ]),
        throwsA(isA<PackageBarcodeTakenException>()),
      );
      // A product's own barcode cannot become a package's.
      await products.assignBarcode(shop.teaId, '6221234567895');
      await expectLater(
        pricing.savePackages(shop.sugarId, [
          package(carton, 12000, barcode: '6221234567895'),
        ]),
        throwsA(isA<PackageBarcodeTakenException>()
            .having((e) => e.ownerName, 'owner', 'Tea')),
      );
      // The refused saves left the carton as it was.
      expect((await pricing.packagesOf(shop.sugarId)).single.barcode,
          '0036000291452');
      // And the database refuses what gets past the repositories.
      await expectLater(
        db.update('products', {'barcode': '0036000291452'},
            where: 'id = ?', whereArgs: [shop.teaId]),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.update('product_packages', {'barcode': '6221234567895'},
            where: 'id = ?', whereArgs: [saved.single.id]),
        throwsA(isA<DatabaseException>()),
      );
      // Two packages exchange their barcodes in one save.
      final two = await pricing.savePackages(shop.sugarId, [
        package(carton, 12000, barcode: '0036000291452'),
        package(pack, 6000, barcode: '4006381333931'),
      ]);
      final swapped = await pricing.savePackages(shop.sugarId, [
        package(carton, 12000, barcode: '4006381333931'),
        package(pack, 6000, barcode: '0036000291452'),
      ]);
      expect(swapped.map((p) => p.id), two.map((p) => p.id));
      expect((await pricing.packageByBarcode('036000291452'))?.package.unitId,
          pack);
    });
  });

  group('a sale by the package', () {
    late int cartonId;

    setUp(() async {
      await pricing.setLevelPrice(shop.sugarId, 2, 850);
      cartonId = (await pricing.savePackages(shop.sugarId, [
        package(carton, 12000, barcode: '6221234567895'),
      ]))
          .single
          .id!;
    });

    test('the invoice keeps the level, the address, each line\'s source '
        'and what a package line is in base units', () async {
      final sale = await sell(
        [
          await sugarLine(levelId: 2, qty: 3000),
          await sugarLine(levelId: 2, packageId: cartonId, qty: 2500),
          await sugarLine(levelId: 2, typedPrice: 825, qty: 1000),
        ],
        levelId: 2,
        customer: true,
        updatePrices: false,
      );
      final read = (await shop.invoices.getById(sale.id!))!;
      expect(read.priceLevelId, 2);
      expect(read.priceLevelName, 'جملة');
      expect(read.customerAddress, 'Damascus, Mazzeh');
      expect(read.items.map((i) => i.priceSource),
          [PriceSource.level, PriceSource.level, PriceSource.manual]);

      final piecesLine = read.items[0];
      expect(piecesLine.isPackage, isFalse);
      expect(piecesLine.unitPriceMinor, 850);
      expect(piecesLine.baseQtyThousandths, isNull);
      expect(piecesLine.countedQtyThousandths, 3000);

      // 2.5 cartons of 12 at 850 a piece: 10,200 a carton, 30 pieces.
      final cartons = read.items[1];
      expect(cartons.isPackage, isTrue);
      expect(cartons.packageId, cartonId);
      expect(cartons.unitName, 'كرتونة');
      expect(cartons.qtyThousandths, 2500);
      expect(cartons.unitPriceMinor, 10200);
      expect(cartons.lineTotalMinor, 25500);
      expect(cartons.packageFactorThousandths, 12000);
      expect(cartons.baseQtyThousandths, 30000);
      expect(cartons.baseUnitName, 'قطعة');
      expect(cartons.countedQtyThousandths, 30000);
      expect(read.totalMinor, 3 * 850 + 25500 + 825);
    });

    test('a special price is on the invoice as SPECIAL', () async {
      await pricing.setCustomerPrice(
        customerId: shop.ahmad,
        productId: shop.sugarId,
        priceMinor: 790,
      );
      final sale = await sell(
        [
          await sugarLine(levelId: 2, customerId: shop.ahmad),
          await sugarLine(
              levelId: 2, customerId: shop.ahmad, packageId: cartonId),
        ],
        levelId: 2,
        customer: true,
      );
      expect(sale.items.map((i) => i.priceSource),
          everyElement(PriceSource.special));
      expect(sale.items.map((i) => i.unitPriceMinor), [790, 9480]);
      // Nothing was written back to the catalog.
      expect((await products.getById(shop.sugarId))!.priceMinor, 1000);
      expect(await pricing.levelPricesOf(shop.sugarId), {2: 850});
    });

    test('"remember the last price" writes the price of what was sold: '
        'the level, the package — never Retail by mistake', () async {
      // A wholesale piece at a typed price: the WHOLESALE price changes.
      await sell([await sugarLine(levelId: 2, typedPrice: 820)], levelId: 2);
      expect(await pricing.levelPricesOf(shop.sugarId), {2: 820});
      expect((await products.getById(shop.sugarId))!.priceMinor, 1000);

      // A wholesale carton: the carton's own wholesale price.
      await sell(
        [await sugarLine(levelId: 2, packageId: cartonId, typedPrice: 9500)],
        levelId: 2,
      );
      var read = (await pricing.packagesOf(shop.sugarId)).single;
      expect(read.levelPrices, {2: 9500});
      expect(read.priceMinor, isNull);

      // A Retail carton: the carton's Retail price.
      await sell([await sugarLine(packageId: cartonId, typedPrice: 11500)]);
      read = (await pricing.packagesOf(shop.sugarId)).single;
      expect(read.priceMinor, 11500);
      expect(read.levelPrices, {2: 9500});
      expect((await products.getById(shop.sugarId))!.priceMinor, 1000);

      // A Retail piece: the product's price, as it always was.
      await sell([await sugarLine(typedPrice: 1100)]);
      expect((await products.getById(shop.sugarId))!.priceMinor, 1100);
      expect(await pricing.levelPricesOf(shop.sugarId), {2: 820});

      // Over a customer's special price: this sale's, and nobody's price.
      await pricing.setCustomerPrice(
        customerId: shop.ahmad,
        productId: shop.sugarId,
        priceMinor: 790,
      );
      await sell(
        [await sugarLine(levelId: 2, customerId: shop.ahmad, typedPrice: 700)],
        levelId: 2,
        customer: true,
      );
      expect(await pricing.levelPricesOf(shop.sugarId), {2: 820});
      expect((await products.getById(shop.sugarId))!.priceMinor, 1100);
      expect(
        (await pricing.pricingFor(shop.sugarId, customerId: shop.ahmad))!
            .specialPrices,
        {0: 790},
      );
      // With the setting off nothing is written at all.
      await sell(
        [await sugarLine(levelId: 2, typedPrice: 555)],
        levelId: 2,
        updatePrices: false,
      );
      expect(await pricing.levelPricesOf(shop.sugarId), {2: 820});
    });

    test('a new item typed at a level: its price is that level\'s — and '
        'Retail too only when asked', () async {
      CartLine typed(String name, {bool alsoRetail = false}) => CartLine(
            name: name,
            unitId: piece,
            unitName: 'قطعة',
            unitPriceMinor: 4500,
            priceCurrencyCode: 'SYP',
            qtyThousandths: 1000,
            saveAsProduct: true,
            alsoSetRetail: alsoRetail,
          );
      final sale = await sell(
        [typed('Olive oil'), typed('Ghee', alsoRetail: true)],
        levelId: 2,
      );
      expect(sale.items.map((i) => i.priceSource),
          everyElement(PriceSource.level));
      final oil = (await products.findByName('Olive oil'))!;
      expect(oil.priceMinor, 0);
      expect(await pricing.levelPricesOf(oil.id!), {2: 4500});
      final ghee = (await products.findByName('Ghee'))!;
      expect(ghee.priceMinor, 4500);
      expect(await pricing.levelPricesOf(ghee.id!), {2: 4500});

      // At Retail it is simply the product's price, as always.
      await sell([typed('Rice')]);
      final rice = (await products.findByName('Rice'))!;
      expect(rice.priceMinor, 4500);
      expect(await pricing.levelPricesOf(rice.id!), isEmpty);
    });

    test('returns work per package, and add up in base units', () async {
      final sale = await sell(
        [await sugarLine(packageId: cartonId, qty: 5000)],
        customer: true,
      );
      // 5 cartons at 12,000. One and a half come back, then two.
      Future<InvoiceReturn> giveBack(int qty) => shop.corrections.saveReturn(
            ReturnDraft(
              invoiceId: sale.id!,
              lines: [
                ReturnLineRequest(
                  invoiceItemId: sale.items.single.id!,
                  qtyThousandths: qty,
                ),
              ],
            ),
            now: TestShop.saleTime.add(const Duration(hours: 1)),
          );
      final first = await giveBack(1500);
      expect(first.refundMinor, 18000);
      final line = first.items.single;
      expect(line.unitName, 'كرتونة');
      expect(line.qtyThousandths, 1500);
      expect(line.packageFactorThousandths, 12000);
      expect(line.baseQtyThousandths, 18000);
      expect(line.baseUnitName, 'قطعة');
      expect(line.countedQtyThousandths, 18000);

      final second = await giveBack(2000);
      expect(second.refundMinor, 24000);
      expect(second.items.single.baseQtyThousandths, 24000);
      // What is left to return is counted in cartons.
      final left = await shop.corrections.returnableLines(sale.id!);
      expect(left.single.remainingThousandths, 1500);

      // A line sold by the piece stores nothing about packages.
      final pieces = await sell([await sugarLine(qty: 4000)]);
      final back = await shop.corrections.saveReturn(
        ReturnDraft(invoiceId: pieces.id!, lines: [
          ReturnLineRequest(
            invoiceItemId: pieces.items.single.id!,
            qtyThousandths: 1000,
          ),
        ]),
        now: TestShop.saleTime.add(const Duration(hours: 2)),
      );
      expect(back.items.single.packageFactorThousandths, isNull);
      expect(back.items.single.baseQtyThousandths, isNull);
      expect(back.items.single.countedQtyThousandths, 1000);
    });

    test('a decimal package returned in parts never gives back more base '
        'units than were sold', () async {
      // A bag of a third of a kilo (0.333): 3 bags = 0.999.
      final bag = (await pricing.savePackages(shop.sugarId, [
        package(carton, 12000, barcode: '6221234567895'),
        package(pack, 333),
      ]))
          .last;
      final sale = await sell([
        await sugarLine(packageId: bag.id, qty: 3000),
      ]);
      expect(sale.items.single.baseQtyThousandths, 999);
      var total = 0;
      for (final part in [500, 1500, 1000]) {
        final doc = await shop.corrections.saveReturn(
          ReturnDraft(invoiceId: sale.id!, lines: [
            ReturnLineRequest(
              invoiceItemId: sale.items.single.id!,
              qtyThousandths: part,
            ),
          ]),
          now: TestShop.saleTime.add(Duration(minutes: total + 1)),
        );
        total += doc.items.single.baseQtyThousandths!;
      }
      expect(total, 999);
    });

    test('a void takes the whole invoice back, packages and all', () async {
      final from = TestShop.saleTime.subtract(const Duration(days: 1));
      final to = TestShop.saleTime.add(const Duration(days: 1));
      final sale = await sell([
        await sugarLine(packageId: cartonId, qty: 2000),
        await sugarLine(qty: 3000),
      ]);
      final stats = StatsRepository(db);
      Future<List<ProductStat>> top() => stats.topProducts(
            from: from,
            to: to,
            baseDecimals: 0,
            withPackaging: true,
          );
      expect((await top()).single.qtyThousandths, 27000);
      final voided = await shop.corrections.voidInvoice(
        sale.id!,
        reason: 'wrong customer',
        now: TestShop.saleTime.add(const Duration(minutes: 5)),
      );
      expect(voided.items.map((i) => i.packageId), [cartonId, null]);
      expect(await top(), isEmpty);
    });

    test('the statistics count BASE units — "240 قطعة = 20 كرتونة" — and '
        'amounts, net of returns', () async {
      final from = TestShop.saleTime.subtract(const Duration(days: 1));
      final to = TestShop.saleTime.add(const Duration(days: 1));
      // 19 cartons and 12 loose pieces of sugar, 3 teas.
      final sale = await sell([
        await sugarLine(packageId: cartonId, qty: 19000),
        await sugarLine(qty: 24000),
        shop.tea(qty: 3000),
      ]);
      // One carton and 12 pieces come back.
      await shop.corrections.saveReturn(
        ReturnDraft(invoiceId: sale.id!, lines: [
          ReturnLineRequest(
              invoiceItemId: sale.items[0].id!, qtyThousandths: 1000),
          ReturnLineRequest(
              invoiceItemId: sale.items[1].id!, qtyThousandths: 12000),
        ]),
        now: TestShop.saleTime.add(const Duration(hours: 1)),
      );
      final stats = StatsRepository(db);
      final top = await stats.topProducts(
        from: from,
        to: to,
        baseDecimals: 0,
        withPackaging: true,
      );
      final sugar = top.firstWhere((s) => s.productId == shop.sugarId);
      // 19 × 12 + 24 − 12 − 12 = 228 pieces.
      expect(sugar.qtyThousandths, 228000);
      expect(sugar.amountBaseMinor, 18 * 12000 + 12 * 1000);
      expect(sugar.packaging?.baseUnitAr, 'قطعة');
      expect(sugar.packaging?.packageAr, 'كرتونة');
      expect(sugar.packaging?.packageFactorThousandths, 12000);
      expect(
        packagesOfBaseQuantity(sugar.qtyThousandths, 12000),
        19000,
      );
      // A product with no package: its unit (none here) and nothing more.
      final tea = top.firstWhere((s) => s.productId == shop.teaId);
      expect(tea.qtyThousandths, 3000);
      expect(tea.packaging?.packageAr, isNull);
      expect(tea.packaging?.packageFactorThousandths, isNull);

      // Without the packages feature the rows carry no packaging at all —
      // and the same numbers.
      final plain =
          await stats.topProducts(from: from, to: to, baseDecimals: 0);
      expect(plain.every((s) => s.packaging == null), isTrue);
      expect(
        plain.firstWhere((s) => s.productId == shop.sugarId).qtyThousandths,
        228000,
      );
    });
  });
}
