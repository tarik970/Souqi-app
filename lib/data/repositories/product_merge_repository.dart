import 'package:sqflite/sqflite.dart';

import '../../core/utils/normalize.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/product.dart';
import '../../domain/models/voucher.dart';
import '../sync/field_copy.dart' show FieldPhone;
import 'audit_repository.dart';
import 'order_repository.dart';
import 'product_repository.dart';
import 'stock_ledger.dart';

/// One product of a [DuplicateGroup], with what the owner needs to choose
/// the one to keep.
class DuplicateProduct {
  const DuplicateProduct({
    required this.product,
    required this.timesSold,
    required this.cardsInStock,
  });

  final Product product;

  /// Invoice lines that sold it, all time.
  final int timesSold;

  /// Card codes of it still in stock (AVAILABLE). Such a product cannot be
  /// the one deactivated: its cards could no longer be sold.
  final int cardsInStock;
}

/// Active products whose names are the same name once spelling is ignored
/// ([normalizeName]: "أرز" / "ارز" / "الأرز"), oldest first.
class DuplicateGroup {
  const DuplicateGroup({required this.normalizedName, required this.products});

  final String normalizedName;
  final List<DuplicateProduct> products;

  /// The product offered as the one to keep: the one with cards in stock
  /// (it must stay), else the one sold most often, else the oldest.
  int get suggestedKeepId {
    var best = products.first;
    for (final candidate in products.skip(1)) {
      final a = (best.cardsInStock, best.timesSold);
      final b = (candidate.cardsInStock, candidate.timesSold);
      if (b.$1 > a.$1 || (b.$1 == a.$1 && b.$2 > a.$2)) best = candidate;
    }
    return best.product.id!;
  }
}

/// A product to be deactivated by a merge still has card codes in stock.
/// Nothing was changed.
class ProductMergeStockException implements Exception {
  const ProductMergeStockException(this.productName, this.cardsInStock);

  final String productName;
  final int cardsInStock;

  @override
  String toString() =>
      'ProductMergeStockException: "$productName" has $cardsInStock cards';
}

/// What a merge did.
class ProductMergeResult {
  const ProductMergeResult({
    required this.kept,
    required this.deactivated,
    required this.accountsMoved,
    required this.codesLeft,
  });

  final Product kept;

  /// Products deactivated into [kept].
  final int deactivated;

  /// Customer accounts whose default package now is [kept].
  final int accountsMoved;

  /// Barcodes and short codes that stayed on a deactivated product because
  /// [kept] already had its own (one of each per product).
  final int codesLeft;
}

/// "Merge duplicates" on the Products screen: the products a shop ended up
/// with twice under two spellings of one name become one again.
///
/// Takes a [Database] because a merge is one transaction: the links move, the
/// duplicates are deactivated and the audit line is written together, or
/// nothing happens.
class ProductMergeRepository {
  ProductMergeRepository(this._db);

  final Database _db;

  /// Every set of two or more ACTIVE products sharing a normalized name.
  ///
  /// Grouped here by [normalizeName] of the name itself rather than by the
  /// stored `name_norm`, so a row whose stored form is out of date is found
  /// too. Inactive products are left out: they are already put away.
  Future<List<DuplicateGroup>> duplicateGroups() async {
    final rows = await _db.query(
      'products',
      columns: ['id', 'name'],
      where: 'is_active = 1',
      orderBy: 'id ASC',
    );
    final byName = <String, List<int>>{};
    for (final row in rows) {
      final key = normalizeName(row['name'] as String);
      if (key.isEmpty) continue;
      (byName[key] ??= []).add(row['id'] as int);
    }
    final groups = <DuplicateGroup>[];
    final products = ProductRepository(_db);
    for (final MapEntry(key: key, value: ids) in byName.entries) {
      if (ids.length < 2) continue;
      final members = <DuplicateProduct>[];
      for (final id in ids) {
        final product = await products.getById(id);
        if (product == null) continue;
        members.add(DuplicateProduct(
          product: product,
          timesSold: await _count(
            'SELECT COUNT(*) FROM invoice_items WHERE product_id = ?',
            id,
          ),
          cardsInStock: await _cardsInStock(_db, id),
        ));
      }
      if (members.length > 1) {
        groups.add(DuplicateGroup(normalizedName: key, products: members));
      }
    }
    groups.sort((a, b) => a.normalizedName.compareTo(b.normalizedName));
    return groups;
  }

