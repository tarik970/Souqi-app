import 'package:sqflite/sqflite.dart';

import '../../core/utils/barcode.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/pricing.dart';
import '../../domain/models/product.dart';
import '../../domain/models/voucher.dart' show AuditAction;
import 'activity_log.dart';

/// A product may have at most [maxPackagesPerProduct] packages.
class PackageLimitException implements Exception {
  const PackageLimitException();

  @override
  String toString() =>
      'PackageLimitException: at most $maxPackagesPerProduct packages';
}

/// Two packages of one product named after the same unit, or a package
/// named after the product's own base unit.
class PackageUnitTakenException implements Exception {
  const PackageUnitTakenException(this.unitId);

  final int unitId;

  @override
  String toString() => 'PackageUnitTakenException: unit $unitId';
}

/// The barcode belongs to another product or package (one barcode, one
/// thing to sell).
class PackageBarcodeTakenException implements Exception {
  const PackageBarcodeTakenException(this.barcode, this.ownerName);

  final String barcode;

  /// The product that carries it (itself, or one of its packages).
  final String ownerName;

  @override
  String toString() =>
      'PackageBarcodeTakenException: $barcode belongs to "$ownerName"';
}

/// Packages are for GOODS: a service or a card has none.
class PackageKindException implements Exception {
  const PackageKindException();

  @override
  String toString() => 'PackageKindException: only GOODS have packages';
}

/// A package found by its barcode, with the product it belongs to.
class PackageHit {
  const PackageHit({required this.product, required this.package});

  final Product product;
  final ProductPackage package;
}

/// One special price of a customer, as the "Special prices" page lists it.
class CustomerPrice {
  const CustomerPrice({
    required this.customerId,
    required this.productId,
    required this.packageId,
    required this.priceMinor,
    required this.productName,
    required this.currencyCode,
    required this.productActive,
    this.unitId,
  });

  final int customerId;
  final int productId;

  /// 0 = the product's base unit.
  final int packageId;
  final int priceMinor;
  final String productName;
  final String currencyCode;
  final bool productActive;

  /// The unit the price is for: the package's unit, or the product's own.
  final int? unitId;
}

/// Price levels, packages and special prices: reading what [resolvePrice]
/// needs, and every write to those tables.
///
/// Takes a [DatabaseExecutor] so the invoice's own transaction can use it;
/// the multi-step writes open a transaction themselves when given the
/// database.
class PricingRepository {
  PricingRepository(this._db);

  final DatabaseExecutor _db;

  static int _now() => ShopClock.now().toUtc().millisecondsSinceEpoch;

  Future<T> _atomic<T>(Future<T> Function(DatabaseExecutor db) body) {
    final db = _db;
    if (db is Database) return db.transaction((txn) => body(txn));
    return body(db); // already inside someone else's transaction
  }

  // ---- Levels ------------------------------------------------------------

  /// The level slots in their order; [activeOnly] leaves out the ones the
  /// shop has not switched on (Retail is always active).
  Future<List<PriceLevel>> levels({bool activeOnly = false}) async {
    final rows = await _db.query(
      'price_levels',
      where: activeOnly ? 'is_active = 1' : null,
      orderBy: 'sort_order ASC, id ASC',
    );
    return rows.map(PriceLevel.fromMap).toList();
  }

  Future<Map<int, PriceLevel>> levelMap() async => {
    for (final level in await levels()) level.id: level,
  };

