import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/app.dart';
import 'package:souqi/core/licensing/license_status.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/sync/pairing_code.dart';
import 'package:souqi/core/sync/sync_keys.dart';
import 'package:souqi/core/widgets/hub_only_notice.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/correction_claims.dart';
import 'package:souqi/data/sync/reconcile.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_runtime.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/features/backup/backup_providers.dart';
import 'package:souqi/features/customers/customers_providers.dart';
import 'package:souqi/features/debts/report/report_providers.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/license/license_providers.dart';
import 'package:souqi/features/sync/join_shop_screen.dart';
import 'package:souqi/features/sync/sync_providers.dart';
import 'package:souqi/features/sync/sync_status_chip.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/sync/fake_sync_platform.dart';
import 'catalog_test_kit.dart';
import 'invoice_test_utils.dart';
import 'report_test_utils.dart';

export '../core/sync/fake_sync_platform.dart';
export 'catalog_test_kit.dart' show settle, animated, onDb, reach;

/// What the "DEVICES & SYNC" widget tests share (app 1.4.0).

/// The moment every test of these screens happens at.
final DateTime syncNow = DateTime(2026, 12, 6, 14, 30);

AppLocalizations syncTexts(String locale) =>
    lookupAppLocalizations(Locale(locale));

Finder syncKey(String value) => find.byKey(ValueKey(value));

/// THE RUNNING SYNC, FAKED: the state the screens are told, changed by the
/// test.
class FakeSyncState {
  FakeSyncState(this.status);

  SyncStatus status;
  final _changes = StreamController<SyncStatus>.broadcast();

  void set(SyncStatus next) {
    status = next;
    _changes.add(next);
  }

  Stream<SyncStatus> stream() async* {
    yield status;
    yield* _changes.stream;
  }

  Override get override => syncStatusProvider.overrideWith((ref) => stream());

  Future<void> close() => _changes.close();
}

/// A code as a main device shows it — of no main device at all.
PairingOffer fakeOffer({
  String address = '192.168.1.20',
  int port = defaultSyncPort,
}) =>
    PairingOffer(
      addresses: [address],
      port: port,
      secret: PairingOffer.newSecret(),
      hubKeyFingerprint: List<int>.filled(PairingOffer.fingerprintLength, 5),
      shopIdPrefix: List<int>.filled(PairingOffer.shopPrefixLength, 9),
    );

/// The main device's running sync, without a socket: codes are made, a
/// device is removed in the database, and the test plays the phone that
/// asks ([ask]) and what becomes of it.
class FakeHub implements HubRuntime {
  FakeHub(this.database, this.state, {this.clock});

  final AppDatabase database;
  final FakeSyncState state;
  final DateTime Function()? clock;

  /// No Wi-Fi address: no code can be made.
  bool noWifi = false;

  /// Where it "listens".
  @override
  int port = defaultSyncPort;
  int opened = 0;
  int closed = 0;
  final revoked = <int>[];
  OpenPairing? _pairing;

  @override
  Future<bool> Function(PairRequest request)? approver;

  @override
  SyncStatus get status => state.status;

  @override
  OpenPairing? get pairing => _pairing;

  /// The code on screen now.
  OpenPairing get open => _pairing!;

  @override
  Future<OpenPairing?> openPairing({int? replaces}) async {
    if (noWifi) return null;
    opened++;
    final open = OpenPairing(
      fakeOffer(port: port),
      (clock ?? DateTime.now)().add(HubRuntime.pairingValidFor),
      replaces: replaces,
    );
    _pairing = open;
    state.set(state.status.copyWith(pairingOpen: true));
    return open;
  }

  @override
  void closePairing() {
    closed++;
    _pairing = null;
    approver = null;
  }

  @override
  Future<bool> revoke(int deviceNo, {int? unsent}) async {
    revoked.add(deviceNo);
    unsentAtRemoval.add(unsent);
    final removed = await DeviceRepository(database.db)
        .revoke(deviceNo, unsent: unsent);
    bump();
    return removed;
  }

  /// What a device is said to still hold when the owner removes it; null =
  /// it is here and has sent everything (the ordinary question).
  DeviceUploads? uploads;

  /// Set: the answer to "what does it still hold" waits until the test
  /// completes this (a device that is still sending).
  Completer<void>? sending;

  /// The devices that were asked, in order.
  final asked = <int>[];

  /// What each removal was told had not been sent, in order.
  final unsentAtRemoval = <int?>[];

  /// The devices the owner decided to keep after all (app 1.4.2: they are
  /// handed card codes again), in order.
  final kept = <int>[];

