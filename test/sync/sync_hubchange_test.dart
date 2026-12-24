import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show SimpleKeyPair;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/core/sync/noise_link.dart' show syncKeyFingerprint;
import 'package:souqi/core/sync/pairing_code.dart';
import 'package:souqi/core/sync/sync_keys.dart' show SyncKeyStore;
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/archive_repository.dart';
import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/data/sync/client_session.dart';
import 'package:souqi/data/sync/code_key_import.dart';
import 'package:souqi/data/sync/code_leases.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/hand_in.dart';
import 'package:souqi/data/sync/hub_change.dart';
import 'package:souqi/data/sync/hub_session.dart';
import 'package:souqi/data/sync/reconcile.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/data/sync/sync_applier.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_reader.dart';
import 'package:souqi/data/sync/sync_runtime.dart' show ClientRuntime;
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/permission.dart' show Role, RolePreset;
import 'package:souqi/domain/models/voucher.dart' show AuditAction;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'ops_14d.dart';
import 'sim_cards.dart';
import 'simulator.dart';

/// A simulated device's own sync key, as the app's key store gives it.
class _FixedSyncKey implements SyncKeyStore {
  _FixedSyncKey(this.publicKey);

  final Uint8List publicKey;

  @override
  Future<Uint8List> devicePublicKey() async => publicKey;

  @override
  Future<SimpleKeyPair> deviceKeyPair() => throw UnimplementedError();

  @override
  Future<void> forget() async {}
}

