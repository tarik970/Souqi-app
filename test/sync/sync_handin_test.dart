import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/hub_absence_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/code_leases.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/hand_in.dart';
import 'package:souqi/data/sync/reconcile.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/data/sync/sync_outbox.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_receiver.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/device_removed.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'sim_cards.dart';
import 'simulator.dart';

/// A REMOVED DEVICE HANDS IN (app 1.4.3), against the simulator: the app's
/// own sessions over links in memory, between real database files.
///
/// What must hold: whatever a removed (or lost) device had not sent is on
/// the main device EXACTLY ONCE after it comes back — whatever is cut,
/// repeated or lost on the way; every handed-in document is on the owner's
/// review list; the device is then retired, refused, and sells nothing more;
/// and nothing is ever dropped without saying so.
void main() {
  setUpAll(sqfliteFfiInit);

  late Scene scene;

  tearDown(() => scene.sim.close());

  test('everything a removed device had not sent arrives once, is shown to '
      'the owner, and the device is retired', () async {
    scene = await Scene.build();
    final sim = scene.sim;
    final hub = sim.hub.db;
    final c2 = scene.c2;
    await scene.remove();

    // Removal keeps what the hand-in needs, and says what is still out.
    expect(await HandInDesk.position(hub, scene.no), isNotNull);
    expect(await HandInDesk.isRetired(hub, scene.no), isFalse);
    final unsent = await scene.audit(AuditAction.deviceUnsentLost);
    expect(unsent, hasLength(1));
    expect(unsent.single['details']['count'], greaterThan(0));

    final result = await sim.sync(c2);
    expect(result.refused, SyncRefusal.revoked);
    expect(result.handedIn, isTrue, reason: '${result.refusal}');
    expect(result.pushed, greaterThan(30));
    // No row of the shop went DOWN to a removed device.
    expect(result.changed, 0);

    await scene.expectAllThere();

    // THE OWNER SEES EVERY DOCUMENT, each once.
    final items = [
      for (final item in await ReviewList(hub).items())
        if (item.action == AuditAction.syncHandedIn.db) item,
    ];
    final kinds = <String, int>{};
    for (final item in items) {
      expect(item.details['device'], scene.no);
      expect(item.details['device_name'], 'Counter 2');
      final kind = '${item.details['kind']}';
      kinds[kind] = (kinds[kind] ?? 0) + 1;
    }
    expect(kinds, Scene.expectedKinds);
    // A sale says its number and its money; the one on credit, who owes it.
    final credit = items.singleWhere(
      (item) => item.details['customer'] == 'Ali' &&
          item.details['kind'] == 'sale',
    );
    expect(credit.details['amount'], 3000);
    expect(credit.details['invoice_no'], isA<int>());
    expect(credit.documentPrefix('invoice_no'), isNotNull);
    final payment =
        items.singleWhere((item) => item.details['kind'] == 'payment');
    expect(payment.details['amount'], 700);
    expect(payment.details['receipt_no'], isA<int>());
    expect(payment.details['customer'], 'Ali');
    // The cards ride on their sale.
    final withCards =
        items.where((item) => item.details['cards'] != null).toList();
    expect(withCards, hasLength(1));
    expect(withCards.single.details['kind'], 'sale');
    expect(withCards.single.details['cards'], 2);
    // The void of a sale the main device already had.
    final voided = items.singleWhere((item) => item.details['kind'] == 'void');
    expect(voided.details['invoice_no'], scene.voidedNo);

    // A PRICE IT CHANGED IS NOT APPLIED — it lost, and can be put back.
    expect(await scene.priceOnHub(), 1000);
    final conflicts = [
      for (final item in await ReviewList(hub).items())
        if (item.action == AuditAction.syncConflict.db &&
            item.details['table'] == 'products')
          item,
    ];
    expect(conflicts, hasLength(1));
    expect((conflicts.single.details['lost'] as Map)['price_minor'], 1500);
    expect(ReviewList.canRestore(conflicts.single), isTrue);
    expect(
      await ReviewList(hub).restore(conflicts.single),
      ReviewRestore.done,
    );
    expect(await scene.priceOnHub(), 1500);
    // A product it deleted is still there; an expense it deleted is gone.
    expect(await scene.onHub('products', scene.deletedProduct), isNotNull);
    expect(await scene.onHub('expenses', scene.deletedExpense), isNull);

    // RETIRED: one line says so, and the main device keeps nothing for it.
    expect(await HandInDesk.isRetired(hub, scene.no), isTrue);
    expect(await HandInDesk.position(hub, scene.no), isNull);
    expect(await SyncReceiver.waitingCount(hub, scene.no), 0);
    final handIn = await scene.audit(AuditAction.deviceHandIn);
    expect(handIn, hasLength(1));
    expect(handIn.single['details']['device_no'], scene.no);
    expect(handIn.single['details']['documents'], items.length);
    expect(handIn.single['details']['rows'], greaterThan(30));

    // A SECOND CONNECTION IS REFUSED, and changes nothing.
    final before = await scene.counts();
    final again = await sim.sync(c2);
    expect(again.refused, SyncRefusal.revoked);
    expect(again.handedIn, isTrue);
    expect(again.pushed, 0);
    expect(await scene.counts(), before);
    expect(await scene.audit(AuditAction.deviceHandIn), hasLength(1));

    // THE DEVICE KNOWS, sells nothing more — also after a restart.
    await scene.expectFrozen();
    final status = await RemovedDevice.status(c2.db);
    expect(status.phase, RemovedPhase.handedIn);
    expect(status.unsent, 0);
    expect(status.handedIn, greaterThan(10));
    await c2.restart();
    await scene.expectFrozen();

    // The cards: sold once, on the device's own invoice, and its own in the
    // reports; what it did not sell stays frozen until the owner decides.
    scene.cards.expectNeverTwice();
    await scene.cards.expectOneOwner([sim.hub, scene.c3]);
    expect(await scene.cards.soldOnTheBooks(), scene.soldCards.toSet());
    expect(
      (await CodeLeases(hub).perDevice())
          .firstWhere((d) => d.deviceNo == scene.no)
          .sold,
      2,
    );
    expect(await CodeLeases.frozenWith(hub, scene.no), greaterThan(0));

    // The other device gets all of it like any other work.
    await settleShop(sim, [scene.c3]);

    // "OK FOR ALL OF «Counter 2»": one tap, one transaction, one line.
    final decisions = (await scene.audit(AuditAction.reviewDecision)).length;
    final left = await ReviewList(hub).count();
    final answered =
        await HandInReview(hub).keepAll(scene.no, approvedBy: 'Owner');
    expect(answered, items.length);
    expect(await ReviewList(hub).count(), left - items.length);
    final decided = await scene.audit(AuditAction.reviewDecision);
    expect(decided, hasLength(decisions + 1));
    expect(decided.last['details']['count'], items.length);
    expect(decided.last['details']['about'], AuditAction.syncHandedIn.db);
    expect(decided.last['details']['device'], scene.no);
    expect(await HandInReview(hub).keepAll(scene.no), 0);
  });

  test('cut after every message of the main device: nothing is lost and '
      'nothing is there twice', () async {
    for (var cut = 1;; cut++) {
      scene = await Scene.build();
      await scene.remove();
      final first = await scene.sim.sync(scene.c2, cutAfter: cut);
      final finished = first.refused != null;
      await scene.finish('hub cut after $cut');
      await scene.sim.close();
      if (finished) {
        expect(cut, greaterThan(5), reason: 'several batches were cut');
        break;
      }
    }
    scene = await Scene.build(light: true);
  });

  test('cut after every message of the device: nothing is lost and nothing '
      'is there twice', () async {
    for (var cut = 1;; cut++) {
      scene = await Scene.build();
      await scene.remove();
      final first = await scene.sim.sync(scene.c2, cutClientAfter: cut);
      final finished = first.refused != null;
      await scene.finish('device cut after $cut');
      await scene.sim.close();
      if (finished) {
        expect(cut, greaterThan(5), reason: 'several batches were cut');
        break;
      }
    }
    scene = await Scene.build(light: true);
  });

  test('the answer to every batch is lost once: the main device has the '
      'batch, and it is not written twice', () async {
    scene = await Scene.build();
    await scene.remove();
    var acks = 0;
    for (var attempt = 0; attempt < 60; attempt++) {
      // The main device did the work; the device never hears of it.
      final result = await scene.sim.sync(
        scene.c2,
        cutHubBefore: (m) => m.type == SyncMessageType.pushAck,
      );
      if (result.cut) acks++;
      if (result.refused != null) break;
      final left = await SyncRepository(scene.c2.db).pendingUploads();
      if (left.isEmpty && !result.cut) break;
    }
    expect(acks, greaterThan(5));
    await scene.finish('every answer lost once');
  });

  test('the answer to "retire" is lost: the device learns at its next '
      'connection that it handed in everything', () async {
    scene = await Scene.build();
    await scene.remove();
    final result = await scene.sim.sync(
      scene.c2,
      cutHubBefore: (m) => m.type == SyncMessageType.answer,
    );
    expect(result.cut, isTrue);
    expect(result.handedIn, isFalse, reason: 'it never heard');
    // The main device has retired it…
    expect(await HandInDesk.isRetired(scene.sim.hub.db, scene.no), isTrue);
    // …the device does not know yet, and is frozen all the same.
    expect(
      (await RemovedDevice.status(scene.c2.db)).phase,
      RemovedPhase.handingIn,
    );
    await scene.expectFrozen();
    final again = await scene.sim.sync(scene.c2);
    expect(again.refused, SyncRefusal.revoked);
    expect(again.handedIn, isTrue);
    expect(
      (await RemovedDevice.status(scene.c2.db)).phase,
      RemovedPhase.handedIn,
    );
    await scene.finish('retire lost');
  });

  test('retired by the main device while records are still on the phone: '
      'said plainly, nothing is dropped', () async {
    scene = await Scene.build();
    await scene.remove();
    // What cannot happen through the hand-in itself (a main device put back
    // from an older backup, say): it holds the device for retired, and the
    // device still has work.
    await SyncStore(scene.sim.hub.db)
        .write(HandInDesk.retiredKey(scene.no), 1);
    final lines = (await scene.c2.db.query('change_log')).length;
    expect(lines, greaterThan(30));
    final result = await scene.sim.sync(scene.c2);
    expect(result.refused, SyncRefusal.revoked);
    expect(result.handedIn, isFalse);
    expect(result.refusal['unsent'], greaterThan(0));
    final status = await RemovedDevice.status(scene.c2.db);
    expect(status.phase, RemovedPhase.stranded);
    expect(status.unsent, greaterThan(0));
    // Nothing was thrown away on the phone: its log is as it was.
    expect((await scene.c2.db.query('change_log')).length, lines);
    await scene.expectFrozen();
    // Told again at every attempt, the same.
    final again = await scene.sim.sync(scene.c2);
    expect(again.handedIn, isFalse);
    expect(
      (await RemovedDevice.status(scene.c2.db)).phase,
      RemovedPhase.stranded,
    );
    expect((await scene.c2.db.query('change_log')).length, lines);
  });

  test('removed by an older version (no position was kept): the hand-in '
      'starts from what the device says, and nothing is there twice',
      () async {
    scene = await Scene.build();
    await scene.remove();
    // App 1.4.2 forgot the device's position and what waited.
    final store = SyncStore(scene.sim.hub.db);
    await store.write(HandInDesk.goneKey(scene.no), null);
    await store.deletePrefix(SyncStore.waitKeyPrefix(scene.no));
    final result = await scene.sim.sync(scene.c2);
    expect(result.handedIn, isTrue, reason: '${result.refusal}');
    await scene.finish('legacy removal');
  });

  test('removed while it is connected: refused, and the next connection '
      'hands in the rest', () async {
    scene = await Scene.build();
    final sim = scene.sim;
    // The removal happens between two of its batches.
    var acks = 0;
    var removed = false;
    final hubSide = HandInDesk.position;
    expect(await hubSide(sim.hub.db, scene.no), isNull);
    final first = await sim.sync(
      scene.c2,
      cutHubBefore: (m) {
        if (m.type == SyncMessageType.pushAck && ++acks == 3 && !removed) {
          removed = true;
          // (Not awaited inside the callback: the removal is its own
          // transaction, queued behind the batch that is being answered.)
          scene.removal = scene.remove();
        }
        return false;
      },
    );
    await scene.removal;
    expect(first.refused, SyncRefusal.revoked);
    expect(first.handedIn, isFalse);
    expect(await HandInDesk.position(sim.hub.db, scene.no), greaterThan(0));
    await scene.expectFrozen();
    expect(
      (await RemovedDevice.status(scene.c2.db)).phase,
      RemovedPhase.handingIn,
    );
    final second = await sim.sync(scene.c2);
    expect(second.handedIn, isTrue, reason: '${second.refusal}');
    await scene.finish('removed while connected', reviewAll: false);
  });

  test('released too early and sold twice: the hand-in finds it, the owner '
      'is shown it', () async {
    scene = await Scene.build(light: true, cards: 6, cardsPerDevice: 2);
    final sim = scene.sim;
    final hub = sim.hub.db;
    await DeviceRepository(hub).revoke(scene.no);
    // The owner believes the phone is gone and releases its two codes…
    expect(await CodeLeases(hub).releaseFrozen(scene.no), 2);
    // …the main device sells everything it has, the two included…
    while (await scene.cards.trySell(sim.hub, scene.card) == 1) {}
    // …and the phone had sold one of them.
    await scene.cards.sell(scene.c2, scene.card);
    expect(scene.cards.soldTwice, hasLength(1));
    final result = await sim.sync(scene.c2);
    expect(result.handedIn, isTrue, reason: '${result.refusal}');
    expect(await scene.audit(AuditAction.codeSoldTwice), hasLength(1));
    final items = await ReviewList(hub).items();
    expect(
      items.map((item) => item.action),
      contains(AuditAction.codeSoldTwice.db),
    );
    // The phone's sale itself is in the books: the money was taken.
    final sales = [
      for (final item in items)
        if (item.action == AuditAction.syncHandedIn.db) item,
    ];
    expect(sales, hasLength(1));
    expect(sales.single.details['kind'], 'sale');
    expect(sales.single.details['amount'], 5000);
    // Told again, noted once.
    await sim.sync(scene.c2);
    expect(await scene.audit(AuditAction.codeSoldTwice), hasLength(1));
    await scene.cards.expectOneOwner([sim.hub, scene.c3]);
  });

  test('released too early and sold twice, and the answer to its first batch '
      'is lost: the card rides along once more — the double sale is noted '
      'ONCE (lease chaos seed 510)', () async {
    scene = await Scene.build(light: true, cards: 6, cardsPerDevice: 2);
    final sim = scene.sim;
    final hub = sim.hub.db;
    await DeviceRepository(hub).revoke(scene.no);
    expect(await CodeLeases(hub).releaseFrozen(scene.no), 2);
    while (await scene.cards.trySell(sim.hub, scene.card) == 1) {}
    await scene.cards.sell(scene.c2, scene.card);
    expect(scene.cards.soldTwice, hasLength(1));
    // One line a batch: the card rides along with its sale, and after a
    // lost answer the phone no longer knows that it did.
    scene.c2.pushLimit = 1;
    var lost = false;
    final first = await sim.sync(
      scene.c2,
      cutHubBefore: (m) {
        if (m.type != SyncMessageType.pushAck || lost) return false;
        return lost = true;
      },
    );
    expect(lost, isTrue);
    expect(first.handedIn, isFalse);
    expect(await scene.audit(AuditAction.codeSoldTwice), hasLength(1));
    final result = await sim.sync(scene.c2);
    expect(result.handedIn, isTrue, reason: '${result.refusal}');
    expect(await scene.audit(AuditAction.codeSoldTwice), hasLength(1));
    expect(
      (await ReviewList(hub).items())
          .where((item) => item.action == AuditAction.codeSoldTwice.db),
      hasLength(1),
    );
    // Told once more at a greeting (a retired phone's `sold`): still once.
    final mine = (await scene.c2.db.query(
      'voucher_codes',
      columns: ['uuid', 'sold_invoice_no'],
      where: "status = 'SOLD'",
    ))
        .single;
    final late = await CodeLeases(hub).reportSold(scene.no, [
      {
        'u': SyncSchema.uuidText(mine['uuid']),
        'no': mine['sold_invoice_no'],
        'at': Scene.now(),
      },
    ]);
    expect(late.twice, 0);
    expect(await scene.audit(AuditAction.codeSoldTwice), hasLength(1));
  });

  test('released, and the phone hands in before the code is sold again: not '
      'sold twice', () async {
    scene = await Scene.build(light: true, cards: 6, cardsPerDevice: 2);
    final sim = scene.sim;
    final hub = sim.hub.db;
    await DeviceRepository(hub).revoke(scene.no);
    await CodeLeases(hub).releaseFrozen(scene.no);
    final sold = await scene.cards.sell(scene.c2, scene.card, qty: 2);
    expect((await sim.sync(scene.c2)).handedIn, isTrue);
    expect(await scene.cards.soldOnTheBooks(), sold.toSet());
    while (await scene.cards.trySell(sim.hub, scene.card) == 1) {}
    scene.cards.expectNeverTwice();
    await settleShop(sim, [scene.c3]);
    while (await scene.cards.trySell(scene.c3, scene.card) == 1) {}
    scene.cards.expectNeverTwice();
    expect(await scene.audit(AuditAction.codeSoldTwice), isEmpty);
  });

  test('the same phone is added again afterwards: it is a device of the '
      'shop like any other, with its number', () async {
    scene = await Scene.build();
    final sim = scene.sim;
    final hub = sim.hub.db;
    await scene.remove();
    expect((await sim.sync(scene.c2)).handedIn, isTrue);
    await scene.finish('before it is added again');
    // On the phone: "Leave the shop" (nothing is unsent), then it joins.
    await DeviceRepository(scene.c2.db).leaveShop();
    expect(
      (await RemovedDevice.status(scene.c2.db)).phase,
      RemovedPhase.no,
    );
    await scene.c2.close();
    sim.clients.remove(scene.c2);
    final back = await sim.join('Counter 2');
    expect((await back.identity()).deviceNo, scene.no);
    expect(await HandInDesk.isRetired(hub, scene.no), isFalse);
    expect(await HandInDesk.position(hub, scene.no), isNull);
    // It sells and sends like any device.
    await back.db.transaction((txn) async {
      final no = await Scene.nextNo(txn, 'invoice_no');
      final invoice = await insertInvoice(txn, invoiceNo: no);
      await insertInvoiceItem(txn, invoiceId: invoice);
    });
    final result = await sim.sync(back);
    expect(result.refused, isNull);
    expect(result.caughtUp, isTrue);
    expect(result.pushed, greaterThan(0));
    await settleShop(sim, [back, scene.c3]);
    // Nothing of the earlier hand-in was written a second time.
    expect(await scene.audit(AuditAction.deviceHandIn), hasLength(1));
  });

  test('added again WITHOUT having handed in: what waited for it is not '
      'kept for ever', () async {
    scene = await Scene.build(light: true);
    final sim = scene.sim;
    final hub = sim.hub.db;
    await scene.remove();
    expect(await HandInDesk.position(hub, scene.no), isNotNull);
    await DeviceRepository(scene.c2.db).leaveShop(evenWithUnsent: true);
    await scene.c2.close();
    sim.clients.remove(scene.c2);
    final back = await sim.join('Counter 2');
    expect((await back.identity()).deviceNo, scene.no);
    expect(await HandInDesk.position(hub, scene.no), isNull);
    expect(await HandInDesk.isRetired(hub, scene.no), isFalse);
    expect(await SyncReceiver.waitingCount(hub, scene.no), 0);
    final result = await sim.sync(back);
    expect(result.refused, isNull);
    expect(result.caughtUp, isTrue);
  });

  test('a week of sales: the review list stays usable, and one tap answers '
      'all of it', () async {
    scene = await Scene.build(light: true);
    final sim = scene.sim;
    final hub = sim.hub.db;
    const sales = 400;
    scene.c2.pushLimit = 200;
    await scene.c2.db.transaction((txn) async {
      for (var i = 0; i < sales; i++) {
        final no = await Scene.nextNo(txn, 'invoice_no');
        final invoice =
            await insertInvoice(txn, invoiceNo: no, subtotalMinor: 100 + i);
        await insertInvoiceItem(txn, invoiceId: invoice);
        await insertInvoiceItem(txn, invoiceId: invoice, sortOrder: 1);
      }
    });
    await scene.remove();
    expect((await sim.sync(scene.c2)).handedIn, isTrue);
    final watch = Stopwatch()..start();
    final items = await ReviewList(hub).items();
    final reading = watch.elapsedMilliseconds;
    expect(
      items.where((i) => i.action == AuditAction.syncHandedIn.db),
      hasLength(sales),
    );
    expect(reading, lessThan(4000), reason: 'reading $sales items');
    watch.reset();
    expect(await HandInReview(hub).keepAll(scene.no), sales);
    expect(watch.elapsedMilliseconds, lessThan(4000));
    expect(
      (await ReviewList(hub).items())
          .where((i) => i.action == AuditAction.syncHandedIn.db),
      isEmpty,
    );
    expect(
      ((await hub.rawQuery(
        'SELECT COALESCE(SUM(total_base_minor), 0) AS s, COUNT(*) AS n '
        'FROM invoices WHERE invoice_no / ${SyncSchema.numberSpan} = ?',
        [scene.no],
      ))
          .single),
      {
        's': [for (var i = 0; i < sales; i++) 100 + i].reduce((a, b) => a + b),
        'n': sales,
      },
    );
  });

  group('A SALE THE MAIN DEVICE DELETED after it had it, changed on the '
      'removed device afterwards (chaos seed 101)', () {
    late Object sale;
    late int saleId;

    /// Counter 2 sells and sends; the main device deletes the sale and
    /// Counter 3 hears of it; Counter 2 is removed (it heard of nothing)
    /// and voids its sale.
    Future<void> arrange() async {
      scene = await Scene.build(light: true);
      final sim = scene.sim;
      final hub = sim.hub.db;
      saleId = await Scene.sell(scene.c2, total: 4200);
      sale = await Scene.uuidOf(scene.c2.db, 'invoices', saleId);
      await settleShop(sim, [scene.c2, scene.c3], when: 'the sale is there');
      expect(await scene.onHub('invoices', sale), isNotNull);
      await hub.delete('invoices', where: 'uuid = ?', whereArgs: [sale]);
      await scene.remove();
      await settleShop(sim, [scene.c3], when: 'Counter 3 heard of it');
    }

    Future<void> voidOnCounter2() => scene.c2.db.update(
          'invoices',
          {'voided_at': Scene.now(), 'void_reason': 'mistake'},
          where: 'id = ?',
          whereArgs: [saleId],
        );

    Future<bool> tombstone() async => (await scene.sim.hub.db.query(
          'deleted_rows',
          where: 'tbl = ? AND row_uuid = ?',
          whereArgs: [SyncSchema.tableNo['invoices'], sale],
        ))
            .isNotEmpty;

    Future<int> lines() async =>
        (await scene.sim.hub.db.query('change_log')).length;

    Future<void> compact({DateTime? now}) => scene.sim.hub.db.transaction(
          (txn) => SyncRepository(txn).compact(now: now),
        );

    List<AuditEntry> handedIn(List<AuditEntry> items) => [
          for (final item in items)
            if (item.action == AuditAction.syncHandedIn.db) item,
        ];

    test('the main device keeps the delete for the removed device until it '
        'has handed in: the sale does not come back, the owner is shown the '
        'change — and afterwards the log is tidied as before', () async {
      await arrange();
      final hub = scene.sim.hub.db;
      // Counter 3 has everything, Counter 2 is no device of the shop any
      // more: before 1.4.3's fix the delete and its tombstone went here.
      await compact();
      expect(await tombstone(), isTrue);
      expect(await HandInDesk.holding(hub), isNotNull);
      await voidOnCounter2();

      final result = await scene.sim.sync(scene.c2);
      expect(result.handedIn, isTrue, reason: '${result.refusal}');
      expect(await scene.onHub('invoices', sale), isNull);
      final gone = handedIn(await ReviewList(hub).items()).single;
      expect(gone.details['gone'], 1);
      expect(gone.details['kind'], 'void');
      expect(gone.details['amount'], 4200);
      expect((gone.details['held'] as Map)['total_base_minor'], 4200);

      // Retired: nothing holds the log any more.
      expect(await HandInDesk.holding(hub), isNull);
      await settleShop(scene.sim, [scene.c3], when: 'after the hand-in');
      await compact();
      expect(await lines(), 0);
      expect(await scene.onHub('invoices', sale), isNull);
    });

    test('the device comes back after the log moved on without it (past its '
        'age): the hold lapsed, the tombstone is gone — the sale still does '
        'not come back, and what the device MADE is handed in', () async {
      await arrange();
      final hub = scene.sim.hub.db;
      await voidOnCounter2();
      final fresh = await Scene.sell(scene.c2, total: 900);
      final freshUuid = await Scene.uuidOf(scene.c2.db, 'invoices', fresh);

      // Three months on, the log is cut for its age.
      await compact(now: DateTime.now().add(const Duration(days: 91)));
      expect(await tombstone(), isFalse);
      expect(await HandInDesk.holding(hub), isNull,
          reason: 'a hold below the floor holds nothing');
      // A device that never comes back does not keep the log from being
      // tidied: what Counter 3 pulled goes at once.
      await insertProduct(hub, name: 'Later');
      await settleShop(scene.sim, [scene.c3], when: 'after the cut');
      await compact();
      expect(await lines(), 0);

      final result = await scene.sim.sync(scene.c2);
      expect(result.handedIn, isTrue, reason: '${result.refusal}');
      expect(await scene.onHub('invoices', sale), isNull);
      expect(await scene.onHub('invoices', freshUuid), isNotNull);
      final items = handedIn(await ReviewList(hub).items());
      expect(items, hasLength(2));
      final gone = items.singleWhere((item) => item.details['gone'] == 1);
      expect(gone.details['kind'], 'void');
      expect(gone.details['amount'], 4200);
      final made = items.singleWhere((item) => item.details['gone'] == null);
      expect(made.details['kind'], 'sale');
      expect(made.details['amount'], 900);
      expect(await SyncReceiver.waitingCount(hub, scene.no), 0);
    });

    test('…but after a restore or a new main device (another epoch) the '
        'main device cannot know it ever had the row: it is taken, and shown '
        'like any handed-in document — never dropped on a guess', () async {
      await arrange();
      final hub = scene.sim.hub.db;
      await voidOnCounter2();
      await compact(now: DateTime.now().add(const Duration(days: 91)));
      expect(await tombstone(), isFalse);
      await hub.transaction((txn) => Reconcile.raiseEpoch(txn));

      final result = await scene.sim.sync(scene.c2);
      expect(result.handedIn, isTrue, reason: '${result.refusal}');
      expect(await scene.onHub('invoices', sale), isNotNull);
      final item = handedIn(await ReviewList(hub).items()).single;
      expect(item.details['gone'], isNull);
      expect(item.details['amount'], 4200);
    });
  });
}