  Future<PriceLevel?> levelById(int id) async {
    final rows = await _db.query(
      'price_levels',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : PriceLevel.fromMap(rows.first);
  }

  /// Saves a level's names, whether it is on, and its rule. Retail stays
  /// active and never has a rule, whatever is passed.
  Future<void> saveLevel(PriceLevel level) async {
    final nameAr = level.nameAr.trim();
    final nameEn = level.nameEn.trim();
    if (nameAr.isEmpty || nameEn.isEmpty) {
      throw ArgumentError.value(level, 'level', 'a level needs both names');
    }
    await _db.update(
      'price_levels',
      {
        'name_ar': nameAr,
        'name_en': nameEn,
        'is_active': level.isRetail || level.isActive ? 1 : 0,
        'rule_bp': level.isRetail ? null : level.ruleBasisPoints,
      },
      where: 'id = ?',
      whereArgs: [level.id],
    );
  }

  // ---- A product's prices at the levels above Retail ----------------------

  Future<Map<int, int>> levelPricesOf(int productId) async {
    final rows = await _db.query(
      'product_level_prices',
      where: 'product_id = ?',
      whereArgs: [productId],
    );
    return {
      for (final row in rows) row['level_id'] as int: row['price_minor'] as int,
    };
  }

  /// Sets ([priceMinor]) or removes (null) a product's own price at a level
  /// above Retail. Retail itself is `products.price_minor`.
  Future<void> setLevelPrice(
    int productId,
    int levelId,
    int? priceMinor, {
    int? invoiceNo,
  }) async {
    if (levelId <= retailLevelId) {
      throw ArgumentError.value(levelId, 'levelId', 'Retail is the product');
    }
    await _atomic((db) async {
      final before = await PricingRepository(db).levelPricesOf(productId);
      await PricingRepository(db)._setLevelPrice(productId, levelId, priceMinor);
      await PricingRepository(db)
          ._saidLevels(productId, before, invoiceNo: invoiceNo);
    });
  }

  /// Says in the activity log (app 2.0.4) which prices above Retail differ
  /// from [before].
  Future<void> _saidLevels(
    int productId,
    Map<int, int> before, {
    int? invoiceNo,
  }) async {
    final after = await levelPricesOf(productId);
    final levels = {...before.keys, ...after.keys};
    if (levels.every((level) => before[level] == after[level])) return;
    final product = await ActivityLog.row(_db, 'products', productId);
    for (final level in levels) {
      if (before[level] == after[level]) continue;
      await ActivityLog.price(
        _db,
        productId: productId,
        productName: product?['name'] as String?,
        from: before[level],
        to: after[level],
        currency: product?['currency_code'] as String?,
        levelId: level,
        invoiceNo: invoiceNo,
      );
    }
  }

  Future<void> _setLevelPrice(
    int productId,
    int levelId,
    int? priceMinor,
  ) async {
    if (priceMinor == null) {
      await _db.delete(
        'product_level_prices',
        where: 'product_id = ? AND level_id = ?',
        whereArgs: [productId, levelId],
      );
      return;
    }
    // Update, else insert — not an UPSERT (sqlite 3.9), and never INSERT OR
    // REPLACE: that would make a new row (a new uuid) of a changed price.
    final updated = await _db.update(
      'product_level_prices',
      {'price_minor': priceMinor},
      where: 'product_id = ? AND level_id = ?',
      whereArgs: [productId, levelId],
    );
    if (updated == 0) {
      await _db.insert('product_level_prices', {
        'product_id': productId,
        'level_id': levelId,
        'price_minor': priceMinor,
      });
    }
  }

  /// Replaces every level price of a product (the product form's Save):
  /// levels missing from [prices], or mapped to null, have none afterwards.
  Future<void> setLevelPrices(int productId, Map<int, int?> prices) =>
      _atomic((db) async {
        final repository = PricingRepository(db);
        final before = await repository.levelPricesOf(productId);
        await db.delete(
          'product_level_prices',
          where: 'product_id = ?',
          whereArgs: [productId],
        );
        for (final MapEntry(key: levelId, value: price) in prices.entries) {
          if (price == null || levelId <= retailLevelId) continue;
          await repository._setLevelPrice(productId, levelId, price);
        }
        await repository._saidLevels(productId, before);
      });

  // ---- Packages ------------------------------------------------------------

  Future<Map<int, Map<int, int>>> _packageLevelPrices(
    DatabaseExecutor db,
    String where,
    List<Object?> args,
  ) async {
    final rows = await db.rawQuery(
      'SELECT lp.package_id, lp.level_id, lp.price_minor '
      'FROM package_level_prices lp '
      'JOIN product_packages k ON k.id = lp.package_id WHERE $where',
      args,
    );
    final byPackage = <int, Map<int, int>>{};
    for (final row in rows) {
      (byPackage[row['package_id'] as int] ??= {})[row['level_id'] as int] =
          row['price_minor'] as int;
    }
    return byPackage;
  }

  /// A product's packages in their order, each with its level prices.
  Future<List<ProductPackage>> packagesOf(int productId) async {
    final rows = await _db.query(
      'product_packages',
      where: 'product_id = ?',
      whereArgs: [productId],
      orderBy: 'sort_order ASC, id ASC',
    );
    if (rows.isEmpty) return const [];
    final prices = await _packageLevelPrices(_db, 'k.product_id = ?', [
      productId,
    ]);
    return [
      for (final row in rows)
        ProductPackage.fromMap(
          row,
          levelPrices: prices[row['id'] as int] ?? const {},
        ),
    ];
  }

  /// The package carrying [raw] as its barcode (any of its stored forms),
  /// with its product — active or not, an active product first.
  Future<PackageHit?> packageByBarcode(String raw) async {
    final keys = barcodeLookupKeys(raw);
    if (keys.isEmpty) return null;
    final marks = List.filled(keys.length, '?').join(', ');
    final rows = await _db.rawQuery(
      'SELECT k.* FROM product_packages k '
      'JOIN products p ON p.id = k.product_id '
      'WHERE k.barcode IN ($marks) '
      'ORDER BY k.barcode = ? DESC, p.is_active DESC, k.id ASC LIMIT 1',
      [...keys, keys.first],
    );
    if (rows.isEmpty) return null;
    final packageId = rows.first['id'] as int;
    final productRows = await _db.query(
      'products',
      where: 'id = ?',
      whereArgs: [rows.first['product_id']],
      limit: 1,
    );
    if (productRows.isEmpty) return null;
    final prices = await _packageLevelPrices(_db, 'k.id = ?', [packageId]);
    return PackageHit(
      product: Product.fromMap(productRows.first),
      package: ProductPackage.fromMap(
        rows.first,
        levelPrices: prices[packageId] ?? const {},
      ),
    );
  }

  /// The name of the product that carries [barcode] — on itself or on one
  /// of its packages — leaving out the package [exceptPackageId]. Null when
  /// the barcode is free.
  Future<String?> barcodeOwnerName(
    String barcode, {
    int? exceptPackageId,
  }) async {
    final keys = barcodeLookupKeys(barcode);
    if (keys.isEmpty) return null;
    final marks = List.filled(keys.length, '?').join(', ');
    final products = await _db.rawQuery(
      'SELECT name FROM products WHERE barcode IN ($marks) '
      'ORDER BY is_active DESC, id ASC LIMIT 1',
      keys,
    );
    if (products.isNotEmpty) return products.first['name'] as String;
    final packages = await _db.rawQuery(
      'SELECT p.name FROM product_packages k '
      'JOIN products p ON p.id = k.product_id '
      'WHERE k.barcode IN ($marks)'
      '${exceptPackageId == null ? '' : ' AND k.id != ?'} '
      'ORDER BY p.is_active DESC, k.id ASC LIMIT 1',
      [...keys, ?exceptPackageId],
    );
    return packages.isEmpty ? null : packages.first['name'] as String;
  }

  /// Makes [packages] the packages of product [productId], in that order —
  /// the product form's Save, all or nothing. A package is identified by
  /// its UNIT: the one already named after that unit is updated (ids given
  /// by the caller are ignored), a new unit adds a package, and the ones
  /// not listed are removed (invoices keep their own snapshots).
  ///
  /// Refused: more than [maxPackagesPerProduct], a product that is not
  /// GOODS, a factor that is not positive, two packages on one unit or one
  /// on the product's base unit, and a barcode another product or package
  /// carries. Barcodes go through the one barcode normalizer.
  Future<List<ProductPackage>> savePackages(
    int productId,
    List<ProductPackage> packages,
  ) => _atomic((db) async {
    final productRows = await db.query(
      'products',
      columns: ['kind', 'unit_id'],
      where: 'id = ?',
      whereArgs: [productId],
      limit: 1,
    );
    if (productRows.isEmpty) {
      throw StateError('product $productId does not exist');
    }
    if (packages.isNotEmpty &&
        productRows.first['kind'] != ProductKind.goods.db) {
      throw const PackageKindException();
    }
    if (packages.length > maxPackagesPerProduct) {
      throw const PackageLimitException();
    }
    final baseUnitId = productRows.first['unit_id'] as int?;
    final units = <int>{};
    final barcodes = <String>{};
    final normalized = <ProductPackage>[];
    for (final package in packages) {
      if (package.factorThousandths <= 0) {
        throw ArgumentError.value(
          package.factorThousandths,
          'factorThousandths',
          'must be > 0',
        );
      }
      if (package.unitId == baseUnitId || !units.add(package.unitId)) {
        throw PackageUnitTakenException(package.unitId);
      }
      final barcode = normalizeBarcodeOrNull(package.barcode);
      if (barcode != null && !barcodes.add(barcode)) {
        throw PackageBarcodeTakenException(barcode, '');
      }
      normalized.add(package.copyWith(barcode: () => barcode));
    }

    final repository = PricingRepository(db);
    final before = await repository.packagesOf(productId);
    // A package IS its unit ("the carton of this product"): the row of
    // the same unit is updated, a unit that is new gets a new row, and
    // the rows whose unit is no longer listed are removed.
    final existing = await db.query(
      'product_packages',
      columns: ['id', 'unit_id'],
      where: 'product_id = ?',
      whereArgs: [productId],
    );
    final idByUnit = {
      for (final row in existing) row['unit_id'] as int: row['id'] as int,
    };
    for (final MapEntry(key: unitId, value: id) in idByUnit.entries) {
      if (units.contains(unitId)) {
        // Cleared first, so that packages can exchange barcodes under
        // the UNIQUE index.
        await db.update(
          'product_packages',
          {'barcode': null},
          where: 'id = ?',
          whereArgs: [id],
        );
      } else {
        await db.delete('product_packages', where: 'id = ?', whereArgs: [id]);
      }
    }

    final saved = <ProductPackage>[];
    for (var i = 0; i < normalized.length; i++) {
      final package = normalized[i];
      final barcode = package.barcode;
      if (barcode != null) {
        final owner = await repository.barcodeOwnerName(barcode);
        if (owner != null) {
          throw PackageBarcodeTakenException(barcode, owner);
        }
      }
      final row = {
        'product_id': productId,
        'unit_id': package.unitId,
        'factor_thousandths': package.factorThousandths,
        'barcode': barcode,
        'price_minor': package.priceMinor,
        // Only a computed price has anything to round.
        'round_price': package.priceMinor == null && package.roundPrice ? 1 : 0,
        'sort_order': i,
        'cost_minor': package.costMinor,
      };
      var id = idByUnit[package.unitId];
      if (id != null) {
        await db.update(
          'product_packages',
          row,
          where: 'id = ?',
          whereArgs: [id],
        );
      } else {
        id = await db.insert('product_packages', {
          ...row,
          'created_at': _now(),
        });
      }
      await db.delete(
        'package_level_prices',
        where: 'package_id = ?',
        whereArgs: [id],
      );
      for (final MapEntry(key: levelId, value: price)
          in package.levelPrices.entries) {
        if (levelId <= retailLevelId) continue;
        await db.insert('package_level_prices', {
          'package_id': id,
          'level_id': levelId,
          'price_minor': price,
        });
      }
      saved.add(package.copyWith(id: () => id, sortOrder: i));
    }
    await repository._saidPackages(productId, before, saved);
    return saved;
  });

  /// Says in the activity log (app 2.0.4) what became of the packages of a
  /// product: added, removed, another factor or barcode — and every price and
  /// cost that differs.
  Future<void> _saidPackages(
    int productId,
    List<ProductPackage> before,
    List<ProductPackage> after,
  ) async {
    final old = {for (final package in before) package.id: package};
    final now = {for (final package in after) package.id: package};
    if (old.isEmpty && now.isEmpty) return;
    final product = await ActivityLog.row(_db, 'products', productId);
    final name = product?['name'] as String?;
    Future<String?> unit(ProductPackage of) async =>
        (await ActivityLog.row(_db, 'units', of.unitId))?['name_ar'] as String?;
    Future<void> edited(ProductPackage of, Map<String, List<Object?>> what) =>
        ActivityLog.packageChanged(_db, productId, name, unit(of), what);
    for (final MapEntry(key: id, value: was) in old.entries) {
      if (now.containsKey(id)) continue;
      await edited(was, {
        'package_factor': [was.factorThousandths, null],
      });
    }
    for (final MapEntry(key: id, value: package) in now.entries) {
      final was = old[id];
      final changed = {
        if (was?.factorThousandths != package.factorThousandths)
          'package_factor': [was?.factorThousandths, package.factorThousandths],
        if (was?.barcode != package.barcode)
          'barcode': [was?.barcode, package.barcode],
      };
      if (changed.isNotEmpty) await edited(package, changed);
      Future<void> price(
        int? from,
        int? to, {
        int? level,
        bool cost = false,
      }) async {
        if (from == to) return;
        await ActivityLog.price(
          _db,
          action: cost ? AuditAction.costChange : AuditAction.priceChange,
          productId: productId,
          productName: name,
          from: from,
          to: to,
          currency: product?[cost ? 'cost_currency_code' : 'currency_code']
              as String?,
          packageId: id,
          levelId: level,
        );
      }

      await price(was?.priceMinor, package.priceMinor);
      await price(was?.costMinor, package.costMinor, cost: true);
      for (final level in {
        ...?was?.levelPrices.keys,
        ...package.levelPrices.keys,
      }) {
        if (level <= retailLevelId) continue;
        await price(
          was?.levelPrices[level],
          package.levelPrices[level],
          level: level,
        );
      }
    }
  }

  // ---- A customer's special prices ---------------------------------------

  /// Sets ([priceMinor]) or removes (null) the special price of a customer
  /// for a product's base unit ([packageId] 0) or for one of its packages.
  Future<void> setCustomerPrice({
    required int customerId,
    required int productId,
    int packageId = 0,
    required int? priceMinor,
  }) async {
    if (priceMinor == null) {
      await _db.delete(
        'customer_prices',
        where: 'customer_id = ? AND product_id = ? AND package_id = ?',
        whereArgs: [customerId, productId, packageId],
      );
      return;
    }
    final updated = await _db.update(
      'customer_prices',
      {'price_minor': priceMinor, 'updated_at': _now()},
      where: 'customer_id = ? AND product_id = ? AND package_id = ?',
      whereArgs: [customerId, productId, packageId],
    );
    if (updated == 0) {
      await _db.insert('customer_prices', {
        'customer_id': customerId,
        'product_id': productId,
        'package_id': packageId,
        'price_minor': priceMinor,
        'updated_at': _now(),
      });
    }
  }

  /// A customer's special prices, by product name.
  Future<List<CustomerPrice>> customerPrices(int customerId) async {
    final rows = await _db.rawQuery(
      'SELECT cp.*, p.name AS product_name, p.currency_code, p.is_active, '
      'COALESCE(k.unit_id, p.unit_id) AS unit_id '
      'FROM customer_prices cp '
      'JOIN products p ON p.id = cp.product_id '
      'LEFT JOIN product_packages k ON k.id = cp.package_id '
      'WHERE cp.customer_id = ? '
      'ORDER BY p.name_norm ASC, cp.package_id ASC',
      [customerId],
    );
    return [
      for (final row in rows)
        CustomerPrice(
          customerId: customerId,
          productId: row['product_id'] as int,
          packageId: row['package_id'] as int,
          priceMinor: row['price_minor'] as int,
          productName: row['product_name'] as String,
          currencyCode: row['currency_code'] as String,
          productActive: row['is_active'] == 1,
          unitId: row['unit_id'] as int?,
        ),
    ];
  }

  Future<int> customerPriceCount(int customerId) async =>
      Sqflite.firstIntValue(
        await _db.rawQuery(
          'SELECT COUNT(*) FROM customer_prices WHERE customer_id = ?',
          [customerId],
        ),
      ) ??
      0;

  // ---- What the resolver needs --------------------------------------------

  /// Everything [resolvePrice] needs about product [productId], with the
  /// special prices of [customerId] when one is attached. Null when the
  /// product is gone.
  Future<ProductPricing?> pricingFor(int productId, {int? customerId}) async =>
      (await pricingForMany([productId], customerId: customerId))[productId];

  /// [pricingFor] for several products at once (re-pricing a cart).
  Future<Map<int, ProductPricing>> pricingForMany(
    Iterable<int> productIds, {
    int? customerId,
  }) async {
    final result = <int, ProductPricing>{};
    // One product at a time: a cart holds a handful of lines, and a list of
    // ids in one statement would meet the 999-parameter limit of old
    // sqlite sooner or later.
    for (final productId in productIds.toSet()) {
      final rows = await _db.rawQuery(
        'SELECT p.id, p.price_minor, p.currency_code, p.unit_id, '
        'COALESCE(c.price_round_minor, 1) AS round_step '
        'FROM products p '
        'LEFT JOIN currencies c ON c.code = p.currency_code '
        'WHERE p.id = ?',
        [productId],
      );
      if (rows.isEmpty) continue;
      final special = <int, int>{};
      if (customerId != null) {
        final prices = await _db.query(
          'customer_prices',
          columns: ['package_id', 'price_minor'],
          where: 'customer_id = ? AND product_id = ?',
          whereArgs: [customerId, productId],
        );
        for (final row in prices) {
          special[row['package_id'] as int] = row['price_minor'] as int;
        }
      }
      result[productId] = ProductPricing(
        productId: productId,
        retailMinor: rows.first['price_minor'] as int,
        currencyCode: rows.first['currency_code'] as String,
        baseUnitId: rows.first['unit_id'] as int?,
        roundStepMinor: (rows.first['round_step'] as int?) ?? 1,
        levelPrices: await levelPricesOf(productId),
        packages: await packagesOf(productId),
        specialPrices: special,
      );
    }
    return result;
  }

  /// What the sale screen's lists need to show prices at [levelId] for
  /// [customerId] ([ListPriceBook]). Three small reads, whatever the size of
  /// the catalog's lists: the level's own prices, the customer's special
  /// prices for base units, the currencies' rounding steps.
  Future<ListPriceBook> listPriceBook({
    required int levelId,
    required Map<int, PriceLevel> levels,
    int? customerId,
  }) async {
    final own = <int, int>{};
    if (levelId != retailLevelId) {
      for (final row in await _db.query(
        'product_level_prices',
        columns: ['product_id', 'price_minor'],
        where: 'level_id = ?',
        whereArgs: [levelId],
      )) {
        own[row['product_id'] as int] = row['price_minor'] as int;
      }
    }
    final special = <int, int>{};
    if (customerId != null) {
      for (final row in await _db.query(
        'customer_prices',
        columns: ['product_id', 'price_minor'],
        where: 'customer_id = ? AND package_id = 0',
        whereArgs: [customerId],
      )) {
        special[row['product_id'] as int] = row['price_minor'] as int;
      }
    }
    final steps = <String, int>{
      for (final row in await _db.query(
        'currencies',
        columns: ['code', 'price_round_minor'],
      ))
        row['code'] as String: (row['price_round_minor'] as int?) ?? 1,
    };
    return ListPriceBook(
      levelId: levelId,
      levels: levels,
      levelPrices: own,
      specialPrices: special,
      roundSteps: steps,
    );
  }

  // ---- "Remember last price", by level and by package ---------------------

  /// A price the seller changed during a sale becomes the saved price of
  /// what was sold AT THE SALE'S LEVEL: the product's own price for the
  /// base unit, the package's for a package; Retail lives in the product
  /// and package rows, the levels above it in their price tables.
  ///
  /// Like `ProductRepository.updatePriceFromSale`: only in the product's own
  /// currency, never to zero. Returns whether anything was written.
  Future<bool> updatePriceFromSale(
    int productId, {
    int? packageId,
    int? levelId,
    required int priceMinor,
    required String currencyCode,
    int? invoiceNo,
  }) async {
    if (priceMinor <= 0) return false;
    final rows = await _db.query(
      'products',
      columns: ['currency_code'],
      where: 'id = ?',
      whereArgs: [productId],
      limit: 1,
    );
    if (rows.isEmpty || rows.first['currency_code'] != currencyCode) {
      return false;
    }
    final level = levelId ?? retailLevelId;
    if (packageId != null) {
      final packages = await _db.query(
        'product_packages',
        columns: ['id'],
        where: 'id = ? AND product_id = ?',
        whereArgs: [packageId, productId],
        limit: 1,
      );
      if (packages.isEmpty) return false; // removed while in the cart
      final package = (await packagesOf(productId))
          .where((one) => one.id == packageId)
          .firstOrNull;
      final was = level == retailLevelId
          ? package?.priceMinor
          : package?.levelPrices[level];
      if (level == retailLevelId) {
        await _db.update(
          'product_packages',
          {'price_minor': priceMinor, 'round_price': 0},
          where: 'id = ?',
          whereArgs: [packageId],
        );
      } else {
        final updated = await _db.update(
          'package_level_prices',
          {'price_minor': priceMinor},
          where: 'package_id = ? AND level_id = ?',
          whereArgs: [packageId, level],
        );
        if (updated == 0) {
          await _db.insert('package_level_prices', {
            'package_id': packageId,
            'level_id': level,
            'price_minor': priceMinor,
          });
        }
      }
      await ActivityLog.price(
        _db,
        productId: productId,
        from: was,
        to: priceMinor,
        currency: currencyCode,
        packageId: packageId,
        levelId: level == retailLevelId ? null : level,
        invoiceNo: invoiceNo,
      );
      return true;
    }
    if (level == retailLevelId) {
      final before = await ActivityLog.row(_db, 'products', productId);
      final changed = await _db.update(
        'products',
        {'price_minor': priceMinor, 'updated_at': _now()},
        where: 'id = ? AND price_minor != ?',
        whereArgs: [productId, priceMinor],
      );
      if (changed > 0) {
        await ActivityLog.productChanged(
          _db,
          productId,
          before,
          invoiceNo: invoiceNo,
        );
      }
      return changed > 0;
    }
    await setLevelPrice(productId, level, priceMinor, invoiceNo: invoiceNo);
    return true;
  }
}
