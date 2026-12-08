import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/correction_claims.dart';
import 'package:souqi/data/sync/sync_runtime.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/features/debts/debt_actions.dart';
import 'package:souqi/features/settings/device_settings.dart';
import 'package:souqi/features/sync/sync_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'sync_test_kit.dart';

/// WHAT A COUNTER ASKS THE MAIN DEVICE BEFORE IT ACTS (app 1.4.2), as the
/// cashier meets it: the number prefix is the main device's to give, and a
/// ledger entry the main device has is cancelled once. Each of them is
/// answered at once — yes, no with the reason, or "connect to the main
/// device" — and never left waiting. The engine behind them is tested
/// against the simulator (test/sync/sync_14c_test.dart) and over real
/// sockets (test/sync/sync_runtime_test.dart).
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late FakeClient client;

  setUp(() async {
    database = await openTestDb();
    client = FakeClient()..database = database;
  });

  tearDown(() async {
    DeviceGate.reset();
    await database.close();
  });

  final l10n = syncTexts('en');
  final lri = String.fromCharCode(0x2066);
  final pdi = String.fromCharCode(0x2069);

  Future<DeviceIdentity> identity(WidgetTester tester) => onDb(
        tester,
        () async => (await SyncRepository(database.db).identity())!,
      );

  List<Override> asCounter() => [
        clientRuntimeProvider.overrideWithValue(client),
        licenseFor(3),
      ];

  group('the number prefix on a counter', () {
    Future<void> open(WidgetTester tester) async {
      await onDb(tester, () async {
        await makeClient(database);
        return true;
      });
      await pumpSync(
        tester,
        database,
        const DeviceScreen(),
        overrides: asCounter(),
      );
    }

    testWidgets('not connected: "connect to the main device" — no box to '
        'type in, nothing changes', (tester) async {
      client.connected = false;
      await open(tester);
      await tester.tap(syncKey('device-prefix'));
      await settle(tester, 8);
      expect(syncKey('device-prefix-dialog'), findsNothing);
      expect(find.text(l10n.devicePrefixNeedsHub), findsOneWidget);
      expect(client.prefixesAsked, isEmpty);
      expect((await identity(tester)).numberPrefix, '');
    });

    testWidgets('connected: the main device gives it, and the device '
        'numbers with it from then on', (tester) async {
      await open(tester);
      await tester.tap(syncKey('device-prefix'));
      await animated(tester);
      await tester.enterText(syncKey('device-prefix-field'), ' k ');
      await settle(tester, 2);
      await tester.tap(syncKey('device-prefix-save'));
      await animated(tester);
      expect(syncKey('device-prefix-dialog'), findsNothing);
      expect(client.prefixesAsked, ['K']);
      expect((await identity(tester)).numberPrefix, 'K');
      expect(find.textContaining('K-123'), findsOneWidget);
    });

    testWidgets('a prefix a device of the shop uses or used — which this '
        'device may not even know of — is refused by the main device, in '
        'words', (tester) async {
      client.prefixAnswer = PrefixAnswer.taken;
      await open(tester);
      await tester.tap(syncKey('device-prefix'));
      await animated(tester);
      await tester.enterText(syncKey('device-prefix-field'), 'K');
      await settle(tester, 2);
      await tester.tap(syncKey('device-prefix-save'));
      await settle(tester, 8);
      expect(client.prefixesAsked, ['K']);
      expect(
        find.text(
          'A device of the shop uses or has used ${lri}K$pdi. '
          'Choose a different one.',
        ),
        findsOneWidget,
      );
      expect((await identity(tester)).numberPrefix, '');
    });

    testWidgets('the connection ends while the box is open: nothing is '
        'changed here on its own', (tester) async {
      await open(tester);
      await tester.tap(syncKey('device-prefix'));
      await animated(tester);
      await tester.enterText(syncKey('device-prefix-field'), 'K');
      await settle(tester, 2);
      client.connected = false;
      await tester.tap(syncKey('device-prefix-save'));
      await settle(tester, 8);
      expect(find.text(l10n.devicePrefixNeedsHub), findsOneWidget);
      expect((await identity(tester)).numberPrefix, '');
    });
  });

  group('cancelling a ledger entry on a counter', () {
    late DebtEntry payment;
    late String uuid;

    /// A counter with one payment it took. [sent]: the main device has it
    /// (its log line is gone, as after an acknowledged upload) and is at
    /// the other end of an open connection right now.
    Future<void> open(WidgetTester tester, {bool sent = true}) async {
      await onDb(tester, () async {
        await makeClient(database);
        final ahmad = await insertCustomer(database.db);
        payment = await DebtRepository(database.db).recordPayment(
          customerId: ahmad,
          amountMinor: 4000,
          currencyCode: 'SYP',
          currencyDecimals: 0,
          baseCode: 'SYP',
          baseDecimals: 0,
        );
        uuid = SyncSchema.uuidText(
          (await database.db.query('debt_transactions')).single['uuid'],
        );
        if (sent) await database.db.delete('change_log');
        await SyncStore(database.db).write(
          SyncStore.hubLiveAt,
          DateTime.now().toUtc().millisecondsSinceEpoch,
        );
        return true;
      });
      await pumpSync(
        tester,
        database,
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                key: const ValueKey('go'),
                onPressed: () => reverseEntryFlow(context, payment),
                child: const Text('go'),
              ),
            ),
          ),
        ),
        overrides: asCounter(),
      );
    }

    Future<int> entries(WidgetTester tester) => onDb(
          tester,
          () async => (await database.db.query('debt_transactions')).length,
        );

    testWidgets('another device is at it: the cashier is told which one, at '
        'once — no reason, no PIN, nothing waiting', (tester) async {
      client.claimAnswer = const ClaimAnswer(ClaimResult.held, by: 'Counter 3');
      await open(tester);
      await tester.tap(syncKey('go'));
      await settle(tester, 8);
      expect(client.claimed, ['${CorrectionClaims.debt}:$uuid']);
      expect(syncKey('reverse-entry-dialog'), findsNothing);
      expect(find.text(l10n.reverseHeldBy('Counter 3')), findsOneWidget);
      expect(await entries(tester), 1);
      expect(
        await onDb(
          tester,
          () => CorrectionClaims.holds(database.db, CorrectionClaims.debt, uuid),
        ),
        isFalse,
      );
    });

    testWidgets('it is at it, and the main device does not know who',
        (tester) async {
      client.claimAnswer = const ClaimAnswer(ClaimResult.held);
      await open(tester);
      await tester.tap(syncKey('go'));
      await settle(tester, 8);
      expect(find.text(l10n.reverseHeldElsewhere), findsOneWidget);
      expect(await entries(tester), 1);
    });

    testWidgets('it was cancelled on another device already: said so',
        (tester) async {
      client.claimAnswer = const ClaimAnswer(ClaimResult.done);
      await open(tester);
      await tester.tap(syncKey('go'));
      await settle(tester, 8);
      expect(syncKey('reverse-entry-dialog'), findsNothing);
      expect(find.text(l10n.reverseAlreadyDone), findsOneWidget);
      expect(await entries(tester), 1);
    });

    testWidgets('the main device does not answer: "connect to the main '
        'device"', (tester) async {
      client.connected = false;
      await open(tester);
      await tester.tap(syncKey('go'));
      await settle(tester, 8);
      expect(syncKey('reverse-entry-dialog'), findsNothing);
      expect(find.text(l10n.syncUpEntryNeedsHub), findsOneWidget);
      expect(await entries(tester), 1);
    });

    testWidgets('the main device says yes: the reason is asked — and when '
        'the cashier stops there, the entry is let go of again',
        (tester) async {
      await open(tester);
      await tester.tap(syncKey('go'));
      await animated(tester);
      expect(syncKey('reverse-entry-dialog'), findsOneWidget);
      expect(client.claimed, ['${CorrectionClaims.debt}:$uuid']);
      expect(client.released, isEmpty);
      // "Cancel": no reversal, and the claim is given up.
      await tester.tap(find.text(l10n.cancel));
      await animated(tester);
      await settle(tester, 8);
      expect(syncKey('reverse-entry-dialog'), findsNothing);
      expect(client.released, ['${CorrectionClaims.debt}:$uuid']);
      expect(await entries(tester), 1);
      expect(
        await onDb(
          tester,
          () => CorrectionClaims.holds(database.db, CorrectionClaims.debt, uuid),
        ),
        isFalse,
      );
    });

    testWidgets('an entry the main device has not seen is this device\'s '
        'own: nobody is asked', (tester) async {
      // Connected or not makes no difference to it.
      client.connected = false;
      await open(tester, sent: false);
      await tester.tap(syncKey('go'));
      await animated(tester);
      expect(client.claimed, isEmpty);
      expect(syncKey('reverse-entry-dialog'), findsOneWidget);
    });
  });
}
