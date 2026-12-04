import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/unit_repository.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/features/customers/customer_detail_screen.dart';
import 'package:souqi/features/customers/customer_form_screen.dart';
import 'package:souqi/features/customers/special_prices_screen.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/products/product_picker_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'invoice_test_utils.dart';

/// Wholesale, the customer side, on the real screens over a real database:
/// the customer's default price level and address (the form and the page)
/// and the "Special prices" page — add, edit, remove, the PIN and the audit
/// log — and that none of it shows while the features are off.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    // A tap that lands on nothing must fail the test, not pass it vacuously.
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late AppDatabase database;
  late CustomerRepository customers;
  late PricingRepository pricing;

  // The fixture: one customer, two products (Sugar has a carton of 12).
  late int customerId;
  late int sugarId;
  late int oilId; // priced in USD
  late int cartonPackageId;

  /// What the customer form popped with, when it was opened from [host].
  SaleCustomer? created;

  setUp(() async {
    database = await openTestDb();
    customers = CustomerRepository(database.db);
    pricing = PricingRepository(database.db);
    created = null;
    customerId = await customers
        .insert(const Customer(name: 'Abu Ahmad', phone: '0944 123 456'));
    final kg = await insertUnit(database.db);
    sugarId = await insertProduct(database.db, name: 'Sugar', unitId: kg);
    oilId = await insertProduct(
      database.db,
      name: 'Olive oil',
      unitId: kg,
      currency: 'USD',
    );
    final carton =
        await UnitRepository(database.db).ensureUnit('كرتونة', 'carton');
    cartonPackageId = (await pricing.savePackages(sugarId, [
      ProductPackage(
        productId: sugarId,
        unitId: carton,
        factorThousandths: 12000,
      ),
    ]))
        .single
        .id!;
  });
  tearDown(() async {
    FeatureGate.reset();
    await database.close();
  });

  Future<void> settle(WidgetTester tester, [int rounds = 12]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    await tester.pump();
  }

  /// Long enough for a page, a menu or a dialog to finish sliding in or out.
  Future<void> animated(WidgetTester tester) async {
    await settle(tester, 28);
    for (var i = 0; i < 20 && tester.binding.transientCallbackCount > 0; i++) {
      await settle(tester, 4);
    }
  }

  /// Pumps frames, letting real async work run, until [done] holds.
  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 1500 && !done(); i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(done(), isTrue, reason: 'timed out waiting');
    await settle(tester, 3);
  }

  Future<T> db<T extends Object>(
    WidgetTester tester,
    Future<T> Function() action,
  ) async {
    final result = await tester.runAsync(action);
    if (result == null) throw StateError('runAsync returned no result');
    return result;
  }

  Future<void> pump(WidgetTester tester, Widget home) async {
    // Tall: every field of the form and every row of the page is on screen,
    // so a finder that finds nothing means "not there".
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          databaseProvider.overrideWithValue(database),
          appLocaleProvider
              .overrideWith(() => AppLocaleNotifier(const Locale('en'))),
          nativeBridgeProvider.overrideWithValue(FakeNativeBridge()),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: home,
        ),
      ),
    );
    await settle(tester);
    expect(tester.takeException(), isNull);
  }

  /// A page with one button that opens the customer form — a form that
  /// saves pops itself, so it cannot be the first page.
  Widget host([Customer? customer]) => Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                created = await Navigator.of(context).push<SaleCustomer>(
                  MaterialPageRoute(
                    builder: (_) => CustomerFormScreen(customer: customer),
                  ),
                );
              },
              child: const Text('open form'),
            ),
          ),
        ),
      );

  Future<void> openForm(WidgetTester tester, [Customer? customer]) async {
    await pump(tester, host(customer));
    await tester.tap(find.text('open form'));
    await animated(tester);
    expect(find.byType(CustomerFormScreen), findsOneWidget);
  }

  Future<void> saveForm(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('customer-save')));
    await until(
      tester,
      () => find.byType(CustomerFormScreen).evaluate().isEmpty,
    );
    expect(tester.takeException(), isNull);
  }

  Finder key(String value) => find.byKey(ValueKey(value));
  final levelField = key('customer-level-field');
  final addressField = key('customer-address-field');

  Future<void> chooseLevel(WidgetTester tester, String label) async {
    await tester.tap(levelField);
    await animated(tester);
    await tester.tap(find.text(label).last);
    await animated(tester);
  }

  Future<Customer> customer(WidgetTester tester, [int? id]) => db(
        tester,
        () async => (await customers.getById(id ?? customerId))!,
      );

  Future<void> setLevelAndAddress(
    WidgetTester tester, {
    int? level,
    String? address,
  }) =>
      db(tester, () async {
        final current = (await customers.getById(customerId))!;
        await customers.update(current.copyWith(
          priceLevelId: () => level,
          address: () => address,
        ));
        return true;
      });

  Future<List<Map<String, Object?>>> priceRows(WidgetTester tester) => db(
        tester,
        () => database.db.query(
          'customer_prices',
          columns: ['customer_id', 'product_id', 'package_id', 'price_minor'],
          orderBy: 'product_id, package_id',
        ),
      );

  Future<List<Map<String, Object?>>> audit(WidgetTester tester) =>
      db(tester, () => database.db.query('audit_log', orderBy: 'id'));

  Map<String, Object?> detailsOf(Map<String, Object?> row) =>
      jsonDecode(row['details']! as String) as Map<String, Object?>;

  Future<void> setPrice(
    WidgetTester tester,
    int productId,
    int priceMinor, {
    int packageId = 0,
  }) =>
      db(tester, () async {
        await pricing.setCustomerPrice(
          customerId: customerId,
          productId: productId,
          packageId: packageId,
          priceMinor: priceMinor,
        );
        return true;
      });

  // ---- The customer form ---------------------------------------------------

  group('the customer form', () {
    testWidgets('a new customer gets a price level and an address',
        (tester) async {
      FeatureGate.switchOn([Feature.priceLevels, Feature.a4]);
      await openForm(tester);
      // Retail until someone says otherwise.
      expect(
        find.descendant(of: levelField, matching: find.text('Retail')),
        findsOneWidget,
      );

      await tester.enterText(key('customer-name-field'), 'Samer Trading');
      await chooseLevel(tester, 'Wholesale');
      await tester.enterText(addressField, 'Damascus, Al-Hamidiyah, shop 12');
      await saveForm(tester);

      final id = created!.customerId;
      final stored = await customer(tester, id);
      expect(stored.name, 'Samer Trading');
      expect(stored.priceLevelId, 2);
      expect(stored.address, 'Damascus, Al-Hamidiyah, shop 12');
      // What the sale screen's picker attaches straight away.
      expect(created!.priceLevelId, 2);
      expect(created!.address, 'Damascus, Al-Hamidiyah, shop 12');
    });

    testWidgets('only the active levels are offered', (tester) async {
      FeatureGate.switchOn([Feature.priceLevels]);
      await openForm(tester);
      await tester.tap(levelField);
      await animated(tester);
      // The menu: Retail and Wholesale (the two active slots), nothing else.
      expect(find.text('Wholesale'), findsOneWidget);
      expect(find.text('Half wholesale'), findsNothing);
      expect(find.text('Distributor'), findsNothing);
      expect(find.textContaining('not in use'), findsNothing);
      await tester.tap(find.text('Wholesale').last);
      await animated(tester);
    });

    testWidgets('an edit shows the level and the address, and "Retail" and an '
        'empty address clear them', (tester) async {
      FeatureGate.switchOn([Feature.priceLevels, Feature.a4]);
      await setLevelAndAddress(tester, level: 2, address: 'حلب، الجميلية');
      await openForm(tester, await customer(tester));
      expect(
        find.descendant(of: levelField, matching: find.text('Wholesale')),
        findsOneWidget,
      );
      expect(
        tester.widget<TextFormField>(addressField).controller!.text,
        'حلب، الجميلية',
      );

      await chooseLevel(tester, 'Retail');
      await tester.enterText(addressField, '  ');
      await saveForm(tester);

      final stored = await customer(tester);
      expect(stored.priceLevelId, isNull, reason: 'Retail is "no level"');
      expect(stored.address, isNull);
      expect(stored.name, 'Abu Ahmad');
      expect(stored.phone, '0944 123 456');
    });

    testWidgets('a customer on a level that was deactivated keeps it until '
        'another is chosen', (tester) async {
      FeatureGate.switchOn([Feature.priceLevels]);
      // Slot 3, "Half wholesale", is not in use.
      await setLevelAndAddress(tester, level: 3);
      await openForm(tester, await customer(tester));
      expect(
        find.descendant(
          of: levelField,
          matching: find.text('Half wholesale (not in use)'),
        ),
        findsOneWidget,
      );
      // Saved untouched: still theirs.
      await tester.enterText(key('customer-name-field'), 'Abu Ahmad Co');
      await saveForm(tester);
      var stored = await customer(tester);
      expect(stored.name, 'Abu Ahmad Co');
      expect(stored.priceLevelId, 3);

      // Another level chosen: the deactivated one is gone from the menu the
      // next time.
      await openForm(tester, stored);
      await chooseLevel(tester, 'Wholesale');
      await saveForm(tester);
      stored = await customer(tester);
      expect(stored.priceLevelId, 2);
      await openForm(tester, stored);
      await tester.tap(levelField);
      await animated(tester);
      expect(find.textContaining('not in use'), findsNothing);
      await tester.tap(find.text('Retail').last);
      await animated(tester);
    });

    testWidgets('each field only with its own feature', (tester) async {
      FeatureGate.switchOn([Feature.priceLevels]);
      await openForm(tester);
      expect(levelField, findsOneWidget);
      expect(addressField, findsNothing);

      FeatureGate.reset();
      FeatureGate.switchOn([Feature.a4]);
      await openForm(tester);
      expect(levelField, findsNothing);
      expect(addressField, findsOneWidget);

      // A license without the feature: the shop's switch alone is not enough.
      FeatureGate.reset();
      FeatureGate.switchOn(Feature.wholesale);
      FeatureGate.applyWithout([Feature.priceLevels, Feature.a4]);
      await openForm(tester);
      expect(levelField, findsNothing);
      expect(addressField, findsNothing);
    });

    testWidgets('with the features off the form is what it always was, and a '
        'save keeps what is stored', (tester) async {
      await setLevelAndAddress(tester, level: 2, address: 'Damascus');
      // Proof that the finders match: both fields are there with them on.
      FeatureGate.switchOn([Feature.priceLevels, Feature.a4]);
      await openForm(tester, await customer(tester));
      expect(levelField, findsOneWidget);
      expect(addressField, findsOneWidget);
      expect(find.text('Price level'), findsOneWidget);
      expect(find.text('Address'), findsOneWidget);

      FeatureGate.reset();
      await openForm(tester, await customer(tester));
      expect(levelField, findsNothing);
      expect(addressField, findsNothing);
      expect(find.text('Price level'), findsNothing);
      expect(find.text('Address'), findsNothing);
      expect(find.text('Printed on A4 documents'), findsNothing);

      await tester.enterText(key('customer-name-field'), 'Abu Ahmad Hasan');
      await saveForm(tester);
      final stored = await customer(tester);
      expect(stored.name, 'Abu Ahmad Hasan');
      expect(stored.priceLevelId, 2, reason: 'not wiped by a form without it');
      expect(stored.address, 'Damascus');

      // And a customer added with them off has neither.
      await openForm(tester);
      await tester.enterText(key('customer-name-field'), 'Samer');
      await saveForm(tester);
      final added = await customer(tester, created!.customerId);
      expect(added.priceLevelId, isNull);
      expect(added.address, isNull);
      expect(created!.priceLevelId, isNull);
      expect(created!.address, isNull);
    });
  });

  // ---- The customer page ---------------------------------------------------

  group('the customer page', () {
    final levelLine = key('customer-level');
    final addressLine = key('customer-address');
    final pricesTile = key('customer-special-prices');

    testWidgets('shows the level, the address and the special prices',
        (tester) async {
      FeatureGate.switchOn([Feature.priceLevels, Feature.a4]);
      await setLevelAndAddress(tester, level: 2, address: 'Damascus, shop 12');
      await setPrice(tester, sugarId, 900);
      await pump(tester, CustomerDetailScreen(customerId: customerId));

      expect(
        tester.widget<Text>(levelLine).data,
        'Price level: Wholesale',
      );
      expect(tester.widget<Text>(addressLine).data, 'Damascus, shop 12');
      expect(
        find.descendant(
          of: pricesTile,
          matching: find.text('Products with a special price: 1'),
        ),
        findsOneWidget,
      );

      await tester.tap(pricesTile);
      await animated(tester);
      expect(find.byType(SpecialPricesScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a customer without a level is on Retail, with no prices yet',
        (tester) async {
      FeatureGate.switchOn([Feature.priceLevels]);
      await pump(tester, CustomerDetailScreen(customerId: customerId));
      expect(tester.widget<Text>(levelLine).data, 'Price level: Retail');
      expect(
        find.descendant(
          of: pricesTile,
          matching: find.text('No special prices'),
        ),
        findsOneWidget,
      );
      // The address belongs to A4, which is off.
      expect(addressLine, findsNothing);
    });

    testWidgets('with the features off the page shows nothing new',
        (tester) async {
      await setLevelAndAddress(tester, level: 2, address: 'Damascus, shop 12');
      await setPrice(tester, sugarId, 900);
      // Proof that the finders match.
      FeatureGate.switchOn([Feature.priceLevels, Feature.a4]);
      await pump(tester, CustomerDetailScreen(customerId: customerId));
      expect(levelLine, findsOneWidget);
      expect(addressLine, findsOneWidget);
      expect(pricesTile, findsOneWidget);
      expect(find.text('Special prices'), findsOneWidget);

      FeatureGate.reset();
      await pump(tester, CustomerDetailScreen(customerId: customerId));
      expect(levelLine, findsNothing);
      expect(addressLine, findsNothing);
      expect(pricesTile, findsNothing);
      expect(find.text('Special prices'), findsNothing);
      expect(find.textContaining('Price level'), findsNothing);
      expect(find.text('Damascus, shop 12'), findsNothing);
      // The page itself is there.
      expect(key('customer-phone'), findsOneWidget);
    });
  });

  // ---- Special prices ------------------------------------------------------

  group('special prices', () {
    final addButton = key('special-price-add');
    final dialog = key('special-price-dialog');
    final priceField = key('special-price-field');
    final saveButton = key('special-price-save');
    final unitField = key('special-price-unit-field');
    Finder row(int productId, [int packageId = 0]) =>
        key('special-price-$productId-$packageId');

    Future<void> openPage(WidgetTester tester) async {
      await pump(tester, SpecialPricesScreen(customerId: customerId));
      expect(find.byType(SpecialPricesScreen), findsOneWidget);
    }

    /// "Add special price" → the product picker → [productId] → the dialog.
    Future<void> pick(WidgetTester tester, int productId) async {
      await tester.tap(addButton);
      await animated(tester);
      expect(find.byType(ProductPickerScreen), findsOneWidget);
      await tester.tap(key('product-picker-$productId'));
      await until(tester, () => dialog.evaluate().isNotEmpty);
      await animated(tester);
    }

    Future<void> saveDialog(WidgetTester tester) async {
      await tester.tap(saveButton);
      await until(tester, () => dialog.evaluate().isEmpty);
      await animated(tester);
      expect(tester.takeException(), isNull);
    }

    Future<void> enterPin(WidgetTester tester, String pin) async {
      await until(
        tester,
        () => key('pin-entry-dialog').evaluate().isNotEmpty,
      );
      await animated(tester);
      await tester.enterText(key('pin-entry-field'), pin);
      await tester.tap(key('pin-entry-ok'));
      await until(
        tester,
        () => key('pin-entry-dialog').evaluate().isEmpty,
      );
      await animated(tester);
    }

    testWidgets('the page says which price wins, and is empty at first',
        (tester) async {
      FeatureGate.switchOn([Feature.priceLevels]);
      await openPage(tester);
      expect(
        tester.widget<Text>(key('special-prices-precedence')).data,
        "The special price comes first, then the customer's price level, "
        'then Retail.',
      );
      expect(key('special-prices-empty'), findsOneWidget);
      expect(find.textContaining('Abu Ahmad'), findsOneWidget);
    });

    testWidgets('add: product, price, saved and logged', (tester) async {
      FeatureGate.switchOn([Feature.priceLevels]);
      await openPage(tester);
      await pick(tester, sugarId);
      // Packages are off: the base unit and nothing to choose.
      expect(unitField, findsNothing);
      expect(tester.widget<Text>(key('special-price-unit')).data, 'kg');
      expect(find.descendant(of: dialog, matching: find.text('Sugar')),
          findsOneWidget);

      await tester.enterText(priceField, '850');
      await saveDialog(tester);

      expect(await priceRows(tester), [
        {
          'customer_id': customerId,
          'product_id': sugarId,
          'package_id': 0,
          'price_minor': 850,
        },
      ]);
      expect(row(sugarId), findsOneWidget);
      expect(
        find.descendant(of: row(sugarId), matching: find.text('Sugar')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: row(sugarId),
          matching: find.textContaining('850'),
        ),
        findsOneWidget,
      );
      expect(key('special-prices-empty'), findsNothing);

      final log = (await audit(tester)).single;
      expect(log['action'], 'CUSTOMER_PRICE_SET');
      expect(log['product_id'], sugarId);
      expect(log['product_name'], 'Sugar');
      expect(log['entity_type'], 'customer');
      expect(log['entity_id'], customerId);
      expect(detailsOf(log), {
        'customer': 'Abu Ahmad',
        'price': 850,
        'currency': 'SYP',
      });
    });

    testWidgets('the price is in the product\'s own currency', (tester) async {
      FeatureGate.switchOn([Feature.priceLevels]);
      await openPage(tester);
      await pick(tester, oilId);
      await tester.enterText(priceField, '12.5');
      await saveDialog(tester);

      expect((await priceRows(tester)).single['price_minor'], 1250);
      expect(
        find.descendant(
          of: row(oilId),
          matching: find.textContaining('12.50'),
        ),
        findsOneWidget,
      );
      expect(detailsOf((await audit(tester)).single)['currency'], 'USD');
    });

    testWidgets('with packages on, a price can be for one of the product\'s '
        'packages', (tester) async {
      FeatureGate.switchOn([Feature.priceLevels, Feature.packages]);
      await openPage(tester);
      await pick(tester, sugarId);
      expect(unitField, findsOneWidget);

      await tester.tap(unitField);
      await animated(tester);
      await tester.tap(find.text('carton × 12').last);
      await animated(tester);
      await tester.enterText(priceField, '10000');
      await saveDialog(tester);

      expect(await priceRows(tester), [
        {
          'customer_id': customerId,
          'product_id': sugarId,
          'package_id': cartonPackageId,
          'price_minor': 10000,
        },
      ]);
      expect(row(sugarId, cartonPackageId), findsOneWidget);
      expect(
        find.descendant(
          of: row(sugarId, cartonPackageId),
          matching: find.textContaining('carton'),
        ),
        findsOneWidget,
      );
      expect(
        detailsOf((await audit(tester)).single)['package_id'],
        cartonPackageId,
      );

      // The base unit of the same product is another price beside it; the
      // dialog starts empty for it and shows the carton's when asked.
      await pick(tester, sugarId);
      expect(tester.widget<TextFormField>(priceField).controller!.text, '');
      await tester.tap(unitField);
      await animated(tester);
      await tester.tap(find.text('carton × 12').last);
      await animated(tester);
      expect(
        tester.widget<TextFormField>(priceField).controller!.text,
        '10000',
      );
      await tester.tap(unitField);
      await animated(tester);
      await tester.tap(find.text('kg').last);
      await animated(tester);
      await tester.enterText(priceField, '900');
      await saveDialog(tester);

      expect(
        (await priceRows(tester)).map((r) => (r['package_id'], r['price_minor'])),
        [(0, 900), (cartonPackageId, 10000)],
      );
      expect(row(sugarId), findsOneWidget);
      expect(row(sugarId, cartonPackageId), findsOneWidget);
    });

    testWidgets('a product without packages has no unit to choose',
        (tester) async {
      FeatureGate.switchOn([Feature.priceLevels, Feature.packages]);
      await openPage(tester);
      await pick(tester, oilId);
      expect(unitField, findsNothing);
      expect(key('special-price-unit'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await animated(tester);
      expect(await priceRows(tester), isEmpty);
      expect(await audit(tester), isEmpty);
    });

    testWidgets('edit: the row opens on its price; the change is logged with '
        'the old one', (tester) async {
      FeatureGate.switchOn([Feature.priceLevels]);
      await setPrice(tester, sugarId, 900);
      await openPage(tester);

      await tester.tap(row(sugarId));
      await until(tester, () => dialog.evaluate().isNotEmpty);
      await animated(tester);
      expect(tester.widget<TextFormField>(priceField).controller!.text, '900');
      await tester.enterText(priceField, '٨٥٠'); // Arabic-Indic digits
      await saveDialog(tester);

      expect((await priceRows(tester)).single['price_minor'], 850);
      final log = (await audit(tester)).single;
      expect(log['action'], 'CUSTOMER_PRICE_SET');
      expect(detailsOf(log), {
        'customer': 'Abu Ahmad',
        'price': 850,
        'old_price': 900,
        'currency': 'SYP',
      });
    });

    testWidgets('a price that is not a price is refused in the dialog',
        (tester) async {
      FeatureGate.switchOn([Feature.priceLevels]);
      await openPage(tester);
      await pick(tester, sugarId);

      await tester.tap(saveButton);
      await settle(tester);
      expect(find.text('This field is required'), findsOneWidget);
      for (final typed in ['abc', '0', '12.5']) {
        // SYP has no decimals: 12.5 is not an amount in it.
        await tester.enterText(priceField, typed);
        await tester.tap(saveButton);
        await settle(tester);
        expect(find.text('Invalid number'), findsOneWidget, reason: typed);
        expect(dialog, findsOneWidget, reason: typed);
      }
      await tester.tap(find.text('Cancel'));
      await animated(tester);
      expect(await priceRows(tester), isEmpty);
      expect(await audit(tester), isEmpty);
    });

    testWidgets('remove: asked first, then gone and logged', (tester) async {
      FeatureGate.switchOn([Feature.priceLevels]);
      await setPrice(tester, sugarId, 900);
      await setPrice(tester, oilId, 1250);
      await openPage(tester);
      final remove = key('special-price-remove-$sugarId-0');
      final confirm = key('special-price-remove-dialog');

      // Cancel: nothing happens.
      await tester.tap(remove);
      await animated(tester);
      expect(confirm, findsOneWidget);
      expect(find.textContaining('«Sugar»'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await animated(tester);
      expect(await priceRows(tester), hasLength(2));
      expect(await audit(tester), isEmpty);

      await tester.tap(remove);
      await animated(tester);
      await tester.tap(key('special-price-remove-confirm'));
      await until(tester, () => row(sugarId).evaluate().isEmpty);
      expect(tester.takeException(), isNull);

      expect(
        (await priceRows(tester)).map((r) => r['product_id']),
        [oilId],
      );
      expect(row(oilId), findsOneWidget);
      final log = (await audit(tester)).single;
      expect(log['action'], 'CUSTOMER_PRICE_REMOVE');
      expect(log['product_name'], 'Sugar');
      expect(detailsOf(log), {
        'customer': 'Abu Ahmad',
        'old_price': 900,
        'currency': 'SYP',
      });
    });

    testWidgets('with a PIN set, every change asks for it', (tester) async {
      FeatureGate.switchOn([Feature.priceLevels]);
      await tester.runAsync(
        () => PinRepository(SettingsRepository(database.db)).set('2580'),
      );
      await setPrice(tester, sugarId, 900);
      await openPage(tester);
      final pinDialog = key('pin-entry-dialog');

      // Edit, then walk away from the PIN: nothing is changed or logged.
      await tester.tap(row(sugarId));
      await until(tester, () => dialog.evaluate().isNotEmpty);
      await animated(tester);
      await tester.enterText(priceField, '850');
      await tester.tap(saveButton);
      await until(tester, () => pinDialog.evaluate().isNotEmpty);
      await animated(tester);
      expect(
        find.text("Changing a customer's special prices"),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await animated(tester);
      expect(pinDialog, findsNothing);
      expect((await priceRows(tester)).single['price_minor'], 900);
      expect(await audit(tester), isEmpty);

      // With the PIN: changed.
      await tester.tap(row(sugarId));
      await until(tester, () => dialog.evaluate().isNotEmpty);
      await animated(tester);
      await tester.enterText(priceField, '850');
      await tester.tap(saveButton);
      await enterPin(tester, '2580');
      await until(
        tester,
        () => find
            .descendant(
              of: row(sugarId),
              matching: find.textContaining('850'),
            )
            .evaluate()
            .isNotEmpty,
      );
      expect((await priceRows(tester)).single['price_minor'], 850);

      // Add asks too.
      await pick(tester, oilId);
      await tester.enterText(priceField, '3');
      await tester.tap(saveButton);
      await enterPin(tester, '2580');
      await until(tester, () => row(oilId).evaluate().isNotEmpty);

      // And remove: after the question, the PIN.
      await tester.tap(key('special-price-remove-$sugarId-0'));
      await animated(tester);
      await tester.tap(key('special-price-remove-confirm'));
      await until(tester, () => pinDialog.evaluate().isNotEmpty);
      await animated(tester);
      await tester.binding.handlePopRoute();
      await animated(tester);
      expect(await priceRows(tester), hasLength(2), reason: 'no PIN, no change');

      await tester.tap(key('special-price-remove-$sugarId-0'));
      await animated(tester);
      await tester.tap(key('special-price-remove-confirm'));
      await enterPin(tester, '2580');
      await until(tester, () => row(sugarId).evaluate().isEmpty);

      expect(
        (await priceRows(tester)).map((r) => (r['product_id'], r['price_minor'])),
        [(oilId, 300)],
      );
      expect(
        (await audit(tester)).map((r) => r['action']),
        ['CUSTOMER_PRICE_SET', 'CUSTOMER_PRICE_SET', 'CUSTOMER_PRICE_REMOVE'],
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a deactivated product stays listed, marked',
        (tester) async {
      FeatureGate.switchOn([Feature.priceLevels]);
      await setPrice(tester, sugarId, 900);
      await tester.runAsync(() => database.db.update(
            'products',
            {'is_active': 0},
            where: 'id = ?',
            whereArgs: [sugarId],
          ));
      await openPage(tester);
      expect(
        find.descendant(
          of: row(sugarId),
          matching: find.textContaining('Inactive'),
        ),
        findsOneWidget,
      );
    });
  });
}
