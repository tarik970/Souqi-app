import 'package:sqflite/sqflite.dart';

import '../../domain/models/pricing.dart';
import '../../domain/models/product.dart';
import '../../domain/models/voucher.dart';
import 'audit_repository.dart';
import 'pricing_repository.dart';
import 'product_repository.dart';

/// The catalog writes that span several tables and must land together
/// (wholesale, app version 1.1.0):
///
/// - the product form's Save — the product, its prices at the levels above
///   Retail and its packages, all or nothing ([saveProduct]);
/// - a change to a price level, with its line in the audit log
///   ([savePriceLevel]).
///
/// Takes a [Database] because each is ONE transaction.
class ProductCatalogRepository {
  ProductCatalogRepository(this._db);

  final Database _db;

  /// Inserts ([Product.id] null) or updates [product] and returns its id.
  ///
  /// [levelPrices]: the product's own price at each level the form showed
  /// (level id → price, or null for "none — fall back"). Levels that are
  /// not in the map keep what they have, so a level that is switched off
  /// today does not lose its prices. Null = the form did not show level
  /// prices at all (the feature is off): nothing is touched.
  ///
  /// [packages]: the product's packages in their order, replacing the ones
  /// it had (see [PricingRepository.savePackages], whose refusals —
  /// [PackageLimitException], [PackageUnitTakenException],
  /// [PackageBarcodeTakenException] — come out of here, with nothing
  /// written). Null = the form did not show packages: they are left as they
  /// are, except that
  /// - a product that is not GOODS has none afterwards, and
  /// - a base unit one of its packages is named after is refused
  ///   ([PackageUnitTakenException]).
  Future<int> saveProduct(
    Product product, {
    Map<int, int?>? levelPrices,
    List<ProductPackage>? packages,
  }) =>
      _db.transaction((txn) async {
        final products = ProductRepository(txn);
        final pricing = PricingRepository(txn);
        var id = product.id;
        final goods = product.kind == ProductKind.goods;
        final replacePackages = packages != null || !goods;
        if (id != null) {
          if (replacePackages) {
            // The product and its packages may exchange barcodes in one
            // save: the packages let go of theirs first, so neither the
            // triggers nor the unique index see a barcode twice half-way.
            await txn.update(
              'product_packages',
              {'barcode': null},
              where: 'product_id = ?',
              whereArgs: [id],
            );
          } else if (product.unitId != null) {
            final clash = await txn.query(
              'product_packages',
              columns: ['id'],
              where: 'product_id = ? AND unit_id = ?',
              whereArgs: [id, product.unitId],
              limit: 1,
            );
            if (clash.isNotEmpty) {
              throw PackageUnitTakenException(product.unitId!);
            }
          }
          await products.update(product);
        } else {
          id = await products.insert(product);
        }
        if (levelPrices != null) {
          for (final MapEntry(key: levelId, value: price)
              in levelPrices.entries) {
            if (levelId <= retailLevelId) continue;
            await pricing.setLevelPrice(id, levelId, price);
          }
        }
        if (replacePackages) {
          await pricing.savePackages(id, [
            if (goods)
              for (final package in packages ?? const <ProductPackage>[])
                package.copyWith(productId: id),
          ]);
        }
        return id;
      });

  /// Saves a price level's names, whether it is on and its rule, and writes
  /// the change to the audit log — together.
  Future<void> savePriceLevel(PriceLevel level, {DateTime? now}) =>
      _db.transaction((txn) async {
        final pricing = PricingRepository(txn);
        final before = await pricing.levelById(level.id);
        await pricing.saveLevel(level);
        final after = await pricing.levelById(level.id);
        if (after == null) return;
        await AuditRepository(txn).log(
          AuditAction.priceLevelChange,
          entityType: 'price_level',
          entityId: level.id,
          details: {
            'level': level.id,
            'level_ar': after.nameAr,
            'level_en': after.nameEn,
            'active': after.isActive ? 1 : 0,
            'rule_bp': after.ruleBasisPoints,
            // What it was, where that changed.
            if (before != null && before.nameAr != after.nameAr)
              'was_ar': before.nameAr,
            if (before != null && before.nameEn != after.nameEn)
              'was_en': before.nameEn,
            if (before != null && before.isActive != after.isActive)
              'was_active': before.isActive ? 1 : 0,
            if (before != null &&
                before.ruleBasisPoints != after.ruleBasisPoints)
              'was_rule_bp': before.ruleBasisPoints ?? 0,
          },
          at: now,
        );
      });
}
