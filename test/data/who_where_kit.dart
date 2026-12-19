import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/expense.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';
import 'device_reports_kit.dart';
import 'profit_test_kit.dart' show returnOfLine;

/// ONE DAY OF A SHOP WITH THREE DEVICES AND THREE USERS — what the lists
/// that say who and where (app 1.4.5) are tested against, small enough to
/// work out by hand. Wednesday 25 November 2026; pounds, no decimals.
///
/// Every row is written by the app's own repositories while the database IS
/// that device (`DeviceStage`) and that user is signed in
/// (`local_state.user_id`): the stamps are the ones the real code writes.
///
/// | invoice | device | user  | when        | total  |                     |
/// |---------|--------|-------|-------------|--------|---------------------|
/// | F       | 1      | Mona  | 24th 12:00  |  8,000 |                     |
/// | A       | 0      | Tarek | 10:00       | 16,000 | return R2 (Tarek, 0)|
/// | C       | 1      | Sami  | 10:30       |  8,000 |                     |
/// | B       | 0      | Sami  | 11:00       |  3,000 | Ahmad, on credit    |
/// | D       | 1      | Mona  | 11:30       |  6,000 | VOIDED by Tarek     |
/// | E       | 1      | Mona  | 12:30       | 16,000 | return R1 (Sami, 1) |
/// | G       | 2      | Tarek | 17:00       |  8,000 | Ahmad, 1,000 paid   |
///
/// Returns: R1 13:00 (device 1, Sami, 8,000 of E); R2 13:30 (device 0,
/// Tarek, 8,000 of A).
/// Ahmad's ledger: the debt of B, 3,000 (0, Sami); a payment of 2,000 at
/// 14:00 (1, Mona); the debt of G, 7,000 (2, Tarek); a manual debt of 1,500
/// at 18:00 (0, Tarek) — he owes 9,500.
/// Expenses: X1 12:00 1,000 from the drawer (0, Tarek); X2 15:00 500
/// (1, Sami); X3 15:30 700 (1, Mona).
///
/// The users: Tarek the Owner, Mona a Manager, Sami a Cashier — with the
/// preset roles as the app has them from its first start.
class WhoWhereShop {
  WhoWhereShop._(this.shop)
      : stage = DeviceStage(shop.db),
        sync = SyncRepository(shop.db);

  final TestShop shop;
  final DeviceStage stage;
  final SyncRepository sync;

  Database get db => shop.db;

  late final AppUser tarek;
  late final AppUser sami;
  late final AppUser mona;

  late final Invoice a, b, c, d, e, f, g;
  late final InvoiceReturn r1, r2;
  late final DebtEntry payment;
  late final DebtEntry manual;
  late final int x1, x2, x3;

  static final day = DateTime(2026, 11, 25);
  static final nextDay = DateTime(2026, 11, 26);
  static DateTime at(int hour, [int minute = 0]) =>
      DateTime(2026, 11, 25, hour, minute);

  /// Runs [work] on device [device] with [user] signed in.
  Future<T> by<T>(AppUser user, int device, Future<T> Function() work) async {
    await sync.setCurrentUser(user.id);
    try {
      return device == 0 ? await work() : await stage.as(device, work);
    } finally {
      await sync.setCurrentUser(null);
    }
  }

  Future<int> _spend(int amount, DateTime at, {bool fromDrawer = false}) async {
    final expenses = ExpenseRepository(db);
    final rent = (await expenses.categories()).first;
    return expenses.add(
      ExpenseDraft(
        categoryId: rent.id!,
        amountMinor: amount,
        currencyCode: 'SYP',
        spentAt: at,
        fromDrawer: fromDrawer,
      ),
    );
  }

  /// Changes a preset role the way the Owner does in the matrix.
  Future<void> setRole(
    String presetKey, {
    Set<Permission> add = const {},
    Set<Permission> without = const {},
    Map<ScopeArea, DataScope> scopes = const {},
  }) async {
    final users = UserRepository(db);
    final role =
        (await users.roles()).firstWhere((r) => r.presetKey == presetKey);
    await users.saveRole(
      role.copyWith(
        permissions: {...role.permissions, ...add}.difference(without),
        scopes: {...role.scopes, ...scopes},
      ),
    );
  }

  /// Takes Mona off the users: her rows stay, and keep her name.
  Future<void> removeMona() => UserRepository(db).remove(mona.id!);

  static Future<WhoWhereShop> seed() async {
    final world = WhoWhereShop._(await TestShop.open());
    await world._seed();
    return world;
  }

  Future<void> _seed() async {
    final users = UserRepository(db);
    await PinRepository(SettingsRepository(db)).set('1234');
    await users.upgradeRoles();
    tarek = await users.createPrimaryOwner(name: 'Tarek');
    final roles = await users.roles();
    Role role(String preset) => roles.firstWhere((r) => r.presetKey == preset);
    mona = await users.createUser(
      name: 'Mona',
      roleId: role(RolePreset.manager).id!,
      pin: '2222',
    );
    sami = await users.createUser(
      name: 'Sami',
      roleId: role(RolePreset.cashier).id!,
      pin: '5678',
    );

    f = await by(
      mona,
      1,
      () => shop.sell([shop.sugar()], at: DateTime(2026, 11, 24, 12)),
    );
    a = await by(tarek, 0, () => shop.sell([shop.sugar(qty: 2000)], at: at(10)));
    c = await by(sami, 1, () => shop.sell([shop.sugar()], at: at(10, 30)));
    b = await by(
      sami,
      0,
      () => shop.sell([shop.tea()], customer: true, paid: 0, at: at(11)),
    );
    d = await by(mona, 1, () => shop.sell([shop.tea(qty: 2000)], at: at(11, 30)));
    await by(
      tarek,
      1,
      () => shop.corrections
          .voidInvoice(d.id!, reason: 'wrong item', now: at(11, 45)),
    );
    x1 = await by(tarek, 0, () => _spend(1000, at(12), fromDrawer: true));
    e = await by(
      mona,
      1,
      () => shop.sell([shop.sugar(qty: 2000)], at: at(12, 30)),
    );
    r1 = await by(
      sami,
      1,
      () => shop.corrections.saveReturn(returnOfLine(e, 0, 1000), now: at(13)),
    );
    r2 = await by(
      tarek,
      0,
      () => shop.corrections
          .saveReturn(returnOfLine(a, 0, 1000), now: at(13, 30)),
    );
    payment = await by(
      mona,
      1,
      () => shop.debts.recordPayment(
        customerId: shop.ahmad,
        amountMinor: 2000,
        currencyCode: 'SYP',
        currencyDecimals: 0,
        baseCode: 'SYP',
        baseDecimals: 0,
        at: at(14),
      ),
    );
    x2 = await by(sami, 1, () => _spend(500, at(15)));
    x3 = await by(mona, 1, () => _spend(700, at(15, 30)));
    g = await by(
      tarek,
      2,
      () => shop.sell([shop.sugar()], customer: true, paid: 1000, at: at(17)),
    );
    manual = await by(
      tarek,
      0,
      () => shop.debts.addManualDebt(
        customerId: shop.ahmad,
        amountBaseMinor: 1500,
        at: at(18),
      ),
    );
  }

  Future<void> close() => shop.close();
}
