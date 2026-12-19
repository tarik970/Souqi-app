import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/core/licensing/license_service.dart';
import 'package:souqi/core/licensing/license_status.dart';
import 'package:souqi/core/platform/native_bridge.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/sync/lan.dart';
import 'package:souqi/core/sync/pairing_code.dart';
import 'package:souqi/core/sync/sync_keys.dart';
import 'package:souqi/core/sync/sync_platform.dart';
import 'package:souqi/data/backup/restore_journal.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/shop_joiner.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_runtime.dart';
import 'package:souqi/features/backup/backup_actions.dart';
import 'package:souqi/features/backup/backup_providers.dart';
import 'package:souqi/features/debts/report/report_providers.dart';
import 'package:souqi/features/sync/join_shop_screen.dart';
import 'package:souqi/features/sync/sync_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/licensing/license_test_kit.dart';
import '../data/db_test_utils.dart';
import '../data/quick_database.dart';
import 'invoice_test_utils.dart' show FakeNativeBridge;
import 'report_test_utils.dart';
import 'sync_test_kit.dart';

/// A PHONE JOINS A SHOP (app 1.4.0): the page — the code, the warning, the
/// backup of this phone, the steps — and what happens to the phone's data,
/// against a real main device on this machine's loopback.
///
/// The promise checked throughout: until the shop's data is here and
/// checked, the phone is untouched — and the page says what went wrong.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    LanSockets.allowLoopbackForTests = true;
  });
  tearDownAll(() => LanSockets.allowLoopbackForTests = false);

  const appVersion = '1.4.0+9';

  late Directory root;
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

  FakeSyncPlatform loopback() => FakeSyncPlatform()
    ..info = const LanNetworkInfo(
      wifi: true,
      addresses: ['127.0.0.1'],
      model: 'Test phone',
    );

  /// The shop's main device, running, with one product.
  Future<HubRuntime> startHub({int maxDevices = 3}) async {
    final db = await device('hub');
    final keys = MemorySyncKeyStore();
    await SyncRepository(db.db).setDeviceName('Main');
    await DeviceRepository(db.db).becomeHub(
      publicKey: await keys.devicePublicKey(),
      appVersion: appVersion,
    );
    await insertProduct(db.db, name: 'Tea', code: 'HUB1');
    final hub = HubRuntime(
      db: db.db,
      keys: keys,
      platform: loopback(),
      appVersion: appVersion,
      factory: databaseFactoryFfi,
      workDir: () async => Directory(p.join(root.path, 'hub', 'work')),
      maxDevices: () async => maxDevices,
      shopName: () async => 'Test shop',
      notice: const HubNotice(title: 'T', text: 'X', channelName: 'C'),
      port: 0,
      pollEvery: const Duration(milliseconds: 40),
    );
    running.add(hub);
    await hub.start();
    return hub;
  }

  /// A phone on its own, with a product of its own.
  Future<AppDatabase> startPhone() async {
    final db = await device('phone');
    await SyncRepository(db.db).setDeviceName('Counter 2');
    await insertProduct(db.db, name: 'Own', code: 'OWN1');
    return db;
  }

  Future<void> cleanUp() async {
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
  }

  Future<List<String>> products(AppDatabase db) async => [
        for (final row in await db.db.query('products', orderBy: 'name'))
          row['name']! as String,
      ];

  group('joinShop', () {
    late AppDatabase phone;
    late FakeSyncPlatform platform;
    late FakeReportPlatform runLock;
    late InMemoryKeyStore keys;
    AppDatabase? restartedOn;
    AppRestartNotice? notice;
    var restarts = 0;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('souqi-join-');
      phone = await startPhone();
      platform = loopback();
      runLock = FakeReportPlatform();
      keys = InMemoryKeyStore();
      restartedOn = null;
      notice = null;
      restarts = 0;
    });

    tearDown(cleanUp);

    ProviderContainer container({LicenseService? license}) {
      final container = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(phone),
        databaseFactoryProvider.overrideWithValue(databaseFactoryFfi),
        secretKeyStoreProvider.overrideWithValue(keys),
        syncPlatformProvider.overrideWithValue(platform),
        syncKeyStoreProvider.overrideWithValue(MemorySyncKeyStore()),
        appVersionProvider.overrideWithValue(() async => appVersion),
        reportPlatformProvider.overrideWithValue(runLock),
        if (license != null)
          licenseServiceProvider.overrideWithValue(license),
        appRestartProvider.overrideWithValue((db, n) async {
          restarts++;
          restartedOn = db;
          notice = n;
          open.add(db);
        }),
      ]);
      addTearDown(container.dispose);
      return container;
    }

    /// The phone is as it was: its own data, on its own, the app not
    /// started over, the daily job free to run, its connections its own.
    Future<void> expectUntouched() async {
      expect(restarts, 0);
      expect(await products(phone), ['Own']);
      expect(
        (await SyncRepository(phone.db).identity())!.role,
        DeviceRole.standalone,
      );
      expect(runLock.locked, isFalse, reason: 'the lock is given back');
      expect(platform.wifiBinding, isFalse);
    }

    test("the phone's data becomes the shop's, it is a phone of that shop, "
        'and the app starts over saying so', () async {
      final hub = await startHub();
      final pairing = (await hub.openPairing())!;
      PairRequest? asked;
      hub.approver = (request) async {
        asked = request;
        return true;
      };
      final steps = <JoinStep>[];
      var progress = 0;

      await joinShop(
        container(),
        pairing.offer,
        backupName: 'souqi-backup-before.souqi',
        onStep: steps.add,
        onProgress: (_, _) => progress++,
      );

      expect(asked!.name, 'Counter 2');
      expect(asked!.model, 'Test phone');
      expect(asked!.appVersion, appVersion);
      expect(steps, JoinStep.values);
      expect(progress, greaterThan(0));

      expect(restarts, 1);
      expect(notice, AppRestartNotice.joinedShop);
      final joined = restartedOn!;
      expect(await products(joined), ['Tea']);
      final identity = (await SyncRepository(joined.db).identity())!;
      expect(identity.role, DeviceRole.client);
      // The main device is number 0; this is the first phone it added.
      expect(identity.deviceNo, 1);
      expect(runLock.locked, isFalse, reason: 'the lock is given back');
      // The phone was asked whether Souqi may use its Wi-Fi — before
      // anybody was called.
      expect(
        platform.calls.indexOf('localNetworkPermission'),
        inInclusiveRange(0, platform.calls.indexOf('bindToWifi') - 1),
      );
      expect(await DeviceRepository.activeCount(hub.db), 2);
    });

    test('the trial does not start over: twelve invoices used before are '
        'twelve used after', () async {
      final developer = await TestDeveloper.create();
      final licensePlatform = FakeLicensePlatform();
      // The service the join makes for the new database reads the real
      // clock: so does this one.
      final clock = TestClock(DateTime.now().toUtc());
      final licensing = testLicenseService(
        db: phone.db,
        keys: keys,
        platform: licensePlatform,
        clock: clock,
        developer: developer,
      );
      await licensing.start();
      await setInvoiceCounter(phone.db, 12);
      expect((await licensing.refresh()).trialInvoicesLeft, 18);

      final hub = await startHub();
      final pairing = (await hub.openPairing())!;
      hub.approver = (_) async => true;
      await joinShop(
        container(license: licensing),
        pairing.offer,
        backupName: 'souqi-backup-before.souqi',
      );

      expect(notice, AppRestartNotice.joinedShop);
      clock.now = DateTime.now().toUtc();
      final after = await testLicenseService(
        db: restartedOn!.db,
        keys: keys,
        platform: licensePlatform,
        clock: clock,
        developer: developer,
      ).start();
      expect(after.mode, LicenseMode.trial);
      expect(after.trialInvoicesLeft, 18);
    });

    test('the owner says no: the phone is untouched', () async {
      final hub = await startHub();
      final pairing = (await hub.openPairing())!;
      hub.approver = (_) async => false;

      Object? error;
      try {
        await joinShop(container(), pairing.offer, backupName: 'b.souqi');
      } on Object catch (e) {
        error = e;
      }
      expect(joinFailureOf(error!), JoinFailure.declined);
      await expectUntouched();
      expect(await DeviceRepository.activeCount(hub.db), 1);
    });

    test("the shop's licence has no room: the phone is untouched", () async {
      final hub = await startHub(maxDevices: 1);
      final pairing = (await hub.openPairing())!;
      hub.approver = (_) async => true;

      Object? error;
      try {
        await joinShop(container(), pairing.offer, backupName: 'b.souqi');
      } on Object catch (e) {
        error = e;
      }
      expect(joinFailureOf(error!), JoinFailure.full);
      await expectUntouched();
    });

    test('a code nobody answers to (typed wrong, or over): the phone is '
        'untouched', () async {
      final hub = await startHub();
      final pairing = (await hub.openPairing())!;
      hub.approver = (_) async => true;
      final wrong = PairingOffer(
        addresses: pairing.offer.addresses,
        port: pairing.offer.port,
        secret: PairingOffer.newSecret(),
      );

      Object? error;
      try {
        await joinShop(container(), wrong, backupName: 'b.souqi');
      } on Object catch (e) {
        error = e;
      }
      expect(joinFailureOf(error!), JoinFailure.notFound);
      await expectUntouched();
    });

    test('the connection ends while the shop is being copied: the phone is '
        'untouched', () async {
      final hub = await startHub();
      final pairing = (await hub.openPairing())!;
      hub.approver = (_) async => true;

      Object? error;
      try {
        await joinShop(
          container(),
          pairing.offer,
          backupName: 'b.souqi',
          fault: (step) {
            if (step == 'copied') throw const SocketException('gone');
          },
        );
      } on Object catch (e) {
        error = e;
      }
      expect(joinFailureOf(error!), JoinFailure.lost);
      await expectUntouched();
    });

    test('the daily job is running: nothing is asked of anybody', () async {
      final hub = await startHub();
      final pairing = (await hub.openPairing())!;
      runLock.locked = true;

      await expectLater(
        joinShop(container(), pairing.offer, backupName: 'b.souqi'),
        throwsA(isA<BackupBusyException>()),
      );
      expect(joinFailureOf(const BackupBusyException()), JoinFailure.busy);
      expect(platform.calls, isEmpty);
      expect(runLock.locked, isTrue, reason: "the job's own lock stays");
      expect(restarts, 0);
      expect(hub.pairing!.used, isFalse);
    });

    test('the phone may not use its Wi-Fi: nobody is called', () async {
      final hub = await startHub();
      final pairing = (await hub.openPairing())!;
      platform
        ..permission = LocalNetworkPermission.denied
        ..grantOnRequest = false;

      Object? error;
      try {
        await joinShop(container(), pairing.offer, backupName: 'b.souqi');
      } on Object catch (e) {
        error = e;
      }
      expect(joinFailureOf(error!), JoinFailure.noPermission);
      expect(platform.permissionRequests, 1);
      expect(platform.calls, isNot(contains('bindToWifi')));
      expect(hub.pairing!.used, isFalse);
      await expectUntouched();
    });

    test('a phone that is in a shop already joins no other', () async {
      final hub = await startHub();
      final pairing = (await hub.openPairing())!;
      await makeClient(phone);

      await expectLater(
        joinShop(container(), pairing.offer, backupName: 'b.souqi'),
        throwsA(isA<WrongDeviceRoleException>()),
      );
      expect(platform.calls, isEmpty);
      expect(restarts, 0);
      expect(await products(phone), ['Own']);
      expect(runLock.locked, isFalse);
    });

    test('the swap itself fails: everything is put back and the app starts '
        'over on its own data, saying so', () async {
      final hub = await startHub();
      final pairing = (await hub.openPairing())!;
      hub.approver = (_) async => true;

      await expectLater(
        joinShop(
          container(),
          pairing.offer,
          backupName: 'b.souqi',
          fault: (step) {
            if (step == 'moved-new') {
              throw const FileSystemException('power cut');
            }
          },
        ),
        throwsA(isA<RestoreFailedException<AppDatabase>>()),
      );
      expect(restarts, 1);
      expect(notice, AppRestartNotice.joinFailed);
      expect(await products(restartedOn!), ['Own']);
      expect(
        (await SyncRepository(restartedOn!.db).identity())!.role,
        DeviceRole.standalone,
      );
      expect(runLock.locked, isFalse);
    });
  });

  group('the page', () {
    late AppDatabase database;
    late FakeSyncPlatform platform;
    late FakeReportPlatform runLock;
    late FakeNativeBridge bridge;
    final l10n = syncTexts('en');

    setUp(() async {
      root = await Directory.systemTemp.createTemp('souqi-join-page-');
      database = await openTestDb();
      open.add(database);
      platform = FakeSyncPlatform();
      runLock = FakeReportPlatform();
      bridge = FakeNativeBridge();
    });

    tearDown(() async {
      DeviceGate.reset();
      await cleanUp();
    });

    Future<ProviderContainer> pumpJoin(
      WidgetTester tester, {
      String? scanned,
      AppDatabase? on,
      List<Override> more = const [],
    }) =>
        pumpSync(
          tester,
          on ?? database,
          const JoinShopScreen(),
          platform: platform,
          bridge: bridge,
          overrides: [
            ...joinOverrides(root, scanned: scanned, runLock: runLock),
            ...more,
          ],
        );

    /// Nothing was asked of the phone's Wi-Fi, no backup was made, and the
    /// page is where it began.
    void expectNothingBegan() {
      expect(platform.calls, isEmpty);
      expect(bridge.saved, isEmpty);
      expect(syncKey('sync-join-scan'), findsOneWidget);
      expect(syncKey('sync-join-step-asking'), findsNothing);
    }

    syncTest('what it says first; a phone of a shop is told it has nothing '
        'to join', (tester) async {
      await pumpJoin(tester);
      expect(find.text(l10n.syncJoinIntro), findsOneWidget);
      expect(find.text(l10n.syncLanOnlyNote), findsOneWidget);
      expect(syncKey('sync-join-paired'), findsNothing);
      expect(platform.calls, isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      await onDb(tester, () async {
        await makeClient(database);
        return true;
      });
      await pumpJoin(tester);
      expect(syncKey('sync-join-paired'), findsOneWidget);
      expect(syncKey('sync-join-scan'), findsNothing);
      expect(syncKey('sync-join-type'), findsNothing);
    });

    syncTest('a QR code of something else is not a code', (tester) async {
      await pumpJoin(tester, scanned: 'https://example.com/pair?s=1');
      await tester.tap(syncKey('sync-join-scan'));
      await settle(tester);
      expect(find.text(l10n.syncJoinNotACode), findsOneWidget);
      expect(syncKey('sync-join-confirm-dialog'), findsNothing);
      expectNothingBegan();
    });

    syncTest('backing out of the camera changes nothing', (tester) async {
      await pumpJoin(tester);
      await tester.tap(syncKey('sync-join-scan'));
      await settle(tester);
      expect(syncKey('sync-join-confirm-dialog'), findsNothing);
      expectNothingBegan();
    });

    syncTest('typed: what is no address and code is said under the field; '
        'a real one — with the digits and the dot of an Arabic keyboard — '
        'goes on to the warning', (tester) async {
      await pumpJoin(tester);
      await tester.tap(syncKey('sync-join-type'));
      await settle(tester);
      final code = fakeOffer().typedCode;

      await tester.enterText(syncKey('sync-join-address'), '8.8.8.8');
      await tester.enterText(syncKey('sync-join-code'), code);
      await tester.tap(syncKey('sync-join-typed-go'));
      await settle(tester);
      expect(find.text(l10n.syncJoinTypedInvalid), findsOneWidget,
          reason: 'not an address of a shop');
      expect(syncKey('sync-join-confirm-dialog'), findsNothing);

      await tester.enterText(syncKey('sync-join-address'), '192.168.1.20');
      await settle(tester, 2);
      expect(find.text(l10n.syncJoinTypedInvalid), findsNothing);
      await tester.enterText(syncKey('sync-join-code'), 'ABCD-EFGH');
      await tester.tap(syncKey('sync-join-typed-go'));
      await settle(tester);
      expect(find.text(l10n.syncJoinTypedInvalid), findsOneWidget,
          reason: 'not a code');

      await tester.enterText(syncKey('sync-join-code'), code);
      await tester.enterText(syncKey('sync-join-port'), '70000');
      await tester.tap(syncKey('sync-join-typed-go'));
      await settle(tester);
      expect(find.text(l10n.syncJoinTypedInvalid), findsOneWidget,
          reason: 'not a port');

      await tester.enterText(syncKey('sync-join-port'), '');
      await tester.enterText(
        syncKey('sync-join-address'),
        '١٩٢٫١٦٨٫١٫٢٠',
      );
      await tester.enterText(syncKey('sync-join-code'), code.toLowerCase());
      await tester.tap(syncKey('sync-join-typed-go'));
      await animated(tester);
      expect(syncKey('sync-join-confirm-dialog'), findsOneWidget);
      expect(find.text(l10n.syncJoinConfirmText), findsOneWidget);

      // Cancel keeps everything.
      await tester.tap(syncKey('sync-join-confirm-cancel'));
      await animated(tester);
      expect(platform.calls, isEmpty);
      expect(bridge.saved, isEmpty);
      expect(syncKey('sync-join-step-asking'), findsNothing);
    });

    syncTest('"Cancel" at the warning, and "Cancel" at the password, keep '
        'everything', (tester) async {
      await pumpJoin(tester, scanned: fakeOffer().toQrText());
      await tester.tap(syncKey('sync-join-scan'));
      await animated(tester);
      expect(syncKey('sync-join-confirm-dialog'), findsOneWidget);
      await tester.tap(syncKey('sync-join-confirm-cancel'));
      await animated(tester);
      expectNothingBegan();

      await tester.tap(syncKey('sync-join-scan'));
      await animated(tester);
      await tester.tap(syncKey('sync-join-confirm-yes'));
      await animated(tester);
      expect(syncKey('backup-password-dialog'), findsOneWidget);
      await tester.tap(find.text(l10n.cancel));
      await animated(tester);
      expectNothingBegan();
    });

    syncTest('the backup is saved to Download/Souqi/Backups and its name is '
        'shown; "Cancel" under it still keeps everything', (tester) async {
      await pumpJoin(tester, scanned: fakeOffer().toQrText());
      await scanAndBackUp(tester);

      expect(syncKey('sync-join-backup-dialog'), findsOneWidget);
      expect(bridge.saved, hasLength(1));
      final saved = bridge.saved.single;
      expect(saved.fileName, endsWith('.souqi'));
      expect(File(saved.path).existsSync(), isTrue);
      expect(
        tester.widget<Text>(syncKey('sync-join-backup-name')).data,
        saved.fileName,
      );
      expect(find.text(l10n.syncJoinBackupSavedText), findsOneWidget);
      expect(platform.calls, isEmpty, reason: 'nobody is called yet');

      await tester.tap(syncKey('sync-join-backup-cancel'));
      await animated(tester);
      expect(platform.calls, isEmpty);
      expect(syncKey('sync-join-scan'), findsOneWidget);
      expect(syncKey('sync-join-step-asking'), findsNothing);
      expect(runLock.locked, isFalse);
    });

    syncTest('the backup cannot be saved: it stops there, and says nothing '
        'was changed', (tester) async {
      bridge = _NoStorageBridge();
      await pumpJoin(tester, scanned: fakeOffer().toQrText());
      await scanAndBackUp(tester);

      expect(syncKey('sync-join-backup-failed'), findsOneWidget);
      expect(find.textContaining(l10n.backupStorageDenied), findsOneWidget);
      expect(find.textContaining(l10n.syncJoinBackupFailed), findsOneWidget);
      expect(syncKey('sync-join-backup-dialog'), findsNothing);

      await tester.tap(syncKey('sync-message-ok'));
      await animated(tester);
      expect(platform.calls, isEmpty);
      expect(syncKey('sync-join-scan'), findsOneWidget);
      expect(syncKey('sync-join-step-asking'), findsNothing);
    });

    syncTest('a failure before the phone is changed says what it was, with '
        '"Try again" — which asks for a new code but for no second backup',
        (tester) async {
      platform
        ..permission = LocalNetworkPermission.denied
        ..grantOnRequest = false;
      await pumpJoin(tester, scanned: fakeOffer().toQrText());
      await scanAndBackUp(tester);
      await tester.tap(syncKey('sync-join-backup-continue'));
      await until(
        tester,
        () => syncShown('sync-join-failure'),
        what: 'the refusal',
      );
      expect(find.text(l10n.syncNeedsLocalNetwork), findsOneWidget);
      expect(platform.calls, isNot(contains('bindToWifi')));
      expect(runLock.locked, isFalse);
      expect(
        await onDb(
          tester,
          () async => (await SyncRepository(database.db).identity())!.role,
        ),
        DeviceRole.standalone,
      );

      await tester.tap(syncKey('sync-join-retry'));
      await settle(tester);
      expect(syncKey('sync-join-scan'), findsOneWidget);

      // The daily job runs now: the second try ends at once — and it asked
      // neither the warning nor a backup again.
      runLock.locked = true;
      await tester.tap(syncKey('sync-join-scan'));
      await until(
        tester,
        () => syncShown('sync-join-failure'),
        what: 'the second refusal',
      );
      expect(find.text(l10n.restoreBusy), findsOneWidget);
      expect(syncKey('sync-join-confirm-dialog'), findsNothing);
      expect(syncKey('backup-password-dialog'), findsNothing);
      expect(bridge.saved, hasLength(1));
    });

    syncTest('the whole way: the code, the backup, the yes on the main '
        'device, the four steps — and the app starts over as a phone of '
        'the shop', (tester) async {
      platform = loopback();
      final (hub, phone) = (await tester.runAsync(() async {
        final hub = await startHub();
        return (hub, await startPhone());
      }))!;
      final pairing = (await tester.runAsync(hub.openPairing))!;
      hub.approver = (_) async => true;
      AppDatabase? restartedOn;
      AppRestartNotice? notice;

      await pumpJoin(
        tester,
        on: phone,
        scanned: pairing.offer.toQrText(),
        more: [
          appRestartProvider.overrideWithValue((db, n) async {
            restartedOn = db;
            notice = n;
            open.add(db);
          }),
        ],
      );
      await scanAndBackUp(tester);
      expect(bridge.saved, hasLength(1));
      await tester.tap(syncKey('sync-join-backup-continue'));
      await until(
        tester,
        () => syncShown('sync-join-step-asking'),
        what: 'the steps',
      );
      expect(find.text(l10n.syncJoinProgressTitle), findsOneWidget);
      expect(find.text(l10n.syncJoinKeepOpen), findsOneWidget);
      await until(tester, () => restartedOn != null, what: 'the join');

      expect(notice, AppRestartNotice.joinedShop);
      expect(syncKey('sync-join-failure'), findsNothing);
      // Every step is ticked.
      await settle(tester);
      expect(find.byIcon(Icons.check_circle), findsNWidgets(4));
      final (role, names) = (await tester.runAsync(() async {
        final identity = (await SyncRepository(restartedOn!.db).identity())!;
        return (identity.role, await products(restartedOn!));
      }))!;
      expect(role, DeviceRole.client);
      expect(names, ['Tea']);
      expect(runLock.locked, isFalse);
      await tester.runAsync(cleanUp);
    });
  });
}

/// A phone that does not let Souqi write to its Downloads.
class _NoStorageBridge extends FakeNativeBridge {
  @override
  Future<String> saveToDownloads({
    required String filePath,
    required String fileName,
    required String mimeType,
    String? subfolder,
  }) async =>
      throw const OutputException(OutputFailure.storagePermissionDenied);
}
