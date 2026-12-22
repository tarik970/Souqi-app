import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/invoice_correction_repository.dart';
import 'package:souqi/data/repositories/invoice_repository.dart';
import 'package:souqi/data/repositories/voucher_repository.dart';
import 'package:souqi/data/sync/correction_claims.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/sync_outbox.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_receiver.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/currency.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'cust_kit.dart' as kit;
import 'sim_cards.dart';
import 'simulator.dart';

/// CORRECTIONS ANYWHERE (app 1.4.3), against the simulator — real database
/// files, the app's own sessions, the app's own sale, void and return.
///
/// What must hold: an invoice the main device has is voided or returned by
/// ONE device at a time, whoever made it — the one the main device said yes
/// to; the main device itself leaves it alone meanwhile; a claim ends when
/// the correction arrives, when it is let go, at the holder's next greeting
/// or when the holder is removed, never by a clock; and a card that comes
/// back from a sale is sellable on exactly one device or on none.
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;
  late SimCards cards;
  late SimDevice c2;
  late SimDevice c3;
  late String sugar;
  late String ahmad;

  final ctx = CurrencyContext.of(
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
  );

  Database hub() => sim.hub.db;

  Future<void> settle([List<SimDevice>? devices]) =>
      settleShop(sim, devices ?? [c2, c3]);

  Future<int> no(SimDevice device) async => (await device.identity()).deviceNo;

  Future<String> uuidOf(Database db, String table, int id) async =>
      SyncSchema.uuidText(
        (await db.query(table, columns: ['uuid'], where: 'id = ?', whereArgs: [id]))
            .single['uuid'],
      );

  Future<Map<String, Object?>?> rowOf(
    SimDevice device,
    String table,
    String uuid,
  ) async {
    final rows = await device.db.query(
      table,
      where: 'uuid = ?',
      whereArgs: [SyncSchema.uuidFromText(uuid)],
    );
    return rows.isEmpty ? null : rows.single;
  }

  /// The id [device] knows the row [uuid] of [table] under.
  Future<int> idOn(SimDevice device, String table, String uuid) async =>
      (await rowOf(device, table, uuid))!['id']! as int;

  InvoiceCorrectionRepository fix(SimDevice device) =>
      InvoiceCorrectionRepository(device.db, codeCipher: device.cipher);

  /// A sale of sugar on [device] — the app's own — for cash, or on Ahmad's
  /// account. The invoice's uuid.
  Future<String> sell(
    SimDevice device, {
    bool credit = false,
    int kilos = 2,
  }) async {
    final customer = credit ? await idOn(device, 'customers', ahmad) : null;
    final cart = const Cart().add(
      CartLine(
        productId: await idOn(device, 'products', sugar),
        name: 'Sugar',
        unitPriceMinor: 1000,
        priceCurrencyCode: 'SYP',
        qtyThousandths: kilos * 1000,
      ),
    );
    final saved = await InvoiceRepository(device.db, codeCipher: device.cipher)
        .save(
      Invoice.fromCart(
        cart: cart,
        ctx: ctx,
        createdAt: DateTime.now().add(device.clockSkew).toUtc(),
        customerId: customer,
        customerName: credit ? 'Ahmad' : null,
      ),
      payment: credit ? const SalePayment(paidMinor: 0) : null,
    );
    return uuidOf(device.db, 'invoices', saved.id!);
  }

  /// The newest invoice [device] made (a card sale of [SimCards.sell]).
  Future<String> lastInvoice(SimDevice device) async => SyncSchema.uuidText(
        (await device.db.rawQuery(
          'SELECT uuid FROM invoices ORDER BY id DESC LIMIT 1',
        ))
            .single['uuid'],
      );

  Future<int> balance(SimDevice device) async => ((await device.db.rawQuery(
        'SELECT COALESCE(SUM(d.direction * d.amount_base_minor), 0) AS b '
        'FROM debt_transactions d JOIN customers c ON c.id = d.customer_id '
        'WHERE c.uuid = ?',
        [SyncSchema.uuidFromText(ahmad)],
      ))
          .first['b']! as int);

  Future<List<Map<String, Object?>>> notes(Database db, String action) async => [
        for (final row in await db.query('audit_log',
            where: 'action = ?', whereArgs: [action], orderBy: 'id'))
          {
            ...row,
            'details': row['details'] == null
                ? const <String, Object?>{}
                : (jsonDecode(row['details']! as String) as Map)
                    .cast<String, Object?>(),
          },
      ];

  /// What `ClientRuntime.claim` does, over one connection.
  Future<Map<String, Object?>?> claim(
    SimDevice device,
    String uuid, [
    String kind = CorrectionClaims.invoice,
  ]) async {
    final answer =
        await sim.ask(device, 'claim', {'kind': kind, 'uuid': uuid}, true);
    if (answer != null && answer['ok'] == 1) {
      await CorrectionClaims.take(device.db, kind, uuid);
    }
    return answer;
  }

  /// What `ClientRuntime.release` does.
  Future<void> letGo(SimDevice device, String uuid) async {
    if (!await CorrectionClaims.holds(
        device.db, CorrectionClaims.invoice, uuid)) {
      return;
    }
    await CorrectionClaims.done(device.db, CorrectionClaims.invoice, uuid);
    await sim.ask(
      device,
      'release',
      {'kind': CorrectionClaims.invoice, 'uuid': uuid},
    );
  }

  Future<int?> holder(String uuid) =>
      CorrectionClaims.holder(hub(), CorrectionClaims.invoice, uuid);

  Matcher refusedWith(HubOnlyReason reason) => throwsA(
        isA<HubOnlyException>().having((e) => e.reason, 'reason', reason),
      );

  /// The whole first line of the invoice [uuid], as [device] returns it.
  Future<ReturnDraft> returnOf(
    SimDevice device,
    String uuid, {
    int qty = 1000,
    RefundMethod method = RefundMethod.cash,
    CodeDisposal? codes,
  }) async {
    final id = await idOn(device, 'invoices', uuid);
    final line = (await fix(device).returnableLines(id)).first;
    return ReturnDraft(
      invoiceId: id,
      method: method,
      reason: 'came back',
      lines: [
        ReturnLineRequest(
          invoiceItemId: line.item.id!,
          qtyThousandths: qty,
          codes: codes == null
              ? const {}
              : {
                  for (final code in line.codes.take(qty ~/ 1000))
                    code.id: codes,
                },
        ),
      ],
    );
  }

  setUp(() async {
    sim = await Sim.open();
    cards = SimCards(sim);
    final product = await insertProduct(hub(), name: 'Sugar');
    sugar = await uuidOf(hub(), 'products', product);
    final customer = await insertCustomer(hub());
    ahmad = await uuidOf(hub(), 'customers', customer);
    c2 = await sim.join('Counter 2');
    c3 = await sim.join('Counter 3');
    await settle();
  });
  tearDown(() => sim.close());

  group('corrections anywhere', () {
    test('Counter 2 voids Counter 3\'s invoice: with the main device\'s '
        'yes, asked for over the connection — then it is voided once, '
        'everywhere', () async {
      final sale = await sell(c3);
      await settle();
      final here = await idOn(c2, 'invoices', sale);
      final corrections = fix(c2);

      expect(await corrections.needsClaim(here), sale);
      // No connection: said before anything is asked or typed.
      expect(await corrections.clientRefusal(here), HubOnlyReason.needsHub);
      await expectLater(
        corrections.voidInvoice(here, reason: 'x'),
        refusedWith(HubOnlyReason.needsHub),
      );
      expect((await rowOf(c2, 'invoices', sale))!['voided_at'], isNull);
      expect(await SyncOutbox(c2.db).isEmpty, isTrue);

      expect(await claim(c2, sale), containsPair('ok', 1));
      expect(await holder(sale), await no(c2));
      expect(await corrections.clientRefusal(here), isNull);
      // With the yes it is the device's to void, connected or not.
      await corrections.voidInvoice(here, reason: 'wrong goods');
      expect(
        await CorrectionClaims.holds(c2.db, CorrectionClaims.invoice, sale),
        isFalse,
        reason: 'the claim has done its work: a second correction asks again',
      );
      await settle();
      expect(await holder(sale), isNull);
      for (final device in [sim.hub, c2, c3]) {
        final row = (await rowOf(device, 'invoices', sale))!;
        expect(row['voided_at'], isNotNull, reason: device.name);
        expect(row['void_reason'], 'wrong goods', reason: device.name);
        expect(await notes(device.db, 'INVOICE_VOID'), hasLength(1),
            reason: device.name);
      }
      // Nothing of it is left in the device's hand.
      expect(await CorrectionClaims.held(c2.db), isEmpty);
      // Voided: nobody is asked twice.
      final late = await claim(c3, sale);
      expect(late, containsPair('ok', 0));
      expect(late, containsPair('why', 'done'));
    });

    test('…a sale on credit: ONE reversal of its debt, and the customer '
        'owes the same on every device', () async {
      final sale = await sell(c3, credit: true);
      final other = await sell(c3, credit: true, kilos: 1);
      await settle();
      for (final device in [sim.hub, c2, c3]) {
        expect(await balance(device), 3000, reason: device.name);
      }
      expect(await claim(c2, sale), containsPair('ok', 1));
      await fix(c2).voidInvoice(
        await idOn(c2, 'invoices', sale),
        reason: 'wrong customer',
      );
      expect(await balance(c2), 1000);
      await settle();
      for (final device in [sim.hub, c2, c3]) {
        expect(await balance(device), 1000, reason: device.name);
        expect(
          await device.db
              .query('debt_transactions', where: 'reverses_id IS NOT NULL'),
          hasLength(1),
          reason: device.name,
        );
        expect((await rowOf(device, 'invoices', other))!['voided_at'], isNull);
      }
      expect(await notes(hub(), 'SYNC_DROPPED'), isEmpty);
    });

    test('Counter 2 returns part of the main device\'s invoice: the return '
        'is Counter 2\'s paper, and the claim ends when it arrives',
        () async {
      final sale = await sell(sim.hub, credit: true, kilos: 3);
      await settle();
      final corrections = fix(c2);
      final here = await idOn(c2, 'invoices', sale);
      await expectLater(
        () async => corrections.saveReturn(await returnOf(c2, sale)),
        refusedWith(HubOnlyReason.needsHub),
      );
      expect(await c2.db.query('invoice_returns'), isEmpty);

      expect(await claim(c2, sale), containsPair('ok', 1));
      final saved = await corrections.saveReturn(
        await returnOf(c2, sale, method: RefundMethod.debt),
      );
      expect(saved.returnNo ~/ SyncSchema.numberSpan, await no(c2));
      expect(
        await CorrectionClaims.holds(c2.db, CorrectionClaims.invoice, sale),
        isFalse,
      );
      await settle();
      expect(await holder(sale), isNull);
      for (final device in [sim.hub, c2, c3]) {
        expect(await device.db.query('invoice_returns'), hasLength(1),
            reason: device.name);
        expect(await balance(device), 2000, reason: device.name);
      }
      // What is left of it is anybody's again — with a new yes.
      expect(await corrections.clientRefusal(here), HubOnlyReason.needsHub);
      expect(await claim(c3, sale), containsPair('ok', 1));
      await fix(c3).saveReturn(
        await returnOf(c3, sale, qty: 2000, method: RefundMethod.debt),
      );
      await settle();
      for (final device in [sim.hub, c2, c3]) {
        expect(await device.db.query('invoice_returns'), hasLength(2),
            reason: device.name);
        expect(await balance(device), 0, reason: device.name);
      }
      expect(await CorrectionClaims.held(c2.db), isEmpty);
      expect(await CorrectionClaims.held(c3.db), isEmpty);
    });

    test('the main device voids a counter\'s invoice — and leaves it alone '
        'while a counter is at it', () async {
      final sale = await sell(c2);
      final other = await sell(c2);
      await settle();
      final main = fix(sim.hub);
      final onHub = await idOn(sim.hub, 'invoices', sale);
      expect(await main.needsClaim(onHub), isNull);
      expect(await main.clientRefusal(onHub), isNull);
      await main.voidInvoice(onHub, reason: 'the owner says so');
      await settle();
      for (final device in [sim.hub, c2, c3]) {
        expect((await rowOf(device, 'invoices', sale))!['voided_at'],
            isNotNull, reason: device.name);
      }

      // Counter 3 is at the other one.
      expect(await claim(c3, other), containsPair('ok', 1));
      final otherOnHub = await idOn(sim.hub, 'invoices', other);
      expect(await main.clientRefusal(otherOnHub),
          HubOnlyReason.beingCorrected);
      await expectLater(
        main.voidInvoice(otherOnHub, reason: 'and me'),
        refusedWith(HubOnlyReason.beingCorrected),
      );
      await expectLater(
        () async => main.saveReturn(await returnOf(sim.hub, other)),
        refusedWith(HubOnlyReason.beingCorrected),
      );
      expect((await rowOf(sim.hub, 'invoices', other))!['voided_at'], isNull);
      expect(await hub().query('invoice_returns'), isEmpty);

      await fix(c3).saveReturn(await returnOf(c3, other));
      await settle();
      // The return has arrived: the main device may go on with the rest.
      expect(await main.clientRefusal(otherOnHub), isNull);
      await main.saveReturn(await returnOf(sim.hub, other));
      await settle();
      for (final device in [sim.hub, c2, c3]) {
        expect(await device.db.query('invoice_returns'), hasLength(2),
            reason: device.name);
      }
    });

    test('two devices at the same invoice: the second is told who is at '
        'it', () async {
      final sale = await sell(sim.hub);
      await settle();
      expect(await claim(c2, sale), containsPair('ok', 1));

      final second = await claim(c3, sale);
      expect(second, containsPair('ok', 0));
      expect(second, containsPair('why', 'held'));
      expect(second, containsPair('by', 'Counter 2'));
      final onThree = await idOn(c3, 'invoices', sale);
      await expectLater(
        fix(c3).voidInvoice(onThree, reason: 'me too'),
        refusedWith(HubOnlyReason.needsHub),
      );
      await expectLater(
        () async => fix(c3).saveReturn(await returnOf(c3, sale)),
        refusedWith(HubOnlyReason.needsHub),
      );
      // Asking again changes nothing for the one who holds it.
      expect(await claim(c2, sale), containsPair('ok', 1));

      await fix(c2)
          .voidInvoice(await idOn(c2, 'invoices', sale), reason: 'wrong');
      await settle();
      expect(await claim(c3, sale), containsPair('why', 'done'));
      for (final device in [sim.hub, c2, c3]) {
        expect(await notes(device.db, 'INVOICE_VOID'), hasLength(1),
            reason: device.name);
      }
    });

    test('an invoice that is not there any more: nothing to correct',
        () async {
      final answer = await claim(c2, '00112233445566778899aabbccddeeff');
      expect(answer, containsPair('ok', 0));
      expect(answer, containsPair('why', 'gone'));
    });

    test('THE ANSWER TO AN UPLOAD IS LOST: the main device has the invoice, '
        'its maker still thinks it its own and may void it offline — so '
        'until the maker has been heard from, nobody else is given it',
        () async {
      final sale = await sell(c2, credit: true);
      // It arrives; Counter 2 never hears that it did.
      await sim.deliver(c2, await sim.nextBatch(c2));
      final mine = await idOn(c2, 'invoices', sale);
      expect(await fix(c2).needsClaim(mine), isNull,
          reason: 'its own, as far as it knows');
      expect((await sim.sync(c3)).caughtUp, isTrue);

      final refused = await claim(c3, sale);
      expect(refused, containsPair('ok', 0));
      expect(refused, containsPair('why', 'held'));
      expect(refused, containsPair('by', 'Counter 2'));
      final onHub = await idOn(sim.hub, 'invoices', sale);
      expect(await fix(sim.hub).clientRefusal(onHub),
          HubOnlyReason.beingCorrected);
      await expectLater(
        fix(sim.hub).voidInvoice(onHub, reason: 'x'),
        refusedWith(HubOnlyReason.beingCorrected),
      );

      // Counter 2 does void it, offline, without asking anybody.
      await fix(c2).voidInvoice(mine, reason: 'typed twice');
      await settle();
      expect(await claim(c3, sale), containsPair('why', 'done'));
      for (final device in [sim.hub, c2, c3]) {
        expect(await balance(device), 0, reason: device.name);
        expect(
          await device.db
              .query('debt_transactions', where: 'reverses_id IS NOT NULL'),
          hasLength(1),
          reason: device.name,
        );
      }
      expect(await notes(hub(), 'SYNC_DROPPED'), isEmpty);
    });

    test('…and once the maker has been heard from, the invoice is '
        'anybody\'s to correct — with the main device\'s yes', () async {
      final sale = await sell(c2);
      await sim.deliver(c2, await sim.nextBatch(c2));
      expect((await sim.sync(c3)).caughtUp, isTrue);
      expect(await claim(c3, sale), containsPair('why', 'held'));

      expect((await sim.sync(c2)).caughtUp, isTrue);
      final mine = await idOn(c2, 'invoices', sale);
      expect(await fix(c2).needsClaim(mine), sale,
          reason: 'now it knows the main device has it');
      expect(
        await fix(sim.hub).clientRefusal(await idOn(sim.hub, 'invoices', sale)),
        isNull,
      );
      expect(await claim(c3, sale), containsPair('ok', 1));
      // Its own maker is told who is at it, like anybody else.
      expect(await claim(c2, sale), containsPair('by', 'Counter 3'));
      await expectLater(
        fix(c2).voidInvoice(mine, reason: 'mine'),
        refusedWith(HubOnlyReason.needsHub),
      );
      await fix(c3)
          .voidInvoice(await idOn(c3, 'invoices', sale), reason: 'wrong');
      await settle();
      for (final device in [sim.hub, c2, c3]) {
        expect((await rowOf(device, 'invoices', sale))!['voided_at'],
            isNotNull, reason: device.name);
      }
    });

    test('the cashier stops half-way: the invoice is free again', () async {
      final sale = await sell(sim.hub);
      await settle();
      expect(await claim(c2, sale), containsPair('ok', 1));
      await letGo(c2, sale);
      expect(await holder(sale), isNull);
      expect(
        await CorrectionClaims.holds(c2.db, CorrectionClaims.invoice, sale),
        isFalse,
      );
      await expectLater(
        fix(c2).voidInvoice(await idOn(c2, 'invoices', sale), reason: 'x'),
        refusedWith(HubOnlyReason.needsHub),
      );
      expect(await claim(c3, sale), containsPair('ok', 1));
      await fix(c3)
          .voidInvoice(await idOn(c3, 'invoices', sale), reason: 'wrong');
      await settle();
    });

    test('a claim never outlives its device: the app is killed with the '
        'dialog open, the "let go" is lost, the device is removed — never '
        'a clock', () async {
      final sale = await sell(sim.hub);
      final other = await sell(c3);
      await settle();
      expect(await claim(c2, sale), containsPair('ok', 1));
      // The app dies with the dialog open: at its next start it holds
      // nothing, and says so in its next greeting.
      await c2.restart();
      expect(await CorrectionClaims.held(c2.db), isEmpty);
      expect(await holder(sale), await no(c2),
          reason: 'until the device has been heard from');
      expect((await sim.sync(c2)).caughtUp, isTrue);
      expect(await holder(sale), isNull);

      // "Let go" that never arrives: the next greeting says it.
      expect(await claim(c2, other), containsPair('ok', 1));
      await CorrectionClaims.done(c2.db, CorrectionClaims.invoice, other);
      expect((await sim.sync(c2)).caughtUp, isTrue);
      expect(await holder(other), isNull);

      // A claim that is held through a greeting stays held.
      expect(await claim(c2, sale), containsPair('ok', 1));
      expect((await sim.sync(c2)).caughtUp, isTrue);
      expect(await holder(sale), await no(c2));
      expect(await claim(c3, sale), containsPair('why', 'held'));

      // A device that is removed with a claim in its hand.
      expect(await DeviceRepository(hub()).revoke(await no(c2)), isTrue);
      expect(await holder(sale), isNull);
      expect(
        await fix(sim.hub).clientRefusal(await idOn(sim.hub, 'invoices', sale)),
        isNull,
      );
      expect(await claim(c3, sale), containsPair('ok', 1));
    });

    test('A VOID THAT IS MADE AND NOT YET SENT keeps the invoice: the app '
        'is restarted, a connection dies right after the greeting — nobody '
        'else is given it until the void has arrived', () async {
      final sale = await sell(c3, credit: true);
      await settle();
      expect(await claim(c2, sale), containsPair('ok', 1));
      await fix(c2)
          .voidInvoice(await idOn(c2, 'invoices', sale), reason: 'wrong');
      await c2.restart();
      expect(await CorrectionClaims.held(c2.db), ['inv:$sale'],
          reason: 'the correction is still in its hand');
      // The greeting gets through, the upload does not.
      final cut = await sim.sync(c2, cutClientAfter: 1);
      expect(cut.caughtUp, isFalse);
      expect(await SyncOutbox(c2.db).isEmpty, isFalse);
      expect((await rowOf(sim.hub, 'invoices', sale))!['voided_at'], isNull);

      expect(await holder(sale), await no(c2));
      expect(await claim(c3, sale), containsPair('why', 'held'));
      expect(
        await fix(sim.hub).clientRefusal(await idOn(sim.hub, 'invoices', sale)),
        HubOnlyReason.beingCorrected,
      );

      await settle();
      expect(await holder(sale), isNull);
      expect(await CorrectionClaims.held(c2.db), isEmpty);
      for (final device in [sim.hub, c2, c3]) {
        expect(await balance(device), 0, reason: device.name);
        expect(await notes(device.db, 'INVOICE_VOID'), hasLength(1),
            reason: device.name);
      }
    });

    test('THE SALE\'S OWN DEBT ENTRY can be cancelled from the ledger too: '
        'whoever is at the entry keeps everybody else off the invoice, and '
        'whoever is at the invoice keeps everybody else off the entry',
        () async {
      final sale = await sell(sim.hub, credit: true);
      final second = await sell(sim.hub, credit: true, kilos: 1);
      await settle();
      Future<String> entryOf(String invoice) async => SyncSchema.uuidText(
            (await hub().query(
              'debt_transactions',
              where: "invoice_id = ? AND type = 'DEBT'",
              whereArgs: [await idOn(sim.hub, 'invoices', invoice)],
            ))
                .single['uuid'],
          );
      final entry = await entryOf(sale);
      final entryOnHub = await idOn(sim.hub, 'debt_transactions', entry);

      // Counter 2 is cancelling the entry in the ledger.
      expect(await claim(c2, entry, CorrectionClaims.debt),
          containsPair('ok', 1));
      final refused = await claim(c3, sale);
      expect(refused, containsPair('why', 'held'));
      expect(refused, containsPair('by', 'Counter 2'));
      expect(
        await fix(sim.hub).clientRefusal(await idOn(sim.hub, 'invoices', sale)),
        HubOnlyReason.beingCorrected,
      );
      // (The same device may have both.)
      expect(await claim(c2, sale), containsPair('ok', 1));
      await DebtRepository(c2.db).reverse(
        await idOn(c2, 'debt_transactions', entry),
        reason: 'not his',
      );
      await fix(c2)
          .voidInvoice(await idOn(c2, 'invoices', sale), reason: 'not his');
      await settle();

      // Counter 3 is voiding the other invoice.
      final entry2 = await entryOf(second);
      expect(await claim(c3, second), containsPair('ok', 1));
      final refused2 = await claim(c2, entry2, CorrectionClaims.debt);
      expect(refused2, containsPair('why', 'held'));
      expect(refused2, containsPair('by', 'Counter 3'));
      final entry2OnHub = await idOn(sim.hub, 'debt_transactions', entry2);
      expect(await DebtRepository(hub()).clientRefusal(entry2OnHub),
          HubOnlyReason.beingCorrected);
      await expectLater(
        DebtRepository(hub()).reverse(entry2OnHub, reason: 'x'),
        refusedWith(HubOnlyReason.beingCorrected),
      );
      await fix(c3)
          .voidInvoice(await idOn(c3, 'invoices', second), reason: 'wrong');
      await settle();

      for (final device in [sim.hub, c2, c3]) {
        expect(await balance(device), 0, reason: device.name);
        expect(
          await device.db
              .query('debt_transactions', where: 'reverses_id IS NOT NULL'),
          hasLength(2),
          reason: device.name,
        );
      }
      expect(await notes(hub(), 'SYNC_DROPPED'), isEmpty);
      expect(entryOnHub, isPositive);
    });

    test('IF TWO VOIDS OF ONE INVOICE EVER MEET all the same: one voided '
        'invoice everywhere, one reversal that stands, every balance '
        'agrees and nothing waits', () async {
      final sale = await sell(sim.hub, credit: true);
      await settle();
      // Behind the rules' back: both believe they may.
      await CorrectionClaims.take(c2.db, CorrectionClaims.invoice, sale);
      await CorrectionClaims.take(c3.db, CorrectionClaims.invoice, sale);
      await fix(c2)
          .voidInvoice(await idOn(c2, 'invoices', sale), reason: 'mine');
      await fix(c3)
          .voidInvoice(await idOn(c3, 'invoices', sale), reason: 'no, mine');

      expect((await sim.sync(c3)).caughtUp, isTrue);
      for (var round = 0; round < 3; round++) {
        final second = await sim.sync(c2);
        expect(second.caughtUp, isTrue);
        expect(second.stuck, isEmpty, reason: 'never left waiting');
        expect((await sim.sync(c3)).stuck, isEmpty);
      }
      expect(await SyncOutbox(c2.db).isEmpty, isTrue);
      expect(await SyncOutbox(c3.db).isEmpty, isTrue);
      expect(await SyncReceiver.waitingCount(hub(), await no(c2)), 0);
      final standing = (await rowOf(sim.hub, 'invoices', sale))!;
      expect(standing['voided_at'], isNotNull);
      for (final device in [sim.hub, c2, c3]) {
        final row = (await rowOf(device, 'invoices', sale))!;
        expect(row['voided_at'], standing['voided_at'], reason: device.name);
        expect(row['void_reason'], standing['void_reason'],
            reason: device.name);
        expect(
          await device.db
              .query('debt_transactions', where: 'reverses_id IS NOT NULL'),
          hasLength(1),
          reason: device.name,
        );
        expect(await balance(device), 0, reason: device.name);
      }
      expect(await holder(sale), isNull);
    });

    test('a void in the hand of a device that is removed: the main device '
        'is free to void the invoice itself, and what the removed device '
        'hands in afterwards does not clash with it', () async {
      final sale = await sell(c2, credit: true);
      // The main device has it; Counter 2 does not know, and voids it
      // offline as its own.
      await sim.deliver(c2, await sim.nextBatch(c2));
      await fix(c2)
          .voidInvoice(await idOn(c2, 'invoices', sale), reason: 'mine');
      final onHub = await idOn(sim.hub, 'invoices', sale);
      expect(await fix(sim.hub).clientRefusal(onHub),
          HubOnlyReason.beingCorrected);

      expect(await DeviceRepository(hub()).revoke(await no(c2)), isTrue);
      expect(await fix(sim.hub).clientRefusal(onHub), isNull);
      await fix(sim.hub).voidInvoice(onHub, reason: 'the owner');

      // Its last connection: it hands in what it had.
      final last = await sim.sync(c2);
      expect(last.refused, SyncRefusal.revoked);
      expect(last.handedIn, isTrue);
      expect(await SyncReceiver.waitingCount(hub(), await no(c2)), 0);
      await settle([c3]);
      for (final device in [sim.hub, c3]) {
        final row = (await rowOf(device, 'invoices', sale))!;
        expect(row['voided_at'], isNotNull, reason: device.name);
        expect(
          await device.db
              .query('debt_transactions', where: 'reverses_id IS NOT NULL'),
          hasLength(1),
          reason: device.name,
        );
        expect(await balance(device), 0, reason: device.name);
      }
    });

    test('A SECOND VOID HANDED IN: a counter voids with the yes, is removed '
        'before the void goes up, another counter voids the same invoice — '
        'the removed one hands its void in afterwards: one voided invoice, '
        'one reversal, nothing waits', () async {
      final sale = await sell(sim.hub, credit: true);
      final other = await sell(sim.hub, credit: true, kilos: 1);
      await settle();
      expect(await claim(c2, sale), containsPair('ok', 1));
      await fix(c2)
          .voidInvoice(await idOn(c2, 'invoices', sale), reason: 'mine');
      expect(await CorrectionClaims.held(c2.db), ['inv:$sale']);

      expect(await DeviceRepository(hub()).revoke(await no(c2)), isTrue);
      expect(await holder(sale), isNull);
      expect(await claim(c3, sale), containsPair('ok', 1));
      await fix(c3)
          .voidInvoice(await idOn(c3, 'invoices', sale), reason: 'no, mine');
      await settle([c3]);
      final voided = (await rowOf(sim.hub, 'invoices', sale))!;
      expect(voided['voided_at'], isNotNull);

      final last = await sim.sync(c2);
      expect(last.refused, SyncRefusal.revoked);
      expect(last.handedIn, isTrue);
      expect(await SyncReceiver.waitingCount(hub(), await no(c2)), 0);
      await settle([c3]);
      for (final device in [sim.hub, c3]) {
        final row = (await rowOf(device, 'invoices', sale))!;
        expect(row['voided_at'], isNotNull, reason: device.name);
        expect(
          await device.db
              .query('debt_transactions', where: 'reverses_id IS NOT NULL'),
          hasLength(1),
          reason: '${device.name}: the entry is reversed once',
        );
        expect(await balance(device), 1000, reason: device.name);
        expect((await rowOf(device, 'invoices', other))!['voided_at'], isNull);
      }
      // The second reversal is the one that is not kept, and it says so.
      final dropped = await notes(hub(), 'SYNC_DROPPED');
      expect(dropped, hasLength(1));
      expect(dropped.single['details'],
          containsPair('parent', 'debt_transactions'));
    });

    test('a RENEWAL is voided on a counter, with the yes: the account\'s '
        'dates go back on every device', () async {
      await insertProduct(hub(), name: 'ADSL 4 Mbps', kind: 'SERVICE');
      final now = DateTime.now();
      final last = now.subtract(const Duration(days: 40));
      final due = now.subtract(const Duration(days: 10));
      final owner = await kit.newCustomer(hub(), 'Samir');
      final account = await kit.uuidOf(
        hub(),
        'customer_accounts',
        await kit.newAccount(hub(), owner, lastRenewalAt: last, nextDueAt: due),
      );
      final renewal = await kit.sellTo(
        hub(),
        accountUuid: account,
        at: now.subtract(const Duration(hours: 1)),
      );
      final sale = await uuidOf(hub(), 'invoices', renewal.id!);
      await settle();
      final renewed = await kit.rowByUuid(c2.db, 'customer_accounts', account);
      expect(renewed!['next_due_at'], isNot(due.toUtc().millisecondsSinceEpoch));

      final here = await idOn(c2, 'invoices', sale);
      expect(await fix(c2).clientRefusal(here), HubOnlyReason.needsHub);
      expect(await claim(c2, sale), containsPair('ok', 1));
      await fix(c2).voidInvoice(here, reason: 'paid twice');
      await settle();
      for (final device in [sim.hub, c2, c3]) {
        final row =
            (await kit.rowByUuid(device.db, 'customer_accounts', account))!;
        expect(row['last_renewal_at'], last.toUtc().millisecondsSinceEpoch,
            reason: device.name);
        expect(row['next_due_at'], due.toUtc().millisecondsSinceEpoch,
            reason: device.name);
      }
      expect(await holder(sale), isNull);
    });
  });

  group('a card sale corrected on a counter', () {
    late String card;

    Future<Map<String, int>> census() => cards.census(card);

    /// The code rows of the invoice [uuid] as the main device holds them.
    Future<List<Map<String, Object?>>> codesOf(List<String> sold) async {
      final out = <Map<String, Object?>>[];
      for (final row in await hub().query('voucher_codes')) {
        final plain =
            await sim.hub.cipher.decrypt(row['code_cipher']! as List<int>);
        if (sold.contains(plain)) out.add(row);
      }
      return out;
    }

    Future<void> laws() async {
      cards.expectNeverTwice();
      await cards.expectOneOwner([sim.hub, c2, c3]);
    }

    setUp(() async {
      card = await cards.product('Card 5000');
      await cards.load(card, 40);
      await settle();
      expect(await census(), {
        'pool': 20,
        'device:${await no(c2)}': 10,
        'device:${await no(c3)}': 10,
      });
    });

    test('voided on its seller before the main device ever saw the sale: '
        'the card is back in the seller\'s own block, sellable there and '
        'nowhere else', () async {
      final sold = await cards.sell(c2, card);
      final sale = await lastInvoice(c2);
      final here = await idOn(c2, 'invoices', sale);
      expect(await fix(c2).needsClaim(here), isNull);
      expect(await fix(c2).clientRefusal(here), isNull);
      await fix(c2).voidInvoice(
        here,
        reason: 'wrong card',
        codes: CodeDisposal.returnToStock,
      );
      cards.cameBack(sold);
      expect(await cards.sellable(c2), contains(sold.single));
      expect(await cards.canSell(c2, card), 10);
      await laws();
      await settle();
      expect(await census(), {
        'pool': 20,
        'device:${await no(c2)}': 10,
        'device:${await no(c3)}': 10,
      });
      expect(await cards.sellable(c3), isNot(contains(sold.single)));
      expect(await cards.sellable(sim.hub), isNot(contains(sold.single)));
      await laws();
      // And it is sold again, offline, like any other card of the block.
      final again = await cards.sell(c2, card, qty: 10);
      expect(again, contains(sold.single));
      await settle();
      await laws();
      expect(await cards.soldOnTheBooks(), again.toSet());
    });

    test('voided on its seller after the main device has the sale: asked '
        'for, then the card is back in the seller\'s block', () async {
      final sold = await cards.sell(c2, card, qty: 2);
      final sale = await lastInvoice(c2);
      await settle();
      expect((await census())['sold'], 2);
      final here = await idOn(c2, 'invoices', sale);
      expect(await fix(c2).needsClaim(here), sale);
      await expectLater(
        fix(c2).voidInvoice(here,
            reason: 'x', codes: CodeDisposal.returnToStock),
        refusedWith(HubOnlyReason.needsHub),
      );
      expect(await claim(c2, sale), containsPair('ok', 1));
      await fix(c2).voidInvoice(
        here,
        reason: 'wrong cards',
        codes: CodeDisposal.returnToStock,
      );
      cards.cameBack(sold);
      expect(await cards.sellable(c2), containsAll(sold));
      await laws();
      await settle();
      expect(await census(), {
        'pool': 20,
        'device:${await no(c2)}': 10,
        'device:${await no(c3)}': 10,
      });
      for (final device in [sim.hub, c3]) {
        final mine = await cards.sellable(device);
        expect(mine.intersection(sold.toSet()), isEmpty, reason: device.name);
      }
      await laws();
      expect(await cards.sell(c2, card, qty: 10), containsAll(sold));
      await settle();
      await laws();
    });

    test('returned on its seller as USED: the card is never sold again, '
        'anywhere', () async {
      final sold = await cards.sell(c2, card, qty: 2);
      final sale = await lastInvoice(c2);
      await settle();
      expect(await claim(c2, sale), containsPair('ok', 1));
      await fix(c2).saveReturn(
        await returnOf(c2, sale, codes: CodeDisposal.voidCode),
      );
      await laws();
      await settle();
      final books = await census();
      expect(books['void'], 1);
      expect(books['sold'], 1);
      for (final device in [sim.hub, c2, c3]) {
        final mine = await cards.sellable(device);
        expect(mine.intersection(sold.toSet()), isEmpty, reason: device.name);
      }
      await laws();
    });

    test('voided on ANOTHER counter, back into stock: the card goes into '
        'the main device\'s stock — as when the main device itself voids '
        'a counter\'s card sale — and no counter can sell it meanwhile',
        () async {
      final sold = await cards.sell(c2, card);
      final sale = await lastInvoice(c2);
      await settle();
      expect(await claim(c3, sale), containsPair('ok', 1));
      await fix(c3).voidInvoice(
        await idOn(c3, 'invoices', sale),
        reason: 'wrong card',
        codes: CodeDisposal.returnToStock,
      );
      cards.cameBack(sold);
      // Not sent yet: nobody can sell it.
      for (final device in [sim.hub, c2, c3]) {
        expect(await cards.sellable(device), isNot(contains(sold.single)),
            reason: device.name);
      }
      await laws();
      await settle();
      expect(await census(), {
        'pool': 21,
        'device:${await no(c2)}': 9,
        'device:${await no(c3)}': 10,
      });
      expect(await cards.sellable(sim.hub), contains(sold.single));
      expect(await cards.sellable(c2), isNot(contains(sold.single)));
      expect(await cards.sellable(c3), isNot(contains(sold.single)));
      await laws();
      expect(await notes(hub(), 'CODE_SOLD_TWICE'), isEmpty);

      // The same, done on the main device: the one behaviour.
      final more = await cards.sell(c2, card);
      final next = await lastInvoice(c2);
      await settle();
      await fix(sim.hub).voidInvoice(
        await idOn(sim.hub, 'invoices', next),
        reason: 'wrong card',
        codes: CodeDisposal.returnToStock,
      );
      cards.cameBack(more);
      await settle();
      expect((await census())['pool'], 22);
      expect(await cards.sellable(sim.hub), containsAll([...sold, ...more]));
      await laws();
    });

    test('returned on another counter as used, and the main device\'s own '
        'card sale voided on a counter', () async {
      final sold = await cards.sell(c2, card);
      final sale = await lastInvoice(c2);
      final mains = await cards.sell(sim.hub, card);
      final mainSale = await lastInvoice(sim.hub);
      await settle();

      expect(await claim(c3, sale), containsPair('ok', 1));
      await fix(c3).saveReturn(
        await returnOf(c3, sale, codes: CodeDisposal.voidCode),
      );
      expect(await claim(c3, mainSale), containsPair('ok', 1));
      await fix(c3).voidInvoice(
        await idOn(c3, 'invoices', mainSale),
        reason: 'wrong card',
        codes: CodeDisposal.returnToStock,
      );
      cards.cameBack(mains);
      await laws();
      await settle();
      final books = await census();
      expect(books['void'], 1);
      expect(books['sold'], isNull);
      expect(books['pool'], 20);
      expect((await codesOf(sold)).single['status'], 'VOID');
      expect(await cards.sellable(sim.hub), contains(mains.single));
      for (final device in [sim.hub, c2, c3]) {
        expect(await cards.sellable(device), isNot(contains(sold.single)),
            reason: device.name);
      }
      await laws();
    });

    test('whatever order the rows arrive in: the code a little before its '
        'invoice, through cut connections, with the claim gone meanwhile '
        '— the same end', () async {
      final sold = await cards.sell(c2, card, qty: 2);
      final sale = await lastInvoice(c2);
      await settle();
      expect(await claim(c3, sale), containsPair('ok', 1));
      await fix(c3).voidInvoice(
        await idOn(c3, 'invoices', sale),
        reason: 'wrong cards',
        codes: CodeDisposal.returnToStock,
      );
      cards.cameBack(sold);
      // The main device no longer knows of the claim (as after the holder
      // was taken out and put back), and the rows come one at a time.
      await CorrectionClaims.done(hub(), CorrectionClaims.invoice, sale);
      c3.pushLimit = 1;
      await settleShop(sim, [c2, c3], cuts: true);
      expect(await census(), {
        'pool': 22,
        'device:${await no(c2)}': 8,
        'device:${await no(c3)}': 10,
      });
      expect((await rowOf(sim.hub, 'invoices', sale))!['voided_at'], isNotNull);
      await laws();
    });

    test('a code taken out of a sale by a device that did NOT correct the '
        'sale is not taken: the main device\'s row stands and goes back',
        () async {
      final sold = await cards.sell(c2, card);
      await settle();
      final row = (await codesOf(sold)).single;
      final uuid = SyncSchema.uuidText(row['uuid']);
      // Behind the rules' back, on Counter 3.
      final onThree = await idOn(c3, 'voucher_codes', uuid);
      await c3.db.transaction(
        (txn) => VoucherRepository.changeStatusIn(
          txn,
          cipher: null,
          codeId: onThree,
          to: VoucherStatus.available,
          action: AuditAction.codeRestore,
          reason: 'x',
          at: DateTime.now(),
        ),
      );
      await laws();
      await settle();
      expect((await census())['sold'], 1);
      for (final device in [sim.hub, c2, c3]) {
        final mine = (await rowOf(device, 'voucher_codes', uuid))!;
        expect(mine['status'], 'SOLD', reason: device.name);
        expect(mine['reserved_device_id'], '${await no(c2)}',
            reason: device.name);
      }
      await laws();
    });

    test('a counter still cannot void, restock or expire codes from the '
        'stock screens — only inside a correction', () async {
      final sold = await cards.sell(c2, card);
      await settle();
      final uuid = SyncSchema.uuidText((await codesOf(sold)).single['uuid']);
      final vouchers = VoucherRepository(c2.db, c2.cipher);
      final id = await idOn(c2, 'voucher_codes', uuid);
      await expectLater(
        vouchers.returnToStock(id, reason: 'x'),
        refusedWith(HubOnlyReason.cardStock),
      );
      await expectLater(
        vouchers.voidCode(id, reason: 'x'),
        refusedWith(HubOnlyReason.cardStock),
      );
      expect((await rowOf(c2, 'voucher_codes', uuid))!['status'], 'SOLD');
    });

    test('a correction in the hand of a device that is removed: what it '
        'hands in takes the card out of the sale all the same', () async {
      final sold = await cards.sell(c2, card);
      final sale = await lastInvoice(c2);
      await settle();
      expect(await claim(c3, sale), containsPair('ok', 1));
      await fix(c3).voidInvoice(
        await idOn(c3, 'invoices', sale),
        reason: 'wrong card',
        codes: CodeDisposal.returnToStock,
      );
      cards.cameBack(sold);
      expect(await DeviceRepository(hub()).revoke(await no(c3)), isTrue);
      expect(await holder(sale), isNull);

      final last = await sim.sync(c3);
      expect(last.refused, SyncRefusal.revoked);
      expect(last.handedIn, isTrue);
      expect(await SyncReceiver.waitingCount(hub(), await no(c3)), 0);
      await settle([c2]);
      expect((await rowOf(sim.hub, 'invoices', sale))!['voided_at'], isNotNull);
      expect((await census())['sold'], isNull);
      expect(await cards.sellable(sim.hub), contains(sold.single));
      cards.expectNeverTwice();
      await cards.expectOneOwner([sim.hub, c2]);
    });

    test('THE MAIN DEVICE DELETES THE INVOICE while a counter\'s return of '
        'one of its cards is on the way (lease chaos seed 2057): the card '
        'ends the same on every device', () async {
      final sold = await cards.sell(c2, card, qty: 2);
      final sale = await lastInvoice(c2);
      await settle();
      await fix(sim.hub).saveReturn(
        await returnOf(sim.hub, sale, codes: CodeDisposal.returnToStock),
      );
      final shelf = await cards.sellable(sim.hub);
      cards.cameBack([for (final one in sold) if (shelf.contains(one)) one]);
      expect(await claim(c2, sale), containsPair('ok', 1));
      await fix(c2).saveReturn(
        await returnOf(c2, sale, codes: CodeDisposal.voidCode),
      );
      await hub().delete(
        'invoices',
        where: 'uuid = ?',
        whereArgs: [SyncSchema.uuidFromText(sale)],
      );
      await settle();
      expect(await SyncReceiver.waitingCount(hub(), await no(c2)), 0,
          reason: 'nothing of the correction is left waiting');
      final books = await census();
      expect(books['void'], 1, reason: 'the card taken back as used');
      expect(books['sold'], isNull);
      cards.expectNeverTwice();
      await cards.expectOneOwner([sim.hub, c2, c3]);
    });

    test('THE MAIN DEVICE DELETES THE INVOICE while another counter\'s void '
        'of it is on the way (lease chaos seed 2010): the card is back on '
        'the main device\'s shelf, the same on every device', () async {
      final sold = await cards.sell(c3, card);
      final sale = await lastInvoice(c3);
      await settle();
      expect(await claim(c2, sale), containsPair('ok', 1));
      await fix(c2).voidInvoice(
        await idOn(c2, 'invoices', sale),
        reason: 'wrong card',
        codes: CodeDisposal.returnToStock,
      );
      cards.cameBack(sold);
      await hub().delete(
        'invoices',
        where: 'uuid = ?',
        whereArgs: [SyncSchema.uuidFromText(sale)],
      );
      // The rows one at a time, through cut connections.
      c2.pushLimit = 1;
      await settleShop(sim, [c2, c3], cuts: true);
      expect(await SyncReceiver.waitingCount(hub(), await no(c2)), 0);
      final books = await census();
      expect(books['sold'], isNull, reason: 'nobody holds the card now');
      expect(await cards.sellable(sim.hub), contains(sold.single));
      for (final device in [c2, c3]) {
        expect(await cards.sellable(device), isNot(contains(sold.single)),
            reason: device.name);
      }
      cards.expectNeverTwice();
      await cards.expectOneOwner([sim.hub, c2, c3]);
    });

    test('…but a card taken out of a sale whose invoice is gone here, by a '
        'device that was not correcting it, is not taken: the main device\'s '
        'row stands and goes back', () async {
      final sold = await cards.sell(c3, card);
      final sale = await lastInvoice(c3);
      await settle();
      final uuid = SyncSchema.uuidText((await codesOf(sold)).single['uuid']);
      await hub().delete(
        'invoices',
        where: 'uuid = ?',
        whereArgs: [SyncSchema.uuidFromText(sale)],
      );
      final onTwo = await idOn(c2, 'voucher_codes', uuid);
      await c2.db.transaction(
        (txn) => VoucherRepository.changeStatusIn(
          txn,
          cipher: null,
          codeId: onTwo,
          to: VoucherStatus.available,
          action: AuditAction.codeRestore,
          reason: 'x',
          at: DateTime.now(),
        ),
      );
      await settle();
      for (final device in [sim.hub, c2, c3]) {
        final row = (await rowOf(device, 'voucher_codes', uuid))!;
        expect(row['status'], 'SOLD', reason: device.name);
        expect(row['reserved_device_id'], '${await no(c3)}',
            reason: device.name);
      }
      cards.expectNeverTwice();
      await cards.expectOneOwner([sim.hub, c2, c3]);
    });

    test('THE SELLER IS LOST AND HANDS IN BEFORE THE COUNTER THAT VOIDED '
        'ITS CARD SALE HAS CONNECTED (chaos 27101): the main device does not '
        'know the void yet and lets nobody else at the sale; the void '
        'arrives with the counter that made it, once', () async {
      final sold = await cards.sell(c2, card);
      final sale = await lastInvoice(c2);
      await settle();
      expect(await claim(c3, sale), containsPair('ok', 1));
      await fix(c3).voidInvoice(
        await idOn(c3, 'invoices', sale),
        reason: 'scratched',
        codes: CodeDisposal.voidCode,
      );
      // The seller goes on selling, is given up — and turns up.
      final later = await cards.sell(c2, card, qty: 2);
      final laterSale = await lastInvoice(c2);
      expect(await DeviceRepository(hub()).revoke(await no(c2)), isTrue);
      final last = await sim.sync(c2);
      expect(last.refused, SyncRefusal.revoked);
      expect(last.handedIn, isTrue);
      expect(await rowOf(sim.hub, 'invoices', laterSale), isNotNull);

      // Its hand-in says nothing about the void (it never heard of it)…
      final onHub = await idOn(sim.hub, 'invoices', sale);
      expect((await rowOf(sim.hub, 'invoices', sale))!['voided_at'], isNull);
      // …and the sale stays the voiding counter's: not voided twice.
      expect(await holder(sale), await no(c3));
      expect(await fix(sim.hub).clientRefusal(onHub),
          HubOnlyReason.beingCorrected);
      expect((await codesOf(sold)).single['status'], 'SOLD');

      await settle([c3]);
      final voided = (await rowOf(sim.hub, 'invoices', sale))!;
      expect(voided['voided_at'], isNotNull);
      expect(voided['void_reason'], 'scratched');
      expect(await holder(sale), isNull);
      expect((await codesOf(sold)).single['status'], 'VOID');
      for (final code in await codesOf(later)) {
        expect(code['status'], 'SOLD');
      }
      expect(await notes(hub(), 'INVOICE_VOID'), hasLength(1));
      expect(await notes(hub(), 'SYNC_CONFLICT'), isEmpty);
      expect(await notes(hub(), 'CODE_SOLD_TWICE'), isEmpty);
      cards.expectNeverTwice();
      await cards.expectOneOwner([sim.hub, c3]);
    });

    test('A SECOND VOID OF A CARD SALE HANDED IN: the removed counter had '
        'put the card back on the shelf, another counter took it as used '
        'meanwhile — the card stays used, sellable nowhere', () async {
      final sold = await cards.sell(sim.hub, card);
      final sale = await lastInvoice(sim.hub);
      await settle();
      expect(await claim(c2, sale), containsPair('ok', 1));
      await fix(c2).voidInvoice(
        await idOn(c2, 'invoices', sale),
        reason: 'wrong card',
        codes: CodeDisposal.returnToStock,
      );
      await laws();
      expect(await DeviceRepository(hub()).revoke(await no(c2)), isTrue);
      expect(await claim(c3, sale), containsPair('ok', 1));
      await fix(c3).voidInvoice(
        await idOn(c3, 'invoices', sale),
        reason: 'scratched',
        codes: CodeDisposal.voidCode,
      );
      await settle([c3]);
      await laws();

      final last = await sim.sync(c2);
      expect(last.refused, SyncRefusal.revoked);
      expect(last.handedIn, isTrue);
      expect(await SyncReceiver.waitingCount(hub(), await no(c2)), 0);
      await settle([c3]);
      final code = (await codesOf(sold)).single;
      expect(code['status'], 'VOID');
      expect((await census())['void'], 1);
      for (final device in [sim.hub, c3]) {
        expect(await cards.sellable(device), isNot(contains(sold.single)),
            reason: device.name);
      }
      expect(await notes(hub(), 'CODE_SOLD_TWICE'), isEmpty);
      cards.expectNeverTwice();
      await cards.expectOneOwner([sim.hub, c3]);
    });
  });
}
