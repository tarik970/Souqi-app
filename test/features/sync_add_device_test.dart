import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/core/sync/pairing_code.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/sync_runtime.dart';
import 'package:souqi/features/invoice/payment_qr.dart';
import 'package:souqi/features/sync/add_device_screen.dart';
import 'package:souqi/features/sync/sync_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'sync_test_kit.dart';

/// MAIN DEVICE → "ADD A DEVICE" (app 1.4.0): the code and its five
/// minutes, the owner's answer to the phone that asks, and what the page
/// says became of that phone.
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late FakeSyncState state;
  late FakeHub hub;
  late DateTime now;

  setUp(() async {
    database = await openTestDb();
    await makeHub(database);
    now = syncNow;
    state = FakeSyncState(
      const SyncStatus(
        role: DeviceRole.hub,
        phase: SyncPhase.upToDate,
        addresses: ['192.168.1.20'],
        port: defaultSyncPort,
      ),
    );
    hub = FakeHub(database, state, clock: () => now);
  });

  tearDown(() async {
    DeviceGate.reset();
    await state.close();
    await database.close();
  });

  final en = syncTexts('en');

  List<Override> running([List<Override> more = const []]) => [
        state.override,
        hubRuntimeProvider.overrideWith((ref) => hub),
        licenseFor(3),
        ...more,
      ];

  /// The page, opened from a page below it.
  Future<void> open(
    WidgetTester tester, {
    List<Override>? overrides,
  }) async {
    await pumpSync(
      tester,
      database,
      const SyncHost(page: AddDeviceScreen()),
      clock: () => now,
      overrides: overrides ?? running(),
    );
    await tester.tap(syncKey('host-open'));
    await animated(tester);
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await reach(tester, syncKey(key));
    await tester.tap(syncKey(key));
    await animated(tester);
  }

  /// A second of the page's own clock: the countdown, and its look at the
  /// device list.
  Future<void> second(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await settle(tester, 6);
  }

  String countdown(WidgetTester tester) =>
      tester.widget<Text>(syncKey('sync-add-countdown')).data!;

  syncTest('the code: as a QR code, typed out with the address, good for '
      'five minutes and one device — with the seats and the sentence about '
      'the network; leaving the page closes it', (tester) async {
    await open(tester);

    expect(hub.opened, 1);
    expect(hub.approver, isNotNull);
    final offer = hub.open.offer;
    // What the QR code says is what the new phone reads.
    final qr = tester.widget<PaymentQrSymbol>(
      find.descendant(
        of: syncKey('sync-add-qr'),
        matching: find.byType(PaymentQrSymbol),
      ),
    );
    expect(qr.text, offer.toQrText());
    expect(PairingOffer.parse(qr.text)?.typedCode, offer.typedCode);
    expect(paymentQrMatrix(qr.text), isNotNull);

    expect(find.text(en.syncAddScanHint), findsOneWidget);
    expect(find.text('192.168.1.20'), findsOneWidget);
    expect(find.text(offer.typedCode), findsOneWidget);
    // The usual port is not shown: the other phone leaves it out.
    expect(syncKey('sync-add-port'), findsNothing);
    expect(countdown(tester), en.syncAddExpiresIn('5:00'));
    expect(find.text('Devices in use: 1 of 3'), findsOneWidget);
    await reach(tester, find.text(en.syncLanOnlyNote));
    expect(find.text(en.syncLanOnlyNote), findsOneWidget);

    // Typed on the other phone, it is the same code.
    final typed = PairingOffer.fromTyped(
      address: '192.168.1.20',
      code: offer.typedCode,
    );
    expect(typed?.secret, offer.secret);

    await tester.pageBack();
    await animated(tester);
    expect(find.byType(AddDeviceScreen), findsNothing);
    expect(hub.closed, 1);
    expect(hub.approver, isNull);
  });

  syncTest('the countdown runs, and a code that is over is replaced by '
      '"New code"', (tester) async {
    await open(tester);
    final first = hub.open.offer.typedCode;

    now = now.add(const Duration(seconds: 61));
    await second(tester);
    expect(countdown(tester), en.syncAddExpiresIn('3:59'));

    now = now.add(const Duration(minutes: 4));
    await second(tester);
    expect(syncKey('sync-add-expired'), findsOneWidget);
    expect(find.text(en.syncAddExpired), findsOneWidget);
    expect(syncKey('sync-add-qr'), findsNothing);
    expect(find.text(first), findsNothing);

    await tap(tester, 'sync-new-code');
    expect(hub.opened, 2);
    expect(hub.approver, isNotNull);
    expect(hub.open.offer.typedCode, isNot(first));
    expect(find.text(hub.open.offer.typedCode), findsOneWidget);
    expect(countdown(tester), en.syncAddExpiresIn('5:00'));
  });

  syncTest('a phone asks: the owner is shown its name and model, says '
      '"Add", sees the shop\'s data going out — and once the phone is in, '
      'the page says so and closes', (tester) async {
    await open(tester);
    final request = pairRequest();

    hub.take();
    await settle(tester, 4);
    expect(syncKey('sync-add-connecting'), findsOneWidget);

    final answer = hub.ask(request);
    await animated(tester);
    expect(syncKey('sync-approve-dialog'), findsOneWidget);
    expect(
      find.text('Add «Counter 2» (Samsung SM-A145F) to this shop?'),
      findsOneWidget,
    );
    expect(find.text(en.syncApproveText), findsOneWidget);
    await tap(tester, 'sync-approve-add');
    expect(await answer, isTrue);

    // The main device adds it and sends the copy.
    await onDb(tester, () => admit(database, request));
    hub.bump();
    await settle(tester);
    expect(syncKey('sync-add-copying'), findsOneWidget);
    expect(find.text(en.syncAddCopying('Counter 2')), findsOneWidget);
    expect(find.byType(AddDeviceScreen), findsOneWidget);

    // The shop's other phones come and go meanwhile, and the device list
    // is told each time: the page waits for what THIS phone's connection
    // says.
    for (var i = 0; i < 4; i++) {
      hub.bump();
      await settle(tester);
    }
    expect(find.byType(AddDeviceScreen), findsOneWidget);
    expect(syncKey('sync-add-copying'), findsOneWidget);

    // The phone says its copy is in place.
    hub.open.added = true;
    hub.bump();
    await animated(tester);

    expect(find.byType(AddDeviceScreen), findsNothing);
    expect(find.text('«Counter 2» was added to the shop.'), findsOneWidget);
    expect(syncKey('host-open'), findsOneWidget);
    expect(hub.closed, 1);
  });

  syncTest('a phone that was in the shop before and is added again — the '
      'list has seen it — is not taken for added before its copy is in '
      'place', (tester) async {
    await open(tester);
    final request = pairRequest();
    hub.take();
    final answer = hub.ask(request);
    await animated(tester);
    await tap(tester, 'sync-approve-add');
    expect(await answer, isTrue);

    final no = await onDb(
      tester,
      () async => (await admit(database, request)).deviceNo,
    );
    hub.bump();
    await settle(tester);
    expect(find.byType(AddDeviceScreen), findsOneWidget);

    // What its earlier visits left in the list.
    await onDb(tester, () async {
      await DeviceRepository(database.db).noteVisit(no);
      return true;
    });
    hub.bump();
    await settle(tester);
    expect(find.byType(AddDeviceScreen), findsOneWidget);
    expect(syncKey('sync-add-copying'), findsOneWidget);

    hub.open.added = true;
    hub.bump();
    await animated(tester);
    expect(find.byType(AddDeviceScreen), findsNothing);
    expect(find.text(en.syncAddAdded('Counter 2')), findsOneWidget);
  });

  syncTest('the copy never arrived: the main device took the phone out '
      'again, and the page says it was not added', (tester) async {
    await open(tester);
    final request = pairRequest();
    hub.take();
    final answer = hub.ask(request);
    await animated(tester);
    await tap(tester, 'sync-approve-add');
    expect(await answer, isTrue);

    final no = await onDb(
      tester,
      () async => (await admit(database, request)).deviceNo,
    );
    hub.bump();
    await settle(tester);
    expect(syncKey('sync-add-copying'), findsOneWidget);

    await onDb(tester, () async {
      await DeviceRepository(database.db).cancelAdmission(no);
      return true;
    });
    hub.bump();
    await settle(tester);
    expect(syncKey('sync-add-not-added'), findsOneWidget);
    // Its connection is over, and says the same.
    hub.open.added = false;
    hub.bump();
    await settle(tester);

    expect(find.byType(AddDeviceScreen), findsOneWidget);
    expect(syncKey('sync-add-not-added'), findsOneWidget);
    expect(find.text(en.syncAddNotAdded('Counter 2')), findsOneWidget);
    expect(await onDb(tester, () => DeviceRepository.activeCount(database.db)),
        1);

    await tap(tester, 'sync-new-code');
    expect(hub.opened, 2);
    expect(syncKey('sync-add-qr'), findsOneWidget);
  });

  syncTest('the owner says "Don\'t add": the phone is told no, nothing is '
      'added, and a new code can be made', (tester) async {
    await open(tester);
    hub.take();
    final answer = hub.ask(pairRequest(name: '', model: 'Redmi 12'));
    await animated(tester);
    // A phone without a name is asked about by its model.
    expect(find.text('Add «Redmi 12» to this shop?'), findsOneWidget);
    await tap(tester, 'sync-approve-deny');
    expect(await answer, isFalse);

    expect(syncKey('sync-add-not-added'), findsOneWidget);
    expect(find.text(en.syncAddNotAdded('Redmi 12')), findsOneWidget);
    expect(await onDb(tester, () => DeviceRepository.activeCount(database.db)),
        1);
    await tap(tester, 'sync-new-code');
    expect(syncKey('sync-add-qr'), findsOneWidget);
  });

  syncTest('a phone took the code and went away without asking: the code '
      'is used up, and the page offers a new one', (tester) async {
    await open(tester);
    hub.take();
    await settle(tester, 4);
    expect(syncKey('sync-add-connecting'), findsOneWidget);
    expect(syncKey('sync-add-qr'), findsNothing);

    // Its connection ended.
    hub.bump();
    await settle(tester);
    expect(syncKey('sync-add-used'), findsOneWidget);
    expect(find.text(en.syncAddUsed), findsOneWidget);

    await tap(tester, 'sync-new-code');
    expect(hub.opened, 2);
    expect(syncKey('sync-add-qr'), findsOneWidget);
  });

  syncTest('leaving the page while the question is open answers no',
      (tester) async {
    await open(tester);
    hub.take();
    final answer = hub.ask(pairRequest());
    await animated(tester);
    expect(syncKey('sync-approve-dialog'), findsOneWidget);

    // Whatever takes the pages away (the settings lock themselves).
    tester.state<NavigatorState>(find.byType(Navigator)).popUntil(
          (route) => route.isFirst,
        );
    await animated(tester);
    expect(await answer, isFalse);
    expect(hub.closed, 1);
  });

  syncTest('without Wi-Fi no code can be made: said, with "Try again"',
      (tester) async {
    hub.noWifi = true;
    await open(tester);
    expect(syncKey('sync-add-no-wifi'), findsOneWidget);
    expect(find.text(en.syncAddNeedsWifi), findsOneWidget);
    expect(syncKey('sync-add-qr'), findsNothing);

    hub.noWifi = false;
    await tap(tester, 'sync-new-code');
    expect(syncKey('sync-add-qr'), findsOneWidget);
  });

  syncTest('without a running sync the page says that it is not running',
      (tester) async {
    await open(tester, overrides: [state.override]);
    expect(syncKey('sync-add-no-wifi'), findsOneWidget);
    expect(find.text(en.syncNotRunning), findsOneWidget);
  });

  syncTest('a port other than the usual one is shown with the address',
      (tester) async {
    hub.port = 50123;
    await open(tester);
    expect(
      tester.widget<Text>(syncKey('sync-add-port')).data,
      '50123',
    );
    // …and typed on the other phone with it, it is the same code.
    final typed = PairingOffer.fromTyped(
      address: '192.168.1.20',
      port: 50123,
      code: hub.open.offer.typedCode,
    );
    expect(typed?.port, 50123);
    expect(typed?.secret, hub.open.offer.secret);
  });
}
