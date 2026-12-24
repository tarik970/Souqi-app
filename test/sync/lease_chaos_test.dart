import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/code_leases.dart';
import 'package:souqi/data/sync/correction_claims.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/data/sync/sync_outbox.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'ops_14d.dart';
import 'shop_ops.dart';
import 'sim_cards.dart';
import 'simulator.dart';
import 'van_sim.dart';

/// CHAOS WITH CARD CODES: LEASED BLOCKS UNDER EVERYTHING THAT CAN GO WRONG
/// (app 1.4.2).
///
/// A shop of up to four devices sells prepaid cards all day — every sale
/// through the app's own sale, on a device that is not connected to
/// anything — while the main device loads new cards, hands blocks out and
/// refills them at whatever connection there happens to be. Meanwhile, at
/// random: connections are cut after any message of either side, the Hub
/// takes an upload and dies before it can say so, the answer that carries a
/// block's secrets is lost, apps are killed and started, logs are tidied,
/// the owner takes a counter's cards back and gives it cards again, changes
/// the size of a block, one product has only a handful of cards for
/// everybody (the devices sell the LAST codes against each other), a device
/// is removed after giving its block back, and ANOTHER IS LOST with its
/// block — it goes on selling, the owner keeps its codes frozen or releases
/// them (too early, now and then), and one day the phone turns up again.
///
/// The test keeps its own list, outside every database, of each card that
/// was handed to a customer and by whom. WHAT MUST HOLD:
///  1. NO CARD IS EVER HANDED OUT TWICE — but for the one risk the owner is
///     warned of and takes with a PIN (codes of a lost phone released before
///     it came back): and each such card is FOUND and shown to him.
///  2. AT ANY MOMENT, synced or not, no two devices can sell the same card.
///  3. Every card is accounted for: loaded = sold + with the Hub + with a
///     device + frozen. None vanishes, none appears.
///  4. Every device ends with the same shop, nothing left to send, nothing
///     waiting — and when the shop sells out, every single card loaded has
///     been sold exactly once.
///
///  5. NO TAKING VANISHES (app 1.4.3): the invoice of every card sale of a
///     device of the shop is on the main device with its total, and every
///     document any device committed is there once (`ShopBooks`).
///
/// APP 1.4.3 ("1.4d") adds, each ONLY WHEN ITS FEATURE IS SWITCHED ON
/// (`ops_14d.dart`: `Ops14d.landed`, or `set SOUQI_14D=…`):
///  - `handIn`: the lost phone that turns up HANDS IN its sales — every
///    invoice of it is on the main device with its money, a card the owner
///    released too early and sold again is found (both sales stand), and
///    the phone is retired;
///  - `cardCorrections`: card sales are voided and returned on any device
///    (with the main device's claim) — back into stock or as used; a card
///    that came back is sold again once, a used one never, and law 2 holds
///    at every moment in between;
///  - `cardHandOver`: the owner hands a counter cards by hand, on top of
///    its block.
/// With every switch off the run draws exactly the random numbers it drew
/// in 1.4.2.
///
/// By default one seed. A LONG RUN: `pwsh tool/run_slow_suite.ps1 -Part
/// chaos -Seeds 100 -From 1000`, or by hand:
///   `set SOUQI_CHAOS=100`        how many seeds
///   `set SOUQI_CHAOS_FROM=1000`  the first one
///   `set SOUQI_14D=handIn,cardCorrections,cardHandOver`   (or `all`)
///   `flutter test --concurrency=1 --reporter expanded
///        test/sync/lease_chaos_test.dart`
/// `set SOUQI_CHAOS_STATS=1` prints what the day was.
void main() {
  setUpAll(sqfliteFfiInit);

  // ONE day is in the full suite, so that a broken simulator or a broken
  // law is noticed there; the long runs are the slow suite's
  // (tool/run_slow_suite.ps1, tag `slow`).
  final asked = int.tryParse(Platform.environment['SOUQI_CHAOS'] ?? '');
  final seeds = asked ?? 1;
  final from =
      int.tryParse(Platform.environment['SOUQI_CHAOS_FROM'] ?? '') ?? 500;

  for (var seed = from; seed < from + seeds; seed++) {
    test('cards, seed $seed', tags: asked == null ? null : 'slow', () async {
      final sim = await Sim.open(seed: seed);
      addTearDown(sim.close);
      final on = Platform.environment['SOUQI_VANS'] != 'off';
      final chaos = _LeaseChaos(
        sim,
        Random(seed),
        vanDice: Random(seed ^ 0x207),
        vans: on && seed.isEven,
        archives: on && (seed ~/ 2).isEven,
      );
      ShopOps.realArchives = chaos.vans.archives;
      addTearDown(() => ShopOps.realArchives = false);
      await chaos.run();
    }, timeout: const Timeout(Duration(minutes: 15)));
  }
}

