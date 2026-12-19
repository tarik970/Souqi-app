import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/sync/byte_pipe.dart';
import 'package:souqi/core/sync/discovery.dart';
import 'package:souqi/core/sync/lan.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/core/sync/noise_link.dart';
import 'package:souqi/core/sync/sync_keys.dart';
import 'package:souqi/core/sync/sync_platform.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/invoice_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/client_session.dart';
import 'package:souqi/data/sync/connection_check.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/diagnostics.dart';
import 'package:souqi/data/sync/shop_joiner.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_runtime.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/currency.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/sync/fake_sync_platform.dart';
import '../data/db_test_utils.dart';
import '../data/quick_database.dart';

/// "CHECK THE CONNECTION" AND "UPDATE THE APP — ON WHICH DEVICE?" (app
/// 1.4.3) AS THE APP RUNS THEM, over real sockets on this machine's
/// loopback: the one question a device asks its main device, what the
/// trace of a search says, what the main device knows of each device, and
/// what the two sides keep of each other when their versions differ —
/// while both go on selling.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    LanSockets.allowLoopbackForTests = true;
  });
  tearDownAll(() => LanSockets.allowLoopbackForTests = false);

  const appVersion = '1.4.3+11';
  const oldApp = '1.4.2+10';

  late Directory root;
  late AppDatabase hubDb;
  late MemorySyncKeyStore hubKeys;
  late FakeSyncPlatform hubPlatform;
  late HubRuntime hub;

  /// How far the main device's clock is ahead of this machine's.
  var hubAhead = Duration.zero;
  final open = <AppDatabase>[];
  final running = <SyncRuntime>[];
  final servers = <LanServer>[];

  Future<AppDatabase> device(String name) async {
    final dir = Directory(p.join(root.path, name, 'databases'));
    await dir.create(recursive: true);
    final db = await AppDatabase.open(
      factory: quickDatabaseFactory,
      path: p.join(dir.path, AppDatabase.fileName),
    );
    open.add(db);
    return db;
  }

  setUp(() async {
    hubAhead = Duration.zero;
    root = await Directory.systemTemp.createTemp('souqi-diag-');
    hubDb = await device('hub');
    hubKeys = MemorySyncKeyStore();
    hubPlatform = FakeSyncPlatform()
      ..info = const LanNetworkInfo(wifi: true, addresses: ['127.0.0.1']);
    await SyncRepository(hubDb.db).setDeviceName('Main');
    await DeviceRepository(hubDb.db).becomeHub(
      publicKey: await hubKeys.devicePublicKey(),
      appVersion: appVersion,
    );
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
      now: () => DateTime.now().add(hubAhead),
      pollEvery: const Duration(milliseconds: 40),
    );
    running.add(hub);
    await hub.start();
  });

  tearDown(() async {
    for (final runtime in running) {
      await runtime.stop();
    }
    running.clear();
    for (final server in servers) {
      await server.close();
    }
    servers.clear();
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

  Future<void> until(
    bool Function() done, {
    String what = '',
    Duration within = const Duration(seconds: 20),
  }) async {
    final end = DateTime.now().add(within);
    while (!done()) {
      if (DateTime.now().isAfter(end)) fail('timed out waiting for $what');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  /// A phone joins the shop with a code the main device opens, as the join
  /// screen does.
  Future<(AppDatabase, MemorySyncKeyStore)> join(String name) async {
    // Something to sell, on every device: the copy carries it.
    if ((await hubDb.db.query('products', limit: 1)).isEmpty) {
      await insertProduct(hubDb.db, name: 'Tea');
    }
    final pairing = (await hub.openPairing())!;
    hub.approver = (request) async => true;
    final phone = await device(name);
    await SyncRepository(phone.db).setDeviceName(name);
    final keys = MemorySyncKeyStore();
    final link = await PairingDialer.open(pairing.offer);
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
      hubAddress: '127.0.0.1:${pairing.offer.port}',
      backupName: 'souqi-backup-test.souqi',
      expectHubKeyId: pairing.offer.hubKeyFingerprint,
    );
    open.add(joined.database);
    await until(() => hub.pairing == null, what: 'the code to close');
    return (joined.database, keys);
  }

  /// The phone's running sync. [at]: the port it is sent to instead of the
  /// main device's; [discover]: no shortcut — the real search, on [platform].
  ClientRuntime clientRuntime(
    AppDatabase db,
    MemorySyncKeyStore keys, {
    int? at,
    bool discover = false,
    FakeSyncPlatform? platform,
    String version = appVersion,
    Duration retryFirst = const Duration(milliseconds: 60),
    Duration searchFor = const Duration(seconds: 20),
  }) {
    final runtime = ClientRuntime(
      db: db.db,
      keys: keys,
      platform: platform ?? FakeSyncPlatform(),
      appVersion: version,
      retryFirst: retryFirst,
      retryMax: retryFirst * 3,
      // (App 1.4.5 looks again sooner in the first half minute — a quarter
      // of [retryFirst], then half of it. These tests count searches: one,
      // until they ask for the next.)
      retryQuick: [retryFirst],
      outboxPoll: const Duration(milliseconds: 100),
      pendingEvery: const Duration(milliseconds: 100),
      searchFor: searchFor,
      find: discover
          ? null
          : (address, port) => Stream.value(
                HubCandidate(
                  address: '127.0.0.1',
                  port: at ?? hub.status.port,
                  how: HubFoundBy.lastKnown,
                ),
              ),
    );
    running.add(runtime);
    return runtime;
  }

  ConnectionChecker checker(
    AppDatabase db,
    SyncPlatform platform, {
    String version = appVersion,
    Future<bool> Function()? batteryExempt,
  }) =>
      ConnectionChecker(
        db: db.db,
        platform: platform,
        appVersion: version,
        schemaVersion: AppDatabase.schemaVersion,
        batteryExempt: batteryExempt,
      );

  /// A cash sale of one piece, made with the app's own save.
  Future<Invoice> sell(AppDatabase db) async {
    final products = await db.db.query('products', limit: 1);
    final productId = products.single['id']! as int;
    return InvoiceRepository(db.db).save(
      Invoice.fromCart(
        cart: const Cart().add(
          CartLine(
            productId: productId,
            name: 'Tea',
            kind: ProductKind.goods,
            unitPriceMinor: 1000,
            priceCurrencyCode: 'SYP',
            qtyThousandths: 1000,
          ),
        ),
        ctx: CurrencyContext.of(
          [
            Currency(
              code: 'SYP',
              nameAr: 'SYP',
              nameEn: 'SYP',
              decimalPlaces: 0,
              rate: RateFraction.one,
              rateUpdatedAt: DateTime.utc(2026),
            ),
          ],
          baseCode: 'SYP',
        ),
        createdAt: DateTime.now().toUtc(),
      ),
    );
  }

  /// A listener on the loopback that does [serve] with whoever connects.
  Future<int> listen(void Function(Socket socket) serve) async {
    final server = await LanServer.start(
      port: 0,
      addresses: () async => [InternetAddress.loopbackIPv4],
    );
    servers.add(server);
    server.connections.listen(serve);
    return server.port;
  }

  /// A MAIN DEVICE OF ANOTHER VERSION, as far as a greeting goes: it shakes
  /// hands with the main device's own key and answers every greeting with
  /// "the versions differ" and [said] about itself.
  Future<int> otherVersionHub(
    MemorySyncKeyStore deviceKeys,
    Map<String, Object?> said,
  ) async {
    final shop = (await SyncRepository(hubDb.db).identity())!.shopId!;
    final devicePublic = await deviceKeys.devicePublicKey();
    final hubPair = await hubKeys.deviceKeyPair();
    return listen((socket) {
      unawaited(() async {
        try {
          final link = await NoiseLink.accept(
            SocketPipe(socket),
            (hello) => NoiseCredentials.sessionFor(
              deviceKeyPair: hubPair,
              remoteStatic: devicePublic,
              prologue: SyncWire.sessionPrologue(shop),
            ),
          );
          await link.messages.first;
          await link.send(
            SyncMessage.json(SyncMessageType.refused, {
              'reason': SyncRefusal.version.name,
              ...said,
            }),
          );
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await link.close();
        } on Object {
          // The caller left.
        }
      }());
    });
  }

  // ---- The echo ---------------------------------------------------------------

  test('a connected device asks its main device one question: the answer '
      'time, the clock difference and how it was found — beside a sale that '
      'is going up, never instead of it', () async {
    // The main device's clock is three minutes ahead of the counter's.
    hubAhead = const Duration(minutes: 3);
    final (db, keys) = await join('Counter 2');
    final platform = FakeSyncPlatform()
      ..info = const LanNetworkInfo(
        wifi: true,
        // (This machine's loopback: the connection leaves from it.)
        addresses: ['127.0.0.1'],
        gateway: '192.168.1.1',
        model: 'Samsung SM-A145F',
        sdk: 34,
      );
    final client = clientRuntime(db, keys, platform: platform);

    // Before it runs there is nobody to ask.
    expect(await client.echo(), isNull);

    await client.start();
    await until(() => client.status.phase == SyncPhase.upToDate,
        what: 'the first sync');

    final echo = (await client.echo())!;
    expect(echo.roundTrip, lessThan(const Duration(seconds: 2)));
    expect(echo.hubAheadMs, closeTo(180000, 2500),
        reason: 'the main device read its own clock for the answer');
    expect(client.trace.foundBy, HubFoundBy.lastKnown);
    expect(client.trace.foundAt, '127.0.0.1:${hub.status.port}');
    expect(client.trace.last!.anyAccepted, isTrue);

    // Many at once, while a sale travels: each gets its own answer, and
    // the sale arrives.
    await sell(db);
    final answers = await Future.wait([
      for (var i = 0; i < 8; i++) client.echo(),
    ]);
    expect(answers.every((answer) => answer != null), isTrue);
    var arrived = 0;
    await until(
      () {
        unawaited(
          hubDb.db.query('invoices').then((rows) => arrived = rows.length),
        );
        return arrived == 1;
      },
      what: 'the sale to arrive on the main device',
    );
    await until(
      () =>
          client.status.pending == 0 &&
          client.status.phase == SyncPhase.upToDate,
      what: 'the sync to settle',
    );

    // WHAT THE PAGE SHOWS on the counter.
    final check = await checker(db, platform).client(client);
    expect(check.verdict, ClientVerdict.connected);
    expect(check.echo, isNotNull);
    expect(check.echoAsked, isTrue);
    expect(check.isSlow, isFalse);
    expect(check.hubAheadMs, closeTo(180000, 2500));
    expect(check.clockOffsetMs, closeTo(180000, 2500),
        reason: 'what the greeting measured, which receipts follow');
    expect(check.foundBy, HubFoundBy.lastKnown);
    expect(check.status.hubName, 'Main');
    expect(check.status.lastSyncAt, isNotNull);
    expect(check.unsent, 0);
    expect(check.network.addresses, ['127.0.0.1']);
    expect(check.network.model, 'Samsung SM-A145F');
    expect(check.identity!.deviceNo, greaterThan(0));
    expect(check.skew!.app, appVersion,
        reason: 'the greeting said what the main device runs');
    expect(check.skew!.older, SkewSide.unknown, reason: 'the same version');
    // The page asked for nothing: the permission was read, not requested.
    expect(platform.permissionRequests, 0);

    // The main device goes away: no answer, and soon no connection.
    await hub.stop();
    await until(() => !client.isConnected, what: 'the connection to end');
    expect(await client.echo(wait: const Duration(milliseconds: 300)), isNull);
  });

  // ---- The search -------------------------------------------------------------

  test('announced on the Wi-Fi and silent at its address: the check says '
      '"the router keeps the devices apart"; nothing announced: "not '
      'found"; and the device keeps selling', () async {
    final (db, keys) = await join('Counter 2');
    final shop = (await SyncRepository(db.db).identity())!.shopId!;
    await hub.stop();

    // The main device's announcement is heard; at the address it names
    // nothing answers (a link-local address nobody has).
    final platform = FakeSyncPlatform()
      ..info = const LanNetworkInfo(wifi: true, addresses: [], sdk: 34)
      ..announced.add(
        NsdService(
          name: HubDiscovery.serviceNameFor(SyncSchema.uuidText(shop)),
          host: '169.254.211.87',
          port: 48621,
        ),
      );
    final client = clientRuntime(
      db,
      keys,
      discover: true,
      platform: platform,
      retryFirst: const Duration(seconds: 30),
    );
    await client.start();
    await until(() => client.trace.searches >= 1, what: 'the first search');

    final search = client.trace.last!;
    expect(search.isOver, isTrue);
    expect(search.announced, isTrue);
    expect(search.anyAnswered, isFalse);
    expect(search.announcedButSilent, isTrue);
    // (The address the main device had last is tried as well, app 1.4.6.)
    expect(
      search.tries.map((t) => '${t.how.name} ${t.address}:${t.port} '
          '${t.answered}'),
      unorderedEquals([
        'nsd 169.254.211.87:48621 false',
        matches(r'^lastKnown 127\.0\.0\.1:\d+ false$'),
      ]),
    );

    var check = await checker(db, platform).client(client);
    expect(check.verdict, ClientVerdict.blocked);
    expect(check.echo, isNull);
    expect(check.echoAsked, isFalse);
    expect(check.search, same(search));

    // It sells all the same, and says how much waits.
    await sell(db);
    await until(() => client.status.pending == 1, what: 'the count');
    check = await checker(db, platform).client(client);
    expect(check.unsent, 1);

    // "Check again": one more search, waited for.
    platform.announced.clear();
    final before = client.trace.searches;
    await ConnectionChecker.searchNow(client);
    expect(client.trace.searches, before + 1);
    check = await checker(db, platform).client(client);
    expect(check.verdict, ClientVerdict.notFound);
    expect(check.search!.announced, isFalse);

    // No Wi-Fi at all is said before anything about the search.
    platform.info = const LanNetworkInfo(wifi: false, addresses: [], sdk: 34);
    check = await checker(db, platform).client(client);
    expect(check.verdict, ClientVerdict.noWifi);

    // And a phone that may not reach the local network, before that.
    platform.permission = LocalNetworkPermission.denied;
    check = await checker(db, platform).client(client);
    expect(check.verdict, ClientVerdict.noPermission);
    expect(platform.permissionRequests, 0);

    // A device whose sync does not run says so.
    check = await checker(db, FakeSyncPlatform()).client(null);
    expect(check.verdict, ClientVerdict.notRunning);
    expect(check.unsent, 1, reason: 'the database still knows what waits');
  });

  test('something answers where the main device was and does not shake '
      'hands: "not this shop\'s main device"', () async {
    final (db, keys) = await join('Counter 2');
    await hub.stop();
    var callers = 0;
    final port = await listen((socket) {
      callers++;
      socket.destroy();
    });
    final platform = FakeSyncPlatform()
      ..info = const LanNetworkInfo(wifi: true, addresses: ['127.0.0.1']);
    final client = clientRuntime(
      db,
      keys,
      at: port,
      platform: platform,
      retryFirst: const Duration(seconds: 30),
    );
    await client.start();
    await until(() => client.trace.searches >= 1, what: 'the first search');

    final search = client.trace.last!;
    expect(callers, 1, reason: 'it was reached: the handshake is what failed');
    expect(search.onlyStrangers, isTrue);
    expect(search.tries.single.accepted, isFalse);
    final check = await checker(db, platform).client(client);
    expect(check.verdict, ClientVerdict.stranger);
  });

  // ---- The main device --------------------------------------------------------

  test('the main device says where it listens, whether its notification '
      'is up, and for each device whether it is here and from where — '
      'without changing the notification', () async {
    final (db, keys) = await join('Counter 2');
    final no = (await SyncRepository(db.db).identity())!.deviceNo;

    // Nobody has come yet.
    var check = await checker(hubDb, hubPlatform).hub(hub);
    expect(check.verdict, HubVerdict.reachable);
    expect(check.status.addresses, ['127.0.0.1']);
    expect(check.status.port, hub.status.port);
    expect(check.serviceRunning, isTrue);
    expect(check.announced, isTrue);
    expect(check.batteryExempt, isNull, reason: 'nobody to ask');
    expect(check.devices.single.device.deviceNo, no);
    expect(check.devices.single.connected, isFalse);
    expect(check.connectedNow, 0);
    // Asked "are you there?" with its own words: nothing changed.
    expect(hubPlatform.hubService, (title: 'T', text: 'X', channelName: 'C'));

    final client = clientRuntime(db, keys);
    await client.start();
    await until(() => client.status.phase == SyncPhase.upToDate,
        what: 'the first sync');
    check = await checker(
      hubDb,
      hubPlatform,
      batteryExempt: () async => false,
    ).hub(hub);
    expect(check.devices.single.connected, isTrue);
    expect(check.devices.single.address, '127.0.0.1');
    expect(check.devices.single.device.lastSeenAt, isNotNull);
    expect(check.devices.single.skew, isNull);
    expect(check.connectedNow, 1);
    expect(check.batteryExempt, isFalse);

    // The device leaves: last seen, and from where.
    await client.stop();
    await until(() => !hub.isConnected(no), what: 'the device to leave');
    check = await checker(hubDb, hubPlatform).hub(hub);
    expect(check.devices.single.connected, isFalse);
    expect(check.devices.single.address, '127.0.0.1');

    // A BATTERY SAVER KILLED THE NOTIFICATION: the sockets may still be
    // there for a moment, the phone will not keep them.
    hubPlatform.hubService = null;
    check = await checker(hubDb, hubPlatform).hub(hub);
    expect(check.verdict, HubVerdict.serviceOff);
    expect(check.serviceRunning, isFalse);
    expect(hubPlatform.hubService, isNull, reason: 'looking starts nothing');

    // Stopped.
    await hub.stop();
    check = await checker(hubDb, hubPlatform).hub(hub);
    expect(check.verdict, HubVerdict.notRunning);
    check = await checker(hubDb, hubPlatform).hub(null);
    expect(check.verdict, HubVerdict.notRunning);
    expect(check.devices, hasLength(1));
  });

  // ---- Two versions -----------------------------------------------------------

  test('a device with the app of 1.4.2 greets the main device of 1.4.3: it '
      'is refused, the main device knows WHICH device to update and goes '
      'on selling; after the update the line is gone', () async {
    final (db, keys) = await join('Counter 2');
    final identity = (await SyncRepository(db.db).identity())!;
    final no = identity.deviceNo;
    final hubKey = (await SyncStore(db.db).readBytes(SyncStore.hubKey))!;

    // The greeting of the older app, over the real handshake.
    final socket = await LanSockets.connect('127.0.0.1', hub.status.port);
    final link = await NoiseLink.initiate(
      SocketPipe(socket),
      await NoiseCredentials.sessionFor(
        deviceKeyPair: await keys.deviceKeyPair(),
        remoteStatic: hubKey,
        prologue: SyncWire.sessionPrologue(identity.shopId!),
      ),
    );
    final answer = link.messages.first;
    await link.send(
      SyncMessage.json(SyncMessageType.hello, {
        'v': SyncProtocol.version - 1,
        'shop': SyncSchema.uuidText(identity.shopId),
        'no': no,
        'install': identity.deviceId,
        'name': 'Counter 2',
        'prefix': identity.numberPrefix,
        'app': oldApp,
        'schema': AppDatabase.schemaVersion,
        'cursor': 0,
        'pushed': 0,
      }),
    );
    final refused = await answer.timeout(const Duration(seconds: 10));
    expect(refused.type, SyncMessageType.refused);
    expect(refused.json['reason'], SyncRefusal.version.name);
    expect(refused.json['app'], appVersion);
    expect(refused.json['v'], SyncProtocol.version,
        reason: 'the refusal says which protocol the main device speaks');
    await link.close();

    final skews = await SyncSkew.ofDevices(
      hubDb.db,
      appVersion: appVersion,
      schemaVersion: AppDatabase.schemaVersion,
    );
    expect(skews.keys, [no]);
    expect(skews[no]!.app, oldApp);
    expect(skews[no]!.older, SkewSide.otherDevice,
        reason: 'the device is the one to update');
    expect(skews[no]!.at, isNotNull);

    // The page of the main device names it …
    var check = await checker(hubDb, hubPlatform).hub(hub);
    expect(check.verdict, HubVerdict.reachable);
    expect(check.devices.single.skew!.app, oldApp);
    // … and the main device sells.
    final sale = await sell(hubDb);
    expect(sale.id, isNotNull);
    // Nothing of this is a row of the shop: it is never sent anywhere.
    expect(
      await SyncStore(hubDb.db).read(SyncSkew.keyOf(no)),
      isA<String>(),
    );

    // THE DEVICE IS UPDATED and greets again: accepted, the line is gone.
    final client = clientRuntime(db, keys);
    await client.start();
    await until(() => client.status.phase == SyncPhase.upToDate,
        what: 'the sync after the update');
    expect(
      await SyncSkew.ofDevices(hubDb.db, appVersion: appVersion),
      isEmpty,
    );
    check = await checker(hubDb, hubPlatform).hub(hub);
    expect(check.devices.single.skew, isNull);
  });

  test('a device of 1.4.3 meets a main device of 1.4.2: "update the main '
      'device" — and it goes on selling, counting what waits', () async {
    final (db, keys) = await join('Counter 2');
    await hub.stop();
    // What a 1.4.2 main device answers: its app and schema, no protocol.
    final port = await otherVersionHub(keys, {
      'app': oldApp,
      'schema': AppDatabase.schemaVersion,
    });
    final platform = FakeSyncPlatform()
      ..info = const LanNetworkInfo(wifi: true, addresses: ['127.0.0.1']);
    final client = clientRuntime(db, keys, at: port, platform: platform);
    await client.start();
    await until(() => client.status.problem == SyncProblem.updateNeeded,
        what: 'the refusal');

    final skew = (await SyncSkew.withHub(
      db.db,
      appVersion: appVersion,
      schemaVersion: AppDatabase.schemaVersion,
    ))!;
    expect(skew.app, oldApp);
    expect(skew.older, SkewSide.otherDevice,
        reason: 'the main device is the older one');

    var check = await checker(db, platform).client(client);
    expect(check.verdict, ClientVerdict.problem);
    expect(check.status.problem, SyncProblem.updateNeeded);
    expect(check.skew!.older, SkewSide.otherDevice);

    // IT KEEPS SELLING: the sale is saved, and counted as waiting.
    final sale = await sell(db);
    expect(sale.id, isNotNull);
    await until(() => client.status.pending == 1, what: 'the count');
    check = await checker(db, platform).client(client);
    expect(check.unsent, 1);
  });

  test('a device of 1.4.3 meets a NEWER main device: "update this device"',
      () async {
    final (db, keys) = await join('Counter 2');
    await hub.stop();
    final port = await otherVersionHub(keys, {
      'app': '1.5.0+14',
      'schema': AppDatabase.schemaVersion,
      'v': SyncProtocol.version + 1,
    });
    final client = clientRuntime(db, keys, at: port);
    await client.start();
    await until(() => client.status.problem == SyncProblem.updateNeeded,
        what: 'the refusal');
    final skew = (await SyncSkew.withHub(db.db, appVersion: appVersion))!;
    expect(skew.app, '1.5.0+14');
    expect(skew.older, SkewSide.thisDevice);
    expect((await sell(db)).id, isNotNull);
  });

  // ---- Which is older ---------------------------------------------------------

  group('which of two versions is the older one', () {
    test('version numbers compare part by part, the build number last', () {
      expect(SyncSkew.compareVersions('1.4.2+10', '1.4.3+11'), lessThan(0));
      expect(SyncSkew.compareVersions('1.4.10', '1.4.9'), greaterThan(0));
      expect(SyncSkew.compareVersions('1.4.3+11', '1.4.3+11'), 0);
      expect(SyncSkew.compareVersions('1.4.3+11', '1.4.3+12'), lessThan(0));
      expect(SyncSkew.compareVersions('1.4', '1.4.0'), 0);
      expect(SyncSkew.compareVersions('2.0.0', '1.99.99+500'), greaterThan(0));
      expect(SyncSkew.compareVersions('unknown', '1.4.3'), isNull);
      expect(SyncSkew.compareVersions('', '1.4.3'), isNull);
      expect(SyncSkew.compareVersions('1.x.3', '1.4.3'), isNull);
    });

    test('the protocol decides first, then the schema, then the app', () {
      // The app's number says "newer", the protocol says "older": the
      // protocol is what the two refuse each other for.
      expect(
        SyncSkew.older(
          mine: '1.4.3+11',
          theirs: '9.9.9',
          theirProtocol: 3,
          myProtocol: 4,
        ),
        SkewSide.otherDevice,
      );
      expect(
        SyncSkew.older(
          mine: '1.4.3+11',
          theirs: '1.4.3+11',
          theirProtocol: 5,
          myProtocol: 4,
        ),
        SkewSide.thisDevice,
      );
      expect(
        SyncSkew.older(
          mine: '1.4.3',
          theirs: '1.4.3',
          theirProtocol: 4,
          myProtocol: 4,
          theirSchema: 15,
          mySchema: 14,
        ),
        SkewSide.thisDevice,
      );
      expect(
        SyncSkew.older(mine: '1.4.3+11', theirs: '1.4.2+10'),
        SkewSide.otherDevice,
      );
      expect(
        SyncSkew.older(mine: '1.4.2+10', theirs: '1.4.3+11'),
        SkewSide.thisDevice,
      );
      // Not to be told: "update both".
      expect(
        SyncSkew.older(mine: 'unknown', theirs: '1.4.3'),
        SkewSide.unknown,
      );
      expect(
        SyncSkew.older(mine: '1.4.3+11', theirs: '1.4.3+11'),
        SkewSide.unknown,
      );
    });

    test('a version is shown without its build number unless that is all '
        'that differs', () {
      expect(SyncSkew.shown('1.4.2+10', other: '1.4.3+11'), '1.4.2');
      expect(SyncSkew.shown('1.4.3+11', other: '1.4.3+12'), '1.4.3+11');
      expect(SyncSkew.shown('1.4.3'), '1.4.3');
    });
  });

  // ---- The trace of a search --------------------------------------------------

  group('what a search remembers', () {
    HubCandidate at(String address, HubFoundBy how) =>
        HubCandidate(address: address, port: 48621, how: how);

    test('the walk of the network is counted, not listed — unless an '
        'address answers', () {
      final search = HubSearch(DateTime(2026))
        ..tried(HubFoundBy.lastKnown, '192.168.1.20', 48621, false)
        ..tried(HubFoundBy.gateway, '192.168.1.1', 48621, false);
      for (var i = 2; i < 200; i++) {
        search.tried(HubFoundBy.probe, '192.168.1.$i', 48621, false);
      }
      expect(search.tries, hasLength(2));
      expect(search.walked, 198);
      expect(search.announced, isFalse);
      expect(search.announcedButSilent, isFalse);
      expect(search.onlyStrangers, isFalse);

      search.tried(HubFoundBy.probe, '192.168.1.77', 48621, true);
      expect(search.tries, hasLength(3));
      expect(search.anyAnswered, isTrue);
    });

    test('announced and answered is not "blocked"; announced and silent '
        'while another address answers is not either', () {
      final answered = HubSearch(DateTime(2026))
        ..tried(HubFoundBy.nsd, '192.168.1.20', 48621, true);
      expect(answered.announcedButSilent, isFalse);

      final elsewhere = HubSearch(DateTime(2026))
        ..tried(HubFoundBy.nsd, '192.168.1.20', 48621, false)
        ..tried(HubFoundBy.gateway, '192.168.1.1', 48621, true);
      expect(elsewhere.announcedButSilent, isFalse);
    });

    test('a trace keeps the last finished search and how the connection '
        'was found', () {
      final trace = ClientTrace();
      final first = trace.begin(DateTime(2026));
      expect(trace.running, same(first));
      expect(trace.last, isNull);
      first.refused(at('192.168.1.20', HubFoundBy.lastKnown));
      trace.end(first, DateTime(2026, 1, 1, 0, 0, 20));
      expect(trace.running, isNull);
      expect(trace.last, same(first));
      expect(trace.searches, 1);
      expect(first.onlyStrangers, isTrue);

      final second = trace.begin(DateTime(2026, 1, 1, 0, 1));
      trace.connected(second, at('192.168.1.21', HubFoundBy.nsd));
      trace.end(second, DateTime(2026, 1, 1, 0, 1, 1));
      expect(trace.foundBy, HubFoundBy.nsd);
      expect(trace.foundAt, '192.168.1.21:48621');
      expect(trace.last!.anyAccepted, isTrue);
      expect(trace.last!.onlyStrangers, isFalse);
      expect(trace.searches, 2);
    });
  });
}
