import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/config/wholesale.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/unit_repository.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/features/settings/wholesale_settings.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// Wholesale, the customers / settings side, on a real database: the two
/// package units, the customer's price level and address, special prices,
/// and what the shop type "Wholesale" stores.
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late UnitRepository units;
  late CustomerRepository customers;
  late PricingRepository pricing;
  late SettingsRepository settings;

  setUp(() async {
    database = await openTestDb();
    units = UnitRepository(database.db);
    customers = CustomerRepository(database.db);
    pricing = PricingRepository(database.db);
    settings = SettingsRepository(database.db);
  });
  tearDown(() async {
    FeatureGate.reset();
    await database.close();
  });

  Future<List<Map<String, Object?>>> unitRows() =>
      database.db.query('units', orderBy: 'id ASC');

  group('the package units of a wholesale shop', () {
    test('carton and pack are added once, as units of the shop\'s own',
        () async {
      final before = (await unitRows()).length;
      await ensureWholesaleUnits(units);
      final rows = await unitRows();
      expect(rows.length, before + 2);
      final added = rows.sublist(before);
      expect(added.map((row) => row['name_ar']), ['كرتونة', 'شدّة']);
      expect(added.map((row) => row['name_en']), ['carton', 'pack']);
      // Not presets: the shop can rename or delete them like its own.
      expect(added.every((row) => row['is_preset'] == 0), isTrue);
      expect(added.every((row) => row['is_active'] == 1), isTrue);
      // After everything the shop already has.
      expect(
        added.first['sort_order'] as int,
        greaterThan(rows[before - 1]['sort_order'] as int),
      );

      // A second time — choosing the type again, switching packages off and
      // on — adds nothing.
      await ensureWholesaleUnits(units);
      await ensureWholesaleUnits(units);
      expect((await unitRows()).length, before + 2);
    });

    test('a unit the shop already has under either name is left alone',
        () async {
      // Typed by the shop itself: the same text in both languages.
      final carton = await units.insertCustom('Carton');
      final pack = await units.insertCustom('شدة'); // no shadda
      final before = (await unitRows()).length;

      expect(await units.ensureUnit('كرتونة', 'carton'), carton);
      expect(await units.ensureUnit('شدّة', 'pack'), pack);
      expect((await unitRows()).length, before);

      // And the Arabic name alone is enough, too.
      await database.db.delete('units', where: 'id = ?', whereArgs: [carton]);
      final arabic = await units.insertCustom(' كرتونة ');
      expect(await units.ensureUnit('كرتونة', 'carton'), arabic);
      expect((await unitRows()).length, before);
    });

    test('ensureUnit returns the id of the unit it added', () async {
      final id = await units.ensureUnit('كرتونة', 'carton');
      final unit = (await units.getById(id))!;
      expect(unit.nameAr, 'كرتونة');
      expect(unit.nameEn, 'carton');
      expect(unit.isPreset, isFalse);
      expect(await units.ensureUnit('كرتونة', 'carton'), id);
    });
  });

  group('the shop type "Wholesale"', () {
    test('switches the three features on and makes invoices and statements A4',
        () async {
      // Nothing is on before anyone chose anything.
      await loadFeatureSwitches(settings);
      for (final feature in Feature.wholesale) {
        expect(featureOn(feature), isFalse, reason: feature.wire);
      }
      expect(
        await documentFormatOf(settings, DocumentKind.invoice),
        DocumentFormat.thermal,
      );

      await applyWholesaleDefaults(settings);

      for (final feature in Feature.wholesale) {
        expect(featureOn(feature), isTrue, reason: feature.wire);
        expect(await settings.getBool(featureSwitchKeys[feature]!), isTrue);
      }
      expect(await settings.getString(SettingsKeys.docFormatInvoice), 'A4');
      expect(await settings.getString(SettingsKeys.docFormatStatement), 'A4');
      expect(
        await documentFormatOf(settings, DocumentKind.invoice),
        DocumentFormat.a4,
      );
      expect(
        await documentFormatOf(settings, DocumentKind.statement),
        DocumentFormat.a4,
      );
      // Returns and receipts stay on the receipt printer.
      expect(
        await documentFormatOf(settings, DocumentKind.saleReturn),
        DocumentFormat.thermal,
      );
      expect(
        await documentFormatOf(settings, DocumentKind.receipt),
        DocumentFormat.thermal,
      );
    });

    test('a license without a feature keeps it off whatever was switched',
        () async {
      FeatureGate.applyWithout([Feature.packages]);
      await applyWholesaleDefaults(settings);
      expect(featureOn(Feature.priceLevels), isTrue);
      expect(featureOn(Feature.a4), isTrue);
      expect(featureOn(Feature.packages), isFalse);
      expect(FeatureGate.isAvailable(Feature.packages), isFalse);
    });

    test('one switch off leaves the other two as they were', () async {
      await applyWholesaleDefaults(settings);
      await setFeatureSwitch(settings, Feature.a4, false);
      expect(featureOn(Feature.a4), isFalse);
      expect(featureOn(Feature.priceLevels), isTrue);
      expect(featureOn(Feature.packages), isTrue);
      // The format the shop chose is kept for the day A4 comes back.
      expect(await settings.getString(SettingsKeys.docFormatInvoice), 'A4');
      expect(
        await documentFormatOf(settings, DocumentKind.invoice),
        DocumentFormat.thermal,
      );
    });
  });

  group('a customer\'s price level and address', () {
    test('are stored, read back and changed', () async {
      final id = await customers.insert(const Customer(
        name: 'Abu Ahmad Trading',
        phone: '0944 123 456',
        priceLevelId: 2,
        address: 'Damascus, Al-Hamidiyah, shop 12',
      ));
      var stored = (await customers.getById(id))!;
      expect(stored.priceLevelId, 2);
      expect(stored.address, 'Damascus, Al-Hamidiyah, shop 12');

      // Back to Retail (stored as "no level") and no address.
      await customers.update(stored.copyWith(
        priceLevelId: () => null,
        address: () => '   ',
      ));
      stored = (await customers.getById(id))!;
      expect(stored.priceLevelId, isNull);
      expect(stored.address, isNull);

      // An edit that does not touch them keeps them.
      await customers.update(stored.copyWith(
        priceLevelId: () => 4,
        address: () => 'حلب، الجميلية',
      ));
      stored = (await customers.getById(id))!;
      await customers.update(stored.copyWith(name: 'Abu Ahmad'));
      stored = (await customers.getById(id))!;
      expect(stored.name, 'Abu Ahmad');
      expect(stored.priceLevelId, 4);
      expect(stored.address, 'حلب، الجميلية');
    });

    test('a customer saved without them has neither', () async {
      final id = await customers.insert(const Customer(name: 'Samer'));
      final stored = (await customers.getById(id))!;
      expect(stored.priceLevelId, isNull);
      expect(stored.address, isNull);
    });

    test('the customer attached to a sale carries both', () async {
      await customers.insert(const Customer(
        name: 'Abu Ahmad Trading',
        phone: '0944 123 456',
        priceLevelId: 2,
        address: 'Damascus',
      ));
      final hit = (await customers.quickSearch('Abu Ahmad')).single;
      expect(hit.customer.priceLevelId, 2);
      expect(hit.customer.address, 'Damascus');
      final attached = hit.forSale;
      expect(attached.priceLevelId, 2);
      expect(attached.address, 'Damascus');
    });
  });

  group('special prices', () {
    late int customerId;
    late int sugarId;
    late int riceId;
    late int cartonPackageId;

    setUp(() async {
      customerId = await customers.insert(const Customer(name: 'Abu Ahmad'));
      final piece = await insertUnit(database.db);
      sugarId = await insertProduct(database.db, name: 'Sugar', unitId: piece);
      riceId = await insertProduct(database.db, name: 'Rice', unitId: piece);
      final carton = await units.ensureUnit('كرتونة', 'carton');
      final saved = await pricing.savePackages(sugarId, [
        ProductPackage(
          productId: sugarId,
          unitId: carton,
          factorThousandths: 12000,
        ),
      ]);
      cartonPackageId = saved.single.id!;
    });

    test('are listed by product name, the base unit before its packages',
        () async {
      expect(await pricing.customerPrices(customerId), isEmpty);
      await pricing.setCustomerPrice(
          customerId: customerId, productId: sugarId, priceMinor: 900);
      await pricing.setCustomerPrice(
        customerId: customerId,
        productId: sugarId,
        packageId: cartonPackageId,
        priceMinor: 10000,
      );
      await pricing.setCustomerPrice(
          customerId: customerId, productId: riceId, priceMinor: 700);

      final prices = await pricing.customerPrices(customerId);
      expect(
        prices.map((p) => (p.productName, p.packageId, p.priceMinor)),
        [
          ('Rice', 0, 700),
          ('Sugar', 0, 900),
          ('Sugar', cartonPackageId, 10000),
        ],
      );
      expect(prices.every((p) => p.currencyCode == 'SYP'), isTrue);
      // The unit the price is for: the package's own for a package.
      expect(prices[2].unitId, isNot(prices[1].unitId));
      expect(await pricing.customerPriceCount(customerId), 3);
    });

    test('setting one again replaces it; null removes it', () async {
      await pricing.setCustomerPrice(
          customerId: customerId, productId: sugarId, priceMinor: 900);
      await pricing.setCustomerPrice(
          customerId: customerId, productId: sugarId, priceMinor: 850);
      expect(
        (await pricing.customerPrices(customerId)).single.priceMinor,
        850,
      );

      await pricing.setCustomerPrice(
          customerId: customerId, productId: sugarId, priceMinor: null);
      expect(await pricing.customerPrices(customerId), isEmpty);
    });

    test('belong to one customer only', () async {
      final other = await customers.insert(const Customer(name: 'Samer'));
      await pricing.setCustomerPrice(
          customerId: customerId, productId: sugarId, priceMinor: 900);
      expect(await pricing.customerPrices(other), isEmpty);
      expect(await pricing.customerPriceCount(other), 0);
    });

    test('a deactivated product stays listed, marked', () async {
      await pricing.setCustomerPrice(
          customerId: customerId, productId: sugarId, priceMinor: 900);
      await database.db.update('products', {'is_active': 0},
          where: 'id = ?', whereArgs: [sugarId]);
      final price = (await pricing.customerPrices(customerId)).single;
      expect(price.productActive, isFalse);
    });
  });
}