/// A device that was removed without being reached.
class _Lost {
  _Lost(this.no);

  final int no;

  /// The owner said its codes are the Hub's again.
  bool released = false;

  /// The owner decided (either way).
  bool decided = false;

  /// The phone turned up and spoke to the Hub.
  bool back = false;

  /// The cards it handed out after it was removed.
  final Set<String> soldAway = {};
}

class _LeaseChaos {
  _LeaseChaos(
    this.sim,
    this.random, {
    required Random vanDice,
    bool vans = false,
    bool archives = false,
  }) {
    this.vans = ChaosVans(
      sim,
      vanDice,
      story.add,
      vans: vans,
      archives: archives,
    );
    ops[sim.hub] = ShopOps(sim.hub.db, random, name: 'h');
  }

  /// APP 2.0.7: in every other seed a counter that sells cards is a
  /// distributor's phone with a van, now and then; in every other pair of
  /// seeds the shop has a year behind it, which is archived meanwhile.
  late final ChaosVans vans;

  final Sim sim;
  final Random random;
  late final SimCards cards = SimCards(sim);

  /// The card products (uuids).
  final List<String> products = [];

  /// Everything else a shop does meanwhile (no card step: the cards of
  /// this test are all in [cards]' list).
  final Map<SimDevice, ShopOps> ops = {};

  final List<String> story = [];

  /// Removed after giving their blocks back.
  final Set<SimDevice> gone = {};

  /// Removed without being reached.
  final Map<SimDevice, _Lost> lost = {};

  /// The cards each device handed out.
  final Map<SimDevice, Set<String>> soldBy = {};

  int sales = 0;
  int refused = 0;
  int size = 4;

  /// The largest size a block has had (a smaller size takes nothing back).
  int _largest = 0;

  // ---- App 1.4.3 -----------------------------------------------------------

  static final bool _handIn = Ops14d.on(Feature14d.handIn);
  static final bool _corrections = Ops14d.on(Feature14d.cardCorrections);
  static final bool _handOver = Ops14d.on(Feature14d.cardHandOver);

  /// Every document any device committed.
  final ShopBooks books = ShopBooks();

  /// The cards a device holds ON TOP OF its blocks: handed to it by the
  /// owner, or come back into its own block from a sale it voided.
  final Map<SimDevice, int> extra = {};

  /// The devices that corrected a card sale and may not have sent it yet.
  final Set<SimDevice> corrected = {};
  int corrections = 0;

  Database get hub => sim.hub.db;

  List<SimDevice> get active => [
        for (final c in sim.clients)
          if (!gone.contains(c) && !lost.containsKey(c)) c,
      ];

  Future<void> run() async {
    try {
      await _run();
    } on Object {
      final tail = story.length > 90 ? story.sublist(story.length - 90) : story;
      printOnFailure(tail.join('\n'));
      rethrow;
    }
  }

