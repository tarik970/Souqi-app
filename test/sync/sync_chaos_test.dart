import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_spec.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'shop_ops.dart';
import 'simulator.dart';

/// CHAOS: A SHOP OF THREE DEVICES, A SEEDED RANDOM DAY (app 1.4a).
///
/// The Hub works (every kind of change the app can make — `ShopOps`), the
/// counters sell on their own, connections are cut after any message, apps
/// are killed and started again, the Hub tidies its log, a third phone
/// joins in the middle (its first try dies half-way), a device is removed.
/// Nothing is scripted but the seed — so a failure names the seed and can
/// be run again exactly.
///
/// WHAT MUST HOLD, whatever happened:
///  1. CONVERGENCE — a client that has pulled everything holds exactly the
///     shop the Hub holds, row for row, column for column.
///  2. A CLIENT'S OWN SALES are never touched by what comes from the Hub:
///     their number, their totals, their lines.
///  3. NOTHING IS LEFT WAITING, no link points nowhere, the sync triggers
///     are back on, and no number of a document was given twice.
///
/// By default a handful of seeds (about a minute). A long run:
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
    }, timeout: const Timeout(Duration(minutes: 10)));
  }
}

class _Chaos {
  _Chaos(this.sim, this.random) : ops = ShopOps(sim.hub.db, random);

  final Sim sim;
  final Random random;
  ShopOps ops;

  /// `set SOUQI_CHAOS_TRACE=1`: after every step, look for a link that is
  /// set on the Hub and empty on a client that has the row it points at —
  /// which no order of events makes right. Slow; for chasing one seed.
  static final bool _trace =
      Platform.environment['SOUQI_CHAOS_TRACE'] == '1';

