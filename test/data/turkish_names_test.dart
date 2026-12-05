import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/product_merge_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/features/sale/sale_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// TURKISH LETTERS IN THE DATABASE (app 1.1.1): the search of the sale, the
/// product list, the customers, and the duplicate-product guard all compare
/// `normalizeName` values — so "İSTANBUL" is "istanbul", "IŞIK" is "ışık",
/// and a name typed without its Turkish letters ("sut", "cay", "isik",
/// "sogan") is the name with them, in every one of them. Arabic and English
/// names behave exactly as before, and a name is stored and shown as typed.
void main() {
  sqfliteFfiInit();

  late AppDatabase database;
  late ProductRepository products;
  late CustomerRepository customers;

  setUp(() async {
    database = await openTestDb();
    products = ProductRepository(database.db);
    customers = CustomerRepository(database.db);
  });
  tearDown(() async => database.close());

  Future<int> product(String name, {bool active = true}) =>
      products.insert(Product(
        name: name,
        kind: ProductKind.goods,
        priceMinor: 700,
        currencyCode: 'SYP',
        isActive: active,
      ));

  Future<List<String>> found(String query) async =>
      [for (final p in await products.list(query: query)) p.name];

  group('product search', () {
    setUp(() async {
      await product('İSTANBUL Çayı');
      await product('Işık Ampul');
      await product('KİRAZ Reçeli');
      await product('Şeker');
      await product('Iron Nails');
      await product('سكر ناعم');
    });

    test('İSTANBUL / istanbul', () async {
      for (final typed in ['istanbul', 'İSTANBUL', 'İstanbul', 'ISTANBUL']) {
        expect(await found(typed), ['İSTANBUL Çayı'], reason: typed);
      }
    });

    test('IŞIK / ışık', () async {
      for (final typed in ['ışık', 'IŞIK', 'Işık', 'işik']) {
        expect(await found(typed), ['Işık Ampul'], reason: typed);
      }
    });

    test('a word in the middle of the name, any casing', () async {
      expect(await found('kiraz'), ['KİRAZ Reçeli']);
      expect(await found('KIRAZ'), ['KİRAZ Reçeli']);
      expect(await found('REÇELİ'), ['KİRAZ Reçeli']);
      expect(await found('çayı'), ['İSTANBUL Çayı']);
      expect(await found('ÇAYI'), ['İSTANBUL Çayı']);
    });

    test('typed without the Turkish letters: sut finds süt', () async {
      await product('Süt 1 L');
      await product('Kuru Soğan');
      await product('Çay 500 g');
      const typed = {
        'sut': ['Süt 1 L'],
        'süt': ['Süt 1 L'],
        'SÜT': ['Süt 1 L'],
        'SUT': ['Süt 1 L'],
        'cay': ['İSTANBUL Çayı', 'Çay 500 g'],
        'çay': ['İSTANBUL Çayı', 'Çay 500 g'],
        'ÇAY': ['İSTANBUL Çayı', 'Çay 500 g'],
        'isik': ['Işık Ampul'],
        'ISIK': ['Işık Ampul'],
        'ışık': ['Işık Ampul'],
        'sogan': ['Kuru Soğan'],
        'soğan': ['Kuru Soğan'],
        'SOĞAN': ['Kuru Soğan'],
        'kuru sogan': ['Kuru Soğan'],
        'seker': ['Şeker'],
        'şeker': ['Şeker'],
        'ŞEKER': ['Şeker'],
        'receli': ['KİRAZ Reçeli'],
      };
      for (final MapEntry(key: text, value: names) in typed.entries) {
        expect((await found(text)).toSet(), names.toSet(), reason: text);
      }
    });

    test('the name is stored and shown as it was typed', () async {
      final id = await product('Süt 1 L');
      final row = (await database.db
              .query('products', where: 'id = ?', whereArgs: [id]))
          .single;
      expect(row['name'], 'Süt 1 L');
      expect(row['name_norm'], 'sut 1 l');
      expect((await products.list(query: 'sut')).single.name, 'Süt 1 L');
    });

    test('English and Arabic search is what it was', () async {
      expect(await found('iron'), ['Iron Nails']);
      expect(await found('IRON'), ['Iron Nails']);
      expect(await found('السكر'), ['سكر ناعم']);
      expect(await found('سُكَّر'), ['سكر ناعم']);
    });
  });

  group('duplicate-product guard', () {
    test('sut is süt, cay is çay, isik is ışık, sogan is soğan', () async {
      const pairs = {
        'süt': ['sut', 'SÜT', 'SUT', 'Süt'],
        'çay': ['cay', 'ÇAY', 'CAY'],
        'ışık': ['isik', 'ISIK', 'IŞIK', 'ışik'],
        'soğan': ['sogan', 'SOĞAN', 'SOGAN'],
      };
      for (final MapEntry(key: name, value: spellings) in pairs.entries) {
        final id = await product(name);
        for (final typed in spellings) {
          expect((await products.findByName(typed))?.id, id, reason: typed);
          expect((await products.findActiveByName(typed))?.id, id,
              reason: typed);
          expect(
            await products.findActiveByName(typed, excludeId: id),
            isNull,
            reason: typed,
          );
          final results = await searchForSale(products, typed);
          expect(results.exactMatch?.id, id, reason: typed);
          expect(results.offersNewItem, isFalse, reason: typed);
        }
      }
      // A longer or another word is still another product.
      expect(await products.findByName('sutlac'), isNull);
      expect(await products.findByName('say'), isNull);
    });

    test('"Merge duplicates" lists süt and sut as one name', () async {
      final a = await product('Süt');
      final b = await product('sut');
      await product('Su');
      final groups =
          await ProductMergeRepository(database.db).duplicateGroups();
      expect(groups, hasLength(1));
      expect(
        [for (final member in groups.single.products) member.product.id],
        [a, b],
      );
    });

    test('Arabic and English names: the guard is what it was', () async {
      final sugar = await product('Sugar');
      final sukkar = await product('السكر');
      expect((await products.findByName('SUGAR'))?.id, sugar);
      expect((await products.findByName('سكر'))?.id, sukkar);
      expect(await products.findByName('Sugars'), isNull);
      expect(await products.findByName('سكرة'), isNull);
    });

    test('the sale: a second spelling is the same product', () async {
      final id = await product('IŞIK');
      expect((await products.findByName('ışık'))?.id, id);
      expect((await products.findByName('Işık'))?.id, id);
      expect(await products.findByName('ışıklı'), isNull);

      final results = await searchForSale(products, 'ışık');
      expect(results.exactMatch?.id, id);
      expect(results.offersNewItem, isFalse, reason: 'no second "+ Add"');
    });

    test('the product form: İSTANBUL blocks istanbul, never itself',
        () async {
      final id = await product('İSTANBUL');
      expect((await products.findActiveByName('istanbul'))?.id, id);
      expect((await products.findActiveByName('ISTANBUL'))?.id, id);
      expect(
        await products.findActiveByName('istanbul', excludeId: id),
        isNull,
      );
      expect(await products.findActiveByName('izmir'), isNull);
    });

    test('a new item typed in the cart is the match for its other casing',
        () async {
      final cart = const Cart().add(const CartLine(
        name: 'KİRAZ',
        unitPriceMinor: 700,
        priceCurrencyCode: 'SYP',
        qtyThousandths: 1000,
        saveAsProduct: true,
      )).lines;
      final results = await searchForSale(products, 'kiraz', cart: cart);
      expect(results.pendingMatch?.name, 'KİRAZ');
      expect(results.offersNewItem, isFalse);
    });

    test('"Merge duplicates" lists the two casings as one name', () async {
      final a = await product('IŞIK');
      final b = await product('ışık');
      await product('Şeker');
      final groups =
          await ProductMergeRepository(database.db).duplicateGroups();
      expect(groups, hasLength(1));
      expect(
        [for (final member in groups.single.products) member.product.id],
        [a, b],
      );
    });
  });

  group('customers', () {
    test('the list finds a customer whatever the casing', () async {
      await customers.insert(const Customer(name: 'IŞIL Yılmaz'));
      await customers.insert(const Customer(name: 'İbrahim Çelik'));
      await customers.insert(const Customer(name: 'أحمد'));

      Future<List<String>> named(String query) async => [
            for (final entry in await customers.list(query: query))
              entry.customer.name,
          ];

      expect(await named('ışıl'), ['IŞIL Yılmaz']);
      expect(await named('YILMAZ'), ['IŞIL Yılmaz']);
      expect(await named('ibrahim'), ['İbrahim Çelik']);
      expect(await named('İBRAHİM'), ['İbrahim Çelik']);
      expect(await named('ÇELİK'), ['İbrahim Çelik']);
      expect(await named('احمد'), ['أحمد']);
      // Typed without the Turkish letters.
      expect(await named('isil yilmaz'), ['IŞIL Yılmaz']);
      expect(await named('celik'), ['İbrahim Çelik']);
      expect(await named('CELIK'), ['İbrahim Çelik']);
    });
  });
}
