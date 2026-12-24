import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/security/code_cipher.dart' show CodeCipher;
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/hub_change.dart';
import 'package:souqi/data/sync/reconcile.dart';
import 'package:souqi/data/sync/sync_outbox.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_receiver.dart';
import 'package:souqi/data/sync/sync_spec.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/voucher.dart' show AuditAction;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'ops_14d.dart';
import 'place_sim.dart';
import 'order_sim.dart';
import 'purchase_sim.dart';
import 'shop_ops.dart';
import 'sim_cards.dart';
import 'simulator.dart';
import 'stock_sim.dart';
import 'van_sim.dart';

/// CHAOS: A SHOP OF THREE DEVICES, A SEEDED RANDOM DAY (app 1.4b).
///
/// EVERY device works: the Hub does everything a shop does (`ShopOps`), the
/// counters sell — for cash and on credit —, take payments, void and return
/// their own sales, run their shifts, record expenses, add products and
/// change prices, all of it whether the Hub can be reached or not. And
/// meanwhile: connections are cut after any message of either side, the Hub
/// writes a batch and dies before it can say so, a batch arrives twice or
/// long after its turn, apps are killed and started again, logs are tidied,
/// a phone's clock is hours off, a third phone joins in the middle (its
/// first try dies half-way), and at the end a device is removed in the
/// middle of an upload. Nothing is scripted but the seed — so a failure
/// names the seed and can be run again exactly.
///
/// WHAT MUST HOLD, whatever happened:
///  1. CONVERGENCE — once everybody has sent and taken everything, every
///     device holds exactly the same shop, row for row, column for column:
///     the Hub's rows on the counters AND the counters' rows on the Hub and
///     on each other.
///  2. NO SALE IS LOST AND NONE IS THERE TWICE — every sale a counter made
///     is on the Hub under its own number, with its own total, exactly once
///     (unless the Hub's owner deleted it, and then it is gone everywhere).
///  3. A CUSTOMER OWES THE SAME ON EVERY DEVICE.
///  4. NOTHING IS LEFT WAITING on any side, no counter holds a line the Hub
///     has not acknowledged, no link points nowhere, the sync triggers are
///     back on, no number of a document was given twice, and one more
///     exchange changes nothing.
///
///  5. MONEY NEVER VANISHES (app 1.4.3; `Chaos14d.expectAtRest`) — every
///     document ANY device ever committed (sale, return, ledger entry,
///     expense, shift, drawer movement — not only the followed sales, and
///     also the work of a device that was removed and came back) is on the
///     Hub once, with the money it was made with; what all customers owe
///     together is what the ledger entries ever made say (a merge of two
///     customers moves a balance, it makes and loses nothing); a
///     merged-away customer owes nothing and nothing points at it; the
///     renewals of an account form one chain that ends at the account's
///     dates; no ledger entry is taken back twice; and no two devices can
///     sell the same card (`SimCards.expectOneOwner`), no card twice.
///
/// APP 1.4.3 ("1.4d") adds to the day, each kind ONLY WHEN ITS FEATURE IS
/// SWITCHED ON (`ops_14d.dart`: `Ops14d.landed`, or `set SOUQI_14D=…`):
///  - `handIn`: a device is removed in the middle of the day too, works on
///    not knowing, comes back rounds later through cut connections, hands
///    everything in, is retired and refused; and the one removed at the
///    end comes back the same way — nothing it made is lost, every paper
///    that arrives is on the owner's review list once;
///  - `corrections`: sales through the app's own sale button, voided and
///    returned on ANY device with the Hub's claim, claims let go or lost;
///  - `accounts` / `doubleRenewal`: accounts made and renewed on any
///    device, the same account on several while apart;
///  - `customerMerge`: the same customer written down on two devices, the
///    owner merges or says "two people", merges are undone;
///  - `productRelink`: the Hub deletes a product and makes it again with
///    the same barcode while counters sell it;
///  - `reconcile`: the Hub starts a new epoch (as a restore or a promote
///    does) and every device reconciles at its next connection;
///  - `hubChange` (not landed — `SOUQI_14D=all` or `…,hubChange`): a
///    counter is PROMOTED while the Hub is away (the others follow it; the
///    old Hub works on alone, comes back rounds later, is told, becomes a
///    counter, reconciles and hands its card key and pool over), and the
///    Hub is MOVED to a connected counter, now and then cut half-way. One
///    more law: EXACTLY ONE MAIN DEVICE at rest, the one everybody follows.
/// APP 2.0.0: IN MOST SEEDS THE SHOP KEEPS STOCK ([_Chaos.stock]: four of
/// five; `set SOUQI_STOCK=off` — none): the owner switches inventory on
/// somewhere in the day, and now and then off and on again; everybody
/// counts, writes off and takes a mistake back; goods come in with a cost.
/// THE GOODS LAW (docs/inventory-design.md §19.3) holds at every rest —
/// `SimStock.expectGoodsLaw` — and no movement any device ever wrote is
/// missing (`StockBook`).
///
/// APP 2.0.1: IN THE SAME SEEDS GOODS ARE BOUGHT (`PurchaseOps`,
/// `ChaosPurchases`): every device receives deliveries and pays suppliers,
/// any of them voids, corrects or sends back any purchase with the main
/// device's yes, the same delivery and the same supplier are written down
/// twice. `SimPurchases.expectPurchaseLaw`: the goods of a purchase moved
/// once, WHAT IS OWED TO EVERY SUPPLIER IS THE SAME ON EVERY DEVICE and is
/// what was recorded (`SupplierBook`), and the averages that are kept are
/// the ones worked out from nothing.
///
/// APP 2.0.6: IN THE SAME SEEDS (`ChaosOrders`) every device orders goods,
/// receives a part of an order, cancels one and counts goods with an expiry
/// date; the owner imports products with opening stock and takes the whole
/// import back later. What is still expected of the orders, and what
/// expires soon, is the same everywhere.
///
/// APP 2.0.7 (`ChaosVans`; `set SOUQI_VANS=off` — none): with several places
/// a counter is given a van and made a DISTRIBUTOR'S PHONE, which holds less
/// than the shop: every message to it is read, and at every rest it holds
/// the rows it should, no other, and no cost or supplier anywhere in its
/// file. The van is loaded, its day is ended, the phone gets another place,
/// is an ordinary counter and a distributor's again, and is refused as the
/// main device. IN HALF OF THE SEEDS THE SHOP HAS A YEAR BEHIND IT, which is
/// archived — stock movements included — a few invoices at a time, while
/// everybody works; the laws above hold as if nothing had gone.
/// The end of the day always has a device removed while it sends, that
/// comes back and hands in (app 1.4.3 — 1.4.2 refused it for good).
/// With every switch off a seed is the day it was in 1.4.2 up to that
/// removal, and the laws above (5 included) are checked on it.
///
/// By default one seed. A LONG RUN:
///   `pwsh tool/run_slow_suite.ps1 -Part chaos -Seeds 200 -From 1000`
/// (both chaos files, every feature on, with a watchdog), or by hand (one
/// flutter command at a time):
///   `set SOUQI_CHAOS=200`        how many seeds
///   `set SOUQI_CHAOS_FROM=1000`  the first one
///   `set SOUQI_14D=all`          the 1.4d features for this run (names of
///                                `Feature14d`, comma-separated; `all`;
///                                `all,-productRelink`)
///   `flutter test --concurrency=1 --reporter expanded
///        test/sync/sync_chaos_test.dart`
/// A seed that fails is run again alone with `SOUQI_CHAOS=1`,
/// `SOUQI_CHAOS_FROM=<seed>` and the same `SOUQI_14D`; then
/// `SOUQI_CHAOS_TRACE=1` (which step brought and took each row),
/// `SOUQI_CHAOS_WATCH=table:column=value`, `SOUQI_CHAOS_STATS=1`.
void main() {
  setUpAll(sqfliteFfiInit);

  // ONE day is in the full suite, so that a broken simulator or a broken
  // law is noticed there; the long runs are the slow suite's
  // (tool/run_slow_suite.ps1, tag `slow`).
  final asked = int.tryParse(Platform.environment['SOUQI_CHAOS'] ?? '');
  final seeds = asked ?? 1;
  final from =
      int.tryParse(Platform.environment['SOUQI_CHAOS_FROM'] ?? '') ?? 100;

  for (var seed = from; seed < from + seeds; seed++) {
    test('seed $seed', tags: asked == null ? null : 'slow', () async {
      final sim = await Sim.open(seed: seed);
      addTearDown(sim.close);
      final stock =
          seed % 5 != 4 && Platform.environment['SOUQI_STOCK'] != 'off';
      // Several places (app 2.0.2): in every other seed that keeps stock
      // (`set SOUQI_PLACES=off` — none, every seed the day of 2.0.1).
      final places =
          seed.isEven && Platform.environment['SOUQI_PLACES'] != 'off';
      final vans = Platform.environment['SOUQI_VANS'] != 'off';
      final chaos = _Chaos(
        sim,
        Random(seed),
        stock: stock,
        places: places,
        orderDice: Random(seed ^ 0x206),
        vanDice: Random(seed ^ 0x207),
        vans: vans && stock && places,
        archives: vans && (seed ~/ 2).isEven,
      );
      ShopOps.realArchives = chaos.vans.archives;
      addTearDown(() => ShopOps.realArchives = false);
      await chaos.run();
    }, timeout: const Timeout(Duration(minutes: 15)));
  }
}