  Future<void> _traceLinks() async {
    final hub = await canonical(sim.hub.db);
    for (final client in sim.clients) {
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

  /// What happened, in order — printed with a failure.
  final List<String> story = [];

  /// uuid → the header of a sale a client made itself.
  final Map<SimDevice, Map<String, Map<String, Object?>>> own = {};

  Future<void> run() async {
    try {
      await _run();
    } on Object {
      // The last steps are what somebody chasing the failure needs.
      final tail = story.length > 60 ? story.sublist(story.length - 60) : story;
      printOnFailure(tail.join('\n'));
      rethrow;
    }
  }

  Future<void> _run() async {
    // The shop has a past before anybody joins.
    await _hubWorks(30 + random.nextInt(40));
    await _join('Counter 2');

    final rounds = 10 + random.nextInt(6);
    final joinThirdAt = 2 + random.nextInt(4);
    for (var round = 0; round < rounds; round++) {
      story.add('--- round $round');
      if (round == joinThirdAt) await _joinAfterAFailedTry('Counter 3');
      final steps = 3 + random.nextInt(6);
      for (var i = 0; i < steps; i++) {
        await _something();
        if (_trace) await _traceLinks();
      }
      // Now and then everybody catches up and is compared with the Hub.
      if (random.nextInt(3) == 0) await _allConverge('round $round');
    }
    await _allConverge('the end');
    await _removeOne();
  }

  Future<void> _something() async {
    final client = sim.clients[random.nextInt(sim.clients.length)];
    switch (random.nextInt(12)) {
      case 0 || 1 || 2:
        await _hubWorks(1 + random.nextInt(25));
      case 3 || 4:
        story.add('${client.name}: one connection');
        final result = await sim.sync(client);
        expect(result.refused, isNull, reason: client.name);
      case 5 || 6:
        // A connection that dies after a few messages; whatever it applied
        // stays applied, and the next one goes on from there.
        final cut = 1 + random.nextInt(5);
        story.add('${client.name}: a connection cut after $cut');
        await sim.sync(client, cutAfter: cut);
      case 7:
        story.add('${client.name}: killed and started');
        await client.restart();
      case 8:
        story.add('hub: killed and started');
        await sim.hub.restart();
        ops = ShopOps(sim.hub.db, random);
      case 9 || 10:
        await _clientSells(client);
      case 11:
        story.add('hub: tidies its log');
        await SyncRepository(sim.hub.db).compact();
    }
  }

  Future<void> _hubWorks(int steps) async {
    story.add('hub: $steps changes');
    for (var i = 0; i < steps; i++) {
      await ops.step();
    }
  }

  Future<void> _join(String name) async {
    story.add('$name joins');
    final device = await sim.join(name);
    own[device] = {};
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

  /// A cash sale on the counter itself, with one of the shop's products
  /// when it has any.
  Future<void> _clientSells(SimDevice client) async {
    final products = await client.db.query('products', columns: ['id']);
    final product = products.isEmpty
        ? null
        : products[random.nextInt(products.length)]['id']! as int;
    final id = await client.db.transaction((txn) async {
      await txn.rawUpdate(
          "UPDATE counters SET value = value + 1 WHERE name = 'invoice_no'");
      final no = (await txn.query('counters', where: "name = 'invoice_no'"))
          .single['value']! as int;
      final invoice = await insertInvoice(txn, invoiceNo: no);
      if (product != null) {
        await insertInvoiceItem(txn, invoiceId: invoice, productId: product);
      }
      return invoice;
    });
    final row =
        (await client.db.query('invoices', where: 'id = ?', whereArgs: [id]))
            .single;
    story.add('${client.name}: sells ${row['invoice_no']}');
    own[client]![SyncSchema.uuidText(row['uuid'])] = _header(row);
  }

  /// What of a sale must never change under the cashier's feet.
  static Map<String, Object?> _header(Map<String, Object?> row) => {
        for (final column in const [
          'invoice_no',
          'series_no',
          'series_prefix',
          'device_id',
          'status',
          'total_minor',
          'sold_at',
        ])
          if (row.containsKey(column)) column: row[column],
      };

  Future<void> _allConverge(String when) async {
    story.add('everybody catches up ($when)');
    for (final client in sim.clients) {
      final result = await sim.syncThroughCuts(client);
      expect(result.refused, isNull, reason: '${client.name}, $when');
      expect(result.caughtUp, isTrue, reason: '${client.name}, $when');
      expect(result.stuck, isEmpty, reason: '${client.name}, $when');
      await _expectConverged(client, '${client.name}, $when');
    }
  }

  Future<void> _expectConverged(SimDevice client, String reason) async {
    final hub = await shopRows(sim.hub);
    final mine = await shopRows(client);
    for (final table in SyncSchema.tables) {
      expect(mine[table]!.keys.toSet(), hub[table]!.keys.toSet(),
          reason: '$reason — $table: the same rows');
      for (final MapEntry(key: uuid, value: row) in hub[table]!.entries) {
        expect(mine[table]![uuid], row, reason: '$reason — $table $uuid');
      }
    }
    expect(await SyncStore(client.db).pendingCount(), 0,
        reason: '$reason — no row is left waiting');
    expect(await client.db.rawQuery('PRAGMA foreign_key_check'), isEmpty,
        reason: '$reason — every link points somewhere');
    expect((await client.db.query('local_state')).single['paused'], 0,
        reason: '$reason — the sync triggers are on');

    // The client's own sales: all there, each as it was made.
    final identity = await client.identity();
    final sales = await client.db.query(
      'invoices',
      where: 'device_id = ?',
      whereArgs: ['${identity.deviceNo}'],
    );
    expect(
      {for (final row in sales) SyncSchema.uuidText(row['uuid']): _header(row)},
      own[client],
      reason: '$reason — the counter\'s own sales',
    );
    // No number twice, and each from this device's own block.
    final numbers = [for (final row in sales) row['invoice_no']! as int];
    expect(numbers.toSet().length, numbers.length, reason: reason);
    for (final number in numbers) {
      expect(number ~/ SyncSchema.numberSpan, identity.deviceNo,
          reason: '$reason — $number is of this device\'s block');
    }
  }

  /// The owner removes a device: it is refused from then on, the others go
  /// on, and its seat is free.
  Future<void> _removeOne() async {
    final gone = sim.clients[random.nextInt(sim.clients.length)];
    final identity = await gone.identity();
    story.add('${gone.name} is removed');
    expect(
      await DeviceRepository(sim.hub.db).revoke(identity.deviceNo),
      isTrue,
    );
    await _hubWorks(10);
    final refused = await sim.sync(gone);
    expect(refused.refused, SyncRefusal.revoked);
    for (final client in sim.clients) {
      if (identical(client, gone)) continue;
      final result = await sim.syncThroughCuts(client);
      expect(result.caughtUp, isTrue);
      await _expectConverged(client, '${client.name}, after the removal');
    }
  }
}