  Future<void> _run() async {
    await vans.past(stock: false);
    await _works(sim.hub, 12);
    // One product with plenty, one the shop is always short of, one between.
    products
      ..add(await cards.product('Card 1000'))
      ..add(await cards.product('Card 5000'))
      ..add(await cards.product('Card 250'));
    await cards.load(products[0], 60 + random.nextInt(60));
    await cards.load(products[1], 3 + random.nextInt(7));
    await cards.load(products[2], 15 + random.nextInt(25));
    await _setSize(2 + random.nextInt(7));
    await _join('Counter 2');

    final rounds = 12 + random.nextInt(6);
    final joinThirdAt = 1 + random.nextInt(3);
    final removeAt = 4 + random.nextInt(3);
    final loseAt = 6 + random.nextInt(3);
    final decideAt = loseAt + 1 + random.nextInt(3);
    final backAt = loseAt + 1 + random.nextInt(4);
    for (var round = 0; round < rounds; round++) {
      story.add('--- round $round');
      if (round == joinThirdAt) {
        await _join('Counter 3');
        if (vans.vans) {
          await vans.equip(active[vans.random.nextInt(active.length)]);
        }
      }
      if (round == removeAt) await _removeOneThatIsReached();
      if (round == loseAt) await _loseOne();
      if (round == decideAt) await _ownerDecides();
      if (round == backAt) await _lostOnesComeBack();
      final steps = 5 + random.nextInt(7);
      for (var i = 0; i < steps; i++) {
        await _something();
        if (random.nextInt(4) == 0) await _expectOwners('round $round');
      }
      if (random.nextInt(3) == 0) await _allConverge('round $round');
    }
    await _allConverge('the end of the day');
    await _lostOnesComeBack();
    await _ownerDecides(release: true);
    await _sellOut();

    expect(sales, greaterThan(20), reason: 'the day was a day');
    if (Platform.environment['SOUQI_CHAOS_STATS'] == '1') {
      // ignore: avoid_print
      print('lease chaos: ${cards.loaded.length} cards, $sales sales, '
          '$refused sales refused for want of cards, '
          '${cards.soldTwice.length} sold twice (released too early), '
          '$corrections card sales corrected (${cards.used.length} cards '
          'came back used), ${books.count('invoices')} invoices in the '
          'book, '
          'grants ${(await _audit(AuditAction.codeLease)).length}, '
          'returns ${(await _audit(AuditAction.codeLeaseReturn)).length}, '
          'late ${(await _audit(AuditAction.codeLateSale)).length}, '
          'vans and archive ${vans.done}, ${vans.archived.length} sales '
          'archived, ${vans.field.read} messages to distributors read');
    }
  }

  // ---- What happens ---------------------------------------------------------

  Future<void> _something() async {
    // APP 1.4.3 — nothing is drawn for it while its features are off.
    if (_corrections && random.nextInt(6) == 0) return _takesBack();
    if (_handOver && random.nextInt(12) == 0) return _handsOver();
    // (And the day goes on.)
    if (vans.wants) await vans.step(active);
    final client = active[random.nextInt(active.length)];
    final product = products[random.nextInt(products.length)];
    // A phone that is lost goes on selling, more often than not.
    for (final MapEntry(key: device, value: state) in lost.entries) {
      if (state.back || random.nextInt(3) != 0) continue;
      await _sells(device, product, 1 + random.nextInt(2));
    }
    switch (random.nextInt(34)) {
      case 0 || 1:
        await _works(sim.hub, 1 + random.nextInt(10));
      case 2 || 3:
        await _works(client, 1 + random.nextInt(6));
      case 4 || 5:
        // Never so many of the short product that it stops being short.
        final count = product == products[1]
            ? 1 + random.nextInt(4)
            : 3 + random.nextInt(28);
        if (cards.loaded.length > 700) return;
        story.add('hub: loads $count cards');
        await cards.load(product, count);
      case 6 || 7:
        await _sells(sim.hub, product, 1 + random.nextInt(3));
      case 8 || 9 || 10 || 11 || 12 || 13:
        await _sells(client, product, 1 + random.nextInt(3));
      case 14:
        // Everything it holds of one product, card by card.
        story.add('${client.name}: sells out what it holds');
        while (await _sells(client, product, 1, quiet: true) > 0) {}
      case 15 || 16 || 17:
        story.add('${client.name}: one connection');
        final result = await sim.sync(client);
        expect(result.refused, isNull, reason: client.name);
      case 18 || 19:
        final cut = 1 + random.nextInt(6);
        story.add('${client.name}: a connection cut after $cut from the Hub');
        await sim.sync(client, cutAfter: cut);
      case 20:
        final cut = 1 + random.nextInt(6);
        story.add('${client.name}: a connection cut after $cut of its own');
        await sim.sync(client, cutClientAfter: cut);
      case 21:
        story.add('${client.name}: the answer to an upload is lost');
        await sim.sync(
          client,
          cutHubBefore: (m) => m.type == SyncMessageType.pushAck,
        );
        if (random.nextBool()) await _restart(sim.hub);
      case 22:
        // The block arrived, its secrets did not.
        story.add('${client.name}: the secrets of its block are lost');
        await sim.sync(
          client,
          cutHubBefore: (m) => m.type == SyncMessageType.answer,
        );
      case 23:
        await _restart(client);
      case 24:
        await _restart(sim.hub);
      case 25:
        final no = (await client.identity()).deviceNo;
        final held = await CodeLeases.isHeld(hub, no);
        story.add(held
            ? 'owner: gives ${client.name} cards again'
            : 'owner: takes the cards of ${client.name} back');
        await CodeLeases(hub).setHold(no, on: !held);
      case 26:
        await _setSize(random.nextInt(9));
      case 27:
        // A phone that is lost goes on selling.
        final away = [
          for (final MapEntry(:key, :value) in lost.entries)
            if (!value.back) key,
        ];
        if (away.isEmpty) {
          await _sells(client, product, 1);
        } else {
          final device = away[random.nextInt(away.length)];
          await _sells(device, product, 1 + random.nextInt(2));
        }
      case 28:
        story.add('logs are tidied');
        await SyncRepository(hub).compact();
        await SyncRepository(client.db).compact();
      case 29 || 30:
        await _sells(sim.hub, products[1], 1);
      case 31 || 32 || 33:
        // The main device sells what it has — a released code among it.
        await _sells(sim.hub, product, 1 + random.nextInt(4));
    }
  }

