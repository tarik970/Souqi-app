import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/sync/lan.dart';
import 'package:souqi/core/sync/pairing_code.dart';
import 'package:souqi/core/sync/sync_keys.dart';
import 'package:souqi/core/sync/sync_platform.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/client_session.dart' show JoinSession;
import 'package:souqi/data/sync/correction_claims.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/data/sync/shop_joiner.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_runtime.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/voucher.dart' show AuditAction;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/sync/fake_sync_platform.dart';
import '../data/db_test_utils.dart';
import '../data/quick_database.dart';

/// A phone whose Android never answers: which Wi-Fi this is, the search on
/// it, the announcement — every call hangs for ever.
class SilentPlatform extends FakeSyncPlatform {
  Future<T> _never<T>() => Completer<T>().future;

  @override
  Future<LanNetworkInfo> networkInfo() => _never();

  @override
  Future<bool> bindToWifi(bool on) => _never();

  @override
  Future<bool> nsdDiscoverStart() => _never();

  @override
  Future<void> nsdDiscoverStop() => _never();

  @override
  Future<String?> nsdRegister({
    required String name,
    required int port,
    Map<String, String> txt = const {},
  }) =>
      _never();
}

/// APP 1.4.6 ON TWO AND THREE REAL DEVICES: every device is its own
/// database and its own runtime, and they talk over real sockets (this
/// machine's loopback), encrypted, as in a shop. Two people press the same
/// button at the same moment.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    LanSockets.allowLoopbackForTests = true;
  });
  tearDownAll(() => LanSockets.allowLoopbackForTests = false);

  const appVersion = '1.4.6+14';

  late Directory root;
  late AppDatabase hubDb;
  late MemorySyncKeyStore hubKeys;
  late HubRuntime hub;
  final open = <AppDatabase>[];
  final running = <SyncRuntime>[];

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

  HubRuntime hubRuntime({FakeSyncPlatform? platform}) {
    final runtime = HubRuntime(
      db: hubDb.db,
      keys: hubKeys,
      platform: platform ??
          (FakeSyncPlatform()
            ..info =
                const LanNetworkInfo(wifi: true, addresses: ['127.0.0.1'])),
      appVersion: appVersion,
      factory: databaseFactoryFfi,
      workDir: () async => Directory(p.join(root.path, 'hub', 'work')),
      maxDevices: () async => 3,
      shopName: () async => 'Test shop',
      notice: const HubNotice(title: 'T', text: 'X', channelName: 'C'),
      port: 0,
      pollEvery: const Duration(milliseconds: 40),
    );
    running.add(runtime);
    return runtime;
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('souqi-146-');
    hubDb = await device('hub');
    hubKeys = MemorySyncKeyStore();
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

  Future<(AppDatabase, MemorySyncKeyStore)> join(String name) async {
    hub.approver = (_) async => true;
    final PairingOffer offer = (await hub.openPairing())!.offer;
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
        protocol: SyncProtocol.version,
      ),
      hubAddress: '127.0.0.1:${offer.port}',
      backupName: 'souqi-backup-test.souqi',
      expectHubKeyId: offer.hubKeyFingerprint,
    );
    open.add(joined.database);
    return (joined.database, keys);
  }

  /// A counter exactly as the app makes one: it finds the main device BY
  /// ITSELF (the last known address, then the search) — nothing is handed
  /// to it here. (The whole of 127.0.0.0/8 is this machine: the counter has
  /// an address of its own, as a phone does.)
  ClientRuntime counter(
    AppDatabase db,
    MemorySyncKeyStore keys, {
    FakeSyncPlatform? platform,
    Duration outboxPoll = const Duration(milliseconds: 100),
    Duration retryFirst = const Duration(milliseconds: 100),
    Duration retryMax = const Duration(milliseconds: 400),
  }) {
    final runtime = ClientRuntime(
      db: db.db,
      keys: keys,
      platform: platform ??
          (FakeSyncPlatform()
            ..info =
                const LanNetworkInfo(wifi: true, addresses: ['127.0.0.2'])),
      appVersion: appVersion,
      retryFirst: retryFirst,
      retryMax: retryMax,
      outboxPoll: outboxPoll,
      pendingEvery: const Duration(milliseconds: 100),
    );
    running.add(runtime);
    return runtime;
  }

  Future<void> until(
    FutureOr<bool> Function() done, {
    required String what,
    Duration within = const Duration(seconds: 20),
  }) async {
    final end = DateTime.now().add(within);
    while (!await done()) {
      if (DateTime.now().isAfter(end)) fail('timed out waiting for $what');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  Future<void> synced(ClientRuntime client) => until(
        () =>
            client.status.phase == SyncPhase.upToDate &&
            client.isConnected &&
            client.status.pending == 0,
        what: 'a counter to be synced',
      );

  /// A customer who bought for 10,000 on credit, before anybody joined.
  Future<int> ahmadOwes(int amount) async {
    final customer = await insertCustomer(hubDb.db);
    await DebtRepository(hubDb.db).addManualDebt(
      customerId: customer,
      amountBaseMinor: amount,
      at: DateTime.now().subtract(const Duration(minutes: 5)),
    );
    return customer;
  }

  Future<DebtEntry> pay(
    AppDatabase db,
    int amount, {
    bool sure = false,
    int? owes,
  }) async {
    final customer = (await db.db.query('customers')).single['id']! as int;
    return DebtRepository(db.db).recordPayment(
      customerId: customer,
      amountMinor: amount,
      currencyCode: 'SYP',
      currencyDecimals: 0,
      baseCode: 'SYP',
      baseDecimals: 0,
      refuseOverpayment: !sure,
      owesBaseMinor: owes,
    );
  }

  Future<int> balance(AppDatabase db) async {
    final customer = (await db.db.query('customers')).single['id']! as int;
    return DebtRepository.balanceIn(db.db, customer);
  }

  Future<String> customerUuid(AppDatabase db) async => SyncSchema.uuidText(
        (await db.db.query('customers')).single['uuid'],
      );

  Future<int> reversals(AppDatabase db) async => (await db.db.query(
        'debt_transactions',
        where: "type = 'REVERSAL'",
      ))
          .length;

  /// What one person sees who reverses the payment [uuid] on [db], step by
  /// step as `reverseEntryFlow` does it: 'done', 'by NAME' (somebody else
  /// has reversed it or is at it), or the refusal.
  Future<String> reverse(
    AppDatabase db,
    ClientRuntime? client,
    Object uuid,
  ) async {
    final debts = DebtRepository(db.db);
    final id = (await db.db.query(
      'debt_transactions',
      columns: ['id'],
      where: 'uuid = ?',
      whereArgs: [uuid],
    ))
        .single['id']! as int;
    final refusal = await debts.clientRefusal(id);
    if (refusal != null) return refusal.name;
    if (client != null) {
      final claim = await debts.needsClaim(id);
      if (claim != null) {
        final answer = await client.claim(CorrectionClaims.debt, claim);
        if (answer.result != ClaimResult.granted) {
          return answer.result == ClaimResult.unreachable
              ? 'unreachable'
              : 'by ${answer.by}';
        }
      }
    }
    try {
      await debts.reverse(id, reason: 'typed twice');
    } on NotReversibleException catch (refused) {
      return 'by ${refused.by}';
    } on HubOnlyException catch (refused) {
      return refused.reason.name;
    }
    client?.pushNow();
    return 'done';
  }

  group('item 2: the same payment reversed on two devices', () {
    Future<Object> onePayment() async {
      await ahmadOwes(10000);
      final payment = await pay(hubDb, 4000);
      return (await hubDb.db.query(
        'debt_transactions',
        columns: ['uuid'],
        where: 'id = ?',
        whereArgs: [payment.id],
      ))
          .single['uuid']!;
    }

    test('two counters at the same moment: ONE succeeds; the other is told '
        'at once who did it, and is never told it succeeded', () async {
      final payment = await onePayment();
      final (dbB, keysB) = await join('Counter B');
      final (dbC, keysC) = await join('Counter C');
      final b = counter(dbB, keysB);
      final c = counter(dbC, keysC);
      await b.start();
      await c.start();
      await synced(b);
      await synced(c);

      final watch = Stopwatch()..start();
      final said = await Future.wait([
        reverse(dbB, b, payment),
        reverse(dbC, c, payment),
      ]);
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
      expect(said.where((word) => word == 'done'), hasLength(1),
          reason: '$said');
      final winner = said.first == 'done' ? 'Counter B' : 'Counter C';
      expect(said, contains('by $winner'));

      // Everywhere: one reversal, counted once.
      for (final db in [hubDb, dbB, dbC]) {
        await until(
          () async => await reversals(db) == 1 && await balance(db) == 10000,
          what: 'the one reversal on every device',
        );
      }
      // The slower one tries again a moment later, over the old screen.
      expect(
        await reverse(dbB, b, payment),
        'by $winner',
      );
      expect(await reverse(dbC, c, payment), 'by $winner');
      expect(await reverse(hubDb, null, payment), 'by $winner');
      expect(await reversals(hubDb), 1);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('the main device and a counter at the same moment: one succeeds',
        () async {
      final payment = await onePayment();
      final (dbB, keysB) = await join('Counter B');
      final b = counter(dbB, keysB);
      await b.start();
      await synced(b);

      final said = await Future.wait([
        reverse(dbB, b, payment),
        reverse(hubDb, null, payment),
      ]);
      expect(said.where((word) => word == 'done'), hasLength(1),
          reason: '$said');
      if (said.last == 'done') {
        expect(said.first, 'by Main');
      } else {
        // The main device leaves alone what a counter was told yes for.
        expect(
          said.last,
          anyOf(HubOnlyReason.beingCorrected.name, 'by Counter B'),
        );
      }
      for (final db in [hubDb, dbB]) {
        await until(
          () async => await reversals(db) == 1 && await balance(db) == 10000,
          what: 'the one reversal on both',
        );
      }
      // And after it has gone round, both say by whom.
      final winner = said.last == 'done' ? 'Main' : 'Counter B';
      expect(await reverse(hubDb, null, payment), 'by $winner');
      expect(await reverse(dbB, b, payment), 'by $winner');
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('a counter reversed it and lost the connection before it could '
        'send: the payment stays its own until the reversal is there',
        () async {
      final payment = await onePayment();
      final (dbB, keysB) = await join('Counter B');
      final (dbC, keysC) = await join('Counter C');
      var b = counter(dbB, keysB, outboxPoll: const Duration(minutes: 5));
      final c = counter(dbC, keysC);
      await b.start();
      await c.start();
      await synced(b);
      await synced(c);

      // B is told yes and reverses; nothing has gone up when it drops out.
      final uuid = SyncSchema.uuidText(payment);
      expect(
        (await b.claim(CorrectionClaims.debt, uuid)).result,
        ClaimResult.granted,
      );
      final id = (await dbB.db.query(
        'debt_transactions',
        where: 'uuid = ?',
        whereArgs: [payment],
      ))
          .single['id']! as int;
      await DebtRepository(dbB.db).reverse(id, reason: 'typed twice');
      await b.stop();
      expect(await reversals(hubDb), 0);

      expect(await reverse(dbC, c, payment), 'by Counter B');
      expect(
        await reverse(hubDb, null, payment),
        HubOnlyReason.beingCorrected.name,
      );

      b = counter(dbB, keysB);
      await b.start();
      await synced(b);
      await until(() async => await reversals(hubDb) == 1,
          what: 'the reversal');
      expect(await reverse(dbC, c, payment), 'by Counter B');
      await until(() async => await balance(dbC) == 10000, what: 'C to know');
      expect(await reversals(hubDb), 1);
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  group('item 1: the whole debt paid on two devices', () {
    test('both connected, at the same moment: the first is told 10,000, the '
        'second that nothing is owed any more — the main device\'s own form '
        'as well', () async {
      await ahmadOwes(10000);
      final (dbB, keysB) = await join('Counter B');
      final (dbC, keysC) = await join('Counter C');
      final b = counter(dbB, keysB);
      final c = counter(dbC, keysC);
      await b.start();
      await c.start();
      await synced(b);
      await synced(c);
      final uuid = await customerUuid(hubDb);

      final owes = await Future.wait([
        b.askPayment(uuid, 10000),
        c.askPayment(uuid, 10000),
      ]);
      expect(owes, unorderedEquals([10000, 0]));
      // Before the first payment has even arrived.
      await expectLater(
        pay(hubDb, 10000),
        throwsA(
          isA<OverpaymentException>()
              .having((e) => e.owesBaseMinor, 'owes', 0),
        ),
      );

      // The first saves; the second is stopped and saves nothing.
      final first = owes.first == 10000;
      await pay(first ? dbB : dbC, 10000, owes: 10000);
      (first ? b : c).pushNow();
      await expectLater(
        pay(first ? dbC : dbB, 10000, owes: 0),
        throwsA(isA<OverpaymentException>()),
      );
      for (final db in [hubDb, dbB, dbC]) {
        await until(() async => await balance(db) == 0,
            what: 'the payment on every device');
      }
      // Nothing to look at: nobody paid too much.
      expect(await ReviewList(hubDb.db).items(), isEmpty);

      // Confirmed all the same: a credit, knowingly — no question for the
      // owner either, and everybody is told about it.
      final other = first ? c : b;
      final otherDb = first ? dbC : dbB;
      expect(await other.askPayment(uuid, 3000), 0);
      expect(await other.askPayment(uuid, 3000, sure: true), 0);
      await pay(otherDb, 3000, owes: 0, sure: true);
      other.pushNow();
      await until(() async => await balance(hubDb) == -3000, what: 'credit');
      expect(await ReviewList(hubDb.db).items(), isEmpty);
      expect(await b.askPayment(uuid, 1), -3000);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('both offline: both payments stand, the main device is told — and '
        'refunding one settles the account on every device', () async {
      await ahmadOwes(10000);
      final (dbB, keysB) = await join('Counter B');
      final (dbC, keysC) = await join('Counter C');
      // Neither has ever been connected: each knows the whole debt.
      await pay(dbB, 10000);
      await pay(dbC, 10000);
      final b = counter(dbB, keysB);
      final c = counter(dbC, keysC);
      await b.start();
      await synced(b);
      await c.start();
      await synced(c);
      await until(() async => await balance(hubDb) == -10000,
          what: 'both payments');
      final review = ReviewList(hubDb.db);
      final items = await review.items();
      expect(items.map((item) => item.action), [AuditAction.syncOverpaid.db]);
      expect(items.single.details['amount'], 10000);

      expect(await review.restore(items.single), ReviewRestore.done);
      expect(await review.items(), isEmpty);
      for (final db in [hubDb, dbB, dbC]) {
        await until(() async => await balance(db) == 0,
            what: 'the refund on every device');
      }
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('what an invoice still owes follows the account on every device: '
        'paid on one, "paid" on all; reversed on another, open again',
        () async {
      final customer = await insertCustomer(hubDb.db);
      final invoice = await insertInvoice(
        hubDb.db,
        invoiceNo: 1,
        subtotalMinor: 8000,
      );
      await hubDb.db.update('invoices', {'customer_id': customer});
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await hubDb.db.insert('debt_transactions', {
        'customer_id': customer,
        'type': 'DEBT',
        'direction': 1,
        'amount_base_minor': 8000,
        'invoice_id': invoice,
        'invoice_no': 1,
        'created_at': now - 1000,
        'recorded_at': now - 1000,
      });
      final (dbB, keysB) = await join('Counter B');
      final (dbC, keysC) = await join('Counter C');
      final b = counter(dbB, keysB);
      final c = counter(dbC, keysC);
      await b.start();
      await c.start();
      await synced(b);
      await synced(c);

      Future<InvoiceDebt?> owed(AppDatabase db) async => DebtRepository(db.db)
          .invoiceDebt((await db.db.query('invoices')).single['id']! as int);

      for (final db in [hubDb, dbB, dbC]) {
        expect((await owed(db))!.leftBaseMinor, 8000);
      }
      final payment = await pay(dbB, 3000);
      b.pushNow();
      for (final db in [hubDb, dbB, dbC]) {
        await until(() async => (await owed(db))!.leftBaseMinor == 5000,
            what: 'the part payment everywhere');
      }
      await pay(hubDb, 5000);
      for (final db in [hubDb, dbB, dbC]) {
        await until(() async => (await owed(db))!.isPaid,
            what: '"paid" everywhere');
      }
      final uuid = (await dbB.db.query(
        'debt_transactions',
        where: 'id = ?',
        whereArgs: [payment.id],
      ))
          .single['uuid']!;
      expect(await reverse(dbC, c, uuid), 'done');
      for (final db in [hubDb, dbB, dbC]) {
        await until(() async => (await owed(db))!.leftBaseMinor == 3000,
            what: 'the reversal everywhere');
      }
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  group('item 6: a counter reaches the main device by itself', () {
    test('the app is closed and opened again: synced within seconds, while '
        'nothing at all happens on the main device', () async {
      final (db, keys) = await join('Counter B');
      final first = counter(db, keys);
      await first.start();
      await synced(first);
      for (var i = 0; i < 3; i++) {
        await first.stop();
        final again = counter(
          db,
          keys,
          // The app's own rhythm.
          retryFirst: const Duration(seconds: 2),
          retryMax: const Duration(seconds: 10),
        );
        final watch = Stopwatch()..start();
        await again.start();
        await synced(again);
        expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
        await again.stop();
      }
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('Android answers nothing — not which Wi-Fi this is, not the search: '
        'the last known address is enough', () async {
      final (db, keys) = await join('Counter B');
      final client = counter(db, keys, platform: SilentPlatform());
      final watch = Stopwatch()..start();
      await client.start();
      await synced(client);
      expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('the main device was off when the counter opened: the counter finds '
        'it soon after it is back, without being touched', () async {
      final (db, keys) = await join('Counter B');
      await hub.stop();
      final client = counter(
        db,
        keys,
        retryFirst: const Duration(seconds: 2),
        retryMax: const Duration(seconds: 10),
      );
      await client.start();
      await until(() => client.status.phase == SyncPhase.offline,
          what: '"offline"');
      hub = hubRuntime();
      await hub.start();
      final watch = Stopwatch()..start();
      await synced(client);
      expect(watch.elapsed, lessThan(const Duration(seconds: 11)));
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('the main device\'s own Android does not answer the announcement: '
        'its notification is up all the same, and counters connect',
        () async {
      final (db, keys) = await join('Counter B');
      await hub.stop();
      final silent = SilentPlatform();
      hub = hubRuntime(platform: silent);
      unawaited(hub.start());
      await until(() => silent.hubService != null,
          what: 'the notification', within: const Duration(seconds: 4));
      final client = counter(db, keys);
      await client.start();
      await synced(client);
    }, timeout: const Timeout(Duration(minutes: 2)));
  });
}
