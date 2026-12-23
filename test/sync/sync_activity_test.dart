import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/repositories/activity_repository.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/activity.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'ops_14d.dart';
import 'simulator.dart';

/// THE ACTIVITY LOG OF A SHOP WITH SEVERAL DEVICES (app 2.0.4): every
/// device's lines reach the main device like its other papers — whose they
/// are, about whom, how much — and nobody takes one back.
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;
  late SimShop shop;
  late SimDevice two;
  late String tea;
  late String ahmad;

  setUp(() async {
    sim = await Sim.open();
    shop = SimShop(sim);
    // (So that the ids of the devices differ.)
    await shop.customer(sim.hub, 'Somebody');
    tea = await shop.product(sim.hub, 'Tea');
    ahmad = await shop.customer(sim.hub, 'Ahmad');
    await PinRepository(SettingsRepository(sim.hub.db)).set('1234');
    final users = UserRepository(sim.hub.db);
    await users.createPrimaryOwner(name: 'Rami');
    await users.createUser(
      name: 'Sami',
      roleId: (await users.roles())
          .firstWhere((r) => r.presetKey == RolePreset.cashier)
          .id!,
      pin: '3333',
    );
    two = await sim.join('Counter 2');
    await sim.sync(two);
  });
  tearDown(() => sim.close());

  Future<int> user(SimDevice device, String name) async =>
      (await UserRepository(device.db).users())
          .firstWhere((u) => u.name == name)
          .id!;

  Future<List<AuditEntry>> on(SimDevice device, ActivityFilter filter) async =>
      (await ActivityRepository(device.db).page(filter)).entries;

  test('what a counter did while it was away: on the main device after the '
      'next connection, with its user, its customer, its product, its amount, '
      'at the time it was done', () async {
    await SyncRepository(two.db).setCurrentUser(await user(two, 'Sami'));
    final sale = await shop.sell(two, {tea: 3}, customer: ahmad, paid: 1000);
    await shop.voidSale(two, sale.uuid,
        reason: 'wrong customer', connected: false);
    await UserRepository(two.db).verifyPin(await user(two, 'Rami'), '9999');
    await SyncRepository(two.db).setCurrentUser(null);
    final there = await on(two, const ActivityFilter(deviceNo: 1));
    expect(there, isNotEmpty);
    // (Its joining is the main device's own line about it.)
    expect(
      [
        for (final e in await on(sim.hub, const ActivityFilter(deviceNo: 1)))
          e.action,
      ],
      [AuditAction.deviceJoin.db],
    );

    await sim.sync(two);
    final here = await on(sim.hub, const ActivityFilter(deviceNo: 1));
    String line(AuditEntry e) => '${e.createdAt.millisecondsSinceEpoch} ${e.action} '
        '${e.userName} ${e.amountMinor} ${e.details}';
    expect(
      [
        for (final e in here)
          if (e.action != AuditAction.deviceJoin.db) line(e),
      ],
      [
        for (final e in there)
          if (e.action != AuditAction.deviceJoin.db) line(e),
      ],
    );

    final customer = await SimShop.idOf(sim.hub, 'customers', ahmad);
    final sold = here.singleWhere((e) => e.action == AuditAction.sale.db);
    expect(sold.customerId, customer);
    expect(sold.userName, 'Sami');
    expect(sold.entityId, await SimShop.idOf(sim.hub, 'invoices', sale.uuid));
    // Every way of looking for it works on the main device.
    final product = await SimShop.idOf(sim.hub, 'products', tea);
    for (final filter in [
      ActivityFilter(customerId: customer),
      ActivityFilter(productId: product),
      ActivityFilter(userId: await user(sim.hub, 'Sami')),
      const ActivityFilter(text: 'ahmad'),
      const ActivityFilter(minAmount: 3000, maxAmount: 3000),
    ]) {
      expect(
        [for (final e in await on(sim.hub, filter)) e.id],
        contains(sold.id),
        reason: '${filter.customerId} ${filter.productId} ${filter.text}',
      );
    }
    // The wrong PIN is about the one it was tried for.
    expect(
      [
        for (final e in await on(
            sim.hub,
            ActivityFilter(
                userId: await user(sim.hub, 'Rami'),
                kind: ActivityKind.signIns)))
          e.action,
      ],
      contains(AuditAction.pinFailed.db),
    );
  });

  test('cut off in the middle, connected again: no line is lost and none comes '
      'twice', () async {
    for (var i = 0; i < 12; i++) {
      await shop.sell(two, {tea: 1});
    }
    await sim.sync(two, cutClientAfter: 4);
    await sim.sync(two);
    await sim.sync(two);
    expect(
      await on(sim.hub,
          const ActivityFilter(deviceNo: 1, kind: ActivityKind.sales)),
      hasLength(12),
    );
  });

  test('NOBODY TAKES A LINE BACK, on a counter either', () async {
    await shop.sell(two, {tea: 1});
    for (final device in [two, sim.hub]) {
      await expectLater(device.db.delete('audit_log'),
          throwsA(isA<DatabaseException>()));
      await expectLater(
        device.db.update('audit_log', {'details': null}),
        throwsA(isA<DatabaseException>()),
      );
    }
    await sim.sync(two);
    expect(
      await on(sim.hub,
          const ActivityFilter(deviceNo: 1, kind: ActivityKind.sales)),
      hasLength(1),
    );
  });

  test('OUT OF REACH: a sale says for how long the counter has not heard from '
      'the main device — not when it has just now', () async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    Future<Object?> minutes() async {
      await shop.sell(two, {tea: 1});
      return (await AuditRepository(two.db).list())
          .firstWhere((e) => e.action == AuditAction.sale.db)
          .details['offline_minutes'];
    }

    Future<void> heard(int minutesAgo) async {
      for (final key in [SyncStore.lastSyncAt, SyncStore.hubLiveAt]) {
        await SyncStore(two.db).write(key, now - minutesAgo * 60000);
      }
    }

    await heard(5);
    expect(await minutes(), isNull);
    await heard(200);
    expect(await minutes(), 200);
  });
}