  /// A sale of [qty] cards — the app's own, with no connection. How many
  /// cards were sold (all or none).
  Future<int> _sells(
    SimDevice device,
    String product,
    int qty, {
    bool quiet = false,
  }) async {
    if (await SimCards.idOf(device, product) == null) return 0;
    final before = cards.handedOut.length;
    List<String> sold;
    try {
      sold = await cards.sell(device, product, qty: qty);
    } on Exception catch (error) {
      // Too few cards on this device: nothing was sold, nothing was taken.
      expect('$error', isNot(contains('unreadable')), reason: device.name);
      refused++;
      if (!quiet) story.add('${device.name}: $qty cards — not enough here');
      expect(cards.handedOut.length, before);
      return 0;
    }
    sales++;
    soldBy.putIfAbsent(device, () => {}).addAll(sold);
    lost[device]?.soldAway.addAll(sold);
    if (!quiet) story.add('${device.name}: sells $qty cards');
    await books.note(device);
    return sold.length;
  }

  /// A CUSTOMER BRINGS CARDS BACK (app 1.4.3) to any device of the shop —
  /// not only the one that sold them: the sale is voided, or one card of
  /// it returned; back into stock, or taken as used. What the app's own
  /// rules refuse ("somebody is at it", "connect to the main device",
  /// nothing left to return) is noted and changes nothing.
  Future<void> _takesBack() async {
    final devices = [sim.hub, ...active];
    final by = devices[random.nextInt(devices.length)];
    // Cards the owner risked (a lost phone's, released) are left alone:
    // who holds such a card is exactly what is not known.
    final risked = {
      ...cards.soldTwice.keys,
      for (final state in lost.values) ...state.soldAway,
    };
    final known = [
      for (final sale in cards.sales.values)
        if (!sale.voided &&
            sale.out.isNotEmpty &&
            !lost.containsKey(sale.device) &&
            sale.cards.every((card) => !risked.contains(card)) &&
            (await SimShop.row(by, 'invoices', sale.uuid))?['voided_at'] ==
                null &&
            await SimShop.row(by, 'invoices', sale.uuid) != null)
          sale,
    ];
    if (known.isEmpty) return;
    final sale = known[random.nextInt(known.length)];
    final voidIt = random.nextBool();
    final toShelf = random.nextBool();
    final what = '${by.name}: ${voidIt ? 'voids' : 'takes back a card of'} '
        'sale ${sale.invoiceNo} of ${sale.device.name} '
        '(${toShelf ? 'back into stock' : 'as used'})';
    final List<String> back;
    try {
      back = await cards.takeBack(by, sale, voidIt: voidIt, toShelf: toShelf);
    } on TestFailure {
      rethrow;
    } on Exception catch (error) {
      story.add('$what — not done: ${'$error'.split('\n').first}');
      return;
    }
    story.add(what);
    corrections++;
    corrected.add(by);
    // The cards are with no customer any more.
    soldBy[sale.device]?.removeAll(back);
    if (toShelf && by == sale.device && by != sim.hub) {
      // Back in the seller's own block, on top of what it is handed.
      extra[by] = (extra[by] ?? 0) + back.length;
    }
    await books.note(by);
    await _expectOwners('after $what');
  }

  /// THE OWNER HANDS A COUNTER CARDS BY HAND (app 1.4.3), on top of its
  /// block — which also ends "its cards are taken back".
  Future<void> _handsOver() async {
    final client = active[random.nextInt(active.length)];
    final product = products[random.nextInt(products.length)];
    final no = (await client.identity()).deviceNo;
    final count = 1 + random.nextInt(5);
    final given = await Ops14d.handOverCards(
      hub,
      no,
      productId: (await SimCards.idOf(sim.hub, product))!,
      count: count,
    );
    expect(given, lessThanOrEqualTo(count));
    story.add('owner: hands ${client.name} $given cards (of $count asked)');
    extra[client] = (extra[client] ?? 0) + given;
    if (given > 0) {
      expect(await CodeLeases.isHeld(hub, no), isFalse,
          reason: 'handing a device cards gives it cards again');
    }
  }

