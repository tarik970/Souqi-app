import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/migrations/migration_v13.dart';
import 'package:souqi/domain/models/permission.dart';

/// PERMISSIONS V2 (app 1.4.5) — the model alone: the matrix and its
/// groups, how a role is stored, and how a role stored by app 1.3.0 – 1.4.4
/// is read so that NOBODY LOSES WHAT THEY COULD DO.
void main() {
  group('the matrix', () {
    test('the names of app 1.3.0 keep their order; the new ones follow', () {
      expect(
        [for (final p in Permission.values) p.wire],
        [
          'sell',
          'discount',
          'changePrice',
          'sellBelowCost',
          'sellOnCredit',
          'debtPayments',
          'debtAdjust',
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
          'manageShifts',
          'settings',
          'backupRestore',
          'manageUsers',
          // app 1.4.5
          'sellPartial',
          'viewDebts',
          'viewCustomers',
          'addCustomers',
          'addProducts',
          'editPrices',
          'manageExpenses',
          'closeShift',
          'manageDevices',
          // app 1.4.6
          'correctOthers',
          // app 2.0.0
          'viewStock',
          'countStock',
          'adjustStock',
          'sellBelowStock',
          // app 2.0.1
          'receivePurchases',
          'manageSuppliers',
          'paySuppliers',
          // app 2.0.2
          'transferStock',
          'approveStocktake',
          // app 2.0.4
          'viewActivityLog',
          // app 2.0.5
          'openDrawer',
        ],
      );
      // A name is what is stored: none twice.
      expect({for (final p in Permission.values) p.wire}.length,
          Permission.values.length);
      for (final permission in Permission.values) {
        expect(Permission.fromWire(permission.wire), permission);
        // Never a name that could be read as a mark or a scope.
        expect(permission.wire.startsWith('@'), isFalse);
        expect(permission.wire.contains('.'), isFalse);
        expect(permission.wire.contains('='), isFalse);
      }
      expect(Permission.fromWire('nothing'), isNull);
      expect(Permission.fromWire(null), isNull);
    });

    test('every permission is in exactly one group of the role editor', () {
      final seen = <Permission>[];
      for (final group in PermissionGroup.values) {
        expect(permissionGroups[group], isNotEmpty, reason: group.name);
        seen.addAll(permissionGroups[group]!);
      }
      expect(seen.length, Permission.values.length);
      expect(seen.toSet(), Permission.values.toSet());
    });

    test('what the request asks a permission for has one', () {
      // "sell cash / credit / partial, discount, payments, returns, voids,
      // expenses, shifts (open/close/count), customers (view/add/edit),
      // debts, products (add/edit/price), card codes, statistics/profit,
      // invoices page, settings, users, backup, devices."
      const asked = {
        Permission.sell,
        Permission.sellOnCredit,
        Permission.sellPartial,
        Permission.discount,
        Permission.debtPayments,
        Permission.returns,
        Permission.voidInvoices,
        Permission.expenses,
        Permission.shifts,
        Permission.closeShift,
        Permission.viewCustomers,
        Permission.addCustomers,
        Permission.manageCustomers,
        Permission.viewDebts,
        Permission.addProducts,
        Permission.manageProducts,
        Permission.editPrices,
        Permission.cardCodes,
        Permission.viewStatistics,
        Permission.viewCostProfit,
        Permission.viewArchive,
        Permission.settings,
        Permission.manageUsers,
        Permission.backupRestore,
        Permission.manageDevices,
        // app 2.0.0
        Permission.viewStock,
        Permission.countStock,
        Permission.adjustStock,
        Permission.sellBelowStock,
        // app 2.0.1
        Permission.receivePurchases,
        Permission.manageSuppliers,
        Permission.paySuppliers,
        // app 2.0.2
        Permission.transferStock,
        Permission.approveStocktake,
        // app 2.0.4
        Permission.viewActivityLog,
      };
      expect(Permission.values.toSet().containsAll(asked), isTrue);
    });

    test('the owner\'s part of the app and the catalogue switch', () {
      expect(ownerAreaPermissions, {
        Permission.settings,
        Permission.manageUsers,
        Permission.backupRestore,
        Permission.manageDevices,
        Permission.deleteInvoices,
        Permission.bulkPriceCost,
        Permission.approveStocktake,
        Permission.viewActivityLog,
      });
      expect(catalogPermissions, {
        Permission.addProducts,
        Permission.manageProducts,
        Permission.editPrices,
      });
      // Selling is never the owner's alone.
      for (final permission in permissionGroups[PermissionGroup.selling]!) {
        expect(ownerAreaPermissions.contains(permission), isFalse);
        expect(catalogPermissions.contains(permission), isFalse);
      }
    });

    test('the lists a role sees in part, and how much', () {
      expect([for (final a in ScopeArea.values) a.wire],
          ['invoices', 'returns', 'payments', 'shifts', 'expenses', 'stock']);
      // The stock (app 2.0.2): every place, or this device's.
      expect(ScopeArea.stock.choices, [DataScope.all, DataScope.device]);
      expect(ScopeArea.invoices.choices, DataScope.values);
      expect([for (final s in DataScope.values) s.wire],
          ['all', 'device', 'own']);
      for (final area in ScopeArea.values) {
        expect(ScopeArea.fromWire(area.wire), area);
      }
      for (final scope in DataScope.values) {
        expect(DataScope.fromWire(scope.wire), scope);
      }
      expect(ScopeArea.fromWire('x'), isNull);
      expect(DataScope.fromWire('x'), isNull);
    });
  });

  group('the roles a new shop starts with', () {
    test('Cashier: sells for cash, sees their own invoices, opens and closes '
        'their own shift — nothing else', () {
      expect(defaultCashierPermissions, {
        Permission.sell,
        Permission.viewArchive,
        Permission.shifts,
        Permission.closeShift,
      });
      for (final area in ScopeArea.values) {
        expect(
          defaultCashierScopes[area],
          area == ScopeArea.stock ? DataScope.device : DataScope.own,
          reason: area.name,
        );
      }
      expect(RoleGrants.defaultDiscountOf(RolePreset.cashier), 0);
    });

    test('Manager: everything but deleting invoices, cost and profit, the '
        'settings, backup, the users and the devices; every list whole', () {
      expect(
        Permission.values.toSet().difference(defaultManagerPermissions),
        {
          Permission.deleteInvoices,
          Permission.viewCostProfit,
          Permission.settings,
          Permission.backupRestore,
          Permission.manageUsers,
          Permission.manageDevices,
          // (App 2.0.4: the owner gives it, and says whose lines.)
          Permission.viewActivityLog,
        },
      );
      for (final area in ScopeArea.values) {
        expect(defaultManagerScopes[area], DataScope.all, reason: area.name);
      }
      expect(RoleGrants.defaultDiscountOf(RolePreset.manager), fullDiscountBp);
    });

    test('the Owner may do and see everything whatever is stored', () {
      const owner = Role(presetKey: RolePreset.owner, scopes: {
        ScopeArea.invoices: DataScope.own,
      });
      for (final permission in Permission.values) {
        expect(owner.allows(permission), isTrue);
      }
      for (final area in ScopeArea.values) {
        expect(owner.scopeOf(area), DataScope.all);
      }
      expect(owner.maxDiscountBp, fullDiscountBp);
      expect(RoleGrants.defaultsOf(RolePreset.owner), isNull);
      expect(RoleGrants.defaultsOf(null), isNull);
    });
  });

  group('how a role is stored', () {
    test('one JSON list: the mark, the permissions in the order of the '
        'matrix, the scope of every list', () {
      final stored = Role.encodePermissions(
        {Permission.closeShift, Permission.sell, Permission.viewArchive},
        {ScopeArea.invoices: DataScope.own, ScopeArea.shifts: DataScope.device},
      );
      expect(jsonDecode(stored), [
        '@v2',
        '@v2.1',
        '@v2.2',
        '@v2.3',
        '@v2.4',
        '@v2.5',
        'sell',
        'viewArchive',
        'closeShift',
        'scope.invoices=own',
        'scope.returns=all',
        'scope.payments=all',
        'scope.shifts=device',
        'scope.expenses=all',
        'scope.stock=all',
        'scope.activity=all',
      ]);
    });

    test('the activity log (app 2.0.4): everything, one device, one user, '
        'their own — written and read; a word of a newer app shows only '
        'their own', () {
      for (final scope in [
        ActivityScope.all,
        ActivityScope.own,
        ActivityScope.device(0),
        ActivityScope.device(3),
        ActivityScope.user('9f3c'),
      ]) {
        final stored = Role.encodePermissions(
          {Permission.viewActivityLog},
          const {},
          scope,
        );
        expect(RoleGrants.decode(stored).activity, scope);
        expect(ActivityScope.fromWire(scope.wire), scope);
      }
      expect(ActivityScope.device(3).deviceNo, 3);
      expect(ActivityScope.user('9f3c').userUuid, '9f3c');
      expect(ActivityScope.all.deviceNo, isNull);
      expect(
        RoleGrants.decode('["@v2","scope.activity=group:4"]').activity,
        ActivityScope.own,
      );
    });

    test('nobody opens the drawer by the update (app 2.0.5), a new Manager '
        'does, a Cashier asks', () {
      final old = RoleGrants.decode(
        '["@v2","@v2.1","@v2.2","@v2.3","@v2.4","sell","cashInOut"]',
      );
      expect(old.permissions.contains(Permission.openDrawer), isFalse);
      expect(defaultManagerPermissions.contains(Permission.openDrawer), isTrue);
      expect(defaultCashierPermissions.contains(Permission.openDrawer), isFalse);
    });

    test('nobody gains the activity log by the update: it was the owner\'s, '
        'also for a role that opens the settings', () {
      final old = RoleGrants.decode(
        '["@v2","@v2.4","sell","settings","scope.invoices=all"]',
      );
      expect(old.permissions.contains(Permission.viewActivityLog), isFalse);
      const role = Role(
        permissions: {Permission.settings},
        activity: ActivityScope.all,
      );
      expect(role.activityScope, isNull);
      expect(
        const Role(
          permissions: {Permission.viewActivityLog},
          activity: ActivityScope.own,
        ).activityScope,
        ActivityScope.own,
      );
      expect(
        const Role(presetKey: RolePreset.owner, activity: ActivityScope.own)
            .activityScope,
        ActivityScope.all,
      );
    });

    test('what is written is what is read, for every permission and scope',
        () {
      for (final permission in Permission.values) {
        for (final scope in DataScope.values) {
          final scopes = {for (final a in ScopeArea.values) a: scope};
          final read = RoleGrants.decode(
            Role.encodePermissions({permission}, scopes),
          );
          expect(read.v2, isTrue);
          expect(read.permissions, {permission});
          for (final area in ScopeArea.values) {
            expect(read.scopeOf(area), scope);
          }
        }
      }
      final all = RoleGrants.decode(
        Role.encodePermissions(Permission.values.toSet()),
      );
      expect(all.permissions, Permission.values.toSet());
      final none = RoleGrants.decode(Role.encodePermissions(const {}));
      expect(none.permissions, isEmpty);
      expect(none.v2, isTrue);
    });

    test('a 1.4.5 list (no `@v2.1`) that returns or voids and sees more than '
        'its own invoices could correct others\' sales: it still can — one '
        'that sees its own only could not, and a 1.4.6 list is read as '
        'written', () {
      Set<Permission> read(List<String> stored) =>
          RoleGrants.decode(jsonEncode(stored)).permissions;
      for (final right in ['returns', 'voidInvoices']) {
        for (final scope in ['all', 'device']) {
          expect(
            read(['@v2', 'sell', right, 'scope.invoices=$scope']),
            contains(Permission.correctOthers),
            reason: '$right, $scope',
          );
        }
        expect(
          read(['@v2', 'sell', right, 'scope.invoices=own']),
          isNot(contains(Permission.correctOthers)),
        );
        // The owner took it away in 1.4.6.
        expect(
          read(['@v2', '@v2.1', 'sell', right, 'scope.invoices=all']),
          isNot(contains(Permission.correctOthers)),
        );
      }
      expect(
        read(['@v2', 'sell', 'scope.invoices=all']),
        isNot(contains(Permission.correctOthers)),
      );
    });

    test('a v2 list is read as written: nothing is added to it', () {
      // The owner took "close the shift" away from a role that opens one:
      // it stays away (a v1 list would get it back).
      final read = RoleGrants.decode(jsonEncode(['@v2', 'shifts', 'sell']));
      expect(read.permissions, {Permission.shifts, Permission.sell});
      // A scope that was not written: the whole list.
      expect(read.scopeOf(ScopeArea.invoices), DataScope.all);
      // …even on a preset with exactly the old Cashier's list.
      final cashier = RoleGrants.decode(
        jsonEncode(['@v2', 'sell', 'debtPayments', 'shifts']),
        presetKey: RolePreset.cashier,
        discountMaxBp: 0,
      );
      expect(cashier.permissions,
          {Permission.sell, Permission.debtPayments, Permission.shifts});
    });

    test('names of a newer app, broken tokens and text that is no list are '
        'left out — never a crash, never a permission', () {
      final read = RoleGrants.decode(jsonEncode([
        '@v2',
        'sell',
        'somethingNew',
        'scope.invoices=own',
        'scope.moon=all',
        'scope.returns=everything',
        'scope.broken',
        7,
        null,
      ]));
      expect(read.permissions, {Permission.sell});
      expect(read.scopeOf(ScopeArea.invoices), DataScope.own);
      expect(read.scopeOf(ScopeArea.returns), DataScope.all);

      for (final text in <String?>[null, '', 'sell', '{"sell":1}', '[', '7']) {
        final nothing = RoleGrants.decode(text);
        expect(nothing.permissions.contains(Permission.sell), isFalse,
            reason: '$text');
        expect(nothing.permissions.contains(Permission.settings), isFalse,
            reason: '$text');
      }
      expect(Role.decodePermissions('not json').contains(Permission.sell),
          isFalse);
    });
  });

  group('a role stored by app 1.3.0 – 1.4.4 (no mark)', () {
    Set<Permission> read(Set<Permission> v1) => RoleGrants.decode(
          jsonEncode([for (final p in v1) p.wire]),
        ).permissions;

    test('keeps every permission it had', () {
      final old = Permission.values.take(24).toSet();
      for (final permission in old) {
        expect(read({permission}).contains(permission), isTrue,
            reason: permission.name);
      }
      expect(read(old).containsAll(old), isTrue);
    });

    test('gets the new permission of each part that left an old one', () {
      // What each old permission covered then, in today's permissions.
      const meant = <Permission, Set<Permission>>{
        Permission.sellOnCredit: {Permission.sellPartial},
        Permission.debtPayments: {Permission.viewDebts},
        Permission.manageCustomers: {Permission.addCustomers},
        Permission.manageProducts: {
          Permission.addProducts,
          Permission.editPrices,
        },
        Permission.expenses: {Permission.manageExpenses},
        Permission.shifts: {Permission.closeShift},
        // (App 1.4.6.) Every invoice was open to them.
        Permission.returns: {Permission.correctOthers},
        Permission.voidInvoices: {Permission.correctOthers},
      };
      for (final permission in Permission.values.take(24)) {
        expect(
          read({permission}),
          {
            permission,
            // The customers page had no permission: everybody opened it.
            Permission.viewCustomers,
            ...?meant[permission],
          },
          reason: permission.name,
        );
      }
      // A role with nothing still opens the customers page, as it did.
      expect(read(const {}), {Permission.viewCustomers});
    });

    test('never gets a permission it could not use before', () {
      // The devices were the Owner's alone: no old role gets them.
      final everythingOld = read(Permission.values.take(24).toSet());
      expect(everythingOld.contains(Permission.manageDevices), isFalse);
      // A cashier who only sold gets no credit, no debts, no catalogue.
      final seller = read({Permission.sell});
      expect(seller, {Permission.sell, Permission.viewCustomers});
    });

    test('saw every list whole — the shifts only with "manage shifts"', () {
      final plain = RoleGrants.fromV1({Permission.sell, Permission.shifts});
      for (final area in ScopeArea.values) {
        expect(
          plain.scopeOf(area),
          area == ScopeArea.shifts ? DataScope.own : DataScope.all,
          reason: area.name,
        );
      }
      final manager = RoleGrants.fromV1({Permission.manageShifts});
      expect(manager.scopeOf(ScopeArea.shifts), DataScope.all);
      expect(plain.v2, isFalse);
    });

    final v1Cashier = jsonEncode([for (final p in v1CashierPermissions) p.wire]);
    final v1Manager = jsonEncode([for (final p in v1ManagerPermissions) p.wire]);

    test('the presets schema 13 wrote are exactly the old lists', () {
      expect(v1CashierPermissions,
          {Permission.sell, Permission.debtPayments, Permission.shifts});
      expect(v1ManagerPermissions.length, 19);
      expect(
        {for (final name in MigrationV13.cashierPermissions) name},
        {for (final p in v1CashierPermissions) p.wire},
      );
      expect(
        {for (final name in MigrationV13.managerPermissions) name},
        {for (final p in v1ManagerPermissions) p.wire},
      );
      // Every old permission but the five the Manager never had.
      expect(
        Permission.values.take(24).toSet().difference(v1ManagerPermissions),
        {
          Permission.deleteInvoices,
          Permission.viewCostProfit,
          Permission.settings,
          Permission.backupRestore,
          Permission.manageUsers,
        },
      );
    });

    test('an untouched preset NOBODY has becomes today\'s default', () {
      final cashier = RoleGrants.decode(
        v1Cashier,
        presetKey: RolePreset.cashier,
        discountMaxBp: 0,
        inUse: false,
      );
      expect(cashier.permissions, defaultCashierPermissions);
      for (final area in ScopeArea.values) {
        expect(
          cashier.scopeOf(area),
          area == ScopeArea.stock ? DataScope.device : DataScope.own,
        );
      }
      final manager = RoleGrants.decode(
        v1Manager,
        presetKey: RolePreset.manager,
        discountMaxBp: fullDiscountBp,
        inUse: false,
      );
      expect(manager.permissions, defaultManagerPermissions);
    });

    test('an untouched preset SOMEBODY has is exactly what it meant: '
        'nothing lost — and nothing new shown to a cashier who works in the '
        'shop today', () {
      final cashier = RoleGrants.decode(
        v1Cashier,
        presetKey: RolePreset.cashier,
        discountMaxBp: 0,
      );
      expect(cashier.permissions, {
        // what it had
        Permission.sell,
        Permission.debtPayments,
        Permission.shifts,
        // what those meant
        Permission.viewDebts,
        Permission.viewCustomers,
        Permission.closeShift,
      });
      // Not today's default on top: the invoices page was never theirs.
      expect(cashier.permissions.contains(Permission.viewArchive), isFalse);
      // Every invoice, return and payment they could open from a
      // customer's page or account they still open; the shifts were their
      // own.
      expect(cashier.scopeOf(ScopeArea.payments), DataScope.all);
      expect(cashier.scopeOf(ScopeArea.invoices), DataScope.all);
      expect(cashier.scopeOf(ScopeArea.returns), DataScope.all);
      expect(cashier.scopeOf(ScopeArea.expenses), DataScope.all);
      expect(cashier.scopeOf(ScopeArea.shifts), DataScope.own);
      expect(cashier.v2, isFalse);

      final manager = RoleGrants.decode(
        v1Manager,
        presetKey: RolePreset.manager,
        discountMaxBp: fullDiscountBp,
      );
      // (The stock permissions of 2.0.0 the owner gives: asked once. The
      // cash drawer of 2.0.5 as well.)
      expect(
        manager.permissions,
        defaultManagerPermissions
            .difference({...stockPermissions, Permission.openDrawer}),
      );
      for (final area in ScopeArea.values) {
        expect(manager.scopeOf(area), DataScope.all, reason: area.name);
      }
    });

    test('a preset the owner changed is only mapped, never reset', () {
      // One permission more than the preset had.
      final more = RoleGrants.decode(
        jsonEncode(['sell', 'debtPayments', 'shifts', 'returns']),
        presetKey: RolePreset.cashier,
        discountMaxBp: 0,
        inUse: false,
      );
      expect(more.permissions, {
        Permission.sell,
        Permission.debtPayments,
        Permission.shifts,
        Permission.returns,
        Permission.correctOthers,
        Permission.viewDebts,
        Permission.viewCustomers,
        Permission.closeShift,
      });
      // One less.
      final less = RoleGrants.decode(
        jsonEncode(['sell', 'shifts']),
        presetKey: RolePreset.cashier,
        discountMaxBp: 0,
        inUse: false,
      );
      expect(less.permissions.contains(Permission.debtPayments), isFalse);
      expect(less.permissions.contains(Permission.viewArchive), isFalse);
      // Only the largest discount changed: still the owner's own role.
      final discount = RoleGrants.decode(
        v1Cashier,
        presetKey: RolePreset.cashier,
        discountMaxBp: 500,
        inUse: false,
      );
      expect(discount.permissions.contains(Permission.debtPayments), isTrue);
      expect(discount.permissions.contains(Permission.viewArchive), isFalse);
    });

    test('a role of the shop\'s own is mapped, whoever has it', () {
      for (final inUse in [true, false]) {
        final own = RoleGrants.decode(
          v1Cashier,
          discountMaxBp: 0,
          inUse: inUse,
        );
        expect(own.permissions.contains(Permission.debtPayments), isTrue);
        expect(own.permissions.contains(Permission.viewArchive), isFalse);
      }
    });

    test('Role.fromMap reads a row of either age', () {
      final old = Role.fromMap({
        'id': 3,
        'preset_key': RolePreset.cashier,
        'permissions': v1Cashier,
        'discount_max_bp': 0,
        'is_active': 1,
        'sort_order': 2,
      });
      expect(old.allows(Permission.debtPayments), isTrue);
      expect(old.allows(Permission.viewDebts), isTrue);
      expect(old.allows(Permission.sellOnCredit), isFalse);
      expect(old.allows(Permission.viewArchive), isFalse);
      expect(old.scopeOf(ScopeArea.invoices), DataScope.all);
      expect(old.scopeOf(ScopeArea.shifts), DataScope.own);

      final fresh = Role.fromMap(
        {
          'id': 3,
          'preset_key': RolePreset.cashier,
          'permissions': v1Cashier,
          'discount_max_bp': 0,
        },
        inUse: false,
      );
      expect(fresh.permissions, defaultCashierPermissions);

      // Written back, it is a v2 row that reads the same.
      final again = Role.fromMap({...old.toRow(), 'id': 3});
      expect(again.permissions, old.permissions);
      for (final area in ScopeArea.values) {
        expect(again.scopeOf(area), old.scopeOf(area));
      }
      expect((old.toRow()['permissions']! as String).contains('"@v2"'), isTrue);
    });
  });

  group('a role', () {
    test('copyWith keeps the scopes unless told', () {
      const role = Role(
        permissions: {Permission.sell},
        scopes: {ScopeArea.invoices: DataScope.device},
      );
      expect(
        role.copyWith(permissions: {Permission.returns}).scopeOf(
              ScopeArea.invoices,
            ),
        DataScope.device,
      );
      expect(
        role.copyWith(scopes: {ScopeArea.invoices: DataScope.own}).scopeOf(
              ScopeArea.invoices,
            ),
        DataScope.own,
      );
      // A list the role says nothing about: whole.
      expect(role.scopeOf(ScopeArea.expenses), DataScope.all);
      expect(role.grants.permissions, {Permission.sell});
    });
  });
}
