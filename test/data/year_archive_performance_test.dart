import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/core/backup/backup_crypto.dart';
import 'package:souqi/data/backup/year_archive_service.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/dev/invoice_seeder.dart';
import 'package:souqi/data/repositories/archive_repository.dart';
import 'package:souqi/data/repositories/maintenance_repository.dart';
import 'package:souqi/data/repositories/year_archive_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';
import 'year_archive_test_kit.dart';

/// Times "archive a year" on a shop with a few thousand invoices in the
/// year: counting, writing the file, reading it back, removing the invoices
/// chunk by chunk, VACUUM — and opening the file again.
///
/// On a REAL FILE, not in memory (see archive_performance_test.dart). 3,000
/// invoices take a few seconds, so this one always runs; for the size the
/// archive is meant to stay smooth at:
///
///     SOUQI_PERF=1 flutter test test/data/year_archive_performance_test.dart
///
/// The assertions are deliberately loose: they catch a lost index or a
/// chunk that walks the whole table, not a slow machine. The printed
/// timings are the point.
void main() {
  setUpAll(sqfliteFfiInit);

  final big = Platform.environment['SOUQI_PERF'] == '1';
  final invoices = big ? 50000 : 3000;
  const recent = 300;
  const password = 'souq-2026';
  final from = DateTime(2025);
  final to = DateTime(2026);
  final now = DateTime(2026, 12, 1, 10);

  late Directory directory;
  late AppDatabase appDb;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('souqi-archive-perf');
    appDb = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: p.join(directory.path, 'souqi.db'),
    );
    await appDb.db.update(
      'currencies',
      {'rate_num': 13000, 'rate_den': 1, 'rate_updated_at': 1},
      where: 'code = ?',
      whereArgs: ['USD'],
    );
    await insertProduct(appDb.db, name: 'سكر');

    final watch = Stopwatch()..start();
    // The year that goes: spread over 2025, three lines an invoice, one in
    // five in dollars…
    expect(
      await seedTestInvoices(
        appDb.db,
        count: invoices,
        days: 360,
        now: DateTime(2025, 12, 30, 20),
      ),
      invoices,
    );
    // …and the year that stays.
    expect(
      await seedTestInvoices(
        appDb.db,
        count: recent,
        days: 200,
        now: DateTime(2026, 11, 30, 20),
      ),
      recent,
    );
    _report('seeding ${invoices + recent} invoices', watch.elapsed);
  });

  tearDownAll(() async {
    await appDb.close();
    try {
      await directory.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle for a moment.
    }
  });

  Future<Duration> time(String label, Future<void> Function() action) async {
    final watch = Stopwatch()..start();
    await action();
    final elapsed = watch.elapsed;
    _report(label, elapsed);
    return elapsed;
  }

  // (3,000 invoices are a test like any other; 50,000 are measured.)
  test('archiving a year of $invoices invoices', tags: big ? 'slow' : null,
      () async {
    final db = appDb.db;
    final repository = YearArchiveRepository(db);
    final maintenance = MaintenanceRepository(db, filePath: appDb.path);
    final service = YearArchiveService(
      factory: databaseFactoryFfi,
      workDir: () async => Directory(p.join(directory.path, 'work')),
    );
    final decimals = await repository.baseDecimals();
    final periods = [
      (DateTime(2000), DateTime(2100)),
      (from, to),
      (to, DateTime(2027)),
      for (var month = 1; month <= 12; month++)
        (DateTime(2025, month), DateTime(2025, month + 1)),
    ];
    final before = await figuresOf(db, periods: periods, baseDecimals: decimals);
    final sizeBefore = await maintenance.databaseSizeBytes();
    _note('database file', '${sizeBefore ~/ 1024} KB');

    // ---- What the page shows first ----------------------------------------
    late ArchiveRangeFacts facts;
    var elapsed = await time('the years that can be archived', () async {
      final years = await repository.years(now: now);
      expect(years.map((y) => y.year), [2025]);
      facts = years.single.facts;
    });
    expect(facts.invoices, invoices);
    expect(elapsed.inMilliseconds, lessThan(big ? 8000 : 3000));

    // ---- The file ----------------------------------------------------------
    // The key is derived once, as in the app (there with far more rounds).
    final key = await newBackupKey(password, iterations: 1000);
    late CreatedArchiveFile created;
    elapsed = await time('writing the file', () async {
      created = await service.export(
        db,
        from: from,
        to: to,
        label: '2025',
        key: key,
        appVersion: '1.2.0',
        outPath: p.join(directory.path, archiveFileName(from, to)),
      );
    });
    expect(created.facts, facts);
    expect(elapsed.inSeconds, lessThan(big ? 240 : 40));
    _note(
      'archive file',
      '${File(created.path).lengthSync() ~/ 1024} KB',
    );

    elapsed = await time(
      'reading it back (verify)',
      () => service.verify(created, key: key),
    );
    expect(elapsed.inSeconds, lessThan(big ? 120 : 30));

    // ---- The removal -------------------------------------------------------
    final run = await repository.begin(
      from: from,
      to: to,
      label: '2025',
      fileName: created.name,
      exported: created.facts,
      now: now,
    );
    var chunks = 0;
    var removed = 0;
    var slowest = Duration.zero;
    var checkedHalfWay = false;
    elapsed = await time('removing $invoices invoices (chunked)', () async {
      while (true) {
        final watch = Stopwatch()..start();
        final gone = await repository.removeChunk(run, baseDecimals: decimals);
        if (gone == 0) break;
        if (watch.elapsed > slowest) slowest = watch.elapsed;
        removed += gone;
        chunks++;
        if (!checkedHalfWay && removed >= invoices ~/ 2) {
          checkedHalfWay = true;
          // Half way: every figure reads as before the first chunk.
          final watch = Stopwatch()..start();
          expect(
            await figuresOf(db, periods: periods, baseDecimals: decimals),
            before,
          );
          _report('all figures, half way', watch.elapsed);
        }
      }
    });
    await repository.complete(run, now: now);
    expect(removed, invoices);
    expect(checkedHalfWay, isTrue);
    expect(chunks, (invoices / YearArchiveRepository.chunkSize).ceil());
    _report(
      'per chunk of ${YearArchiveRepository.chunkSize}',
      Duration(microseconds: elapsed.inMicroseconds ~/ chunks),
    );
    _report('slowest chunk', slowest);
    // A chunk is one transaction the sale screen waits behind.
    expect(slowest.inMilliseconds, lessThan(5000));
    expect(elapsed.inSeconds, lessThan(big ? 600 : 60));

    expect(
      await ArchiveRepository(db)
          .countMatching(ArchiveFilter(from: from, to: to)),
      0,
    );
    expect(await ArchiveRepository(db).countMatching(const ArchiveFilter()),
        recent);

    // ---- The figures afterwards ---------------------------------------------
    elapsed = await time('all figures, from the archived days', () async {
      expect(
        await figuresOf(db, periods: periods, baseDecimals: decimals),
        before,
      );
    });
    expect(elapsed.inMilliseconds, lessThan(big ? 20000 : 8000));
    // A day's row for each day that had a sale, no more.
    final days = (await db.rawQuery(
      'SELECT COUNT(*) AS n FROM archived_days WHERE archive_id = ?',
      [run.id],
    ))
        .first['n']! as int;
    expect(days, inInclusiveRange(1, 366));
    _note('archived days', '$days rows for $invoices invoices');

    await time('VACUUM', maintenance.vacuum);
    final sizeAfter = await maintenance.databaseSizeBytes();
    expect(sizeAfter, lessThan(sizeBefore));
    _note(
      'file after VACUUM',
      '${sizeAfter ~/ 1024} KB (was ${sizeBefore ~/ 1024} KB)',
    );

    // ---- Opening the file ----------------------------------------------------
    late OpenedArchiveFile opened;
    elapsed = await time('opening the archive file', () async {
      final extracted = await service.inspect(created.path);
      opened = await service.openWithKey(extracted, key);
      await extracted.discard();
    });
    expect(elapsed.inSeconds, lessThan(big ? 120 : 30));
    try {
      final archive = ArchiveRepository(opened.database.db);
      elapsed = await time('first page of the opened archive', () async {
        final page = await archive.page(filter: const ArchiveFilter());
        expect(page, isNotEmpty);
      });
      expect(elapsed.inMilliseconds, lessThan(2000));
      elapsed = await time('a search by product in the archive', () async {
        await archive.page(
          filter: const ArchiveFilter(productQuery: 'سكر'),
          limit: 200,
        );
      });
      expect(elapsed.inMilliseconds, lessThan(5000));
      expect(await archive.countMatching(const ArchiveFilter()), invoices);
    } finally {
      await opened.close();
    }
  }, timeout: const Timeout(Duration(minutes: 30)));
}

void _report(String label, Duration elapsed) =>
    _note(label, '${elapsed.inMilliseconds} ms');

void _note(String label, String value) {
  // ignore: avoid_print
  print('  ${label.padRight(44)} $value');
}
