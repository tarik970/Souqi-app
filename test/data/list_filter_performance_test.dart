@Tags(['performance'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/dev/invoice_seeder.dart';
import 'package:souqi/data/repositories/archive_repository.dart';
import 'package:souqi/data/repositories/list_filter.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// Times the archive's page and its figures on a 50,000-invoice archive when
/// the list is narrowed to ONE USER or ONE DEVICE (app 1.4.5) — above all
/// the worst case: somebody with a handful of invoices, whose first page is
/// found only by walking the whole archive along the date index. There is
/// NO index on who recorded an invoice; these timings say whether one is
/// missed.
///
/// On a real file, and gated like the other timings:
///
///     SOUQI_PERF=1 flutter test test/data/list_filter_performance_test.dart
///
/// The assertions are loose (a lost date index is what they catch); the
/// printed timings are the point.
void main() {
  if (Platform.environment['SOUQI_PERF'] != '1') {
    test('list filter timings', () {}, skip: 'set SOUQI_PERF=1 to run');
    return;
  }

  setUpAll(sqfliteFfiInit);

  const invoices = 50000;

  late Directory directory;
  late AppDatabase appDb;
  late ArchiveRepository archive;
  late int often; // 1 invoice in 100
  late int rarely; // 5 invoices in all

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('souqi-perf');
    appDb = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: '${directory.path}/souqi.db',
    );
    final db = appDb.db;
    archive = ArchiveRepository(db);

    await db.update(
      'currencies',
      {'rate_num': 13000, 'rate_den': 1, 'rate_updated_at': 1},
      where: 'code = ?',
      whereArgs: ['USD'],
    );
    await insertProduct(db, name: 'سكر');

    final users = UserRepository(db);
    await PinRepository(SettingsRepository(db)).set('1234');
    await users.upgradeRoles();
    final owner = await users.createPrimaryOwner(name: 'Tarek');
    final cashier = (await users.roles())
        .firstWhere((role) => role.presetKey == RolePreset.cashier);
    often = (await users.createUser(
      name: 'Sami',
      roleId: cashier.id!,
      pin: '5678',
    ))
        .id!;
    rarely = (await users.createUser(
      name: 'Mona',
      roleId: cashier.id!,
      pin: '2222',
    ))
        .id!;

    // Everything is the Owner's …
    await SyncRepository(db).setCurrentUser(owner.id);
    final watch = Stopwatch()..start();
    expect(await seedTestInvoices(db, count: invoices), invoices);
    _report('seeding $invoices invoices', watch.elapsed);
    await SyncRepository(db).setCurrentUser(null);

    // … but one invoice in a hundred, and five OLD ones (the far end of
    // the date index) that are also the only ones of device 1.
    await db.rawUpdate(
      'UPDATE invoices SET created_by_user_id = ? WHERE id % 100 = 0',
      [often],
    );
    final oldest = await db.rawQuery(
      'SELECT id FROM invoices ORDER BY created_at ASC, id ASC LIMIT 5',
    );
    for (final row in oldest) {
      await db.rawUpdate(
        'UPDATE invoices SET created_by_user_id = ?, '
        'invoice_no = invoice_no + 1000000000 WHERE id = ?',
        [rarely, row['id']],
      );
    }
  });

  tearDownAll(() async {
    await appDb.close();
    await directory.delete(recursive: true);
  });

  Future<Duration> time(String label, Future<void> Function() action) async {
    final watch = Stopwatch()..start();
    await action();
    final elapsed = watch.elapsed;
    _report(label, elapsed);
    return elapsed;
  }

  test('the first page', () async {
    await time('first page, everybody', () async {
      expect(await archive.page(names: true), hasLength(30));
    });
    final oneInAHundred = await time('first page, 1 invoice in 100', () async {
      final page = await archive.page(
        who: ListFilter(userId: often),
        names: true,
      );
      expect(page, hasLength(30));
    });
    expect(oneInAHundred.inMilliseconds, lessThan(1000));

    // The whole archive is walked to find five invoices.
    final five = await time('first page, 5 invoices of 50,000 (user)',
        () async {
      final page = await archive.page(
        who: ListFilter(userId: rarely),
        names: true,
      );
      expect(page, hasLength(5));
    });
    expect(five.inMilliseconds, lessThan(2000));

    final device = await time('first page, 5 invoices of 50,000 (device)',
        () async {
      final page = await archive.page(
        who: const ListFilter(deviceNo: 1),
        names: true,
      );
      expect(page, hasLength(5));
    });
    expect(device.inMilliseconds, lessThan(2000));
  });

  test('a page deep in one user\'s invoices', () async {
    var page = await archive.page(who: ListFilter(userId: often));
    for (var i = 0; i < 10; i++) {
      page = await archive.page(
        who: ListFilter(userId: often),
        after: page.last.cursor,
      );
    }
    final elapsed = await time('page 12 of 1 invoice in 100', () async {
      final next = await archive.page(
        who: ListFilter(userId: often),
        after: page.last.cursor,
      );
      expect(next, hasLength(30));
    });
    expect(elapsed.inMilliseconds, lessThan(1000));
  });

  test('the figures over the list', () async {
    await time('summary, everybody', () async {
      expect((await archive.summary(const ArchiveFilter())).count, invoices);
    });
    final user = await time('summary, one user (1 in 100)', () async {
      final summary = await archive.summary(
        const ArchiveFilter(),
        who: ListFilter(userId: often),
      );
      expect(summary.count, greaterThan(400));
    });
    expect(user.inMilliseconds, lessThan(2000));
    final device = await time('summary, one device (5 invoices)', () async {
      final summary = await archive.summary(
        const ArchiveFilter(),
        who: const ListFilter(deviceNo: 1),
      );
      expect(summary.count, 5);
    });
    expect(device.inMilliseconds, lessThan(2000));

    final today = DateTime.now();
    final month = await time('summary, one user, this month', () async {
      await archive.summary(
        ArchiveFilter(
          from: DateTime(today.year, today.month),
          to: DateTime(today.year, today.month + 1),
        ),
        who: ListFilter(userId: often),
      );
    });
    expect(month.inMilliseconds, lessThan(1000));
  });

  test('opening one invoice under a scope', () async {
    final id = (await archive.page()).first.id;
    final elapsed = await time('covers(id, user + device)', () async {
      await archive.covers(id, ListFilter(deviceNo: 0, userId: often));
    });
    expect(elapsed.inMilliseconds, lessThan(200));
  });
}

void _report(String label, Duration elapsed) =>
    _note(label, '${elapsed.inMilliseconds} ms');

void _note(String label, String value) {
  // ignore: avoid_print
  print('PERF  ${label.padRight(44)} $value');
}