class _Chaos {
  _Chaos(
    this.sim,
    this.random, {
    required this.stock,
    required this._orderDice,
    this.places = false,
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
    )..goods = goods;
    ops[sim.hub] = ShopOps(
      sim.hub.db,
      random,
      name: 'h',
      cipher: sim.hub.cipher,
      stock: stock,
      places: places,
    );
  }

  /// The shop keeps stock some of the day (app 2.0.0).
  final bool stock;

  /// It has several places, transfers and stocktakes (app 2.0.2).
  final bool places;

  /// Every movement any device ever wrote.
  final StockBook goods = StockBook();

  /// The corrections of deliveries, and the book of what was bought and
  /// paid (app 2.0.1).
  late final ChaosPurchases bought = ChaosPurchases(sim, random, story.add);

  /// Orders, expiry dates and Excel files (app 2.0.6).
  late final ChaosOrders orders = ChaosOrders(sim, _orderDice, story.add);
  final Random _orderDice;

  /// Vans, distributors' phones and the archived year (app 2.0.7).
  late final ChaosVans vans;

  final Sim sim;
  final Random random;

  /// The work of each device.
  final Map<SimDevice, ShopOps> ops = {};

  /// `set SOUQI_CHAOS_TRACE=1`: after every step, note which rows each
  /// device holds — a failure then says after which step a row came to a
  /// device and after which it went ([_explain]). Slow; for chasing one
  /// seed.
  ///
  /// `set SOUQI_CHAOS_TRACE=2`: also look, after every step, for a link
  /// that is set on the Hub and empty on a client that has the row it
  /// points at. (It also fires when the Hub has just set a link the client
  /// has not been to collect: read what it says with the story.)
  static final bool _trace =
      const {'1', '2'}.contains(Platform.environment['SOUQI_CHAOS_TRACE']);
  static final bool _traceLinksToo =
      Platform.environment['SOUQI_CHAOS_TRACE'] == '2';

  Future<void> _traceLinks() async {
    final hub = await canonical(sim.hub.db);
    for (final client in sim.clients) {
      if (removed.contains(client)) continue;
      // What the client changed itself and has not sent may differ.
      if (!await SyncOutbox(client.db).isEmpty) continue;
      final mine = await canonical(client.db);
      for (final table in SyncSchema.tables) {
        final links = SyncSpec.referencesOf(table);
        for (final MapEntry(key: uuid, value: row) in mine[table]!.entries) {
          final theirs = hub[table]![uuid];
          if (theirs == null) continue;
          for (final MapEntry(key: column, value: parent) in links.entries) {
            final wanted = theirs[column];
            if (wanted is! String || row[column] != null) continue;
            if (!mine[parent]!.containsKey(wanted)) continue;
            fail('${client.name}: $table $uuid.$column is empty, the Hub '
                'says $parent $wanted (which this device has)');
          }
        }
      }
    }
  }

  /// With the trace on: after which step a row appeared on a device, and
  /// after which it went — device → `table:uuid` → what happened.
  final Map<String, Map<String, List<String>>> _seen = {};
  final Map<String, Set<String>> _had = {};

  /// `set SOUQI_CHAOS_WATCH=products:name_norm=product h16-ciw1` (with
  /// the trace on): after every step, what each device knows about the
  /// rows of that table with that value — the row's version, its lines in
  /// the log, its tombstone, how far the devices have pulled — put into
  /// the story whenever it changed. A row's uuid is new in every run, so a
  /// row is named by something the seed decides.
  static final String? _watch = Platform.environment['SOUQI_CHAOS_WATCH'];
  final Map<String, String> _watched = {};

  Future<void> _traceWatched() async {
    final watch = _watch;
    if (watch == null) return;
    final [table, rest] = watch.split(':');
    final [column, value] = rest.split('=');
    final number = SyncSchema.tableNo[table];
    final uuids = <String>{};
    for (final device in [sim.hub, ...sim.clients]) {
      for (final row in await device.db.rawQuery(
        'SELECT lower(hex(uuid)) AS u FROM "$table" WHERE "$column" = ?',
        [value],
      )) {
        uuids.add(row['u']! as String);
      }
    }
    for (final device in [sim.hub, ...sim.clients]) {
      final db = device.db;
      final parts = <String>[];
      for (final uuid in uuids) {
        final rows = await db.rawQuery(
          'SELECT row_version, updated_at FROM "$table" '
          'WHERE lower(hex(uuid)) = ?',
          [uuid],
        );
        parts.add(rows.isEmpty ? 'no row' : 'row ${rows.first}');
        for (final line in await db.rawQuery(
          'SELECT seq, op, device_no, cols FROM change_log '
          'WHERE tbl = ? AND lower(hex(row_uuid)) = ? ORDER BY seq',
          [number, uuid],
        )) {
          parts.add('line $line');
        }
        for (final gone in await db.rawQuery(
          'SELECT row_version, device_no FROM deleted_rows '
          'WHERE tbl = ? AND lower(hex(row_uuid)) = ?',
          [number, uuid],
        )) {
          parts.add('tombstone $gone');
        }
      }
      parts.add('head ${await SyncRepository(db).head()}');
      parts.add('cursor ${await device.cursor()}');
      parts.add(
        'peers ${await db.rawQuery('SELECT device_no, pulled_seq, pushed_seq FROM sync_peers')}',
      );
      final now = parts.join(' · ');
      if (_watched[device.name] == now) continue;
      _watched[device.name] = now;
      story.add('      [watch] ${device.name}: $now');
    }
  }

  Future<void> _traceRows() async {
    await _traceWatched();
    for (final device in [sim.hub, ...active, ?formerHub]) {
      final now = <String>{};
      for (final table in SyncSchema.tables) {
        for (final row
            in await device.db.rawQuery('SELECT uuid FROM "$table"')) {
          now.add('$table:${SyncSchema.uuidText(row['uuid'])}');
        }
      }
      final before = _had[device.name] ?? const <String>{};
      final log = _seen.putIfAbsent(device.name, () => {});
      final step = '#${story.length} "${story.last}"';
      for (final key in now.difference(before)) {
        log.putIfAbsent(key, () => []).add('there after $step');
      }
      for (final key in before.difference(now)) {
        log.putIfAbsent(key, () => []).add('GONE after $step');
      }
      _had[device.name] = now;
    }
  }

