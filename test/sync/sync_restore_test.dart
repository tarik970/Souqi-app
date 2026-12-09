import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/core/backup/backup_crypto.dart';
import 'package:souqi/data/backup/backup_service.dart';
import 'package:souqi/data/backup/restore_journal.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/counter_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/code_leases.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/hub_restore.dart';
import 'package:souqi/data/sync/reconcile.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'ops_14d.dart';
import 'sim_cards.dart';
import 'simulator.dart';

/// RESTORING A BACKUP ON THE SHOP'S MAIN DEVICE (app 1.4.3, design §12.2),
/// against the simulator — the app's own backup, restore and sync.
///
/// THE LAW: after the restore the device is STILL the shop's main device
/// (its role, the shop, the devices and their keys are the live ones), the
/// epoch is one higher, no document number is ever given twice, and every
/// device brings back at its next connection what it holds that the backup
/// lacked. Lost is only what no other device ever saw. Until every device
/// has done so, no card is sold or handed out on the main device.
void main() {
  setUpAll(sqfliteFfiInit);

  const password = 'souq-2026';

  late Sim sim;
  late SimShop shop;
  late SimCards cards;
  late SimDevice c2;
  late SimDevice c3;
  late String sugar;
  late String card;

  Future<int> count(Database db, String table, [String? where]) async =>
      (await db.rawQuery(
        'SELECT COUNT(*) AS n FROM $table ${where == null ? '' : 'WHERE $where'}',
      ))
          .first['n']! as int;

  BackupService service(SimDevice device) => BackupService(
        factory: databaseFactoryFfi,
        keys: device.keys,
        workDir: () async => Directory(p.join(sim.root.path, 'work', device.name)),
      );

  /// A backup of [device] as the app makes it.
  Future<CreatedBackup> backup(SimDevice device, String name) async =>
      service(device).create(
        device.db,
        key: await newBackupKey(password, iterations: 1000),
        appVersion: Sim.appVersion,
        outPath: p.join(sim.root.path, 'out', '$name.souqi'),
      );

  /// THE RESTORE as the app runs it on [device] — and the start that
  /// follows it (`AppStart.load`).
  Future<void> restore(
    SimDevice device,
    CreatedBackup file, {
    void Function(String step)? fault,
  }) async {
    final s = service(device);
    final unlocked = await s.unlock(await s.inspect(file.path), password);
    final AppDatabase restored;
    try {
      restored = await s.restore(
        unlocked,
        live: device.database,
        closeLive: device.database.close,
        fault: fault,
      );
    } on RestoreFailedException<AppDatabase> catch (e) {
      device.database = e.database;
      rethrow;
    }
    device.database = restored;
    await SyncRepository(device.db).adoptVersion();
  }

  Future<void> settle([List<SimDevice>? devices]) async {
    for (var round = 0; round < 3; round++) {
      for (final device in devices ?? [c2, c3]) {
        final did = await sim.sync(device);
        expect(did.caughtUp, isTrue, reason: '${device.name} round $round');
        expect(did.stuck, isEmpty);
      }
    }
  }

  Future<Map<String, Object?>> state(SimDevice device) async =>
      (await device.db.query('local_state', where: 'id = 1')).single;

  setUp(() async {
    sim = await Sim.open();
    shop = SimShop(sim);
    cards = SimCards(sim);
    sugar = await shop.product(sim.hub, 'Sugar', price: 8000);
    card = await cards.product('Card 5');
    await cards.load(card, 30);
    c2 = await sim.join('Counter 2');
    c3 = await sim.join('Counter 3');
    await shop.sell(sim.hub, {sugar: 1});
    await shop.sell(c2, {sugar: 2});
    await shop.sell(c3, {sugar: 3});
    await settle();
  });

  tearDown(() => sim.close());

  test(
      'THE MAIN DEVICE RESTORED: still the main device, epoch + 1, numbers '
      'never given twice, and every device brings back what the backup '
      'lacked', () async {
    final file = await backup(sim.hub, 'yesterday');
    final before = await state(sim.hub);

    // ---- After the backup ----------------------------------------------
    // The main device sells, and the counters take it: it comes back.
    final seen = await shop.sell(sim.hub, {sugar: 4});
    // A counter sells and sends it: the main device has it, the backup not.
    final sent = await shop.sell(c2, {sugar: 5});
    // A card sold on a counter after the backup.
    await settle();
    final sold = await cards.sell(c2, card);
    await settle([c2]);
    // A counter's sale it has not sent yet.
    final unsent = await shop.sell(c3, {sugar: 6});
    // The main device's own sale nobody ever saw: the one thing lost.
    final lost = await shop.sell(sim.hub, {sugar: 7});
    final devices =
        await sim.hub.db.query('devices', orderBy: 'device_no');
    final peers =
        await sim.hub.db.query('sync_peers', orderBy: 'device_no');
    final counters = {
      for (final row in await sim.hub.db.query('counters'))
        row['name']! as String: row['value']! as int,
    };
    await SyncStore(sim.hub.db).write('rel:abc', 1);
    await SyncStore(sim.hub.db).write('merged:xyz', 'kept');

    // ---- The warning, with real times ----------------------------------
    final witnesses = await HubRestore.witnesses(sim.hub.db);
    expect([for (final w in witnesses) w.name], ['Counter 2', 'Counter 3']);
    expect(witnesses.every((w) => w.at != null), isTrue);
    expect(file.manifest.createdAt.isAfter(witnesses.first.at!), isFalse,
        reason: 'Counter 2 synced after the backup was made');

    await restore(sim.hub, file);

    // ---- Still the shop's main device ------------------------------------
    final after = await state(sim.hub);
    expect(after['role'], 'H');
    expect(after['shop_id'], before['shop_id']);
    expect(after['device_no'], before['device_no']);
    expect(after['epoch'], (before['epoch']! as int) + 1);
    expect(after['ro_mask'], 0);
    expect(await sim.hub.db.query('devices', orderBy: 'device_no'), devices);
    final peersAfter =
        await sim.hub.db.query('sync_peers', orderBy: 'device_no');
    expect([for (final row in peersAfter) row['public_key']],
        [for (final row in peers) row['public_key']]);
    for (final MapEntry(key: name, value: value) in counters.entries) {
      if (name == SyncRepository.floorCounter) continue;
      final now = (await sim.hub.db.query('counters',
              where: 'name = ?', whereArgs: [name]))
          .single['value']! as int;
      expect(now, greaterThanOrEqualTo(value), reason: name);
    }
    expect(await SyncStore(sim.hub.db).read('rel:abc'), 1);
    expect(await SyncStore(sim.hub.db).read('merged:xyz'), isNull);
    expect(await count(sim.hub.db, 'change_log'), 0);
    final told = await sim.hub.db.query('audit_log',
        where: 'action = ?', whereArgs: [AuditAction.hubRestore.db]);
    expect(told, hasLength(1));
    final details =
        (jsonDecode(told.single['details']! as String) as Map).cast<String, Object?>();
    expect(details['devices'], 2);
    expect(details['epoch'], after['epoch']);
    expect(await SimShop.row(sim.hub, 'invoices', seen.uuid), isNull);
    expect(await SimShop.row(sim.hub, 'invoices', sent.uuid), isNull);

    // A new sale never takes a number given after the backup.
    final next = await shop.sell(sim.hub, {sugar: 1});
    expect(next.invoice.invoiceNo, greaterThan(lost.invoice.invoiceNo));

    // ---- No card until every device has come back --------------------------
    expect(await HubRestore.cardsAwaited(sim.hub.db),
        ['Counter 2', 'Counter 3']);
    await expectLater(
      cards.sell(sim.hub, card),
      throwsA(isA<CardsAwaitedException>()),
    );
    expect(
      await CodeLeases(sim.hub.db).topUp((await c2.identity()).deviceNo),
      0,
    );

    // ---- The devices reconcile: everything they held comes back ----------
    await settle([c2]);
    expect(await HubRestore.cardsAwaited(sim.hub.db), ['Counter 3']);
    await settle([c3]);
    expect(await HubRestore.cardsAwaited(sim.hub.db), isEmpty);
    await settle();
    for (final sale in [seen, sent, unsent]) {
      expect(await SimShop.row(sim.hub, 'invoices', sale.uuid), isNotNull,
          reason: 'invoice ${sale.invoice.invoiceNo}');
    }
    // The card sold after the backup is sold again on the books; every
    // device holds the same.
    expect(await cards.soldOnTheBooks(), containsAll(sold));
    await cards.expectOneOwner([sim.hub, c2, c3]);
    // Lost: only the main device's own sale that no device ever saw.
    expect(await SimShop.row(sim.hub, 'invoices', lost.uuid), isNull);
    for (final device in [c2, c3]) {
      expect(await count(device.db, 'invoices'),
          await count(sim.hub.db, 'invoices'),
          reason: device.name);
    }
    // And now cards go out again.
    expect(await cards.sell(sim.hub, card), hasLength(1));
  });

  test('a COUNTER restores nothing while it is part of the shop', () async {
    final file = await backup(c2, 'counter');
    await expectLater(
      restore(c2, file),
      throwsA(isA<PairedDeviceException>()
          .having((e) => e.what, 'what', PairedRefusal.restore)),
    );
    expect((await state(c2))['role'], 'C');
  });

  test('ANOTHER SHOP\'S backup is refused on the main device, plainly',
      () async {
    final other = await Sim.open(seed: 7);
    try {
      final otherShop = SimShop(other);
      final tea = await otherShop.product(other.hub, 'Tea', price: 3000);
      await otherShop.sell(other.hub, {tea: 1});
      final s = BackupService(
        factory: databaseFactoryFfi,
        keys: other.hub.keys,
        workDir: () async => Directory(p.join(other.root.path, 'work')),
      );
      final file = await s.create(
        other.hub.db,
        key: await newBackupKey(password, iterations: 1000),
        appVersion: Sim.appVersion,
        outPath: p.join(sim.root.path, 'out', 'other.souqi'),
      );
      final before = await state(sim.hub);
      final invoices = await count(sim.hub.db, 'invoices');
      await expectLater(
        restore(sim.hub, file),
        throwsA(isA<ForeignBackupException>()),
      );
      expect(await state(sim.hub), before);
      expect(await count(sim.hub.db, 'invoices'), invoices);
    } finally {
      await other.close();
    }
  });

  test(
      'CUT IN THE SWAP: the main device is back as it was — role, epoch, '
      'data — and a second restore finishes the job', () async {
    final file = await backup(sim.hub, 'cut');
    final before = await state(sim.hub);
    final invoices = await count(sim.hub.db, 'invoices');
    await shop.sell(sim.hub, {sugar: 1});
    for (final step in ['prepared', 'moved-old', 'moved-new', 'keys']) {
      await expectLater(
        restore(sim.hub, file, fault: (at) {
          if (at == step) throw StateError('cut at $at');
        }),
        throwsA(anything),
        reason: step,
      );
      final now = await state(sim.hub);
      expect(now['role'], 'H', reason: step);
      expect(now['epoch'], before['epoch'], reason: step);
      expect(await count(sim.hub.db, 'invoices'), invoices + 1, reason: step);
    }
    await restore(sim.hub, file);
    expect((await state(sim.hub))['epoch'], (before['epoch']! as int) + 1);
    expect((await state(sim.hub))['role'], 'H');
  });

  test(
      'THE OWNER ENDS THE CARD WAIT by removing a device that will never '
      'come back', () async {
    final file = await backup(sim.hub, 'wait');
    await restore(sim.hub, file);
    await settle([c2]);
    expect(await HubRestore.cardsAwaited(sim.hub.db), ['Counter 3']);
    expect(await Reconcile.awaited(sim.hub.db),
        [(await c3.identity()).deviceNo]);
    await DeviceRepository(sim.hub.db).revoke((await c3.identity()).deviceNo);
    expect(await HubRestore.cardsAwaited(sim.hub.db), isEmpty);
    final sold = await cards.sell(sim.hub, card);
    expect(sold, hasLength(1));
    expect(await SyncStore(sim.hub.db).read(HubRestore.guardKey), isNull);
  });

  test('a restore on a main device with no other device sets no card guard',
      () async {
    final file = await backup(sim.hub, 'alone');
    for (final device in [c2, c3]) {
      await DeviceRepository(sim.hub.db).revoke((await device.identity()).deviceNo);
    }
    await restore(sim.hub, file);
    expect(await SyncStore(sim.hub.db).read(HubRestore.guardKey), isNull);
    expect((await state(sim.hub))['role'], 'H');
    expect(
      await count(sim.hub.db, 'invoices',
          'invoice_no / ${SyncSchema.numberSpan} = '
              '${(await state(sim.hub))['device_no']}'),
      greaterThan(0),
    );
    final counter = await sim.hub.db.query('counters',
        where: 'name = ?', whereArgs: [CounterRepository.invoiceNo]);
    expect(counter.single['value'], greaterThan(0));
  });
}