/// A SHOP WITH A MAIN DEVICE AND TWO COUNTERS, in which Counter 2 has made a
/// backlog of every kind and has sent none of it.
class Scene {
  Scene._(this.sim, this.c2, this.c3, this.cards);

  final Sim sim;
  final SimDevice c2;
  final SimDevice c3;
  final SimCards cards;

  late int no;
  late String card;
  late Object product;
  late Object ali;
  Object? deletedProduct;
  Object? deletedExpense;
  int? voidedNo;
  List<String> soldCards = const [];
  Future<void>? removal;

  /// The device's unsent rows of the documents, by table: uuid → row (the
  /// columns that are the same on every device).
  final Map<String, Map<String, Map<String, Object?>>> made = {};

  /// What every customer owed on the main device before the hand-in, plus
  /// what the device's unsent entries add.
  final Map<String, int> expectedBalance = {};

  /// The handed-in documents of [build] (not `light`), by kind.
  static const Map<String, int> expectedKinds = {
    // A cash sale, one on credit, one of the product it made, one to the
    // customer it made, the cards.
    'sale': 5,
    'return': 1,
    'void': 1,
    'payment': 1,
    'debt': 1,
    // One it recorded, one it deleted.
    'expense': 2,
    'shift': 1,
  };

  static const List<String> documentTables = [
    'invoices',
    'invoice_items',
    'invoice_returns',
    'invoice_return_items',
    'debt_transactions',
    'cash_movements',
    'shifts',
    'shift_cash',
    'expenses',
  ];

