import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/security/security_settings.dart';
import 'package:souqi/features/users/permission_labels.dart';
import 'package:souqi/features/users/roles_screen.dart';
import 'package:souqi/features/users/user_form_screen.dart';
import 'package:souqi/features/users/user_lock.dart';
import 'package:souqi/features/users/users_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/db_test_utils.dart';
import 'users_test_kit.dart';

/// SETTINGS → USERS (app 1.3.0): the first Owner, adding and changing
/// users, the roles and their permissions, and what happens to the shop PIN
/// once other users exist.
/// The lists whose scope the role editor asks about in a shop with one
/// place: the stock's only with several places (app 2.0.2).
final onePlaceAreas = [
  for (final area in ScopeArea.values)
    if (area != ScopeArea.stock) area,
];

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    UserBackBlock.install();
  });

  late AppDatabase database;

  setUp(() async {
    database = await openTestDb();
  });

  tearDown(() async {
    FeatureGate.reset();
    RegionFormats.reset();
    await database.close();
  });

  final l10n = textsOf('en');
  Finder key(String value) => find.byKey(ValueKey(value));
  UserRepository repository() => UserRepository(database.db);

  /// A page with the tile that opens the users, as the settings have it.
  Widget tileHost() => const Scaffold(
        body: Column(children: [UsersSettingsTile(), PinSettingsTile()]),
      );

  Future<void> tapAndWait(WidgetTester tester, Finder finder) async {
    await reach(tester, finder);
    await tester.tap(finder);
    await animated(tester);
  }

  Future<void> chooseRole(WidgetTester tester, String label) async {
    await tapAndWait(tester, key('user-form-role'));
    await tester.tap(find.text(label).last);
    await animated(tester);
  }

  Future<AppUser> userNamed(WidgetTester tester, String name) => onDb(
        tester,
        () async =>
            (await repository().users()).firstWhere((u) => u.name == name),
      );

  Future<Role> roleOf(WidgetTester tester, String presetKey) =>
      onDb(tester, () => presetRole(database, presetKey));

  group('the way in', () {
    usersTest('no tile at all without the license feature', (tester) async {
      FeatureGate.applyWithout([Feature.users]);
      await pumpUsersApp(tester, database, tileHost());
      expect(key('setting-users'), findsNothing);
      expect(key('setting-pin'), findsOneWidget);
    });

    usersTest('a shop without a PIN chooses one first — the Owner will sign '
        'in with it', (tester) async {
      await pumpUsersApp(tester, database, tileHost());
      expect(find.text(l10n.usersSettingsHint), findsOneWidget);
      await tester.tap(key('setting-users'));
      await animated(tester);
      expect(key('pin-set-dialog'), findsOneWidget);
      expect(find.byType(UsersScreen), findsNothing);
      await tester.tap(find.text(l10n.cancel));
      await animated(tester);
      expect(find.byType(UsersScreen), findsNothing);
    });

    usersTest('with a PIN: the PIN, then only the Owner\'s name is asked',
        (tester) async {
      await tester.runAsync(
        () => PinRepository(SettingsRepository(database.db)).set('1234'),
      );
      final app = await pumpUsersApp(tester, database, tileHost());
      await tester.tap(key('setting-users'));
      await animated(tester);
      expect(key('pin-entry-dialog'), findsOneWidget);
      expect(find.text(l10n.usersPinReason), findsOneWidget);
      await tester.enterText(key('pin-entry-field'), '1234');
      await tester.tap(key('pin-entry-ok'));
      await animated(tester);

      expect(find.byType(UsersScreen), findsOneWidget);
      expect(key('users-owner-setup'), findsOneWidget);
      expect(key('users-add'), findsNothing);
      expect(key('users-roles'), findsNothing);
      // Prefilled: "Owner".
      expect(
        tester.widget<TextField>(key('users-owner-name')).controller!.text,
        l10n.roleOwner,
      );

      // No name, no owner.
      await tester.enterText(key('users-owner-name'), '  ');
      await tester.tap(key('users-owner-create'));
      await animated(tester);
      expect(find.text(l10n.fieldRequired), findsOneWidget);
      expect(await onDb(tester, () => repository().users()), isEmpty);

      await tester.enterText(key('users-owner-name'), 'Tarek');
      await tester.tap(key('users-owner-create'));
      await app.until(
        () => key('users-owner-setup').evaluate().isEmpty,
        what: 'the list',
      );
      final owner = await userNamed(tester, 'Tarek');
      expect(owner.isPrimary, isTrue);
      expect(key('user-row-${owner.id}'), findsOneWidget);
      expect(
        find.text('${l10n.roleOwner} · ${l10n.usersShopPin}'),
        findsOneWidget,
      );
      expect(key('users-single-note'), findsOneWidget);
      // The PIN the shop had is the Owner's PIN.
      expect(
        await onDb(tester, () => repository().verifyPin(owner.id!, '1234')),
        isA<PinCorrect>(),
      );
      // One user: signed in without being asked, and still no login.
      expect(app.session.multiUser, isFalse);
      expect(app.session.currentId, owner.id);
      expect(key('user-login'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('users', () {
    late AppUser owner;

    Future<UsersApp> open(WidgetTester tester, {int? keepUserId}) async {
      return pumpUsersApp(
        tester,
        database,
        const UsersScreen(),
        keepUserId: keepUserId,
      );
    }

    Future<void> fillNewUser(
      WidgetTester tester, {
      required String name,
      String role = 'Cashier',
      String pin = '5678',
      String? again,
    }) async {
      await tester.enterText(key('user-form-name'), name);
      await chooseRole(tester, role);
      await tester.enterText(key('user-form-pin'), pin);
      await tester.enterText(key('user-form-pin-again'), again ?? pin);
    }

    usersTest('the second user makes it a shop with users — and whoever '
        'added them stays signed in', (tester) async {
      owner = await onDb(tester, () => seedOwner(database));
      final app = await open(tester);
      expect(app.session.multiUser, isFalse);
      await tester.tap(key('users-add'));
      await animated(tester);
      expect(find.byType(UserFormScreen), findsOneWidget);

      // Nothing typed: nothing saved.
      await tapAndWait(tester, key('user-form-save'));
      expect(find.text(l10n.fieldRequired), findsNWidgets(2));
      expect(find.text(l10n.pinInvalid), findsOneWidget);

      // Two PINs that differ.
      await fillNewUser(tester, name: 'Sami', again: '5679');
      await tapAndWait(tester, key('user-form-save'));
      expect(find.text(l10n.pinMismatch), findsOneWidget);
      expect(await onDb(tester, () => repository().activeCount()), 1);

      await tester.enterText(key('user-form-pin-again'), '5678');
      await tester.tap(key('user-form-save'));
      await app.until(
        () => find.byType(UserFormScreen).evaluate().isEmpty,
        what: 'the form closes',
      );
      await animated(tester);
      final sami = await userNamed(tester, 'Sami');
      expect(sami.hasOwnPin, isTrue);
      expect(sami.roleId, (await roleOf(tester, RolePreset.cashier)).id);
      expect(key('user-row-${sami.id}'), findsOneWidget);
      expect(find.text(l10n.entrySaved), findsOneWidget);
      expect(key('users-single-note'), findsNothing);
      expect(
        await onDb(tester, () => repository().verifyPin(sami.id!, '5678')),
        isA<PinCorrect>(),
      );

      // A shop with users from this moment — the Owner still at the wheel.
      expect(app.session.multiUser, isTrue);
      expect(app.session.currentId, owner.id);
      expect(app.session.locked, isFalse);
      expect(key('user-login'), findsNothing);
      expect(
        find.text(
          '${l10n.roleOwner} · ${l10n.usersShopPin} · ${l10n.usersSignedIn}',
        ),
        findsOneWidget,
      );
    });

    usersTest('two users cannot have the same name', (tester) async {
      owner = await onDb(tester, () => seedOwner(database));
      await onDb(tester, () => seedUser(database, 'Sami'));
      final app = await open(tester, keepUserId: owner.id);
      await tester.tap(key('users-add'));
      await animated(tester);
      await fillNewUser(tester, name: 'sami');
      await tester.tap(key('user-form-save'));
      await app.until(
        () => find.text(l10n.userFormNameTaken).evaluate().isNotEmpty,
        what: 'the name is refused',
      );
      expect(find.byType(UserFormScreen), findsOneWidget);
      expect(await onDb(tester, () => repository().activeCount()), 2);
    });

    usersTest('a user is renamed, given another role, stopped and let in '
        'again', (tester) async {
      owner = await onDb(tester, () => seedOwner(database));
      var sami = await onDb(tester, () => seedUser(database, 'Sami'));
      final app = await open(tester, keepUserId: owner.id);
      expect(app.session.multiUser, isTrue);

      await tester.tap(key('user-row-${sami.id}'));
      await animated(tester);
      await tester.enterText(key('user-form-name'), 'Sami K.');
      await chooseRole(tester, 'Manager');
      await tester.tap(key('user-form-active'));
      await settle(tester, 4);
      await tester.tap(key('user-form-save'));
      await app.until(
        () => find.byType(UserFormScreen).evaluate().isEmpty,
        what: 'saved',
      );
      await animated(tester);
      sami = await userNamed(tester, 'Sami K.');
      expect(sami.isActive, isFalse);
      expect(sami.roleId, (await roleOf(tester, RolePreset.manager)).id);
      expect(
        find.text('${l10n.roleManager} · ${l10n.usersStopped}'),
        findsOneWidget,
      );
      // Only the Owner can sign in now: no login any more.
      expect(app.session.multiUser, isFalse);
      expect(key('users-single-note'), findsOneWidget);

      await tester.tap(key('user-row-${sami.id}'));
      await animated(tester);
      await tester.tap(key('user-form-active'));
      await settle(tester, 4);
      await tester.tap(key('user-form-save'));
      await app.until(
        () => find.byType(UserFormScreen).evaluate().isEmpty,
        what: 'saved again',
      );
      expect((await userNamed(tester, 'Sami K.')).isActive, isTrue);
      expect(app.session.multiUser, isTrue);
      expect(app.session.currentId, owner.id);
    });

    usersTest('a new PIN for a user who forgot theirs', (tester) async {
      owner = await onDb(tester, () => seedOwner(database));
      final sami = await onDb(tester, () => seedUser(database, 'Sami'));
      final app = await open(tester, keepUserId: owner.id);
      await tester.tap(key('user-row-${sami.id}'));
      await animated(tester);
      await tapAndWait(tester, key('user-form-new-pin'));
      expect(key('user-pin-dialog'), findsOneWidget);
      expect(find.text(l10n.userFormPinTitle('Sami')), findsOneWidget);

      await tester.enterText(key('user-pin-new'), '24');
      await tester.tap(key('user-pin-save'));
      await settle(tester, 4);
      expect(find.text(l10n.pinInvalid), findsOneWidget);
      await tester.enterText(key('user-pin-new'), '2468');
      await tester.enterText(key('user-pin-again'), '2469');
      await tester.tap(key('user-pin-save'));
      await settle(tester, 4);
      expect(find.text(l10n.pinMismatch), findsOneWidget);
      await tester.enterText(key('user-pin-again'), '2468');
      await tester.tap(key('user-pin-save'));
      await app.until(
        () => key('user-pin-dialog').evaluate().isEmpty,
        what: 'the PIN is saved',
      );
      await animated(tester);
      expect(find.text(l10n.pinSaved), findsOneWidget);
      expect(
        await onDb(tester, () => repository().verifyPin(sami.id!, '2468')),
        isA<PinCorrect>(),
      );
      expect(
        await onDb(tester, () => repository().verifyPin(sami.id!, '5678')),
        isA<PinWrong>(),
      );
    });

    usersTest('a user is removed after a question, and is off the list',
        (tester) async {
      owner = await onDb(tester, () => seedOwner(database));
      final sami = await onDb(tester, () => seedUser(database, 'Sami'));
      final app = await open(tester, keepUserId: owner.id);
      await tester.tap(key('user-row-${sami.id}'));
      await animated(tester);
      await tapAndWait(tester, key('user-form-remove'));
      expect(key('user-remove-dialog'), findsOneWidget);
      expect(find.text(l10n.userFormRemoveTitle('Sami')), findsOneWidget);
      // "Cancel" removes nobody.
      await tester.tap(key('user-remove-cancel'));
      await animated(tester);
      expect(await onDb(tester, () => repository().activeCount()), 2);

      await tapAndWait(tester, key('user-form-remove'));
      await tester.tap(key('user-remove-confirm'));
      await app.until(
        () => find.byType(UserFormScreen).evaluate().isEmpty,
        what: 'removed',
      );
      await animated(tester);
      expect(key('user-row-${sami.id}'), findsNothing);
      expect(find.text(l10n.userFormRemoved), findsOneWidget);
      expect(app.session.multiUser, isFalse);
      // The row is kept: what Sami did keeps the name.
      final row = await onDb(
        tester,
        () async => (await repository().userById(sami.id!))!,
      );
      expect(row.isRemoved, isTrue);
    });

    usersTest('the primary Owner: only the name changes — no role, no '
        'switch, no removal, no PIN here', (tester) async {
      owner = await onDb(tester, () => seedOwner(database));
      await onDb(tester, () => seedUser(database, 'Sami'));
      final app = await open(tester, keepUserId: owner.id);
      await tester.tap(key('user-row-${owner.id}'));
      await animated(tester);
      expect(key('user-form-owner-note'), findsOneWidget);
      expect(key('user-form-active'), findsNothing);
      expect(key('user-form-remove'), findsNothing);
      expect(key('user-form-new-pin'), findsNothing);
      expect(key('user-form-pin'), findsNothing);
      expect(
        tester.widget<DropdownButton<int>>(key('user-form-role')).onChanged,
        isNull,
      );
      await tester.enterText(key('user-form-name'), 'Tarek H.');
      await tapAndWait(tester, key('user-form-save'));
      await app.until(
        () => find.byType(UserFormScreen).evaluate().isEmpty,
        what: 'saved',
      );
      final after = await userNamed(tester, 'Tarek H.');
      expect(after.isPrimary, isTrue);
      expect(after.canSignIn, isTrue);
      expect(after.roleId, (await roleOf(tester, RolePreset.owner)).id);
    });

    usersTest('nobody stops or removes the user they are signed in as',
        (tester) async {
      owner = await onDb(tester, () => seedOwner(database));
      final ownerRole = await roleOf(tester, RolePreset.owner);
      final partner = await onDb(
        tester,
        () => repository().createUser(
          name: 'Partner',
          roleId: ownerRole.id!,
          pin: '2468',
        ),
      );
      final app = await open(tester, keepUserId: partner.id);
      expect(app.session.currentId, partner.id);
      await tester.tap(key('user-row-${partner.id}'));
      await animated(tester);
      await tester.tap(key('user-form-active'));
      await settle(tester, 4);
      await tapAndWait(tester, key('user-form-save'));
      expect(find.text(l10n.userFormSelf), findsOneWidget);
      expect(find.byType(UserFormScreen), findsOneWidget);
      await tapAndWait(tester, key('user-form-remove'));
      expect(key('user-remove-dialog'), findsNothing);
      final still = await userNamed(tester, 'Partner');
      expect(still.canSignIn, isTrue);
    });

    usersTest('someone who manages users without being an Owner touches no '
        'Owner, gives nobody the Owner role and does not edit the roles',
        (tester) async {
      owner = await onDb(tester, () => seedOwner(database));
      final manager = await onDb(tester, () async {
        final role = await presetRole(database, RolePreset.manager);
        await repository().saveRole(role.copyWith(
          permissions: {...role.permissions, Permission.manageUsers},
        ));
        return seedUser(database, 'Mona', presetKey: RolePreset.manager);
      });
      final app = await open(tester, keepUserId: manager.id);
      expect(app.session.isOwner, isFalse);
      expect(app.session.allows(Permission.manageUsers), isTrue);

      await tester.tap(key('user-row-${owner.id}'));
      await animated(tester);
      expect(find.byType(UserFormScreen), findsNothing);
      expect(find.text(l10n.usersOwnerOnly), findsOneWidget);

      await tester.tap(key('users-add'));
      await animated(tester);
      await tapAndWait(tester, key('user-form-role'));
      expect(find.text(l10n.roleOwner), findsNothing);
      expect(find.text(l10n.roleCashier), findsWidgets);
      await tester.tap(find.text(l10n.roleCashier).last);
      await animated(tester);
      await tester.pageBack();
      await animated(tester);

      // The permission matrix is the Owner's: "ask the owner".
      await tester.tap(key('users-roles'));
      await animated(tester);
      expect(find.byType(RolesScreen), findsNothing);
      expect(key('manager-override-dialog'), findsOneWidget);
      expect(find.text(l10n.overrideOwnerOnly), findsOneWidget);
      // The Owner allows it with their PIN, this once.
      await tester.enterText(key('manager-override-pin'), '1234');
      await tester.tap(key('manager-override-allow'));
      await app.until(
        () => find.byType(RolesScreen).evaluate().isNotEmpty,
        what: 'the roles open',
      );
      final overrides = await onDb(
        tester,
        () => database.db.query(
          'audit_log',
          where: 'action = ?',
          whereArgs: ['MANAGER_OVERRIDE'],
        ),
      );
      expect(overrides, hasLength(1));
      expect(overrides.single['details'] as String, contains('Mona'));
      expect(overrides.single['details'] as String, contains('Tarek'));
    });
  });

  group('roles and the permission matrix', () {
    late AppUser owner;
    late AppUser sami;

    /// [before]: what the database holds before the screen reads it. The
    /// screen is tall enough for the whole matrix: nothing to scroll for.
    Future<UsersApp> open(
      WidgetTester tester, {
      bool asSami = false,
      Future<void> Function()? before,
    }) async {
      owner = await onDb(tester, () => seedOwner(database));
      sami = await onDb(tester, () => seedUser(database, 'Sami'));
      if (before != null) await tester.runAsync(before);
      return pumpUsersApp(
        tester,
        database,
        const RolesScreen(),
        keepUserId: asSami ? sami.id : owner.id,
        // Tall enough for the whole role editor: nothing scrolls here (the
        // phone-sized page has its own test below).
        size: const Size(600, 3400),
      );
    }

    bool switchOn(WidgetTester tester, Permission permission) => tester
        .widget<SwitchListTile>(key('perm-${permission.wire}'))
        .value;

    usersTest('the three presets, what each allows and who has it',
        (tester) async {
      await open(tester);
      final total = Permission.values.length - stockPermissions.length;
      expect(find.text(l10n.roleOwner), findsOneWidget);
      expect(find.text(l10n.roleManager), findsOneWidget);
      expect(find.text(l10n.roleCashier), findsOneWidget);
      expect(
        find.text('${l10n.roleEditAll} · ${l10n.usersCount(1)}'),
        findsOneWidget,
      );
      expect(
        find.text(
          '${l10n.roleEditSummary(defaultManagerPermissions.difference(stockPermissions).length, total)}'
          ' · ${l10n.usersCount(0)}',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          '${l10n.roleEditSummary(defaultCashierPermissions.length, total)}'
          ' · ${l10n.usersCount(1)}',
        ),
        findsOneWidget,
      );
    });

    usersTest('the Cashier\'s switches are the defaults; switching one on and '
        'setting the largest discount is what the cashier may do at once',
        (tester) async {
      final app = await open(tester, asSami: true);
      expect(app.session.allows(Permission.returns), isFalse);
      FeatureGate.switchOn(
        [Feature.inventory, Feature.purchases, Feature.multiLocation],
      );
      final cashier = await roleOf(tester, RolePreset.cashier);
      await tester.tap(key('role-row-${cashier.id}'));
      await animated(tester);
      expect(find.byType(RoleEditScreen), findsOneWidget);

      for (final permission in Permission.values) {
        await reach(tester, key('perm-${permission.wire}'));
        expect(
          switchOn(tester, permission),
          defaultCashierPermissions.contains(permission),
          reason: permission.wire,
        );
      }

      // No discount, no limit to type.
      await reach(tester, key('perm-discount'));
      expect(key('role-discount-max'), findsNothing);
      await tester.tap(key('perm-discount'));
      await settle(tester, 4);
      expect(key('role-discount-max'), findsOneWidget);

      // Not a percentage: not saved.
      await tester.enterText(key('role-discount-max'), '150');
      // (Save is at the foot of the page: the matrix of 2.0.2 is longer.)
      await reach(tester, key('role-save'));
      await tapAndWait(tester, key('role-save'));
      await reach(tester, key('role-discount-max'));
      expect(find.text(l10n.roleEditDiscountInvalid), findsOneWidget);
      expect(find.byType(RoleEditScreen), findsOneWidget);

      await tester.enterText(key('role-discount-max'), '12.5');
      await reach(tester, key('perm-returns'));
      await tapAndWait(tester, key('perm-returns'));
      await reach(tester, key('role-save'));
      await tester.tap(key('role-save'));
      await app.until(
        () => find.byType(RoleEditScreen).evaluate().isEmpty,
        what: 'the role is saved',
      );
      await animated(tester);

      final after = await roleOf(tester, RolePreset.cashier);
      expect(after.permissions, {
        ...defaultCashierPermissions,
        Permission.discount,
        Permission.returns,
      });
      expect(after.discountMaxBp, 1250);
      // Sami, who is signed in, may from this moment.
      expect(app.session.allows(Permission.returns), isTrue);
      expect(app.session.maxDiscountBp, 1250);
      expect(app.session.allows(Permission.voidInvoices), isFalse);
      expect(
        find.text(
          '${l10n.roleEditSummary(defaultCashierPermissions.length + 2, Permission.values.length - (featureOn(Feature.inventory) ? 0 : stockPermissions.length))}'
          ' · ${l10n.usersCount(1)}',
        ),
        findsOneWidget,
      );
    });

    // ---- permissions v2 (app 1.4.5) -------------------------------------

    usersTest('the switches stand in groups, each under its heading — every '
        'permission once', (tester) async {
      await open(tester);
      FeatureGate.switchOn(
        [Feature.inventory, Feature.purchases, Feature.multiLocation],
      );
      final cashier = await roleOf(tester, RolePreset.cashier);
      await tester.tap(key('role-row-${cashier.id}'));
      await animated(tester);

      double top(Finder finder) => tester.getTopLeft(finder).dy;
      final groups = permissionGroups.keys.toList();
      for (var i = 0; i < groups.length; i++) {
        final heading = key('perm-group-${groups[i].name}');
        expect(heading, findsOneWidget, reason: groups[i].name);
        // A heading says something (not the enum's name).
        final text = tester.widget<Text>(heading).data!;
        expect(text.trim(), isNotEmpty);
        expect(text, isNot(groups[i].name));
        final next = i + 1 < groups.length
            ? top(key('perm-group-${groups[i + 1].name}'))
            : double.infinity;
        for (final permission in permissionGroups[groups[i]]!) {
          final at = top(key('perm-${permission.wire}'));
          expect(at, greaterThan(top(heading)), reason: permission.wire);
          expect(at, lessThan(next), reason: permission.wire);
        }
      }
      expect(
        find.byType(SwitchListTile),
        findsNWidgets(Permission.values.length),
      );
    });

    usersTest('A SHOP THAT KEEPS STOCK AND ENTERS NO PURCHASES reads nothing '
        'about those', (tester) async {
      await open(tester);
      FeatureGate.switchOn([Feature.inventory]);
      final manager = await roleOf(tester, RolePreset.manager);
      await tester.tap(key('role-row-${manager.id}'));
      await animated(tester);
      expect(key('perm-group-stock'), findsOneWidget);
      for (final permission in purchasePermissions) {
        expect(key('perm-${permission.wire}'), findsNothing);
      }
      expect(
        find.byType(SwitchListTile),
        findsNWidgets(
          Permission.values.length -
              purchasePermissions.length -
              locationPermissions.length,
        ),
      );
    });

    usersTest('A SHOP THAT KEEPS NO STOCK reads nothing about it', (tester) async {
      await open(tester);
      final manager = await roleOf(tester, RolePreset.manager);
      await tester.tap(key('role-row-${manager.id}'));
      await animated(tester);
      expect(key('perm-group-stock'), findsNothing);
      for (final permission in stockPermissions) {
        expect(key('perm-${permission.wire}'), findsNothing);
      }
      expect(
        find.byType(SwitchListTile),
        findsNWidgets(Permission.values.length - stockPermissions.length),
      );
    });

    DataScope shown(WidgetTester tester, ScopeArea area) => tester
        .widget<DropdownButton<DataScope>>(key('scope-${area.wire}'))
        .value!;

    Future<void> choose(
      WidgetTester tester,
      ScopeArea area,
      DataScope scope,
    ) async {
      await tapAndWait(tester, key('scope-${area.wire}'));
      // (The key is on the item inside the menu's own tappable row.)
      await tester.tap(
        key('scope-${area.wire}-${scope.wire}').last,
        warnIfMissed: false,
      );
      await animated(tester);
    }

    usersTest('Save stands at the foot of a long list: refused, it goes to '
        'what is wrong — the name at the head, the largest discount in the '
        'middle', (tester) async {
      owner = await onDb(tester, () => seedOwner(database));
      sami = await onDb(tester, () => seedUser(database, 'Sami'));
      await pumpUsersApp(
        tester,
        database,
        const RolesScreen(),
        keepUserId: owner.id,
        size: const Size(360, 640),
      );
      bool shown(Finder finder) {
        if (finder.evaluate().isEmpty) return false;
        final list = tester.getRect(key('role-edit-list'));
        final rect = tester.getRect(finder);
        return rect.top >= list.top && rect.bottom <= list.bottom;
      }

      await tester.tap(key('roles-add'));
      await animated(tester);
      await reach(tester, key('role-save'));
      expect(shown(key('role-name')), isFalse);
      await tester.tap(key('role-save'));
      await animated(tester);
      expect(shown(key('role-name')), isTrue);
      expect(find.text(l10n.fieldRequired), findsOneWidget);
      expect(find.byType(RoleEditScreen), findsOneWidget);

      // A largest discount that is not a percentage. (After typing, the
      // page moves to keep the caret in sight; a tap during that move is
      // ignored, as on a phone — so each step waits for it.)
      await tester.enterText(key('role-name'), 'Night shift');
      await animated(tester);
      await reach(tester, key('perm-discount'));
      await animated(tester);
      await tester.tap(key('perm-discount'));
      await animated(tester);
      await reach(tester, key('role-discount-max'));
      await tester.enterText(key('role-discount-max'), '150');
      await animated(tester);
      await reach(tester, key('role-save'));
      await animated(tester);
      expect(shown(key('role-discount-max')), isFalse);
      await tester.tap(key('role-save'));
      await animated(tester);
      expect(shown(key('role-discount-max')), isTrue);
      expect(find.text(l10n.roleEditDiscountInvalid), findsOneWidget);
      expect(find.byType(RoleEditScreen), findsOneWidget);
      expect(
        await onDb(tester, () async => (await repository().roles()).length),
        3,
      );
    });

    usersTest('what the role sees: a Cashier sees their own rows; "this '
        'device" for the invoices is saved and is what the cashier sees at '
        'once', (tester) async {
      final app = await open(tester, asSami: true);
      expect(app.session.scopeOf(ScopeArea.invoices), DataScope.own);
      final cashier = await roleOf(tester, RolePreset.cashier);
      await tester.tap(key('role-row-${cashier.id}'));
      await animated(tester);

      await reach(tester, key('role-scopes-title'));
      expect(find.text(l10n.prmScopeTitle), findsOneWidget);
      for (final area in onePlaceAreas) {
        await reach(tester, key('scope-${area.wire}'));
        expect(shown(tester, area), DataScope.own, reason: area.wire);
      }
      // The three choices are words, each its own.
      final words = {
        for (final scope in DataScope.values) dataScopeLabel(l10n, scope),
      };
      expect(words, hasLength(DataScope.values.length));

      await choose(tester, ScopeArea.invoices, DataScope.device);
      await choose(tester, ScopeArea.expenses, DataScope.all);
      expect(shown(tester, ScopeArea.invoices), DataScope.device);
      expect(shown(tester, ScopeArea.expenses), DataScope.all);
      await reach(tester, key('role-save'));
      await tester.tap(key('role-save'));
      await app.until(
        () => find.byType(RoleEditScreen).evaluate().isEmpty,
        what: 'the role is saved',
      );
      await animated(tester);

      final after = await roleOf(tester, RolePreset.cashier);
      expect(after.permissions, defaultCashierPermissions);
      expect(after.scopes, {
        ...defaultCashierScopes,
        ScopeArea.invoices: DataScope.device,
        ScopeArea.expenses: DataScope.all,
      });
      final stored = await onDb(
        tester,
        () async => (await database.db.query(
          'roles',
          columns: ['permissions'],
          where: 'id = ?',
          whereArgs: [cashier.id],
        ))
            .single['permissions']! as String,
      );
      expect(stored, contains('"@v2"'));
      expect(stored, contains('"scope.invoices=device"'));
      expect(stored, contains('"scope.expenses=all"'));
      expect(stored, contains('"scope.shifts=own"'));
      // Sami, who is signed in, sees by the new rule from this moment.
      expect(app.session.scopeOf(ScopeArea.invoices), DataScope.device);
      expect(
        app.session.listScope(ScopeArea.invoices).thisDeviceOnly,
        isTrue,
      );
      expect(app.session.scopeOf(ScopeArea.expenses), DataScope.all);
      expect(app.session.listScope(ScopeArea.expenses).isAll, isTrue);
      expect(app.session.scopeOf(ScopeArea.shifts), DataScope.own);
      expect(app.session.listScope(ScopeArea.shifts).userId, sami.id);
    });

    usersTest('"Reset to defaults" puts the lists back too; a role of the '
        'shop\'s own starts with every list whole; the Owner has nothing to '
        'choose', (tester) async {
      final app = await open(tester, before: () async {
        final cashier = await presetRole(database, RolePreset.cashier);
        await repository().saveRole(cashier.copyWith(
          scopes: {
            for (final area in ScopeArea.values) area: DataScope.all,
          },
        ));
      });
      final cashier = await roleOf(tester, RolePreset.cashier);
      await tester.tap(key('role-row-${cashier.id}'));
      await animated(tester);
      await reach(tester, key('scope-payments'));
      expect(shown(tester, ScopeArea.payments), DataScope.all);
      await tapAndWait(tester, key('role-reset'));
      for (final area in onePlaceAreas) {
        await reach(tester, key('scope-${area.wire}'));
        expect(shown(tester, area), DataScope.own, reason: area.wire);
      }
      await reach(tester, key('role-save'));
      await tester.tap(key('role-save'));
      await app.until(
        () => find.byType(RoleEditScreen).evaluate().isEmpty,
        what: 'saved',
      );
      await animated(tester);
      expect(
        (await roleOf(tester, RolePreset.cashier)).scopes,
        defaultCashierScopes,
      );

      // A new role.
      await tester.tap(key('roles-add'));
      await animated(tester);
      for (final area in onePlaceAreas) {
        await reach(tester, key('scope-${area.wire}'));
        expect(shown(tester, area), DataScope.all, reason: area.wire);
      }
      await tester.pageBack();
      await animated(tester);

      // The Owner.
      final ownerRole = await roleOf(tester, RolePreset.owner);
      await tester.tap(key('role-row-${ownerRole.id}'));
      await animated(tester);
      expect(key('role-owner-note'), findsOneWidget);
      expect(key('role-scopes-title'), findsNothing);
      expect(find.byType(DropdownButton<DataScope>), findsNothing);
    });

    usersTest('"Reset to defaults" puts a preset back', (tester) async {
      final app = await open(tester, before: () async {
        final manager = await presetRole(database, RolePreset.manager);
        await repository().saveRole(manager.copyWith(
          permissions: {Permission.sell, Permission.discount, Permission.settings},
          discountMaxBp: 300,
        ));
      });
      final manager = await roleOf(tester, RolePreset.manager);
      await tester.tap(key('role-row-${manager.id}'));
      await animated(tester);
      await reach(tester, key('perm-settings'));
      expect(switchOn(tester, Permission.settings), isTrue);
      expect(switchOn(tester, Permission.returns), isFalse);
      expect(
        tester.widget<TextField>(key('role-discount-max')).controller!.text,
        '3',
      );
      await tapAndWait(tester, key('role-reset'));
      await reach(tester, key('perm-settings'));
      expect(switchOn(tester, Permission.settings), isFalse);
      await reach(tester, key('role-discount-max'));
      expect(
        tester.widget<TextField>(key('role-discount-max')).controller!.text,
        '100',
      );
      await reach(tester, key('role-save'));
      await tester.tap(key('role-save'));
      await app.until(
        () => find.byType(RoleEditScreen).evaluate().isEmpty,
        what: 'saved',
      );
      final after = await roleOf(tester, RolePreset.manager);
      expect(after.permissions, defaultManagerPermissions);
      expect(after.discountMaxBp, fullDiscountBp);
    });

    usersTest('the Owner role is shown and cannot be changed', (tester) async {
      await open(tester);
      FeatureGate.switchOn(
        [Feature.inventory, Feature.purchases, Feature.multiLocation],
      );
      final ownerRole = await roleOf(tester, RolePreset.owner);
      await tester.tap(key('role-row-${ownerRole.id}'));
      await animated(tester);
      expect(key('role-owner-note'), findsOneWidget);
      expect(key('role-name'), findsNothing);
      for (final permission in Permission.values) {
        await reach(tester, key('perm-${permission.wire}'));
        final tile = tester
            .widget<SwitchListTile>(key('perm-${permission.wire}'));
        expect(tile.value, isTrue, reason: permission.wire);
        expect(tile.onChanged, isNull, reason: permission.wire);
      }
      expect(key('role-save'), findsNothing);
      expect(key('role-reset'), findsNothing);
      expect(key('role-delete'), findsNothing);
      expect(key('role-discount-max'), findsNothing);
    });

    usersTest('a role of the shop\'s own: added, given to a user, not deleted '
        'while it is in use, deleted after', (tester) async {
      final app = await open(tester);
      await tester.tap(key('roles-add'));
      await animated(tester);
      // A role needs a name.
      await tapAndWait(tester, key('role-save'));
      await reach(tester, key('role-name'));
      expect(find.text(l10n.fieldRequired), findsOneWidget);
      await tester.enterText(key('role-name'), 'Night shift');
      await tapAndWait(tester, key('perm-sell'));
      await tapAndWait(tester, key('perm-expenses'));
      await reach(tester, key('role-save'));
      await tester.tap(key('role-save'));
      await app.until(
        () => find.byType(RoleEditScreen).evaluate().isEmpty,
        what: 'saved',
      );
      await animated(tester);
      expect(find.text('Night shift'), findsOneWidget);
      final night = await onDb(
        tester,
        () async => (await repository().roles())
            .firstWhere((r) => r.name == 'Night shift'),
      );
      expect(night.permissions, {Permission.sell, Permission.expenses});
      expect(night.isPreset, isFalse);

      // In use: not deleted.
      await tester.runAsync(
        () => repository().updateUser(
          sami.id!,
          name: 'Sami',
          roleId: night.id!,
        ),
      );
      await tester.tap(key('role-row-${night.id}'));
      await animated(tester);
      expect(key('role-reset'), findsNothing);
      await tapAndWait(tester, key('role-delete'));
      expect(key('role-delete-dialog'), findsOneWidget);
      await tester.tap(key('role-delete-confirm'));
      await app.until(
        () => find.text(l10n.roleEditInUse).evaluate().isNotEmpty,
        what: 'refused',
      );
      expect(
        await onDb<Object>(
          tester,
          () async => (await repository().roleById(night.id!)) != null,
        ),
        isTrue,
      );

      // Nobody has it any more: deleted.
      final cashier = await roleOf(tester, RolePreset.cashier);
      await tester.runAsync(
        () => repository().updateUser(
          sami.id!,
          name: 'Sami',
          roleId: cashier.id!,
        ),
      );
      await tapAndWait(tester, key('role-delete'));
      await tester.tap(key('role-delete-confirm'));
      await app.until(
        () => find.byType(RoleEditScreen).evaluate().isEmpty,
        what: 'deleted',
      );
      await animated(tester);
      expect(find.text('Night shift'), findsNothing);
    });
  });

  group('the shop PIN once the shop has users', () {
    Future<bool> pinIsSet(WidgetTester tester) async => onDb(
          tester,
          () => PinRepository(SettingsRepository(database.db)).isSet(),
        );

    Future<void> choose(WidgetTester tester, String option) async {
      await tester.tap(key('setting-pin'));
      await animated(tester);
      expect(key('pin-options-sheet'), findsOneWidget);
      await tester.tap(key(option));
      await animated(tester);
    }

    usersTest('with other users it cannot be removed — the Owner signs in '
        'with it', (tester) async {
      final owner = await onDb(tester, () => seedOwner(database));
      await onDb(tester, () => seedUser(database, 'Sami'));
      await pumpUsersApp(tester, database, tileHost(), keepUserId: owner.id);
      expect(find.text(l10n.usersPinOwners), findsOneWidget);
      await choose(tester, 'pin-option-remove');
      expect(find.text(l10n.usersPinRemoveRefused), findsOneWidget);
      expect(key('pin-entry-dialog'), findsNothing);
      expect(key('pin-remove-dialog'), findsNothing);
      expect(await pinIsSet(tester), isTrue);
    });

    usersTest('changing it asks for the PIN itself, whoever is signed in',
        (tester) async {
      final owner = await onDb(tester, () => seedOwner(database));
      await onDb(tester, () => seedUser(database, 'Sami'));
      await pumpUsersApp(tester, database, tileHost(), keepUserId: owner.id);
      await choose(tester, 'pin-option-change');
      // Not a permission check: the Owner's PIN.
      expect(key('manager-override-dialog'), findsNothing);
      expect(key('pin-entry-dialog'), findsOneWidget);
      await tester.enterText(key('pin-entry-field'), '0000');
      await tester.tap(key('pin-entry-ok'));
      await animated(tester);
      expect(key('pin-set-dialog'), findsNothing);
      await tester.enterText(key('pin-entry-field'), '1234');
      await tester.tap(key('pin-entry-ok'));
      await animated(tester);
      expect(key('pin-set-dialog'), findsOneWidget);
    });

    usersTest('two users without the license feature: still not removable',
        (tester) async {
      await onDb(tester, () => seedOwner(database));
      await onDb(tester, () => seedUser(database, 'Sami'));
      FeatureGate.applyWithout([Feature.users]);
      await pumpUsersApp(tester, database, tileHost());
      // A single-user shop on the screen…
      expect(find.text(l10n.pinIsSet), findsOneWidget);
      await choose(tester, 'pin-option-remove');
      // …but the Owner would be locked out the day the feature is back.
      expect(find.text(l10n.usersPinRemoveRefused), findsOneWidget);
      expect(await pinIsSet(tester), isTrue);
    });

    usersTest('the Owner alone: removed as it always was', (tester) async {
      await onDb(tester, () => seedOwner(database));
      await pumpUsersApp(tester, database, tileHost());
      expect(find.text(l10n.pinIsSet), findsOneWidget);
      await choose(tester, 'pin-option-remove');
      expect(key('pin-entry-dialog'), findsOneWidget);
      await tester.enterText(key('pin-entry-field'), '1234');
      await tester.tap(key('pin-entry-ok'));
      await animated(tester);
      expect(key('pin-remove-dialog'), findsOneWidget);
      await tester.tap(find.text(l10n.pinRemoveAction).last);
      await animated(tester);
      expect(await pinIsSet(tester), isFalse);
    });
  });
}
