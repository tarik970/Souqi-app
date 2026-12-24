import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/core/utils/due_dates.dart';
import 'package:souqi/core/utils/normalize.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/invoice_correction_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/client_session.dart';
import 'package:souqi/data/sync/code_leases.dart';
import 'package:souqi/data/sync/correction_claims.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/hub_session.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/data/sync/shop_joiner.dart';
import 'package:souqi/data/sync/sync_outbox.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_receiver.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'ops_14d.dart';
import 'sim_cards.dart';
import 'simulator.dart';

/// APP 1.4.3 ("1.4d") — THE ACCEPTANCE OF THE PHASE, against the
/// simulator: the app's own sessions over links in memory, between real
/// database files, every sale / void / return / payment through the app's
/// own repositories. Written BEFORE the engine (the owner: "extend the
/// simulator and chaos tests FIRST … then the engine"); each story ends
/// with the money of the shop, to the pound, ON EVERY DEVICE.
///
/// The five stories the owner named:
///  (a) a removed device that comes back with a backlog of everything;
///  (b) a lost device that sold cards of its block — kept frozen, or
///      released too early and sold again;
///  (c) the same customer made on two devices — asked, merged, undone;
///  (d) one account renewed on two (three) devices while apart;
///  (e) a void and a return made on a device that did not make the sale,
///      a card sale among them — and none of it without the main device.
/// Before them: two versions of the app that meet.
///
/// A test here is RED UNTIL ITS ENGINE IS BUILT; where it can, the first
/// thing that fails says which agent's work it waits for
/// (`Ops14d.waits`). The switches of `ops_14d.dart` do not apply here.
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;
  late SimDevice c2;
  late SimDevice c3;
  late SimShop shop;
  late SimCards cards;

  setUp(() async {
    sim = await Sim.open();
    c2 = await sim.join('Counter 2');
    c3 = await sim.join('Counter 3');
    shop = SimShop(sim);
    cards = SimCards(sim);
  });
  tearDown(() => sim.close());

  Database hub() => sim.hub.db;

  Future<void> settle([List<SimDevice>? devices]) =>
      settleShop(sim, devices ?? [c2, c3]);

  Future<int> no(SimDevice device) async => (await device.identity()).deviceNo;

  /// The lines of the main device's log that say [action], oldest first,
  /// each with its details.
  Future<List<Map<String, Object?>>> notes(AuditAction action) async => [
        for (final row in await hub().query('audit_log',
            where: 'action = ?', whereArgs: [action.db], orderBy: 'id'))
          row['details'] == null
              ? const <String, Object?>{}
              : (jsonDecode(row['details']! as String) as Map)
                  .cast<String, Object?>(),
      ];

  /// What waits for the owner on the review list that says [action],
  /// oldest first.
  Future<List<AuditEntry>> asked(AuditAction action) async => [
        for (final item in (await ReviewList(hub()).items()).reversed)
          if (item.action == action.db) item,
      ];

  /// The money of a shop (see `SimShop.money`): what is not named is zero.
  Map<String, int> money({
    int sales = 0,
    int sold = 0,
    int voided = 0,
    int returns = 0,
    int refunded = 0,
    int owed = 0,
    int ledger = 0,
    int expenses = 0,
    int cashIn = 0,
    int cashOut = 0,
    int shifts = 0,
    int counted = 0,
    int cardsSold = 0,
  }) =>
      {
        'sales': sales,
        'sold': sold,
        'voided': voided,
        'returns': returns,
        'refunded': refunded,
        'owed': owed,
        'ledger': ledger,
        'expenses': expenses,
        'cash_in': cashIn,
        'cash_out': cashOut,
        'shifts': shifts,
        'counted': counted,
        'cards': cardsSold,
      };

  /// THE BOOKS OF EVERY DEVICE SAY [expected], to the pound.
  Future<void> expectMoney(
    Map<String, int> expected, {
    List<SimDevice>? on,
    String when = '',
  }) async {
    for (final device in on ?? [sim.hub, c2, c3]) {
      expect(await SimShop.money(device.db), expected,
          reason: 'the books of ${device.name} $when');
    }
  }

  Future<void> blocksOf(int size) =>
      SettingsRepository(hub()).setInt(SettingsKeys.codeLeaseSize, size);

  Matcher refusedWith(HubOnlyReason reason) => throwsA(
        isA<HubOnlyException>().having((e) => e.reason, 'reason', reason),
      );

  // =========================================================================
  group('two versions of the app meet', () {
    /// A greeting sent to the real main device as an app would send it,
    /// with [change] — null = greeted, otherwise the refusal.
    Future<SyncRefusedException?> greet(
      SimDevice device,
      Map<String, Object?> change,
    ) async {
      final identity = await device.identity();
      final (clientEnd, hubEnd) = MemoryLink.pair();
      final serving = HubSession(
        db: hub(),
        link: hubEnd,
        host: sim.host,
        peerDeviceNo: identity.deviceNo,
      ).run();
      await clientEnd.send(SyncMessage.json(SyncMessageType.hello, {
        'v': SyncProtocol.version,
        'shop': SyncSchema.uuidText(identity.shopId),
        'no': identity.deviceNo,
        'install': identity.deviceId,
        'name': device.name,
        'app': Sim.appVersion,
        'schema': AppDatabase.schemaVersion,
        'cursor': 0,
        ...change,
      }));
      SyncRefusedException? refusal;
      await for (final message in clientEnd.messages) {
        if (message.type == SyncMessageType.refused) {
          final json = message.json;
          refusal =
              SyncRefusedException(SyncRefusal.parse(json['reason']), json);
        }
        break;
      }
      clientEnd.cut();
      await serving;
      return refusal;
    }

    /// The other end of a link as a main device that still runs app 1.4.2
    /// answers: whatever is said first is refused with "version". What
    /// was said.
    Future<Map<String, Object?>?> mainDeviceOf142(
      MemoryLink end, {
      required int expects,
      required int answers,
    }) async {
      Map<String, Object?>? said;
      await for (final message in end.messages) {
        if (message.type == expects) {
          said = message.json;
          await end.send(SyncMessage.json(answers, {
            'reason': SyncRefusal.version.name,
            'app': '1.4.2+10',
            'schema': AppDatabase.schemaVersion,
          }));
        }
        break;
      }
      return said;
    }

    test('this is app 1.4.3, protocol 13 (app 1.4.4: a replaced old main '
        'device hands in; app 1.4.5: permissions v2; app 1.4.6: a payment '
        'asks what the customer owes; app 2.0.0: stock; app 2.0.1: '
        'purchases; app 2.0.2: several places; app 2.0.4: the activity log; '
        'app 2.0.5: two suppliers that are one; app 2.0.6: orders)', () {
      expect(Sim.appVersion, '1.4.3+11');
      expect(SyncProtocol.version, 13);
      expect(AppDatabase.schemaVersion, 17);
    });

    test('app 1.4.2 (protocol 3) greets a 1.4.3 main device: "update the '
        'app" — it stays a device of the shop, and both go on selling',
        () async {
      final sugar = await shop.product(sim.hub, 'Sugar');
      await settle();
      expect(await greet(c2, const {}), isNull,
          reason: 'this version is greeted');

      final old = await greet(c2, const {'v': 3, 'app': '1.4.2+10'});
      expect(old, isNotNull, reason: 'app 1.4.2 is not greeted');
      expect(old!.reason, SyncRefusal.version);
      expect(old.details['app'], Sim.appVersion,
          reason: 'the main device says which version it runs');
      expect(old.details['handed_in'], isNull);
      // Still a device of the shop: not removed, not retired.
      expect(await DeviceRepository.activeCount(hub()), 3);
      expect(await Ops14d.isRetired(hub(), await no(c2)), isFalse);

      // BOTH SIDES STILL RECORD A SALE.
      await shop.sell(sim.hub, {sugar: 2});
      await shop.sell(c2, {sugar: 1});
      expect(await Ops14d.knowsItWasRemoved(c2.db), isFalse);
      expect(await SimShop.money(hub()), money(sales: 1, sold: 2000));
      expect(await SimShop.money(c2.db), money(sales: 1, sold: 1000));

      // The phone is updated: nothing was lost meanwhile.
      await settle();
      await expectMoney(money(sales: 2, sold: 3000));
    });

    test('a 1.4.3 device greets a 1.4.2 main device: refused with '
        '"version" — it is NOT taken for a removed device, keeps what it '
        'made, and goes on selling', () async {
      final sugar = await shop.product(sim.hub, 'Sugar');
      await settle();
      await shop.sell(c2, {sugar: 1});

      final (clientEnd, hubEnd) = MemoryLink.pair();
      final old = mainDeviceOf142(
        hubEnd,
        expects: SyncMessageType.hello,
        answers: SyncMessageType.refused,
      );
      SyncRefusedException? refusal;
      try {
        await ClientSession(
          db: c2.db,
          link: clientEnd,
          appVersion: Sim.appVersion,
          codeCipher: c2.cipher,
        ).run();
      } on SyncRefusedException catch (e) {
        refusal = e;
      }
      clientEnd.cut();
      final said = await old;
      expect(said, isNotNull, reason: 'the device greets first');
      expect(said!['v'], SyncProtocol.version);
      expect(said['app'], Sim.appVersion);
      expect(refusal, isNotNull);
      expect(refusal!.reason, SyncRefusal.version);
      expect(refusal.details['app'], '1.4.2+10',
          reason: 'the device can say which version the main device runs');

      // It is a device of the shop as before, with its sale still to send.
      expect(await Ops14d.knowsItWasRemoved(c2.db), isFalse);
      expect(await SyncRepository(c2.db).role(), DeviceRole.client);
      await shop.sell(c2, {sugar: 2});
      expect((await SyncRepository(c2.db).pendingUploads()).isEmpty, isFalse);
      await shop.sell(sim.hub, {sugar: 1});
      expect(await SimShop.money(c2.db), money(sales: 2, sold: 3000));

      // The main device is updated: everything arrives.
      await settle();
      await expectMoney(money(sales: 3, sold: 4000));
    });

    test('a phone with app 1.4.2 asks to join a 1.4.3 shop: "update the '
        'app" — it is not added, it keeps its data, and both sell',
        () async {
      final sugar = await shop.product(sim.hub, 'Sugar');
      final phone = await SimDevice.open(sim, 'Old phone');
      addTearDown(phone.close);
      await SyncRepository(phone.db).setDeviceName('Old phone');
      final tea = await shop.product(phone, 'Tea', price: 2500);
      final identity = await phone.identity();

      final (clientEnd, hubEnd) = MemoryLink.pair();
      final serving =
          HubSession(db: hub(), link: hubEnd, host: sim.host).run();
      SyncRefusedException? refusal;
      try {
        await JoinSession(clientEnd).request(PairRequest(
          installId: identity.deviceId,
          name: 'Old phone',
          publicKey: phone.publicKey,
          appVersion: '1.4.2+10',
          schemaVersion: AppDatabase.schemaVersion,
          model: 'sim',
          protocol: 3,
        ));
      } on SyncRefusedException catch (e) {
        refusal = e;
      }
      clientEnd.cut();
      await serving;
      expect(refusal, isNotNull, reason: 'app 1.4.2 is not added');
      expect(refusal!.reason, SyncRefusal.version);
      expect(refusal.details['app'], Sim.appVersion);
      expect(await DeviceRepository.activeCount(hub()), 3);
      expect(
        await hub().query('devices', where: 'name = ?', whereArgs: ['Old phone']),
        isEmpty,
      );

      await shop.sell(phone, {tea: 1});
      await shop.sell(sim.hub, {sugar: 1});
      expect(await SimShop.money(phone.db), money(sales: 1, sold: 2500));
      expect(await SimShop.money(hub()), money(sales: 1, sold: 1000));
    });

    test('a phone with app 1.4.3 asks to join a shop whose main device '
        'runs 1.4.2: refused with "version", the phone is what it was',
        () async {
      final phone = await SimDevice.open(sim, 'New phone');
      addTearDown(() => phone.close());
      await SyncRepository(phone.db).setDeviceName('New phone');
      final tea = await shop.product(phone, 'Tea', price: 2500);
      await shop.sell(phone, {tea: 2});
      final identity = await phone.identity();

      final (clientEnd, hubEnd) = MemoryLink.pair();
      final old = mainDeviceOf142(
        hubEnd,
        expects: SyncMessageType.pairRequest,
        answers: SyncMessageType.pairRefuse,
      );
      SyncRefusedException? refusal;
      try {
        await ShopJoiner(factory: databaseFactoryFfi, keys: phone.keys).join(
          live: phone.database,
          closeLive: phone.database.close,
          session: JoinSession(clientEnd),
          request: PairRequest(
            installId: identity.deviceId,
            name: 'New phone',
            publicKey: phone.publicKey,
            appVersion: Sim.appVersion,
            schemaVersion: AppDatabase.schemaVersion,
            model: 'sim',
          ),
          hubAddress: '192.168.1.2:48621',
          backupName: 'souqi-backup-test.souqi',
        );
      } on SyncRefusedException catch (e) {
        refusal = e;
      }
      clientEnd.cut();
      final said = await old;
      expect(said, isNotNull);
      expect(said!['v'], SyncProtocol.version);
      expect(refusal, isNotNull);
      expect(refusal!.reason, SyncRefusal.version);
      expect(refusal.details['app'], '1.4.2+10');

      // Its own shop, untouched — and it sells.
      expect(await SyncRepository(phone.db).role(), isNot(DeviceRole.client));
      await shop.sell(phone, {tea: 1});
      expect(await SimShop.money(phone.db), money(sales: 2, sold: 7500));
    });
  });

  // =========================================================================
  group('(a) a removed device comes back with everything it had not sent',
      () {
    test('a backlog of every kind of document: all of it on the main device '
        'exactly once, each shown to the owner, then the device is retired '
        'and refused — and the money is right on every device', () async {
      // ---- The shop ---------------------------------------------------------
      final sugar = await shop.product(sim.hub, 'Sugar');
      final tea = await shop.product(sim.hub, 'Tea', price: 2500);
      final ali = await shop.customer(sim.hub, 'Ali', phone: '0944 111 222');
      final rent = await SimShop.uuidOf(
        hub(),
        'expense_categories',
        await hub().insert('expense_categories', {
          'name': 'Rent',
          'created_at': DateTime.now().toUtc().millisecondsSinceEpoch,
        }),
      );
      await blocksOf(4);
      final card = await cards.product('Card 5000');
      await cards.load(card, 12);
      await settle();
      expect(await cards.canSell(c2, card), 4);
      final gone = await no(c2);
      final books = ShopBooks();

      // What Counter 2 made AND SENT: a sale on credit to Ali.
      final sent = await shop.sell(c2, {sugar: 2}, customer: ali, paid: 0);
      await settle();
      await expectMoney(money(sales: 1, sold: 2000, owed: 2000, ledger: 1));

      // ---- THE BACKLOG: nothing of this is ever sent -----------------------
      // That sale is voided (asked for while the main device was there).
      await shop.voidSale(c2, sent.uuid, reason: 'mistake', ownOnMainDevice: true);
      // A shift: opened, cash in and out, closed at the end.
      final shifts = ShiftRepository(c2.db);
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
      // A cash sale of two lines (4,500) and one sugar of it brought back.
      final cash = await shop.sell(c2, {sugar: 2, tea: 1});
      final back = await shop.returnOf(c2, cash.uuid, {0: 1});
      // Three sugar on credit to Ali (3,000); he pays 700; an old bill of
      // 450 is written on him by hand.
      final credit = await shop.sell(c2, {sugar: 3}, customer: ali, paid: 0);
      final receipt = await shop.pay(c2, ali, 700);
      await shop.lend(c2, ali, 450);
      // 300 of rent.
      await shop.spend(c2, rent, 300);
      // Two cards of its block (10,000).
      final soldCards = await cards.sell(c2, card, qty: 2);
      // A product it made, sold (1,200); a customer it made, sold to on
      // credit (2,500).
      final honey = await shop.product(c2, 'Honey', price: 1200);
      await shop.sell(c2, {honey: 1});
      final bob = await shop.customer(c2, 'Bob', phone: '0933 555 666');
      await shop.sell(c2, {tea: 1}, customer: bob, paid: 0);
      await shifts.close(
        shift.id,
        counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 9000)],
      );
      await books.note(c2);

      // What the device's own books say — and will say for good.
      final onTheDevice = money(
        sales: 5,
        sold: 4500 + 3000 + 10000 + 1200 + 2500,
        voided: 1,
        returns: 1,
        refunded: 1000,
        owed: (3000 - 700 + 450) + 2500,
        ledger: 6,
        expenses: 300,
        cashIn: 300,
        cashOut: 100,
        shifts: 1,
        counted: 9000,
        cardsSold: 2,
      );
      expect(await SimShop.money(c2.db), onTheDevice);

      // ---- THE OWNER REMOVES IT; the shop goes on without it ---------------
      expect(await Ops14d.removeDevice(sim, c2), gone);
      await shop.sell(sim.hub, {tea: 1});
      await shop.sell(c3, {sugar: 2});
      await shop.sell(c3, {sugar: 1}, customer: ali, paid: 0);
      await books.note(sim.hub);
      await books.note(c3);
      await settle([c3]);
      await expectMoney(
        money(sales: 4, sold: 2000 + 2500 + 2000 + 1000, owed: 3000, ledger: 2),
        on: [sim.hub, c3],
        when: 'while the removed device is away',
      );

      // ---- IT COMES BACK ---------------------------------------------------
      final handIn = await sim.sync(c2);
      expect(handIn.refused, SyncRefusal.revoked);
      expect(handIn.handedIn, isTrue,
          reason: Ops14d.waits(
            Feature14d.handIn,
            'a removed device is let in to hand in what it had not sent '
            '(the refusal said ${handIn.refusal})',
          ));
      expect(handIn.changed, 0,
          reason: 'no row of the shop goes down to a removed device');

      // EVERYTHING IS THERE, ONCE, AS IT WAS MADE.
      await books.expectOnMainDevice(sim, when: 'after the hand-in');
      for (final (table, number) in const [
        ('invoices', 'invoice_no'),
        ('invoice_returns', 'return_no'),
        ('shifts', 'shift_no'),
      ]) {
        expect(
          await hub().rawQuery('SELECT $number FROM $table '
              'GROUP BY $number HAVING COUNT(*) > 1'),
          isEmpty,
          reason: '$table: every number once',
        );
      }
      expect(await SimShop.row(sim.hub, 'products', honey), isNotNull);
      expect(await SimShop.row(sim.hub, 'customers', bob), isNotNull);
      expect(await shop.owes(sim.hub, ali), 3000 - 700 + 450 + 1000);
      expect(await shop.owes(sim.hub, bob), 2500);
      final afterwards = money(
        sales: 5 + 3,
        sold: 21200 + 2500 + 2000 + 1000,
        voided: 1,
        returns: 1,
        refunded: 1000,
        owed: 3750 + 2500,
        ledger: 7,
        expenses: 300,
        cashIn: 300,
        cashOut: 100,
        shifts: 1,
        counted: 9000,
        cardsSold: 2,
      );
      expect(await SimShop.money(hub()), afterwards);

      // THE OWNER SEES EVERY DOCUMENT, each once.
      final items = await Ops14d.handedIn(hub(), gone);
      final kinds = <String, int>{};
      for (final item in items) {
        expect(item.details['device_name'], 'Counter 2');
        final kind = '${item.details['kind']}';
        kinds[kind] = (kinds[kind] ?? 0) + 1;
      }
      expect(kinds, {
        'sale': 5,
        'return': 1,
        'void': 1,
        'payment': 1,
        'debt': 1,
        'expense': 1,
        'shift': 1,
      });
      Iterable<AuditEntry> of(String kind) =>
          items.where((item) => item.details['kind'] == kind);
      expect(
        [for (final item in of('sale')) item.details['amount']]..sort(),
        [1200, 2500, 3000, 4500, 10000],
      );
      expect(
        of('sale').singleWhere((item) => item.details['amount'] == 3000).details,
        allOf(
          containsPair('invoice_no', credit.invoiceNo),
          containsPair('customer', 'Ali'),
        ),
      );
      expect(
        of('sale').singleWhere((item) => item.details['cards'] != null).details,
        allOf(containsPair('amount', 10000), containsPair('cards', 2)),
        reason: 'the cards ride on their sale',
      );
      expect(of('return').single.details['return_no'], back.returnNo);
      expect(of('return').single.details['amount'], 1000);
      expect(of('void').single.details['invoice_no'], sent.invoiceNo);
      expect(
        of('payment').single.details,
        allOf(
          containsPair('amount', 700),
          containsPair('receipt_no', receipt.receiptNo),
          containsPair('customer', 'Ali'),
        ),
      );
      expect(of('debt').single.details['amount'], 450);
      expect(of('expense').single.details['amount'], 300);

      // RETIRED: the main device keeps nothing for it, and says so once.
      expect(await Ops14d.isRetired(hub(), gone), isTrue);
      expect(await Ops14d.handInOpen(hub(), gone), isFalse);
      expect(await SyncReceiver.waitingCount(hub(), gone), 0);
      expect(await notes(AuditAction.deviceHandIn), hasLength(1));

      // A SECOND CONNECTION IS REFUSED and changes nothing.
      final again = await sim.sync(c2);
      expect(again.refused, SyncRefusal.revoked);
      expect(again.pushed, 0);
      expect(await SimShop.money(hub()), afterwards);
      expect(await Ops14d.handedIn(hub(), gone), hasLength(items.length));
      expect(await notes(AuditAction.deviceHandIn), hasLength(1));

      // THE DEVICE KNOWS, and sells nothing more — also after a restart.
      expect(await Ops14d.knowsItWasRemoved(c2.db), isTrue);
      expect(await SyncOutbox(c2.db).isEmpty, isTrue);
      await expectLater(shop.sell(c2, {sugar: 1}), throwsA(anything));
      await c2.restart();
      await expectLater(shop.sell(c2, {sugar: 1}), throwsA(anything));
      expect(await SimShop.money(c2.db), onTheDevice);

      // The cards: sold once, on the device's own invoice.
      cards.expectNeverTwice();
      await cards.expectOneOwner([sim.hub, c3]);
      expect(await cards.soldOnTheBooks(), soldCards.toSet());
      expect(await notes(AuditAction.codeSoldTwice), isEmpty);

      // THE OTHER DEVICE GETS ALL OF IT, and the owner answers with one
      // tap.
      await settle([c3]);
      expect(await Ops14d.keepAllHandedIn(hub(), gone), items.length);
      expect(await Ops14d.handedIn(hub(), gone), isEmpty);
      await settle([c3]);
      await expectMoney(afterwards, on: [sim.hub, c3], when: 'at the end');
      expect(await SimShop.money(c2.db), onTheDevice);
      expect((await sim.sync(c2)).refused, SyncRefusal.revoked);
    });
  });

  // =========================================================================
  group('(b) a lost device had sold cards of its block', () {
    late String card;
    late int lost;
    late List<String> soldOnThePhone;

    /// Twelve cards, blocks of four: the main device keeps four. Counter 2
    /// sells three of its four with nobody on the line, and is lost.
    setUp(() async {
      await blocksOf(4);
      card = await cards.product('Card 5000');
      await cards.load(card, 12);
      await settle();
      lost = await no(c2);
      expect(await cards.census(card), {
        'pool': 4,
        'device:$lost': 4,
        'device:${await no(c3)}': 4,
      });
      soldOnThePhone = [
        ...await cards.sell(c2, card),
        ...await cards.sell(c2, card, qty: 2),
      ];
      expect(await SimShop.money(c2.db),
          money(sales: 2, sold: 15000, cardsSold: 3));
      await Ops14d.removeDevice(sim, c2);
      expect((await cards.census(card))['frozen:$lost'], 4);
    });

    Future<void> comesBack() async {
      final result = await sim.sync(c2);
      expect(result.refused, SyncRefusal.revoked);
      expect(result.handedIn, isTrue,
          reason: Ops14d.waits(
            Feature14d.handIn,
            'the lost phone hands in its card sales '
            '(the refusal said ${result.refusal})',
          ));
    }

    test('KEPT FROZEN: nobody sells its cards meanwhile; found again, its '
        'sales arrive, no card was sold twice, and what it had not sold is '
        'safe to release', () async {
      await CodeLeases(hub()).keepFrozen(lost, approvedBy: 'Owner');
      // The main device sells its own four and has no more.
      for (var i = 0; i < 4; i++) {
        await cards.sell(sim.hub, card);
      }
      expect(await cards.trySell(sim.hub, card), 0,
          reason: 'frozen cards are nobody\'s to sell');
      await cards.sell(c3, card);
      await settle([c3]);
      await expectMoney(money(sales: 5, sold: 25000, cardsSold: 5),
          on: [sim.hub, c3]);

      await comesBack();
      cards.expectNeverTwice();
      expect(await notes(AuditAction.codeSoldTwice), isEmpty);
      expect(await cards.soldOnTheBooks(), cards.handedOut.keys.toSet());
      expect(await cards.soldOnTheBooks(), containsAll(soldOnThePhone));
      expect(await cards.census(card), {
        'sold': 8,
        'frozen:$lost': 1,
        'device:${await no(c3)}': 3,
      });
      final items = await Ops14d.handedIn(hub(), lost);
      expect(
        [for (final item in items) item.details['cards']]..sort(),
        [1, 2],
        reason: 'two sales handed in, with their cards',
      );
      expect(
        [for (final item in items) item.details['amount']]..sort(),
        [5000, 10000],
      );

      // The one card it had not sold: the phone is retired and sells
      // nothing, so the owner can take it back — and it is sold once.
      await expectLater(cards.sell(c2, card), throwsA(anything));
      await CodeLeases(hub()).releaseFrozen(lost, approvedBy: 'Owner');
      expect((await cards.census(card))['pool'], 1);
      await cards.sell(sim.hub, card);
      cards.expectNeverTwice();
      await cards.expectOneOwner([sim.hub, c3]);
      await settle([c3]);
      await expectMoney(
        money(sales: 2 + 4 + 1 + 1, sold: 45000, cardsSold: 9),
        on: [sim.hub, c3],
      );
      expect(await SimShop.money(c2.db),
          money(sales: 2, sold: 15000, cardsSold: 3));
    });

    test('RELEASED TOO EARLY AND SOLD AGAIN: found again, its sales arrive '
        'all the same — both sales of each card stand, the money of both '
        'is counted, and the owner is told of every card', () async {
      await CodeLeases(hub()).releaseFrozen(lost, approvedBy: 'Owner');
      expect(await cards.census(card), {
        'pool': 8,
        'device:${await no(c3)}': 4,
      });
      // The main device sells all eight: three of them a second time.
      for (var i = 0; i < 8; i++) {
        await cards.sell(sim.hub, card);
      }
      expect(cards.soldTwice.keys.toSet(), soldOnThePhone.toSet());
      await settle([c3]);

      await comesBack();
      // BOTH SALES STAND: nothing was voided, every pound is in the books.
      final afterwards = money(
        sales: 2 + 8,
        sold: 15000 + 40000,
        // A code is one row: sold, whoever sold it first.
        cardsSold: 8,
      );
      expect(await SimShop.money(hub()), afterwards);
      // THE OWNER IS TOLD, once for each card.
      expect(await notes(AuditAction.codeSoldTwice), hasLength(3));
      expect(await asked(AuditAction.codeSoldTwice), hasLength(3));
      expect(await Ops14d.handedIn(hub(), lost), hasLength(2));
      expect(await cards.census(card), {
        'sold': 8,
        'device:${await no(c3)}': 4,
      });
      await cards.expectOneOwner([sim.hub, c3]);

      // Told again, noted once.
      expect((await sim.sync(c2)).refused, SyncRefusal.revoked);
      expect(await notes(AuditAction.codeSoldTwice), hasLength(3));
      await settle([c3]);
      await expectMoney(afterwards, on: [sim.hub, c3]);
      expect(await SimShop.money(c2.db),
          money(sales: 2, sold: 15000, cardsSold: 3));
    });
  });

  // =========================================================================
  group('(c) two devices made the same customer', () {
    late String sugar;
    late String card;
    late String first; // made on Counter 2, reaches the main device first
    late String twin; // made on Counter 3
    late String account;
    late SimSale firstSale;
    late SimSale twinSale;

    /// Counter 2 writes Abu Ahmad down and sells to him on credit (3,000).
    /// Counter 3, not knowing, writes him down again — the same phone,
    /// typed another way — sells to him on credit (2,000), takes 500 from
    /// him and sells him a card for cash. Counter 2 reaches the main
    /// device first.
    setUp(() async {
      sugar = await shop.product(sim.hub, 'Sugar');
      await blocksOf(4);
      card = await cards.product('Card 5000');
      await cards.load(card, 12);
      await settle();
      first = await shop.customer(c2, 'Abu Ahmad', phone: '0944 123 456');
      firstSale = await shop.sell(c2, {sugar: 3}, customer: first, paid: 0);
      twin = await shop.customer(c3, 'abu ahmad', phone: '0944-123-456');
      twinSale = await shop.sell(c3, {sugar: 2}, customer: twin, paid: 0);
      await shop.pay(c3, twin, 500);
      await cards.sell(c3, card, customer: twin);
      expect((await sim.sync(c2)).caughtUp, isTrue);
      await settle();
      // His line of the internet is written on the second one.
      account = await shop.account(sim.hub, twin, '7788');
      await settle();
    });

    /// Who everything belongs to, and what each owes, as [device] holds
    /// it — by what is the same on every device.
    Future<Map<String, Object?>> picture(SimDevice device) async {
      Future<Map<String, String?>> owners(String table, String column) async =>
          {
            for (final row in await device.db.rawQuery(
              'SELECT t.uuid AS row, c.uuid AS customer FROM $table t '
              'LEFT JOIN customers c ON c.id = t.$column '
              'WHERE t.$column IS NOT NULL',
            ))
              SyncSchema.uuidText(row['row']):
                  row['customer'] == null
                      ? null
                      : SyncSchema.uuidText(row['customer']),
          };
      return {
        'owes': await SimShop.balances(device.db),
        'active': {
          for (final row
              in await device.db.query('customers', columns: ['uuid', 'is_active']))
            SyncSchema.uuidText(row['uuid']): row['is_active'],
        },
        'invoices': await owners('invoices', 'customer_id'),
        'accounts': await owners('customer_accounts', 'customer_id'),
        'cards': await owners('voucher_codes', 'sold_customer_id'),
      };
    }

    Future<List<AuditEntry>> theQuestion() async {
      final items = await asked(AuditAction.syncCustomerTwin);
      expect(items, hasLength(1),
          reason: Ops14d.waits(
            Feature14d.customerMerge,
            'the owner is asked whether the two are one',
          ));
      return items;
    }

    final apart = {
      'sales': 3,
      'sold': 3000 + 2000 + 5000,
      'owed': 3000 + 1500,
      'ledger': 3,
      'cards': 1,
    };

    Map<String, int> shopMoney(Map<String, int> some) => {...money(), ...some};

    test('the owner is asked once, with both of them; nothing is merged by '
        'itself; "they are two people" leaves both as they are', () async {
      final item = (await theQuestion()).single;
      expect(item.details['row'], twin, reason: 'the one that arrived');
      expect(item.details['other'], first, reason: 'the one that was here');
      expect(item.details['device'], await no(c3));
      for (final device in [sim.hub, c2, c3]) {
        expect(await shop.owes(device, first), 3000, reason: device.name);
        expect(await shop.owes(device, twin), 1500, reason: device.name);
      }
      await expectMoney(shopMoney(apart));

      // Asked once, whatever comes afterwards.
      await sim.hub.restart();
      await shop.sell(c3, {sugar: 1}, customer: twin, paid: 0);
      await settle();
      expect(await notes(AuditAction.syncCustomerTwin), hasLength(1));

      final was = await picture(sim.hub);
      await Ops14d.answerTwin(hub(), item, merge: false);
      expect(await asked(AuditAction.syncCustomerTwin), isEmpty);
      await settle();
      for (final device in [sim.hub, c2, c3]) {
        expect(await picture(device), was, reason: device.name);
      }
      expect(await Ops14d.mergedCustomers(hub()), isEmpty);
      expect(await notes(AuditAction.customerMerge), isEmpty);
      await expectMoney(shopMoney({
        ...apart,
        'sales': 4,
        'sold': 11000,
        'owed': 5500,
        'ledger': 4,
      }));
    });

    test('"they are one": one tap — the one that was here first keeps the '
        'balance, the invoices, the card and the account of both, on every '
        'device; and a device that did not know yet still sells to the '
        'other one: that money lands on the kept one too', () async {
      await Ops14d.answerTwin(
        hub(),
        (await theQuestion()).single,
        merge: true,
      );
      expect(await asked(AuditAction.syncCustomerTwin), isEmpty);
      expect(await notes(AuditAction.customerMerge), hasLength(1));
      expect(await Ops14d.mergedCustomers(hub()), {twin: first});

      // Counter 3 has not heard of it, and sells to "its" customer.
      final late = await shop.sell(c3, {sugar: 1}, customer: twin, paid: 0);

      // ---- The merge, where it has arrived --------------------------------
      await settle([c2]);
      for (final device in [sim.hub, c2]) {
        final reason = device.name;
        expect(await shop.owes(device, first), 3000 + 1500, reason: reason);
        expect(await shop.owes(device, twin), 0, reason: reason);
        final kept = await SimShop.idOf(device, 'customers', first);
        final gone = (await SimShop.row(device, 'customers', twin))!;
        expect(gone['is_active'], 0, reason: reason);
        expect((await SimShop.row(device, 'customers', first))!['is_active'], 1);
        for (final (uuid, number) in [
          (firstSale.uuid, firstSale.invoiceNo),
          (twinSale.uuid, twinSale.invoiceNo),
          (cards.last.uuid, cards.last.invoiceNo),
        ]) {
          expect(
            (await SimShop.row(device, 'invoices', uuid))!['customer_id'],
            kept,
            reason: '$reason: invoice $number',
          );
        }
        expect(
          (await SimShop.row(device, 'customer_accounts', account))!['customer_id'],
          kept,
          reason: reason,
        );
        expect(
          await device.db.query('voucher_codes',
              where: 'sold_customer_id = ?', whereArgs: [kept]),
          hasLength(1),
          reason: '$reason: the card he bought',
        );
        // THE LEDGER IS NEVER RE-POINTED: what was written on the other
        // one stays there, and one entry brings it to zero.
        final entries = await device.db.query(
          'debt_transactions',
          columns: ['type', 'direction', 'amount_base_minor'],
          where: 'customer_id = ?',
          whereArgs: [gone['id']],
          orderBy: 'id',
        );
        expect([for (final e in entries) e['type']],
            ['DEBT', 'PAYMENT', 'ADJUSTMENT'], reason: reason);
        expect(entries.last['direction'], -1);
        expect(entries.last['amount_base_minor'], 1500);
        await expectMoney(
          shopMoney({...apart, 'ledger': 5}),
          on: [device],
          when: 'after the merge',
        );
      }

      // ---- The late sale ---------------------------------------------------
      await settle();
      for (final device in [sim.hub, c2, c3]) {
        expect(await shop.owes(device, first), 4500 + 1000,
            reason: '${device.name}: money never stays on the switched-off '
                'twin');
        expect(await shop.owes(device, twin), 0, reason: device.name);
        expect(
          (await SimShop.row(device, 'invoices', late.uuid))!['customer_id'],
          await SimShop.idOf(device, 'customers', first),
          reason: device.name,
        );
      }
      await ShopBooks.expectMergedAreEmpty(sim, [c2, c3]);
      await expectMoney(shopMoney({
        'sales': 4,
        'sold': 11000,
        'owed': 5500,
        // Three of before, the pair of the merge, the late sale and the
        // pair that moved it.
        'ledger': 3 + 2 + 1 + 2,
        'cards': 1,
      }));
    });

    test('UNDO puts back exactly what the merge moved, on every device — '
        'and they can be merged again', () async {
      final was = {
        for (final device in [sim.hub, c2, c3])
          device.name: await picture(device),
      };
      await Ops14d.answerTwin(
        hub(),
        (await theQuestion()).single,
        merge: true,
      );
      await settle();
      expect(await picture(sim.hub), isNot(was['hub']));
      expect(await Ops14d.undoableMerges(hub()), [twin]);

      await Ops14d.undoCustomerMerge(
        hub(),
        (await SimShop.idOf(sim.hub, 'customers', twin))!,
      );
      await settle();
      for (final device in [sim.hub, c2, c3]) {
        expect(await picture(device), was[device.name],
            reason: '${device.name}: as before the merge');
        expect(await shop.owes(device, first), 3000);
        expect(await shop.owes(device, twin), 1500);
      }
      expect(await Ops14d.mergedCustomers(hub()), isEmpty);
      expect(await Ops14d.undoableMerges(hub()), isEmpty);
      expect(await notes(AuditAction.customerMergeUndo), hasLength(1));
      // No entry was taken out of the ledger: the pair of the merge and
      // the pair that takes it back.
      await expectMoney(shopMoney({...apart, 'ledger': 3 + 2 + 2}));

      // Merged again, by hand this time.
      await Ops14d.mergeCustomers(
        hub(),
        keepId: (await SimShop.idOf(sim.hub, 'customers', first))!,
        mergeId: (await SimShop.idOf(sim.hub, 'customers', twin))!,
      );
      await settle();
      for (final device in [sim.hub, c2, c3]) {
        expect(await shop.owes(device, first), 4500, reason: device.name);
        expect(await shop.owes(device, twin), 0, reason: device.name);
      }
      await ShopBooks.expectMergedAreEmpty(sim, [c2, c3]);
      await expectMoney(shopMoney({...apart, 'ledger': 3 + 2 + 2 + 2}));
    });

    test('the same name with no phone on either is asked about too; the '
        'same name where one has a phone is not', () async {
      await Ops14d.answerTwin(
        hub(),
        (await theQuestion()).single,
        merge: false,
      );
      expect(normalizeName('Um Khaled'), normalizeName('um  KHALED'));
      final here = await shop.customer(c2, 'Um Khaled');
      final there = await shop.customer(c3, 'um  KHALED');
      await shop.customer(c2, 'Abu Samer', phone: '0955 000 111');
      await shop.customer(c3, 'Abu Samer');
      expect((await sim.sync(c2)).caughtUp, isTrue);
      await settle();
      final items = await asked(AuditAction.syncCustomerTwin);
      expect(items, hasLength(1));
      expect(items.single.details['row'], there);
      expect(items.single.details['other'], here);
    });
  });

  // =========================================================================
  group('(d) one account is renewed on two devices while apart', () {
    late String adsl;
    late String ahmad;
    late String account;

    // The dates the account had before anybody renewed it, and three
    // renewals in the order of their dates.
    final now = DateTime.now();
    final lastBefore = now.subtract(const Duration(days: 40));
    final dueBefore = nextDueAfter(lastBefore, 30);
    final t0 = now.subtract(const Duration(hours: 3));
    final t1 = now.subtract(const Duration(hours: 2));
    final t2 = now.subtract(const Duration(hours: 1));

    int ms(DateTime at) => at.toUtc().millisecondsSinceEpoch;

    /// What a sale alone writes: due one period after the day of the sale.
    int plain(DateTime at) => ms(nextDueAfter(at, 30));

    /// ONE PERIOD PER PAYMENT: a renewal made without knowing of the one
    /// before it adds one more period to the day the account was already
    /// paid until.
    int extended(DateTime at, int paidUntil) {
      final until = DateTime.fromMillisecondsSinceEpoch(paidUntil, isUtc: true);
      return ms(nextDueAfter(until.isAfter(at) ? until : at, 30));
    }

    setUp(() async {
      adsl = await shop.product(
        sim.hub,
        'ADSL 4 Mbps',
        price: 35000,
        service: true,
      );
      ahmad = await shop.customer(sim.hub, 'Ahmad', phone: '0944 123 456');
      account = await shop.account(
        sim.hub,
        ahmad,
        '0011-2233',
        lastRenewalAt: lastBefore,
        nextDueAt: dueBefore,
      );
      await settle();
    });

    Future<SimSale> renew(SimDevice device, DateTime at, {String? what}) =>
        shop.sell(
          device,
          {adsl: 1},
          customer: ahmad,
          account: what ?? account,
          at: at,
        );

    Future<void> expectAccount(int last, int? due, {String when = ''}) async {
      for (final device in [sim.hub, c2, c3]) {
        final row = (await SimShop.row(device, 'customer_accounts', account))!;
        expect(row['last_renewal_at'], last,
            reason: '${device.name}: last renewal $when');
        expect(row['next_due_at'], due, reason: '${device.name}: due $when');
        await ShopBooks.expectRenewalChains(device.db,
            when: '${device.name} $when');
      }
    }

    Future<void> voidOnMainDevice(SimSale sale) =>
        shop.voidSale(sim.hub, sale.uuid, reason: 'paid twice');

    test('a counter makes an account and renews it with nobody on the '
        'line', () async {
      final own = await shop.account(c2, ahmad, '7788');
      final sale = await renew(c2, t1, what: own);
      expect(sale.totalMinor, 35000);
      await settle();
      for (final device in [sim.hub, c2, c3]) {
        final row = (await SimShop.row(device, 'customer_accounts', own))!;
        expect(row['last_renewal_at'], ms(t1), reason: device.name);
        expect(row['next_due_at'], plain(t1), reason: device.name);
      }
      expect(await ReviewList(hub()).count(), 0);
      await expectMoney(money(sales: 1, sold: 35000));
    });

    test('both sales stand, the account is extended once for each payment, '
        'the owner is told once — and voiding one of them afterwards '
        'leaves exactly the other', () async {
      final first = await renew(c2, t1);
      final second = await renew(c3, t2);
      await settle();

      await expectMoney(money(sales: 2, sold: 70000));
      await expectAccount(ms(t2), extended(t2, plain(t1)),
          when: 'after both arrived');
      for (final device in [sim.hub, c2, c3]) {
        final a = (await SimShop.row(device, 'invoices', first.uuid))!;
        final b = (await SimShop.row(device, 'invoices', second.uuid))!;
        expect(a['voided_at'], isNull);
        expect(b['voided_at'], isNull);
        // The later sale remembers the dates the first one left.
        expect(a['prev_last_renewal_at'], ms(lastBefore));
        expect(a['prev_next_due_at'], ms(dueBefore));
        expect(b['prev_last_renewal_at'], ms(t1));
        expect(b['prev_next_due_at'], plain(t1));
      }
      final told = await asked(AuditAction.syncDoubleRenewal);
      expect(told, hasLength(1),
          reason: Ops14d.waits(
            Feature14d.doubleRenewal,
            'the owner reads that the account was paid for twice',
          ));
      expect(ReviewList.canRestore(told.single), isFalse,
          reason: 'nothing to put right: both payments were taken');
      await ReviewList(hub()).keep(told.single, approvedBy: 'Owner');
      expect(await ReviewList(hub()).count(), 0);

      // Nothing happens a second time.
      await sim.hub.restart();
      await settle();
      expect(await notes(AuditAction.syncDoubleRenewal), hasLength(1));
      await expectAccount(ms(t2), extended(t2, plain(t1)), when: 'at rest');

      // THE LATER ONE IS VOIDED: the account is where the first left it.
      await voidOnMainDevice(second);
      await settle();
      await expectAccount(ms(t1), plain(t1), when: 'after voiding the later');
      await expectMoney(money(sales: 1, sold: 35000, voided: 1));
      // …and the first one too: the dates from before both.
      await voidOnMainDevice(first);
      await settle();
      await expectAccount(ms(lastBefore), ms(dueBefore),
          when: 'after voiding both');
      await expectMoney(money(voided: 2));
    });

    test('voiding the FIRST of the two: the extra period goes, the account '
        'is where the later sale alone would have left it', () async {
      final first = await renew(c2, t1);
      final second = await renew(c3, t2);
      // The later one reaches the main device first.
      expect((await sim.sync(c3)).caughtUp, isTrue);
      await settle();
      await expectAccount(ms(t2), extended(t2, plain(t1)));

      await voidOnMainDevice(first);
      await settle();
      await expectAccount(ms(t2), plain(t2), when: 'after voiding the first');
      for (final device in [sim.hub, c2, c3]) {
        final row = (await SimShop.row(device, 'invoices', second.uuid))!;
        expect(row['prev_last_renewal_at'], ms(lastBefore), reason: device.name);
        expect(row['prev_next_due_at'], ms(dueBefore), reason: device.name);
      }
      await expectMoney(money(sales: 1, sold: 35000, voided: 1));
    });

    test('three devices: three payments, three periods', () async {
      await renew(sim.hub, t0);
      await renew(c2, t1);
      await renew(c3, t2);
      await settle();
      await expectAccount(
        ms(t2),
        extended(t2, extended(t1, plain(t0))),
        when: 'after all three',
      );
      expect(await notes(AuditAction.syncDoubleRenewal), hasLength(2));
      expect(await notes(AuditAction.syncConflict), isEmpty,
          reason: 'not also "two devices changed the same account"');
      await expectMoney(money(sales: 3, sold: 105000));
    });
  });

  // =========================================================================
  group('(e) a sale is corrected on a device that did not make it', () {
    late String sugar;
    late String tea;
    late String ali;

    setUp(() async {
      sugar = await shop.product(sim.hub, 'Sugar');
      tea = await shop.product(sim.hub, 'Tea', price: 2500);
      ali = await shop.customer(sim.hub, 'Ali', phone: '0944 111 222');
      await settle();
    });

    /// The papers somebody is still given: as the main device keeps them,
    /// and as a counter would name them at its next greeting.
    Future<List<String>> claimsOn(SimDevice device) async => device == sim.hub
        ? (await SyncStore(device.db).readPrefix(CorrectionClaims.prefix))
            .keys
            .toList()
        : CorrectionClaims.held(device.db);

    test('Counter 2 voids Counter 3\'s sale on credit and takes back part '
        'of its cash sale; the main device voids Counter 2\'s — each once, '
        'everywhere', () async {
      final onCredit = await shop.sell(c3, {sugar: 2}, customer: ali, paid: 0);
      final forCash = await shop.sell(c3, {sugar: 2, tea: 1});
      final ofCounter2 = await shop.sell(c2, {tea: 1});
      await settle();
      await expectMoney(
          money(sales: 3, sold: 2000 + 4500 + 2500, owed: 2000, ledger: 1));

      // ---- A void of another device's sale --------------------------------
      await shop.voidSale(c2, onCredit.uuid, reason: 'wrong customer');
      await settle();
      for (final device in [sim.hub, c2, c3]) {
        final row = (await SimShop.row(device, 'invoices', onCredit.uuid))!;
        expect(row['voided_at'], isNotNull, reason: device.name);
        expect(await shop.owes(device, ali), 0, reason: device.name);
      }
      await expectMoney(
        // ONE reversal of its debt.
        money(sales: 2, sold: 7000, voided: 1, ledger: 2),
        when: 'after the void',
      );

      // ---- A return from another device's sale ----------------------------
      final back = await shop.returnOf(c2, forCash.uuid, {0: 1});
      expect(back.returnNo ~/ SyncSchema.numberSpan, await no(c2),
          reason: 'the return is a paper of the device that made it');
      await settle();
      await expectMoney(
        money(sales: 2, sold: 7000, voided: 1, ledger: 2, returns: 1, refunded: 1000),
        when: 'after the return',
      );

      // ---- The main device voids a counter's sale -------------------------
      await shop.voidSale(sim.hub, ofCounter2.uuid);
      await settle();
      await expectMoney(
        money(sales: 1, sold: 4500, voided: 2, ledger: 2, returns: 1, refunded: 1000),
        when: 'at the end',
      );
      // Nobody is left holding anything.
      for (final device in [sim.hub, c2, c3]) {
        expect(await claimsOn(device), isEmpty, reason: device.name);
      }
      expect(await notes(AuditAction.syncConflict), isEmpty);
    });

    test('two devices at the same invoice: the second is told who is at '
        'it, the main device leaves it alone too — until the first lets go',
        () async {
      final sale = await shop.sell(c3, {sugar: 2, tea: 1});
      await settle();

      expect(await Ops14d.claimInvoice(sim, c2, sale.uuid), isNull,
          reason: Ops14d.waits(
            Feature14d.corrections,
            'a counter is given another device\'s invoice to correct',
          ));
      expect(await Ops14d.invoiceClaimHolder(hub(), sale.uuid), await no(c2));
      // Its own maker asks: told that somebody is at it.
      expect(
        await Ops14d.claimInvoice(sim, c3, sale.uuid),
        startsWith('held'),
      );
      await expectLater(
        shop.voidSale(c3, sale.uuid),
        throwsA(isA<CorrectionNotNow>()),
      );
      // The main device does not correct it under the counter's hands.
      await expectLater(
        shop.voidSale(sim.hub, sale.uuid),
        refusedWith(HubOnlyReason.beingCorrected),
      );
      await expectMoney(money(sales: 1, sold: 4500));

      // The cashier stops half-way: free again.
      await Ops14d.letGoOfInvoice(sim, c2, sale.uuid);
      await Ops14d.hangUp(c2);
      expect(await Ops14d.invoiceClaimHolder(hub(), sale.uuid), isNull);
      await shop.voidSale(c3, sale.uuid);
      await settle();
      await expectMoney(money(voided: 1));
      for (final device in [sim.hub, c2, c3]) {
        expect(await claimsOn(device), isEmpty, reason: device.name);
      }
    });

    test('REFUSED BEFORE ANYTHING when the main device is away: another '
        'device\'s sale, and its own once the main device has it — nothing '
        'is written; its own unsent sale it corrects freely', () async {
      final others = await shop.sell(c3, {sugar: 2, tea: 1});
      final own = await shop.sell(c2, {sugar: 1}, customer: ali, paid: 0);
      await settle();
      await Ops14d.hangUp(c2);
      final before = money(sales: 2, sold: 5500, owed: 1000, ledger: 1);

      final fix = InvoiceCorrectionRepository(c2.db, codeCipher: c2.cipher);
      for (final sale in [others, own]) {
        final id = (await SimShop.idOf(c2, 'invoices', sale.uuid))!;
        expect(await Ops14d.invoiceNeedsClaim(c2.db, id), sale.uuid);
        expect(await fix.clientRefusal(id), HubOnlyReason.needsHub,
            reason: 'the screen says "connect to the main device" for '
                'invoice ${sale.invoiceNo}');
        // The flow never gets as far as the reason and the PIN…
        await expectLater(
          shop.voidSale(c2, sale.uuid, connected: false),
          throwsA(isA<CorrectionNotNow>()),
        );
        await expectLater(
          shop.returnOf(c2, sale.uuid, {0: 1}, connected: false),
          throwsA(isA<CorrectionNotNow>()),
        );
        // …and the transaction itself refuses whoever gets there anyway.
        await expectLater(
          fix.voidInvoice(id, reason: 'x'),
          refusedWith(HubOnlyReason.needsHub),
        );
      }
      expect(await SyncOutbox(c2.db).isEmpty, isTrue,
          reason: 'nothing was written');
      expect(await claimsOn(c2), isEmpty);
      expect(await SimShop.money(c2.db), before);

      // A sale the main device has not seen is this device's alone.
      final unsent = await shop.sell(c2, {tea: 1});
      await shop.voidSale(c2, unsent.uuid, connected: false);
      await settle();
      await expectMoney({...before, 'voided': 1});
    });

    test('A CARD SALE: voided on its seller the card is its own again; '
        'taken back as used on another counter it is never sold again; '
        'voided on another counter it is the main device\'s — and at no '
        'moment can two devices sell one card', () async {
      await blocksOf(4);
      final card = await cards.product('Card 5000');
      await cards.load(card, 12);
      await settle();
      Future<void> laws(String when) async {
        cards.expectNeverTwice();
        await cards.expectOneOwner([sim.hub, c2, c3]);
        final census = await cards.census(card);
        expect(census.values.fold<int>(0, (a, b) => a + b), 12,
            reason: 'every card is somewhere $when: $census');
      }

      // ---- On its seller, before the main device ever saw the sale --------
      final two = await cards.sell(c2, card, qty: 2);
      final voided = cards.last;
      await cards.takeBack(c2, voided,
          voidIt: true, toShelf: true, connected: false);
      expect(await cards.sellable(c2), containsAll(two),
          reason: Ops14d.waits(
            Feature14d.cardCorrections,
            'the cards are back in the seller\'s own block',
          ));
      expect(await cards.canSell(c2, card), 4);
      await laws('after the seller voided its sale');
      await settle();
      await laws('at rest');
      for (final device in [sim.hub, c3]) {
        expect((await cards.sellable(device)).intersection(two.toSet()), isEmpty,
            reason: device.name);
      }
      await expectMoney(money(voided: 1));

      // ---- Taken back as USED on another counter --------------------------
      final one = await cards.sell(c2, card);
      final returned = cards.last;
      await settle();
      await cards.takeBack(c3, returned, toShelf: false);
      await laws('after the return');
      await settle();
      await laws('at rest');
      expect((await cards.census(card))['void'], 1);
      for (final device in [sim.hub, c2, c3]) {
        expect(await cards.sellable(device), isNot(contains(one.single)),
            reason: '${device.name}: a used card is never sold again');
      }
      await expectMoney(
        money(sales: 1, sold: 5000, voided: 1, returns: 1, refunded: 5000),
      );

      // ---- Voided on another counter, back into stock ----------------------
      final other = await cards.sell(c2, card);
      final crossed = cards.last;
      await settle();
      await cards.takeBack(c3, crossed, voidIt: true, toShelf: true);
      // Not sent yet: nobody can sell it.
      for (final device in [sim.hub, c2, c3]) {
        expect(await cards.sellable(device), isNot(contains(other.single)),
            reason: device.name);
      }
      await laws('before the void is sent');
      await settle();
      await laws('at rest');
      expect(await cards.sellable(sim.hub), contains(other.single));
      expect(await cards.sellable(c2), isNot(contains(other.single)));
      expect(await cards.sellable(c3), isNot(contains(other.single)));
      expect(await notes(AuditAction.codeSoldTwice), isEmpty);
      await expectMoney(
        money(sales: 1, sold: 5000, voided: 2, returns: 1, refunded: 5000),
      );

      // Every card that is left is sold once, by whoever holds it.
      for (final device in [sim.hub, c2, c3]) {
        while (await cards.trySell(device, card) == 1) {}
      }
      await settle();
      cards.expectNeverTwice();
      expect(await cards.census(card), {'sold': 11, 'void': 1});
      await expectMoney(
        money(
          sales: 1 + 11,
          sold: 5000 + 55000,
          voided: 2,
          returns: 1,
          refunded: 5000,
          cardsSold: 11,
        ),
      );
    });
  });

  // =========================================================================
  group('the rest of 1.4d', () {
    test('the owner hands a counter cards by hand, on top of its block',
        () async {
      await blocksOf(4);
      final card = await cards.product('Card 5000');
      await cards.load(card, 20);
      await settle();
      final given = await Ops14d.handOverCards(
        hub(),
        await no(c2),
        productId: (await SimCards.idOf(sim.hub, card))!,
        count: 5,
      );
      expect(given, 5);
      await settle();
      expect(await cards.canSell(c2, card), 4 + 5);
      expect(await notes(AuditAction.codeLeaseHand), hasLength(1));
      // All nine with nobody on the line.
      await cards.sell(c2, card, qty: 9);
      await settle();
      cards.expectNeverTwice();
      await cards.expectOneOwner([sim.hub, c2, c3]);
      await expectMoney(money(sales: 1, sold: 45000, cardsSold: 9));
    });

    test('a product deleted on the main device and made again with the '
        'same barcode: the sale a counter made of it meanwhile is linked '
        'to the new one, and nobody is asked', () async {
      final cola = await shop.product(
        sim.hub,
        'Cola',
        price: 1500,
        barcode: '5449000000996',
      );
      await settle();
      // Counter 2 sells two with nobody on the line…
      final sale = await shop.sell(c2, {cola: 2});
      // …the main device deletes it, and makes it again.
      await ProductRepository(hub())
          .delete((await SimShop.idOf(sim.hub, 'products', cola))!);
      expect(await SimShop.row(sim.hub, 'products', cola), isNull);
      final again = await shop.product(
        sim.hub,
        'Cola 330',
        price: 1600,
        barcode: '5449000000996',
      );
      await settle();

      for (final device in [sim.hub, c2, c3]) {
        final lines = await device.db.query(
          'invoice_items',
          where: 'invoice_id = ?',
          whereArgs: [await SimShop.idOf(device, 'invoices', sale.uuid)],
        );
        expect(lines, hasLength(1), reason: device.name);
        expect(
          lines.single['product_id'],
          await SimShop.idOf(device, 'products', again),
          reason: Ops14d.waits(
            Feature14d.productRelink,
            '${device.name}: the line is linked to the product that was '
            'made again',
          ),
        );
        // What was printed never changes.
        expect(lines.single['product_name'], 'Cola', reason: device.name);
      }
      expect(await notes(AuditAction.productRelinked), hasLength(1));
      expect(await asked(AuditAction.syncSoldDeleted), isEmpty);
      await expectMoney(money(sales: 1, sold: 3000));
    });

    test('a product deleted on the main device and sold on a counter '
        'meanwhile: the owner brings it back with one tap', () async {
      final cola = await shop.product(sim.hub, 'Cola', price: 1500);
      await settle();
      final sale = await shop.sell(c2, {cola: 2});
      await ProductRepository(hub())
          .delete((await SimShop.idOf(sim.hub, 'products', cola))!);
      await settle();
      final items = await asked(AuditAction.syncSoldDeleted);
      expect(items, hasLength(1));
      await Ops14d.bringProductBack(hub(), items.single);
      await settle();
      expect(await asked(AuditAction.syncSoldDeleted), isEmpty);
      for (final device in [sim.hub, c2, c3]) {
        final back = await device.db
            .query('products', where: 'name = ?', whereArgs: ['Cola']);
        expect(back, hasLength(1), reason: device.name);
        final lines = await device.db.query(
          'invoice_items',
          where: 'invoice_id = ?',
          whereArgs: [await SimShop.idOf(device, 'invoices', sale.uuid)],
        );
        expect(lines.single['product_id'], back.single['id'],
            reason: device.name);
      }
      await expectMoney(money(sales: 1, sold: 3000));
    });
  });
}
