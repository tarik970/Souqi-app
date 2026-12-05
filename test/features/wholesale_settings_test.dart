import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/config/wholesale.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/features/debts/debtors_screen.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/pricing/price_levels_screen.dart';
import 'package:souqi/features/settings/settings_screen.dart';
import 'package:souqi/features/setup/setup_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'invoice_test_utils.dart';

/// Wholesale, section 0: the shop type in setup and in settings, the
/// "Wholesale" section of the settings with its three switches, and the
/// order of the home tiles — on the real screens over a real database.
///
/// The opt-in features are OFF unless a test switches them on, exactly as
/// in a shop that never chose anything; [FeatureGate.reset] puts that back
/// after every test.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    // A tap that lands on nothing must fail the test, not pass it vacuously.
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late AppDatabase database;

  /// Every "start the app over" the screens asked for.
  late List<AppRestartNotice?> restarts;

  setUp(() async {
    database = await openTestDb();
    restarts = [];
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

  Future<T> db<T extends Object>(
    WidgetTester tester,
    Future<T> Function() action,
  ) async {
    final result = await tester.runAsync(action);
    if (result == null) throw StateError('runAsync returned no result');
    return result;
  }

  Future<Map<String, String>> stored(WidgetTester tester) =>
      db(tester, () => SettingsRepository(database.db).getAll());

  Future<void> store(WidgetTester tester, Map<String, String> values) =>
      tester.runAsync(() => SettingsRepository(database.db).setMany(values));

  Future<List<String>> unitNames(WidgetTester tester) => db(
        tester,
        () async => [
          for (final row in await database.db.query('units', orderBy: 'id'))
            row['name_en']! as String,
        ],
      );

  Future<void> pump(WidgetTester tester, Widget home) async {
    // Tall: the whole settings list and every home tile are on screen, so a
    // finder that finds nothing means "not there", not "not scrolled to".
    // (Tall enough for the whole settings page, which grew with 1.2.0.)
    tester.view.physicalSize = const Size(1200, 12000);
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
          appRestartProvider.overrideWithValue((restartedOn, notice) async {
            expect(restartedOn, same(database));
            restarts.add(notice);
          }),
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

  Finder key(String value) => find.byKey(ValueKey(value));

  bool switchValue(WidgetTester tester, Feature feature) => tester
      .widget<SwitchListTile>(key('setting-wholesale-${feature.wire}'))
      .value;

  /// Picks [label] in the shop-type menu of the settings screen.
  Future<void> chooseShopType(WidgetTester tester, String label) async {
    await tester.tap(key('setting-shop-type-dropdown'));
    await animated(tester);
    await tester.tap(find.text(label).last);
    await animated(tester);
    expect(tester.takeException(), isNull);
  }

  /// The home tiles, in the order they are laid out.
  List<String> tiles(WidgetTester tester) => [
        for (final element in find.byWidgetPredicate((widget) {
          final key = widget.key;
          return key is ValueKey<String> && key.value.startsWith('home-nav-');
        }).evaluate())
          (element.widget.key! as ValueKey<String>)
              .value
              .substring('home-nav-'.length),
      ];

  const wholesaleSwitches = {
    SettingsKeys.wholesalePriceLevels,
    SettingsKeys.wholesalePackages,
    SettingsKeys.wholesaleA4,
  };

  group('setup', () {
    testWidgets('the shop type "Wholesale" switches everything on',
        (tester) async {
      await pump(tester, const SetupScreen());
      expect(find.text('Wholesale'), findsOneWidget);
      await tester.tap(key('setup-shop-$shopTypeWholesale'));
      await settle(tester, 4);
      await tester.tap(find.text('Start'));
      await settle(tester, 30);
      expect(tester.takeException(), isNull);

      final settings = await stored(tester);
      expect(settings[SettingsKeys.shopType], 'WHOLESALE');
      expect(settings[SettingsKeys.setupDone], '1');
      for (final switchKey in wholesaleSwitches) {
        expect(settings[switchKey], '1', reason: switchKey);
      }
      expect(settings[SettingsKeys.docFormatInvoice], 'A4');
      expect(settings[SettingsKeys.docFormatStatement], 'A4');
      expect(settings[SettingsKeys.docFormatReturn], isNull);
      expect(settings[SettingsKeys.docFormatReceipt], isNull);
      // In force at once: the home screen that follows is built with them.
      for (final feature in Feature.wholesale) {
        expect(featureOn(feature), isTrue, reason: feature.wire);
      }
      expect(await unitNames(tester), containsAll(['carton', 'pack']));
    });

    for (final (type, label) in [
      (shopTypeGrocery, 'Grocery'),
      (shopTypeCards, 'Cards & subscriptions'),
      (shopTypeBoth, 'Both'),
    ]) {
      testWidgets('the shop type $type switches nothing on', (tester) async {
        final unitsBefore = await unitNames(tester);
        await pump(tester, const SetupScreen());
        await tester.tap(find.text(label));
        await settle(tester, 4);
        await tester.tap(find.text('Start'));
        await settle(tester, 30);

        final settings = await stored(tester);
        expect(settings[SettingsKeys.shopType], type);
        expect(settings[SettingsKeys.setupDone], '1');
        for (final switchKey in wholesaleSwitches) {
          expect(settings.containsKey(switchKey), isFalse, reason: switchKey);
        }
        expect(settings.containsKey(SettingsKeys.docFormatInvoice), isFalse);
        expect(settings.containsKey(SettingsKeys.docFormatStatement), isFalse);
        for (final feature in Feature.wholesale) {
          expect(featureOn(feature), isFalse, reason: feature.wire);
        }
        expect(await unitNames(tester), unitsBefore);
      });
    }
  });

  group('settings: the shop type', () {
    testWidgets('"Wholesale" switches the three on, sets A4 for invoices and '
        'statements, adds the units and starts the app over', (tester) async {
      await store(tester, {SettingsKeys.shopType: shopTypeGrocery});
      await pump(tester, const SettingsScreen());
      for (final feature in Feature.wholesale) {
        expect(switchValue(tester, feature), isFalse, reason: feature.wire);
      }
      expect(key('setting-price-levels'), findsNothing);

      await chooseShopType(tester, 'Wholesale');

      final settings = await stored(tester);
      expect(settings[SettingsKeys.shopType], 'WHOLESALE');
      for (final switchKey in wholesaleSwitches) {
        expect(settings[switchKey], '1', reason: switchKey);
      }
      expect(settings[SettingsKeys.docFormatInvoice], 'A4');
      expect(settings[SettingsKeys.docFormatStatement], 'A4');
      for (final feature in Feature.wholesale) {
        expect(featureOn(feature), isTrue, reason: feature.wire);
        expect(switchValue(tester, feature), isTrue, reason: feature.wire);
      }
      expect(await unitNames(tester), containsAll(['carton', 'pack']));
      expect(restarts, [null], reason: 'the app starts over, once');
      // With price levels on, the way to their settings is there.
      expect(key('setting-price-levels'), findsOneWidget);
    });

    testWidgets('another type afterwards changes the type and nothing else',
        (tester) async {
      await store(tester, {SettingsKeys.shopType: shopTypeGrocery});
      await pump(tester, const SettingsScreen());
      await chooseShopType(tester, 'Wholesale');
      final unitsAfter = await unitNames(tester);
      restarts.clear();

      await chooseShopType(tester, 'Grocery');

      final settings = await stored(tester);
      expect(settings[SettingsKeys.shopType], 'GROCERY');
      // Nothing is switched off and nothing is deleted.
      for (final switchKey in wholesaleSwitches) {
        expect(settings[switchKey], '1', reason: switchKey);
      }
      expect(settings[SettingsKeys.docFormatInvoice], 'A4');
      for (final feature in Feature.wholesale) {
        expect(featureOn(feature), isTrue, reason: feature.wire);
        expect(switchValue(tester, feature), isTrue, reason: feature.wire);
      }
      expect(await unitNames(tester), unitsAfter);
      expect(restarts, isEmpty);
    });

    testWidgets('choosing "Wholesale" again does not undo what the shop '
        'switched off since', (tester) async {
      await store(tester, {
        SettingsKeys.shopType: shopTypeWholesale,
        SettingsKeys.wholesalePriceLevels: '1',
        SettingsKeys.wholesalePackages: '0',
        SettingsKeys.wholesaleA4: '0',
      });
      await tester.runAsync(
        () => loadFeatureSwitches(SettingsRepository(database.db)),
      );
      await pump(tester, const SettingsScreen());
      await chooseShopType(tester, 'Wholesale');

      final settings = await stored(tester);
      expect(settings[SettingsKeys.wholesalePackages], '0');
      expect(settings[SettingsKeys.wholesaleA4], '0');
      expect(featureOn(Feature.packages), isFalse);
      expect(restarts, isEmpty);
    });
  });

  group('settings: the "Wholesale" section', () {
    testWidgets('one switch stores its setting, takes effect and starts the '
        'app over', (tester) async {
      await pump(tester, const SettingsScreen());
      expect(key('setting-wholesale-section'), findsOneWidget);
      expect(featureOn(Feature.a4), isFalse);

      await tester.tap(key('setting-wholesale-a4'));
      await settle(tester, 30);
      expect(tester.takeException(), isNull);

      var settings = await stored(tester);
      expect(settings[SettingsKeys.wholesaleA4], '1');
      expect(featureOn(Feature.a4), isTrue);
      expect(switchValue(tester, Feature.a4), isTrue);
      // The other two were not touched.
      expect(featureOn(Feature.priceLevels), isFalse);
      expect(featureOn(Feature.packages), isFalse);
      expect(switchValue(tester, Feature.priceLevels), isFalse);
      // A switch alone does not choose a document format.
      expect(settings.containsKey(SettingsKeys.docFormatInvoice), isFalse);
      expect(restarts, [null]);

      await tester.tap(key('setting-wholesale-a4'));
      await settle(tester, 30);
      settings = await stored(tester);
      expect(settings[SettingsKeys.wholesaleA4], '0');
      expect(featureOn(Feature.a4), isFalse);
      expect(switchValue(tester, Feature.a4), isFalse);
      expect(restarts, [null, null]);
    });

    testWidgets('turning Packages on adds the carton and pack units, once',
        (tester) async {
      final before = await unitNames(tester);
      await pump(tester, const SettingsScreen());

      await tester.tap(key('setting-wholesale-packages'));
      await settle(tester, 30);
      expect(featureOn(Feature.packages), isTrue);
      expect(await unitNames(tester), [...before, 'carton', 'pack']);

      // Off keeps them (products may use them); on again adds no second set.
      await tester.tap(key('setting-wholesale-packages'));
      await settle(tester, 30);
      expect(featureOn(Feature.packages), isFalse);
      await tester.tap(key('setting-wholesale-packages'));
      await settle(tester, 30);
      expect(featureOn(Feature.packages), isTrue);
      expect(await unitNames(tester), [...before, 'carton', 'pack']);
    });

    testWidgets('the price level settings are offered only while price levels '
        'are on', (tester) async {
      await pump(tester, const SettingsScreen());
      expect(key('setting-price-levels'), findsNothing);

      await tester.tap(key('setting-wholesale-priceLevels'));
      await settle(tester, 30);
      expect(featureOn(Feature.priceLevels), isTrue);
      expect(key('setting-price-levels'), findsOneWidget);

      await tester.tap(key('setting-price-levels'));
      await animated(tester);
      expect(find.byType(PriceLevelsScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a switch is not offered without its license bit',
        (tester) async {
      // First: with the whole license, all three are there.
      await pump(tester, const SettingsScreen());
      for (final feature in Feature.wholesale) {
        expect(key('setting-wholesale-${feature.wire}'), findsOneWidget);
      }

      FeatureGate.applyWithout([Feature.packages]);
      await pump(tester, const SettingsScreen());
      expect(key('setting-wholesale-section'), findsOneWidget);
      expect(key('setting-wholesale-priceLevels'), findsOneWidget);
      expect(key('setting-wholesale-a4'), findsOneWidget);
      expect(key('setting-wholesale-packages'), findsNothing);

      FeatureGate.applyWithout([Feature.priceLevels, Feature.a4]);
      await pump(tester, const SettingsScreen());
      expect(key('setting-wholesale-packages'), findsOneWidget);
      expect(key('setting-wholesale-priceLevels'), findsNothing);
      expect(key('setting-wholesale-a4'), findsNothing);
    });

    testWidgets('a license with none of the three shows no section at all, '
        'whatever is stored', (tester) async {
      await store(tester, {
        SettingsKeys.shopType: shopTypeWholesale,
        for (final switchKey in wholesaleSwitches) switchKey: '1',
      });
      await tester.runAsync(
        () => loadFeatureSwitches(SettingsRepository(database.db)),
      );
      // Proof that the finders match: with the license, everything is there.
      await pump(tester, const SettingsScreen());
      expect(key('setting-wholesale-section'), findsOneWidget);
      expect(find.text('Price levels'), findsOneWidget);
      expect(key('setting-price-levels'), findsOneWidget);

      FeatureGate.applyWithout(Feature.wholesale);
      await pump(tester, const SettingsScreen());
      expect(key('setting-wholesale-section'), findsNothing);
      expect(find.text('Price levels'), findsNothing);
      expect(find.text('Packages'), findsNothing);
      expect(find.text('A4 documents'), findsNothing);
      expect(key('setting-price-levels'), findsNothing);
      for (final feature in Feature.wholesale) {
        expect(featureOn(feature), isFalse, reason: feature.wire);
        expect(key('setting-wholesale-${feature.wire}'), findsNothing);
      }
      // The rest of the page is what it always was.
      expect(find.text('Units'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('home', () {
    /// One customer with an overdue account, and a card product: the two
    /// things a grocer's (and a wholesaler's) extra tiles wait for.
    Future<void> seedDueAccount(WidgetTester tester) => db(tester, () async {
          final customers = CustomerRepository(database.db);
          final id = await customers.insert(const Customer(name: 'Ahmad'));
          await customers.insertAccount(CustomerAccount(
            customerId: id,
            accountNumber: '0011',
            provider: 'MTN',
            nextDueAt: DateTime(2020),
          ));
          return true;
        });

    testWidgets('a wholesale shop: Sale, Customers, Debts, Products, Archive, '
        'Statistics, Settings', (tester) async {
      await store(tester, {SettingsKeys.shopType: shopTypeWholesale});
      await pump(tester, const HomeScreen());
      expect(tiles(tester), [
        'sale',
        'customers',
        'debts',
        'products',
        'archive',
        'stats',
        'settings',
      ]);
      // No renewals card: a wholesaler is not a subscriptions shop.
      expect(key('home-due'), findsNothing);
      expect(
        find.descendant(of: key('home-nav-debts'), matching: find.text('Debts')),
        findsOneWidget,
      );

      // The Debts tile opens the debtors list.
      await tester.tap(key('home-nav-debts'));
      await animated(tester);
      expect(find.byType(DebtorsScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a wholesale shop gets the renewal tile once something is due',
        (tester) async {
      await seedDueAccount(tester);
      await store(tester, {SettingsKeys.shopType: shopTypeWholesale});
      await pump(tester, const HomeScreen());
      expect(tiles(tester), [
        'sale',
        'customers',
        'debts',
        'products',
        'due',
        'archive',
        'stats',
        'settings',
      ]);
    });

    testWidgets('each tile only while its feature is on', (tester) async {
      await store(tester, {SettingsKeys.shopType: shopTypeWholesale});
      FeatureGate.applyWithout([Feature.debt, Feature.dailyReport]);
      await pump(tester, const HomeScreen());
      expect(tiles(tester),
          ['sale', 'customers', 'products', 'archive', 'stats', 'settings']);

      FeatureGate.applyWithout([
        Feature.customers,
        Feature.accounts,
        Feature.debt,
        Feature.dailyReport,
      ]);
      await pump(tester, const HomeScreen());
      expect(tiles(tester), ['sale', 'products', 'archive', 'stats', 'settings']);
    });

    testWidgets('the other shop types keep their order, with no Debts tile',
        (tester) async {
      await seedDueAccount(tester);
      const orders = {
        shopTypeGrocery: [
          'sale',
          'products',
          'customers',
          'due',
          'archive',
          'stats',
          'settings',
        ],
        shopTypeBoth: [
          'sale',
          'products',
          'customers',
          'due',
          'cards',
          'archive',
          'stats',
          'settings',
        ],
        shopTypeCards: [
          'sale',
          'due',
          'customers',
          'cards',
          'products',
          'archive',
          'stats',
          'settings',
        ],
      };
      for (final MapEntry(key: type, value: order) in orders.entries) {
        await store(tester, {SettingsKeys.shopType: type});
        // The wholesale features on or off makes no difference to the home.
        for (final on in [false, true]) {
          FeatureGate.applySwitches(on ? Feature.wholesale : const []);
          await pump(tester, const HomeScreen());
          expect(tiles(tester), order, reason: '$type, wholesale on: $on');
          expect(key('home-nav-debts'), findsNothing, reason: type);
        }
      }
    });

    testWidgets('a grocery shop with nothing due has its six tiles',
        (tester) async {
      await pump(tester, const HomeScreen());
      expect(tiles(tester),
          ['sale', 'products', 'customers', 'archive', 'stats', 'settings']);
    });
  });
}