  static int now() => DateTime.now().toUtc().millisecondsSinceEpoch;

  static Future<int> nextNo(DatabaseExecutor txn, String counter) async {
    final updated = await txn.rawUpdate(
      'UPDATE counters SET value = value + 1 WHERE name = ?',
      [counter],
    );
    if (updated == 0) await txn.insert('counters', {'name': counter, 'value': 1});
    return (await txn.query('counters', where: 'name = ?', whereArgs: [counter]))
        .single['value']! as int;
  }

  static Future<int> idOn(Database db, String table, Object? uuid) async =>
      (await db.query(table, columns: ['id'], where: 'uuid = ?', whereArgs: [uuid]))
          .single['id']! as int;

  static Future<Object> uuidOf(Database db, String table, int id) async =>
      (await db.query(table, columns: ['uuid'], where: 'id = ?', whereArgs: [id]))
          .single['uuid']!;

  /// A sale on [device]; on credit when [customer].
  static Future<int> sell(
    SimDevice device, {
    int? product,
    int? customer,
    String? customerName,
    int lines = 1,
    int total = 1000,
  }) =>
      device.db.transaction((txn) async {
        final no = await nextNo(txn, 'invoice_no');
        final invoice = await insertInvoice(
          txn,
          invoiceNo: no,
          subtotalMinor: total,
          customerName: customerName,
        );
        if (customer != null) {
          await txn.update(
            'invoices',
            {'customer_id': customer},
            where: 'id = ?',
            whereArgs: [invoice],
          );
        }
        for (var i = 0; i < lines; i++) {
          await insertInvoiceItem(
            txn,
            invoiceId: invoice,
            productId: product,
            sortOrder: i,
          );
        }
        if (customer != null) {
          await txn.insert('debt_transactions', {
            'customer_id': customer,
            'type': 'DEBT',
            'direction': 1,
            'amount_base_minor': total,
            'invoice_id': invoice,
            'invoice_no': no,
            'created_at': now(),
            'recorded_at': now(),
          });
        }
        return invoice;
      });