  @override
  Future<void> keepDevice(int deviceNo) async => kept.add(deviceNo);

  @override
  bool isConnected(int deviceNo) => (uploads?.connected) ?? true;

  @override
  Future<DeviceUploads> uploadsBeforeRemoval(
    int deviceNo, {
    Duration settle = const Duration(seconds: 3),
    Duration wait = const Duration(seconds: 20),
    Duration every = const Duration(milliseconds: 300),
  }) async {
    asked.add(deviceNo);
    await sending?.future;
    return uploads ?? const DeviceUploads(connected: true, pending: 0);
  }

  /// "The device list may have changed."
  void bump() =>
      state.set(state.status.copyWith(revision: state.status.revision + 1));

  /// A phone took the code (nothing is asked yet).
  void take() {
    open.used = true;
    state.set(state.status.copyWith(pairingOpen: false));
  }

  /// The phone asks to be added; the answer is the owner's.
  Future<bool> ask(PairRequest request) async =>
      await approver?.call(request) ?? false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A phone of a shop's running sync: "Sync now" is counted.
class FakeClient implements ClientRuntime {
  int syncNows = 0;

  @override
  void syncNow() => syncNows++;

  // ---- The questions of app 1.4.2 ----

  /// Whether the main device can be asked right now.
  bool connected = true;

  @override
  bool get isConnected => connected;

  /// What the main device says to "may I number with …?"; the prefixes
  /// that were asked for, in order.
  PrefixAnswer prefixAnswer = PrefixAnswer.done;
  final prefixesAsked = <String>[];

  /// Set: what a granted prefix is written into (the device's own
  /// database, as the real runtime does).
  AppDatabase? database;

  @override
  Future<PrefixAnswer> changePrefix(String prefix) async {
    prefixesAsked.add(prefix);
    if (!connected) return PrefixAnswer.unreachable;
    if (prefixAnswer == PrefixAnswer.done) {
      await SyncRepository(database!.db).setNumberPrefix(prefix, granted: true);
    }
    return prefixAnswer;
  }

  /// What the main device says to "may I correct this paper?"; what was
  /// asked and what was let go, as `kind:uuid`.
  ClaimAnswer claimAnswer = const ClaimAnswer(ClaimResult.granted);
  final claimed = <String>[];
  final released = <String>[];

  @override
  Future<ClaimAnswer> claim(String kind, String uuid) async {
    claimed.add('$kind:$uuid');
    if (!connected) return const ClaimAnswer(ClaimResult.unreachable);
    if (claimAnswer.result == ClaimResult.granted && database != null) {
      await CorrectionClaims.take(database!.db, kind, uuid);
    }
    return claimAnswer;
  }

  /// What the main device says a customer owes (app 1.4.6; null = it
  /// cannot be asked); what was asked, as `uuid:amount` (`!` = sure).
  int? owes;
  final paymentsAsked = <String>[];
  int pushes = 0;

  @override
  Future<int?> askPayment(
    String customerUuid,
    int amountBaseMinor, {
    bool sure = false,
  }) async {
    paymentsAsked.add('$customerUuid:$amountBaseMinor${sure ? '!' : ''}');
    return connected ? owes : null;
  }

  @override
  void pushNow() => pushes++;

  @override
  Future<void> release(String kind, String uuid) async {
    released.add('$kind:$uuid');
    if (database != null) await CorrectionClaims.done(database!.db, kind, uuid);
  }

  /// How often the device gave its cards back / said it stays.
  int returns = 0;
  int keeps = 0;

  @override
  Future<int> returnCodes({
    Duration wait = const Duration(seconds: 8),
    Duration every = const Duration(milliseconds: 200),
  }) async {
    returns++;
    return 0;
  }

  @override
  Future<void> keepCodes() async => keeps++;

  /// What "check everything against the main device" finds (app 1.4.3),
  /// and how often it was asked.
  ReconcileResult checkResult = const ReconcileResult(mode: 'same');
  int checks = 0;

