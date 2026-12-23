import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/users/roles_screen.dart'
    show discountPercentText, parseDiscountPercent, presetDefaults;
import 'package:souqi/features/users/user_session.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/lock_clock_kit.dart';
import 'db_test_utils.dart';

/// USERS, ROLES AND THE PERMISSION MATRIX in the database (app 1.3.0): the
/// defaults the app ships with, what an edit changes, and the rules that
/// keep an Owner in the shop whatever is tapped.
void main() {
  sqfliteFfiInit();

  late AppDatabase appDb;
  late Database db;
  late UserRepository users;
  late FakeLockClock lockClock;
  var now = DateTime(2026, 12, 5, 9);

  setUp(() async {
    appDb = await openTestDb();
    db = appDb.db;
    now = DateTime(2026, 12, 5, 9);
    lockClock = FakeLockClock();
    users = UserRepository(db, clock: () => now, lockClock: lockClock);
    // The roles as the app has them from its first start (app 1.4.5:
    // `AppStart.load` → `upgradeRoles`; see role_upgrade_test.dart).
    await users.upgradeRoles();
  });

  tearDown(() async {
    FeatureGate.reset();
    await appDb.close();
  });

  Future<Role> preset(String key) async =>
      (await users.roles()).firstWhere((r) => r.presetKey == key);

  Future<AppUser> owner({String pin = '1234'}) async {
    await PinRepository(SettingsRepository(db), clock: () => now).set(pin);
    return users.createPrimaryOwner(name: 'Tarek');
  }

  Future<AppUser> add(String name, String role, {String pin = '5678'}) async =>
      users.createUser(
        name: name,
        roleId: (await preset(role)).id!,
        pin: pin,
      );

  Future<List<Map<String, Object?>>> audit(String action) => db.query(
        'audit_log',
        where: 'action = ?',
        whereArgs: [action],
        orderBy: 'id',
      );

  group('the permission matrix a new shop starts with', () {
    test('three preset roles, in their order, none with a name of its own',
        () async {
      final roles = await users.roles();
      expect(
        roles.map((r) => r.presetKey),
        [RolePreset.owner, RolePreset.manager, RolePreset.cashier],
      );
      expect(roles.map((r) => r.name), everyElement(isNull));
      expect(roles.every((r) => r.isActive), isTrue);
    });

    test('the Cashier sells for cash, sees their own invoices and opens and '
        'closes their own shift — everything else is off', () async {
      final cashier = await preset(RolePreset.cashier);
      expect(cashier.permissions, {
        Permission.sell,
        Permission.viewArchive,
        Permission.shifts,
        Permission.closeShift,
      });
      // Their own of everything — and of the stock (app 2.0.2) the place
      // their device sells from.
      for (final area in ScopeArea.values) {
        expect(
          cashier.scopeOf(area),
          area == ScopeArea.stock ? DataScope.device : DataScope.own,
          reason: area.wire,
        );
      }
      expect(cashier.permissions, defaultCashierPermissions);
      for (final permission in Permission.values) {
        expect(
          cashier.allows(permission),
          defaultCashierPermissions.contains(permission),
          reason: permission.wire,
        );
      }
      // No discount at all.
      expect(cashier.discountMaxBp, 0);
      expect(cashier.maxDiscountBp, 0);
    });

    test('the Manager: everything but deleting invoices, cost and profit, '
        'the settings, backup, the users and the devices', () async {
      final manager = await preset(RolePreset.manager);
      expect(manager.permissions, defaultManagerPermissions);
      expect(
        Permission.values.toSet().difference(manager.permissions),
        {
          Permission.deleteInvoices,
          Permission.viewCostProfit,
          Permission.settings,
          Permission.backupRestore,
          Permission.manageUsers,
          Permission.manageDevices,
          Permission.viewActivityLog,
        },
      );
      for (final area in ScopeArea.values) {
        expect(manager.scopeOf(area), DataScope.all, reason: area.wire);
      }
      expect(manager.maxDiscountBp, fullDiscountBp);
    });

    test('the Owner may do everything, whatever its list says', () async {
      final ownerRole = await preset(RolePreset.owner);
      expect(ownerRole.permissions, isEmpty);
      for (final permission in Permission.values) {
        expect(ownerRole.allows(permission), isTrue, reason: permission.wire);
      }
      expect(ownerRole.maxDiscountBp, fullDiscountBp);
    });

    test('every permission of the spec has a wire name of its own', () {
      final wires = Permission.values.map((p) => p.wire).toList();
      expect(wires.toSet(), hasLength(wires.length));
      expect(wires, containsAll(<String>[
        'sell',
        'discount',
        'changePrice',
        'sellBelowCost',
        'sellOnCredit',
        'debtPayments',
        'returns',
        'voidInvoices',
        'deleteInvoices',
        'viewCostProfit',
        'viewStatistics',
        'viewArchive',
        'manageProducts',
        'bulkPriceCost',
        'manageCustomers',
        'cardCodes',
        'expenses',
        'shifts',
        'cashInOut',
        'settings',
        'backupRestore',
        'manageUsers',
      ]));
      for (final permission in Permission.values) {
        expect(Permission.fromWire(permission.wire), permission);
      }
      expect(Permission.fromWire('flyToTheMoon'), isNull);
    });

    test('"reset to defaults" knows the two presets it can reset', () async {
      expect(
        presetDefaults(await preset(RolePreset.manager))!.permissions,
        defaultManagerPermissions,
      );
      final cashier = presetDefaults(await preset(RolePreset.cashier))!;
      expect(cashier.permissions, defaultCashierPermissions);
      expect(cashier.scopes, defaultCashierScopes);
      expect(cashier.discountMaxBp, 0);
      expect(presetDefaults(await preset(RolePreset.owner)), isNull);
      expect(presetDefaults(const Role(name: 'Night shift')), isNull);
    });
  });

  group('editing the matrix', () {
    test('a permission switched on and the largest discount are stored, '
        'logged, and read back', () async {
      final cashier = await preset(RolePreset.cashier);
      await users.saveRole(cashier.copyWith(
        permissions: {...cashier.permissions, Permission.discount},
        discountMaxBp: 1250,
      ));
      final after = await preset(RolePreset.cashier);
      expect(after.allows(Permission.discount), isTrue);
      expect(after.maxDiscountBp, 1250);
      expect(after.allows(Permission.sell), isTrue);
      expect(after.allows(Permission.returns), isFalse);

      final log = await audit('ROLE_CHANGE');
      expect(log, hasLength(1));
      expect(log.single['details'] as String, contains('"discount"'));
      expect(log.single['details'] as String, contains('1250'));
    });

    test('a permission switched off is off — and the discount with it',
        () async {
      final manager = await preset(RolePreset.manager);
      await users.saveRole(manager.copyWith(
        permissions: {...manager.permissions}
          ..remove(Permission.discount)
          ..remove(Permission.voidInvoices),
      ));
      final after = await preset(RolePreset.manager);
      expect(after.allows(Permission.discount), isFalse);
      expect(after.allows(Permission.voidInvoices), isFalse);
      // The stored limit means nothing without the permission.
      expect(after.maxDiscountBp, 0);
    });

    test('the Owner role cannot lose a permission, a limit or its place',
        () async {
      final ownerRole = await preset(RolePreset.owner);
      await users.saveRole(ownerRole.copyWith(
        permissions: {Permission.sell},
        discountMaxBp: 0,
        isActive: false,
      ));
      final after = await preset(RolePreset.owner);
      expect(after.isActive, isTrue);
      expect(after.maxDiscountBp, fullDiscountBp);
      for (final permission in Permission.values) {
        expect(after.allows(permission), isTrue);
      }
      await expectLater(
        db.update('roles', {'is_active': 0},
            where: 'id = ?', whereArgs: [ownerRole.id]),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('a role of the shop\'s own: added, renamed, used, and deleted only '
        'when nobody has it', () async {
      await owner();
      final id = await users.saveRole(const Role(
        name: 'Night shift',
        permissions: {Permission.sell, Permission.discount},
        discountMaxBp: 500,
      ));
      var role = (await users.roleById(id))!;
      expect(role.isPreset, isFalse);
      expect(role.name, 'Night shift');
      expect(role.maxDiscountBp, 500);
      expect((await users.roles()).last.id, id);

      await users.saveRole(role.copyWith(name: 'Evening'));
      role = (await users.roleById(id))!;
      expect(role.name, 'Evening');

      final sami = await users.createUser(name: 'Sami', roleId: id, pin: '5678');
      await expectLater(
        users.deleteRole(id),
        throwsA(isA<RoleInUseException>()),
      );
      // Even a removed user keeps their role's name on what they did.
      await users.remove(sami.id!);
      await expectLater(
        users.deleteRole(id),
        throwsA(isA<RoleInUseException>()),
      );

      final spare = await users.saveRole(const Role(name: 'Spare'));
      await users.deleteRole(spare);
      expect(await users.roleById(spare), isNull);
    });

    test('a role needs a name; a preset is never deleted', () async {
      await expectLater(
        users.saveRole(const Role(name: '  ')),
        throwsA(isA<ArgumentError>()),
      );
      for (final key in [
        RolePreset.owner,
        RolePreset.manager,
        RolePreset.cashier,
      ]) {
        final role = await preset(key);
        await expectLater(
          users.deleteRole(role.id!),
          throwsA(isA<RoleInUseException>()),
        );
        await expectLater(
          db.delete('roles', where: 'id = ?', whereArgs: [role.id]),
          throwsA(isA<DatabaseException>()),
        );
      }
    });

    test('a change of a role is what the signed-in user may do from the next '
        'read on', () async {
      FeatureGate.reset();
      final first = await owner();
      final sami = await add('Sami', RolePreset.cashier);
      var session = await UserSession.load(db, keepUserId: sami.id);
      expect(session.multiUser, isTrue);
      expect(session.current!.id, sami.id);
      expect(session.allows(Permission.sell), isTrue);
      expect(session.allows(Permission.returns), isFalse);
      expect(session.maxDiscountBp, 0);
      expect(session.approversFor(Permission.returns).map((u) => u.id),
          [first.id]);

      final cashier = await preset(RolePreset.cashier);
      await users.saveRole(cashier.copyWith(
        permissions: {
          ...cashier.permissions,
          Permission.returns,
          Permission.discount,
        },
        discountMaxBp: 1000,
      ));
      session = await UserSession.load(db, keepUserId: sami.id);
      expect(session.allows(Permission.returns), isTrue);
      expect(session.maxDiscountBp, 1000);
    });
  });

  group('the largest discount as it is typed', () {
    test('whole and decimal percentages, in any digits', () {
      expect(parseDiscountPercent('10'), 1000);
      expect(parseDiscountPercent('0'), 0);
      expect(parseDiscountPercent('100'), fullDiscountBp);
      expect(parseDiscountPercent('12.5'), 1250);
      expect(parseDiscountPercent('7,25'), 725);
      expect(parseDiscountPercent('١٥'), 1500);
      expect(parseDiscountPercent('١٢٫٥'), 1250);
      expect(parseDiscountPercent(' 5 % '), 500);
    });

    test('what is not a percentage from 0 to 100 is refused', () {
      for (final text in ['', 'abc', '-5', '101', '100.01', '1.234', '1e2']) {
        expect(parseDiscountPercent(text), isNull, reason: text);
      }
    });

    test('and written back the way it was typed', () {
      expect(discountPercentText(0), '0');
      expect(discountPercentText(1000), '10');
      expect(discountPercentText(1250), '12.5');
      expect(discountPercentText(725), '7.25');
      expect(discountPercentText(fullDiscountBp), '100');
      for (final bp in [0, 5, 50, 725, 1250, 9999, 10000]) {
        expect(parseDiscountPercent(discountPercentText(bp)), bp);
      }
    });
  });

  group('the Owner is always there', () {
    test('the first user is the Owner, made from the shop PIN — which keeps '
        'working', () async {
      await expectLater(
        users.createPrimaryOwner(name: 'Tarek'),
        throwsA(isA<OwnerPinRequiredException>()),
      );
      await expectLater(
        users.createUser(
          name: 'Sami',
          roleId: (await preset(RolePreset.cashier)).id!,
          pin: '5678',
        ),
        throwsA(isA<StateError>()),
      );
      final first = await owner(pin: '4321');
      expect(first.isPrimary, isTrue);
      expect(first.hasOwnPin, isFalse);
      expect(first.roleId, (await preset(RolePreset.owner)).id);
      expect(await users.verifyPin(first.id!, '4321'), isA<PinCorrect>());
      expect(
        await PinRepository(SettingsRepository(db)).verify('4321'),
        isA<PinCorrect>(),
      );
      // There is one primary owner, ever.
      await expectLater(
        users.createPrimaryOwner(name: 'Second'),
        throwsA(isA<StateError>()),
      );
      expect(await audit('USER_CREATE'), hasLength(1));
    });

    test('changing the shop PIN is changing the Owner\'s PIN', () async {
      final first = await owner(pin: '1234');
      await PinRepository(SettingsRepository(db)).set('9090');
      expect(await users.verifyPin(first.id!, '9090'), isA<PinCorrect>());
      expect(await users.verifyPin(first.id!, '1234'), isA<PinWrong>());
      await expectLater(
        users.setPin(first.id!, '1111'),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('the primary Owner cannot be removed, stopped or demoted — by the '
        'repository or by SQL', () async {
      final first = await owner();
      final manager = await preset(RolePreset.manager);
      await expectLater(
        users.remove(first.id!),
        throwsA(isA<OwnerProtectedException>()),
      );
      await expectLater(
        users.setActive(first.id!, false),
        throwsA(isA<OwnerProtectedException>()),
      );
      await expectLater(
        users.updateUser(first.id!, name: 'Tarek', roleId: manager.id!),
        throwsA(isA<OwnerProtectedException>()),
      );
      for (final change in <Map<String, Object?>>[
        {'is_active': 0},
        {'role_id': manager.id},
        {'removed_at': 1},
        {'is_primary': 0},
      ]) {
        await expectLater(
          db.update('users', change, where: 'id = ?', whereArgs: [first.id]),
          throwsA(isA<DatabaseException>()),
          reason: '$change',
        );
      }
      await expectLater(
        db.delete('users', where: 'id = ?', whereArgs: [first.id]),
        throwsA(isA<DatabaseException>()),
      );
      final still = (await users.userById(first.id!))!;
      expect(still.canSignIn, isTrue);
      expect(still.roleId, (await preset(RolePreset.owner)).id);
      // Their name may change.
      await users.updateUser(first.id!, name: 'Tarek H.', roleId: still.roleId);
      expect((await users.userById(first.id!))!.name, 'Tarek H.');
    });

    test('there is at least one active Owner whatever happens to the others',
        () async {
      final first = await owner();
      final ownerRole = await preset(RolePreset.owner);
      final second = await users.createUser(
        name: 'Partner',
        roleId: ownerRole.id!,
        pin: '2468',
      );
      // A second Owner can be stopped, demoted, removed…
      await users.setActive(second.id!, false);
      await users.setActive(second.id!, true);
      await users.updateUser(
        second.id!,
        name: 'Partner',
        roleId: (await preset(RolePreset.cashier)).id!,
      );
      await users.remove(second.id!);
      // …the first one stays.
      final active = [
        for (final user in await users.users())
          if (user.canSignIn && user.roleId == ownerRole.id) user,
      ];
      expect(active.map((u) => u.id), [first.id]);
    });

    test('a removed user is off every list, keeps their row and never signs '
        'in again', () async {
      await owner();
      final sami = await add('Sami', RolePreset.cashier);
      await users.remove(sami.id!);
      expect((await users.users()).map((u) => u.name), ['Tarek']);
      final row = (await users.userById(sami.id!))!;
      expect(row.isRemoved, isTrue);
      expect(row.hasOwnPin, isFalse);
      expect(await users.verifyPin(sami.id!, '5678'), isA<PinWrong>());
      expect(await users.activeCount(), 1);
      // The name is free again.
      final again = await add('Sami', RolePreset.cashier);
      expect(again.id, isNot(sami.id));
      await expectLater(
        add('sami', RolePreset.manager),
        throwsA(isA<DuplicateUserNameException>()),
      );
    });
  });

  group('a user\'s PIN', () {
    test('4 to 6 digits, hashed with a salt — never stored as typed', () async {
      await owner();
      final cashierRole = (await preset(RolePreset.cashier)).id!;
      for (final bad in ['123', '1234567', 'abcd', '']) {
        await expectLater(
          users.createUser(name: 'X$bad', roleId: cashierRole, pin: bad),
          throwsA(isA<ArgumentError>()),
          reason: bad,
        );
      }
      final a = await add('Sami', RolePreset.cashier, pin: '5678');
      final b = await add('Lina', RolePreset.cashier, pin: '5678');
      final rows = await db.query('users', where: 'is_primary = 0');
      for (final row in rows) {
        expect(row['pin_hash'], isNot(contains('5678')));
        expect(row['pin_hash'] as String, startsWith('pbkdf2-sha256'));
        expect(row['pin_salt'], isNotNull);
      }
      // The same PIN, two salts, two hashes.
      expect(rows[0]['pin_hash'], isNot(rows[1]['pin_hash']));
      expect(await users.verifyPin(a.id!, '5678'), isA<PinCorrect>());
      expect(await users.verifyPin(b.id!, '٥٦٧٨'), isA<PinCorrect>());
    });

    test('the shop PIN\'s lock-out rules, counted for each user alone',
        () async {
      await owner();
      final sami = await add('Sami', RolePreset.cashier, pin: '5678');
      final lina = await add('Lina', RolePreset.cashier, pin: '1357');
      for (var left = PinRepository.freeAttempts - 1; left > 0; left--) {
        final result = await users.verifyPin(sami.id!, '0000');
        expect(result, isA<PinWrong>());
        expect((result as PinWrong).attemptsLeft, left);
      }
      final locked = await users.verifyPin(sami.id!, '0000');
      expect(locked, isA<PinLocked>());
      expect(
        (locked as PinLocked).until,
        now.add(PinRepository.lockFor(PinRepository.freeAttempts)),
      );
      // Locked: even the right PIN waits.
      expect(await users.verifyPin(sami.id!, '5678'), isA<PinLocked>());
      // Nobody else is.
      expect(await users.lockedUntil(lina.id!), isNull);
      expect(await users.verifyPin(lina.id!, '1357'), isA<PinCorrect>());

      // The phone's date alone ends nothing (app 1.4.5; every case of that
      // is pin_lock_time_test.dart) — the time passing does.
      now = locked.until.add(const Duration(seconds: 1));
      expect(await users.verifyPin(sami.id!, '5678'), isA<PinLocked>());
      lockClock.pass(locked.remaining);
      expect(await users.verifyPin(sami.id!, '5678'), isA<PinCorrect>());
      // And the count starts over.
      final again = await users.verifyPin(sami.id!, '0000');
      expect((again as PinWrong).attemptsLeft, PinRepository.freeAttempts - 1);
    });

    test('a new PIN from someone who manages users clears the lock-out',
        () async {
      await owner();
      final sami = await add('Sami', RolePreset.cashier, pin: '5678');
      for (var i = 0; i < PinRepository.freeAttempts; i++) {
        await users.verifyPin(sami.id!, '0000');
      }
      expect(await users.lockedUntil(sami.id!), isNotNull);
      await users.setPin(sami.id!, '2468');
      expect(await users.lockedUntil(sami.id!), isNull);
      expect(await users.verifyPin(sami.id!, '5678'), isA<PinWrong>());
      expect(await users.verifyPin(sami.id!, '2468'), isA<PinCorrect>());
      expect(await audit('USER_PIN_SET'), hasLength(1));
    });

    test('a stopped user cannot sign in until they are let in again',
        () async {
      await owner();
      final sami = await add('Sami', RolePreset.cashier, pin: '5678');
      await users.setActive(sami.id!, false);
      expect(await users.verifyPin(sami.id!, '5678'), isA<PinWrong>());
      expect(await users.activeCount(), 1);
      await users.setActive(sami.id!, true);
      expect(await users.verifyPin(sami.id!, '5678'), isA<PinCorrect>());
      expect(await audit('USER_DEACTIVATE'), hasLength(1));
      expect(await audit('USER_ACTIVATE'), hasLength(1));
    });
  });

  group('who is signed in', () {
    test('no users: nobody, and everything is allowed', () async {
      final session = await UserSession.load(db);
      expect(session.multiUser, isFalse);
      expect(session.locked, isFalse);
      expect(session.current, isNull);
      for (final permission in Permission.values) {
        expect(session.allows(permission), isTrue);
      }
      expect(session.isOwner, isTrue);
      expect(session.maxDiscountBp, fullDiscountBp);
    });

    test('the Owner alone: signed in without being asked, still not a '
        'multi-user shop', () async {
      final first = await owner();
      final session = await UserSession.load(db);
      expect(session.multiUser, isFalse);
      expect(session.locked, isFalse);
      expect(session.current!.id, first.id);
    });

    test('two who can sign in: nobody until one does', () async {
      await owner();
      final sami = await add('Sami', RolePreset.cashier);
      var session = await UserSession.load(db);
      expect(session.multiUser, isTrue);
      expect(session.locked, isTrue);
      expect(session.allows(Permission.sell), isFalse);
      session = await UserSession.load(db, keepUserId: sami.id);
      expect(session.locked, isFalse);
      expect(session.isOwner, isFalse);
    });

    test('the second user stopped or removed: a single-user shop again',
        () async {
      final first = await owner();
      final sami = await add('Sami', RolePreset.cashier);
      await users.setActive(sami.id!, false);
      var session = await UserSession.load(db, keepUserId: sami.id);
      expect(session.multiUser, isFalse);
      expect(session.current!.id, first.id);
      await users.setActive(sami.id!, true);
      await users.remove(sami.id!);
      session = await UserSession.load(db);
      expect(session.multiUser, isFalse);
      expect(session.locked, isFalse);
    });

    test('without the license feature two users are still no login',
        () async {
      await owner();
      await add('Sami', RolePreset.cashier);
      FeatureGate.applyWithout([Feature.users]);
      final session = await UserSession.load(db);
      expect(session.multiUser, isFalse);
      expect(session.locked, isFalse);
      for (final permission in Permission.values) {
        expect(session.allows(permission), isTrue);
      }
    });
  });
}
