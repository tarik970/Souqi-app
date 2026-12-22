import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/users/user_session.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/db_test_utils.dart';
import '../hub_only_test_kit.dart' show As, become;
import 'users_test_kit.dart' show presetRole, seedOwner, seedUser;

/// WHO IS USING THE APP, on each kind of device (app 1.4.5) — the session
/// alone, no screens:
/// - a counter follows its shop: it asks "Who is selling?" as soon as the
///   shop has users, whatever the counter's own licence says;
/// - a counter of a shop WITHOUT users is an open till, and its products
///   and prices follow one switch of the main device;
/// - how much of each list whoever is signed in sees;
/// - "Ask for a PIN when the app opens".
void main() {
  sqfliteFfiInit();

  late AppDatabase database;

  setUp(() async {
    database = await openTestDb();
    // What every start of the app does: the device's own settings of THIS
    // version are known to the triggers (a counter may write them).
    await SyncRepository(database.db).refreshLocalSettingKeys();
  });

  tearDown(() async {
    DeviceGate.reset();
    FeatureGate.reset();
    await database.close();
  });

  Database db() => database.db;

  /// What the DATABASE says this device is, and `DeviceGate` with it.
  Future<void> device(As device) async {
    await db().update(
      'local_state',
      {
        'role': switch (device) {
          As.client => 'C',
          As.hub => 'H',
          As.standalone => 'S',
        },
        'device_no': device.isClient ? 1 : 0,
        'ro_mask': device.isClient ? SyncSchema.clientReadOnlyMask : 0,
      },
      where: 'id = 1',
    );
    become(device);
  }

  /// A shop setting, written as the main device's sync would leave it
  /// (straight into the table: a client's own code may not write it).
  Future<void> setting(String key, String value) async {
    final changed = await db()
        .update('settings', {'value': value}, where: 'key = ?', whereArgs: [key]);
    if (changed == 0) {
      await db().insert('settings', {
        'key': key,
        'value': value,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      });
    }
  }

  group('a shop without users', () {
    for (final as in As.values) {
      test('${as.name}: nobody signs in, every list is whole', () async {
        await device(as);
        final session = await UserSession.load(db());
        expect(session.multiUser, isFalse);
        expect(session.locked, isFalse);
        expect(session.current, isNull);
        expect(session.openCounter, as.isClient);
        expect(session.isOwner, isTrue);
        expect(session.maxDiscountBp, fullDiscountBp);
        for (final area in ScopeArea.values) {
          expect(session.scopeOf(area), DataScope.all);
          expect(session.listScope(area), ListScope.all);
          expect(session.listScope(area).isAll, isTrue);
        }
        // Everything is allowed (the catalogue switch is on unless the
        // main device switched it off).
        for (final permission in Permission.values) {
          expect(session.allows(permission), isTrue, reason: permission.wire);
        }
      });
    }

    test('one user (the owner, made from the shop PIN) is still a shop '
        'without users — on a counter too', () async {
      await seedOwner(database);
      for (final as in As.values) {
        await device(as);
        final session = await UserSession.load(db());
        expect(session.multiUser, isFalse, reason: as.name);
        expect(session.openCounter, as.isClient, reason: as.name);
        // The one user is who writes: their name is on the work.
        expect(session.current?.isPrimary, isTrue);
      }
    });

    test('"Other devices can add products and change prices" OFF closes '
        'exactly the catalogue, and only on a counter', () async {
      await setting(SettingsKeys.countersCatalog, '0');
      for (final as in As.values) {
        await device(as);
        final session = await UserSession.load(db());
        expect(session.countersCatalog, isFalse);
        for (final permission in Permission.values) {
          expect(
            session.allows(permission),
            !(as.isClient && catalogPermissions.contains(permission)),
            reason: '${as.name} ${permission.wire}',
          );
        }
        // Selling is never touched by it.
        expect(session.allows(Permission.sell), isTrue);
        expect(session.allows(Permission.sellOnCredit), isTrue);
        expect(session.allows(Permission.changePrice), isTrue);
        expect(
          session.allowsAny(
              {Permission.addProducts, Permission.editPrices}),
          !as.isClient,
        );
        expect(
          session.allowsAny({Permission.addProducts, Permission.sell}),
          isTrue,
        );
      }
      await setting(SettingsKeys.countersCatalog, '1');
      await device(As.client);
      final back = await UserSession.load(db());
      expect(back.allows(Permission.addProducts), isTrue);
    });

    test('"Other devices can count stock" OFF (app 2.0.0) closes exactly '
        'counting and write-offs, and only on a counter', () async {
      expect(SettingsKeys.defaults[SettingsKeys.countersStock], '1');
      expect(SettingsKeys.scopeOf(SettingsKeys.countersStock),
          SettingScope.shop);
      await setting(SettingsKeys.countersStock, '0');
      for (final as in As.values) {
        await device(as);
        final session = await UserSession.load(db());
        for (final permission in Permission.values) {
          expect(
            session.allows(permission),
            !(as.isClient && countersStockPermissions.contains(permission)),
            reason: '${as.name} ${permission.wire}',
          );
        }
        // Seeing the numbers is never refused by it.
        expect(session.allows(Permission.viewStock), isTrue);
      }
      await setting(SettingsKeys.countersStock, '1');
      await device(As.client);
      expect(
        (await UserSession.load(db())).allows(Permission.countStock),
        isTrue,
      );
    });

    test('the switch is ON unless somebody switched it off', () async {
      expect(SettingsKeys.defaults[SettingsKeys.countersCatalog], '1');
      // A setting of the SHOP: the main device's, sent to every counter.
      expect(SettingsKeys.deviceKeys.contains(SettingsKeys.countersCatalog),
          isFalse);
      await device(As.client);
      expect((await UserSession.load(db())).countersCatalog, isTrue);
    });
  });

  group('a shop with users', () {
    late AppUser owner;
    late AppUser manager;
    late AppUser cashier;

    setUp(() async {
      owner = await seedOwner(database);
      manager = await seedUser(database, 'Mona',
          presetKey: RolePreset.manager, pin: '2222');
      cashier = await seedUser(database, 'Sami', pin: '3333');
    });

    test('asks who is there; nobody signed in may do nothing', () async {
      final session = await UserSession.load(db());
      expect(session.multiUser, isTrue);
      expect(session.locked, isTrue);
      expect(session.openCounter, isFalse);
      for (final permission in Permission.values) {
        expect(session.allows(permission), isFalse);
      }
      for (final area in ScopeArea.values) {
        expect(session.scopeOf(area), DataScope.own);
        // Nobody's rows.
        expect(session.listScope(area), const ListScope(userId: -1));
      }
    });

    test('A COUNTER FOLLOWS ITS SHOP: it asks who is selling even when its '
        'own licence has no users', () async {
      FeatureGate.applyWithout([Feature.users]);
      // One device alone without the feature: a shop as it always was.
      await device(As.standalone);
      var session = await UserSession.load(db(), keepUserId: cashier.id);
      expect(session.multiUser, isFalse);
      await device(As.hub);
      session = await UserSession.load(db(), keepUserId: cashier.id);
      expect(session.multiUser, isFalse);

      // The counter of a shop whose main device made users.
      await device(As.client);
      session = await UserSession.load(db());
      expect(session.multiUser, isTrue);
      expect(session.locked, isTrue);
      expect(session.openCounter, isFalse);
      session = await UserSession.load(db(), keepUserId: cashier.id);
      expect(session.current!.id, cashier.id);
      expect(session.locked, isFalse);
      // …and the cashier is a cashier there, not "everything is open".
      expect(session.allows(Permission.sell), isTrue);
      expect(session.allows(Permission.settings), isFalse);
      expect(session.allows(Permission.returns), isFalse);
      // The database stamps their work with their name.
      expect(await SyncRepository(db()).currentUserId(), cashier.id);
    });

    test('the cashier a new shop starts with sees only their own rows; the '
        'manager and the owner see everything', () async {
      var session = await UserSession.load(db(), keepUserId: cashier.id);
      for (final area in ScopeArea.values) {
        // The stock is nobody's own (app 2.0.2): this device's place.
        if (area == ScopeArea.stock) {
          expect(session.scopeOf(area), DataScope.device);
          expect(session.listScope(area).thisDeviceOnly, isTrue);
          continue;
        }
        expect(session.scopeOf(area), DataScope.own);
        final scope = session.listScope(area);
        expect(scope.userId, cashier.id);
        expect(scope.thisDeviceOnly, isFalse);
        expect(scope.isAll, isFalse);
      }
      for (final user in [manager, owner]) {
        session = await UserSession.load(db(), keepUserId: user.id);
        for (final area in ScopeArea.values) {
          expect(session.listScope(area), ListScope.all, reason: user.name);
        }
      }
    });

    test('"this device only" is a scope of its own, list by list', () async {
      final users = UserRepository(db());
      final role = await presetRole(database, RolePreset.cashier);
      await users.saveRole(role.copyWith(scopes: {
        ...role.scopes,
        ScopeArea.invoices: DataScope.device,
        ScopeArea.expenses: DataScope.all,
      }));
      final session = await UserSession.load(db(), keepUserId: cashier.id);
      expect(session.listScope(ScopeArea.invoices),
          const ListScope(thisDeviceOnly: true));
      expect(session.listScope(ScopeArea.invoices).userId, isNull);
      expect(session.listScope(ScopeArea.expenses), ListScope.all);
      expect(session.listScope(ScopeArea.shifts),
          ListScope(userId: cashier.id));
    });

    test('with users the catalogue switch says nothing: the roles do',
        () async {
      await setting(SettingsKeys.countersCatalog, '0');
      await device(As.client);
      var session = await UserSession.load(db(), keepUserId: manager.id);
      expect(session.allows(Permission.addProducts), isTrue);
      expect(session.allows(Permission.editPrices), isTrue);
      session = await UserSession.load(db(), keepUserId: cashier.id);
      expect(session.allows(Permission.addProducts), isFalse);
      session = await UserSession.load(db(), keepUserId: owner.id);
      expect(session.allows(Permission.manageProducts), isTrue);
    });

    test('never behind the app\'s PIN: "Who is selling?" is the lock',
        () async {
      await setting(SettingsKeys.askPinOnOpen, '1');
      final session = await UserSession.load(db(), lockAtOpen: true);
      expect(session.appLocked, isFalse);
      expect(session.locked, isTrue); // nobody is signed in
      final signedIn = session.withCurrent(cashier.id);
      expect(signedIn.locked, isFalse);
      expect(signedIn.withAppLocked(true).appLocked, isFalse);
    });
  });

  group('"Ask for a PIN when the app opens"', () {
    test('a setting of each DEVICE, off unless switched on', () {
      expect(SettingsKeys.defaults[SettingsKeys.askPinOnOpen], '0');
      expect(SettingsKeys.deviceKeys.contains(SettingsKeys.askPinOnOpen),
          isTrue);
    });

    test('off: the app opens straight to selling, on every kind of device',
        () async {
      await seedOwner(database);
      for (final as in As.values) {
        await device(as);
        final session = await UserSession.load(db(), lockAtOpen: true);
        expect(session.pinAtOpen, isFalse, reason: as.name);
        expect(session.appLocked, isFalse, reason: as.name);
        expect(session.locked, isFalse, reason: as.name);
      }
    });

    test('on, with a PIN: a new start is behind the shop\'s PIN — reading '
        'the session again later is not', () async {
      await seedOwner(database);
      await setting(SettingsKeys.askPinOnOpen, '1');
      for (final as in As.values) {
        await device(as);
        final start = await UserSession.load(db(), lockAtOpen: true);
        expect(start.pinAtOpen, isTrue, reason: as.name);
        expect(start.appLocked, isTrue, reason: as.name);
        expect(start.locked, isTrue, reason: as.name);
        expect(start.multiUser, isFalse);

        // The users were read again while the app runs (a sync, a change).
        final later = await UserSession.load(db());
        expect(later.pinAtOpen, isTrue);
        expect(later.locked, isFalse, reason: as.name);
        // …but a locked app stays locked through it.
        final still = await UserSession.load(db(), appLocked: true);
        expect(still.locked, isTrue, reason: as.name);
      }
    });

    test('on, but the shop has no PIN: there is nothing to ask for',
        () async {
      await setting(SettingsKeys.askPinOnOpen, '1');
      final session = await UserSession.load(db(), lockAtOpen: true);
      expect(session.pinAtOpen, isFalse);
      expect(session.locked, isFalse);
      expect(session.withAppLocked(true).locked, isFalse);
    });

    test('the PIN was removed while the app was locked: it opens', () async {
      await seedOwner(database);
      await setting(SettingsKeys.askPinOnOpen, '1');
      final start = await UserSession.load(db(), lockAtOpen: true);
      expect(start.locked, isTrue);
      await setting(SettingsKeys.pinHash, '');
      final after = await UserSession.load(db(), appLocked: start.appLocked);
      expect(after.locked, isFalse);
    });

    test('a shop with a PIN and NO user at all — what most shops without '
        'users are: locked at the start, the shop\'s PIN opens it', () async {
      await PinRepository(SettingsRepository(db())).set('1234');
      await setting(SettingsKeys.askPinOnOpen, '1');
      for (final as in As.values) {
        await device(as);
        final start = await UserSession.load(db(), lockAtOpen: true);
        expect(start.users, isEmpty);
        expect(start.pinAtOpen, isTrue, reason: as.name);
        expect(start.locked, isTrue, reason: as.name);

        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(database),
            userSessionProvider.overrideWith(() => UserSessionNotifier(start)),
          ],
        );
        addTearDown(container.dispose);
        final notifier = container.read(userSessionProvider.notifier);
        expect(await notifier.unlockApp('9999'), isA<PinWrong>());
        expect(container.read(userSessionProvider).locked, isTrue);
        expect(await notifier.unlockApp('1234'), isA<PinCorrect>());
        expect(container.read(userSessionProvider).locked, isFalse);
        // Nobody was signed in by it: there is nobody.
        expect(container.read(userSessionProvider).currentId, isNull);

        // Away for too long: locked again; a new PIN chosen with the
        // recovery code opens it without typing it once more.
        notifier.lockApp();
        expect(container.read(userSessionProvider).locked, isTrue);
        notifier.appUnlocked();
        expect(container.read(userSessionProvider).locked, isFalse);
      }
    });

    test('the notifier: lockApp puts the app behind the PIN, the right PIN '
        'opens it, and nothing happens with the setting off', () async {
      final owner = await seedOwner(database);
      ProviderContainer container(UserSession session) {
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(database),
            userSessionProvider
                .overrideWith(() => UserSessionNotifier(session)),
          ],
        );
        addTearDown(container.dispose);
        return container;
      }

      // Off: nothing to lock.
      var c = container(await UserSession.load(db()));
      c.read(userSessionProvider.notifier).lockApp();
      expect(c.read(userSessionProvider).locked, isFalse);

      await setting(SettingsKeys.askPinOnOpen, '1');
      c = container(await UserSession.load(db()));
      expect(c.read(userSessionProvider).locked, isFalse);
      c.read(userSessionProvider.notifier).lockApp();
      expect(c.read(userSessionProvider).appLocked, isTrue);
      expect(c.read(userSessionProvider).locked, isTrue);
      // Reading the users again does not open it.
      await c.read(userSessionProvider.notifier).reload();
      expect(c.read(userSessionProvider).locked, isTrue);

      // A wrong PIN: still locked.
      final wrong =
          await c.read(userSessionProvider.notifier).signIn(owner.id!, '9999');
      expect(wrong, isNot(isA<PinCorrect>()));
      expect(c.read(userSessionProvider).locked, isTrue);
      // The shop's PIN: open, and the owner is who writes.
      final right =
          await c.read(userSessionProvider.notifier).signIn(owner.id!, '1234');
      expect(right, isA<PinCorrect>());
      expect(c.read(userSessionProvider).locked, isFalse);
      expect(c.read(userSessionProvider).appLocked, isFalse);
      expect(c.read(userSessionProvider).currentId, owner.id);
    });
  });

  group('the providers the screens watch', () {
    test('allowsProvider and listScopeProvider follow the session', () async {
      await seedOwner(database);
      final cashier = await seedUser(database, 'Sami', pin: '3333');
      final session = await UserSession.load(db(), keepUserId: cashier.id);
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(database),
          userSessionProvider.overrideWith(() => UserSessionNotifier(session)),
        ],
      );
      addTearDown(container.dispose);
      expect(container.read(multiUserProvider), isTrue);
      expect(container.read(allowsProvider(Permission.sell)), isTrue);
      expect(container.read(allowsProvider(Permission.returns)), isFalse);
      expect(container.read(listScopeProvider(ScopeArea.invoices)),
          ListScope(userId: cashier.id));

      // The owner widens the role: the next read of the session says so.
      final users = UserRepository(db());
      final role = await presetRole(database, RolePreset.cashier);
      await users.saveRole(role.copyWith(
        permissions: {...role.permissions, Permission.returns},
        scopes: {...role.scopes, ScopeArea.invoices: DataScope.all},
      ));
      await container.read(userSessionProvider.notifier).reload();
      expect(container.read(allowsProvider(Permission.returns)), isTrue);
      expect(container.read(listScopeProvider(ScopeArea.invoices)),
          ListScope.all);
      // Still signed in.
      expect(container.read(userSessionProvider).currentId, cashier.id);
    });
  });

  test('the PIN is the SHOP\'s (it reaches every device) — which is why a '
      'counter must not ask for it to sell', () {
    expect(SettingsKeys.deviceKeys.contains(SettingsKeys.pinHash), isFalse);
  });
}