  @override
  Future<ReconcileResult?> checkEverything() async {
    checks++;
    return connected ? checkResult : null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A license for [maxDevices] devices and everything else unlimited.
class FixedLicense extends LicenseController {
  FixedLicense(this.maxDevices);

  final int maxDevices;

  @override
  LicenseStatus build() => LicenseStatus(
        mode: LicenseMode.licensed,
        featureMask: LicenseStatus.unrestricted.featureMask,
        canSell: true,
        canPrint: true,
        maxDevices: maxDevices,
      );
}

Override licenseFor(int maxDevices) =>
    licenseProvider.overrideWith(() => FixedLicense(maxDevices));

/// A phone that asks to be added.
PairRequest pairRequest({
  String installId = 'install-counter-2',
  String name = 'Counter 2',
  String model = 'Samsung SM-A145F',
}) =>
    PairRequest(
      installId: installId,
      name: name,
      publicKey: Uint8List.fromList(List<int>.filled(32, 7)),
      appVersion: '1.4.0+9',
      schemaVersion: AppDatabase.schemaVersion,
      model: model,
    );

/// Makes [database] the shop's main device, named [name].
Future<void> makeHub(AppDatabase database, {String name = 'Main'}) async {
  await SyncRepository(database.db).setDeviceName(name);
  await DeviceRepository(database.db).becomeHub(
    publicKey: await MemorySyncKeyStore().devicePublicKey(),
    appVersion: '1.4.0+9',
    model: 'Samsung SM-A546B',
  );
}

/// Adds a device to the main device's shop, as the owner's "Add" does.
Future<PairGrant> admit(
  AppDatabase database,
  PairRequest request, {
  int maxDevices = 5,
}) =>
    DeviceRepository(database.db).admit(
      request,
      maxDevices: maxDevices,
      shopName: 'Test shop',
    );

/// What device [deviceNo] "last said" to the main device [database]: how
/// many records it had not sent ([pending]; null = it never said), when it
/// last gave or took something ([syncAt]), and [held] rows of it that wait
/// on the main device for the rest.
Future<void> deviceSaid(
  AppDatabase database,
  int deviceNo, {
  int? pending,
  DateTime? syncAt,
  int held = 0,
}) async {
  final store = SyncStore(database.db);
  await store.write(
    SyncStore.deviceKey(deviceNo, SyncStore.devicePending),
    pending,
  );
  await store.write(
    SyncStore.deviceKey(deviceNo, SyncStore.deviceSyncAt),
    syncAt?.toUtc().millisecondsSinceEpoch,
  );
  for (var i = 0; i < held; i++) {
    await store.write(
      '${SyncStore.waitKeyPrefix(deviceNo)}${i + 1}:customers:held-$i',
      '{}',
    );
  }
}

/// [records] things this client made that the main device has not got: a
/// line each in its change log, as the triggers write them for a new
/// customer.
Future<void> unsentWork(AppDatabase database, int records) async {
  for (var i = 0; i < records; i++) {
    await database.db.insert('change_log', {
      'tbl': SyncSchema.tableNo['customers'],
      // One uuid per record, however many there are.
      'row_uuid': Uint8List.fromList([
        for (var byte = 0; byte < 16; byte++)
          byte < 4 ? (i >> (8 * byte)) & 0xff : 100,
      ]),
      'op': SyncSchema.opInsert,
      'at': syncNow.toUtc().millisecondsSinceEpoch,
      'device_no': 2,
    });
  }
}

/// The main device acknowledged everything: the change log is empty, and
/// [at] is when.
Future<void> allSent(AppDatabase database, {DateTime? at}) async {
  await database.db.delete('change_log');
  await SyncStore(database.db).write(
    SyncStore.lastPushAt,
    (at ?? syncNow).toUtc().millisecondsSinceEpoch,
  );
}

/// Makes [database] a phone of a shop (the way a join leaves it: the role,
/// a shop id, its number), without a main device behind it.
Future<void> makeClient(AppDatabase database, {int deviceNo = 2}) async {
  await database.db.update(
    'local_state',
    {
      'role': DeviceRole.client.db,
      'shop_id': Uint8List.fromList(List<int>.filled(16, 9)),
      'device_no': deviceNo,
    },
    where: 'id = 1',
  );
}

class _SyncTestApp extends ConsumerWidget {
  const _SyncTestApp({
    required this.home,
    required this.locale,
    required this.realTheme,
    required this.chip,
  });

  final Widget home;
  final String locale;
  final bool realTheme;
  final bool chip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final navigatorKey = ref.watch(appNavigatorKeyProvider);
    return MaterialApp(
      navigatorKey: navigatorKey,
      locale: Locale(locale),
      theme: realTheme ? buildTheme(locale) : null,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      // As in `SouqiApp`: the chip under the net for a device's refusals.
      builder: (context, child) => DeviceRefusalHost(
        child: chip
            ? SyncStatusChip(navigatorKey: navigatorKey, child: child!)
            : child!,
      ),
      home: home,
    );
  }
}

/// Pumps [home] in the app's shell on [database]: a fake phone behind every
/// platform call, the clock at [syncNow], and whatever [overrides] add (the
/// running sync, the license).
///
/// [chip]: with the sync's chip above the app, as `SouqiApp` mounts it.
Future<ProviderContainer> pumpSync(
  WidgetTester tester,
  AppDatabase database,
  Widget home, {
  String locale = 'en',
  Size size = const Size(600, 1300),
  double textScale = 1.0,
  bool realTheme = false,
  bool chip = false,
  FakeSyncPlatform? platform,
  FakeNativeBridge? bridge,
  DateTime Function()? clock,
  List<Override> overrides = const [],
}) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = size * 2;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        databaseProvider.overrideWithValue(database),
        appLocaleProvider.overrideWith(() => AppLocaleNotifier(Locale(locale))),
        nativeBridgeProvider.overrideWithValue(bridge ?? FakeNativeBridge()),
        secretKeyStoreProvider.overrideWithValue(InMemoryKeyStore()),
        syncPlatformProvider.overrideWithValue(platform ?? FakeSyncPlatform()),
        syncKeyStoreProvider.overrideWithValue(MemorySyncKeyStore()),
        clockProvider.overrideWithValue(clock ?? () => syncNow),
        ...overrides,
      ],
      child: _SyncTestApp(
        home: home,
        locale: locale,
        realTheme: realTheme,
        chip: chip,
      ),
    ),
  );
  await settle(tester);
  return ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
    listen: false,
  );
}