  Future<void> _setSize(int to) async {
    size = to;
    if (to > _largest) _largest = to;
    story.add('owner: a block is $to cards');
    await SettingsRepository(hub).setString(SettingsKeys.codeLeaseSize, '$to');
  }

  Future<void> _restart(SimDevice device) async {
    story.add('${device.name}: killed and started');
    final before = ops[device]!;
    await device.restart();
    ops[device] = ShopOps(
      device.db,
      random,
      client: before.client,
      name: before.name,
    )
      ..deletedInvoices.addAll(before.deletedInvoices)
      ..deletedExpenses.addAll(before.deletedExpenses)
      ..deletedReturns.addAll(before.deletedReturns);
  }

  Future<void> _works(SimDevice device, int steps) async {
    final work = ops[device]!;
    final from = work.journal.length;
    for (var i = 0; i < steps; i++) {
      await work.step();
    }
    story.add('${device.name}: ${work.journal.sublist(from).join(' | ')}');
    await books.note(device);
  }

  Future<void> _join(String name) async {
    story.add('$name joins');
    final device = await sim.join(name);
    ops[device] = ShopOps(
      device.db,
      random,
      client: true,
      name: 'c${sim.clients.length}x',
    );
    // A phone that has just joined holds no card it can sell.
    expect(await cards.sellable(device), isEmpty, reason: name);
  }

  // ---- Devices that go ------------------------------------------------------

  /// THE OWNER REMOVES A DEVICE THAT CAN BE REACHED: it is asked for its
  /// block first, gives it back (through cut connections), and only then
  /// goes. Nothing is frozen, nothing is left on the phone.
  Future<void> _removeOneThatIsReached() async {
    if (active.length < 2) return;
    final device = active[random.nextInt(active.length)];
    final no = (await device.identity()).deviceNo;
    story.add('${device.name} is removed, after giving its cards back');
    await CodeLeases(hub).setHold(no, on: true);
    final result = await sim.syncThroughCuts(device);
    expect(result.caughtUp, isTrue, reason: device.name);
    expect(await CodeLeases.heldBy(hub, no), 0,
        reason: '${device.name} gave every unsold code back');
    expect(await DeviceRepository(hub).revoke(no, unsent: 0), isTrue);
    expect(await CodeLeases.frozenWith(hub, no), 0);
    gone.add(device);
    expect(await cards.sellable(device), isEmpty,
        reason: 'a removed phone that gave its block back sells no card');
    await _join('Counter ${sim.clients.length + 2}');
  }

  /// A DEVICE IS LOST (stolen, broken, gone home): the owner removes it
  /// without its knowing — sometimes in the middle of a connection. What
  /// it held is frozen.
  Future<void> _loseOne() async {
    if (active.length < 2) return;
    final device = active[random.nextInt(active.length)];
    final no = (await device.identity()).deviceNo;
    if (corrected.remove(device)) {
      // (App 1.4.3.) A correction it made of ANOTHER device's card sale
      // and has not sent would be known to nobody but the lost phone: the
      // test's own list of who holds which card could not follow it. It
      // sends what it has first; what it sells from now on is unknown, as
      // before.
      final sent = await sim.syncThroughCuts(device);
      expect(sent.caughtUp, isTrue, reason: device.name);
    }
    if (random.nextBool()) {
      await sim.sync(device, cutAfter: 1 + random.nextInt(6));
    }
    final held = await CodeLeases.heldBy(hub, no);
    story.add('${device.name} is LOST with $held codes');
    expect(await DeviceRepository(hub).revoke(no, unsent: 0), isTrue);
    expect(await CodeLeases.frozenWith(hub, no), held);
    expect(await CodeLeases.heldBy(hub, no), 0);
    // What the phone sold and never got to upload is as unknown to the
    // main device as what it sells from now on: those cards are among the
    // frozen ones, and releasing them is the same risk (seed 1045).
    final books = await cards.soldOnTheBooks();
    lost[device] = _Lost(no)
      ..soldAway.addAll(
        (soldBy[device] ?? const <String>{}).difference(books),
      );
    final open =(await ReviewList(hub).items())
        .where((i) => i.action == AuditAction.codeLeaseFrozen.db)
        .where((i) => i.details['device'] == no);
    expect(open, hasLength(held == 0 ? 0 : 1),
        reason: 'the owner is asked about the frozen codes');
  }