/// THE MAIN DEVICE CHANGES (app 1.4.3, plan §4.R second half,
/// `lib/data/sync/hub_change.dart`, `code_key_import.dart`): a counter is
/// made the main device when the old one is gone (PROMOTE); its own cards,
/// and the old pool that waits for its key; the old main device coming
/// back; the main device MOVED while both are there (cut at every step);
/// a device REPLACED by a new phone.
///
/// The simulator's own sessions over memory links; real database files.
/// The two card laws (`sim_cards.dart`) are checked throughout: no card is
/// sold twice, and no two devices can sell the same card.
void main() {
  setUpAll(sqfliteFfiInit);

  // ---- Tools ---------------------------------------------------------------

  HubHost hostFor(Sim sim, SimDevice hub, {void Function()? onReplaced}) =>
      HubHost(
        appVersion: Sim.appVersion,
        factory: databaseFactoryFfi,
        workDir: () async => Directory(p.join(sim.root.path, hub.name, 'work')),
        maxDevices: () async => sim.maxDevices,
        shopName: () async => 'Sim shop',
        approve: (request) async => sim.approve,
        codeCipher: hub.cipher,
        onReplaced: onReplaced,
      );

  /// [device] becomes the simulator's main device (the others its clients).
  void seat(Sim sim, SimDevice device, List<SimDevice> clients) {
    sim.hub = device;
    sim.clients
      ..clear()
      ..addAll(clients);
  }

  /// The code [hub] shows under "Add a device", as a counter scans it.
  Future<PairingOffer> codeOf(SimDevice hub) async {
    final shop = (await hub.identity()).shopId!;
    return PairingOffer(
      addresses: const ['192.168.1.7'],
      port: 48621,
      secret: PairingOffer.newSecret(),
      hubKeyFingerprint: syncKeyFingerprint(hub.publicKey),
      shopIdPrefix: shop.sublist(0, PairingOffer.shopPrefixLength),
    );
  }

  /// [follower] scans [hub]'s one-time code and follows it OVER THE CODE'S
  /// LINK (`ClientRuntime.follow`): the owner says yes there.
  Future<String> followOverCode(
    Sim sim,
    SimDevice follower,
    SimDevice hub,
  ) async {
    final (clientEnd, hubEnd) = MemoryLink.pair();
    final serving = HubSession(
      db: hub.db,
      link: hubEnd,
      host: hostFor(sim, hub),
    ).run();
    final session = JoinSession(clientEnd);
    try {
      final name = await HubChange.followOver(
        follower.db,
        await codeOf(hub),
        publicKey: follower.publicKey,
        appVersion: Sim.appVersion,
        ask: session.request,
      );
      await session.done();
      return name;
    } finally {
      clientEnd.cut();
      await serving;
    }
  }

  /// [from] (the main device now) reaches [old] (the main device it
  /// replaced) and greets it as `HubRuntime` does ([to]: the former main
  /// device it names, `HubRuntime._tellFormerHub`).
  Future<bool> tell(Sim sim, SimDevice from, SimDevice old, {int? to}) async {
    final (mine, theirs) = MemoryLink.pair();
    final serving = HubSession(
      db: old.db,
      link: theirs,
      host: hostFor(sim, old),
      peerDeviceNo: (await from.identity()).deviceNo,
      peerAddress: '192.168.1.9',
    ).run();
    final told = await HubChange.tellFormerHub(
      mine,
      from.db,
      appVersion: Sim.appVersion,
      port: 48700,
      to: to,
    );
    await serving;
    return told;
  }

  /// THE REPLACED OLD MAIN DEVICE IS BACK (app 1.4.4): [from] reaches it
  /// and says "I replaced you"; it becomes what hands in by itself (as the
  /// running sync does: `HubRuntime._replacedNow`) and hands everything in
  /// over [from]'s session — once; then it is retired. `sim.hub` must be
  /// [from].
  Future<SimSync> comeBack(Sim sim, SimDevice from, SimDevice old) async {
    expect(await tell(sim, from, old), isTrue);
    expect(await HubChange.retireReplaced(old.db), isTrue);
    final back = await sim.sync(old);
    expect(back.handedIn, isTrue,
        reason: '${back.refused} ${back.refusal} ${back.stuck}');
    return back;
  }

  Future<List<Map<String, Object?>>> notes(SimDevice device, AuditAction a) async =>
      [
        for (final row in await device.db.query('audit_log',
            where: 'action = ?', whereArgs: [a.db], orderBy: 'id'))
          (jsonDecode(row['details']! as String) as Map).cast<String, Object?>(),
      ];

  Future<String> keyOf(SimDevice device) async =>
      (await device.keys.read(CodeCipher.keyName))!;

  Future<int> roleCount(List<SimDevice> devices, DeviceRole role) async {
    var n = 0;
    for (final device in devices) {
      if ((await device.identity()).role == role) n++;
    }
    return n;
  }

  Future<bool> holds(SimDevice device, String table, String uuid) async =>
      await SimShop.row(device, table, uuid) != null;

  // ---- A shop of four ------------------------------------------------------

  late Sim sim;
  late SimShop shop;
  late SimCards cards;
  late SimDevice main;
  late SimDevice c1;
  late SimDevice c2;
  late SimDevice c3;
  late String tea;
  late String card;

  setUp(() async {
    sim = await Sim.open();
    shop = SimShop(sim);
    cards = SimCards(sim);
    main = sim.hub;
    tea = await shop.product(main, 'Tea');
    card = await cards.product('Card 5');
    await cards.load(card, 40);
    c1 = await sim.join('Counter 1');
    c2 = await sim.join('Counter 2');
    c3 = await sim.join('Counter 3');
    await settleShop(sim, [c1, c2, c3]);
    // Everybody holds cards of their own now (a block each).
    for (final device in [c1, c2, c3]) {
      expect(await cards.canSell(device, card), greaterThan(0),
          reason: device.name);
    }
  });
  tearDown(() async {
    for (final device in {main, c1, c2, c3, ...sim.clients}) {
      if (!sim.clients.contains(device) && device != sim.hub) {
        await device.close();
      }
    }
    await sim.close();
  });

  // ---- 1. PROMOTE ------------------------------------------------------------

  group('PROMOTE: the main device is gone, a counter is made the main device',
      () {
    test('one transaction makes it the main device of the next epoch; the '
        'others follow it by its code, keep their data and number, and '
        'reconcile; nothing anybody held is lost', () async {
      final onMain = await shop.sell(c1, {tea: 1});
      await sim.sync(c1);
      final unsent1 = await shop.sell(c1, {tea: 2});
      final unsent2 = await shop.sell(c2, {tea: 3});
      final only3 = await shop.sell(c3, {tea: 4});
      // The main device is gone from here on.
      final info = (await HubChange.promoteInfo(c1.db))!;
      expect(info.hubNo, 0);
      expect(info.hubName, 'Main');
      expect(info.copyAt, isNotNull);
      expect(info.unsent, greaterThan(0));
      final epoch = (await c1.identity()).epoch;

      final result = await HubChange.promote(c1.db, approvedBy: 'Owner');
      final me = await c1.identity();
      expect(me.role, DeviceRole.hub);
      expect(me.epoch, epoch + 1);
      expect(result.epoch, epoch + 1);
      expect(result.fromDevice, 0);
      expect(me.deviceNo, 1, reason: 'its number stays');
      final rows = {
        for (final row in await c1.db.query('devices'))
          row['device_no']: row['is_hub'],
      };
      expect(rows, {0: 0, 1: 1, 2: 0, 3: 0});
      expect(
        {for (final row in await c1.db.query('sync_peers')) row['device_no']},
        {2, 3},
        reason: 'a peer for every device of the shop — the old main device '
            'is none any more: it hands in and is retired (app 1.4.4)',
      );
      expect(await Reconcile.awaited(c1.db), [2, 3]);
      expect(
        (await c1.db.query('devices', where: 'device_no = 0'))
            .single['revoked_at'],
        isNotNull,
      );
      final former = (await HandInDesk.formerMain(c1.db, 0))!;
      expect(former.by, 1);
      expect(await HandInDesk.position(c1.db, 0), former.cur);
      expect(former.epoch, epoch, reason: 'the log its position is in');
      // Device numbers it gives start at the next thousand.
      expect(
        (await c1.db.query('counters',
                where: 'name = ?', whereArgs: ['next_device_no']))
            .single['value'],
        1000,
      );
      // What it never sent is a line of the shop's log now.
      expect(await SyncRepository(c1.db).head(), greaterThan(0));
      final said = await notes(c1, AuditAction.hubPromote);
      expect(said.single['from'], 0);
      expect(said.single['approved_by'], 'Owner');
      expect(said.single['copy_at'], isA<int>());
      expect(said.single['handin'], 1);
      expect(await SyncStore(c1.db).read(SyncStore.hubKey), isNull);

      seat(sim, c1, [c2, c3]);
      // The others scan its code: the same shop, a device they know.
      expect(await HubChange.follow(c2.db, await codeOf(c1)), 1);
      expect(await HubChange.follow(c3.db, await codeOf(c1)), 1);
      expect(await SyncStore(c2.db).readBytes(SyncStore.hubKey), c1.publicKey);
      expect((await c2.identity()).deviceNo, 2);
      final first = await sim.sync(c2);
      expect(first.refused, isNull);
      expect(first.reconciled?.mode, Reconcile.modeEpoch);
      await settleShop(sim, [c2, c3]);
      for (final device in [c1, c2, c3]) {
        for (final sale in [onMain, unsent1, unsent2, only3]) {
          expect(await holds(device, 'invoices', sale.uuid), isTrue,
              reason: '${device.name} holds ${sale.uuid}');
        }
      }
      expect(await Reconcile.awaited(c1.db), isEmpty);

      // A new device gets a number above every number the old main device
      // may have given.
      final c4 = await sim.join('Counter 4');
      expect((await c4.identity()).deviceNo, 1000);
      await cards.expectOneOwner([c1, c2, c3, c4]);
      cards.expectNeverTwice();
    });

    test('a code it cannot follow is refused plainly', () async {
      await HubChange.promote(c1.db, approvedBy: 'Owner');
      final good = await codeOf(c1);
      final typed = PairingOffer(addresses: const ['192.168.1.7'], secret: good.secret);
      await expectLater(
        HubChange.follow(c2.db, typed),
        throwsA(isA<FollowException>()
            .having((e) => e.problem, 'problem', FollowProblem.typed)),
      );
      final other = PairingOffer(
        addresses: const ['192.168.1.7'],
        secret: good.secret,
        hubKeyFingerprint: good.hubKeyFingerprint,
        shopIdPrefix: List.filled(8, 7),
      );
      await expectLater(
        HubChange.follow(c2.db, other),
        throwsA(isA<FollowException>()
            .having((e) => e.problem, 'problem', FollowProblem.otherShop)),
      );
      final stranger = PairingOffer(
        addresses: const ['192.168.1.7'],
        secret: good.secret,
        hubKeyFingerprint: List.filled(8, 9),
        shopIdPrefix: good.shopIdPrefix,
      );
      await expectLater(
        HubChange.follow(c2.db, stranger),
        throwsA(isA<FollowException>()
            .having((e) => e.problem, 'problem', FollowProblem.unknownDevice)),
      );
      final own = PairingOffer(
        addresses: const ['192.168.1.7'],
        secret: good.secret,
        hubKeyFingerprint: syncKeyFingerprint(c2.publicKey),
        shopIdPrefix: good.shopIdPrefix,
      );
      await expectLater(
        HubChange.follow(c2.db, own),
        throwsA(isA<FollowException>()
            .having((e) => e.problem, 'problem', FollowProblem.itself)),
      );
      // Nothing changed on the counter.
      expect(await SyncStore(c2.db).readBytes(SyncStore.hubKey), main.publicKey);
    });

    test('a main device, a removed device, a device on its own: no promote',
        () async {
      expect(await HubChange.promoteInfo(main.db), isNull);
      await expectLater(
        HubChange.promote(main.db, approvedBy: 'Owner'),
        throwsA(anything),
      );
      await Ops14d.removeDevice(sim, c3);
      await sim.sync(c3);
      expect(await HubChange.promoteInfo(c3.db), isNull);
      await expectLater(
        HubChange.promote(c3.db, approvedBy: 'Owner'),
        throwsA(anything),
      );
    });
  });

  group('FOLLOWING OVER THE NEW MAIN DEVICE\'S CODE: the two need not know '
      'each other', () {
    test('L1b (chaos seed 1025): the new main device never heard of the '
        'follower — the follower is taken as it is in the shop (its number, '
        'its row), its unsent work goes up; the old main device coming back '
        'brings the same row, not a second one', () async {
      // Counter 4 joins; Counter 1 has not synced since.
      final c4 = await sim.join('Counter 4');
      await sim.sync(c4);
      final c4No = (await c4.identity()).deviceNo;
      final unsent = await shop.sell(c4, {tea: 7});
      await cards.trySell(c4, card);
      expect(
        await c1.db.query('devices', where: 'device_no = ?', whereArgs: [c4No]),
        isEmpty,
      );
      await HubChange.promote(c1.db, approvedBy: 'Owner');
      seat(sim, c1, [c2, c3, c4]);
      for (final device in [c2, c3, c4]) {
        await HubChange.follow(device.db, await codeOf(c1));
      }
      // Counter 4 knows Counter 1 — but Counter 1 does not know it.
      final refused = await sim.sync(c4);
      expect(refused.refused, SyncRefusal.unknownDevice);

      // Over Counter 1's code: the owner says yes there, by name.
      expect(await followOverCode(sim, c4, c1), 'Counter 1');
      final row = (await c1.db
              .query('devices', where: 'device_no = ?', whereArgs: [c4No]))
          .single;
      final ownRow = (await c4.db
              .query('devices', where: 'device_no = ?', whereArgs: [c4No]))
          .single;
      expect(row['uuid'], ownRow['uuid'], reason: 'the same row of the shop');
      expect(row['name'], 'Counter 4');
      expect(row['prefix'], ownRow['prefix']);
      expect(row['public_key'], c4.publicKey);
      expect((await c4.identity()).deviceNo, c4No, reason: 'its number kept');
      await settleShop(sim, [c2, c3, c4]);
      for (final device in [c1, c2, c3, c4]) {
        expect(await holds(device, 'invoices', unsent.uuid), isTrue,
            reason: device.name);
      }

      // The old main device comes back with its list (Counter 4 in it):
      // it hands in (app 1.4.4) — its list is not taken.
      await comeBack(sim, c1, main);
      await settleShop(sim, [c2, c3, c4]);
      for (final device in [c1, c2, c3, c4, main]) {
        expect(
          await device.db
              .query('devices', where: 'device_no = ?', whereArgs: [c4No]),
          hasLength(1),
          reason: device.name,
        );
      }
      await cards.expectOneOwner([c1, c2, c3, c4]);
      cards.expectNeverTwice();
    });

    test('L1 (chaos seed 1001): the follower never heard of the new main '
        'device — it learns its key over the code; its unsent work goes up',
        () async {
      // Counter 4 joins and is made the main device soon after; Counter 2
      // has not synced since (and holds a sale nobody has).
      final c4 = await sim.join('Counter 4');
      await sim.sync(c1);
      await sim.sync(c3);
      await sim.sync(c4);
      expect(
        await c2.db.query('devices',
            where: 'device_no = ?',
            whereArgs: [(await c4.identity()).deviceNo]),
        isEmpty,
      );
      final unsent = await shop.sell(c2, {tea: 8});
      await cards.sell(c2, card);
      await HubChange.promote(c4.db, approvedBy: 'Owner');
      seat(sim, c4, [c1, c2, c3]);
      // By the shop's list on Counter 2: unknown.
      await expectLater(
        HubChange.follow(c2.db, await codeOf(c4)),
        throwsA(
          isA<FollowException>().having(
            (e) => e.problem,
            'problem',
            FollowProblem.unknownDevice,
          ),
        ),
      );
      // Over the code: it is.
      expect(await followOverCode(sim, c2, c4), 'Counter 4');
      expect(await SyncStore(c2.db).readBytes(SyncStore.hubKey), c4.publicKey);
      for (final device in [c1, c3]) {
        await HubChange.follow(device.db, await codeOf(c4));
      }
      await settleShop(sim, [c1, c2, c3]);
      for (final device in [c1, c2, c3, c4]) {
        expect(await holds(device, 'invoices', unsent.uuid), isTrue,
            reason: device.name);
      }
      await cards.expectOneOwner([c1, c2, c3, c4]);
      cards.expectNeverTwice();
    });

    test('THE MAIN DEVICE IT JUST FOLLOWED IS LOST TOO (chaos seed 32194): the '
        'counter never heard of that device before, and still knows which one '
        'it replaces', () async {
      final c4 = await sim.join('Counter 4');
      final no = (await c4.identity()).deviceNo;
      for (final device in [c1, c3, c4]) {
        await sim.sync(device);
      }
      await HubChange.promote(c4.db, approvedBy: 'Owner');
      seat(sim, c4, [c1, c2, c3]);
      expect(await followOverCode(sim, c2, c4), 'Counter 4');
      final row = (await c2.db.query('devices',
              where: 'device_no = ?', whereArgs: [no]))
          .single;
      expect(row['is_hub'], 1);
      expect(
        SyncSchema.uuidText(row['uuid']),
        SyncSchema.uuidText((await c4.db.query('devices',
                where: 'device_no = ?', whereArgs: [no]))
            .single['uuid']),
      );
      // Before they ever talk again, Counter 4 is gone.
      final late = await shop.sell(c4, {tea: 2});
      await HubChange.promote(c2.db, approvedBy: 'Owner');
      seat(sim, c2, [c1, c3]);
      for (final device in [c1, c3]) {
        await followOverCode(sim, device, c2);
      }
      await settleShop(sim, [c1, c3]);
      // It is back: told by the device that replaced it, it hands in.
      seat(sim, c2, [c1, c3, c4]);
      await comeBack(sim, c2, c4);
      expect(await holds(c2, 'invoices', late.uuid), isTrue);
    });

    test('THE SAME EPOCH TWICE (chaos seed 21021): the new main device had '
        'not heard that the old one went up — the follower reconciles all '
        'the same, and what only it and the old one had arrives', () async {
      await settleShop(sim, [c1, c2, c3]);
      // Counter 1 syncs no more from here on.
      final sale = await shop.sell(c2, {tea: 8});
      await sim.sync(c2);
      await sim.raiseEpoch();
      await sim.sync(c2);
      final there = (await c2.identity()).epoch;
      expect((await SyncRepository(c2.db).pendingUploads()).shown, 0);
      await HubChange.promote(c1.db, approvedBy: 'Owner');
      expect((await c1.identity()).epoch, there, reason: 'the same number');
      seat(sim, c1, [c2, c3]);
      await followOverCode(sim, c2, c1);
      await HubChange.follow(c3.db, await codeOf(c1));
      await settleShop(sim, [c2, c3]);
      for (final device in [c1, c2, c3]) {
        expect(await holds(device, 'invoices', sale.uuid), isTrue,
            reason: device.name);
      }
    });

    test('WITH NO SYNC RUNNING the app follows over the code too '
        '(`ClientRuntime.followByCode`) — a new main device that never heard '
        'of the counter takes it (chaos seeds 1150, 1183)', () async {
      final c4 = await sim.join('Counter 4');
      await sim.sync(c4);
      final c4No = (await c4.identity()).deviceNo;
      final unsent = await shop.sell(c4, {tea: 2});
      expect(
        await c1.db.query('devices', where: 'device_no = ?', whereArgs: [c4No]),
        isEmpty,
      );
      await HubChange.promote(c1.db, approvedBy: 'Owner');
      seat(sim, c1, [c2, c3, c4]);
      final serving = <Future<void>>[];
      final name = await ClientRuntime.followByCode(
        c4.db,
        await codeOf(c1),
        keys: _FixedSyncKey(c4.publicKey),
        appVersion: Sim.appVersion,
        dial: (offer) async {
          final (clientEnd, hubEnd) = MemoryLink.pair();
          serving.add(
            HubSession(db: c1.db, link: hubEnd, host: hostFor(sim, c1)).run(),
          );
          return clientEnd;
        },
      );
      await Future.wait(serving);
      expect(name, 'Counter 1');
      expect(await SyncStore(c4.db).readBytes(SyncStore.hubKey), c1.publicKey);
      expect(
        await c1.db.query('devices', where: 'device_no = ?', whereArgs: [c4No]),
        hasLength(1),
      );
      final first = await sim.sync(c4);
      expect(first.refused, isNull);
      for (final device in [c2, c3]) {
        await HubChange.follow(device.db, await codeOf(c1));
      }
      await settleShop(sim, [c2, c3, c4]);
      expect(await holds(c1, 'invoices', unsent.uuid), isTrue);
      await cards.expectOneOwner([c1, c2, c3, c4]);
      cards.expectNeverTwice();
    });

    test('a number that is another device\'s on the new main device, or a '
        'removed device: refused, nothing changes', () async {
      await HubChange.promote(c1.db, approvedBy: 'Owner');
      seat(sim, c1, [c2, c3]);
      // Counter 3 removed on the new main device.
      await Ops14d.removeDevice(sim, c3);
      await expectLater(
        followOverCode(sim, c3, c1),
        throwsA(isA<SyncRefusedException>()
            .having((e) => e.details['follow'], 'why', 'removed')),
      );
      // A phone claiming Counter 2's number with another key.
      final c2No = (await c2.identity()).deviceNo;
      final before = await c1.db.query('devices');
      final (clientEnd, hubEnd) = MemoryLink.pair();
      final serving =
          HubSession(db: c1.db, link: hubEnd, host: hostFor(sim, c1)).run();
      final session = JoinSession(clientEnd);
      final ownRow = (await c2.db
              .query('devices', where: 'device_no = ?', whereArgs: [c2No]))
          .single;
      await expectLater(
        session.request(
          PairRequest(
            installId: 'impostor',
            name: 'Impostor',
            publicKey: Uint8List.fromList(List.filled(32, 9)),
            appVersion: Sim.appVersion,
            schemaVersion: (await c2.db.rawQuery('PRAGMA user_version'))
                .first
                .values
                .first! as int,
            follow: FollowClaim(
              deviceNo: c2No,
              rowUuid: ownRow['uuid']! as Uint8List,
              prefix: '',
              shopId: Uint8List.fromList((await c1.identity()).shopId!),
            ),
          ),
        ),
        throwsA(isA<SyncRefusedException>()
            .having((e) => e.details['follow'], 'why', 'taken')),
      );
      clientEnd.cut();
      await serving;
      expect(await c1.db.query('devices'), before);
    });
  });

  group('THE OLD MAIN DEVICE\'S EPOCH WENT UP ON ITS OWN (a restore): it '
      'yields to "I replaced you", not to a higher number', () {
    /// A restore on the main device (`Reconcile.raiseEpoch`, what a restore
    /// calls) — [times] over.
    Future<void> restore(SimDevice device, {int times = 1}) async {
      for (var i = 0; i < times; i++) {
        await device.db.transaction((txn) => Reconcile.raiseEpoch(txn));
      }
    }

    for (final (twice, story) in [
      (false, 'restored once before it went: the promoted counter is at the '
          'SAME epoch (chaos seeds 1041, 1121)'),
      (true, 'restored once more while away: its epoch is HIGHER than the '
          'promoted counter\'s'),
    ]) {
      test('$story — exactly one main device, and everything it did after '
          'the restore ends up on the new one', () async {
        final before = (await c1.identity()).epoch;
        await restore(main);
        final afterRestore = await shop.sell(main, {tea: 5});
        // It goes away before any counter reconciled into it; Counter 1,
        // still at the epoch before, is made the main device.
        expect((await c1.identity()).epoch, before);
        await HubChange.promote(c1.db, approvedBy: 'Owner');
        expect((await c1.identity()).epoch, before + 1);
        expect((await main.identity()).epoch, before + 1);
        seat(sim, c1, [c2, c3]);
        for (final device in [c2, c3]) {
          await HubChange.follow(device.db, await codeOf(c1));
        }
        await settleShop(sim, [c2, c3]);
        if (twice) await restore(main);
        final alone = await shop.sell(main, {tea: 6});
        final mainEpoch = (await main.identity()).epoch;
        expect(mainEpoch, greaterThanOrEqualTo((await c1.identity()).epoch));

        // It comes back: told in so many words, it yields — and hands in
        // (app 1.4.4). Its log is of another epoch than the position the
        // promoted device took: the hand-in starts where it says.
        expect(await tell(sim, c1, main), isTrue);
        expect((await Reconcile.replaced(main.db))?.byDevice, 1);
        expect(await HubChange.retireReplaced(main.db), isTrue);
        expect(await roleCount([main, c1, c2, c3], DeviceRole.hub), 1);
        final back = await sim.sync(main);
        expect(back.handedIn, isTrue, reason: '${back.refusal}');
        await settleShop(sim, [c2, c3]);
        for (final device in [c1, c2, c3, main]) {
          for (final sale in [afterRestore, alone]) {
            expect(await holds(device, 'invoices', sale.uuid), isTrue,
                reason: '${device.name} holds ${sale.uuid}');
          }
        }
        expect((await HubChange.state(main.db)).handOverDue, isFalse);
        expect((await RemovedDevice.status(main.db)).phase,
            RemovedPhase.handedIn);
        await cards.expectOneOwner([c1, c2, c3]);
        cards.expectNeverTwice();
      });
    }

    test('a VOID the new main device made stands when the old main device '
        'comes back with the older copy of the sale — even stamped later by a '
        'clock that runs ahead', () async {
      // Sold on a counter whose clock is hours ahead: the main device
      // stamps it as late as it takes a stamp from the future (five
      // minutes ahead of its own clock).
      c2.clockSkew = const Duration(hours: 3);
      final sale = await shop.sell(c2, {tea: 3});
      await sim.sync(c2);
      c2.clockSkew = Duration.zero;
      await sim.sync(c1);
      await HubChange.promote(c1.db, approvedBy: 'Owner');
      seat(sim, c1, [c2, c3]);
      for (final device in [c2, c3]) {
        await HubChange.follow(device.db, await codeOf(c1));
      }
      // The new main device voids the sale (`trg_invoice_void_stamp`: two
      // lines of its log, one version).
      await c1.db.update(
        'invoices',
        {'voided_at': DateTime.now().toUtc().millisecondsSinceEpoch},
        where: 'uuid = ?',
        whereArgs: [SyncSchema.uuidFromText(sale.uuid)],
      );
      await settleShop(sim, [c2, c3]);
      await comeBack(sim, c1, main);
      await settleShop(sim, [c2, c3]);
      for (final device in [c1, c2, c3]) {
        expect((await SimShop.row(device, 'invoices', sale.uuid))!['voided_at'],
            isNotNull,
            reason: device.name);
      }
    });

    test('the retired old main device is never made the main device (or a '
        'counter) again, and an old "I replaced you" changes nothing there '
        '(app 1.4.4: to use the phone again it joins as a new device)',
        () async {
      await restore(main);
      await HubChange.promote(c1.db, approvedBy: 'Owner');
      final claim = await SyncStore(c1.db).readString(HubChange.formerHubKey);
      expect(claim, isNotNull);
      seat(sim, c1, [c2, c3]);
      for (final device in [c2, c3]) {
        await HubChange.follow(device.db, await codeOf(c1));
      }
      await comeBack(sim, c1, main);
      await settleShop(sim, [c2, c3]);
      await expectLater(
        HubChange.promote(main.db, approvedBy: 'Owner'),
        throwsA(isA<WrongDeviceRoleException>()),
      );
      // Counter 1 still says what it said back then.
      await SyncStore(c1.db).write(HubChange.formerHubKey, claim);
      expect(await tell(sim, c1, main), isFalse);
      expect((await main.identity()).role, DeviceRole.client);
      expect(await RemovedDevice.isRemoved(main.db), isTrue);
      // And it is refused, for good.
      final again = await sim.sync(main);
      expect(again.refused, SyncRefusal.revoked);
      expect(again.refusal['retired'], 1);
    });
  });

  // ---- 2. CARD CODES after a promotion --------------------------------------

  group('CARDS after a promotion', () {
    late int ownLease;
    late int oldPool;

    setUp(() async {
      ownLease = await cards.canSell(c1, card);
      oldPool = await HubChange.poolSize(main.db, 0);
      expect(oldPool, greaterThan(0));
      await cards.sell(c1, card);
      await HubChange.promote(c1.db, approvedBy: 'Owner');
      seat(sim, c1, [c2, c3]);
      for (final device in [c2, c3]) {
        await HubChange.follow(device.db, await codeOf(c1));
      }
    });

    test('the promoted device sells its own former cards; the old pool is '
        'locked and nobody can sell it', () async {
      expect(await cards.canSell(c1, card), ownLease - 1);
      await cards.sell(c1, card);
      final state = await HubChange.state(c1.db);
      expect(state.lockedPool, 0);
      expect(state.lockedCodes, oldPool);
      expect((await cards.census(card))['device:0'], oldPool);
      await settleShop(sim, [c2, c3]);
      // Handing its own former cards to another device works: it reads
      // their secrets with what it holds as a counter.
      await cards.expectOneOwner([c1, c2, c3]);
      cards.expectNeverTwice();
      for (final device in [c2, c3]) {
        if (await cards.canSell(device, card) > 0) await cards.sell(device, card);
      }
      await settleShop(sim, [c2, c3]);
      cards.expectNeverTwice();
      expect((await cards.census(card))['device:0'], oldPool,
          reason: 'still locked');
    });

    test('IMPORT THE CARD KEY from a backup of the old main device: the pool '
        'is this device\'s and sells; its own secrets are read with the new '
        'key; another phone\'s key is refused and changes nothing', () async {
      final wrong = base64Decode(await keyOf(c2));
      final before = await keyOf(c1);
      await expectLater(
        CodeKeyImport(c1.db, c1.cipher)
            .run(Uint8List.fromList(wrong), pool: 0, approvedBy: 'Owner'),
        throwsA(isA<WrongCardKeyException>()),
      );
      expect(await keyOf(c1), before);
      expect((await HubChange.state(c1.db)).lockedPool, 0);

      final key = base64Decode(await keyOf(main));
      final taken = await CodeKeyImport(c1.db, c1.cipher)
          .run(Uint8List.fromList(key), pool: 0, approvedBy: 'Owner');
      expect(taken, oldPool);
      expect(await keyOf(c1), await keyOf(main));
      expect(await c1.keys.read(CodeCipher.previousKeyName), isNull);
      expect((await HubChange.state(c1.db)).lockedPool, isNull);
      expect(await cards.canSell(c1, card), ownLease - 1 + oldPool);
      // Sold until the shelf is empty: every card read in the clear.
      await cards.sell(c1, card, qty: ownLease - 1 + oldPool);
      final said = await notes(c1, AuditAction.codeKeyImport);
      expect(said.single['from'], 0);
      expect(said.single['codes'], oldPool);
      expect(said.single['approved_by'], 'Owner');
      await settleShop(sim, [c2, c3]);
      await cards.expectOneOwner([c1, c2, c3]);
      cards.expectNeverTwice();
    });

    test('the import CUT at every step finishes at the next start, and '
        'sales read their cards all along', () async {
      final key = Uint8List.fromList(base64Decode(await keyOf(main)));
      // (a) the marker only: nothing to finish without the key — the pool
      // stays locked; the import given again finishes.
      await SyncStore(c1.db).write(
        CodeKeyImport.markerKey,
        jsonEncode({'pool': 0, 'via': 'backup', 'approved_by': 'Owner'}),
      );
      expect(await CodeKeyImport(c1.db, c1.cipher).resume(), 0);
      expect((await cards.census(card))['device:0'], oldPool);
      // (b) the key staged, the codes not yet encrypted again: a sale reads
      // its card with either key; the next start finishes.
      final import = CodeKeyImport(c1.db, c1.cipher);
      await import.stage(key);
      expect(await c1.keys.read(CodeCipher.previousKeyName), isNotNull);
      await cards.sell(c1, card);
      // (the app was killed here)
      final again = CodeCipher(c1.keys);
      expect(await CodeKeyImport(c1.db, again).resume(), oldPool);
      expect(await c1.keys.read(CodeCipher.previousKeyName), isNull);
      expect(await SyncStore(c1.db).read(CodeKeyImport.markerKey), isNull);
      c1.cipher.forget();
      await cards.sell(c1, card, qty: ownLease - 2 + oldPool);
      expect(await cards.canSell(c1, card), 0);
      cards.expectNeverTwice();
      // A second run of a finished import does nothing.
      expect(await CodeKeyImport(c1.db, c1.cipher).resume(), 0);
    });

    test('cards loaded on the promoted device keep selling after the import; '
        'a card loaded on both devices is one card — the unsold copy is '
        'voided', () async {
      final mine = await cards.load(card, 3);
      // The same card the old main device loaded (still in its pool).
      final oldCards = cards.loaded.difference(mine.toSet());
      final pooled = <String>[];
      for (final row in await c1.db.rawQuery(
        'SELECT code_cipher FROM voucher_codes WHERE reserved_device_id = ? '
        "AND status = 'AVAILABLE'",
        ['0'],
      )) {
        pooled.add(await main.cipher.decrypt(row['code_cipher']! as List<int>));
      }
      expect(oldCards, containsAll(pooled));
      // Loaded again here: the hashes of two keys do not meet yet.
      await VoucherLoad.again(sim, c1, card, pooled.first);
      final key = Uint8List.fromList(base64Decode(await keyOf(main)));
      final import = CodeKeyImport(c1.db, c1.cipher);
      await import.run(key, pool: 0, approvedBy: 'Owner');
      expect(import.duplicates, 1);
      final total = await cards.canSell(c1, card);
      expect(total, ownLease - 1 + 3 + oldPool,
          reason: 'one of the two copies is void');
      await cards.sell(c1, card, qty: total);
      cards.expectNeverTwice();
    });

    test('WRITE THEM OFF: the old pool is void for good, audited', () async {
      final count =
          await CodeKeyImport.writeOff(c1.db, pool: 0, approvedBy: 'Owner');
      expect(count, oldPool);
      expect((await cards.census(card))['device:0'], isNull);
      expect((await HubChange.state(c1.db)).lockedPool, isNull);
      final said = await notes(c1, AuditAction.codeWriteOff);
      expect(said.single['count'], oldPool);
      expect(said.single['approved_by'], 'Owner');
      await settleShop(sim, [c2, c3]);
      await cards.expectOneOwner([c1, c2, c3]);
    });
  });

  // ---- 3. THE OLD MAIN DEVICE COMES BACK -----------------------------------

  group('THE OLD MAIN DEVICE COMES BACK', () {
    test('it is told by the new main device and freezes at once (serves '
        'nobody, sells nothing); it hands in everything once — its card key '
        'and pool with it — and is retired: the shop is whole and every '
        'card law holds (app 1.4.4)', () async {
      // While apart: the old main device sells (also cards of its pool),
      // the promoted device sells.
      final away = await shop.sell(main, {tea: 5});
      final soldAway = await cards.sell(main, card, qty: 2);
      await HubChange.promote(c1.db, approvedBy: 'Owner');
      seat(sim, c1, [c2, c3]);
      for (final device in [c2, c3]) {
        await HubChange.follow(device.db, await codeOf(c1));
      }
      final onNew = await shop.sell(c1, {tea: 6});
      await settleShop(sim, [c2, c3]);

      // It is back, and reached.
      expect(await tell(sim, c1, main), isTrue);
      final replaced = (await Reconcile.replaced(main.db))!;
      expect(replaced.byDevice, 1);
      // It sells no card any more and serves nobody — it takes no new work
      // at all: its database is shut.
      await expectLater(cards.sell(main, card), throwsA(anything));
      await expectLater(shop.sell(main, {tea: 1}), throwsA(anything));
      expect(await RemovedDevice.isRemoved(main.db), isTrue);
      expect((await HubChange.state(main.db)).replacedBy, 1);
      expect((await HubChange.state(main.db)).replacedSure, isTrue);
      final (a, b) = MemoryLink.pair();
      final serving = HubSession(
        db: main.db,
        link: b,
        host: hostFor(sim, main),
        peerDeviceNo: 2,
        peerAddress: '192.168.1.3',
      ).run();
      // (A counter that still follows it — its old key — is refused.)
      await a.send(SyncMessage.json(SyncMessageType.hello, {
        'v': SyncProtocol.version,
        'shop': SyncSchema.uuidText((await main.identity()).shopId),
        'no': 2,
        'schema': (await main.db.rawQuery('PRAGMA user_version'))
            .first
            .values
            .first,
        'epoch': (await main.identity()).epoch,
      }));
      final answer = await a.messages.first;
      expect(answer.type, SyncMessageType.refused);
      expect(answer.json['reason'], SyncRefusal.stale.name);
      a.cut();
      await serving;

      // By itself (the running sync): what hands in — no way back to a
      // counter of the shop.
      expect(await HubChange.retireReplaced(main.db), isTrue);
      final now = await main.identity();
      expect(now.role, DeviceRole.client);
      expect(await SyncStore(main.db).readBytes(SyncStore.hubKey), c1.publicKey);
      expect((await HubChange.state(main.db)).handOverDue, isTrue);
      expect(await HubChange.retireReplaced(main.db), isFalse,
          reason: 'once');
      // Its log is the outbox of what Counter 1 may lack: none of Counter
      // 1's own lines.
      expect(
        await main.db.query('change_log', where: 'device_no = 1'),
        isEmpty,
      );
      expect((await RemovedDevice.status(main.db)).replacedBy, 'Counter 1');
      final back = await sim.sync(main);
      expect(back.handedIn, isTrue, reason: '${back.refusal}');
      expect(await main.db.query('change_log'), isEmpty);
      await settleShop(sim, [c2, c3]);
      for (final device in [c1, c2, c3]) {
        expect(await holds(device, 'invoices', away.uuid), isTrue,
            reason: device.name);
        expect(await holds(device, 'invoices', onNew.uuid), isTrue,
            reason: device.name);
      }
      // Retired on the new main device; the sale is on the review list.
      expect(await HandInDesk.isRetired(c1.db, 0), isTrue);
      expect((await HandInDesk.states(c1.db))[0]?.replacedBy, 1);
      final handed = await notes(c1, AuditAction.syncHandedIn);
      expect(
        handed.where((d) => d['row'] == away.uuid && d['device'] == 0),
        hasLength(1),
      );
      // Its key and pool went over.
      expect((await HubChange.state(main.db)).handOverDue, isFalse);
      expect((await HubChange.state(c1.db)).lockedPool, isNull);
      expect(await keyOf(c1), await keyOf(main));
      final sold = await cards.soldOnTheBooks();
      expect(sold, containsAll(soldAway));
      expect((await RemovedDevice.status(main.db)).phase,
          RemovedPhase.handedIn);
      // Refused for good from now on.
      final again = await sim.sync(main);
      expect(again.refused, SyncRefusal.revoked);
      expect(again.refusal['retired'], 1);
      await cards.expectOneOwner([c1, c2, c3]);
      cards.expectNeverTwice();
      // The new main device sells the old pool now.
      await cards.sell(c1, card);
      await settleShop(sim, [c2, c3]);
      cards.expectNeverTwice();
    });
  });

  group('THE REPLACED MAIN DEVICE HANDS IN what it did while apart, once '
      '(app 1.4.4)', () {
    late ShopBooks books;
    late String ali;
    late String rent;

    /// Every device's new documents into the book (before anybody syncs).
    Future<void> noteAll() async {
      for (final device in {main, c1, c2, c3}) {
        await books.note(device);
      }
    }

    setUp(() async {
      books = ShopBooks();
      ali = await shop.customer(main, 'Ali');
      rent = await SimShop.uuidOf(
        main.db,
        'expense_categories',
        await ExpenseRepository(main.db).addCategory('Rent'),
      );
      await settleShop(sim, [c1, c2, c3]);
      await noteAll();
    });

    /// Counter 1 is made the main device while the main device is away;
    /// Counter 2 and Counter 3 follow it. [first]: what happens while they
    /// still follow the old main device.
    Future<void> promoteC1({Future<void> Function()? first}) async {
      await HubChange.promote(c1.db, approvedBy: 'Owner');
      await first?.call();
      seat(sim, c1, [c2, c3]);
      for (final device in [c2, c3]) {
        await HubChange.follow(device.db, await codeOf(c1));
      }
    }

    /// What the main device does while apart: every kind of paper. Returns
    /// the sales it made.
    Future<List<SimSale>> workApart() async {
      final cash = await shop.sell(main, {tea: 2});
      final credit = await shop.sell(main, {tea: 3}, customer: ali, paid: 0);
      await shop.pay(main, ali, 100);
      final back = await shop.sell(main, {tea: 4});
      await shop.returnOf(main, back.uuid, {0: 1});
      final wrong = await shop.sell(main, {tea: 1});
      await shop.voidSale(main, wrong.uuid);
      await shop.spend(main, rent, 300);
      final shifts = ShiftRepository(main.db);
      final shift = await shifts.current() ??
          await shifts.open(openingMinor: {'SYP': 5000});
      await shifts.cashIn(
        shiftId: shift.id,
        amountMinor: 700,
        currencyCode: 'SYP',
        reason: 'change',
      );
      await cards.sell(main, card, qty: 2);
      return [cash, credit, back, wrong];
    }

    Future<void> expectWhole(String when) async {
      await settleShop(sim, [c2, c3]);
      await books.expectOnMainDevice(sim, when: when);
      for (final device in [c2, c3]) {
        expect(await device.db.query('invoices'),
            hasLength((await c1.db.query('invoices')).length),
            reason: '$when — ${device.name}');
      }
      cards.expectNeverTwice();
      await cards.expectOneOwner([c1, c2, c3]);
    }

    test('EVERY KIND OF PAPER it made while apart arrives once — and what a '
        'counter gave it after the promote, before following the new main '
        'device, is there once too', () async {
      late SimSale given;
      await promoteC1(first: () async {
        given = await shop.sell(c2, {tea: 7});
        await books.note(c2);
        expect((await sim.sync(c2)).refused, isNull);
      });
      final sales = await workApart();
      await shop.sell(c1, {tea: 6});
      await noteAll();
      await settleShop(sim, [c2, c3]);

      await comeBack(sim, c1, main);
      await expectWhole('after the hand-in');
      for (final sale in [...sales, given]) {
        expect(await holds(c1, 'invoices', sale.uuid), isTrue);
      }
      final handed = await notes(c1, AuditAction.syncHandedIn);
      for (final sale in sales) {
        expect(handed.where((d) => d['row'] == sale.uuid), hasLength(1),
            reason: 'sale ${sale.invoiceNo} on the review list once');
      }
      // Counter 2's own sale: on the review list at most once (it is there
      // only when it came with the hand-in rather than from Counter 2).
      expect(handed.where((d) => d['row'] == given.uuid).length,
          lessThanOrEqualTo(1));
      // Once: a second connection is refused and changes nothing.
      final count = (await c1.db.query('invoices')).length;
      final again = await sim.sync(main);
      expect(again.refused, SyncRefusal.revoked);
      expect(again.pushed, 0);
      expect((await c1.db.query('invoices')).length, count);
      expect(await HandInDesk.isRetired(c1.db, 0), isTrue);
    });

    for (final side in ['main device', 'old main device']) {
      test('CUT at every message on the $side\'s side, one after the other: '
          'nothing is lost, nothing is there twice', () async {
        await promoteC1();
        await workApart();
        await workApart();
        await noteAll();
        await settleShop(sim, [c2, c3]);
        expect(await tell(sim, c1, main), isTrue);
        expect(await HubChange.retireReplaced(main.db), isTrue);
        var cuts = 0;
        for (var cut = 1;; cut++) {
          final result = side == 'main device'
              ? await sim.sync(main, cutAfter: cut)
              : await sim.sync(main, cutClientAfter: cut);
          if (result.refused != null) break;
          cuts++;
          expect(cut, lessThan(60), reason: 'it ends');
        }
        expect(cuts, greaterThan(2));
        expect(await HandInDesk.isRetired(c1.db, 0), isTrue);
        await expectWhole('after the cuts');
        expect((await sim.sync(main)).refused, SyncRefusal.revoked);
      });
    }

    test('A SALE IT DELETED that the new main device holds stays, on the '
        'review list once, naming the return only it had ("check the '
        'money"); "Delete it" deletes it everywhere', () async {
      final kept = await shop.sell(main, {tea: 5});
      final plain = await shop.sell(main, {tea: 2});
      await noteAll();
      await settleShop(sim, [c1, c2, c3]);
      await promoteC1();
      final lost = await shop.returnOf(main, kept.uuid, {0: 2});
      final lostUuid =
          await SimShop.uuidOf(main.db, 'invoice_returns', lost.id);
      await noteAll();
      final archive = ArchiveRepository(main.db);
      expect(await archive.deleteInvoice(kept.id), isTrue);
      expect(await archive.deleteInvoice(plain.id), isTrue);

      await comeBack(sim, c1, main);
      await settleShop(sim, [c2, c3]);
      expect(await holds(c1, 'invoices', kept.uuid), isTrue);
      expect(await holds(c1, 'invoices', plain.uuid), isTrue);
      final items = [
        for (final item in await ReviewList(c1.db).items())
          if (item.action == AuditAction.syncDeleteKept.db) item,
      ];
      expect(items, hasLength(2));
      final withReturn =
          items.singleWhere((item) => item.details['row'] == kept.uuid);
      expect(withReturn.details['invoice_no'], kept.invoiceNo);
      expect(withReturn.details['device'], 0);
      expect(withReturn.details['returns'], [
        containsPair('return_no', lost.returnNo),
      ]);
      expect((withReturn.details['returns'] as List).single['amount'],
          lost.refundBaseMinor);
      final without =
          items.singleWhere((item) => item.details['row'] == plain.uuid);
      expect(without.details['returns'], isNull);
      // The money law knows: the lost return is excused only by its line.
      await books.expectOnMainDevice(
        sim,
        deletedReturns: {lostUuid},
        when: 'kept',
      );

      // "Delete it".
      expect(ReviewList.canRestore(withReturn), isTrue);
      expect(
        await ReviewList(c1.db).restore(withReturn, approvedBy: 'Owner'),
        ReviewRestore.done,
      );
      await settleShop(sim, [c2, c3]);
      for (final device in [c1, c2, c3]) {
        expect(await holds(device, 'invoices', kept.uuid), isFalse,
            reason: device.name);
        expect(await holds(device, 'invoices', plain.uuid), isTrue,
            reason: device.name);
      }
      expect(
        await ReviewList(c1.db).restore(withReturn, approvedBy: 'Owner'),
        isNot(ReviewRestore.done),
      );
    });

    test('A SALE IT DELETED, WHICH THE NEW MAIN DEVICE HAD HEARD WITHOUT THE '
        'OLD ONE KNOWING, and which another counter brought back (chaos '
        '27368): it is kept and on the review list, once', () async {
      final sale = await shop.sell(main, {tea: 5});
      final other = await shop.sell(main, {tea: 1});
      await noteAll();
      await settleShop(sim, [c1, c2, c3]);
      expect(await ArchiveRepository(main.db).deleteInvoice(sale.id), isTrue);
      // Counter 1 takes everything, the delete included; the connection
      // ends before it says so: the old main device's idea of what Counter
      // 1 has stays behind.
      final told = (await main.db.query('sync_peers',
              where: 'device_no = ?',
              whereArgs: [(await c1.identity()).deviceNo]))
          .single['pulled_seq']! as int;
      final reader = SyncReader(main.db);
      for (var more = true; more;) {
        final batch = await reader.read(
          after: await SyncStore(c1.db).readInt(SyncStore.cursor),
          limit: 50,
          forDevice: (await c1.identity()).deviceNo,
        );
        more = batch.rows.isNotEmpty;
        if (more) {
          expect((await SyncApplier(c1.db).apply(batch)).accepted, isTrue);
        }
      }
      expect(await holds(c1, 'invoices', sale.uuid), isFalse);
      expect(await SyncStore(c1.db).readInt(SyncStore.cursor),
          greaterThan(told));
      // Counter 2 and Counter 3 never heard of the delete.
      await promoteC1();
      await settleShop(sim, [c2, c3]);
      expect(await holds(c1, 'invoices', sale.uuid), isTrue,
          reason: 'a counter brought it back');

      await comeBack(sim, c1, main);
      await settleShop(sim, [c2, c3]);
      Future<List<Object?>> onTheList() async => [
            for (final item in await ReviewList(c1.db).items())
              if (item.action == AuditAction.syncDeleteKept.db)
                item.details['row'],
          ];
      expect(await onTheList(), [sale.uuid]);
      for (final device in [c1, c2, c3]) {
        expect(await holds(device, 'invoices', sale.uuid), isTrue,
            reason: device.name);
        expect(await holds(device, 'invoices', other.uuid), isTrue,
            reason: device.name);
      }
      // It is retired: nothing says it a second time.
      expect((await sim.sync(main)).refused, SyncRefusal.revoked);
      expect(await onTheList(), [sale.uuid]);
    });

    test('A SALE WHOSE LINES ARRIVED AND WHOSE OWN ROW DID NOT (chaos '
        '22061: voided since, the connection cut before it) comes whole with '
        'the hand-in', () async {
      await settleShop(sim, [c1, c2, c3]);
      final sale = await shop.sell(main, {tea: 3});
      await shop.voidSale(main, sale.uuid);
      // Row by row, until the next one is the sale itself.
      final reader = SyncReader(main.db);
      for (;;) {
        final batch = await reader.read(
          after: await SyncStore(c1.db).readInt(SyncStore.cursor),
          limit: 1,
          forDevice: (await c1.identity()).deviceNo,
        );
        expect(batch.rows, isNotEmpty);
        if (batch.rows.any((row) => row.uuidHex == sale.uuid)) break;
        expect((await SyncApplier(c1.db).apply(batch)).accepted, isTrue);
      }
      expect(await SyncStore(c1.db).pendingCount(), greaterThan(0));
      expect(await holds(c1, 'invoices', sale.uuid), isFalse);
      await HubChange.promote(c1.db, approvedBy: 'Owner');
      seat(sim, c1, [c2, c3]);
      for (final device in [c2, c3]) {
        await HubChange.follow(device.db, await codeOf(c1));
      }
      await settleShop(sim, [c2, c3]);
      await comeBack(sim, c1, main);
      await settleShop(sim, [c2, c3]);
      for (final device in [c1, c2, c3]) {
        expect(await holds(device, 'invoices', sale.uuid), isTrue,
            reason: device.name);
        expect(
          await device.db.rawQuery(
            'SELECT 1 FROM invoice_items t JOIN invoices i '
            'ON i.id = t.invoice_id WHERE i.uuid = ?',
            [SyncSchema.uuidFromText(sale.uuid)],
          ),
          hasLength(1),
          reason: '${device.name}: with its line',
        );
      }
    });

    test('A SALE IT DELETED that the new main device did not have yet: '
        'when the counter that made it brings it, it is on the review list '
        '(once)', () async {
      late SimSale brought;
      await promoteC1(first: () async {
        brought = await shop.sell(c2, {tea: 3});
        await books.note(c2);
        expect((await sim.sync(c2)).refused, isNull);
        expect(
          await ArchiveRepository(main.db).deleteInvoice(
              (await SimShop.row(main, 'invoices', brought.uuid))!['id']!
                  as int),
          isTrue,
        );
      });
      // Counter 2 follows Counter 1 before it ever pulled the delete;
      // the old main device hands in first.
      seat(sim, c1, [c3]);
      await comeBack(sim, c1, main);
      expect(await holds(c1, 'invoices', brought.uuid), isFalse);
      seat(sim, c1, [c2, c3]);
      await settleShop(sim, [c2, c3]);
      final items = [
        for (final item in await ReviewList(c1.db).items())
          if (item.action == AuditAction.syncDeleteKept.db) item,
      ];
      if (await holds(c1, 'invoices', brought.uuid)) {
        expect(items.where((i) => i.details['row'] == brought.uuid),
            hasLength(1));
      } else {
        expect(items, isEmpty);
      }
      await settleShop(sim, [c2, c3]);
      expect(
        [
          for (final item in await ReviewList(c1.db).items())
            if (item.action == AuditAction.syncDeleteKept.db) item,
        ],
        hasLength(items.length),
      );
    });

    test('A COUNTER THAT FOLLOWS THE NEW MAIN DEVICE reaches it first and '
        'says which device it follows: it is retired by that alone and '
        'hands in', () async {
      await promoteC1();
      final away = await shop.sell(main, {tea: 4});
      await noteAll();
      await settleShop(sim, [c2, c3]);
      // Counter 2 still knows the old address: it reaches the old main
      // device first.
      seat(sim, main, [c2]);
      final met = await sim.sync(c2);
      seat(sim, c1, [c2, c3]);
      expect(met.handedIn, isFalse);
      expect((await Reconcile.replaced(main.db))?.byDevice, 1);
      expect((await HubChange.state(main.db)).replacedSure, isTrue);
      expect(await RemovedDevice.isRemoved(main.db), isTrue);
      expect(await HubChange.retireReplaced(main.db), isTrue);
      expect((await sim.sync(main)).handedIn, isTrue);
      await expectWhole('told by a counter');
      expect(await holds(c1, 'invoices', away.uuid), isTrue);
    });

    test('PROMOTE, then the new main device is MOVED before the old one is '
        'back: the old one hands in to the device the main device was '
        'moved to', () async {
      await promoteC1();
      final away = await shop.sell(main, {tea: 4});
      await noteAll();
      await settleShop(sim, [c2, c3]);
      final target = await LiveLink.open(sim, c2, hostFor(sim, c1));
      await target.caughtUp;
      await HubChange.startMove(c1.db, 2, approvedBy: 'Owner');
      await target.news(c1);
      await target.done;
      if (await Reconcile.replaced(c1.db) == null) {
        expect(await tell(sim, c2, c1), isTrue);
      }
      expect(await HubChange.finishMove(c1.db), isTrue);
      seat(sim, c2, [c1, c3]);
      await HubChange.follow(c3.db, await codeOf(c2));
      await settleShop(sim, [c1, c3]);
      // The new main device still waits for the old one.
      expect((await HandInDesk.states(c2.db))[0]?.replacedBy, isNotNull);
      expect([for (final f in await HubChange.formerHubs(c2.db)) f.no],
          contains(0));

      expect(await tell(sim, c2, main, to: 0), isTrue);
      expect((await Reconcile.replaced(main.db))?.byDevice, 2);
      expect(await HubChange.retireReplaced(main.db), isTrue);
      final back = await sim.sync(main);
      expect(back.handedIn, isTrue, reason: '${back.refusal}');
      await settleShop(sim, [c1, c3]);
      for (final device in [c1, c2, c3]) {
        expect(await holds(device, 'invoices', away.uuid), isTrue,
            reason: device.name);
      }
      await books.expectOnMainDevice(sim, when: 'moved');
      expect(await HandInDesk.isRetired(c2.db, 0), isTrue);
      cards.expectNeverTwice();
    });
  });

  group('THE OLD MAIN DEVICE COMES BACK with users of its own', () {
    test('both switched users on while apart — two primary owners meet: '
        'one owner everywhere, under one uuid, what either owner did points '
        'at it, nothing waits, the shop PIN signs in everywhere (chaos seeds '
        '1109, 1112, 5025…)', () async {
      await PinRepository(SettingsRepository(main.db)).set('1234');
      await sim.sync(c1);
      await HubChange.promote(c1.db, approvedBy: 'Owner');
      seat(sim, c1, [c2, c3]);
      for (final device in [c2, c3]) {
        await HubChange.follow(device.db, await codeOf(c1));
      }
      // Apart, each main device sets users up: its own primary owner.
      final newOwner =
          await UserRepository(c1.db).createPrimaryOwner(name: 'Rami');
      await settleShop(sim, [c2, c3]);
      final oldOwner =
          await UserRepository(main.db).createPrimaryOwner(name: 'Rami A');
      final cashier = await UserRepository(main.db).createUser(
        name: 'Mona',
        roleId: (await UserRepository(main.db).roles())
            .firstWhere((r) => r.presetKey == RolePreset.cashier)
            .id!,
        pin: '2222',
      );
      // The old owner's work, the way the app stamps it.
      final sale = await shop.sell(main, {tea: 4});
      await main.db.rawUpdate(
        'UPDATE invoices SET created_by_user_id = ? WHERE uuid = ?',
        [oldOwner.id, SyncSchema.uuidFromText(sale.uuid)],
      );

      await comeBack(sim, c1, main);
      await settleShop(sim, [c2, c3]);

      final ownerUuid = (await c1.db.query('users',
              columns: ['uuid'], where: 'id = ?', whereArgs: [newOwner.id]))
          .single['uuid'];
      for (final device in [c1, c2, c3]) {
        final owners = await device.db.query(
          'users',
          columns: ['uuid'],
          where: 'is_primary = 1',
        );
        expect(owners, hasLength(1), reason: device.name);
        expect(owners.single['uuid'], ownerUuid, reason: device.name);
        expect(await SyncStore(device.db).pending(), isEmpty,
            reason: '${device.name}: nothing waits');
        expect(
          (await device.db.rawQuery(
            'SELECT u.uuid FROM invoices i JOIN users u '
            'ON u.id = i.created_by_user_id WHERE i.uuid = ?',
            [SyncSchema.uuidFromText(sale.uuid)],
          ))
              .single['uuid'],
          ownerUuid,
          reason: '${device.name}: the old owner\'s sale is the owner\'s',
        );
        expect(
          await device.db.query('users',
              where: 'name = ?', whereArgs: [cashier.name]),
          hasLength(1),
          reason: device.name,
        );
        expect(
          await PinRepository(SettingsRepository(device.db)).verify('1234'),
          isA<PinCorrect>(),
          reason: '${device.name}: the owner signs in',
        );
      }
    });

    test('its new cashiers changed their own record, and each other\'s, after '
        'they had sold: rows that wait for each other — the sale arrives WITH '
        'ITS LINES, nothing is given up (chaos seed 30635)', () async {
      await PinRepository(SettingsRepository(main.db)).set('1234');
      await sim.sync(c1);
      await HubChange.promote(c1.db, approvedBy: 'Owner');
      seat(sim, c1, [c2, c3]);
      for (final device in [c2, c3]) {
        await HubChange.follow(device.db, await codeOf(c1));
      }
      final users = UserRepository(main.db);
      await users.createPrimaryOwner(name: 'Rami');
      final role = (await users.roles())
          .firstWhere((r) => r.presetKey == RolePreset.cashier)
          .id!;
      final ids = <String, int>{};
      final sales = <String, String>{};
      for (final (name, pin) in [
        ('Mona', '2222'),
        ('Sami', '3333'),
        ('Lina', '4444'),
      ]) {
        ids[name] =
            (await users.createUser(name: name, roleId: role, pin: pin)).id!;
        final sale = await shop.sell(main, {tea: 4});
        sales[name] = sale.uuid;
        await main.db.rawUpdate(
          'UPDATE invoices SET created_by_user_id = ? WHERE uuid = ?',
          [ids[name], SyncSchema.uuidFromText(sale.uuid)],
        );
      }
      // Mona by herself; Sami and Lina, each by the other. (These rows now
      // travel at their newest line: after the sales.)
      final changedBy = {'Mona': 'Mona', 'Sami': 'Lina', 'Lina': 'Sami'};
      for (final MapEntry(:key, :value) in changedBy.entries) {
        // (Signed in there: the stamp says who.)
        await main.db.update('local_state', {'user_id': ids[value]});
        await main.db.update('users', {'name': '$key B'},
            where: 'id = ?', whereArgs: [ids[key]]);
      }
      await main.db.update('local_state', {'user_id': null});

      await comeBack(sim, c1, main);
      await settleShop(sim, [c2, c3]);

      for (final device in [c1, c2, c3]) {
        expect(await SyncStore(device.db).pending(), isEmpty,
            reason: '${device.name}: nothing waits');
        for (final MapEntry(:key, :value) in changedBy.entries) {
          expect(
            (await device.db.rawQuery(
              'SELECT b.name FROM users u '
              'JOIN users b ON b.id = u.updated_by_user_id WHERE u.name = ?',
              ['$key B'],
            ))
                .map((r) => r['name']),
            ['$value B'],
            reason: '${device.name}: who changed $key',
          );
          expect(
            (await device.db.rawQuery(
              'SELECT u.name, (SELECT COUNT(*) FROM invoice_items l '
              'WHERE l.invoice_id = i.id) AS lines FROM invoices i '
              'JOIN users u ON u.id = i.created_by_user_id WHERE i.uuid = ?',
              [SyncSchema.uuidFromText(sales[key]!)],
            ))
                .single,
            {'name': '$key B', 'lines': 1},
            reason: '${device.name}: the sale of $key',
          );
        }
      }
      expect(
        await c1.db.query('audit_log',
            where: 'action = ?', whereArgs: [AuditAction.syncDropped.db]),
        isEmpty,
      );
    });

    test('the new main device deleted a role nobody had; the old one gave it '
        'to a user while apart — the role comes back everywhere, the user '
        'has it, nothing waits (chaos seed 5063)', () async {
      await PinRepository(SettingsRepository(main.db)).set('1234');
      final roleId = await UserRepository(main.db)
          .saveRole(const Role(name: 'Night shift'));
      final roleUuid = (await main.db.query('roles',
              columns: ['uuid'], where: 'id = ?', whereArgs: [roleId]))
          .single['uuid'];
      await sim.sync(c1);
      await HubChange.promote(c1.db, approvedBy: 'Owner');
      seat(sim, c1, [c2, c3]);
      for (final device in [c2, c3]) {
        await HubChange.follow(device.db, await codeOf(c1));
      }
      // The new main device: nobody has the role — it goes.
      final there = (await c1.db.query('roles',
              columns: ['id'], where: 'uuid = ?', whereArgs: [roleUuid]))
          .single['id']! as int;
      await UserRepository(c1.db).deleteRole(there);
      await settleShop(sim, [c2, c3]);
      // The old one, apart: somebody gets it.
      await UserRepository(main.db).createPrimaryOwner(name: 'Rami');
      await UserRepository(main.db)
          .createUser(name: 'Sami', roleId: roleId, pin: '3333');

      await comeBack(sim, c1, main);
      await settleShop(sim, [c2, c3]);

      Future<Set<String>> roles(SimDevice device) async => {
            for (final r in await device.db.query('roles', columns: ['uuid']))
              SyncSchema.uuidText(r['uuid']),
          };
      final shopRoles = await roles(c1);
      expect(shopRoles, contains(SyncSchema.uuidText(roleUuid)));
      for (final device in [c1, c2, c3]) {
        expect(await SyncStore(device.db).pending(), isEmpty,
            reason: '${device.name}: nothing waits');
        expect(await roles(device), shopRoles, reason: device.name);
        expect(
          (await device.db.rawQuery(
            'SELECT r.uuid FROM users u JOIN roles r ON r.id = u.role_id '
            'WHERE u.name = ?',
            ['Sami'],
          ))
              .single['uuid'],
          roleUuid,
          reason: '${device.name}: Sami has the role',
        );
      }
    });
  });

  group('THE OLD MAIN DEVICE COMES BACK with cards loaded while away', () {
    test('its pool was empty at the promote (nothing locked), it loaded cards '
        'under its own key while away: back, its key goes over with them — '
        'every card the new main device owns, it can read and sell '
        '(chaos seed 1011)', () async {
      // Its own pool sold out: the promote locks nothing.
      final left = await cards.canSell(main, card);
      if (left > 0) await cards.sell(main, card, qty: left);
      await sim.sync(c1);
      await HubChange.promote(c1.db, approvedBy: 'Owner');
      expect((await HubChange.state(c1.db)).lockedPool, isNull);
      // Away, the old main device loads cards and sells one of them.
      final loadedAway = await cards.load(card, 6);
      await cards.sell(main, card);
      seat(sim, c1, [c2, c3]);
      for (final device in [c2, c3]) {
        await HubChange.follow(device.db, await codeOf(c1));
      }
      await settleShop(sim, [c2, c3]);

      await comeBack(sim, c1, main);
      await settleShop(sim, [c2, c3]);

      expect((await HubChange.state(main.db)).handOverDue, isFalse);
      expect(await keyOf(c1), await keyOf(main),
          reason: 'its key went over with its cards');
      // No code is owned by a device that cannot read it: the new main
      // device reads every unsold card it owns.
      final c1No = (await c1.identity()).deviceNo;
      final owned = await c1.db.rawQuery(
        'SELECT ${CodeLeases.cipherSql} AS code_cipher FROM voucher_codes c '
        "WHERE c.status = 'AVAILABLE' AND c.reserved_device_id = ?",
        ['$c1No'],
      );
      expect(owned, isNotEmpty);
      for (final row in owned) {
        await c1.cipher.decrypt(row['code_cipher']! as Uint8List);
      }
      // …and sells them all, the cards loaded away among them.
      final sellable = await cards.canSell(c1, card);
      final sold = await cards.sell(c1, card, qty: sellable);
      expect(sold.toSet().intersection(loadedAway.toSet()), isNotEmpty);
      await settleShop(sim, [c2, c3]);
      await cards.expectOneOwner([c1, c2, c3]);
      cards.expectNeverTwice();
    });

    test('IT NEVER COMES BACK: cards a counter gives back under its key go '
        'into the locked pool — counted, shown, sold by nobody — until the '
        'owner imports its key; then they sell', () async {
      // Its own pool sold out: the promote locks nothing.
      final left = await cards.canSell(main, card);
      if (left > 0) await cards.sell(main, card, qty: left);
      await sim.sync(c1);
      await HubChange.promote(c1.db, approvedBy: 'Owner');
      expect((await HubChange.state(c1.db)).lockedPool, isNull);
      seat(sim, c1, [c2, c3]);
      for (final device in [c2, c3]) {
        await HubChange.follow(device.db, await codeOf(c1));
      }
      await settleShop(sim, [c2, c3]);
      final own = await cards.canSell(c1, card);

      // The owner takes Counter 2's cards back: they were handed by the old
      // main device, under its key.
      final c2No = (await c2.identity()).deviceNo;
      final recalled = await cards.canSell(c2, card);
      expect(recalled, greaterThan(0));
      await CodeLeases(c1.db).setHold(c2No, on: true);
      await settleShop(sim, [c2, c3]);
      expect(await cards.canSell(c2, card), 0);

      final state = await HubChange.state(c1.db);
      expect(state.lockedPool, 0, reason: 'shown as the old main device\'s');
      expect(state.lockedCodes, recalled);
      expect((await cards.census(card))['device:0'], recalled);
      // Nobody sells them: not the main device, not a counter it tops up.
      expect(await cards.canSell(c1, card), own);
      await CodeLeases(c1.db).setHold(c2No, on: false);
      await settleShop(sim, [c2, c3]);
      expect((await cards.census(card))['device:0'], recalled);
      final mine = await cards.canSell(c1, card);
      if (mine > 0) await cards.sell(c1, card, qty: mine);
      expect(await cards.trySell(c1, card), 0);

      // The old key from a backup: they are this device's, and sell.
      final key = Uint8List.fromList(base64Decode(await keyOf(main)));
      expect(
        await CodeKeyImport(c1.db, c1.cipher)
            .run(key, pool: 0, approvedBy: 'Owner'),
        recalled,
      );
      expect((await HubChange.state(c1.db)).lockedPool, isNull);
      expect(await cards.canSell(c1, card), recalled);
      await cards.sell(c1, card, qty: recalled);
      await settleShop(sim, [c2, c3]);
      await cards.expectOneOwner([c1, c2, c3]);
      cards.expectNeverTwice();
    });
  });

  // ---- 4. MOVE ---------------------------------------------------------------

  group('MOVE: both are there; the main device is moved to a counter', () {
    test('the target takes everything, then over; the old main device '
        'becomes its counter; a counter that was connected follows without a '
        'code, one that was away scans it', () async {
      final before = await shop.sell(c2, {tea: 1});
      await sim.sync(c2);
      final onMain = await shop.sell(main, {tea: 2});
      final notYet = await shop.sell(c1, {tea: 3});
      final watcher = await LiveLink.open(sim, c2, hostFor(sim, main));
      await watcher.caughtUp;
      final target = await LiveLink.open(sim, c1, hostFor(sim, main));
      await target.caughtUp;

      await HubChange.startMove(main.db, 1, approvedBy: 'Owner');
      // Meanwhile: no card on the old main device; no other device's work
      // is taken — Counter 3 connects with a sale and its push waits.
      await expectLater(
        cards.sell(main, card),
        throwsA(isA<CardsMovingException>()),
      );
      final held = await shop.sell(c3, {tea: 4});
      final c3Sync = sim.sync(c3);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(await holds(main, 'invoices', held.uuid), isFalse);
      expect(await HubChange.moving(main.db), 1);

      await target.news(main);
      await target.done;
      expect(target.promoted, isTrue);
      expect((await c1.identity()).role, DeviceRole.hub);
      expect((await Reconcile.replaced(main.db))?.byDevice, 1);
      // Counter 3's waiting push is answered: the main device is Counter 1
      // now — and it follows, without a code.
      final told = await c3Sync;
      expect(told.refused, SyncRefusal.stale);
      expect(await SyncStore(c3.db).readBytes(SyncStore.hubKey), c1.publicKey);
      expect(await holds(main, 'invoices', held.uuid), isFalse);
      // The old main device tells the devices connected to it, then becomes
      // a counter of the new one by itself.
      await watcher.session.tellReplaced(
        await HubChange.refusalDetails(main.db, (await main.identity()).epoch),
      );
      await watcher.done;
      expect(watcher.refused?.reason, SyncRefusal.stale);
      expect(await SyncStore(c2.db).readBytes(SyncStore.hubKey), c1.publicKey,
          reason: 'it follows the device it was told of');
      expect(await HubChange.finishMove(main.db), isTrue);
      expect((await main.identity()).role, DeviceRole.client);
      // A device that was away scans the new code (here: Counter 3 again —
      // the same key, nothing changes).
      await HubChange.follow(c3.db, await codeOf(c1));

      seat(sim, c1, [c2, c3, main]);
      await settleShop(sim, [c2, c3, main]);
      for (final device in [c1, c2, c3, main]) {
        for (final sale in [before, onMain, notYet, held]) {
          expect(await holds(device, 'invoices', sale.uuid), isTrue,
              reason: device.name);
        }
      }
      expect(await keyOf(c1), await keyOf(main));
      expect((await HubChange.state(c1.db)).lockedPool, isNull);
      await cards.sell(c1, card);
      await cards.expectOneOwner([c1, c2, c3, main]);
      cards.expectNeverTwice();
      final moves = await notes(c1, AuditAction.hubMove);
      expect(moves.where((m) => m['took_over'] == 1), hasLength(1));
    });

    // Chaos seed 3060 of `SOUQI_14D=all`: the device that took over kept no
    // note of the deletes it had carried out, and the reconcile of a counter
    // that had not heard of them brought the rows back for the whole shop.
    test('WHAT THE OWNER DELETED BEFORE THE MOVE stays deleted: a counter '
        'that had not heard of it loses it too, and brings nothing back',
        () async {
      final gone = await shop.sell(main, {tea: 5});
      final stays = await shop.sell(main, {tea: 2});
      final unused = await shop.product(main, 'Never sold');
      await settleShop(sim, [c1, c2, c3]);
      expect(await ArchiveRepository(main.db).deleteInvoice(gone.id), isTrue);
      await main.db.delete(
        'products',
        where: 'uuid = ?',
        whereArgs: [SyncSchema.uuidFromText(unused)],
      );
      // Counter 1 hears of it; Counters 2 and 3 are away.
      await settleShop(sim, [c1]);
      expect(await holds(c1, 'invoices', gone.uuid), isFalse);
      expect(await holds(c2, 'invoices', gone.uuid), isTrue);
      expect(await holds(c2, 'products', unused), isTrue);

      final target = await LiveLink.open(sim, c1, hostFor(sim, main));
      await target.caughtUp;
      await HubChange.startMove(main.db, 1, approvedBy: 'Owner');
      await target.news(main);
      await target.done;
      expect(target.promoted, isTrue);
      // Tidying the log does not lose it while somebody has not heard.
      await SyncRepository(c1.db).compact();
      if (await Reconcile.replaced(main.db) == null) {
        expect(await tell(sim, c1, main), isTrue);
      }
      expect(await HubChange.finishMove(main.db), isTrue);
      seat(sim, c1, [c2, c3, main]);
      for (final device in [c2, c3]) {
        await HubChange.follow(device.db, await codeOf(c1));
      }
      await settleShop(sim, [c2, c3, main]);
      for (final device in [c1, c2, c3, main]) {
        expect(await holds(device, 'invoices', gone.uuid), isFalse,
            reason: '${device.name}: the deleted sale');
        expect(await holds(device, 'products', unused), isFalse,
            reason: '${device.name}: the deleted product');
        expect(await holds(device, 'invoices', stays.uuid), isTrue,
            reason: '${device.name}: the other sale');
      }
      // Everybody has heard: the notes go like any other.
      await SyncRepository(c1.db).compact();
      expect(await c1.db.query('deleted_rows'), isEmpty);
    });

    test('the target greeting again STILL A COUNTER ends the move', () async {
      await HubChange.startMove(main.db, 1, approvedBy: 'Owner');
      final again = await sim.sync(c1);
      expect(again.refused, isNull);
      expect(await HubChange.moving(main.db), isNull);
      expect((await main.identity()).role, DeviceRole.hub);
      await cards.sell(main, card);
      cards.expectNeverTwice();
    });

    for (final side in const ['main', 'target']) {
      for (var cut = 1; cut <= 5; cut++) {
        test('a move CUT after message $cut of the $side: exactly one main '
            'device, nothing lost', () async {
          final sales = [
            await shop.sell(main, {tea: 1}),
            await shop.sell(c1, {tea: 2}),
            await shop.sell(c2, {tea: 3}),
          ];
          final target = await LiveLink.open(sim, c1, hostFor(sim, main));
          await target.caughtUp;
          await HubChange.startMove(main.db, 1, approvedBy: 'Owner');
          target.cutAfter(side == 'main', cut);
          await target.news(main);
          await target.done;

          // What the world does next.
          if ((await c1.identity()).role == DeviceRole.hub) {
            // The new main device reaches the old one (`HubRuntime`).
            if (await Reconcile.replaced(main.db) == null) {
              expect(await tell(sim, c1, main), isTrue);
            }
            expect(await HubChange.finishMove(main.db), isTrue);
            seat(sim, c1, [c2, c3, main]);
            for (final device in [c2, c3]) {
              await HubChange.follow(device.db, await codeOf(c1));
            }
          } else {
            // It comes again as a counter: the move is off.
            final again = await sim.sync(c1);
            expect(again.refused, isNull);
            expect(await HubChange.moving(main.db), isNull);
          }
          final all = [main, c1, c2, c3];
          expect(await roleCount(all, DeviceRole.hub), 1);
          await settleShop(sim, sim.clients.toList());
          for (final device in all) {
            for (final sale in sales) {
              expect(await holds(device, 'invoices', sale.uuid), isTrue,
                  reason: '${device.name} ${sale.uuid}');
            }
          }
          await cards.sell(sim.hub, card);
          await cards.expectOneOwner(all);
          cards.expectNeverTwice();
        });
      }
    }

    test('the target killed between taking the key and making itself the '
        'main device: it stays a counter, sells its cards, the move ends',
        () async {
      final ownBefore = await cards.canSell(c1, card);
      // What `takeOver` does first, then the app is killed.
      final key = Uint8List.fromList(base64Decode(await keyOf(main)));
      await CodeKeyImport(c1.db, c1.cipher).stage(key);
      await CodeKeyImport(c1.db, CodeCipher(c1.keys)).resume();
      c1.cipher.forget();
      expect((await c1.identity()).role, DeviceRole.client);
      expect(await cards.canSell(c1, card), ownBefore);
      await cards.sell(c1, card);
      await HubChange.startMove(main.db, 1, approvedBy: 'Owner');
      await sim.sync(c1);
      expect(await HubChange.moving(main.db), isNull);
      await settleShop(sim, [c1, c2, c3]);
      await cards.expectOneOwner([main, c1, c2, c3]);
      cards.expectNeverTwice();
    });
  });

  group('AFTER A MOVE, A PROMOTE before anybody heard of the move', () {
    /// The main device is moved to Counter 1; nobody connects after.
    Future<void> moveToC1() async {
      final target = await LiveLink.open(sim, c1, hostFor(sim, main));
      await target.caughtUp;
      await HubChange.startMove(main.db, 1, approvedBy: 'Owner');
      await target.news(main);
      await target.done;
      if (await Reconcile.replaced(main.db) == null) {
        expect(await tell(sim, c1, main), isTrue);
      }
      expect(await HubChange.finishMove(main.db), isTrue);
    }

    /// Who each device's list says the main device is: device number →
    /// `is_hub`.
    Future<Map<int, int>> list(SimDevice device) async => {
          for (final r in await device.db.query('devices',
              columns: ['device_no', 'is_hub']))
            r['device_no']! as int: r['is_hub']! as int,
        };

    test('the old main device, moved away from and never connected since, '
        'is promoted while Counter 1 is away: it goes ABOVE Counter 1\'s '
        'epoch — Counter 1, back, is told and yields (chaos seed 5098)',
        () async {
      await moveToC1();
      final c1Epoch = (await c1.identity()).epoch;
      // Counter 1 is away; the old main device never connected to it.
      final result = await HubChange.promote(main.db, approvedBy: 'Owner');
      expect(result.fromDevice, 1, reason: 'it replaces Counter 1');
      expect(result.epoch, greaterThan(c1Epoch));

      expect(await tell(sim, main, c1), isTrue,
          reason: 'Counter 1 is told that the old main device is the main '
              'device');
      // It hands in (app 1.4.4) and is retired.
      expect(await HubChange.retireReplaced(c1.db), isTrue);
      seat(sim, main, [c2, c3]);
      for (final device in [c2, c3]) {
        await HubChange.follow(device.db, await codeOf(main));
      }
      expect((await sim.sync(c1)).handedIn, isTrue);
      await settleShop(sim, [c2, c3]);
      expect(await roleCount([main, c1, c2, c3], DeviceRole.hub), 1);
      expect((await list(main))[0], 1);
      for (final device in [c1, c2, c3]) {
        expect(await list(device), await list(main), reason: device.name);
      }
    });

    test('a counter that followed Counter 1 over its code and never '
        'connected is promoted while Counter 1 is away: every list says the '
        'same main device, the old main device that follows it too; '
        'Counter 1, back, yields (chaos seed 1050)', () async {
      await moveToC1();
      final c1Epoch = (await c1.identity()).epoch;
      expect(await followOverCode(sim, c2, c1), 'Counter 1');
      expect((await list(c2))[1], 1, reason: 'Counter 2 follows Counter 1');
      // Counter 1 is away; Counter 2 never connected to it.
      final result = await HubChange.promote(c2.db, approvedBy: 'Owner');
      expect(result.fromDevice, 1, reason: 'it replaces Counter 1');
      expect(result.epoch, greaterThan(c1Epoch));
      // The old main device and Counter 3 follow Counter 2.
      seat(sim, c2, [main, c3]);
      for (final device in [main, c3]) {
        await followOverCode(sim, device, c2);
      }
      await settleShop(sim, [main, c3]);
      final shopList = await list(c2);
      expect(shopList[2], 1);
      expect(shopList.values.where((h) => h == 1), hasLength(1));
      for (final device in [main, c3]) {
        expect(await list(device), shopList, reason: device.name);
      }

      expect(await tell(sim, c2, c1), isTrue,
          reason: 'Counter 1 is told that Counter 2 is the main device');
      expect(await HubChange.retireReplaced(c1.db), isTrue);
      expect((await sim.sync(c1)).handedIn, isTrue);
      await settleShop(sim, [main, c3]);
      expect(await roleCount([main, c1, c2, c3], DeviceRole.hub), 1);
      for (final device in [main, c1, c3]) {
        expect(await list(device), shopList, reason: device.name);
      }
    });

    test('a counter that was GREETED by Counter 1 and cut before the two '
        'reconciled is promoted: it goes ABOVE the epoch it was greeted '
        'with — Counter 1, back, is told and yields (chaos seed 3089)',
        () async {
      await moveToC1();
      final c1Epoch = (await c1.identity()).epoch;
      seat(sim, c1, [main, c2, c3]);
      // Counter 2 follows without being told the epoch; one greeting, then
      // the connection is lost.
      await HubChange.follow(c2.db, await codeOf(c1));
      final cut = await sim.sync(c2, cutAfter: 1);
      expect(cut.cut, isTrue);
      expect(cut.caughtUp, isFalse);
      expect((await c2.identity()).epoch, lessThan(c1Epoch),
          reason: 'it never reconciled');

      final result = await HubChange.promote(c2.db, approvedBy: 'Owner');
      expect(result.epoch, greaterThan(c1Epoch));
      expect(await tell(sim, c2, c1), isTrue,
          reason: 'Counter 1 is told that Counter 2 is the main device');
      expect(await HubChange.retireReplaced(c1.db), isTrue);
      expect(await roleCount([main, c1, c2, c3], DeviceRole.hub), 1);
    });
  });

  // ---- 5. REPLACE A DEVICE -------------------------------------------------

  group('REPLACE A DEVICE with a new phone', () {
    test('a new number, the old name and prefix, numbers 1,000 above the old '
        'last; the old device stays in the list, removed, and still hands in',
        () async {
      await SyncRepository(main.db).setNumberPrefix('M');
      await sim.sync(c2);
      for (var i = 0; i < 3; i++) {
        await shop.sell(c2, {tea: 1});
      }
      await sim.sync(c2);
      final last = (await shop.sell(c2, {tea: 1})).invoiceNo; // not sent
      final prefix = (await c2.identity()).numberPrefix;
      expect(prefix, isNotEmpty);

      final phone = await sim.join('Phone', replaces: 2);
      final me = await phone.identity();
      expect(me.deviceNo, isNot(2));
      expect(me.deviceName, 'Counter 2');
      expect(me.numberPrefix, prefix);
      final row = (await main.db.query('devices',
              where: 'device_no = ?', whereArgs: [me.deviceNo]))
          .single;
      expect(row['name'], 'Counter 2');
      expect(row['prefix'], prefix);
      final old = (await main.db.query('devices',
              where: 'device_no = ?', whereArgs: [2]))
          .single;
      expect(old['revoked_at'], isNotNull);
      expect(await SyncStore(main.db).read(HubChange.replacedKey(me.deviceNo)), 2);
      expect(await SyncRepository(main.db).prefixUsedByOthers(prefix, me.deviceNo),
          isFalse);
      final said = await notes(main, AuditAction.deviceReplace);
      expect(said.single['replaced'], 2);
      // Its papers go on above the old device's (the last one it sent).
      final base = me.deviceNo * SyncSchema.numberSpan;
      final sent = last - 1 - 2 * SyncSchema.numberSpan;
      final sale = await shop.sell(phone, {tea: 1});
      expect(sale.invoiceNo, base + sent + 1000);
      await settleShop(sim, [c1, c3, phone]);
      // The old phone comes back once: it hands in its last sale.
      final handIn = await sim.sync(c2);
      expect(handIn.refused, SyncRefusal.revoked);
      expect(await holds(main, 'invoices', (await SimShop.uuidOf(
          c2.db, 'invoices', (await c2.db.query('invoices',
                  where: 'invoice_no = ?', whereArgs: [last]))
              .single['id']! as int))), isTrue);
      await cards.expectOneOwner([main, c1, c3, phone]);
      cards.expectNeverTwice();
    });

    test('a replacement that never completes (the new phone never had its '
        'copy) leaves the old device exactly as it was', () async {
      final before = await shop.sell(c2, {tea: 1});
      await sim.sync(c2);
      final handedBefore = await HubChange.poolSize(main.db, 2);
      final devices = DeviceRepository(main.db);
      final grant = await devices.admit(
        PairRequest(
          installId: 'never-finished',
          name: 'Phone',
          publicKey: Uint8List.fromList(List.filled(32, 7)),
          appVersion: Sim.appVersion,
          schemaVersion:
              (await main.db.rawQuery('PRAGMA user_version')).first.values.first!
                  as int,
        ),
        maxDevices: 10,
        shopName: 'Shop',
        replaces: 2,
      );
      expect(grant.starts, isNotNull);
      expect(grant.name, 'Counter 2');
      // Admitted, not yet complete: Counter 2 is untouched.
      final old = (await main.db.query('devices',
              where: 'device_no = ?', whereArgs: [2]))
          .single;
      expect(old['revoked_at'], isNull);
      expect(await notes(main, AuditAction.deviceReplace), isEmpty);
      // The connection ends before the new phone said it has its copy.
      await devices.cancelAdmission(grant.deviceNo);
      expect(
        (await main.db.query('devices',
                where: 'device_no = ?', whereArgs: [2]))
            .single['revoked_at'],
        isNull,
      );
      expect(await SyncStore(main.db).read(HubChange.replacedKey(grant.deviceNo)),
          isNull);
      expect(
        await SyncStore(main.db)
            .read(ReplacedDevice.pendingKey(grant.deviceNo)),
        isNull,
      );
      expect(await notes(main, AuditAction.deviceReplace), isEmpty);
      expect(await HubChange.poolSize(main.db, 2), handedBefore,
          reason: 'its cards are not frozen');
      // It goes on syncing and selling as before.
      final after = await shop.sell(c2, {tea: 2});
      final again = await sim.sync(c2);
      expect(again.refused, isNull);
      for (final sale in [before, after]) {
        expect(await holds(main, 'invoices', sale.uuid), isTrue);
      }
      await cards.sell(c2, card);
      await settleShop(sim, [c1, c2, c3]);
      await cards.expectOneOwner([main, c1, c2, c3]);
      cards.expectNeverTwice();
    });
  });
}