/// Waits on an effect that takes a variable amount of real time (a key
/// derived, a file written, a socket answered) instead of on a number of
/// frames.
Future<void> until(
  WidgetTester tester,
  bool Function() done, {
  String what = '',
}) async {
  for (var i = 0; i < 2000 && !done(); i++) {
    await tester.pump(const Duration(milliseconds: 16));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  expect(done(), isTrue, reason: 'timed out waiting for $what');
  await settle(tester, 3);
}

bool syncShown(String key) => syncKey(key).evaluate().isNotEmpty;

/// The password of the backup a joining phone makes of itself.
const joinPassword = 'old shop 42';

/// What "Join a shop" needs besides its page: real files under [root] for
/// the backup of this phone (with a quick key), the camera that "reads"
/// [scanned], and the daily job's run lock.
List<Override> joinOverrides(
  Directory root, {
  String? scanned,
  FakeReportPlatform? runLock,
}) =>
    [
      databaseFactoryProvider.overrideWithValue(databaseFactoryFfi),
      backupWorkDirProvider.overrideWithValue(
        () async => Directory(p.join(root.path, 'backup-work')),
      ),
      backupIterationsProvider.overrideWithValue(1000),
      appVersionProvider.overrideWithValue(() async => '1.4.0+9'),
      reportPlatformProvider.overrideWithValue(runLock ?? FakeReportPlatform()),
      joinScannerProvider.overrideWithValue((_) async => scanned),
    ];

/// On the join page: scans the code, says yes to the warning and gives the
/// backup its password. Ends on what the backup led to — the dialog with
/// the saved file's name, or the one that says it failed.
Future<void> scanAndBackUp(WidgetTester tester) async {
  await tester.tap(syncKey('sync-join-scan'));
  await until(
    tester,
    () => syncShown('sync-join-confirm-dialog'),
    what: 'the warning',
  );
  await animated(tester);
  await tester.tap(syncKey('sync-join-confirm-yes'));
  await until(
    tester,
    () => syncShown('backup-password-dialog'),
    what: 'the password',
  );
  await animated(tester);
  await tester.enterText(syncKey('backup-password-1'), joinPassword);
  await tester.enterText(syncKey('backup-password-2'), joinPassword);
  await tester.tap(syncKey('backup-password-ok'));
  await until(
    tester,
    () =>
        syncShown('sync-join-backup-dialog') ||
        syncShown('sync-join-backup-failed'),
    what: 'the backup',
  );
  await animated(tester);
}

/// A page with one button that opens [page] over it — for a page that
/// closes itself, and for what it leaves on the page below.
class SyncHost extends StatelessWidget {
  const SyncHost({super.key, required this.page});

  final Widget page;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: TextButton(
            key: const ValueKey('host-open'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => page),
            ),
            child: const Text('open'),
          ),
        ),
      );
}

/// A widget test that takes its app down before it ends, pass or fail (the
/// screens keep a timer for "5 minutes ago" and the code's countdown).
void syncTest(
  String description,
  Future<void> Function(WidgetTester tester) body,
) {
  testWidgets(description, (tester) async {
    try {
      await body(tester);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });
}
