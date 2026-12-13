import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/sync/byte_pipe.dart';
import 'package:souqi/core/sync/discovery.dart';
import 'package:souqi/core/sync/lan.dart';
import 'package:souqi/core/sync/noise_link.dart';
import 'package:souqi/core/sync/pairing_code.dart';
import 'package:souqi/core/sync/sync_keys.dart';
import 'package:souqi/core/sync/sync_platform.dart';
import 'package:souqi/core/vouchers/code_import.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/invoice_correction_repository.dart';
import 'package:souqi/data/repositories/invoice_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/voucher_repository.dart';
import 'package:souqi/data/sync/client_session.dart';
import 'package:souqi/data/sync/code_leases.dart';
import 'package:souqi/data/sync/correction_claims.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/hand_in.dart';
import 'package:souqi/data/sync/hub_change.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/data/sync/shop_joiner.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_runtime.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/currency.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/domain/models/voucher.dart' show AuditAction;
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

  const appVersion = '1.4.3+11';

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

  HubRuntime hubRuntime({
    int maxDevices = 3,
    CodeCipher? cipher,
    void Function()? onRoleChanged,
  }) {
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
      codeCipher: cipher,
      onRoleChanged: onRoleChanged,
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
    PairingOffer offer, {
    int protocol = SyncProtocol.version,
  }) async {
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
        protocol: protocol,
      ),
      hubAddress: '127.0.0.1:${offer.port}',
      backupName: 'souqi-backup-test.souqi',
      expectHubKeyId: offer.hubKeyFingerprint,
    );
    open.add(joined.database);
    return (joined.database, keys);
  }

  ClientRuntime clientRuntime(
    AppDatabase db,
    MemorySyncKeyStore keys, {
    CodeCipher? cipher,
    void Function()? onRoleChanged,
  }) {
    final runtime = ClientRuntime(
      db: db.db,
      keys: keys,
      platform: FakeSyncPlatform(),
      appVersion: appVersion,
      codeCipher: cipher,
      onRoleChanged: onRoleChanged,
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

  test('app 1.4.3: a phone removed while it was away comes back — it hands '
      'in what it sold meanwhile, once, is retired, and stops trying',
      () async {
    final pairing = (await hub.openPairing())!;
    hub.approver = (_) async => true;
    final (db, keys) = await join('Counter 2', pairing.offer);
    final no = (await SyncRepository(db.db).identity())!.deviceNo;
    // Away from the main device: two sales it never saw.
    for (var i = 1; i <= 2; i++) {
      final id = await insertInvoice(
        db.db,
        invoiceNo: no * SyncSchema.numberSpan + i,
        subtotalMinor: 1000 * i,
      );
      await insertInvoiceItem(db.db, invoiceId: id);
    }
    expect(await hub.revoke(no, unsent: 2), isTrue);

    var searches = 0;
    final client = ClientRuntime(
      db: db.db,
      keys: keys,
      platform: FakeSyncPlatform(),
      appVersion: appVersion,
      retryFirst: const Duration(milliseconds: 60),
      retryMax: const Duration(milliseconds: 200),
      outboxPoll: const Duration(milliseconds: 100),
      pendingEvery: const Duration(milliseconds: 100),
      find: (address, port) {
        searches++;
        return Stream.value(
          HubCandidate(
            address: '127.0.0.1',
            port: hub.status.port,
            how: HubFoundBy.lastKnown,
          ),
        );
      },
    );
    running.add(client);
    await client.start();
    var retired = false;
    await until(
      () {
        unawaited(
          HandInDesk.isRetired(hubDb.db, no).then((yes) => retired = yes),
        );
        return retired && client.status.problem == SyncProblem.removed;
      },
      what: 'the hand-in',
    );
    // Everything it had is on the main device, once, and on the list.
    expect(
      (await hubDb.db.query('invoices'))
          .map((row) => row['total_base_minor'])
          .toList()
        ..sort(),
      [1000, 2000],
    );
    expect(await hubDb.db.query('invoice_items'), hasLength(2));
    expect(
      (await ReviewList(hubDb.db).items())
          .where((item) => item.action == AuditAction.syncHandedIn.db),
      hasLength(2),
    );
    // The phone knows, and its database takes nothing for the shop.
    await until(
      () => client.status.phase == SyncPhase.problem,
      what: 'the end of the hand-in',
    );
    expect((await RemovedDevice.status(db.db)).phase, RemovedPhase.handedIn);
    await expectLater(
      insertInvoice(db.db, invoiceNo: no * SyncSchema.numberSpan + 3),
      throwsA(isA<DatabaseException>()),
    );
    // It stops: no more connections to a main device that refuses it.
    final tried = searches;
    await Future<void>.delayed(const Duration(milliseconds: 800));
    expect(searches, tried);
    expect(hub.status.connected, 0);
    expect(await hubDb.db.query('invoices'), hasLength(2));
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
  test('app 1.4.1 asks to join (protocol 2): "update the app" — it is not '
      'added, it keeps its data, and the code is still good', () async {
    final pairing = (await hub.openPairing())!;
    hub.approver = (_) async => true;
    await expectLater(
      join('Counter 2', pairing.offer, protocol: 2),
      throwsA(
        isA<SyncRefusedException>()
            .having((e) => e.reason, 'reason', SyncRefusal.version),
      ),
    );
    expect(await DeviceRepository.activeCount(hubDb.db), 1);
    expect(await hubDb.db.query('devices', where: 'is_hub = 0'), isEmpty);
  });

  test('app 1.4.2 asks to join a 1.4.3 shop (protocol 3 against 4): '
      '"update the app" — it is not added, and the phone joins like any '
      'other once it is updated', () async {
    expect(SyncProtocol.version, 5);
    final pairing = (await hub.openPairing())!;
    hub.approver = (_) async => true;
    await expectLater(
      join('Counter 2', pairing.offer, protocol: 3),
      throwsA(
        isA<SyncRefusedException>()
            .having((e) => e.reason, 'reason', SyncRefusal.version)
            .having((e) => e.details['app'], 'the main device\'s version',
                appVersion),
      ),
    );
    expect(await DeviceRepository.activeCount(hubDb.db), 1);
    expect(await hubDb.db.query('devices', where: 'is_hub = 0'), isEmpty);
    // Updated, and shown a new code (a code serves one try).
    final again = (await hub.openPairing())!;
    await join('Counter 2 updated', again.offer);
    expect(await DeviceRepository.activeCount(hubDb.db), 2);
  });

  test('the questions of app 1.4.2 over the open connection: a counter asks '
      'for a number prefix, for the right to cancel a payment the main '
      'device has, and gives its cards back before it leaves — and offline '
      'each of them says "not now" instead of waiting', () async {
    final hubCipher = CodeCipher(InMemoryKeyStore());
    await hub.stop();
    hub = hubRuntime(cipher: hubCipher);
    await hub.start();
    final ahmad = await insertCustomer(hubDb.db);
    final now = DateTime.now().millisecondsSinceEpoch;
    final card = await hubDb.db.insert('products', {
      'name': 'Card 5000',
      'name_norm': 'card 5000',
      'kind': 'SERVICE',
      'price_minor': 5000,
      'currency_code': 'SYP',
      'sold_from_code_stock': 1,
      'created_at': now,
      'updated_at': now,
    });
    final report = await VoucherRepository(hubDb.db, hubCipher).addBatch(
      productId: card,
      parsed: parseCodeList(
        [for (var i = 0; i < 30; i++) 'RUNTIME${1000 + i}'].join('\n'),
        columns: CodeColumns.codeOnly,
      ),
    );
    expect(report.added, 30);

    final pairing = (await hub.openPairing())!;
    hub.approver = (_) async => true;
    final (db, keys) = await join('Counter 2', pairing.offer);
    final clientCipher = CodeCipher(InMemoryKeyStore());
    final client = clientRuntime(db, keys, cipher: clientCipher);
    await client.start();
    final no = (await SyncRepository(db.db).identity())!.deviceNo;
    final leases = CodeLeases(db.db);

    // The block arrives by itself, secrets included: nobody asked.
    var mine = 0;
    await until(
      () {
        unawaited(leases.sellableHere().then((n) => mine = n));
        return mine == 10 && client.isConnected;
      },
      what: 'the block of cards',
    );
    expect(await CodeLeases.heldBy(hubDb.db, no), 10);

    // ---- Refill while connected ----
    // The counter sells six of its ten with the app's own sale. Nobody
    // asks for anything: the sale goes up, the main device sees that the
    // block is under half and fills it — over the connection that is open.
    final saved = await InvoiceRepository(db.db, codeCipher: clientCipher).save(
      Invoice.fromCart(
        cart: const Cart().add(
          CartLine(
            productId: (await db.db.query('products')).single['id']! as int,
            name: 'Card 5000',
            kind: ProductKind.service,
            unitPriceMinor: 5000,
            priceCurrencyCode: 'SYP',
            qtyThousandths: 6000,
            codeStock: true,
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
    final printed = await VoucherRepository(db.db, clientCipher)
        .printableCodes(saved.id!);
    expect(printed.map((code) => code.code).toSet(), hasLength(6));
    expect(printed.every((code) => code.code!.startsWith('RUNTIME')), isTrue,
        reason: 'the cards the customer is handed are the ones loaded');
    var soldThere = 0;
    mine = 0;
    await until(
      () {
        unawaited(leases.sellableHere().then((n) => mine = n));
        unawaited(
          hubDb.db
              .query('voucher_codes', where: "status = 'SOLD'")
              .then((rows) => soldThere = rows.length),
        );
        return mine == 10 && soldThere == 6;
      },
      what: 'the sale on the main device and the block filled again',
    );
    expect(await CodeLeases.heldBy(hubDb.db, no), 10);
    expect(await CodeLeases.heldBy(hubDb.db, 0), 14);

    // ---- The number prefix ----
    await SyncRepository(hubDb.db).setNumberPrefix('M');
    expect(await client.changePrefix('M'), PrefixAnswer.taken);
    expect(await client.changePrefix('k'), PrefixAnswer.done);
    expect((await SyncRepository(db.db).identity())!.numberPrefix, 'K');
    expect(
      (await hubDb.db.query('devices', where: 'device_no = ?', whereArgs: [no]))
          .single['prefix'],
      'K',
    );

    // ---- A payment the main device has ----
    final here = (await db.db.query('customers')).single['id']! as int;
    expect(here, isNotNull);
    final paid = await DebtRepository(db.db).recordPayment(
      customerId: here,
      amountMinor: 1000,
      currencyCode: 'SYP',
      currencyDecimals: 0,
      baseCode: 'SYP',
      baseDecimals: 0,
    );
    final uuid = SyncSchema.uuidText(
      (await db.db.query(
        'debt_transactions',
        where: 'id = ?',
        whereArgs: [paid.id],
      ))
          .single['uuid'],
    );
    var there = 0;
    await until(
      () {
        unawaited(
          hubDb.db.query('debt_transactions').then((r) => there = r.length),
        );
        return there == 1 && client.status.pending == 0;
      },
      what: 'the payment on the main device',
    );
    expect(ahmad, isNotNull);
    final answer = await client.claim(CorrectionClaims.debt, uuid);
    expect(answer.result, ClaimResult.granted);
    expect(await CorrectionClaims.holder(hubDb.db, CorrectionClaims.debt, uuid),
        no);
    expect(await CorrectionClaims.busy(hubDb.db, uuid), isTrue,
        reason: 'the main device leaves the entry alone meanwhile');
    // The cashier closes the dialog: the entry is free again, there too.
    await client.release(CorrectionClaims.debt, uuid);
    expect(await CorrectionClaims.holds(db.db, CorrectionClaims.debt, uuid),
        isFalse);
    int? holder = no;
    await until(
      () {
        unawaited(
          CorrectionClaims.holder(hubDb.db, CorrectionClaims.debt, uuid)
              .then((h) => holder = h),
        );
        return holder == null;
      },
      what: 'the main device to let go',
    );

    // ---- Leaving: the cards go back first ----
    expect(
      await client.returnCodes(every: const Duration(milliseconds: 40)),
      10,
    );
    expect(await leases.sellableHere(), 0);
    var held = 10;
    await until(
      () {
        unawaited(CodeLeases.heldBy(hubDb.db, no).then((n) => held = n));
        return held == 0;
      },
      what: 'the cards back on the main device',
    );
    expect(await CodeLeases.heldBy(hubDb.db, 0), 24);
    expect(await CodeLeases.isHeld(hubDb.db, no), isTrue,
        reason: 'and it is handed no more while it is leaving');
    // It stays after all: cards again.
    await client.keepCodes();
    client.syncNow();
    mine = 0;
    await until(
      () {
        unawaited(leases.sellableHere().then((n) => mine = n));
        return mine == 10;
      },
      what: 'a block again',
    );

    // ---- The OWNER takes them back and gives them again ----
    // Over the same open connection: nobody reconnects, nothing is loaded
    // or sold meanwhile — "cards again" is no row of any table.
    await CodeLeases(hubDb.db).setHold(no, on: true);
    await until(
      () {
        unawaited(leases.sellableHere().then((n) => mine = n));
        return mine == 0;
      },
      what: 'the owner to get the cards back',
    );
    await until(
      () {
        unawaited(CodeLeases.heldBy(hubDb.db, no).then((n) => held = n));
        return held == 0;
      },
      what: 'the cards on the main device',
    );
    await CodeLeases(hubDb.db).setHold(no, on: false);
    await until(
      () {
        unawaited(leases.sellableHere().then((n) => mine = n));
        return mine == 10;
      },
      what: 'cards again from the owner',
    );

    // ---- The main device is away: every question says so at once ----
    await hub.stop();
    await until(() => !client.isConnected, what: 'the client to notice');
    expect(await client.changePrefix('Z'), PrefixAnswer.unreachable);
    expect((await SyncRepository(db.db).identity())!.numberPrefix, 'K');
    expect(
      (await client.claim(CorrectionClaims.debt, uuid)).result,
      ClaimResult.unreachable,
    );
    expect(await client.returnCodes(), 0);
    expect(await leases.sellableHere(), 10,
        reason: 'what cannot be given back stays sellable here');
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('app 1.4.3: the owner hands a counter cards by hand — they arrive '
      'over the connection that is open, secrets included, and nobody '
      'reconnects', () async {
    final hubCipher = CodeCipher(InMemoryKeyStore());
    await hub.stop();
    hub = hubRuntime(cipher: hubCipher);
    await hub.start();
    // Cards on the main device only: nothing is handed out by itself, so
    // every card the counter holds below was handed to it by hand.
    await SettingsRepository(hubDb.db)
        .setInt(SettingsKeys.codeLeaseSize, 0);
    final now = DateTime.now().millisecondsSinceEpoch;
    final card = await hubDb.db.insert('products', {
      'name': 'Card 5000',
      'name_norm': 'card 5000',
      'kind': 'SERVICE',
      'price_minor': 5000,
      'currency_code': 'SYP',
      'sold_from_code_stock': 1,
      'created_at': now,
      'updated_at': now,
    });
    final report = await VoucherRepository(hubDb.db, hubCipher).addBatch(
      productId: card,
      parsed: parseCodeList(
        [for (var i = 0; i < 30; i++) 'BYHAND${1000 + i}'].join('\n'),
        columns: CodeColumns.codeOnly,
      ),
    );
    expect(report.added, 30);

    final pairing = (await hub.openPairing())!;
    hub.approver = (_) async => true;
    final (db, keys) = await join('Counter 2', pairing.offer);
    final clientCipher = CodeCipher(InMemoryKeyStore());
    final client = clientRuntime(db, keys, cipher: clientCipher);
    await client.start();
    final no = (await SyncRepository(db.db).identity())!.deviceNo;
    final leases = CodeLeases(db.db);
    var products = 0;
    await until(
      () {
        unawaited(db.db.query('products').then((r) => products = r.length));
        return client.isConnected && products == 1;
      },
      what: 'the counter to be connected and to hold the shop',
    );
    expect(await leases.sellableHere(), 0);
    expect(await CodeLeases.heldBy(hubDb.db, no), 0);

    // From here on the connection must simply stay open. (What the counter
    // said meanwhile is kept: should it drop, the failure says how.)
    var dropped = false;
    var mine = 0;
    final watch = Stopwatch()..start();
    final said = <String>[];
    String? last;
    final listening = client.changes.listen((status) {
      final now = '${status.phase.name}'
          '${status.problem == null ? '' : ' ${status.problem!.name}'}';
      if (now == last) return;
      last = now;
      said.add('${watch.elapsedMilliseconds} ms: $now');
    });
    addTearDown(listening.cancel);
    Future<void> cards(int expected, String what) => until(
          () {
            dropped = dropped || !client.isConnected;
            unawaited(leases.sellableHere().then((n) => mine = n));
            return mine == expected;
          },
          what: what,
        );

    expect(
      await CodeLeases(hubDb.db)
          .handOver(no, productId: card, count: 12, approvedBy: 'Owner'),
      12,
    );
    await cards(12, 'the twelve cards handed over by hand');
    expect(await CodeLeases.heldBy(hubDb.db, no), 12);
    expect(await CodeLeases.heldBy(hubDb.db, 0), 18);

    // It sells two of them with the app's own sale: real cards, of those
    // that were loaded — and nothing is filled up again (no blocks).
    final saved = await InvoiceRepository(db.db, codeCipher: clientCipher).save(
      Invoice.fromCart(
        cart: const Cart().add(
          CartLine(
            productId: (await db.db.query('products')).single['id']! as int,
            name: 'Card 5000',
            kind: ProductKind.service,
            unitPriceMinor: 5000,
            priceCurrencyCode: 'SYP',
            qtyThousandths: 2000,
            codeStock: true,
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
    final printed = await VoucherRepository(db.db, clientCipher)
        .printableCodes(saved.id!);
    expect(printed.map((code) => code.code).toSet(), hasLength(2));
    expect(printed.every((code) => code.code!.startsWith('BYHAND')), isTrue);
    var soldThere = 0;
    await until(
      () {
        dropped = dropped || !client.isConnected;
        unawaited(
          hubDb.db
              .query('voucher_codes', where: "status = 'SOLD'")
              .then((rows) => soldThere = rows.length),
        );
        return soldThere == 2;
      },
      what: 'the sale on the main device',
    );
    expect(await leases.sellableHere(), 10);

    // The owner takes its cards back — and then hands it five: that is
    // "cards again", by the same act.
    await CodeLeases(hubDb.db).setHold(no, on: true);
    await cards(0, 'the owner to get the cards back');
    var held = 10;
    await until(
      () {
        unawaited(CodeLeases.heldBy(hubDb.db, no).then((n) => held = n));
        return held == 0;
      },
      what: 'the cards on the main device',
    );
    expect(
      await CodeLeases(hubDb.db).handOver(no, productId: card, count: 5),
      5,
    );
    expect(await CodeLeases.isHeld(hubDb.db, no), isFalse);
    await cards(5, 'five cards after they were taken back');
    expect(
      dropped,
      isFalse,
      reason: 'the connection stayed open throughout — the counter said:\n'
          '${said.join('\n')}',
    );
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('app 1.4.3: an invoice is corrected by one device at a time, whoever '
      'made it — a counter asks the main device over the open connection, '
      'lets go when the cashier stops, the void it makes ends the claim by '
      'arriving, and a removed device holds nothing', () async {
    await hub.stop();
    hub = hubRuntime(maxDevices: 5);
    await hub.start();
    final tea = await insertProduct(hubDb.db, name: 'Tea', kind: 'SERVICE');
    // Two cash sales of the main device: the counters get them with their
    // copy of the shop.
    Future<String> sale() async {
      final saved = await InvoiceRepository(hubDb.db).save(
        Invoice.fromCart(
          cart: const Cart().add(
            CartLine(
              productId: tea,
              name: 'Tea',
              kind: ProductKind.service,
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
      return SyncSchema.uuidText(
        (await hubDb.db.query(
          'invoices',
          where: 'id = ?',
          whereArgs: [saved.id],
        ))
            .single['uuid'],
      );
    }

    final first = await sale();
    final second = await sale();
    Future<int> idOn(AppDatabase db, String uuid) async =>
        (await db.db.query(
          'invoices',
          columns: ['id'],
          where: 'uuid = ?',
          whereArgs: [SyncSchema.uuidFromText(uuid)],
        ))
            .single['id']! as int;

    hub.approver = (_) async => true;
    final (db2, keys2) =
        await join('Counter 2', (await hub.openPairing())!.offer);
    await until(() => !hub.status.pairingOpen, what: 'the first code to close');
    final (db3, keys3) =
        await join('Counter 3', (await hub.openPairing())!.offer);
    final c2 = clientRuntime(db2, keys2);
    final c3 = clientRuntime(db3, keys3);
    await c2.start();
    await c3.start();
    await until(
      () =>
          c2.isConnected &&
          c3.isConnected &&
          c2.status.phase == SyncPhase.upToDate &&
          c3.status.phase == SyncPhase.upToDate,
      what: 'both counters to be connected',
    );
    final no2 = (await SyncRepository(db2.db).identity())!.deviceNo;
    final corrections2 = InvoiceCorrectionRepository(db2.db);
    final corrections3 = InvoiceCorrectionRepository(db3.db);
    final atHub = InvoiceCorrectionRepository(hubDb.db);
    const inv = CorrectionClaims.invoice;

    int? holder;
    Future<void> hubHolder(String uuid, int? expected, String what) {
      holder = expected == null ? -1 : null;
      return until(
        () {
          unawaited(
            CorrectionClaims.holder(hubDb.db, inv, uuid)
                .then((h) => holder = h),
          );
          return holder == expected;
        },
        what: what,
      );
    }

    // ---- Asked, and let go ----
    // Without the main device's yes nothing is written, connected or not.
    expect(await corrections2.needsClaim(await idOn(db2, first)), first);
    await expectLater(
      corrections2.voidInvoice(await idOn(db2, first), reason: 'wrong item'),
      throwsA(
        isA<HubOnlyException>()
            .having((e) => e.reason, 'reason', HubOnlyReason.needsHub),
      ),
    );
    expect((await c2.claim(inv, first)).result, ClaimResult.granted);
    expect(await CorrectionClaims.holder(hubDb.db, inv, first), no2);
    // The main device leaves the invoice alone meanwhile, and says who.
    expect(
      await atHub.clientRefusal(await idOn(hubDb, first)),
      HubOnlyReason.beingCorrected,
    );
    expect(await atHub.correctingDevice(await idOn(hubDb, first)), 'Counter 2');
    // ... and so does the other counter.
    final refused = await c3.claim(inv, first);
    expect(refused.result, ClaimResult.held);
    expect(refused.by, 'Counter 2');
    // The cashier closes the reason dialog: free again, there too.
    await c2.release(inv, first);
    expect(await CorrectionClaims.holds(db2.db, inv, first), isFalse);
    await hubHolder(first, null, 'the main device to let go');
    expect(await atHub.clientRefusal(await idOn(hubDb, first)), isNull);

    // ---- A void made on a counter ends the claim by arriving ----
    expect((await c3.claim(inv, first)).result, ClaimResult.granted);
    final voided = await corrections3.voidInvoice(
      await idOn(db3, first),
      reason: 'wrong item',
    );
    expect(voided.isVoided, isTrue);
    Object? voidedThere;
    await until(
      () {
        unawaited(
          hubDb.db
              .query(
                'invoices',
                columns: ['voided_at'],
                where: 'uuid = ?',
                whereArgs: [SyncSchema.uuidFromText(first)],
              )
              .then((rows) => voidedThere = rows.single['voided_at']),
        );
        return voidedThere != null;
      },
      what: 'the void on the main device',
    );
    await hubHolder(first, null, 'the claim to end with the void');
    // Nobody released anything: the void itself was the end of it, and the
    // counter names nothing any more once it has gone up.
    var named = <String>['?'];
    await until(
      () {
        unawaited(CorrectionClaims.held(db3.db).then((keys) => named = keys));
        return named.isEmpty;
      },
      what: 'the counter to hold nothing',
    );
    expect((await c2.claim(inv, first)).result, ClaimResult.done);

    // ---- A device that is removed holds nothing ----
    expect((await c2.claim(inv, second)).result, ClaimResult.granted);
    expect((await c3.claim(inv, second)).result, ClaimResult.held);
    expect(await hub.revoke(no2), isTrue);
    await until(
      () => c2.status.problem == SyncProblem.removed,
      what: 'the removal to be noticed',
    );
    expect(await CorrectionClaims.holder(hubDb.db, inv, second), isNull);
    expect(await atHub.clientRefusal(await idOn(hubDb, second)), isNull);
    expect((await c3.claim(inv, second)).result, ClaimResult.granted);
    await corrections3.voidInvoice(
      await idOn(db3, second),
      reason: 'wrong item',
    );
    voidedThere = null;
    await until(
      () {
        unawaited(
          hubDb.db
              .query(
                'invoices',
                columns: ['voided_at'],
                where: 'uuid = ?',
                whereArgs: [SyncSchema.uuidFromText(second)],
              )
              .then((rows) => voidedThere = rows.single['voided_at']),
        );
        return voidedThere != null;
      },
      what: 'the second void on the main device',
    );
    await hubHolder(second, null, 'the second claim to end');
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('app 1.4.4: A COUNTER IS PROMOTED while the main device is away; '
      'the old one is back — over real sockets the new main device finds '
      'it, it freezes, hands in what it sold meanwhile by itself, once, and '
      'is retired', () async {
    final hubCipher = CodeCipher(InMemoryKeyStore());
    var oldMainRetired = false;
    await hub.stop();
    hub = hubRuntime(
      cipher: hubCipher,
      onRoleChanged: () => oldMainRetired = true,
    );
    await hub.start();
    hub.approver = (_) async => true;
    final (newDb, newKeys) =
        await join('Counter 2', (await hub.openPairing())!.offer);
    final newNo = (await SyncRepository(newDb.db).identity())!.deviceNo;

    // While the two are apart: the old main device sells, twice.
    for (var i = 1; i <= 2; i++) {
      final id = await insertInvoice(hubDb.db, invoiceNo: i, subtotalMinor: 1000 * i);
      await insertInvoiceItem(hubDb.db, invoiceId: id);
    }
    // THE OWNER PROMOTES Counter 2; the app starts over on it as the main
    // device.
    final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = free.port;
    await free.close();
    await SyncStore(newDb.db).write(SyncStore.hubPort, port);
    await HubChange.promote(newDb.db, approvedBy: 'Owner');
    final newCipher = CodeCipher(InMemoryKeyStore());
    final newHub = HubRuntime(
      db: newDb.db,
      keys: newKeys,
      platform: loopback(),
      appVersion: appVersion,
      factory: databaseFactoryFfi,
      workDir: () async => Directory(p.join(root.path, 'new', 'work')),
      maxDevices: () async => 3,
      shopName: () async => 'Test shop',
      notice: const HubNotice(title: 'T', text: 'X', channelName: 'C'),
      codeCipher: newCipher,
      port: 0,
      pollEvery: const Duration(milliseconds: 40),
      formerHubEvery: const Duration(milliseconds: 150),
    );
    running.add(newHub);
    await newHub.start();
    expect(newHub.status.port, port);

    // It finds the old one at its last address and says so: the old one
    // makes itself what hands in, by itself.
    await until(() => oldMainRetired, what: 'the old main device to step down');
    expect((await SyncRepository(hubDb.db).identity())!.role, DeviceRole.client);
    expect(await RemovedDevice.isRemoved(hubDb.db), isTrue);
    await hub.stop();
    final oldMain = ClientRuntime(
      db: hubDb.db,
      keys: hubKeys,
      platform: FakeSyncPlatform(),
      appVersion: appVersion,
      codeCipher: hubCipher,
      retryFirst: const Duration(milliseconds: 60),
      retryMax: const Duration(milliseconds: 200),
      outboxPoll: const Duration(milliseconds: 100),
      pendingEvery: const Duration(milliseconds: 100),
      find: (address, _) => Stream.value(
        HubCandidate(
          address: '127.0.0.1',
          port: port,
          how: HubFoundBy.lastKnown,
        ),
      ),
    );
    running.add(oldMain);
    await oldMain.start();
    var retired = false;
    await until(
      () {
        unawaited(
          HandInDesk.isRetired(newDb.db, 0).then((yes) => retired = yes),
        );
        return retired && oldMain.status.problem == SyncProblem.removed;
      },
      what: 'the hand-in',
      within: const Duration(seconds: 30),
    );
    final numbers = [
      for (final row in await newDb.db.query('invoices')) row['invoice_no'],
    ]..sort((a, b) => (a! as int).compareTo(b! as int));
    expect(numbers, [1, 2]);
    expect(
      (await ReviewList(newDb.db).items())
          .where((item) => item.action == AuditAction.syncHandedIn.db),
      hasLength(2),
    );
    expect((await RemovedDevice.status(hubDb.db)).phase, RemovedPhase.handedIn);
    expect((await HandInDesk.states(newDb.db))[0]?.replacedBy, newNo);
    // Once: nothing comes twice, and it stops trying.
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(await newDb.db.query('invoices'), hasLength(2));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('app 1.4.3: THE MAIN DEVICE IS MOVED to a connected counter over '
      'real sockets — the target takes over and listens, the old main device '
      'becomes its counter by itself, and a counter that was connected to '
      'the old one follows without a code; nothing is lost', () async {
    final hubCipher = CodeCipher(InMemoryKeyStore());
    var oldMainDemoted = false;
    await hub.stop();
    hub = hubRuntime(
      cipher: hubCipher,
      onRoleChanged: () => oldMainDemoted = true,
    );
    await hub.start();
    hub.approver = (_) async => true;

    final (targetDb, targetKeys) =
        await join('Counter 2', (await hub.openPairing())!.offer);
    final (watcherDb, watcherKeys) =
        await join('Counter 3', (await hub.openPairing())!.offer);
    final targetNo = (await SyncRepository(targetDb.db).identity())!.deviceNo;
    final watcherNo =
        (await SyncRepository(watcherDb.db).identity())!.deviceNo;
    // Where the target will listen as the main device (what it tells the
    // old one, and the old one tells the devices that follow).
    final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = free.port;
    await free.close();
    await SyncStore(targetDb.db).write(SyncStore.hubPort, port);

    var targetPromoted = false;
    // (The phone's own key store: what it takes over stays there.)
    final targetCipher = CodeCipher(InMemoryKeyStore());
    final target = clientRuntime(
      targetDb,
      targetKeys,
      cipher: targetCipher,
      onRoleChanged: () => targetPromoted = true,
    );
    final watcher = clientRuntime(
      watcherDb,
      watcherKeys,
      cipher: CodeCipher(InMemoryKeyStore()),
    );
    await target.start();
    await watcher.start();
    await until(
      () =>
          target.status.phase == SyncPhase.upToDate &&
          watcher.status.phase == SyncPhase.upToDate &&
          hub.isConnected(targetNo) &&
          hub.isConnected(watcherNo),
      what: 'both counters connected',
    );

    Future<int> sale(AppDatabase db, int deviceNo, int k) async {
      final no = deviceNo * SyncSchema.numberSpan + k;
      final id = await insertInvoice(db.db, invoiceNo: no);
      await insertInvoiceItem(db.db, invoiceId: id);
      return no;
    }

    Future<bool> holdsAll(AppDatabase db, List<int> numbers) async {
      final rows = await db.db.query('invoices', columns: ['invoice_no']);
      final there = {for (final r in rows) r['invoice_no']};
      return numbers.every(there.contains);
    }

    final sales = [
      await sale(hubDb, 0, 1),
      await sale(targetDb, targetNo, 1),
      await sale(watcherDb, watcherNo, 1),
    ];
    var inStep = false;
    await until(
      () {
        unawaited(
          Future.wait([
            for (final db in [hubDb, targetDb, watcherDb]) holdsAll(db, sales),
          ]).then((all) => inStep = all.every((x) => x)),
        );
        return inStep;
      },
      what: 'every sale everywhere before the move',
    );

    // THE OWNER MOVES IT (both here; the target connected).
    await hub.move(targetNo, approvedBy: 'Owner');
    // The watcher's work waits meanwhile; its connection stays open.
    final duringMove = await sale(watcherDb, watcherNo, 2);
    sales.add(duringMove);

    await until(() => targetPromoted, what: 'the target to take over');
    expect(
      (await SyncRepository(targetDb.db).identity())!.role,
      DeviceRole.hub,
    );
    // The app starts over on the target as the main device.
    await target.stop();
    final newHub = HubRuntime(
      db: targetDb.db,
      keys: targetKeys,
      platform: loopback(),
      appVersion: appVersion,
      factory: databaseFactoryFfi,
      workDir: () async => Directory(p.join(root.path, 'target', 'work')),
      maxDevices: () async => 3,
      shopName: () async => 'Test shop',
      notice: const HubNotice(title: 'T', text: 'X', channelName: 'C'),
      codeCipher: targetCipher,
      port: 0,
      pollEvery: const Duration(milliseconds: 40),
    );
    running.add(newHub);
    await newHub.start();
    expect(newHub.status.port, port);

    // The old main device: told, it tells its counters and becomes a
    // counter of the new one by itself.
    await until(() => oldMainDemoted, what: 'the old main device to step down');
    expect((await SyncRepository(hubDb.db).identity())!.role, DeviceRole.client);
    await hub.stop();
    final oldMain = clientRuntime(hubDb, hubKeys, cipher: hubCipher);
    await oldMain.start();

    // The watcher was told over its own connection: it follows the target.
    final watcherStore = SyncStore(watcherDb.db);
    final targetKey = (await targetKeys.devicePublicKey()).toString();
    String? followsKey;
    await until(
      () {
        unawaited(
          watcherStore
              .readBytes(SyncStore.hubKey)
              .then((key) => followsKey = key?.toString()),
        );
        return followsKey == targetKey;
      },
      what: 'the watcher to follow the new main device',
    );

    // Everything meets on the new main device, and goes everywhere.
    final afterMove = await sale(targetDb, targetNo, 2);
    sales.add(afterMove);
    inStep = false;
    await until(
      () {
        unawaited(
          Future.wait([
            for (final db in [hubDb, targetDb, watcherDb]) holdsAll(db, sales),
          ]).then((all) => inStep = all.every((x) => x)),
        );
        return inStep;
      },
      what: 'every sale everywhere after the move',
      within: const Duration(seconds: 30),
    );
    // (Each status is waited for: a sync may still be running — every
    // device's own lines of the reconcile go up a moment later.)
    await until(
      () =>
          watcher.status.hubName == 'Counter 2' &&
          oldMain.status.phase == SyncPhase.upToDate &&
          oldMain.status.hubName == 'Counter 2',
      what: 'the watcher and the old main device in step with the new one',
      within: const Duration(seconds: 30),
    );
    // Exactly one main device.
    final roles = [
      for (final db in [hubDb, targetDb, watcherDb])
        (await SyncRepository(db.db).identity())!.role,
    ];
    expect(roles.where((r) => r == DeviceRole.hub), hasLength(1));
    expect(await HubChange.moving(hubDb.db), isNull);
    expect((await HubChange.state(targetDb.db)).lockedPool, isNull);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
