@Tags(['performance'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/dev/customer_seeder.dart';
import 'package:souqi/data/dev/debt_seeder.dart';
import 'package:souqi/data/repositories/debt_report_repository.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// WHAT THE PER-DEVICE FILTER COSTS ON A FULL LEDGER (app 1.4.1): the
/// ledger figures of a period and the list of the customers a device dealt
/// with, on 5,000 customers and 200,000 ledger entries — next to the same
/// questions asked of the whole shop (the baseline of
/// debt_performance_test.dart).
///
/// The whole shop's period figures are answered from the index alone
/// (`idx_debt_created` carries the type, the direction and the amount). A
/// device is told by an entry's document numbers, which the index does not
/// carry: under a filter each entry OF THE PERIOD is read from the table —
/// a day or a month of them, never the ledger.
///
/// On a REAL FILE, and gated like the other timings:
///
///     SOUQI_PERF=1 flutter test test/data/device_reports_performance_test.dart
///
/// The two ends are measured — device 0 (the seeder's entries are all its
/// own: every row passes) and device 1 (none does): the cost is reading
/// the rows, the same for both.
void main() {
  if (Platform.environment['SOUQI_PERF'] != '1') {
    test('device report timings', () {}, skip: 'set SOUQI_PERF=1 to run');
    return;
  }

  setUpAll(sqfliteFfiInit);

  const customers = 5000;
  const entries = 200000;

  late Directory directory;
  late AppDatabase appDb;
  late DebtRepository debts;
  final now = DateTime.now();

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('souqi-device-perf');
    appDb = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: '${directory.path}/souqi.db',
    );
    debts = DebtRepository(appDb.db);
    await insertProduct(appDb.db, name: 'سكر');
    await seedTestCustomers(appDb.db,
        customers: customers, accountsPerCustomer: 0, now: now);
    final watch = Stopwatch()..start();
    expect(await seedTestDebts(appDb.db, entries: entries, now: now), entries);
    _report('seeding $entries ledger entries', watch.elapsed);
  });

  tearDownAll(() async {
    await appDb.close();
    await directory.delete(recursive: true);
  });

  /// The best of three: the first run of a query also warms the page cache.
  Future<Duration> time(String label, Future<void> Function() action) async {
    Duration? best;
    for (var i = 0; i < 3; i++) {
      final watch = Stopwatch()..start();
      await action();
      final elapsed = watch.elapsed;
      if (best == null || elapsed < best) best = elapsed;
    }
    _report(label, best!);
    return best;
  }

  final today = DateTime(now.year, now.month, now.day);
  final periods = <(String, DateTime, DateTime)>[
    ('a day', today.subtract(const Duration(days: 30)),
        today.subtract(const Duration(days: 29))),
    ('a month', today.subtract(const Duration(days: 60)),
        today.subtract(const Duration(days: 30))),
    ('a year', today.subtract(const Duration(days: 365)), today),
  ];

  test('the ledger figures of a period: the shop, and one device', () async {
    for (final (name, from, to) in periods) {
      final args = [
        from.toUtc().millisecondsSinceEpoch,
        to.toUtc().millisecondsSinceEpoch,
      ];
      final count = (await appDb.db.rawQuery(
        'SELECT COUNT(*) AS n FROM debt_transactions '
        'WHERE created_at >= ? AND created_at < ?',
        args,
      ))
          .single['n'];
      _note('entries in $name', '$count');
      final whole = await time('period figures, $name, whole shop', () async {
        await appDb.db.rawQuery(DebtRepository.periodQueryFor(null), args);
      });
      for (final deviceNo in [0, 1]) {
        final one = await time(
          'period figures, $name, device $deviceNo',
          () async {
            await appDb.db
                .rawQuery(DebtRepository.periodQueryFor(deviceNo), args);
          },
        );
        // A lost date index would make a day cost what the ledger costs.
        expect(one.inMilliseconds, lessThan(whole.inMilliseconds + 5000));
      }
    }
  });

  test('the debt statistics of a month: the shop, and one device', () async {
    final from = DateTime(now.year, now.month);
    final to = DateTime(now.year, now.month + 1);
    late int outstanding;
    await time('debt statistics (one month), whole shop', () async {
      outstanding =
          (await debts.stats(from: from, to: to, now: now)).outstandingBaseMinor;
    });
    for (final deviceNo in [0, 1]) {
      final elapsed = await time(
        'debt statistics (one month), device $deviceNo',
        () async {
          final stats =
              await debts.stats(from: from, to: to, now: now, deviceNo: deviceNo);
          // A balance is the shop's, whatever the device.
          expect(stats.outstandingBaseMinor, outstanding);
        },
      );
      expect(elapsed.inMilliseconds, lessThan(10000));
    }
  });

  test('the customers a device dealt with (the debtors list, narrowed)',
      () async {
    var elapsed = await time('customers with entries from device 0', () async {
      expect(
        (await debts.customersWithEntriesFrom(0)).length,
        greaterThan(1000),
      );
    });
    expect(elapsed.inMilliseconds, lessThan(5000));
    elapsed = await time('customers with entries from device 1', () async {
      expect(await debts.customersWithEntriesFrom(1), isEmpty);
    });
    expect(elapsed.inMilliseconds, lessThan(5000));
    await time('debtors snapshot (the list it narrows)', () async {
      await debts.debtors(now: now);
    });
  });

  test('the daily debt report: the job\'s, and one device\'s', () async {
    final reports = DebtReportRepository(appDb.db);
    await time('daily debt report, whole shop (the job)', () async {
      await reports.build(now: now);
    });
    final elapsed = await time('daily debt report, device 0', () async {
      await reports.build(now: now, deviceNo: 0);
    });
    expect(elapsed.inMilliseconds, lessThan(20000));
  });
}

void _report(String label, Duration elapsed) =>
    _note(label, '${elapsed.inMilliseconds} ms');

void _note(String label, String value) {
  // ignore: avoid_print
  print('PERF  ${label.padRight(44)} $value');
}