  /// THE OWNER DECIDES about the frozen codes of every lost device he has
  /// not decided about: from the review list — keep them frozen, or
  /// ([release], or by chance) say they are the Hub's again.
  Future<void> _ownerDecides({bool release = false}) async {
    for (final MapEntry(key: device, value: state) in lost.entries) {
      if (state.released) continue;
      if (state.decided && !release) continue;
      final frozen = await CodeLeases.frozenWith(hub, state.no);
      final items = (await ReviewList(hub).items())
          .where((i) => i.action == AuditAction.codeLeaseFrozen.db)
          .where((i) => i.details['device'] == state.no)
          .toList();
      final free = release || random.nextBool();
      story.add('owner: the $frozen codes of ${device.name} '
          '${free ? 'are RELEASED' : 'stay frozen'}'
          '${state.back ? '' : ' (the phone is still away)'}');
      if (free) {
        if (items.isEmpty) {
          await CodeLeases(hub).releaseFrozen(state.no, approvedBy: 'Owner');
        } else {
          expect(ReviewList.canRestore(items.single), isTrue);
          expect(
            await ReviewList(hub).restore(items.single, approvedBy: 'Owner'),
            ReviewRestore.done,
          );
        }
        expect(await CodeLeases.frozenWith(hub, state.no), 0);
        state.released = true;
      } else if (items.isNotEmpty) {
        await ReviewList(hub).keep(items.single, approvedBy: 'Owner');
        expect(await CodeLeases.frozenWith(hub, state.no), frozen);
      }
      state.decided = true;
    }
  }

  /// THE LOST PHONES TURN UP: the Hub refuses them — and learns from their
  /// greeting which codes they sold meanwhile.
  Future<void> _lostOnesComeBack() async {
    for (final MapEntry(key: device, value: state) in lost.entries) {
      if (state.back) continue;
      story.add('${device.name} turns up again, having sold '
          '${state.soldAway.length} cards meanwhile');
      // Its first try may die on the way.
      if (random.nextBool()) await sim.sync(device, cutAfter: 1);
      await this.books.note(device);
      final result = await sim.sync(device);
      expect(result.refused, SyncRefusal.revoked);
      state.back = true;
      final books = await cards.soldOnTheBooks();
      // (A released card that the main device sold first and took back as
      // used stays used there: it went to two customers, and
      // [_expectTwiceIsKnown] wants it before the owner. Seed 3025.)
      final usedSince = cards.used.intersection(cards.soldTwice.keys.toSet());
      expect(
        (soldBy[device] ?? const <String>{})
            .difference(books)
            .difference(usedSince),
        isEmpty,
        reason: 'every card ${device.name} handed out is sold on the books',
      );
      if (_handIn) {
        // APP 1.4.3: IT HANDS IN. Not only "these codes are sold": the
        // sales themselves — every invoice, with its money — are on the
        // main device, and the phone is retired.
        expect(result.handedIn, isTrue,
            reason: '${device.name} handed in (the main device said '
                '${result.refusal})');
        expect(await Ops14d.isRetired(hub, state.no), isTrue);
        expect(await Ops14d.knowsItWasRemoved(device.db), isTrue);
        await _expectTakings([device], 'after ${device.name} handed in');
        final again = await sim.sync(device);
        expect(again.refused, SyncRefusal.revoked);
        expect(again.pushed, 0);
      }
    }
    if (lost.values.every((s) => s.back)) await _expectTwiceIsKnown();
  }

  /// Once every lost phone has spoken: a card handed out twice is one the
  /// owner released too early — sold by the lost phone AND by the main
  /// device — and each is in the audit log and was put before the owner.
  Future<void> _expectTwiceIsKnown() async {
    final twice = cards.soldTwice;
    final away = {for (final state in lost.values) ...state.soldAway};
    for (final MapEntry(key: card, value: who) in twice.entries) {
      expect(who, hasLength(2), reason: '$card: $who');
      expect(away, contains(card), reason: '$card was sold twice: $who');
      expect(who.where((w) => w.startsWith('${sim.hub.name} ')), hasLength(1),
          reason: 'a released code is sold on the main device only: $who');
    }
    expect(await _audit(AuditAction.codeSoldTwice), hasLength(twice.length),
        reason: 'every card that was sold twice is known');
  }

