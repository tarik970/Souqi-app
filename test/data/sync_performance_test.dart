@Tags(['slow'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/archive_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';

/// WHAT THE SYNC GROUNDWORK COSTS A SALE (app 1.3.0), measured.
///
/// Every table that will sync has three triggers (uuid / version / change
/// log), and sqlite compiles a table's triggers into every statement it
/// prepares against that table — a cost per STATEMENT, paid whether or not
/// the trigger fires. A sale is some fifteen statements, so this is the
/// place it would show: the same sales are saved with the triggers live and
/// with them standing still (`SyncRepository.paused`), and the difference is
/// what 1.3.0 added to one tap on Save.
///
/// In memory on purpose: on a file every sale also waits for its commit to
/// reach the disk, which is the same in both runs and would only hide the
/// difference.
///
///     SOUQI_PERF=1 flutter test test/data/sync_performance_test.dart
void main() {
  if (Platform.environment['SOUQI_PERF'] != '1') {
    test('sync timings', () {}, skip: 'set SOUQI_PERF=1 to run');
    return;
  }

  setUpAll(sqfliteFfiInit);

  late TestShop shop;
  late SyncRepository sync;

  setUp(() async {
    shop = await TestShop.open();
    sync = SyncRepository(shop.db);
  });

  tearDown(() => shop.close());

  const sales = 200;
  const long = Timeout(Duration(minutes: 5));

  /// [sales] sales of three lines; every fourth on credit.
  Future<Duration> sell() async {
    final watch = Stopwatch()..start();
    for (var i = 0; i < sales; i++) {
      if (i % 4 == 3) {
        await shop.sell(
          [shop.sugar(), shop.tea(), shop.sugar(qty: 500)],
          customer: true,
          paid: 0,
        );
      } else {
        await shop.sell([shop.sugar(), shop.tea(), shop.sugar(qty: 500)]);
      }
    }
    return watch.elapsed;
  }

  String perSale(Duration elapsed) =>
      '${(elapsed.inMicroseconds / sales / 1000).toStringAsFixed(2)} ms';

  test('a sale with the triggers live and with them standing still',
      () async {
    // Warm both paths first: the first statements pay for page allocation.
    await sell();
    await sync.paused(sell);
    await sync.fillMissing();

    final live = <Duration>[];
    final still = <Duration>[];
    for (var round = 0; round < 3; round++) {
      live.add(await sell());
      still.add(await sync.paused(sell));
      await sync.fillMissing();
    }
    live.sort();
    still.sort();
    final liveBest = live.first;
    final stillBest = still.first;
    _note('a sale, triggers live', perSale(liveBest));
    _note('a sale, triggers standing still', perSale(stillBest));
    _note(
      'what the triggers add to a sale',
      '${((liveBest.inMicroseconds - stillBest.inMicroseconds) / sales / 1000).toStringAsFixed(2)} ms '
          '(×${(liveBest.inMicroseconds / stillBest.inMicroseconds).toStringAsFixed(2)})',
    );
    // Loose on purpose: a lost index or a trigger that scans shows up as
    // many times, not as a fraction.
    expect(liveBest.inMicroseconds, lessThan(stillBest.inMicroseconds * 4));
  }, timeout: long);

  test('what a sale leaves in the change log', () async {
    final before = await sync.changeCount();
    await shop.sell([shop.sugar(), shop.tea(), shop.sugar(qty: 500)]);
    final cash = await sync.changeCount() - before;
    await shop.sell(
      [shop.sugar(), shop.tea(), shop.sugar(qty: 500)],
      customer: true,
      paid: 0,
    );
    final credit = await sync.changeCount() - before - cash;
    _note('change-log lines of a cash sale', '$cash');
    _note('change-log lines of a sale on credit', '$credit');
    expect(cash, lessThan(20));
  });

  test('keeping the change log small: the daily check and a real cut',
      () async {
    await sell();
    await sell();
    final lines = await sync.changeCount();
    _note('change-log lines after ${sales * 2} sales', '$lines');

    // Not due (the counter says the log was just looked at): three reads.
    await shop.db.transaction((txn) => SyncRepository(txn).compactIfDue());
    final watch = Stopwatch()..start();
    const checks = 200;
    for (var i = 0; i < checks; i++) {
      await shop.db.transaction((txn) => SyncRepository(txn).compactIfDue());
    }
    _note(
      'compactIfDue when nothing is due',
      '${(watch.elapsedMicroseconds / checks / 1000).toStringAsFixed(2)} ms',
    );

    // A real cut: the same rows written to again and again (stock moves on
    // every sale) leave one line each.
    for (var i = 0; i < 3; i++) {
      await sell();
    }
    final grown = await sync.changeCount();
    watch
      ..reset()
      ..start();
    final removed =
        await shop.db.transaction((txn) => SyncRepository(txn).compact());
    _note(
      'compact() over $grown lines',
      '${watch.elapsedMilliseconds} ms, $removed removed',
    );
    expect(await sync.changeCount(), grown - removed);
  }, timeout: long);

  /// WHERE THE TIME OF A BULK DELETE GOES. The archive's "delete 50,000" got
  /// some 2.5× slower with schema 13 (94 → 236 ms per chunk of 2000 on the
  /// 50k file). The same chunk is deleted three ways here to see which part
  /// of the groundwork that is: the triggers (a tombstone and a log line per
  /// invoice, a look at the parent per line), or the unique uuid index every
  /// deleted row has to be taken out of.
  test('a bulk delete: triggers live, standing still, and without the '
      'uuid indexes', () async {
    final archive = ArchiveRepository(shop.db);
    const chunk = 2000;

    Future<void> seed() async {
      for (var i = 0; i < chunk ~/ sales; i++) {
        await sell();
      }
    }

    Future<int> wipe() async {
      final watch = Stopwatch()..start();
      final gone =
          await archive.deleteMatchingChunk(const ArchiveFilter(), limit: chunk);
      expect(gone, chunk);
      return watch.elapsedMilliseconds;
    }

    Future<int> one(String sql) async =>
        ((await shop.db.rawQuery(sql)).first.values.first as int?) ?? 0;
    Future<int> count(String table) => one('SELECT COUNT(*) FROM $table');

    await seed();
    await wipe(); // warm

    await seed();
    final tombstonesBefore = await count('deleted_rows');
    final linesBefore = await sync.changeCount();
    final live = await wipe();
    final tombstones = await count('deleted_rows') - tombstonesBefore;
    final lines = await sync.changeCount() - linesBefore;

    await seed();
    final still = await sync.paused(wipe);

    await seed();
    for (final table in SyncSchema.tables) {
      await shop.db.execute('DROP INDEX IF EXISTS idx_${table}_uuid');
    }
    final bare = await sync.paused(wipe);

    _note('delete $chunk invoices, triggers live', '$live ms');
    _note('… triggers standing still', '$still ms');
    _note('… and without the uuid indexes', '$bare ms');
    _note('tombstones / log lines it left', '$tombstones / $lines');
    // (Schema 14: the table and the device are small numbers, the row id
    // 16 bytes; version, time, device, user and the record's own header.)
    final bytes = await one(
      'SELECT SUM(length(row_uuid) + 16) FROM deleted_rows',
    );
    _note(
      'tombstone payload',
      '${bytes ~/ (await count('deleted_rows')).clamp(1, 1 << 30)} '
          'bytes each (kept ${SyncRepository.keepFor.inDays} days)',
    );
    // One tombstone and one line per INVOICE; its lines went with it. Every
    // fourth sale was on credit: its ledger entry stays and lost its link
    // to the invoice (ON DELETE SET NULL) — which is NO change of the entry
    // since schema 14 (every device clears its own links when the
    // invoice's tombstone reaches it), so no line of its own.
    // And ONE line of the activity log for the whole step ("Invoices
    // deleted: 2,000", app 2.0.4).
    expect(tombstones, chunk);
    expect(lines, chunk + 1);
  }, timeout: long);

  /// WHAT IT ADDS TO THE FILE. Every synced row carries a uuid, the device's
  /// id, two times and a version, sits in one more index (the uuid) and
  /// leaves a line in the change log until [SyncRepository.compact] takes
  /// it. Measured as pages the database grows by per sale.
  test('what the groundwork adds to the file per sale', () async {
    Future<int> bytes() async {
      final pages = (await shop.db.rawQuery('PRAGMA page_count'))
          .first
          .values
          .first as int;
      final size = (await shop.db.rawQuery('PRAGMA page_size'))
          .first
          .values
          .first as int;
      return pages * size;
    }

    await sell(); // the first pages of every table and index
    var before = await bytes();
    await sell();
    await sell();
    final live = (await bytes() - before) ~/ (sales * 2);
    before = await bytes();
    await sync.paused(() async {
      await sell();
      await sell();
    });
    final still = (await bytes() - before) ~/ (sales * 2);
    // (Schema 14: 16 bytes of row id; sequence, table, operation, time,
    // device, mask and the record's own header.)
    final logBytes = ((await shop.db.rawQuery(
      'SELECT AVG(length(row_uuid) + 20) FROM change_log',
    ))
            .first
            .values
            .first as num)
        .round();
    _note('file growth per sale, triggers live', '$live bytes');
    _note('file growth per sale, standing still', '$still bytes');
    _note('one change-log line', 'about $logBytes bytes');
    _note(
      'the change log at its cap',
      'about ${SyncRepository.maxLines * logBytes ~/ (1024 * 1024)} MB '
          '(${SyncRepository.maxLines} lines)',
    );
    expect(live, greaterThan(still));
  }, timeout: long);

  test('how many triggers a statement against each table compiles', () async {
    final rows = await shop.db.rawQuery(
      "SELECT tbl_name AS t, COUNT(*) AS n FROM sqlite_master "
      "WHERE type = 'trigger' GROUP BY tbl_name ORDER BY n DESC, t ASC",
    );
    final byTable = {for (final r in rows) r['t'] as String: r['n'] as int};
    _note(
      'triggers per table (most first)',
      byTable.entries.take(6).map((e) => '${e.key} ${e.value}').join(', '),
    );
    _note('sync tables', '${SyncSchema.tables.length}');
    expect(byTable['invoices'], lessThan(8));
  });
}

void _note(String label, String value) {
  // ignore: avoid_print
  print('PERF  ${label.padRight(40)} $value');
}
