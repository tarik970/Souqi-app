import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/product_merge_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/features/sale/sale_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// One product per name, whatever the spelling: the sale search, the
/// product form's check and "Merge duplicates" for what a shop already has
/// twice.
void main() {
  sqfliteFfiInit();

  late AppDatabase database;
  late ProductRepository products;
  late ProductMergeRepository merges;

  setUp(() async {
    database = await openTestDb();
    products = ProductRepository(database.db);
    merges = ProductMergeRepository(database.db);
  });
  tearDown(() async => database.close());

  Future<int> product(
    String name, {
    String? code,
    String? barcode,
    bool favorite = false,
    bool active = true,
    ProductKind kind = ProductKind.goods,
    bool codeStock = false,
  }) =>
      products.insert(Product(
        name: name,
        code: code,
        barcode: barcode,
        kind: kind,
        priceMinor: 700,
        currencyCode: 'SYP',
        isFavorite: favorite,
        isActive: active,
        soldFromCodeStock: codeStock,
      ));

  CartLine typed(String name, {bool save = true}) => CartLine(
        name: name,
        unitPriceMinor: 700,
        priceCurrencyCode: 'SYP',
        qtyThousandths: 1000,
        saveAsProduct: save,
      );

  group('sale search', () {
    test('a new item of the cart is the match for its other spelling',
        () async {
      final cart = const Cart().add(typed('أرز')).lines;
      final results = await searchForSale(products, 'ارز', cart: cart);

      expect(results.exactMatch, isNull);
      expect(results.pendingMatch?.name, 'أرز');
      expect(results.offersNewItem, isFalse, reason: 'no second "+ Add"');
    });

    test('an item sold once ("don\'t save") is no match: it is no product',
        () async {
      final cart = const Cart().add(typed('أرز', save: false)).lines;
      final results = await searchForSale(products, 'ارز', cart: cart);
      expect(results.pendingMatch, isNull);
      expect(results.offersNewItem, isTrue);
    });

    test('a saved product wins over a new item of the cart', () async {
      final id = await product('أرز');
      final cart = const Cart().add(typed('الأرز')).lines;
      final results = await searchForSale(products, 'ارز', cart: cart);
      expect(results.exactMatch?.id, id);
      expect(results.pendingMatch, isNull);
    });

    test('a longer name is still a new item', () async {
      await product('سكر');
      final cart = const Cart().add(typed('أرز')).lines;
      final results = await searchForSale(products, 'سكر خشن', cart: cart);
      expect(results.exactMatch, isNull);
      expect(results.pendingMatch, isNull);
      expect(results.offersNewItem, isTrue);
    });
  });

  group('the product form\'s check', () {
    test('finds the active product of any spelling, never itself', () async {
      final id = await product('أرز');
      expect((await products.findActiveByName('ارز'))?.id, id);
      expect((await products.findActiveByName('الأرز'))?.id, id);
      expect(await products.findActiveByName('ارز', excludeId: id), isNull);
      expect(await products.findActiveByName('سكر'), isNull);
    });

    test('a deactivated product does not block its name', () async {
      await product('أرز', active: false);
      expect(await products.findActiveByName('ارز'), isNull);
    });
  });

  group('merge duplicates', () {
    test('lists the groups of active products sharing a name', () async {
      final rice = await product('أرز');
      final rice2 = await product('ارز');
      final rice3 = await product('الأرز');
      final coffee = await product('قهوة');
      final coffee2 = await product('قهوه');
      await product('سكر');
      await product('إبريق', active: false); // put away: not listed
      await product('ابريق');

      final groups = await merges.duplicateGroups();
      expect(groups, hasLength(2));
      final ids = [
        for (final group in groups)
          [for (final member in group.products) member.product.id],
      ];
      expect(ids, containsAll([
        [rice, rice2, rice3],
        [coffee, coffee2],
      ]));
    });

    test('suggests the product that sold most', () async {
      await product('أرز');
      final sold = await product('ارز');
      final invoice = await insertInvoice(database.db, invoiceNo: 1);
      await insertInvoiceItem(database.db,
          invoiceId: invoice, productId: sold, name: 'ارز');
      final group = (await merges.duplicateGroups()).single;
      expect(group.suggestedKeepId, sold);
    });

    test('moves the links to the kept product and deactivates the others',
        () async {
      final keep = await product('أرز');
      final other = await product('ارز',
          code: '101', barcode: '6221234567890', favorite: true);
      final third = await product('الأرز');
      final customer = await insertCustomer(database.db);
      final account = await database.db.insert('customer_accounts', {
        'customer_id': customer,
        'account_number': 'A-1',
        'account_number_norm': 'A1',
        'default_product_id': other,
        'created_at': 0,
      });
      // History on the duplicate.
      final invoice = await insertInvoice(database.db, invoiceNo: 1);
      final item = await insertInvoiceItem(database.db,
          invoiceId: invoice, productId: other, name: 'ارز');

      final result = await merges.merge(
        keepId: keep,
        mergeIds: [other, third],
        at: DateTime.utc(2026, 11, 29),
      );
      expect(result.deactivated, 2);
      expect(result.accountsMoved, 1);
      expect(result.codesLeft, 0);

      final kept = (await products.getById(keep))!;
      expect(kept.isActive, isTrue);
      expect(kept.code, '101');
      expect(kept.barcode, '6221234567890');
      expect(kept.isFavorite, isTrue);
      for (final id in [other, third]) {
        final gone = (await products.getById(id))!;
        expect(gone.isActive, isFalse);
        expect(gone.isFavorite, isFalse);
        expect(gone.code, isNull);
        expect(gone.barcode, isNull);
      }
      // The code and the barcode now find the kept product.
      expect((await products.getByExactCode('101'))?.id, keep);
      expect((await products.getByExactCode('6221234567890'))?.id, keep);

      final accountRow = (await database.db.query('customer_accounts',
              where: 'id = ?', whereArgs: [account]))
          .single;
      expect(accountRow['default_product_id'], keep);

      // The invoice is exactly as it was.
      final itemRow = (await database.db
              .query('invoice_items', where: 'id = ?', whereArgs: [item]))
          .single;
      expect(itemRow['product_id'], other);
      expect(itemRow['product_name'], 'ارز');

      // Logged.
      final log = (await database.db.query('audit_log')).single;
      expect(log['action'], 'PRODUCT_MERGE');
      expect(log['product_id'], keep);
      expect(log['product_name'], 'أرز');
      final details = jsonDecode(log['details']! as String) as Map;
      expect(details['products'], 2);
      expect(details['names'], 'ارز · الأرز');
      expect(details['accounts'], 1);

      // Nothing left to merge.
      expect(await merges.duplicateGroups(), isEmpty);
    });

    test('a barcode the kept product cannot take stays where it was',
        () async {
      final keep = await product('أرز', barcode: '111');
      final other = await product('ارز', barcode: '222');
      final result = await merges.merge(keepId: keep, mergeIds: [other]);
      expect(result.codesLeft, 1);
      expect((await products.getById(keep))!.barcode, '111');
      expect((await products.getById(other))!.barcode, '222');
    });

    test('a product with cards in stock is never deactivated', () async {
      final keep = await product('باقة', kind: ProductKind.service);
      final other = await product('الباقه',
          kind: ProductKind.service, codeStock: true);
      final batch = await insertVoucherBatch(database.db, productId: other);
      await insertVoucherCode(database.db,
          productId: other, batchId: batch, codeHash: 'h1');

      await expectLater(
        merges.merge(keepId: keep, mergeIds: [other]),
        throwsA(isA<ProductMergeStockException>()
            .having((e) => e.cardsInStock, 'cardsInStock', 1)),
      );
      // Nothing changed.
      expect((await products.getById(other))!.isActive, isTrue);
      expect(await database.db.query('audit_log'), isEmpty);

      // The other way round it merges.
      final group = (await merges.duplicateGroups()).single;
      expect(group.suggestedKeepId, other);
      await merges.merge(keepId: other, mergeIds: [keep]);
      expect((await products.getById(keep))!.isActive, isFalse);
    });

    test('refuses a product of another name', () async {
      final keep = await product('أرز');
      final sugar = await product('سكر');
      await expectLater(
        merges.merge(keepId: keep, mergeIds: [sugar]),
        throwsArgumentError,
      );
      expect((await products.getById(sugar))!.isActive, isTrue);
    });
  });
}