  Future<List<Map<String, Object?>>> _audit(AuditAction action) => hub.query(
        'audit_log',
        where: 'action = ?',
        whereArgs: [action.db],
      );

  /// NO TAKING VANISHES: the invoice of every card sale [devices] made is
  /// on the main device, with its total — voided if it was voided — unless
  /// the owner deleted it there.
  Future<void> _expectTakings(Iterable<SimDevice> devices, String when) async {
    final makers = devices.toSet();
    final deleted = {for (final work in ops.values) ...work.deletedInvoices};
    for (final sale in cards.sales.values) {
      if (!makers.contains(sale.device) || deleted.contains(sale.uuid)) {
        continue;
      }
      final row = await SimShop.row(sim.hub, 'invoices', sale.uuid);
      expect(row, isNotNull,
          reason: '$when: card sale ${sale.invoiceNo} of '
              '${sale.device.name} is on the main device');
      expect(row!['total_base_minor'], sale.totalMinor,
          reason: '$when: card sale ${sale.invoiceNo} with its money');
      // The void comes with the device that MADE it, not with the seller: a
      // lost seller can hand in while the counter that voided its sale has
      // not connected since (seed 27101). Only then may the main device not
      // know it yet: the void is still in that counter's outbox, and
      // the main device gives the sale to nobody else meanwhile.
      final by = sale.voidedBy;
      if (by == null || row['voided_at'] != null) continue;
      expect(
        by != sim.hub &&
            (await SimShop.row(by, 'invoices', sale.uuid))?['voided_at'] !=
                null &&
            await SyncOutbox.hasUnsent(
                by.db, 'invoices', SyncSchema.uuidFromText(sale.uuid)),
        isTrue,
        reason: '$when: card sale ${sale.invoiceNo} was voided on '
            '${by.name}, which has sent it',
      );
      if (active.contains(by)) {
        expect(
          await CorrectionClaims.holder(
              hub, CorrectionClaims.invoice, sale.uuid),
          (await by.identity()).deviceNo,
          reason: '$when: card sale ${sale.invoiceNo} is ${by.name}\'s to '
              'correct until its void is here',
        );
      }
    }
  }

  // ---- What must hold -------------------------------------------------------

  /// AT ANY MOMENT, whatever has or has not been synced: no card can be
  /// sold on two devices, and no card that was handed out can be sold.
  ///
  /// THE ONE EXCEPTION is the risk the owner took with his PIN: the codes
  /// of a lost phone that he released while it was still away can be sold
  /// by the main device and by that phone — and by nobody else.
  Future<void> _expectOwners(String when) async {
    final owner = <String, String>{};
    final risked = <String>{};
    for (final MapEntry(key: device, value: state) in lost.entries) {
      if (!state.released) continue;
      // What a phone that is still away may sell on, or has sold.
      risked
        ..addAll(state.soldAway)
        ..addAll(state.back ? const <String>{} : await cards.sellable(device));
    }
    for (final device in [
      sim.hub,
      ...active,
      ...gone,
      for (final MapEntry(:key, :value) in lost.entries)
        if (!value.released) key,
    ]) {
      for (final card in await cards.sellable(device)) {
        expect(owner[card], isNull,
            reason: '$when: $card can be sold on ${owner[card]} '
                'AND on ${device.name}');
        owner[card] = device.name;
        if (cards.handedOut.containsKey(card)) {
          expect(device == sim.hub && risked.contains(card), isTrue,
              reason: '$when: $card was sold (${cards.handedOut[card]}) and '
                  'can be sold again on ${device.name}');
        }
        if (risked.contains(card)) {
          expect(device, sim.hub,
              reason: '$when: a released code went to ${device.name}');
        }
      }
    }
  }

