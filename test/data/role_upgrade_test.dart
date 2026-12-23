import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/migrations/migration_v13.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// PERMISSIONS V2 IN THE DATABASE (app 1.4.5): the roles a shop made with
/// app 1.3.0 – 1.4.4 are written the new way ONCE, on the first start —
/// `UserRepository.upgradeRoles` — and NOBODY LOSES WHAT THEY COULD DO.
///
/// No schema step: the list in `roles.permissions` only gets longer. What
/// the database holds before the upgrade is exactly what schema 13 wrote
/// (`MigrationV13`), on a new database and on one that came up from 1.3.0.
void main() {
  sqfliteFfiInit();

  late AppDatabase appDb;
  late Database db;
  late UserRepository users;

  setUp(() async {
    appDb = await openTestDb();
    db = appDb.db;
    users = UserRepository(db);
  });

  tearDown(() => appDb.close());

  Future<Map<String, Object?>> row(String presetKey) async => (await db.query(
        'roles',
        where: 'preset_key = ?',
        whereArgs: [presetKey],
      ))
          .single;

  Future<List<Object?>> stored(String presetKey) async =>
      jsonDecode((await row(presetKey))['permissions']! as String) as List;

  Future<Role> preset(String key) async =>
      (await users.roles()).firstWhere((r) => r.presetKey == key);

  Future<AppUser> owner() async {
    await PinRepository(SettingsRepository(db)).set('1234');
    return users.createPrimaryOwner(name: 'Tarek');
  }

  /// The lines of the change log that are about a role.
  Future<int> logged() async {
    var lines = 0;
    for (final row in await db.rawQuery('SELECT tbl FROM change_log')) {
      if (SyncSchema.tableOf(row['tbl']! as int) == 'roles') lines++;
    }
    return lines;
  }

  test('a database is made with the lists of schema 13 — the upgrade is '
      'what turns them into today\'s', () async {
    expect(await stored(RolePreset.cashier), MigrationV13.cashierPermissions);
    expect(await stored(RolePreset.manager), MigrationV13.managerPermissions);
    expect(await stored(RolePreset.owner), isEmpty);
  });

  test('a NEW shop: nobody has the presets yet — they become the 1.4.5 '
      'Cashier and Manager', () async {
    await owner();
    expect(await users.upgradeRoles(), 2);

    final cashier = await preset(RolePreset.cashier);
    expect(cashier.permissions, defaultCashierPermissions);
    for (final area in ScopeArea.values) {
      // The stock is nobody's own: a Cashier sees this device's place.
      expect(
        cashier.scopeOf(area),
        area == ScopeArea.stock ? DataScope.device : DataScope.own,
        reason: area.wire,
      );
    }
    expect(cashier.maxDiscountBp, 0);
    expect(await stored(RolePreset.cashier), [
      '@v2',
      '@v2.1',
      '@v2.2',
      '@v2.3',
      '@v2.4',
      '@v2.5',
      'sell',
      'viewArchive',
      'shifts',
      'closeShift',
      'scope.invoices=own',
      'scope.returns=own',
      'scope.payments=own',
      'scope.shifts=own',
      'scope.expenses=own',
      'scope.stock=device',
      'scope.activity=all',
    ]);

    final manager = await preset(RolePreset.manager);
    expect(manager.permissions, defaultManagerPermissions);
    for (final area in ScopeArea.values) {
      expect(manager.scopeOf(area), DataScope.all, reason: area.wire);
    }
    expect(manager.maxDiscountBp, fullDiscountBp);

    // The Owner's row is left alone: it may do everything whatever it says.
    expect(await stored(RolePreset.owner), isEmpty);
    final ownerRole = await preset(RolePreset.owner);
    for (final permission in Permission.values) {
      expect(ownerRole.allows(permission), isTrue);
    }
  });

  test('once: the second start rewrites nothing and logs nothing', () async {
    expect(await users.upgradeRoles(), 2);
    final after = await logged();
    final cashier = (await row(RolePreset.cashier))['permissions'];
    expect(await users.upgradeRoles(), 0);
    expect(await users.upgradeRoles(), 0);
    expect(await logged(), after);
    expect((await row(RolePreset.cashier))['permissions'], cashier);
  });

  test('the rewrite is a change like any other: it travels to the shop\'s '
      'other devices', () async {
    final before = await logged();
    await users.upgradeRoles();
    // One line for the Cashier, one for the Manager.
    expect(await logged(), before + 2);
  });

  test('AN EXISTING SHOP: a cashier who has the old preset keeps everything '
      'it could do — and reads the same before and after the rewrite',
      () async {
    await owner();
    final cashierRole = await preset(RolePreset.cashier);
    final sami = await users.createUser(
      name: 'Sami',
      roleId: cashierRole.id!,
      pin: '5678',
    );

    // Before the rewrite (a counter that has not heard from its main
    // device yet reads the old row exactly like this).
    final before = await preset(RolePreset.cashier);
    expect(before.permissions, {
      Permission.sell,
      Permission.debtPayments,
      Permission.shifts,
      Permission.viewDebts,
      Permission.viewCustomers,
      Permission.closeShift,
    });

    expect(await users.upgradeRoles(), 2);
    final after = await preset(RolePreset.cashier);
    expect(after.permissions, before.permissions);
    for (final area in ScopeArea.values) {
      expect(after.scopeOf(area), before.scopeOf(area), reason: area.wire);
    }
    // What the old Cashier did, in today's words.
    expect(after.allows(Permission.sell), isTrue);
    expect(after.allows(Permission.debtPayments), isTrue);
    expect(after.allows(Permission.viewDebts), isTrue);
    expect(after.allows(Permission.shifts), isTrue);
    expect(after.allows(Permission.closeShift), isTrue);
    expect(after.allows(Permission.viewCustomers), isTrue);
    // …and nothing the owner never gave.
    expect(after.allows(Permission.sellOnCredit), isFalse);
    expect(after.allows(Permission.returns), isFalse);
    expect(after.allows(Permission.settings), isFalse);
    // The invoices page was not theirs and is not handed to them unasked
    // (the Owner switches it on, or resets the role to today's Cashier).
    expect(after.allows(Permission.viewArchive), isFalse);
    // An invoice they could open from a customer's page they still open.
    expect(after.scopeOf(ScopeArea.payments), DataScope.all);
    expect(after.scopeOf(ScopeArea.invoices), DataScope.all);
    expect(after.scopeOf(ScopeArea.returns), DataScope.all);
    expect(after.scopeOf(ScopeArea.shifts), DataScope.own);
    expect(await stored(RolePreset.cashier), [
      '@v2',
      '@v2.1',
      '@v2.2',
      '@v2.3',
      '@v2.4',
      '@v2.5',
      'sell',
      'debtPayments',
      'shifts',
      'viewDebts',
      'viewCustomers',
      'closeShift',
      'scope.invoices=all',
      'scope.returns=all',
      'scope.payments=all',
      'scope.shifts=own',
      'scope.expenses=all',
      'scope.stock=all',
      'scope.activity=all',
    ]);

    // "Reset to defaults" is how an existing shop gets today's Cashier.
    final defaults = RoleGrants.defaultsOf(RolePreset.cashier)!;
    await users.saveRole(after.copyWith(
      permissions: defaults.permissions,
      scopes: defaults.scopes,
    ));
    final reset = await preset(RolePreset.cashier);
    expect(reset.permissions, defaultCashierPermissions);
    expect(reset.scopeOf(ScopeArea.invoices), DataScope.own);

    // The Manager nobody has is simply today's Manager.
    expect((await preset(RolePreset.manager)).permissions,
        defaultManagerPermissions);
    expect((await users.userById(sami.id!))!.roleId, cashierRole.id);
  });

  test('a REMOVED user does not keep a preset "in use"', () async {
    await owner();
    final cashierRole = await preset(RolePreset.cashier);
    final sami = await users.createUser(
      name: 'Sami',
      roleId: cashierRole.id!,
      pin: '5678',
    );
    await users.remove(sami.id!);
    await users.upgradeRoles();
    expect((await preset(RolePreset.cashier)).permissions,
        defaultCashierPermissions);
  });

  test('a manager of an existing shop: every old permission, the new ones '
      'that were part of them, every list whole', () async {
    await owner();
    final managerRole = await preset(RolePreset.manager);
    await users.createUser(name: 'Mona', roleId: managerRole.id!, pin: '2222');
    await users.upgradeRoles();
    final manager = await preset(RolePreset.manager);
    for (final name in MigrationV13.managerPermissions) {
      expect(manager.allows(Permission.fromWire(name)!), isTrue, reason: name);
    }
    // …but not the four of app 2.0.0: a role somebody has gets those only
    // when the owner says so (asked when stock is switched on).
    expect(
      manager.permissions,
      defaultManagerPermissions
            .difference({...stockPermissions, Permission.openDrawer}),
    );
    expect(manager.allows(Permission.manageDevices), isFalse);
    expect(manager.allows(Permission.settings), isFalse);
    for (final area in ScopeArea.values) {
      expect(manager.scopeOf(area), DataScope.all, reason: area.wire);
    }
  });

  test('a preset the owner CHANGED and a role of the shop\'s own are mapped '
      'one to one — never reset to a default', () async {
    await owner();
    // As app 1.4.4 stored them.
    final cashierRole = await preset(RolePreset.cashier);
    await db.update(
      'roles',
      {
        'permissions': jsonEncode(['sell', 'returns', 'manageProducts']),
        'discount_max_bp': 500,
      },
      where: 'id = ?',
      whereArgs: [cashierRole.id],
    );
    final nightId = await db.insert('roles', {
      'name': 'Night shift',
      'permissions': jsonEncode(
        ['sell', 'sellOnCredit', 'manageCustomers', 'expenses', 'shifts'],
      ),
      'discount_max_bp': 0,
      'sort_order': 9,
    });

    expect(await users.upgradeRoles(), 3);

    final cashier = await preset(RolePreset.cashier);
    expect(cashier.permissions, {
      Permission.sell,
      Permission.returns,
      Permission.correctOthers,
      Permission.manageProducts,
      Permission.addProducts,
      Permission.editPrices,
      Permission.viewCustomers,
    });
    expect(cashier.discountMaxBp, 500);
    // It never opened a shift: it does not get one.
    expect(cashier.allows(Permission.shifts), isFalse);
    expect(cashier.allows(Permission.viewArchive), isFalse);

    final night = (await users.roleById(nightId))!;
    expect(night.permissions, {
      Permission.sell,
      Permission.sellOnCredit,
      Permission.sellPartial,
      Permission.manageCustomers,
      Permission.addCustomers,
      Permission.viewCustomers,
      Permission.expenses,
      Permission.manageExpenses,
      Permission.shifts,
      Permission.closeShift,
    });
    expect(night.scopeOf(ScopeArea.invoices), DataScope.all);
    expect(night.scopeOf(ScopeArea.shifts), DataScope.own);
    expect(night.name, 'Night shift');
  });

  test('a role saved by 1.4.5 is never touched again', () async {
    await users.upgradeRoles();
    final cashier = await preset(RolePreset.cashier);
    // The owner takes "close the shift" away and narrows nothing else.
    await users.saveRole(cashier.copyWith(
      permissions: {Permission.sell, Permission.shifts},
      scopes: {
        for (final area in ScopeArea.values) area: DataScope.device,
      },
    ));
    expect(await users.upgradeRoles(), 0);
    final after = await preset(RolePreset.cashier);
    expect(after.permissions, {Permission.sell, Permission.shifts});
    for (final area in ScopeArea.values) {
      expect(after.scopeOf(area), DataScope.device);
    }
  });

  test('saving a role stores and logs the scopes that changed', () async {
    await owner();
    await users.upgradeRoles();
    final cashier = await preset(RolePreset.cashier);
    await users.saveRole(cashier.copyWith(
      scopes: {
        ...cashier.scopes,
        ScopeArea.invoices: DataScope.device,
        ScopeArea.expenses: DataScope.all,
      },
    ));
    final after = await preset(RolePreset.cashier);
    expect(after.scopeOf(ScopeArea.invoices), DataScope.device);
    expect(after.scopeOf(ScopeArea.expenses), DataScope.all);
    expect(after.scopeOf(ScopeArea.shifts), DataScope.own);
    expect(after.permissions, cashier.permissions);

    final log = await db.query(
      'audit_log',
      where: 'action = ?',
      whereArgs: ['ROLE_CHANGE'],
      orderBy: 'id',
    );
    final details =
        jsonDecode(log.last['details']! as String) as Map<String, Object?>;
    expect(details['scopes'], ['invoices=device', 'expenses=all']);

    // A save that changes no scope says nothing about scopes.
    await users.saveRole(after.copyWith(
      permissions: {...after.permissions, Permission.returns},
    ));
    final next = jsonDecode(
      (await db.query(
        'audit_log',
        where: 'action = ?',
        whereArgs: ['ROLE_CHANGE'],
        orderBy: 'id',
      ))
          .last['details']! as String,
    ) as Map<String, Object?>;
    expect(next.containsKey('scopes'), isFalse);
    expect(next['on'], ['returns']);
  });

  test('A COUNTER never rewrites: its roles are the main device\'s, and it '
      'reads the old rows with what they meant', () async {
    await owner();
    final cashierRole = await preset(RolePreset.cashier);
    await users.createUser(name: 'Sami', roleId: cashierRole.id!, pin: '5678');
    await db.update(
      'local_state',
      {
        'role': 'C',
        'device_no': 1,
        'ro_mask': SyncSchema.clientReadOnlyMask,
      },
      where: 'id = 1',
    );
    final before = await logged();
    expect(await users.upgradeRoles(), 0);
    expect(await logged(), before);
    expect(await stored(RolePreset.cashier), MigrationV13.cashierPermissions);
    // Read through the mapping all the same.
    final cashier = await preset(RolePreset.cashier);
    expect(cashier.allows(Permission.debtPayments), isTrue);
    expect(cashier.allows(Permission.viewDebts), isTrue);
    expect(cashier.allows(Permission.closeShift), isTrue);
  });
}
