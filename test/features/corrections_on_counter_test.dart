import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/correction_claims.dart';
import 'package:souqi/data/sync/sync_runtime.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/features/archive/invoice_detail_screen.dart';
import 'package:souqi/features/returns/return_items_screen.dart';
import 'package:souqi/features/returns/return_screen.dart';
import 'package:souqi/features/sync/sync_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/correction_test_kit.dart';
import 'sync_test_kit.dart';

/// VOIDING AND RETURNING ON A DEVICE THAT DID NOT MAKE THE INVOICE (app
/// 1.4.3), as the cashier meets it. A counter asks the main device for an
/// invoice the main device has BEFORE the reason and the PIN — yes; "«Counter
/// 3» is not finished with it"; "it is void already"; or "connect to the
/// main device" — and lets go of it when the cashier stops half-way. The
/// main device says the same of an invoice a counter is at, before any
/// dialog. The engine behind it is tested against the simulator
/// (test/sync/sync_corrections_test.dart) and over real sockets
/// (test/sync/sync_runtime_test.dart).
void main() {
  setUpAll(sqfliteFfiInit);

  late TestShop shop;
  late FakeClient client;
  late Invoice sale;
  late String uuid;

  setUp(() async {
    shop = await TestShop.open();
    client = FakeClient()..database = shop.database;
  });

  tearDown(() async {
    DeviceGate.reset();
    await shop.close();
  });

  final l10n = syncTexts('en');

  List<Override> overrides() => [
        clientRuntimeProvider.overrideWithValue(client),
        licenseFor(3),
      ];

  /// The invoice of the tests: two kilos of sugar on Ahmad's account, made
  /// by the main device — or, [own], by this counter and not sent yet.
  /// Then this device is a counter of the shop: [connected] to the main
  /// device, or on its own.
  Future<void> open(
    WidgetTester tester, {
    bool own = false,
    bool connected = true,
  }) async {
    await onDb(tester, () async {
      final db = shop.db;
      if (!own) {
        sale = await shop.sell([shop.sugar(qty: 2000)], customer: true, paid: 0);
      }
      await db.update(
        'local_state',
        {
          'role': DeviceRole.client.db,
          'shop_id': Uint8List.fromList(List<int>.filled(16, 9)),
          'device_no': 1,
          'ro_mask': SyncSchema.clientReadOnlyMask,
        },
        where: 'id = 1',
      );
      // This device's series (a counter not used yet has no row).
      for (final name in const ['invoice_no', 'return_no', 'receipt_no']) {
        final updated = await db.update(
          'counters',
          {'value': SyncSchema.numberSpan},
          where: 'name = ?',
          whereArgs: [name],
        );
        if (updated == 0) {
          await db.insert(
            'counters',
            {'name': name, 'value': SyncSchema.numberSpan},
          );
        }
      }
      // What the shop held came from the main device: this device has no
      // line of its own about it.
      await db.delete('change_log');
      if (own) {
        sale = await shop.sell([shop.sugar(qty: 2000)], customer: true, paid: 0);
      }
      uuid = SyncSchema.uuidText(
        (await db.query('invoices')).single['uuid'],
      );
      if (connected) {
        await SyncStore(db).write(
          SyncStore.hubLiveAt,
          DateTime.now().toUtc().millisecondsSinceEpoch,
        );
      }
      DeviceGate.apply(await SyncRepository(db).identity());
      return true;
    });
    client.connected = connected;
    await pumpSync(
      tester,
      shop.database,
      InvoiceDetailScreen(invoiceId: sale.id!),
      overrides: overrides(),
    );
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.ensureVisible(syncKey(key));
    await settle(tester, 2);
    await tester.tap(syncKey(key));
    await animated(tester);
  }

  Future<Map<String, Object?>> invoice(WidgetTester tester) => onDb(
        tester,
        () async => (await shop.db.query('invoices')).single,
      );

  Future<int> returns(WidgetTester tester) =>
      onDb(tester, () => shop.count('invoice_returns'));

  Future<List<String>> held(WidgetTester tester) =>
      onDb(tester, () => CorrectionClaims.held(shop.db));

  Future<void> giveReason(WidgetTester tester) async {
    expect(syncKey('void-reason-dialog'), findsOneWidget);
    await tester.tap(syncKey('void-reason-duplicate'));
    await settle(tester, 4);
    await tester.tap(syncKey('void-reason-continue'));
    await animated(tester);
  }

  group('voiding another device\'s invoice on a counter', () {
    testWidgets('the main device says yes: reason, confirmation, voided — '
        'and the invoice stays this counter\'s until the void has gone up',
        (tester) async {
      await open(tester);
      await tap(tester, 'invoice-void');
      expect(client.claimed, ['${CorrectionClaims.invoice}:$uuid']);
      await giveReason(tester);
      expect(syncKey('void-confirm-dialog'), findsOneWidget);
      expect((await invoice(tester))['voided_at'], isNull);
      await tester.tap(syncKey('void-confirm'));
      await until(
        tester,
        () => syncShown('invoice-void-banner'),
        what: 'the invoice to be voided',
      );
      expect((await invoice(tester))['voided_at'], isNotNull);
      expect(await onDb(tester, () => shop.debts.balanceOf(shop.ahmad)), 0);
      // Nothing is let go of: the void is still on its way up.
      expect(client.released, isEmpty);
      expect(await held(tester), ['${CorrectionClaims.invoice}:$uuid']);
    });

    testWidgets('…and when the cashier stops at the reason, or at the '
        'confirmation, the invoice is let go of again', (tester) async {
      await open(tester);
      await tap(tester, 'invoice-void');
      expect(syncKey('void-reason-dialog'), findsOneWidget);
      expect(client.released, isEmpty);
      await tester.tap(find.text(l10n.cancel));
      await animated(tester);
      await settle(tester, 8);
      expect(client.released, ['${CorrectionClaims.invoice}:$uuid']);

      await tap(tester, 'invoice-void');
      await giveReason(tester);
      expect(syncKey('void-confirm-dialog'), findsOneWidget);
      await tester.tap(find.text(l10n.cancel));
      await animated(tester);
      await settle(tester, 8);
      expect(client.released, [
        '${CorrectionClaims.invoice}:$uuid',
        '${CorrectionClaims.invoice}:$uuid',
      ]);
      expect((await invoice(tester))['voided_at'], isNull);
      expect(await held(tester), isEmpty);
    });

    testWidgets('another device is at it: the cashier is told which one, at '
        'once — no reason, no PIN', (tester) async {
      client.claimAnswer = const ClaimAnswer(ClaimResult.held, by: 'Counter 3');
      await open(tester);
      await tap(tester, 'invoice-void');
      expect(client.claimed, ['${CorrectionClaims.invoice}:$uuid']);
      expect(syncKey('void-reason-dialog'), findsNothing);
      expect(find.text(l10n.corrHeldBy('Counter 3')), findsOneWidget);
      expect((await invoice(tester))['voided_at'], isNull);
      expect(await held(tester), isEmpty);
    });

    testWidgets('it is at it, and the main device does not know who',
        (tester) async {
      client.claimAnswer = const ClaimAnswer(ClaimResult.held);
      await open(tester);
      await tap(tester, 'invoice-void');
      expect(syncKey('void-reason-dialog'), findsNothing);
      expect(find.text(l10n.corrHeldElsewhere), findsOneWidget);
    });

    testWidgets('it was voided on another device already: said so',
        (tester) async {
      client.claimAnswer = const ClaimAnswer(ClaimResult.done);
      await open(tester);
      await tap(tester, 'invoice-void');
      expect(syncKey('void-reason-dialog'), findsNothing);
      expect(find.text(l10n.voidAlready), findsOneWidget);
    });

    testWidgets('the main device is away: "connect to the main device" — '
        'before anything is asked or typed', (tester) async {
      await open(tester, connected: false);
      await tap(tester, 'invoice-void');
      expect(syncKey('void-reason-dialog'), findsNothing);
      expect(find.text(l10n.hubOnlyNeedsHub), findsOneWidget);
      expect(client.claimed, isEmpty);
      expect((await invoice(tester))['voided_at'], isNull);
    });

    testWidgets('the connection ends between the tap and the answer: the '
        'same, and nothing is held', (tester) async {
      await open(tester);
      client.connected = false;
      await tap(tester, 'invoice-void');
      expect(client.claimed, ['${CorrectionClaims.invoice}:$uuid']);
      expect(syncKey('void-reason-dialog'), findsNothing);
      expect(find.text(l10n.hubOnlyNeedsHub), findsOneWidget);
      expect(await held(tester), isEmpty);
    });

    testWidgets('an invoice of its own that the main device has not seen: '
        'nobody is asked, connected or not', (tester) async {
      await open(tester, own: true, connected: false);
      await tap(tester, 'invoice-void');
      expect(client.claimed, isEmpty);
      expect(syncKey('void-reason-dialog'), findsOneWidget);
    });
  });

  group('returning from another device\'s invoice on a counter', () {
    testWidgets('the main device says yes: the lines open — and leaving '
        'them without a return lets go of the invoice', (tester) async {
      await open(tester);
      await tap(tester, 'invoice-return');
      expect(client.claimed, ['${CorrectionClaims.invoice}:$uuid']);
      expect(find.byType(ReturnItemsScreen), findsOneWidget);
      expect(client.released, isEmpty);
      await tester.pageBack();
      await animated(tester);
      await settle(tester, 8);
      expect(find.byType(ReturnItemsScreen), findsNothing);
      expect(client.released, ['${CorrectionClaims.invoice}:$uuid']);
      expect(await returns(tester), 0);
      expect(await held(tester), isEmpty);
    });

    testWidgets('…and a return that is saved is this counter\'s paper; the '
        'invoice stays its own until the return has gone up', (tester) async {
      await open(tester);
      await tap(tester, 'invoice-return');
      await tester.tap(syncKey('keypad-1'));
      await settle(tester, 2);
      await tester.tap(syncKey('return-continue'));
      await animated(tester);
      expect(syncKey('return-confirm-dialog'), findsOneWidget);
      await tester.tap(syncKey('return-confirm'));
      await until(
        tester,
        () => syncShown('return-screen'),
        what: 'the return document',
      );
      await animated(tester);
      expect(find.byType(ReturnScreen), findsOneWidget);
      final saved = await onDb(
        tester,
        () async => (await shop.db.query('invoice_returns')).single,
      );
      expect(
        (saved['return_no']! as int) ~/ SyncSchema.numberSpan,
        1,
        reason: 'a paper of the device that made it',
      );
      expect(client.released, isEmpty);
      expect(await held(tester), ['${CorrectionClaims.invoice}:$uuid']);
    });

    testWidgets('another device is at it: told which one, the lines do not '
        'open', (tester) async {
      client.claimAnswer = const ClaimAnswer(ClaimResult.held, by: 'Counter 3');
      await open(tester);
      await tap(tester, 'invoice-return');
      expect(find.byType(ReturnItemsScreen), findsNothing);
      expect(find.text(l10n.corrHeldBy('Counter 3')), findsOneWidget);
    });

    testWidgets('the main device is away: said before the lines are picked',
        (tester) async {
      await open(tester, connected: false);
      await tap(tester, 'invoice-return');
      expect(find.byType(ReturnItemsScreen), findsNothing);
      expect(find.text(l10n.hubOnlyNeedsHub), findsOneWidget);
      expect(client.claimed, isEmpty);
    });
  });

  group('on the main device, an invoice a counter is at', () {
    /// The main device with «Counter 3» in its shop; Counter 3 was given
    /// the invoice — [named] false: by a device its list no longer names.
    Future<void> openMain(WidgetTester tester, {bool named = true}) async {
      await onDb(tester, () async {
        sale = await shop.sell([shop.sugar(qty: 2000)]);
        await makeHub(shop.database);
        final grant =
            await admit(shop.database, pairRequest(name: 'Counter 3'));
        uuid = SyncSchema.uuidText(
          (await shop.db.query('invoices')).single['uuid'],
        );
        await SyncStore(shop.db).write(
          CorrectionClaims.key(CorrectionClaims.invoice, uuid),
          named ? grant.deviceNo : 77,
        );
        DeviceGate.apply(await SyncRepository(shop.db).identity());
        return true;
      });
      await pumpSync(
        tester,
        shop.database,
        InvoiceDetailScreen(invoiceId: sale.id!),
        overrides: [licenseFor(3)],
      );
    }

    testWidgets('void and return say who is not finished with it, before '
        'any dialog', (tester) async {
      await openMain(tester);
      await tap(tester, 'invoice-void');
      expect(syncKey('void-reason-dialog'), findsNothing);
      expect(find.text(l10n.corrBusyBy('Counter 3')), findsOneWidget);
      await tap(tester, 'invoice-return');
      expect(find.byType(ReturnItemsScreen), findsNothing);
      expect(find.text(l10n.corrBusyBy('Counter 3')), findsOneWidget);
      expect((await invoice(tester))['voided_at'], isNull);
    });

    testWidgets('…and without a name when the list has none',
        (tester) async {
      await openMain(tester, named: false);
      await tap(tester, 'invoice-void');
      expect(syncKey('void-reason-dialog'), findsNothing);
      expect(find.text(l10n.corrBusy), findsOneWidget);
    });

    testWidgets('once the counter is done, the main device goes on as ever',
        (tester) async {
      await openMain(tester);
      await onDb(tester, () async {
        await CorrectionClaims.done(shop.db, CorrectionClaims.invoice, uuid);
        return true;
      });
      await tap(tester, 'invoice-void');
      expect(syncKey('void-reason-dialog'), findsOneWidget);
    });
  });

  group('the words', () {
    test('in three languages, with the device\'s name, and "main device" as '
        'everywhere', () {
      for (final (code, hub) in const [
        ('en', 'main device'),
        ('ar', 'الجهاز الرئيسي'),
        ('tr', 'ana cihaz'),
      ]) {
        final texts = syncTexts(code);
        for (final text in [
          texts.corrHeldBy('Counter 3'),
          texts.corrBusyBy('Counter 3'),
        ]) {
          expect(text, contains('«Counter 3»'), reason: code);
        }
        expect(texts.corrHeldBy('x').toLowerCase(), contains(hub));
        expect(texts.corrHeldElsewhere.toLowerCase(), contains(hub));
        expect(
          {
            texts.corrHeldBy('x'),
            texts.corrHeldElsewhere,
            texts.corrBusyBy('x'),
            texts.corrBusy,
          },
          hasLength(4),
          reason: code,
        );
      }
    });
  });
}