  Future<void> _allConverge(String when) async {
    story.add('everybody catches up ($when)');
    if (vans.archives) {
      do {
        await settleShop(sim, active, cuts: true, when: when, compare: false);
      } while (await vans.settleArchive(active));
    }
    await settleShop(
      sim,
      active,
      cuts: true,
      when: when,
      compared: (device) async {
        if (!await vans.isField(device)) return false;
        await vans.expectField(device, when: when);
        return true;
      },
    );
    await _expectOwners(when);
    // Every card is somewhere.
    final census = await cards.census();
    expect(census.values.fold<int>(0, (a, b) => a + b), cards.loaded.length,
        reason: '$when: $census');
    // (App 1.4.3: a card a customer brought back and that was taken as
    // used is void — those, and no other.)
    expect(census['void'] ?? 0, cards.used.length, reason: '$when: $census');
    for (final client in active) {
      final no = (await client.identity()).deviceNo;
      // What the Hub says the device holds is what the device can sell.
      expect(await CodeLeases(client.db).missing(), isEmpty,
          reason: '$when: ${client.name} holds the secret of every code');
      expect(
        await CodeLeases(client.db).sellableHere(),
        await CodeLeases.heldBy(hub, no),
        reason: '$when: ${client.name}',
      );
      if (await CodeLeases.isHeld(hub, no)) {
        expect(await CodeLeases.heldBy(hub, no), 0,
            reason: '$when: ${client.name} gave its cards back');
      }
      expect(
        await CodeLeases.heldBy(hub, no),
        lessThanOrEqualTo(_largest * products.length + (extra[client] ?? 0)),
        reason: '$when: ${client.name} holds no more than its blocks',
      );
    }
    for (final device in gone) {
      final no = (await device.identity()).deviceNo;
      expect(await CodeLeases.heldBy(hub, no), 0);
      expect(await CodeLeases.frozenWith(hub, no), 0);
    }
    // Every sale of a device that is still in the shop is on the books.
    final books = await cards.soldOnTheBooks();
    for (final device in [sim.hub, ...active, ...gone]) {
      expect(
        (soldBy[device] ?? const <String>{}).difference(books),
        isEmpty,
        reason: '$when: every card ${device.name} sold is sold on the books',
      );
    }
    final known = {for (final sold in soldBy.values) ...sold};
    for (final card in books.difference(known).take(3)) {
      story.addAll(await cards.whereIs(card));
    }
    expect(books.difference(known), isEmpty,
        reason: '$when: no card is "sold" that nobody sold');
    // 5. No taking vanishes: the sales themselves, and every other paper.
    // A lost phone's are excused — until (app 1.4.3) it has handed in.
    final handedIn = [
      for (final MapEntry(:key, :value) in lost.entries)
        if (_handIn && value.back) key,
    ];
    await _expectTakings([sim.hub, ...active, ...gone, ...handedIn], when);
    await this.books.expectOnMainDevice(
      sim,
      away: {
        for (final device in lost.keys)
          if (!handedIn.contains(device)) device,
      },
      deletedInvoices: {
        for (final work in ops.values) ...work.deletedInvoices,
        ...await vans.goneNow(),
      },
      deletedExpenses: {
        for (final work in ops.values) ...work.deletedExpenses,
      },
      deletedReturns: {
        for (final work in ops.values) ...work.deletedReturns,
      },
      when: when,
    );
    // Everything a device corrected has been sent by now.
    corrected.removeWhere(active.contains);
  }

  /// THE SHOP SELLS OUT: everybody sells whatever it holds, syncs, gets
  /// what is left, sells that — until no card is left anywhere. Then every
  /// card that was ever loaded has been sold: exactly once (or is one of
  /// the cards the owner knows were sold twice).
  Future<void> _sellOut() async {
    story.add('--- the shop sells out');
    for (final client in active) {
      await CodeLeases(hub)
          .setHold((await client.identity()).deviceNo, on: false);
    }
    if (size == 0) await _setSize(3);
    for (var round = 0;; round++) {
      await _allConverge('selling out, round $round');
      var sold = 0;
      for (final device in [sim.hub, ...active]) {
        for (final product in products) {
          while (await _sells(device, product, 1, quiet: true) > 0) {
            sold++;
          }
        }
      }
      story.add('selling out: $sold cards in round $round');
      if (sold == 0) break;
      expect(round, lessThan(60), reason: 'the stock runs out');
    }
    final census = await cards.census();
    expect(
      census,
      {
        'sold': cards.loaded.length - cards.used.length,
        // (App 1.4.3: but for the cards that came back used.)
        if (cards.used.isNotEmpty) 'void': cards.used.length,
      },
      reason: 'every card of the shop is sold',
    );
    expect(cards.handedOut.keys.toSet(), cards.loaded,
        reason: 'every card was handed to a customer');
    expect(await cards.soldOnTheBooks(), cards.loaded.difference(cards.used));
    await _expectTwiceIsKnown();
    for (final MapEntry(key: card, value: who) in cards.handedOut.entries) {
      expect(who.length, lessThanOrEqualTo(2), reason: card);
    }
  }
}