/// ONE CONNECTION THAT STAYS OPEN (as the app's does): the client is
/// caught up and waits for the main device's word.
class LiveLink {
  LiveLink._(this.clientEnd, this.hubEnd, this.session);

  final MemoryLink clientEnd;
  final MemoryLink hubEnd;
  final HubSession session;
  final Completer<void> _caughtUp = Completer<void>();
  late final Future<void> done;
  SyncRefusedException? refused;
  bool promoted = false;

  Future<void> get caughtUp => _caughtUp.future;

  static Future<LiveLink> open(Sim sim, SimDevice client, HubHost host) async {
    final (clientEnd, hubEnd) = MemoryLink.pair();
    final hubDb = host.codeCipher == sim.hub.cipher ? sim.hub.db : null;
    final no = (await client.identity()).deviceNo;
    final session = HubSession(
      db: hubDb!,
      link: hubEnd,
      host: host,
      peerDeviceNo: no,
      peerAddress: '192.168.1.3',
    );
    final live = LiveLink._(clientEnd, hubEnd, session);
    final serving = session.run();
    final running = ClientSession(
      db: client.db,
      link: clientEnd,
      appVersion: Sim.appVersion,
      batchLimit: client.batchLimit,
      pushLimit: client.pushLimit,
      codeCipher: client.cipher,
      outboxPoll: const Duration(milliseconds: 20),
      events: ClientEvents(
        onCaughtUp: (_) {
          if (!live._caughtUp.isCompleted) live._caughtUp.complete();
        },
        onPromoted: () => live.promoted = true,
      ),
    ).run().then<void>(
      (_) {},
      onError: (Object error) {
        if (error is SyncRefusedException) live.refused = error;
      },
    );
    live.done = Future.wait([running, serving]).then((_) {
      if (!live._caughtUp.isCompleted) live._caughtUp.complete();
    });
    return live;
  }

  /// The main device's log has grown: it says so.
  Future<void> news(SimDevice hub) async =>
      session.notify(await SyncRepository(hub.db).head());

  /// The link is cut once [hubSide] (or the client) has sent [count] more
  /// messages.
  void cutAfter(bool hubSide, int count) {
    final end = hubSide ? hubEnd : clientEnd;
    final from = end.sent;
    end.onSend = (message) {
      if (end.sent - from >= count) end.cut();
    };
  }
}

/// A card the old main device loaded, loaded again on [device] (the
/// promoted main device, with its own key).
abstract final class VoucherLoad {
  static Future<void> again(
    Sim sim,
    SimDevice device,
    String product,
    String code,
  ) async {
    final id = (await SimCards.idOf(device, product))!;
    final now = DateTime.now().millisecondsSinceEpoch;
    final batch = (await device.db.query('voucher_batches', limit: 1)).single;
    await device.db.insert('voucher_codes', {
      'product_id': id,
      'batch_id': batch['id'],
      'code_cipher': await device.cipher.encrypt(code),
      'code_hash': await device.cipher.hash(code),
      'status': 'AVAILABLE',
      'reserved_device_id': '${(await device.identity()).deviceNo}',
      'created_at': now,
    });
  }
}