  /// Folds [mergeIds] into [keepId]:
  ///
  /// - the kept product takes a barcode and a short code from the others
  ///   when it has none (the first one found, oldest product first); one it
  ///   cannot take stays on its deactivated product;
  /// - it is starred when any of them was;
  /// - customer accounts whose default package was one of them now have the
  ///   kept product;
  /// - the lines of OPEN PURCHASE ORDERS are the kept product's (app 2.0.7):
  ///   what is on its way from the supplier is not ordered again, and is
  ///   received into the product that is sold ([_moveOrders]);
  /// - the others are deactivated (and unstarred). Nothing else is touched:
  ///   past invoices keep their lines, names, prices and links exactly as
  ///   they were, and so do returns, price history and card batches.
  ///
  /// Every id must have the kept product's name once spelling is ignored.
  /// Throws [ProductMergeStockException] — and changes nothing — when a
  /// product to be deactivated still has cards in stock.
  Future<ProductMergeResult> merge({
    required int keepId,
    required List<int> mergeIds,
    DateTime? at,
  }) {
    final ids = {...mergeIds}..remove(keepId);
    if (ids.isEmpty) {
      throw ArgumentError.value(mergeIds, 'mergeIds', 'nothing to merge');
    }
    return _db.transaction((txn) async {
      // A distributor's phone (app 2.0.7) knows the stock of its own van
      // only: the rest of the goods would stay with the product put away.
      if (await FieldPhone.isOne(txn)) throw const HubOnlyException();
      final products = ProductRepository(txn);
      final keep = await products.getById(keepId);
      if (keep == null) throw StateError('product $keepId does not exist');
      final keyName = normalizeName(keep.name);

      final others = <Product>[];
      for (final id in ids.toList()..sort()) {
        final product = await products.getById(id);
        if (product == null) continue; // deleted meanwhile
        if (normalizeName(product.name) != keyName) {
          throw ArgumentError.value(
            id,
            'mergeIds',
            '"${product.name}" is not "${keep.name}"',
          );
        }
        others.add(product);
      }
      if (others.isEmpty) {
        return ProductMergeResult(
          kept: keep,
          deactivated: 0,
          accountsMoved: 0,
          codesLeft: 0,
        );
      }

      for (final product in others) {
        final stock = await _cardsInStock(txn, product.id!);
        if (stock > 0) throw ProductMergeStockException(product.name, stock);
      }

      final now = (at ?? ShopClock.now()).toUtc().millisecondsSinceEpoch;
      var barcode = keep.barcode;
      var code = keep.code;
      var favorite = keep.isFavorite;
      var codesLeft = 0;
      for (final product in others) {
        var ownBarcode = product.barcode;
        var ownCode = product.code;
        if (ownBarcode != null && barcode == null) {
          barcode = ownBarcode;
          ownBarcode = null;
        }
        if (ownCode != null && code == null) {
          code = ownCode;
          ownCode = null;
        }
        if (ownBarcode != null) codesLeft++;
        if (ownCode != null) codesLeft++;
        favorite = favorite || product.isFavorite;
        // Cleared here first: barcodes and codes are unique, so the kept
        // product can only take them once nobody else holds them.
        await txn.update(
          'products',
          {
            'barcode': ownBarcode,
            'code': ownCode,
            'is_favorite': 0,
            'is_active': 0,
            'updated_at': now,
          },
          where: 'id = ?',
          whereArgs: [product.id],
        );
      }
      // (Only when it takes something over: a change of the date alone would
      // reach no other device, and leave the same row with two dates.)
      if (barcode != keep.barcode ||
          code != keep.code ||
          favorite != keep.isFavorite ||
          !keep.isActive) {
        await txn.update(
          'products',
          {
            'barcode': barcode,
            'code': code,
            'is_favorite': favorite ? 1 : 0,
            'is_active': 1,
            'updated_at': now,
          },
          where: 'id = ?',
          whereArgs: [keepId],
        );
      }

      // Their stock is the kept product's now (app 2.0.0).
      final stock = await StockLedger.open(txn);
      if (stock != null) {
        for (final product in others) {
          await stock.merged(fromId: product.id!, toId: keepId);
        }
      }

      final otherIds = [for (final p in others) p.id!];
      final marks = List.filled(otherIds.length, '?').join(', ');
      final accountsMoved = await txn.rawUpdate(
        'UPDATE customer_accounts SET default_product_id = ? '
        'WHERE default_product_id IN ($marks)',
        [keepId, ...otherIds],
      );
      await _moveOrders(txn, otherIds, keepId);

      await AuditRepository(txn).log(
        AuditAction.productMerge,
        productId: keepId,
        productName: keep.name,
        entityType: 'product',
        entityId: keepId,
        details: {
          'products': others.length,
          'names': others.map((p) => p.name).join(' · '),
          'ids': otherIds.join(','),
          'accounts': accountsMoved == 0 ? null : accountsMoved,
          'skipped': codesLeft == 0 ? null : codesLeft,
        },
        at: DateTime.fromMillisecondsSinceEpoch(now, isUtc: true),
      );

      return ProductMergeResult(
        kept: (await products.getById(keepId))!,
        deactivated: others.length,
        accountsMoved: accountsMoved,
        codesLeft: codesLeft,
      );
    });
  }

  /// THE ORDER LINES OF [from] SOMETHING IS STILL EXPECTED OF become lines of
  /// [to]. A line keeps what was written on it (name, unit, quantity, price):
  /// that is what the supplier was sent. Its package is the kept product's
  /// that holds as much, or none — the line says its factor itself. What has
  /// come whole, or was cancelled, is history and stays.
  static Future<void> _moveOrders(
    Transaction txn,
    List<int> from,
    int to,
  ) async {
    final rows = await txn.rawQuery(
      'SELECT o.id, o.package_id, (SELECT k.id FROM product_packages k '
      'WHERE k.product_id = ? '
      'AND k.factor_thousandths = o.package_factor_thousandths '
      'ORDER BY k.id LIMIT 1) AS package '
      'FROM purchase_order_items o JOIN purchase_orders h ON h.id = o.order_id '
      'WHERE h.cancelled_at IS NULL AND o.product_id IN (${from.join(', ')}) '
      'AND o.base_qty_thousandths > ${OrderRepository.received('o')}',
      [to],
    );
    for (final row in rows) {
      await txn.update(
        'purchase_order_items',
        {
          'product_id': to,
          'package_id': row['package_id'] == null ? null : row['package'],
        },
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }
  }

  Future<int> _count(String sql, int id) async =>
      Sqflite.firstIntValue(await _db.rawQuery(sql, [id])) ?? 0;

  static Future<int> _cardsInStock(DatabaseExecutor db, int productId) async =>
      Sqflite.firstIntValue(await db.rawQuery(
        "SELECT COUNT(*) FROM voucher_codes "
        "WHERE product_id = ? AND status = 'AVAILABLE'",
        [productId],
      )) ??
      0;
}
