import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/sync/byte_pipe.dart';
import 'package:souqi/core/sync/discovery.dart';
import 'package:souqi/core/sync/lan.dart';
import 'package:souqi/core/sync/noise_link.dart';
import 'package:souqi/core/sync/pairing_code.dart';
import 'package:souqi/core/sync/sync_keys.dart';
import 'package:souqi/core/sync/sync_platform.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/client_session.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/shop_joiner.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_runtime.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/sync/fake_sync_platform.dart';
import '../data/db_test_utils.dart';

/// THE SYNC AS THE APP RUNS IT, OVER REAL SOCKETS (this machine's
/// loopback): the Hub's listener, the encrypted handshake, the code for
/// adding a device, a client's connection that comes back by itself.
/// What travels and how it is applied is the simulator's business
/// (sync_engine_test.dart, sync_chaos_test.dart); here it is the wiring.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    LanSockets.allowLoopbackForTests = true;
  });
  tearDownAll(() => LanSockets.allowLoopbackForTests = false);

  const appVersion = '1.4.1+9';

  late Directory root;
  late AppDatabase hubDb;
  late MemorySyncKeyStore hubKeys;
  late FakeSyncPlatform hubPlatform;
  late HubRuntime hub;
  final open = <AppDatabase>[];
  final running = <SyncRuntime>[];

  Future<AppDatabase> device(String name) async {
    final dir = Directory(p.join(root.path, name, 'databases'));
    await dir.create(recursive: true);
    final db = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: p.join(dir.path, AppDatabase.fileName),
    );
    open.add(db);
    return db;
  }

  FakeSyncPlatform loopback() => FakeSyncPlatform()
    ..info = const LanNetworkInfo(wifi: true, addresses: ['127.0.0.1']);

  HubRuntime hubRuntime({int maxDevices = 3}) {
    final runtime = HubRuntime(
      db: hubDb.db,
      keys: hubKeys,
      platform: hubPlatform,
      appVersion: appVersion,
      factory: databaseFactoryFfi,
      workDir: () async => Directory(p.join(root.path, 'hub', 'work')),
      maxDevices: () async => maxDevices,
      shopName: () async => 'Test shop',
      notice: const HubNotice(title: 'T', text: 'X', channelName: 'C'),
      port: 0,
      pollEvery: const Duration(milliseconds: 40),
    );
    running.add(runtime);
    return runtime;
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('souqi-runtime-');
    hubDb = await device('hub');
    hubKeys = MemorySyncKeyStore();
    hubPlatform = loopback();
    await SyncRepository(hubDb.db).setDeviceName('Main');
    await DeviceRepository(hubDb.db).becomeHub(
      publicKey: await hubKeys.devicePublicKey(),
      appVersion: appVersion,
    );
    hub = hubRuntime();
    await hub.start();
  });

  tearDown(() async {
    for (final runtime in running) {
      await runtime.stop();
    }
    running.clear();
    for (final db in open) {
      try {
        await db.close();
      } on Object {
        // Closed by a join.
      }
    }
    open.clear();
    try {
      await root.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle for a moment.
    }
  });

  /// A phone joins with the Hub's open code, as the join screen does.
  Future<(AppDatabase, MemorySyncKeyStore)> join(
    String name,
    PairingOffer offer,
  ) async {
    final phone = await device(name);
    await SyncRepository(phone.db).setDeviceName(name);
    final keys = MemorySyncKeyStore();
    final link = await PairingDialer.open(offer);
    final identity = (await SyncRepository(phone.db).identity())!;
    final joined = await ShopJoiner(
      factory: databaseFactoryFfi,
      keys: InMemoryKeyStore(),
    ).join(
      live: phone,
      closeLive: phone.close,
      session: JoinSession(link),
      request: PairRequest(
        installId: identity.deviceId,
        name: name,
        publicKey: await keys.devicePublicKey(),
        appVersion: appVersion,
        schemaVersion: AppDatabase.schemaVersion,
        model: 'test',
      ),
      hubAddress: '127.0.0.1:${offer.port}',
      backupName: 'souqi-backup-test.souqi',
      expectHubKeyId: offer.hubKeyFingerprint,
    );
    open.add(joined.database);
    return (joined.database, keys);
  }

  ClientRuntime clientRuntime(AppDatabase db, MemorySyncKeyStore keys) {
    final runtime = ClientRuntime(
      db: db.db,
      keys: keys,
      platform: FakeSyncPlatform(),
      appVersion: appVersion,
      retryFirst: const Duration(milliseconds: 60),
      retryMax: const Duration(milliseconds: 200),
      outboxPoll: const Duration(milliseconds: 100),
      pendingEvery: const Duration(milliseconds: 100),
      find: (address, port) => Stream.value(
        HubCandidate(
          address: address ?? '127.0.0.1',
          port: port ?? hub.status.port,
          how: HubFoundBy.lastKnown,
        ),
      ),
    );
    running.add(runtime);
    return runtime;
  }

  Future<void> until(
    bool Function() done, {
    String what = '',
    Duration within = const Duration(seconds: 15),
  }) async {
    final end = DateTime.now().add(within);
    while (!done()) {
      if (DateTime.now().isAfter(end)) fail('timed out waiting for $what');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  test('the Hub listens on its private address, announces the shop and '
      'shows its notification; stopped, all of it is gone', () async {
    expect(hub.status.phase, SyncPhase.upToDate);
    expect(hub.status.addresses, ['127.0.0.1']);
    expect(hub.status.port, greaterThan(0));
    expect(hubPlatform.registered?.name, startsWith('souqi-'));
    expect(hubPlatform.registered?.port, hub.status.port);
    expect(hubPlatform.hubService, isNotNull);

    final port = hub.status.port;
    await hub.stop();
    expect(hubPlatform.registered, isNull);
    expect(hubPlatform.hubService, isNull);
    await expectLater(
      LanSockets.connect('127.0.0.1', port,
          timeout: const Duration(seconds: 1)),
      throwsA(isA<SocketException>()),
    );
  });

  test('a phone joins with the open code, then syncs by itself: what the '
      'Hub changes arrives while both are open; removed, it is told so',
      () async {
    await insertProduct(hubDb.db, name: 'Tea');
    final pairing = (await hub.openPairing())!;
    hub.approver = (request) async => request.name == 'Counter 2';
    expect(hub.status.pairingOpen, isTrue);
    expect(pairing.added, isNull);

    final (db, keys) = await join('Counter 2', pairing.offer);
    expect(await db.db.query('products'), hasLength(1));
    // The phone said its copy is in place: the code knows what became of
    // the phone that took it (what the "add a device" page waits for).
    await until(() => pairing.added != null, what: 'the code to say so');
    expect(pairing.added, isTrue);
    // The code served its one device.
    await until(() => !hub.status.pairingOpen, what: 'the code to close');
    expect(hub.pairing, isNull);

    final applied = <String>{};
    final client = ClientRuntime(
      db: db.db,
      keys: keys,
      platform: FakeSyncPlatform(),
      appVersion: appVersion,
      retryFirst: const Duration(milliseconds: 60),
      onApplied: applied.addAll,
      find: (address, port) => Stream.value(
        HubCandidate(
          address: '127.0.0.1',
          port: hub.status.port,
          how: HubFoundBy.lastKnown,
        ),
      ),
    );
    running.add(client);
    await client.start();
    await until(() => client.status.phase == SyncPhase.upToDate,
        what: 'the first sync');
    expect(client.status.hubName, 'Main');
    expect(hub.status.connected, 1);

    await hubDb.db.update('products', {'price_minor': 4321});
    await until(() => applied.contains('products'), what: 'the new price');
    expect((await db.db.query('products')).single['price_minor'], 4321);

    final no = (await SyncRepository(db.db).identity())!.deviceNo;
    expect(await hub.revoke(no), isTrue);
    await until(() => client.status.problem == SyncProblem.removed,
        what: 'the removal to be noticed');
    expect(client.status.phase, SyncPhase.problem);
    await until(() => hub.status.connected == 0, what: 'the link to end');
  });

  test('the Hub goes away and comes back: the client finds it again and '
      'catches up', () async {
    final pairing = (await hub.openPairing())!;
    hub.approver = (_) async => true;
    final (db, keys) = await join('Counter 2', pairing.offer);
    final client = clientRuntime(db, keys);
    await client.start();
    await until(() => client.status.phase == SyncPhase.upToDate,
        what: 'the first sync');

    final port = hub.status.port;
    await hub.stop();
    await until(() => client.status.phase == SyncPhase.offline,
        what: 'the client to notice');
    await insertProduct(hubDb.db, name: 'While away');

    // The same port again (it is remembered in the Hub's database).
    hub = hubRuntime();
    await hub.start();
    expect(hub.status.port, port);
    await until(() => client.status.phase == SyncPhase.upToDate,
        what: 'the client to come back');
    expect(await db.db.query('products'), hasLength(1));
  });

  test('a client sells: connected, the sale is on the Hub a moment later '
      'without anybody asking; with the Hub away it waits — the status says '
      'how much — and goes up when the Hub is back; before a removal the Hub '
      'knows that the device has sent everything', () async {
    final pairing = (await hub.openPairing())!;
    hub.approver = (_) async => true;
    final (db, keys) = await join('Counter 2', pairing.offer);
    final received = <String>{};
    await hub.stop();
    hub = HubRuntime(
      db: hubDb.db,
      keys: hubKeys,
      platform: hubPlatform,
      appVersion: appVersion,
      factory: databaseFactoryFfi,
      workDir: () async => Directory(p.join(root.path, 'hub', 'work')),
      maxDevices: () async => 3,
      shopName: () async => 'Test shop',
      notice: const HubNotice(title: 'T', text: 'X', channelName: 'C'),
      port: 0,
      pollEvery: const Duration(milliseconds: 40),
      onReceived: received.addAll,
    );
    running.add(hub);
    await hub.start();
    final client = clientRuntime(db, keys);
    await client.start();
    await until(
      () => client.status.phase == SyncPhase.upToDate &&
          client.status.pending == 0,
      what: 'the first sync',
    );
    final no = (await SyncRepository(db.db).identity())!.deviceNo;

    Future<int> sell(int number) async {
      final id = await insertInvoice(db.db, invoiceNo: number);
      await insertInvoiceItem(db.db, invoiceId: id);
      return id;
    }

    Future<int> onHub() async => (await hubDb.db.query('invoices')).length;

    // Connected: the cashier saves, and that is all the cashier does.
    await sell(1000000001);
    var there = 0;
    await until(
      () {
        unawaited(onHub().then((n) => there = n));
        return there == 1 && client.status.pending == 0;
      },
      what: 'the sale on the Hub',
    );
    expect(received, containsAll(['invoices', 'invoice_items']));
    expect(await hubDb.db.query('invoice_items'), hasLength(1));

    // The Hub is away: two more sales wait, and the status says so.
    await hub.stop();
    await until(() => client.status.phase == SyncPhase.offline,
        what: 'the client to notice');
    expect(await SyncRepository(db.db).hubReachable(), isFalse);
    await sell(1000000002);
    await sell(1000000003);
    await until(() => client.status.pending == 2, what: '"2 waiting"');
    expect(await onHub(), 1);

    // The Hub is back: they go up by themselves, each once.
    hub = hubRuntime();
    await hub.start();
    await until(
      () {
        unawaited(onHub().then((n) => there = n));
        return there == 3 && client.status.pending == 0;
      },
      what: 'the two sales on the Hub',
    );
    expect(await hubDb.db.query('invoice_items'), hasLength(3));
    expect(await SyncRepository(db.db).hubReachable(), isTrue);

    // Removing it: it is connected and holds nothing the Hub does not have.
    final uploads = await hub.uploadsBeforeRemoval(
      no,
      settle: const Duration(milliseconds: 200),
      every: const Duration(milliseconds: 50),
    );
    expect(uploads.connected, isTrue);
    expect(uploads.pending, 0);
    expect(uploads.isClean, isTrue);
    expect(await hub.revoke(no), isTrue);
    await until(() => client.status.problem == SyncProblem.removed,
        what: 'the removal to be noticed');
    expect(await onHub(), 3);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('a wrong code gets no answer and, after three tries, that caller is '
      'not answered at all for a while', () async {
    final pairing = (await hub.openPairing())!;
    hub.approver = (_) async => true;
    final wrong = PairingOffer(
      addresses: pairing.offer.addresses,
      port: pairing.offer.port,
      secret: PairingOffer.newSecret(),
    );
    for (var i = 0; i < HubRuntime.failuresAllowed; i++) {
      await expectLater(
        PairingDialer.open(wrong),
        throwsA(isA<SyncRefusedException>()),
      );
    }
    // Locked out now — the right code too, from this address.
    await expectLater(
      PairingDialer.open(pairing.offer),
      throwsA(isA<SyncRefusedException>()),
    );
  });

  test('a code is good for one device, and without an open code nobody '
      'gets in', () async {
    final pairing = (await hub.openPairing())!;
    hub.approver = (_) async => true;
    await join('Counter 2', pairing.offer);
    await until(() => !hub.status.pairingOpen, what: 'the code to close');
    await expectLater(
      PairingDialer.open(pairing.offer),
      throwsA(isA<SyncRefusedException>()),
    );
    expect(await DeviceRepository.activeCount(hubDb.db), 2);
  });

  test('a device the Hub never added cannot open a session — whatever key '
      'it brings', () async {
    final stranger = MemorySyncKeyStore();
    final identity = (await SyncRepository(hubDb.db).identity())!;
    final socket =
        await LanSockets.connect('127.0.0.1', hub.status.port);
    await expectLater(
      NoiseLink.initiate(
        SocketPipe(socket),
        await NoiseCredentials.sessionFor(
          deviceKeyPair: await stranger.deviceKeyPair(),
          remoteStatic: await hubKeys.devicePublicKey(),
          prologue: SyncWire.sessionPrologue(identity.shopId!),
        ),
      ),
      throwsA(isA<NoiseLinkException>()),
    );
  });

  test('the owner says no: the phone keeps its data and the seat stays '
      'free', () async {
    final pairing = (await hub.openPairing())!;
    hub.approver = (_) async => false;
    await expectLater(
      join('Counter 2', pairing.offer),
      throwsA(isA<SyncRefusedException>()),
    );
    expect(await DeviceRepository.activeCount(hubDb.db), 1);
    await until(() => pairing.added != null, what: 'the code to say so');
    expect(pairing.added, isFalse);
  });
}
