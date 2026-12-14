import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/unit_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/features/products/product_form_screen.dart';
import 'package:souqi/features/users/authorize.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'catalog_test_kit.dart' show reachAndTap;
import 'hub_only_test_kit.dart';
import 'users/users_test_kit.dart' show seedOwner, seedUser;

/// USERS, ROLES AND PINS ON A CLIENT, ON SCREEN (app 1.4.1): a product and
/// its price are a client's work now, and WHO may is decided by the same
/// permission as on the main device — a user without it is asked for a
/// manager BEFORE anything is saved (never a refusal out of the database,
/// never "changed on the main device only"), and the PIN the main device
/// gave a manager allows it on this device.
///
/// That the users, their roles and their PINs arrive on a client at all is
/// in `test/sync/sync_users_on_client_test.dart`.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late AppDatabase database;
  late AppUser owner;
  late AppUser manager;
  late AppUser cashier;

  setUp(() async => database = await openTestDb());

  tearDown(() async {
    DeviceGate.reset();
    FeatureGate.reset();
    await database.close();
  });

  Database db() => database.db;

  /// What the DATABASE says this device is (the screens ask `DeviceGate`,
  /// the repositories and the triggers ask this).
  Future<void> setRole(As device) async {
    final client = device.isClient;
    await db().update(
      'local_state',
      {
        'role': switch (device) {
          As.client => 'C',
          As.hub => 'H',
          As.standalone => 'S',
        },
        'device_no': client ? 1 : 0,
        'ro_mask': client ? SyncSchema.clientReadOnlyMask : 0,
      },
      where: 'id = 1',
    );
  }

  /// The shop as the main device made it — an Owner (the shop PIN 1234), a
  /// manager (2222) and a cashier (3333) — on a device that is [device].
  /// The users are made BEFORE the device becomes a client: a client
  /// cannot write them, they reach it from the main device.
  Future<void> shopOn(WidgetTester tester, As device) => onDb(tester, () async {
        owner = await seedOwner(database, name: 'Rami');
        manager = await seedUser(database, 'Mona',
            presetKey: RolePreset.manager, pin: '2222');
        cashier = await seedUser(database, 'Sami', pin: '3333');
        await setRole(device);
        return true;
      });

  Future<Product> sugar(WidgetTester tester) => onDb(tester, () async {
        final unit = (await UnitRepository(db()).list())
            .firstWhere((unit) => unit.nameEn == 'piece');
        final products = ProductRepository(db());
        final id = await products.insert(Product(
          name: 'Sugar',
          kind: ProductKind.goods,
          unitId: unit.id,
          priceMinor: 1000,
          currencyCode: 'SYP',
        ));
        return (await products.getById(id))!;
      });

  /// A bare screen with one button that pushes [page] — a form pops itself
  /// when it has saved, and needs something to pop to.
  Widget host(Widget Function() page) => Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => page()),
              ),
              child: const Text('open it'),
            ),
          ),
        ),
      );

  Future<void> open(
    WidgetTester tester,
    As device,
    AppUser user,
    Widget Function() page,
  ) async {
    await pumpAs(tester, database, device, host(page),
        userId: user.id, size: const Size(600, 1600));
    await tester.tap(find.text('open it'));
    await animated(tester);
  }

  Future<void> type(WidgetTester tester, Finder field, String text) async {
    await reach(tester, field);
    await tester.enterText(field, text);
    await settle(tester, 4);
  }

  bool shown(String name) => key(name).evaluate().isNotEmpty;

  /// Pumps until [condition] holds (a PIN is slow to check on purpose).
  Future<void> until(
    WidgetTester tester,
    bool Function() condition, {
    required String what,
  }) async {
    for (var i = 0; i < 80 && !condition(); i++) {
      await settle(tester, 4);
    }
    expect(condition(), isTrue, reason: what);
  }

  Future<List<Map<String, Object?>>> overrides(WidgetTester tester) => onDb(
        tester,
        () async => [
          for (final row in await db().query(
            'audit_log',
            where: 'action = ?',
            whereArgs: ['MANAGER_OVERRIDE'],
            orderBy: 'id',
          ))
            (jsonDecode(row['details']! as String) as Map)
                .cast<String, Object?>(),
        ],
      );

  Future<List<Map<String, Object?>>> productRows(WidgetTester tester) =>
      onDb(tester, () => db().query('products', orderBy: 'id'));

  /// The tables with a line in the change log (what goes up to the main
  /// device at the next sync).
  Future<Set<String>> logged(WidgetTester tester) => onDb(
        tester,
        () async => {
          for (final row
              in await db().rawQuery('SELECT DISTINCT tbl FROM change_log'))
            SyncSchema.tableOf(row['tbl']! as int) ?? '?',
        },
      );

  final en = textsOf('en');
  final saveButton = find.widgetWithText(FilledButton, 'Save');
  final nameField = find.widgetWithText(TextFormField, 'Name');
  final priceField = find.widgetWithText(TextFormField, 'Price');

  Future<void> fillNewProduct(WidgetTester tester) async {
    await type(tester, nameField, 'Rice');
    await reachAndTap(tester, find.byType(DropdownButtonFormField<int>));
    await tester.tap(find.text('kg').last);
    await animated(tester);
    await type(tester, priceField, '900');
  }

  group('a new product', () {
    for (final device in const [As.client, As.hub]) {
      final where = device.isClient ? 'a client' : 'the main device';
      hubOnlyTest('on $where a cashier without "manage products" is asked for '
          'a manager at Save — nothing is saved until one allows it with '
          'their PIN', (tester) async {
        await shopOn(tester, device);
        await open(tester, device, cashier, () => const ProductFormScreen());
        await fillNewProduct(tester);

        await reachAndTap(tester, saveButton);
        await until(
          tester,
          () => shown('manager-override-dialog'),
          what: 'asked for a manager',
        );
        // The permission's own refusal — not "the main device only", and
        // not an error out of the database.
        expect(find.text(en.overrideTitle), findsOneWidget);
        expect(find.text(en.hubOnlyMessage), findsNothing);
        expect(find.text(en.saveFailedGeneric), findsNothing);
        expect(await productRows(tester), isEmpty);

        // "Cancel": the form stays as typed, nothing was written.
        await tester.tap(key('manager-override-cancel'));
        await animated(tester);
        expect(shown('manager-override-dialog'), isFalse);
        expect(find.byType(ProductFormScreen), findsOneWidget);
        expect(await productRows(tester), isEmpty);
        expect(await overrides(tester), isEmpty);

        // The Owner comes over: the PIN the main device knows them by.
        await reachAndTap(tester, saveButton);
        await until(
          tester,
          () => shown('manager-override-dialog'),
          what: 'asked again',
        );
        await tester.enterText(key('manager-override-pin'), '1234');
        await tester.tap(key('manager-override-allow'));
        await until(
          tester,
          () => find.byType(ProductFormScreen).evaluate().isEmpty,
          what: 'saved',
        );
        final rows = await productRows(tester);
        expect(rows.single['name'], 'Rice');
        expect(rows.single['price_minor'], 900);
        final lines = await overrides(tester);
        // (App 1.4.5: a NEW product is "add products" — its own permission.)
        expect(lines.single['permission'], Permission.addProducts.wire);
        expect(lines.single['user'], 'Sami');
        expect(lines.single['approved_by'], 'Rami');
        expect(tester.takeException(), isNull);

        if (device.isClient) {
          // Both go up to the main device at the next sync.
          expect(await logged(tester), containsAll(['products', 'audit_log']));
        }
      });
    }

    hubOnlyTest('on a client a manager saves it straight away — it is theirs '
        'to do, as on the main device', (tester) async {
      await shopOn(tester, As.client);
      await open(tester, As.client, manager, () => const ProductFormScreen());
      await fillNewProduct(tester);
      await reachAndTap(tester, saveButton);
      await until(
        tester,
        () => find.byType(ProductFormScreen).evaluate().isEmpty,
        what: 'saved',
      );
      expect(shown('manager-override-dialog'), isFalse);
      expect(find.text(en.hubOnlyMessage), findsNothing);
      expect((await productRows(tester)).single['name'], 'Rice');
      expect(await overrides(tester), isEmpty);
      expect(await logged(tester), contains('products'));
      expect(tester.takeException(), isNull);
    });
  });

  group('a price change', () {
    hubOnlyTest('on a client a cashier is asked for a manager and the price '
        'stays; the manager\'s own PIN, set on the main device, allows it',
        (tester) async {
      final product = await sugar(tester);
      await shopOn(tester, As.client);
      await open(
        tester,
        As.client,
        cashier,
        () => ProductFormScreen(product: product),
      );
      await type(tester, priceField, '1200');
      await reachAndTap(tester, saveButton);
      await until(
        tester,
        () => shown('manager-override-dialog'),
        what: 'asked for a manager',
      );
      expect(find.text(en.hubOnlyMessage), findsNothing);
      expect((await productRows(tester)).single['price_minor'], 1000);

      // A wrong PIN allows nothing.
      await tester.enterText(key('manager-override-pin'), '9999');
      await tester.tap(key('manager-override-allow'));
      await until(
        tester,
        () => find.textContaining('Wrong PIN').evaluate().isNotEmpty,
        what: 'wrong PIN said',
      );
      expect((await productRows(tester)).single['price_minor'], 1000);

      // Mona allows it: her name is chosen, her PIN typed.
      await tester.tap(key('manager-override-approver'));
      await animated(tester);
      await tester.tap(find.textContaining('Mona').last);
      await animated(tester);
      await tester.enterText(key('manager-override-pin'), '2222');
      await tester.tap(key('manager-override-allow'));
      await until(
        tester,
        () => find.byType(ProductFormScreen).evaluate().isEmpty,
        what: 'saved',
      );
      expect((await productRows(tester)).single['price_minor'], 1200);
      expect((await overrides(tester)).single['approved_by'], 'Mona');
      expect(tester.takeException(), isNull);
    });
  });

  group('authorize, in front of an action', () {
    /// A page whose button asks for [permission] and shows the answer.
    Widget asking(Permission permission) {
      bool? answer;
      return Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => Column(
            children: [
              TextButton(
                onPressed: () async {
                  final allowed = await authorize(context, permission);
                  setState(() => answer = allowed);
                },
                child: const Text('ask'),
              ),
              Text('answer: $answer'),
            ],
          ),
        ),
      );
    }

    const clientsWork = [
      Permission.manageProducts,
      Permission.changePrice,
      Permission.sellOnCredit,
      Permission.manageCustomers,
    ];

    hubOnlyTest('on a client a cashier is asked for a manager for each of a '
        'client\'s own changes; a manager is not asked', (tester) async {
      await shopOn(tester, As.client);
      for (final permission in clientsWork) {
        await pumpAs(tester, database, As.client, asking(permission),
            userId: cashier.id, size: const Size(600, 1200));
        await tester.tap(find.text('ask'));
        await until(
          tester,
          () => shown('manager-override-dialog'),
          what: 'cashier, $permission',
        );
        expect(find.text(en.hubOnlyMessage), findsNothing);
        await tester.tap(key('manager-override-cancel'));
        await animated(tester);
        expect(find.text('answer: false'), findsOneWidget,
            reason: '$permission');

        await pumpAs(tester, database, As.client, asking(permission),
            userId: manager.id, size: const Size(600, 1200));
        await tester.tap(find.text('ask'));
        await until(
          tester,
          () => find.text('answer: true').evaluate().isNotEmpty,
          what: 'manager, $permission',
        );
        expect(shown('manager-override-dialog'), isFalse);
      }
      expect(tester.takeException(), isNull);
    });

    hubOnlyTest('what rewrites the whole shop is the main device\'s even for '
        'the Owner on a client — said in words, no PIN asked', (tester) async {
      await shopOn(tester, As.client);
      for (final permission in const [
        Permission.manageUsers,
        Permission.bulkPriceCost,
      ]) {
        await pumpAs(tester, database, As.client, asking(permission),
            userId: owner.id, size: const Size(600, 1200));
        await tester.tap(find.text('ask'));
        await until(
          tester,
          () => find.text('answer: false').evaluate().isNotEmpty,
          what: 'owner, $permission',
        );
        expect(shown('manager-override-dialog'), isFalse);
        expect(find.text(en.hubOnlyMessage), findsOneWidget);
      }
    });
  });
}