  /// [light]: the shop and its devices, and no backlog. [cards] loaded on
  /// the main device, [cardsPerDevice] handed to each counter.
  static Future<Scene> build({
    bool light = false,
    int cards = 12,
    int cardsPerDevice = 4,
  }) async {
    final sim = await Sim.open();
    final c2 = await sim.join('Counter 2');
    final c3 = await sim.join('Counter 3');
    final scene = Scene._(sim, c2, c3, SimCards(sim));
    final hub = sim.hub.db;
    scene.no = (await c2.identity()).deviceNo;

    // The shop as the main device made it.
    final product = await insertProduct(hub, name: 'Sugar');
    scene.product = await uuidOf(hub, 'products', product);
    final unused = await insertProduct(hub, name: 'Dusty');
    scene.deletedProduct = await uuidOf(hub, 'products', unused);
    final ali = await insertCustomer(hub, name: 'Ali');
    scene.ali = await uuidOf(hub, 'customers', ali);
    final category = await hub.insert(
      'expense_categories',
      {'name': 'Rent', 'created_at': now()},
    );
    final categoryUuid = await uuidOf(hub, 'expense_categories', category);
    await SettingsRepository(
      hub,
    ).setInt(SettingsKeys.codeLeaseSize, cardsPerDevice);
    scene.card = await scene.cards.product('Card 5000');
    await scene.cards.load(scene.card, cards);
    await settleShop(sim, [c2, c3], when: 'at the start');
    expect(await scene.cards.canSell(c2, scene.card), cardsPerDevice);
    if (light) return scene;

    // What Counter 2 made AND SENT: a sale on credit, an expense.
    final aliOn2 = await idOn(c2.db, 'customers', scene.ali);
    final sugarOn2 = await idOn(c2.db, 'products', scene.product);
    final sent =
        await sell(c2, product: sugarOn2, customer: aliOn2, total: 2000);
    final categoryOn2 = await idOn(c2.db, 'expense_categories', categoryUuid);
    Future<int> expense(int amount) => c2.db.insert('expenses', {
          'category_id': categoryOn2,
          'amount_minor': amount,
          'currency_code': 'SYP',
          'rate_num': 1,
          'rate_den': 1,
          'amount_base_minor': amount,
          'spent_at': now(),
          'created_at': now(),
          'updated_at': now(),
        });
    final oldExpense = await expense(250);
    scene.deletedExpense = await uuidOf(c2.db, 'expenses', oldExpense);
    await settleShop(sim, [c2, c3], when: 'before the backlog');
    // Meanwhile the shop goes on: Ali pays something at the main device.
    await hub.insert('debt_transactions', {
      'customer_id': ali,
      'type': 'PAYMENT',
      'direction': -1,
      'amount_base_minor': 500,
      'payment_method': 'CASH',
      'receipt_no': await nextNo(hub, 'receipt_no'),
      'created_at': now(),
      'recorded_at': now(),
    });

    // ---- THE BACKLOG: nothing of this is sent --------------------------
    final db = c2.db;
    // A shift, opened; cash in and out.
    final shifts = ShiftRepository(db);
    final shift = await shifts.open(openingMinor: const {'SYP': 5000});
    await shifts.cashIn(
      shiftId: shift.id,
      amountMinor: 300,
      currencyCode: 'SYP',
      reason: 'change',
    );
    await shifts.cashOut(
      shiftId: shift.id,
      amountMinor: 100,
      currencyCode: 'SYP',
      reason: 'bread',
    );
    // A cash sale with two lines, and a return of one of them.
    final cash = await sell(c2, product: sugarOn2, lines: 2, total: 2000);
    await db.transaction((txn) async {
      final item = (await txn.query(
        'invoice_items',
        where: 'invoice_id = ?',
        whereArgs: [cash],
        orderBy: 'id',
      ))
          .first;
      final invoiceNo = (await txn.query(
        'invoices',
        columns: ['invoice_no'],
        where: 'id = ?',
        whereArgs: [cash],
      ))
          .single['invoice_no'];
      final doc = await txn.insert('invoice_returns', {
        'return_no': await nextNo(txn, 'return_no'),
        'invoice_id': cash,
        'invoice_no': invoiceNo,
        'created_at': now(),
        'currency_code': 'SYP',
        'base_currency_code': 'SYP',
        'rate_num': 1,
        'rate_den': 1,
        'refund_minor': 400,
        'refund_base_minor': 400,
        'refund_method': 'CASH',
        'cash_minor': 400,
      });
      await txn.insert('invoice_return_items', {
        'return_id': doc,
        'invoice_item_id': item['id'],
        'product_name': 'Sugar',
        'product_name_norm': 'sugar',
        'kind': 'GOODS',
        'qty_thousandths': 1000,
        'gross_minor': 400,
        'refund_minor': 400,
      });
    });
    // A sale on credit to Ali.
    await sell(
      c2,
      product: sugarOn2,
      customer: aliOn2,
      customerName: 'Ali',
      total: 3000,
    );
    // The sale the main device already has is voided: its debt is taken
    // back.
    await db.transaction((txn) async {
      await txn.update(
        'invoices',
        {'voided_at': now(), 'void_reason': 'mistake'},
        where: 'id = ?',
        whereArgs: [sent],
      );
      final entry = (await txn.query(
        'debt_transactions',
        where: 'invoice_id = ?',
        whereArgs: [sent],
      ))
          .single;
      await txn.insert('debt_transactions', {
        'customer_id': aliOn2,
        'type': 'REVERSAL',
        'direction': -1,
        'amount_base_minor': entry['amount_base_minor'],
        'reverses_id': entry['id'],
        'invoice_id': sent,
        'invoice_no': entry['invoice_no'],
        'created_at': now(),
        'recorded_at': now(),
      });
    });
    scene.voidedNo = (await db.query(
      'invoices',
      columns: ['invoice_no'],
      where: 'id = ?',
      whereArgs: [sent],
    ))
        .single['invoice_no']! as int;
    // Ali pays 700; and is written up for 450 by hand.
    await db.transaction((txn) async {
      await txn.insert('debt_transactions', {
        'customer_id': aliOn2,
        'type': 'PAYMENT',
        'direction': -1,
        'amount_base_minor': 700,
        'payment_method': 'CASH',
        'receipt_no': await nextNo(txn, 'receipt_no'),
        'created_at': now(),
        'recorded_at': now(),
      });
    });
    await db.insert('debt_transactions', {
      'customer_id': aliOn2,
      'type': 'MANUAL_DEBT',
      'direction': 1,
      'amount_base_minor': 450,
      'note': 'old bill',
      'created_at': now(),
      'recorded_at': now(),
    });
    // An expense; and the one the main device has is deleted.
    await expense(300);
    await db.delete('expenses', where: 'id = ?', whereArgs: [oldExpense]);
    // A product it made, sold; a customer it made, sold to on credit.
    final honey = await insertProduct(db, name: 'Honey');
    await sell(c2, product: honey, total: 1200);
    final bob = await insertCustomer(db, name: 'Bob');
    await sell(
      c2,
      product: sugarOn2,
      customer: bob,
      customerName: 'Bob',
      total: 800,
    );
    // A price it changed, a product it deleted.
    await db.update(
      'products',
      {'price_minor': 1500},
      where: 'id = ?',
      whereArgs: [sugarOn2],
    );
    await db.delete(
      'products',
      where: 'uuid = ?',
      whereArgs: [scene.deletedProduct],
    );
    // Two of its cards.
    scene.soldCards = await scene.cards.sell(c2, scene.card, qty: 2);
    // The shift is counted and closed.
    await shifts.close(
      shift.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 9000)],
    );

    await scene._note();
    return scene;
  }

  /// Writes down what the device holds and the main device does not.
  Future<void> _note() async {
    final mine = await canonical(c2.db);
    final theirs = await canonical(sim.hub.db);
    for (final table in documentTables) {
      made[table] = {
        for (final MapEntry(key: uuid, value: row) in mine[table]!.entries)
          if (!theirs[table]!.containsKey(uuid)) uuid: row,
      };
    }
    expect(made['invoices'], hasLength(5));
    expect(made['invoice_returns'], hasLength(1));
    expect(made['shifts'], hasLength(1));
    expect(made['cash_movements'], hasLength(2));
    expect(made['expenses'], hasLength(1));
    final names = {
      for (final row in await c2.db.query('customers'))
        row['id']! as int: row['name']! as String,
    };
    for (final name in names.values) {
      expectedBalance[name] = await balanceOf(sim.hub.db, name);
    }
    final unsent = {
      for (final uuid in made['debt_transactions']!.keys)
        SyncSchema.uuidFromText(uuid),
    };
    for (final row in await c2.db.query('debt_transactions')) {
      final uuid = SyncSchema.uuidText(row['uuid']);
      if (!made['debt_transactions']!.containsKey(uuid)) continue;
      final name = names[row['customer_id']]!;
      expectedBalance[name] = (expectedBalance[name] ?? 0) +
          (row['direction']! as int) * (row['amount_base_minor']! as int);
    }
    expect(unsent, hasLength(5));
    // Ali: 2000 − 500 (main device) + 3000 − 2000 − 700 + 450; Bob: 800.
    expect(expectedBalance['Ali'], 2250);
    expect(expectedBalance['Bob'], 800);
  }

  static Future<int> balanceOf(Database db, String customer) async =>
      ((await db.rawQuery(
        'SELECT COALESCE(SUM(d.direction * d.amount_base_minor), 0) AS b '
        'FROM debt_transactions d JOIN customers c ON c.id = d.customer_id '
        'WHERE c.name = ?',
        [customer],
      ))
          .first['b']! as int);

  /// The main device removes Counter 2 (with what it last said of itself).
  Future<void> remove() async {
    final devices = await DeviceRepository(sim.hub.db).devices();
    final device = devices.firstWhere((d) => d.deviceNo == no);
    final unsent = (await SyncRepository(c2.db).pendingUploads()).shown;
    expect(
      await DeviceRepository(sim.hub.db)
          .revoke(no, unsent: unsent == 0 ? device.pendingUploads : unsent),
      isTrue,
    );
  }

  Future<List<Map<String, dynamic>>> audit(AuditAction action) async => [
        for (final row in await sim.hub.db.query(
          'audit_log',
          where: 'action = ?',
          whereArgs: [action.db],
          orderBy: 'id',
        ))
          {
            ...row,
            'details': row['details'] == null
                ? const <String, Object?>{}
                : (jsonDecode(row['details']! as String) as Map)
                    .cast<String, Object?>(),
          },
      ];

  Future<Map<String, Object?>?> onHub(String table, Object? uuid) async {
    final rows =
        await sim.hub.db.query(table, where: 'uuid = ?', whereArgs: [uuid]);
    return rows.isEmpty ? null : rows.single;
  }

  Future<int> priceOnHub() async =>
      (await onHub('products', product))!['price_minor']! as int;

  /// How many rows the main device holds, by table.
  Future<Map<String, int>> counts() async => {
        for (final table in [...documentTables, 'audit_log', 'customers'])
          table: ((await sim.hub.db.rawQuery('SELECT COUNT(*) AS n FROM "$table"'))
              .single['n']! as int),
      };

  /// EVERY ROW THE DEVICE HAD MADE IS ON THE MAIN DEVICE, ONCE, as the
  /// device made it; the customers owe what the sum says.
  Future<void> expectAllThere([String when = '']) async {
    final hub = await canonical(sim.hub.db);
    // (What the main device wrote on a row of its own afterwards — a stamp —
    // is its business.)
    Map<String, Object?> core(Map<String, Object?> row) => {
          for (final MapEntry(:key, :value) in row.entries)
            if (!const {
              'row_version',
              'updated_at',
              'device_id',
              'updated_by_user_id',
            }.contains(key))
              key: value,
        };
    for (final MapEntry(key: table, value: rows) in made.entries) {
      for (final MapEntry(key: uuid, value: row) in rows.entries) {
        expect(
          hub[table]![uuid],
          isNotNull,
          reason: '$table $uuid is on the main device $when',
        );
        expect(
          core(hub[table]![uuid]!),
          core(row),
          reason: '$table $uuid $when',
        );
      }
    }
    for (final MapEntry(key: name, value: owed) in expectedBalance.entries) {
      expect(await balanceOf(sim.hub.db, name), owed, reason: '$name $when');
    }
    if (voidedNo != null) {
      final voided = await sim.hub.db.query(
        'invoices',
        where: 'invoice_no = ?',
        whereArgs: [voidedNo],
      );
      expect(voided.single['voided_at'], isNotNull, reason: when);
    }
    expect(await SyncOutbox(c2.db).isEmpty, isTrue, reason: when);
    expect(await sim.hub.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    expect((await sim.hub.db.query('local_state')).single['paused'], 0);
    expect((await c2.db.query('local_state')).single['paused'], 0);
  }

  /// The device's own database refuses every write to the shop, and the
  /// app says why before it tries.
  Future<void> expectFrozen() async {
    await expectLater(
      c2.db.transaction((txn) async {
        final no = await nextNo(txn, 'invoice_no');
        await insertInvoice(txn, invoiceNo: no);
      }),
      throwsA(
        isA<DatabaseException>().having(
          (e) => '$e',
          'text',
          contains(SyncSchema.hubOnlyError),
        ),
      ),
    );
    await expectLater(
      c2.db.insert('debt_transactions', {
        'customer_id': 1,
        'type': 'MANUAL_DEBT',
        'direction': 1,
        'amount_base_minor': 1,
        'created_at': now(),
        'recorded_at': now(),
      }),
      throwsA(isA<DatabaseException>()),
    );
    await expectLater(
      SellingGuard(c2.db).ensureCanSell(),
      throwsA(isA<DeviceRemovedException>()),
    );
    await expectLater(
      SellingGuard(c2.db).ensureCanRecordDebt(),
      throwsA(isA<DeviceRemovedException>()),
    );
    // Reading and printing stay.
    await SellingGuard(c2.db).ensureCanPrint();
    expect(await RemovedDevice.isRemoved(c2.db), isTrue);
  }

  /// Connects until the hand-in is through, then: everything is there once,
  /// each document is on the list once, the device is retired and frozen.
  Future<void> finish(String when, {bool reviewAll = true}) async {
    for (var i = 0;; i++) {
      final result = await sim.sync(c2);
      expect(result.refused, SyncRefusal.revoked, reason: when);
      if (result.handedIn) break;
      expect(i, lessThan(3), reason: 'the hand-in gets through $when');
    }
    await expectAllThere(when);
    final hub = sim.hub.db;
    expect(await HandInDesk.isRetired(hub, no), isTrue, reason: when);
    expect(await HandInDesk.position(hub, no), isNull, reason: when);
    expect(await SyncReceiver.waitingCount(hub, no), 0, reason: when);
    expect(await audit(AuditAction.deviceHandIn), hasLength(1), reason: when);
    expect(await audit(AuditAction.syncDropped), isEmpty, reason: when);
    final lines = await audit(AuditAction.syncHandedIn);
    // One line per document: none twice.
    final seen = <String>{};
    final kinds = <String, int>{};
    for (final line in lines) {
      final details = line['details'] as Map;
      expect(
        seen.add('${line['entity_type']}:${line['entity_id']}:'
            '${details['row']}'),
        isTrue,
        reason: 'a document is on the list twice $when: $details',
      );
      kinds['${details['kind']}'] = (kinds['${details['kind']}'] ?? 0) + 1;
    }
    if (reviewAll) expect(kinds, expectedKinds, reason: when);
    expect(
      (await ReviewList(hub).items())
          .where((item) => item.action == AuditAction.syncHandedIn.db),
      hasLength(lines.length),
      reason: when,
    );
    expect(
      (await RemovedDevice.status(c2.db)).phase,
      RemovedPhase.handedIn,
      reason: when,
    );
    await expectFrozen();
    cards.expectNeverTwice();
    await cards.expectOneOwner([sim.hub, c3]);
    expect(await cards.soldOnTheBooks(), soldCards.toSet(), reason: when);
    await settleShop(sim, [c3], when: when);
  }
}
