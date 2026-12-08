import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/sync_outbox.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_receiver.dart';
import 'package:souqi/data/sync/sync_spec.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'shop_ops.dart';
import 'simulator.dart';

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
/// By default a handful of seeds (a few minutes). A long run:
///   `set SOUQI_CHAOS=200` (seeds), `set SOUQI_CHAOS_FROM=1000` (first one).
void main() {
  setUpAll(sqfliteFfiInit);

  final seeds = int.tryParse(Platform.environment['SOUQI_CHAOS'] ?? '') ?? 4;
  final from =
      int.tryParse(Platform.environment['SOUQI_CHAOS_FROM'] ?? '') ?? 100;

  for (var seed = from; seed < from + seeds; seed++) {
    test('seed $seed', () async {
      final sim = await Sim.open(seed: seed);
      addTearDown(sim.close);
      final chaos = _Chaos(sim, Random(seed));
      await chaos.run();
    }, timeout: const Timeout(Duration(minutes: 15)));
  }
}

class _Chaos {
  _Chaos(this.sim, this.random) {
    ops[sim.hub] =
        ShopOps(sim.hub.db, random, name: 'h', cipher: sim.hub.cipher);
  }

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
    for (final device in [sim.hub, ...active]) {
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
    for (final device in [sim.hub, ...active]) {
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

  final Set<SimDevice> removed = {};

  List<SimDevice> get active =>
      [for (final c in sim.clients) if (!removed.contains(c)) c];

  Future<void> run() async {
    try {
      await _run();
    } on Object {
      // The last steps are what somebody chasing the failure needs.
      final tail = story.length > 80 ? story.sublist(story.length - 80) : story;
      printOnFailure(tail.join('\n'));
      rethrow;
    }
  }

  Future<void> _run() async {
    // The shop has a past before anybody joins.
    await _works(sim.hub, 30 + random.nextInt(40));
    await _join('Counter 2');

    final rounds = 10 + random.nextInt(6);
    final joinThirdAt = 2 + random.nextInt(4);
    for (var round = 0; round < rounds; round++) {
      story.add('--- round $round');
      if (round == joinThirdAt) await _joinAfterAFailedTry('Counter 3');
      final steps = 4 + random.nextInt(7);
      for (var i = 0; i < steps; i++) {
        await _something();
        if (_trace) await _traceRows();
        if (_traceLinksToo) await _traceLinks();
      }
      // Now and then everybody catches up and is compared with the Hub.
      if (random.nextInt(3) == 0) await _allConverge('round $round');
    }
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
          'shifts: ${(await sim.hub.db.rawQuery('SELECT COUNT(*) AS n FROM shifts')).first['n']}');
    }
  }

  /// Rows of the counters the Hub acknowledged, and how many rounds of
  /// everybody it took to come to rest.
  int uploaded = 0;
  int passes = 0;

  Future<void> _something() async {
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
    )..deletedInvoices.addAll(before.deletedInvoices);
  }

  Future<void> _works(SimDevice device, int steps) async {
    story.add('${device.name}: $steps changes');
    final work = ops[device]!;
    final from = work.journal.length;
    for (var i = 0; i < steps; i++) {
      await work.step();
    }
    story.add('   ${work.journal.sublist(from).join(' | ')}');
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

  /// Everybody sends and takes until nothing moves any more.
  Future<void> _allConverge(String when) async {
    story.add('everybody catches up ($when)');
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
    await _expectAtRest(when);
  }

  Future<Map<String, int>> _balances(SimDevice device) async => {
        for (final row in await device.db.rawQuery(
          'SELECT c.uuid, COALESCE(SUM(d.direction * d.amount_base_minor), 0) '
          'AS balance FROM customers c LEFT JOIN debt_transactions d '
          'ON d.customer_id = c.id GROUP BY c.id',
        ))
          SyncSchema.uuidText(row['uuid']): row['balance']! as int,
      };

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
      // 1. The same shop.
      final mine = await shopRows(client);
      for (final table in SyncSchema.tables) {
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
          expect(mine[table]![uuid], row, reason: '$reason — $table $uuid');
        }
      }
      // 3. Every customer owes the same.
      expect(await _balances(client), hubBalances, reason: reason);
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

    // 2. Every sale a counter made: on the Hub, as it was made — or
    // deleted by the Hub's owner, and then nowhere.
    final deleted = {for (final work in ops.values) ...work.deletedInvoices};
    final onHub = {
      for (final row in await hubDb.query('invoices'))
        SyncSchema.uuidText(row['uuid']): row,
    };
    for (final MapEntry(key: uuid, value: sale) in sales.entries) {
      if (removed.contains(sale.maker)) continue;
      final number = sale.header['invoice_no'];
      if (deleted.contains(uuid)) {
        expect(onHub.containsKey(uuid), isFalse,
            reason: '$when — sale $number was deleted');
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
  }

  /// THE OWNER REMOVES A DEVICE WHILE IT IS SENDING. What the Hub had
  /// acknowledged stays, whole; what it had not is still on the removed
  /// phone, whole; the Hub refuses the phone from then on, the others go
  /// on, and the shop is consistent.
  Future<void> _removeOneInTheMiddleOfAnUpload() async {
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
    expect(await SyncReceiver.waitingCount(sim.hub.db, identity.deviceNo), 0);

    await _works(sim.hub, 10);
    final refused = await sim.sync(gone);
    expect(refused.refused, SyncRefusal.revoked);
    // The removed phone lost nothing of its own.
    final still = await SyncRepository(gone.db).pendingUploads();
    expect(still.lines, greaterThanOrEqualTo(unsent.lines),
        reason: 'a refused phone keeps what it has not sent');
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
    await _allConverge('after the removal');
  }
}