  /// Everything the devices know about one row — for the story of a
  /// failure: the row, its lines in each log, its tombstone, and (with the
  /// trace on) when it came and went.
  Future<List<String>> _explain(
    String table,
    String uuid, {
    bool parents = true,
  }) async {
    final out = <String>['WHERE IS $table $uuid?'];
    final number = SyncSchema.tableNo[table];
    // The rows it points at, as the devices that have it know them: a row
    // that is missing somewhere usually went with its parent.
    final pointsAt = <String>{};
    for (final device in [sim.hub, ...active, ?formerHub]) {
      final db = device.db;
      final rows = await db.rawQuery(
        'SELECT * FROM "$table" WHERE lower(hex(uuid)) = ?',
        [uuid],
      );
      out.add('  ${device.name}: ${rows.isEmpty ? 'no row' : {
          for (final MapEntry(:key, :value) in rows.first.entries)
            if (value != null && key != 'uuid') key: value,
        }}');
      if (parents && rows.isNotEmpty) {
        for (final MapEntry(key: column, value: parent)
            in (SyncSpec.references[table] ?? const <String, String>{})
                .entries) {
          final id = rows.first[column];
          if (id == null) continue;
          for (final row in await db.rawQuery(
            'SELECT uuid FROM "$parent" WHERE id = ?',
            [id],
          )) {
            pointsAt.add('$parent ${SyncSchema.uuidText(row['uuid'])}');
          }
        }
      }
      for (final line in await db.rawQuery(
        'SELECT seq, op, device_no, cols, at FROM change_log '
        'WHERE tbl = ? AND lower(hex(row_uuid)) = ? ORDER BY seq',
        [number, uuid],
      )) {
        out.add('    line $line');
      }
      for (final gone in await db.rawQuery(
        'SELECT row_version, deleted_at, device_no, natural_key '
        'FROM deleted_rows WHERE tbl = ? AND lower(hex(row_uuid)) = ?',
        [number, uuid],
      )) {
        out.add('    tombstone $gone');
      }
      for (final state in await db.rawQuery(
        "SELECT key, value FROM sync_state WHERE key LIKE '%' || ? || '%' "
        "OR CAST(value AS TEXT) LIKE '%' || ? || '%'",
        [uuid, uuid],
      )) {
        out.add('    state $state');
      }
      out.add('    head ${await SyncRepository(db).head()}, '
          'peers ${await db.rawQuery('SELECT device_no, pulled_seq, pushed_seq FROM sync_peers')}');
      for (final event in _seen[device.name]?['$table:$uuid'] ?? const []) {
        out.add('    $event');
      }
    }
    for (final parent in pointsAt) {
      final [parentTable, parentUuid] = parent.split(' ');
      out.addAll(await _explain(parentTable, parentUuid, parents: false));
    }
    return out;
  }

  /// What happened, in order — printed with a failure.
  final List<String> story = [];

  /// uuid → who made the sale, and what of it never changes.
  final Map<String, ({SimDevice maker, Map<String, Object?> header})> sales =
      {};

  /// A batch a client once sent, to be delivered again long after.
  final Map<SimDevice, PushBatch> stale = {};

  /// The devices the owner removed: [away] until they come back, [retired]
  /// once they have handed in (app 1.4.3) — for good.
  final Set<SimDevice> removed = {};
  final Set<SimDevice> away = {};
  final Set<SimDevice> retired = {};

  List<SimDevice> get active =>
      [for (final c in sim.clients) if (!removed.contains(c)) c];

  /// What app 1.4.3 adds to the day, and the book of every document made.
  late final Chaos14d more = Chaos14d(sim, random, story.add);

  /// The cards of the shop (what each device could sell).
  late final SimCards cards = SimCards(sim);

  /// THE OLD HUB WHILE IT IS AWAY (app 1.4.3, `hubChange`): a counter was
  /// promoted; this one is in no list of the simulator until it comes back
  /// and becomes a counter ([_theFormerHubIsBack]). Meanwhile its work is
  /// `ops[formerHub]`, begun afresh at the promote; [_formerBefore] is its
  /// work up to the promote.
  SimDevice? formerHub;
  ShopOps? _formerBefore;

  /// How often the main device changed, and how (`SOUQI_CHAOS_STATS=1`).
  final Map<String, int> hubChanges = {};

  void _hubChanged(String how) => hubChanges[how] = (hubChanges[how] ?? 0) + 1;

  /// What the owners deleted on purpose ([table]: `invoices` / `expenses`),
  /// by everybody's work. What the old Hub deleted while it is away counts
  /// only where the main device does not hold it (nothing of the shop has
  /// it — seed 1003: a hand-in it took, then deleted); the rest is settled
  /// when it comes back ([_theFormerHubIsBack]).
  Future<Set<String>> _deleted(
    Set<String> Function(ShopOps work) of,
    String table,
  ) async {
    final out = <String>{};
    for (final MapEntry(key: device, value: work) in ops.entries) {
      if (device != formerHub) {
        out.addAll(of(work));
        continue;
      }
      out.addAll(of(_formerBefore!));
      for (final uuid in of(work)) {
        if (await SimShop.row(sim.hub, table, uuid) == null) out.add(uuid);
      }
    }
    return out;
  }

  /// [device]'s work from now on as the main device or as a counter.
  void _seat(SimDevice device, {required bool hub}) {
    final before = ops[device]!;
    ops[device] = ShopOps(
      device.db,
      random,
      client: !hub,
      name: before.name,
      cipher: device.cipher,
      stock: stock,
      places: places,
    )
      ..deletedInvoices.addAll(before.deletedInvoices)
      ..deletedExpenses.addAll(before.deletedExpenses)
      ..deletedReturns.addAll(before.deletedReturns);
  }

  /// Any connected counter may become the main device — whether or not the
  /// others have heard of it, or it of them, and whatever epoch it has met.
  /// (Until 9 Dec the chaos chose only a counter known both ways at the
  /// Hub's epoch — seeds 1001, 1025: `follow` refused `unknownDevice`;
  /// 1041, 1121: two main devices at one epoch. Fixed by agent `hubmove`:
  /// a counter that does not know the new main device follows over its
  /// Add-device code ([HubMoves.follow]); the old main device yields to an
  /// explicit claim whatever the epochs.) Null when none is connected.
  ///
  /// APP 2.0.7: a distributor's phone is not one of them ([asked]: a move,
  /// where the main device has a say).
  Future<SimDevice?> _anyCounter({required bool asked}) async {
    final able = [
      for (final counter in active)
        if (await vans.mayLead(counter, asked: asked)) counter,
    ];
    return able.isEmpty ? null : able[random.nextInt(able.length)];
  }

  /// THE HUB IS AWAY (broken, lost, at home) AND THE OWNER MAKES A COUNTER
  /// THE MAIN DEVICE ("Make this phone the main device"): one transaction
  /// on that counter; the others scan its code and follow it, keeping
  /// their data and numbers, and reconcile at their next connection. The
  /// old Hub does not know: it works on alone until it is back.
  Future<void> _promoteWhileTheHubIsAway(SimDevice chosen) async {
    final old = sim.hub;
    story.add('THE HUB IS AWAY: ${chosen.name} is made the main device');
    if (random.nextBool()) {
      // It had caught up a moment before the Hub went; mostly it had not.
      final last = await sim.syncThroughCuts(chosen);
      expect(last.refused, isNull, reason: chosen.name);
      if (!await vans.mayLead(chosen, asked: false)) {
        // (It heard only now that it is a distributor's phone.)
        story.add('   ${chosen.name} is a distributor\'s phone: it cannot');
        return;
      }
    }
    expect(await HubChange.promoteInfo(chosen.db), isNotNull,
        reason: '${chosen.name} may be promoted');
    final result = await HubChange.promote(chosen.db, approvedBy: 'Owner');
    final locked = await HubChange.state(chosen.db);
    story.add('   ${chosen.name} is the main device of epoch ${result.epoch}; '
        'locked pool ${locked.lockedPool} (${locked.lockedCodes} cards; '
        '${await HubChange.poolSize(old.db, (await old.identity()).deviceNo)}'
        ' in the old Hub\'s own pool)');
    formerHub = old;
    _formerBefore = ops[old];
    ops[old] = ShopOps(
      old.db,
      random,
      name: _formerBefore!.name,
      cipher: old.cipher,
      stock: stock,
      places: places,
    );
    // What the old Hub deleted and a counter of the shop still holds is
    // not deleted in the shop [chosen] leads now: an epoch reconcile
    // deletes nothing, and no counter keeps a tombstone of the Hub's
    // deletes (seed 1004 of `SOUQI_14D=all`: [chosen] never heard of it;
    // 1018: it had, another counter had not). Intended (the coordinator,
    // 8 Dec: "the safe direction"). It is settled with what the old Hub
    // deletes while away, when it comes back ([_theFormerHubIsBack]).
    for (final (table, before, apart) in [
      ('invoices', _formerBefore!.deletedInvoices, ops[old]!.deletedInvoices),
      ('expenses', _formerBefore!.deletedExpenses, ops[old]!.deletedExpenses),
      // (Or the main device before [old] deleted it, and [old] took the
      // delete over with the move: seed 32194.)
      for (final MapEntry(key: device, value: work) in ops.entries)
        if (device != old) ...[
          ('invoices', work.deletedInvoices, ops[old]!.deletedInvoices),
          ('expenses', work.deletedExpenses, ops[old]!.deletedExpenses),
        ],
    ]) {
      for (final uuid in before.toList()) {
        for (final device in active) {
          if (await SimShop.row(device, table, uuid) == null) continue;
          before.remove(uuid);
          apart.add(uuid);
          if (table == 'invoices') {
            await vans.mayGoWithTheYear(old, device, uuid);
          }
          story.add('   ${device.name} never heard that ${old.name} deleted '
              '$table $uuid');
          break;
        }
      }
    }
    sim.hub = chosen;
    sim.clients.remove(chosen);
    _seat(chosen, hub: true);
    // (A batch held back for later belonged to the old Hub's log.)
    stale.clear();
    for (final client in active) {
      await HubMoves.follow(sim, client, chosen, random, story.add);
    }
    _hubChanged('promoted');
  }

  /// THE OLD HUB IS BACK (app 1.4.4): the new main device reaches it and
  /// tells it (`HubChange.tellFormerHub`); it freezes at once and becomes
  /// — by itself, as the running sync does — what hands in
  /// (`HubChange.retireReplaced`): it hands in everything it has that the
  /// new main device lacks, ONCE, through connections cut at random places,
  /// hands its card key and pool over, and is retired ([_comesBack] — every
  /// law of a removed device's hand-in holds for it too). Then the shop
  /// must be at rest with every law.
  ///
  /// What it DELETED while apart: an expense goes on the main device too
  /// (a counter may delete one); an invoice is KEPT there (no device but
  /// the main device deletes one) and is on the owner's review list
  /// (`SYNC_DELETE_KEPT`), with the returns that went with the delete on
  /// the old main device — the money law excuses such a return only then
  /// (`ShopBooks.expectOnMainDevice`).
  Future<void> _theFormerHubIsBack() async {
    final old = formerHub!;
    final now = sim.hub;
    final number = (await now.identity()).deviceNo;
    story.add('${old.name}, the Hub until ${now.name} was promoted, is back');
    final apart = ops[old]!;
    final before = _formerBefore!;
    expect(await HubMoves.tell(sim, now, old), isTrue,
        reason: '${old.name} is told that ${now.name} is the main device');
    expect((await Reconcile.replaced(old.db))?.byDevice, number);
    expect(await HubChange.retireReplaced(old.db), isTrue, reason: old.name);
    expect(await HubMoves.isMain(old), isFalse, reason: old.name);
    expect((await HubChange.state(old.db)).handOverDue, isTrue,
        reason: '${old.name} owes the hand-over of its card key and pool');
    formerHub = null;
    _formerBefore = null;
    story.add('   ${old.name} hands in to ${now.name} and is retired');
    _hubChanged('old Hub back');
    await _comesBack(old);
    story.add('   ${old.name}: hand-over due '
        '${(await HubChange.state(old.db)).handOverDue}; ${now.name}: '
        'locked pool ${(await HubChange.state(now.db)).lockedPool}, the same '
        'card key ${await old.keys.read(CodeCipher.keyName) == await now.keys.read(CodeCipher.keyName)}');
    // What it deleted while apart, settled now. An expense its hand-in
    // deletes on the main device too (a counter's to delete as well), and
    // the delete reaches everybody; a sale the shop still holds is KEPT
    // (and on the review list, below) — what the shop does not hold any
    // more counts as deleted.
    before.deletedExpenses.addAll(apart.deletedExpenses);
    for (final (table, gone, kept) in [
      ('invoices', apart.deletedInvoices, before.deletedInvoices),
    ]) {
      for (final uuid in gone) {
        var held = false;
        for (final device in [now, ...active]) {
          if (await SimShop.row(device, table, uuid) != null) {
            held = true;
            break;
          }
        }
        if (held) {
          story.add('   it deleted $table $uuid while apart; the shop '
              'keeps it');
        } else {
          kept.add(uuid);
        }
      }
    }
    before.deletedReturns.addAll(apart.deletedReturns);
    ops[old] = before;
    await _allConverge('${old.name} is back');
    // A sale it deleted that the shop keeps is on the review list, once.
    for (final uuid in apart.deletedInvoices) {
      if (await SimShop.row(sim.hub, 'invoices', uuid) == null) continue;
      final lines = await sim.hub.db.query('audit_log',
          where: 'action = ? AND details LIKE ?',
          whereArgs: [AuditAction.syncDeleteKept.db, '%"row":"$uuid"%']);
      expect(lines, hasLength(1),
          reason: '${sim.hub.name}: the sale $uuid ${old.name} deleted is '
              'kept and on the review list');
    }
    expect((await HubChange.state(old.db)).handOverDue, isFalse,
        reason: '${old.name} handed its card key and pool over');
    expect((await HubChange.state(sim.hub.db)).lockedPool, isNull,
        reason: '${sim.hub.name}: no card pool is locked any more');
  }

  /// THE OWNER MOVES THE HUB TO A COUNTER that is connected ("Move the main
  /// device here"): the target takes everything, asks for the hand-over,
  /// makes itself the main device and tells the old one, which becomes its
  /// counter by itself. Now and then the connection is CUT half-way: then
  /// either the target took over (and reaches the old Hub itself), or it
  /// is still a counter and its next greeting ends the move. Either way:
  /// exactly one main device, nothing lost. The other counters scan the
  /// new main device's code.
  Future<void> _moveTheHub(SimDevice target) async {
    final old = sim.hub;
    final number = (await target.identity()).deviceNo;
    story.add('THE HUB IS MOVED to ${target.name}');
    final live = await SimLive.open(sim, target);
    await live.caughtUp;
    await HubChange.startMove(old.db, number, approvedBy: 'Owner');
    if (random.nextInt(3) == 0) {
      final hubSide = random.nextBool();
      final cut = 1 + random.nextInt(5);
      story.add('   the connection is cut after $cut more messages of '
          '${hubSide ? 'the Hub' : target.name}');
      live.cutAfter(hubSide, cut);
    }
    await live.news(old);
    await live.done;
    if (!await HubMoves.isMain(target)) {
      story.add('   ${target.name} is still a counter: it greets the Hub '
          'again, and the move is off');
      final again = await sim.sync(target);
      expect(again.refused, isNull, reason: target.name);
      expect(await HubChange.moving(old.db), isNull,
          reason: 'the move is off');
      expect(await HubMoves.isMain(old), isTrue);
      _hubChanged('move called off');
      return;
    }
    if (await Reconcile.replaced(old.db) == null) {
      // Its word never reached the old Hub: it reaches it now.
      expect(await HubMoves.tell(sim, target, old), isTrue,
          reason: '${old.name} is told');
    }
    expect(await HubChange.finishMove(old.db), isTrue,
        reason: '${old.name} becomes a counter by itself');
    expect(await HubMoves.isMain(old), isFalse, reason: old.name);
    sim.hub = target;
    sim.clients
      ..remove(target)
      ..add(old);
    _seat(target, hub: true);
    _seat(old, hub: false);
    stale.clear();
    for (final client in active) {
      if (client == old) continue;
      await HubMoves.follow(sim, client, target, random, story.add);
    }
    story.add('   ${target.name} is the main device, ${old.name} its counter');
    _hubChanged('moved');
  }

  Future<void> run() async {
    try {
      await _run();
    } on Object {
      // The last steps are what somebody chasing the failure needs.
      // (With the trace on, all of it.)
      final tail = story.length > 80 && !_trace
          ? story.sublist(story.length - 80)
          : story;
      printOnFailure(tail.join('\n'));
      // (The old main device is in no list of the simulator while away.)
      await formerHub?.close();
      rethrow;
    }
  }

  Future<void> _run() async {
    // The shop has a past before anybody joins (app 2.0.7: a whole year).
    for (final uuid in await vans.past(stock: stock)) {
      more.realSales[uuid] = sim.hub;
    }
    await _works(sim.hub, 30 + random.nextInt(40));
    await _join('Counter 2');

    final rounds = 10 + random.nextInt(6);
    final joinThirdAt = 2 + random.nextInt(4);
    // APP 1.4.3: one of them is removed in the middle of the day as well,
    // and comes back some rounds later. (Drawn only when the feature is
    // on: without it the day is the day it was.)
    final handIn = Ops14d.on(Feature14d.handIn);
    var removeAt = handIn ? joinThirdAt + 1 + random.nextInt(3) : -1;
    var backAt = handIn ? removeAt + 1 + random.nextInt(4) : -1;
    // APP 1.4.3 (`hubChange`): a counter is promoted while the Hub is
    // away, and the Hub comes back rounds later; the Hub is moved. One at
    // a time, and never while a removed device has not handed in: what
    // cannot happen yet waits for the next round.
    final hubChange = Ops14d.on(Feature14d.hubChange);
    var promoteAt = hubChange ? joinThirdAt + 1 + random.nextInt(4) : -1;
    var formerBackAt = hubChange ? promoteAt + 1 + random.nextInt(4) : -1;
    var moveAt =
        hubChange ? joinThirdAt + 1 + random.nextInt(rounds - joinThirdAt) : -1;
    for (var round = 0; round < rounds; round++) {
      story.add('--- round $round');
      if (round == joinThirdAt) {
        await _joinAfterAFailedTry('Counter 3');
        if (vans.vans && active.isNotEmpty) {
          await vans.equip(active[vans.random.nextInt(active.length)]);
        }
      }
      if (round == removeAt && formerHub != null) {
        removeAt++;
        backAt++;
      }
      if (round == removeAt && active.length > 1) {
        await _removeOneInTheMiddleOfAnUpload(atTheEnd: false);
      }
      if (round == backAt) {
        for (final device in away.toList()) {
          await _comesBack(device);
        }
      }
      if (round == promoteAt) {
        final chosen = away.isEmpty && formerHub == null
            ? await _anyCounter(asked: false)
            : null;
        if (chosen != null) {
          await _promoteWhileTheHubIsAway(chosen);
        } else {
          promoteAt++;
          formerBackAt++;
        }
      }
      if (round == formerBackAt && formerHub != null) {
        await _theFormerHubIsBack();
      }
      if (round == moveAt) {
        final target = away.isEmpty && formerHub == null
            ? await _anyCounter(asked: true)
            : null;
        if (target != null) {
          await _moveTheHub(target);
        } else {
          moveAt++;
        }
      }
      final steps = 4 + random.nextInt(7);
      for (var i = 0; i < steps; i++) {
        await _something();
        if (_trace) await _traceRows();
        if (_traceLinksToo) await _traceLinks();
      }
      // Now and then everybody catches up and is compared with the Hub.
      if (random.nextInt(3) == 0) await _allConverge('round $round');
    }
    if (formerHub != null) await _theFormerHubIsBack();
    await _allConverge('the end');
    await _removeOneInTheMiddleOfAnUpload();
    // The day was a day: work went up, and it was not all plain sailing.
    final fromCounters = (await sim.hub.db.rawQuery(
      'SELECT COUNT(*) AS n FROM invoices WHERE invoice_no >= ?',
      [SyncSchema.numberSpan],
    ))
        .first['n']! as int;
    expect(fromCounters, greaterThan(0),
        reason: "the counters' sales are on the Hub");
    expect(sales, isNotEmpty);
    if (Platform.environment['SOUQI_CHAOS_STATS'] == '1') {
      final notes = await sim.hub.db.rawQuery(
        "SELECT action, COUNT(*) AS n FROM audit_log "
        "WHERE action LIKE 'SYNC_%' GROUP BY action",
      );
      // ignore: avoid_print
      print('chaos: ${sales.length} followed sales, $fromCounters sales of '
          'counters on the Hub, $uploaded rows sent up while settling, '
          '$passes passes to rest, notes ${{
        for (final row in notes) row['action']: row['n'],
      }}, invoices on the Hub: ${(await sim.hub.db.rawQuery('SELECT COUNT(*) AS n FROM invoices')).first['n']}, '
          'ledger: ${(await sim.hub.db.rawQuery('SELECT COUNT(*) AS n FROM debt_transactions')).first['n']}, '
          'shifts: ${(await sim.hub.db.rawQuery('SELECT COUNT(*) AS n FROM shifts')).first['n']}, '
          'stock movements made ${goods.length}, '
          'purchases ${bought.book.count('purchases')}, returns '
          '${bought.book.count('purchase_returns')}, supplier entries '
          '${bought.book.count('supplier_transactions')}, with the main '
          'device\'s yes ${bought.done}, orders and files ${orders.done}, '
          '1.4d steps done ${more.done}, devices retired ${retired.length}, '
          'main device changes $hubChanges, vans and archive ${vans.done}, '
          '${vans.archived.length} sales archived, ${vans.field.read} '
          'messages to distributors read');
    }
  }

  /// Rows of the counters the Hub acknowledged, and how many rounds of
  /// everybody it took to come to rest.
  int uploaded = 0;
  int passes = 0;

  Future<void> _something() async {
    // APP 1.4.3 — nothing is drawn for it while its features are off.
    final former = formerHub;
    if (former != null && random.nextInt(5) == 0) {
      // The old Hub, away, does not know that it was replaced: it is still
      // the main device of its own shop, and its owner goes on.
      if (random.nextBool()) await _clientSells(former);
      await _works(former, 1 + random.nextInt(8));
      return;
    }
    if (away.isNotEmpty && random.nextInt(5) == 0) {
      // A removed phone does not know: it goes on working.
      final gone = away.elementAt(random.nextInt(away.length));
      if (random.nextBool()) await _clientSells(gone);
      await _works(gone, 1 + random.nextInt(8));
      return;
    }
    if (Chaos14d.any && random.nextInt(4) == 0) {
      final devices = [sim.hub, ...active];
      final device = devices[random.nextInt(devices.length)];
      await more.step(device);
      await goods.note(device);
      return;
    }
    if (stock && orders.wants) {
      final devices = [sim.hub, ...active];
      final device = devices[_orderDice.nextInt(devices.length)];
      await orders.step(device);
      await more.books.note(device);
      await goods.note(device);
      await bought.book.note(device);
      // (And the day goes on.)
    }
    if (vans.wants) {
      await vans.step(active);
      for (final device in [sim.hub, ...active]) {
        await goods.note(device);
      }
      // (And the day goes on.)
    }
    if (stock && random.nextInt(6) == 0) {
      final devices = [sim.hub, ...active];
      final device = devices[random.nextInt(devices.length)];
      await bought.step(device);
      await goods.note(device);
      return;
    }
    if (active.isEmpty) {
      // (`hubChange`: the only counter was promoted; the old Hub is away.)
      await _works(sim.hub, 1 + random.nextInt(25));
      return;
    }
    final client = active[random.nextInt(active.length)];
    switch (random.nextInt(24)) {
      case 0 || 1 || 2 || 3:
        await _works(sim.hub, 1 + random.nextInt(25));
      case 4 || 5 || 6 || 7:
        await _works(client, 1 + random.nextInt(10));
      case 8 || 9:
        await _clientSells(client);
      case 10 || 11 || 12:
        story.add('${client.name}: one connection');
        final result = await sim.sync(client);
        expect(result.refused, isNull, reason: client.name);
      case 13 || 14:
        // A connection that dies after a few of the Hub's messages;
        // whatever was applied on either side stays applied, and the next
        // one goes on from there.
        final cut = 1 + random.nextInt(5);
        story.add('${client.name}: a connection cut after $cut from the Hub');
        await sim.sync(client, cutAfter: cut);
      case 15:
        final cut = 1 + random.nextInt(5);
        story.add('${client.name}: a connection cut after $cut of its own');
        await sim.sync(client, cutClientAfter: cut);
      case 16 || 17:
        // THE HUB WROTE THE BATCH AND NEVER SAID SO — its answer is lost,
        // and now and then the Hub's app dies with it.
        story.add('${client.name}: the answer to an upload is lost');
        await sim.sync(
          client,
          cutHubBefore: (m) => m.type == SyncMessageType.pushAck,
        );
        if (random.nextBool()) await _restart(sim.hub);
      case 18:
        await _aBatchTwice(client);
      case 19:
        await _anOldBatchAgain(client);
      case 20:
        await _restart(client);
      case 21:
        await _restart(sim.hub);
      case 22:
        if (random.nextBool()) {
          story.add('hub: tidies its log');
          await SyncRepository(sim.hub.db).compact();
        } else {
          story.add('${client.name}: tidies its log');
          final before = await SyncRepository(client.db).pendingUploads();
          await SyncRepository(client.db).compact();
          final after = await SyncRepository(client.db).pendingUploads();
          expect(after.records, before.records,
              reason: 'tidying a counter\'s log drops no unsent record');
        }
      case 23:
        // The phone's clock is wrong by up to three hours either way.
        client.clockSkew = Duration(minutes: random.nextInt(360) - 180);
        story.add('${client.name}: its clock is off by ${client.clockSkew}');
    }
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
      cipher: before.cipher,
      stock: stock,
      places: places,
    )
      ..deletedInvoices.addAll(before.deletedInvoices)
      ..deletedExpenses.addAll(before.deletedExpenses)
      ..deletedReturns.addAll(before.deletedReturns);
  }

  Future<void> _works(SimDevice device, int steps) async {
    story.add('${device.name}: $steps changes');
    final work = ops[device]!;
    final from = work.journal.length;
    for (var i = 0; i < steps; i++) {
      await work.step();
    }
    story.add('   ${work.journal.sublist(from).join(' | ')}');
    // Whatever it made is written down before anybody else can have it.
    await more.books.note(device);
    await goods.note(device);
    await bought.book.note(device);
  }

  Future<void> _join(String name) async {
    story.add('$name joins');
    final device = await sim.join(name);
    ops[device] = ShopOps(
      device.db,
      random,
      client: true,
      name: 'c${sim.clients.length}x',
      cipher: device.cipher,
      stock: stock,
      places: places,
    );
  }

  /// The first try loses its connection after the copy arrived: the phone
  /// stays what it was and the Hub gives the seat back. Then it joins.
  Future<void> _joinAfterAFailedTry(String name) async {
    story.add('$name: a join that dies half-way');
    final seats = await DeviceRepository.activeCount(sim.hub.db);
    await expectLater(
      sim.join(name, fault: (step) {
        if (step == 'copied') throw const FileSystemException('chaos');
      }),
      throwsA(anything),
    );
    expect(await DeviceRepository.activeCount(sim.hub.db), seats,
        reason: 'the seat of a join that failed is free again');
    await _join(name);
  }

  /// A sale on the counter itself that is followed to the end: with one of
  /// the shop's products when it has any, on credit now and then.
  Future<void> _clientSells(SimDevice client) async {
    final products = await client.db.query('products', columns: ['id']);
    final product = products.isEmpty
        ? null
        : products[random.nextInt(products.length)]['id']! as int;
    final customers = await client.db.query('customers', columns: ['id']);
    final customer = customers.isEmpty || random.nextBool()
        ? null
        : customers[random.nextInt(customers.length)]['id']! as int;
    final id = await client.db.transaction((txn) async {
      await txn.rawUpdate(
          "UPDATE counters SET value = value + 1 WHERE name = 'invoice_no'");
      final no = (await txn.query('counters', where: "name = 'invoice_no'"))
          .single['value']! as int;
      final invoice = await insertInvoice(txn, invoiceNo: no);
      if (customer != null) {
        await txn.update('invoices', {'customer_id': customer},
            where: 'id = ?', whereArgs: [invoice]);
      }
      if (product != null) {
        await insertInvoiceItem(txn, invoiceId: invoice, productId: product);
      }
      await SimStock.soldByHand(txn, invoice);
      if (customer != null) {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        await txn.insert('debt_transactions', {
          'customer_id': customer,
          'type': 'DEBT',
          'direction': 1,
          'amount_base_minor': 700,
          'invoice_id': invoice,
          'invoice_no': no,
          'created_at': now,
          'recorded_at': now,
        });
      }
      return invoice;
    });
    final row =
        (await client.db.query('invoices', where: 'id = ?', whereArgs: [id]))
            .single;
    story.add('${client.name}: sells ${row['invoice_no']}'
        '${customer == null ? '' : ' on credit'}');
    sales[SyncSchema.uuidText(row['uuid'])] =
        (maker: client, header: _header(row));
    await more.books.note(client);
    await goods.note(client);
  }

  /// What of a sale never changes, whoever touches it afterwards.
  static Map<String, Object?> _header(Map<String, Object?> row) => {
        for (final column in const [
          'invoice_no',
          'series_no',
          'series_prefix',
          'total_minor',
          'total_base_minor',
          'created_at',
        ])
          if (row.containsKey(column)) column: row[column],
      };

  /// The Hub gets the client's next batch — and then the very same batch
  /// once more (its answer to the first never arrived, the client sent it
  /// again). The second writes nothing. The client itself has heard
  /// neither answer: its next connection finds out where the Hub is.
  Future<void> _aBatchTwice(SimDevice client) async {
    final batch = await sim.nextBatch(client);
    if (batch.rows.isEmpty) return;
    story.add('${client.name}: a batch of ${batch.rows.length} arrives twice');
    final first = await sim.deliver(client, batch);
    final lines = await SyncRepository(sim.hub.db).head();
    final second = await sim.deliver(client, batch);
    expect(second.applied, isFalse, reason: 'the same batch again');
    expect(second.to, first.to);
    expect(await SyncRepository(sim.hub.db).head(), lines,
        reason: 'a batch that arrives twice writes nothing');
    stale[client] = batch;
  }

  /// A batch from long ago turns up (a retry stuck in some queue): the Hub
  /// is past it and writes nothing.
  Future<void> _anOldBatchAgain(SimDevice client) async {
    final batch = stale[client];
    if (batch == null) return;
    story.add('${client.name}: an old batch turns up again');
    final lines = await SyncRepository(sim.hub.db).head();
    final result = await sim.deliver(client, batch);
    expect(result.applied, isFalse, reason: 'a batch out of its turn');
    expect(await SyncRepository(sim.hub.db).head(), lines);
  }

  /// Everybody sends and takes until nothing moves any more — and until the
  /// archive that was begun is finished and followed by everybody.
  Future<void> _allConverge(String when) async {
    story.add('everybody catches up ($when)');
    do {
      await _settle(when);
    } while (await vans.settleArchive(active));
    await _expectAtRest(when);
  }

  Future<void> _settle(String when) async {
    final hubLog = SyncRepository(sim.hub.db);
    for (var pass = 0;; pass++) {
      var moved = 0;
      final headBefore = await hubLog.head();
      for (final client in active) {
        final result = await sim.syncThroughCuts(client);
        expect(result.refused, isNull, reason: '${client.name}, $when');
        expect(result.caughtUp, isTrue, reason: '${client.name}, $when');
        expect(result.stuck, isEmpty, reason: '${client.name}, $when');
        moved += result.pushed + result.changed;
        uploaded += result.pushed;
        passes++;
      }
      // A BATCH THE HUB TOOK WHOSE ANSWER WAS CUT OFF moved too, although
      // the device that sent it never counted it (it only learns, at its
      // next greeting, that the Hub has it): the Hub's log grew, and the
      // other devices have that to fetch. (Seed 1022 came to "rest" with a
      // product one counter had sent up and the other had not been to
      // collect.)
      if (await hubLog.head() != headBefore) moved++;
      if (moved == 0) break;
      if (pass > 12) fail('$when: the shop never comes to rest');
    }
  }

  Future<Map<String, int>> _balances(SimDevice device) async => {
        for (final row in await device.db.rawQuery(
          'SELECT c.uuid, COALESCE(SUM(d.direction * d.amount_base_minor), 0) '
          'AS balance FROM customers c LEFT JOIN debt_transactions d '
          'ON d.customer_id = c.id GROUP BY c.id',
        ))
          SyncSchema.uuidText(row['uuid']): row['balance']! as int,
      };

  /// THE 1.4c TWIN RULE (docs/sync-design.md, "What building 1.4c
  /// settled"; the applier's `twin:` keys): a ledger entry is never deleted
  /// nor re-keyed on any device. When two reversals of one entry meet, the
  /// main device keeps the first and drops the second (a tombstone,
  /// `SYNC_DROPPED`); on the device whose reversal lost, its OWN row
  /// STANDS IN for the main device's (`twin:<main's uuid>` → its id). One
  /// reversal everywhere, every balance the same — that row merely has
  /// another uuid, note, shift and time there. (Seed 1093 of
  /// `SOUQI_14D=all`: the old main device and the promoted one both voided
  /// one sale while apart; coordinator, 9 Dec: designed.)
  ///
  /// In [mine] ([device]'s rows), each such row is checked against the main
  /// device's ([hub]) — the same customer, type, direction, amount and
  /// entry it reverses; the main device holds no row of its uuid — and is
  /// then read as the main device's row, and every link to it as a link to
  /// that row.
  Future<void> _readStandIns(
    SimDevice device,
    Map<String, Map<String, Map<String, Object?>>> mine,
    Map<String, Map<String, Map<String, Object?>>> hub,
    String reason,
  ) async {
    final ledger = mine['debt_transactions']!;
    final main = hub['debt_transactions']!;
    final standIns = <String, String>{};
    // (The applier's `twinPrefix`, which is private to it.)
    const twinPrefix = 'twin:';
    for (final MapEntry(:key, :value)
        in (await SyncStore(device.db).readPrefix(twinPrefix)).entries) {
      final theirs = key.substring(twinPrefix.length);
      final rows = await device.db.query('debt_transactions',
          columns: ['uuid'], where: 'id = ?', whereArgs: [value]);
      expect(rows, hasLength(1),
          reason: '$reason — the entry that stands in for $theirs is here');
      final own = SyncSchema.uuidText(rows.single['uuid']);
      if (own != theirs) standIns[own] = theirs;
    }
    if (standIns.isEmpty) return;
    // Links to a stand-in are links to the main device's row.
    for (final rows in mine.values) {
      for (final row in rows.values) {
        for (final MapEntry(:key, :value) in row.entries.toList()) {
          if (value is String && standIns.containsKey(value)) {
            row[key] = standIns[value];
          }
        }
      }
    }
    for (final MapEntry(key: own, value: theirs) in standIns.entries) {
      final standing = ledger[own]!;
      final kept = main[theirs];
      expect(kept, isNotNull,
          reason: '$reason — the main device holds $theirs ($own stands in '
              'for it)');
      expect(main.containsKey(own), isFalse,
          reason: '$reason — the main device dropped $own: it keeps '
              '$theirs');
      expect(ledger.containsKey(theirs), isFalse,
          reason: '$reason — $own stands in for $theirs: not both');
      for (final column in const [
        'customer_id',
        'type',
        'direction',
        'amount_base_minor',
        'reverses_id',
      ]) {
        expect(standing[column], kept![column],
            reason: '$reason — $own stands in for $theirs: the same $column');
      }
      ledger
        ..remove(own)
        ..[theirs] = {...kept!};
    }
    story.add('   ${device.name}: ${standIns.length} ledger '
        '${standIns.length == 1 ? 'entry stands' : 'entries stand'} in for '
        'the main device\'s');
  }

  Future<void> _expectAtRest(String when) async {
    final hub = await shopRows(sim.hub);
    final hubBalances = await _balances(sim.hub);
    final hubDb = sim.hub.db;
    expect(await hubDb.rawQuery('PRAGMA foreign_key_check'), isEmpty,
        reason: '$when — hub: every link points somewhere');
    expect((await hubDb.query('local_state')).single['paused'], 0,
        reason: '$when — hub: the sync triggers are on');

    for (final client in active) {
      final reason = '${client.name}, $when';
      final identity = await client.identity();
      // 1. The same shop. (A ledger entry of this device that stands in
      // for the main device's is read as the main device's.)
      final mine = await shopRows(client);
      await _readStandIns(client, mine, hub, reason);
      // (A distributor's phone holds less, on purpose.)
      final isField = await vans.isField(client);
      if (isField) {
        try {
          await vans.expectField(client, when: when, wanted: hub, mine: mine);
        } on TestFailure catch (failure) {
          // What the devices know about the rows it names.
          final text = '$failure';
          final uuids = {
            for (final m in RegExp("'?([0-9a-f]{32})'?: ").allMatches(text))
              m[1]!,
          };
          for (final table in SyncSchema.tables) {
            for (final uuid in uuids.take(4)) {
              if (mine[table]!.containsKey(uuid) ||
                  hub[table]!.containsKey(uuid)) {
                story.addAll(await _explain(table, uuid));
              }
            }
          }
          rethrow;
        }
      }
      for (final table in isField ? const <String>[] : SyncSchema.tables) {
        final here = mine[table]!.keys.toSet();
        final there = hub[table]!.keys.toSet();
        for (final uuid in {
          ...there.difference(here),
          ...here.difference(there),
        }.take(3)) {
          story.addAll(await _explain(table, uuid));
        }
        expect(here, there, reason: '$reason — $table: the same rows');
        for (final MapEntry(key: uuid, value: row) in hub[table]!.entries) {
          if ('${mine[table]![uuid]}' != '$row') {
            story.addAll(await _explain(table, uuid));
          }
          expect(mine[table]![uuid], row, reason: '$reason — $table $uuid');
        }
      }
      // 3. Every customer owes the same, and no ledger entry is taken back
      // twice on any device (a stand-in included).
      expect(await _balances(client), hubBalances, reason: reason);
      expect(
        await client.db.rawQuery(
          'SELECT reverses_id, COUNT(*) AS n FROM debt_transactions '
          'WHERE reverses_id IS NOT NULL GROUP BY reverses_id '
          'HAVING COUNT(*) > 1',
        ),
        isEmpty,
        reason: '$reason — no ledger entry is taken back twice here',
      );
      // 4. Nothing waits, anywhere.
      expect(await SyncOutbox(client.db).isEmpty, isTrue,
          reason: '$reason — nothing is left to send');
      expect((await SyncRepository(client.db).pendingUploads()).shown, 0,
          reason: reason);
      expect(await SyncStore(client.db).pendingCount(), 0,
          reason: '$reason — no row of the Hub is left waiting');
      expect(await SyncReceiver.waitingCount(hubDb, identity.deviceNo), 0,
          reason: '$reason — no row of its own waits on the Hub');
      expect(await client.db.rawQuery('PRAGMA foreign_key_check'), isEmpty,
          reason: '$reason — every link points somewhere');
      expect((await client.db.query('local_state')).single['paused'], 0,
          reason: '$reason — the sync triggers are on');
      // The Hub knows that the device has nothing left.
      final known = (await DeviceRepository(hubDb).devices())
          .singleWhere((d) => d.deviceNo == identity.deviceNo);
      expect(known.pendingUploads, 0, reason: '$reason — as the Hub sees it');
      expect(known.waitingRows, 0, reason: reason);
    }

    // 6. EXACTLY ONE MAIN DEVICE (app 1.4.3): the one everybody follows.
    // (An old Hub that is away still thinks it is one — it does not know.)
    expect(await HubMoves.isMain(sim.hub), isTrue,
        reason: '$when — ${sim.hub.name} is the main device');
    for (final client in active) {
      expect(await HubMoves.isMain(client), isFalse,
          reason: '$when — ${client.name} is a counter');
      expect(await SyncStore(client.db).readBytes(SyncStore.hubKey),
          sim.hub.publicKey,
          reason: '$when — ${client.name} follows ${sim.hub.name}');
    }
    // One row per device number in every device's list of devices (a
    // counter admitted again over a code keeps its number: no second row).
    for (final device in [sim.hub, ...active]) {
      expect(
        await device.db.rawQuery(
          'SELECT device_no, COUNT(*) AS n FROM devices '
          'GROUP BY device_no HAVING COUNT(*) > 1',
        ),
        isEmpty,
        reason: '$when — ${device.name}: one devices row per number',
      );
    }

    // 2. Every sale a counter made: on the Hub, as it was made — or
    // deleted by the Hub's owner, and then nowhere.
    // (What went into the archive is gone as well — `ChaosVans` saw it go.)
    final deleted = {
      ...await _deleted((work) => work.deletedInvoices, 'invoices'),
      ...await vans.goneNow(),
    };
    final onHub = {
      for (final row in await hubDb.query('invoices'))
        SyncSchema.uuidText(row['uuid']): row,
    };
    for (final MapEntry(key: uuid, value: sale) in sales.entries) {
      // (A removed device that has come back and handed in is not excused:
      // its sales are on the Hub like anybody's.)
      if (away.contains(sale.maker) || sale.maker == formerHub) continue;
      final number = sale.header['invoice_no'];
      if (deleted.contains(uuid)) {
        expect(onHub.containsKey(uuid), isFalse,
            reason: '$when — sale $number was deleted');
        continue;
      }
      // (While the old Hub is away, what only it took — a hand-in, a push
      // the promoted counter never pulled — waits for it: seed 1004.)
      final former = formerHub;
      if (!onHub.containsKey(uuid) &&
          former != null &&
          await SimShop.row(former, 'invoices', uuid) != null) {
        continue;
      }
      expect(onHub.containsKey(uuid), isTrue,
          reason: '$when — sale $number of ${sale.maker.name} is on the Hub');
      expect(_header(onHub[uuid]!), sale.header,
          reason: '$when — sale $number is what was sold');
      final maker = await sale.maker.identity();
      expect((number! as int) ~/ SyncSchema.numberSpan, maker.deviceNo,
          reason: '$when — $number is of its device\'s block');
    }
    // No number twice, of any kind of paper.
    for (final (table, column) in const [
      ('invoices', 'invoice_no'),
      ('invoice_returns', 'return_no'),
      ('debt_transactions', 'receipt_no'),
      ('purchases', 'purchase_no'),
      ('purchase_returns', 'return_no'),
      ('purchase_orders', 'order_no'),
      ('supplier_transactions', 'receipt_no'),
    ]) {
      expect(
        await hubDb.rawQuery(
          'SELECT "$column", COUNT(*) AS n FROM "$table" '
          'WHERE "$column" IS NOT NULL GROUP BY "$column" HAVING COUNT(*) > 1',
        ),
        isEmpty,
        reason: '$when — no $column was given twice',
      );
    }

    // 5. Money never vanishes — every document of every device, the
    // ledger, merged customers, renewals (`Chaos14d.expectAtRest`).
    await more.expectAtRest(
      active,
      away: {...away, ?formerHub},
      deletedInvoices: deleted,
      deletedExpenses:
          await _deleted((work) => work.deletedExpenses, 'expenses'),
      deletedReturns:
          await _deleted((work) => work.deletedReturns, 'invoice_returns'),
      apart: formerHub,
      when: when,
    );
    // THE GOODS LAW (app 2.0.0), and no movement is lost. (Between those who
    // hold the whole shop.)
    final whole = await vans.whole(active);
    await SimStock.expectGoodsLaw(sim.hub, whole, when: when);
    // Law 4, transfers, and the stocktakes (app 2.0.2).
    await SimPlaces.expectPlaceLaw(sim.hub, active, when: when);
    await goods.expectOnMain(
      sim.hub,
      excused: {...away, ?formerHub},
      when: when,
    );
    // WHAT IS OWED TO THE SUPPLIERS, and no delivery or payment is lost
    // (app 2.0.1).
    await SimPurchases.expectPurchaseLaw(
      sim.hub,
      whole,
      away: {...away, ?formerHub},
      when: when,
    );
    await bought.book.expectOnMain(
      sim.hub,
      excused: {...away, ?formerHub},
      when: when,
    );
    // What is still expected of the orders, and what expires (app 2.0.6).
    await ChaosOrders.expectOrderLaw(sim.hub, whole, when: when);
    // The two laws of the cards: no two devices can sell the same card,
    // and none was sold twice (nobody released a removed device's cards).
    await cards.expectOneOwner([sim.hub, ...active]);
    expect(
      await hubDb.query('audit_log',
          columns: ['id'], where: "action = 'CODE_SOLD_TWICE'"),
      isEmpty,
      reason: '$when — no card was sold twice',
    );
  }

  /// THE OWNER REMOVES A DEVICE WHILE IT IS SENDING. What the Hub had
  /// acknowledged stays, whole; what it had not is still on the removed
  /// phone, whole; the others go on, and the shop is consistent.
  ///
  /// APP 1.4.3: THE PHONE COMES BACK. Not knowing that it was removed it
  /// has worked on; at its next connection — cut wherever — the Hub lets
  /// it hand in everything it had not sent, once, then retires it and
  /// refuses it for good ([_comesBack]). Nothing it made is lost. (App
  /// 1.4.2 refused it and its unsent work never reached the shop.) With
  /// [atTheEnd] false — the `handIn` switch: a removal in the middle of the
  /// day too — the day goes on meanwhile and the phone comes back rounds
  /// later.
  Future<void> _removeOneInTheMiddleOfAnUpload({bool atTheEnd = true}) async {
    // (App 1.4.4: an old main device that is back is retired, not a
    // counter — after a promote and a removal nobody may be left.)
    if (active.isEmpty) {
      story.add('nobody to remove: the main device is alone');
      return;
    }
    final gone = active[random.nextInt(active.length)];
    final identity = await gone.identity();
    story.add('${gone.name} works, starts to send, and is removed');
    for (var i = 0; i < 4; i++) {
      await _clientSells(gone);
    }
    await _works(gone, 12);
    gone.pushLimit = 3;
    // Hello, then one or two batches — and the line is gone.
    await sim.sync(gone, cutClientAfter: 2 + random.nextInt(2));
    final unsent = await SyncRepository(gone.db).pendingUploads();
    final known = (await DeviceRepository(sim.hub.db).devices())
        .singleWhere((d) => d.deviceNo == identity.deviceNo);
    story.add('   it still holds ${unsent.records} records; the Hub was '
        'told ${known.pendingUploads}');
    expect(
      await DeviceRepository(sim.hub.db)
          .revoke(identity.deviceNo, unsent: known.pendingUploads),
      isTrue,
    );
    removed.add(gone);
    away.add(gone);
    // (What waits on the Hub for it — rows whose parent had not come — is
    // kept: its hand-in may still bring the parent.)
    if (!atTheEnd) return;

    await _works(sim.hub, 10);
    story.add('${gone.name}, not knowing, works on');
    for (var i = 0; i < 2; i++) {
      await _clientSells(gone);
    }
    await _works(gone, 8);
    await _allConverge('while ${gone.name} is away');
    for (final device in away.toList()) {
      await _comesBack(device);
    }
    // Whatever of a sale reached the Hub reached it whole: a sale is one
    // batch or several, but its lines never stand without it.
    expect(await sim.hub.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    expect(
      await sim.hub.db.rawQuery(
        'SELECT t.id FROM invoice_items t LEFT JOIN invoices i '
        'ON i.id = t.invoice_id WHERE i.id IS NULL',
      ),
      isEmpty,
    );
    await _allConverge('after the hand-in');
  }

  static String _hex(Object? uuid) =>
      '$uuid'.replaceAll('-', '').toLowerCase();

  /// A REMOVED DEVICE CONNECTS AGAIN (app 1.4.3) — through connections cut
  /// at random places. What must hold:
  ///  - the Hub takes everything the device had not sent, exactly once
  ///    (the book of documents is checked at the next rest: the device is
  ///    not "away" any more, so nothing of it may be missing);
  ///  - every sale and return that arrived now is on the owner's review
  ///    list, once;
  ///  - the Hub retires the device and keeps nothing for it; a second
  ///    connection is refused and changes nothing;
  ///  - the device knows, has nothing left to send, and sells nothing.
  /// A retired device is OUT OF THE SHOP: it is not compared with the Hub
  /// any more (it gets no row of the shop from the moment it is removed).
  Future<void> _comesBack(SimDevice gone) async {
    final hubDb = sim.hub.db;
    final no = (await gone.identity()).deviceNo;
    await more.books.note(gone);
    final unsent = await SyncRepository(gone.db).pendingUploads();
    story.add('${gone.name} (removed) connects again with '
        '${unsent.records} records to hand in');
    Future<Map<String, Set<String>>> papers() async => {
          for (final table in const ['invoices', 'invoice_returns'])
            table: {
              for (final row in await hubDb.query(table, columns: ['uuid']))
                SyncSchema.uuidText(row['uuid']),
            },
        };
    final before = await papers();

    final result = await sim.syncThroughCuts(gone);
    expect(result.refused, SyncRefusal.revoked, reason: gone.name);
    expect(result.handedIn, isTrue,
        reason: '${gone.name} handed in everything (the Hub said '
            '${result.refusal})');
    away.remove(gone);
    retired.add(gone);

    // The Hub: retired, nothing kept for it.
    expect(await Ops14d.isRetired(hubDb, no), isTrue, reason: gone.name);
    expect(await Ops14d.handInOpen(hubDb, no), isFalse, reason: gone.name);
    expect(await SyncReceiver.waitingCount(hubDb, no), 0,
        reason: '${gone.name}: nothing of it waits on the Hub');
    // The device: knows, nothing left, sells nothing.
    expect(await Ops14d.knowsItWasRemoved(gone.db), isTrue, reason: gone.name);
    expect(await SyncOutbox(gone.db).isEmpty, isTrue,
        reason: '${gone.name}: everything was handed in');
    await expectLater(
      insertInvoice(gone.db, invoiceNo: 999999),
      throwsA(anything),
      reason: '${gone.name}: a removed device records nothing more',
    );

    // Every paper that arrived now is shown to the owner, once.
    final after = await papers();
    final shown = await Ops14d.handedIn(hubDb, no);
    for (final (table, kind) in const [
      ('invoices', 'sale'),
      ('invoice_returns', 'return'),
    ]) {
      for (final uuid in after[table]!.difference(before[table]!)) {
        expect(
          shown.where((item) =>
              item.details['kind'] == kind &&
              _hex(item.details['row']) == _hex(uuid)),
          hasLength(1),
          reason: '${gone.name}: the handed-in $kind $uuid is on the '
              'review list once',
        );
      }
    }

    // A second connection is refused and changes nothing.
    final head = await SyncRepository(hubDb).head();
    final again = await sim.sync(gone);
    expect(again.refused, SyncRefusal.revoked);
    expect(again.pushed, 0);
    expect(await SyncRepository(hubDb).head(), head,
        reason: '${gone.name}: a retired device changes nothing');
    // "OK for all of «device»", now and then.
    if (random.nextBool()) {
      await Ops14d.keepAllHandedIn(hubDb, no);
      expect(await Ops14d.handedIn(hubDb, no), isEmpty);
    }
  }
}
