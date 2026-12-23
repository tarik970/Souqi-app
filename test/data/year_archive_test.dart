import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/backup/archive_file.dart';
import 'package:souqi/core/backup/backup_crypto.dart';
import 'package:souqi/data/backup/year_archive_service.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/activity_repository.dart';
import 'package:souqi/data/repositories/archive_repository.dart';
import 'package:souqi/data/repositories/invoice_correction_repository.dart';
import 'package:souqi/data/repositories/profit_repository.dart';
import 'package:souqi/data/repositories/stats_repository.dart';
import 'package:souqi/data/repositories/year_archive_repository.dart';
import 'package:souqi/domain/models/activity.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/activity/activity_details_screen.dart';
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';
import 'profit_test_kit.dart';
import 'year_archive_test_kit.dart';

/// ARCHIVING OLD YEARS (app 1.2.0), without its screens: the file, the
/// removal, and what must never change because of either.
void main() {
  setUpAll(sqfliteFfiInit);

  late TestShop shop;
  late ArchiveYears years;
  late ArchiveBench bench;
  late YearArchiveRepository repo;

  setUp(() async {
    shop = await TestShop.open();
    years = await ArchiveYears.seed(shop);
    bench = await ArchiveBench.open();
    repo = YearArchiveRepository(shop.db);
  });

  tearDown(() async {
    await shop.close();
    await bench.close();
  });

  /// The same shop again, as it was before anything was archived. (One
  /// in-memory database at a time: the first is closed.)
  Future<void> sameShopAgain() async {
    await shop.close();
    shop = await TestShop.open();
    years = await ArchiveYears.seed(shop);
    repo = YearArchiveRepository(shop.db);
  }

  Future<int> invoicesIn(int year) => ArchiveRepository(shop.db)
      .countMatching(ArchiveFilter(from: DateTime(year), to: DateTime(year + 1)));

  group('what can be archived', () {
    test('the past years that have invoices — never the current one',
        () async {
      final found = await repo.years(now: ArchiveYears.now);
      expect(found.map((y) => y.year), [2024, 2025]);
      final y2025 = found.last.facts;
      expect(y2025.invoices, ArchiveYears.invoices2025);
      expect(y2025.voided, 1);
      // The return of 2 January 2026 belongs to an invoice of 2025.
      expect(y2025.returns, 2);
      expect(found.first.facts.returns, 1);
    });

    test('the current year is refused, and any period reaching into it',
        () async {
      final now = ArchiveYears.now;
      expect(
        await repo.refusalOf(DateTime(2026), DateTime(2027), now: now),
        ArchiveRefusal.currentYear,
      );
      expect(
        await repo.refusalOf(DateTime(2025, 6), DateTime(2026, 1, 2), now: now),
        ArchiveRefusal.currentYear,
      );
      expect(
        await repo.refusalOf(DateTime(2025), DateTime(2026), now: now),
        isNull,
      );
      expect(
        await repo.refusalOf(DateTime(2023), DateTime(2024), now: now),
        ArchiveRefusal.empty,
      );
      expect(
        await repo.refusalOf(DateTime(2025, 6), DateTime(2025, 6), now: now),
        ArchiveRefusal.currentYear,
        reason: 'an empty period is no period',
      );

      // Whatever the screen asked: the repository itself refuses.
      final facts = await repo.facts(DateTime(2026), DateTime(2027));
      await expectLater(
        repo.begin(
          from: DateTime(2026),
          to: DateTime(2027),
          label: '2026',
          fileName: 'x.souqi-archive',
          exported: facts,
          now: now,
        ),
        throwsA(isA<ArchiveRefusedException>()
            .having((e) => e.reason, 'reason', ArchiveRefusal.currentYear)),
      );
      expect(await repo.runs(), isEmpty);
      expect(await invoicesIn(2026), 2);
    });

    test('a clock that fell back a year does not open this year', () async {
      // The phone says January 2026… of last year's battery: the newest
      // sale (February 2026) is the better witness.
      final wrongClock = DateTime(2025, 3, 1);
      expect(await repo.boundary(now: wrongClock), DateTime(2026));
      expect(
        await repo.refusalOf(DateTime(2026), DateTime(2027), now: wrongClock),
        ArchiveRefusal.currentYear,
      );
    });
  });

  group('the file', () {
    test('holds the period — invoices, lines, returns and their lines',
        () async {
      final created = await bench.export(shop.db);
      expect(created.name, 'souqi-archive-2025.souqi-archive');
      final manifest = created.manifest;
      expect(manifest.formatVersion, archiveFormatVersion);
      expect(manifest.schemaVersion, AppDatabase.schemaVersion);
      expect(manifest.label, '2025');
      expect(manifest.appVersion, '1.2.0');
      expect(manifest.rangeFrom, ArchiveYears.from.toUtc());
      expect(manifest.rangeTo, ArchiveYears.to.toUtc());
      expect(manifest.counts.invoices, ArchiveYears.invoices2025);
      expect(manifest.counts.returns, 2);
      expect(manifest.baseCurrencyCode, 'SYP');
      expect(created.facts, await repo.facts(ArchiveYears.from, ArchiveYears.to));
      expect(manifest.totalBaseMinor, created.facts.totalBaseMinor);
      expect(manifest.returnsBaseMinor, created.facts.returnsBaseMinor);

      // Nothing was removed, nothing recorded: the export only reads.
      expect(await invoicesIn(2025), ArchiveYears.invoices2025);
      expect(await repo.runs(), isEmpty);
      expect(await shop.count('archived_days'), 0);

      final extracted = await bench.service.inspect(created.path);
      final opened = await bench.service.open(extracted, ArchiveBench.password);
      addTearDown(opened.close);
      await extracted.discard();
      final db = opened.database.db;

      // Row for row what the shop has of them — less the links to rows that
      // stay in the shop (the customer, the account, the products).
      const links = {'customer_id', 'account_id', 'product_id'};
      final ms = [
        ArchiveYears.from.toUtc().millisecondsSinceEpoch,
        ArchiveYears.to.toUtc().millisecondsSinceEpoch,
      ];
      Future<List<Map<String, Object?>>> live(String sql) async => [
            for (final row in await shop.db.rawQuery(sql, ms))
              {
                for (final e in row.entries)
                  if (!links.contains(e.key)) e.key: e.value,
              },
          ];
      const inRange =
          'SELECT id FROM invoices WHERE created_at >= ? AND created_at < ?';
      expect(
        await rowsOf(db, 'invoices', except: links),
        await live('SELECT * FROM invoices '
            'WHERE created_at >= ? AND created_at < ? ORDER BY id'),
      );
      expect(
        await rowsOf(db, 'invoice_items', except: links),
        await live('SELECT * FROM invoice_items '
            'WHERE invoice_id IN ($inRange) ORDER BY id'),
      );
      expect(
        await rowsOf(db, 'invoice_returns', except: links),
        await live('SELECT * FROM invoice_returns '
            'WHERE invoice_id IN ($inRange) ORDER BY id'),
      );
      expect(
        await rowsOf(db, 'invoice_return_items', except: links),
        await live('SELECT * FROM invoice_return_items WHERE return_id IN '
            '(SELECT id FROM invoice_returns WHERE invoice_id IN ($inRange)) '
            'ORDER BY id'),
      );
      // …and none of the shop: no customer, no product, no ledger, no code.
      for (final table in [
        'customers',
        'customer_accounts',
        'products',
        'debt_transactions',
        'voucher_codes',
        'audit_log',
        'expenses',
      ]) {
        expect(
          Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM $table'),
          ),
          0,
          reason: table,
        );
      }

      // The app's own code reads it: the archive list, an invoice, a return.
      final archive = ArchiveRepository(db);
      expect(
        await archive.countMatching(const ArchiveFilter()),
        ArchiveYears.invoices2025,
      );
      final read = await archive.getById(years.discounted.id!);
      expect(read!.invoiceNo, years.discounted.invoiceNo);
      expect(read.customerName, 'Ahmad');
      expect(read.customerId, isNull);
      expect(read.totalMinor, years.discounted.totalMinor);
      expect(read.items.map((i) => i.productName), ['Sugar', 'Tea']);
      final voided = await archive.getById(years.voided.id!);
      expect(voided!.isVoided, isTrue);
      final returns = InvoiceCorrectionRepository(db);
      final back = await returns.returnsOf(years.late_.id!);
      expect(back.single.returnNo, years.lateReturn.returnNo);
      expect(
        (await archive.page(
          filter: const ArchiveFilter(customerQuery: 'ahmad'),
        ))
            .length,
        3,
      );
      expect(
        (await archive.page(filter: const ArchiveFilter(productQuery: 'bag')))
            .single
            .invoiceNo,
        years.bag.invoiceNo,
      );
    });

    test('the database inside is sealed: no row of it can be read from the '
        'file', () async {
      final created = await bench.export(shop.db);
      final bytes = await File(created.path).readAsBytes();
      final text = latin1.decode(bytes);
      expect(text.contains('SQLite format 3'), isFalse);
      expect(text.contains('Ahmad'), isFalse);
      expect(text.contains('0944 111 222'), isFalse);
    });

    test('a wrong password opens nothing, and the right one still works',
        () async {
      final created = await bench.export(shop.db);
      final extracted = await bench.service.inspect(created.path);
      addTearDown(extracted.discard);
      await expectLater(
        bench.service.open(extracted, 'souq-2025'),
        throwsA(isA<WrongBackupPasswordException>()),
      );
      // Nothing decrypted is left behind by the failed try.
      final left = [
        await for (final e in bench.workDir.list())
          if (e.path.contains('view-')) e,
      ];
      expect(left, isEmpty);
      final opened = await bench.service.open(extracted, ArchiveBench.password);
      expect(
        await YearArchiveService.factsOf(opened),
        created.facts,
      );
      final dir = opened.dir;
      await opened.close();
      expect(await dir.exists(), isFalse, reason: 'deleted on close');
    });

    test('a damaged file, a foreign file and a backup are refused', () async {
      final created = await bench.export(shop.db);
      final bytes = await File(created.path).readAsBytes();

      // Cut short.
      final cut = File(bench.out('cut.souqi-archive'));
      await cut.writeAsBytes(bytes.sublist(0, bytes.length ~/ 2));
      await expectLater(
        bench.service.inspect(cut.path),
        throwsA(isA<CorruptArchiveFileException>()),
      );

      // Something else altogether.
      final photo = File(bench.out('photo.souqi-archive'));
      await photo.writeAsBytes(List<int>.generate(4096, (i) => i % 251));
      await expectLater(
        bench.service.inspect(photo.path),
        throwsA(isA<CorruptArchiveFileException>()),
      );

      // One byte of the sealed database changed.
      final extracted = await bench.service.inspect(created.path);
      addTearDown(extracted.discard);
      final sealed = await extracted.payload.readAsBytes();
      sealed[sealed.length ~/ 2] ^= 0x01;
      final altered = File(bench.out('altered.bin'));
      await altered.writeAsBytes(sealed);
      final alteredZip = bench.out('altered.souqi-archive');
      await writeArchiveZip(
        alteredZip,
        manifest: extracted.manifestBytes,
        signature: extracted.signature,
        payload: altered,
      );
      await expectLater(
        bench.service.inspect(alteredZip),
        throwsA(isA<CorruptArchiveFileException>()),
      );

      // The manifest changed after it was signed (somebody "fixed" a count).
      final forged = ArchiveManifest(
        appVersion: created.manifest.appVersion,
        schemaVersion: created.manifest.schemaVersion,
        createdAt: created.manifest.createdAt,
        rangeFrom: created.manifest.rangeFrom,
        rangeTo: created.manifest.rangeTo,
        label: '2024',
        counts: created.manifest.counts,
        totalBaseMinor: created.manifest.totalBaseMinor,
        returnsBaseMinor: created.manifest.returnsBaseMinor,
        baseCurrencyCode: created.manifest.baseCurrencyCode,
        baseDecimals: created.manifest.baseDecimals,
        shopName: created.manifest.shopName,
        payload: created.manifest.payload,
        kdf: created.manifest.kdf,
      );
      final forgedZip = bench.out('forged.souqi-archive');
      await writeArchiveZip(
        forgedZip,
        manifest: forged.toBytes(),
        signature: extracted.signature,
        payload: extracted.payload,
      );
      final forgedParts = await bench.service.inspect(forgedZip);
      addTearDown(forgedParts.discard);
      await expectLater(
        bench.service.open(forgedParts, ArchiveBench.password),
        throwsA(isA<CorruptArchiveFileException>()),
      );
    });

    test('an archive of a NEWER version is refused before the password',
        () async {
      final created = await bench.export(shop.db);
      final extracted = await bench.service.inspect(created.path);
      addTearDown(extracted.discard);
      ArchiveManifest like({int? schema, int? format}) => ArchiveManifest(
            formatVersion: format ?? created.manifest.formatVersion,
            appVersion: '9.0.0',
            schemaVersion: schema ?? created.manifest.schemaVersion,
            createdAt: created.manifest.createdAt,
            rangeFrom: created.manifest.rangeFrom,
            rangeTo: created.manifest.rangeTo,
            label: created.manifest.label,
            counts: created.manifest.counts,
            totalBaseMinor: created.manifest.totalBaseMinor,
            returnsBaseMinor: created.manifest.returnsBaseMinor,
            baseCurrencyCode: created.manifest.baseCurrencyCode,
            baseDecimals: created.manifest.baseDecimals,
            shopName: created.manifest.shopName,
            payload: created.manifest.payload,
            kdf: created.manifest.kdf,
          );
      Future<String> zip(String name, ArchiveManifest manifest) async {
        final bytes = manifest.toBytes();
        final path = bench.out(name);
        await writeArchiveZip(
          path,
          manifest: bytes,
          signature: bench.key.sign(bytes),
          payload: extracted.payload,
        );
        return path;
      }

      await expectLater(
        bench.service.inspect(await zip(
          'schema.souqi-archive',
          like(schema: AppDatabase.schemaVersion + 1),
        )),
        throwsA(isA<NewerArchiveFileException>()
            .having((e) => e.appVersion, 'appVersion', '9.0.0')),
      );
      await expectLater(
        bench.service.inspect(await zip(
          'format.souqi-archive',
          like(format: archiveFormatVersion + 1),
        )),
        throwsA(isA<NewerArchiveFileException>()),
      );
      // This format, this schema: opens.
      final same = await bench.service.inspect(await zip(
        'same.souqi-archive',
        like(),
      ));
      addTearDown(same.discard);
      final opened = await bench.service.open(same, ArchiveBench.password);
      await opened.close();
    });

    test('a period that is no calendar year names its two days', () {
      expect(
        archiveFileName(DateTime(2025, 3), DateTime(2025, 7)),
        'souqi-archive-20250301-20250630.souqi-archive',
      );
      expect(
        archiveFileName(DateTime(2025), DateTime(2026)),
        'souqi-archive-2025.souqi-archive',
      );
    });
  });

  group('verify before anything is removed', () {
    test('a file that does not read back is not trusted', () async {
      final created = await bench.export(shop.db);
      // The file on the card is cut short after it was written.
      final bytes = await File(created.path).readAsBytes();
      await File(created.path)
          .writeAsBytes(bytes.sublist(0, bytes.length - 200));
      await expectLater(
        bench.service.verify(created, key: bench.key),
        throwsA(anything),
      );
      // The screen stops here: no run, nothing removed.
      expect(await repo.runs(), isEmpty);
      expect(await invoicesIn(2025), ArchiveYears.invoices2025);
    });

    test('a file of another export is not this export', () async {
      final created = await bench.export(shop.db);
      final other = await bench.service.export(
        shop.db,
        from: DateTime(2024),
        to: DateTime(2025),
        label: '2024',
        key: bench.key,
        appVersion: '1.2.0',
        outPath: bench.out('other.souqi-archive'),
      );
      await File(other.path).copy(created.path);
      await expectLater(
        bench.service.verify(created, key: bench.key),
        throwsA(isA<ArchiveVerifyFailedException>()),
      );
    });

    test('a write that fails leaves the shop as it was', () async {
      // Where the file should go there is a folder: the write fails.
      await Directory(bench.out('taken.souqi-archive')).create();
      await expectLater(
        bench.service.export(
          shop.db,
          from: ArchiveYears.from,
          to: ArchiveYears.to,
          label: '2025',
          key: bench.key,
          appVersion: '1.2.0',
          outPath: bench.out('taken.souqi-archive'),
        ),
        throwsA(anything),
      );
      expect(await invoicesIn(2025), ArchiveYears.invoices2025);
      expect(await repo.runs(), isEmpty);
      // The live connection is whole again (nothing left attached).
      final again = await bench.export(shop.db);
      expect(again.facts.invoices, ArchiveYears.invoices2025);
    });

    test('a return or a void made after the export refuses the removal',
        () async {
      final created = await bench.export(shop.db);
      await shop.corrections.saveReturn(
        returnOfLine(years.bag, 0, 1000),
        now: DateTime(2026, 11, 30),
      );
      await expectLater(
        repo.begin(
          from: ArchiveYears.from,
          to: ArchiveYears.to,
          label: '2025',
          fileName: created.name,
          exported: created.facts,
          now: ArchiveYears.now,
        ),
        throwsA(isA<ArchiveRefusedException>()
            .having((e) => e.reason, 'reason', ArchiveRefusal.changed)),
      );
      expect(await repo.runs(), isEmpty);
      expect(await invoicesIn(2025), ArchiveYears.invoices2025);
    });
  });

  group('the removal', () {
    test('THE INVARIANT: statistics and profit of every period read the '
        'same before, at every chunk and after', () async {
      final before = await figuresOf(shop.db);
      final created = await bench.export(shop.db);
      final run = await repo.begin(
        from: ArchiveYears.from,
        to: ArchiveYears.to,
        label: '2025',
        fileName: created.name,
        exported: created.facts,
        now: ArchiveYears.now,
      );
      expect(run.isComplete, isFalse);
      expect(run.invoiceCount, ArchiveYears.invoices2025);
      expect(await figuresOf(shop.db), before);

      var chunks = 0;
      var left = ArchiveYears.invoices2025;
      while (true) {
        final removed = await repo.removeChunk(run, baseDecimals: 0, limit: 2);
        if (removed == 0) break;
        chunks++;
        left -= removed;
        expect(await invoicesIn(2025), left);
        expect(await repo.remaining(run), left);
        expect(await figuresOf(shop.db), before, reason: 'after chunk $chunks');
        expect(await repo.complete(run), left == 0);
      }
      expect(chunks, 5, reason: '9 invoices, two at a time');
      expect(await invoicesIn(2025), 0);

      // The neighbours are where they were.
      expect(await invoicesIn(2024), 1);
      expect(await invoicesIn(2026), 2);
      // The return of 3 January 2025 belongs to an invoice of 2024: it
      // stays; the two returns of the invoices of 2025 went with them —
      // also the one dated 2 January 2026.
      expect(await shop.count('invoice_returns'), 1);
      expect(await shop.count('invoice_items'), 3);

      // Marked "archived" where an archived day is read.
      final stats = StatsRepository(shop.db);
      final profit = ProfitRepository(shop.db);
      Future<bool> marked(DateTime from, DateTime to) async {
        final s = await stats.summary(from: from, to: to, baseDecimals: 0);
        final p = await profit.summary(from: from, to: to);
        expect(p.includesArchived, s.includesArchived);
        return s.includesArchived;
      }

      expect(await marked(DateTime(2025), DateTime(2026)), isTrue);
      expect(await marked(DateTime(2024), DateTime(2025)), isFalse);
      // The return of 2 January 2026 is an archived figure of 2026.
      expect(await marked(DateTime(2026), DateTime(2027)), isTrue);
      expect(await marked(DateTime(2026, 2), DateTime(2026, 3)), isFalse);

      // By hand, for 2025: 8 live invoices.
      final y2025 = await stats.summary(
        from: DateTime(2025),
        to: DateTime(2026),
        baseDecimals: 0,
      );
      expect(y2025.invoiceCount, 8);
      // 18,000 + 11,700 + 9,000 + 24,000 + 10,000 + 35,000 + 4,000 + 6,000.
      expect(y2025.totalBaseMinor, 117700);
      // 1,000 off, and 10 % of a dollar at 13,000.
      expect(y2025.discountBaseMinor, 2300);
      // The return of the older invoice (live) and the one off the debt.
      expect(y2025.returnCount, 2);
      expect(y2025.returnsBaseMinor, 4000 + 8000);
      // 20 % inside 9,000.
      expect(y2025.taxBaseMinor, 1500);

      // YEAR TO YEAR: the months of the archived year, one by one.
      final months = [
        for (var m = 1; m <= 12; m++)
          (from: DateTime(2025, m), to: DateTime(2025, m + 1)),
      ];
      final series = await profit.series(months);
      expect(series[0].netSalesBaseMinor, 18000 - 4000);
      expect(series[6].netSalesBaseMinor, 0, reason: 'July: only a void');
      expect(series[7].netSalesBaseMinor, 24000 - 8000);
      expect(series.every((f) => f.includesArchived), isFalse);
      expect(series[0].includesArchived, isTrue);
    });

    test('the same figures whatever the chunk size — one by one, or all at '
        'once', () async {
      final before = await figuresOf(shop.db);
      Future<List<Map<String, Object?>>> days(int chunk) async {
        await sameShopAgain();
        await bench.archive(shop.db, chunk: chunk);
        expect(await figuresOf(shop.db), before);
        return rowsOf(
          shop.db,
          'archived_days',
          orderBy: 'day_start',
          except: syncColumns,
        );
      }

      final oneByOne = await days(1);
      final atOnce = await days(YearArchiveRepository.chunkSize);
      expect(oneByOne, atOnce);
      // A day per sale or return of the year — the voided day has none.
      final dayStarts = [
        for (final row in atOnce)
          DateTime.fromMillisecondsSinceEpoch(row['day_start']! as int),
      ];
      expect(dayStarts, isNot(contains(DateTime(2025, 7, 7))));
      expect(dayStarts, contains(DateTime(2026, 1, 2)));
      expect(dayStarts, contains(DateTime(2025, 12, 31)));
      for (final day in dayStarts) {
        expect(day, DateTime(day.year, day.month, day.day),
            reason: 'local midnight');
      }
    });

    test('AN INTERRUPTED RUN is continued — never started again — and ends '
        'with the same result', () async {
      final before = await figuresOf(shop.db);
      final created = await bench.export(shop.db);
      final run = await repo.begin(
        from: ArchiveYears.from,
        to: ArchiveYears.to,
        label: '2025',
        fileName: created.name,
        exported: created.facts,
        now: ArchiveYears.now,
      );
      await repo.removeChunk(run, baseDecimals: 0, limit: 4);
      // The app is killed here. Next start:
      final again = YearArchiveRepository(shop.db);
      final pending = await again.pendingRun();
      expect(pending!.id, run.id);
      expect(pending.isComplete, isFalse);
      expect(await again.remaining(pending), 5);
      expect(await figuresOf(shop.db), before);

      // Nothing else can be archived meanwhile, and it is not begun twice.
      expect(
        await again.refusalOf(DateTime(2024), DateTime(2025),
            now: ArchiveYears.now),
        ArchiveRefusal.runPending,
      );
      await expectLater(
        again.begin(
          from: ArchiveYears.from,
          to: ArchiveYears.to,
          label: '2025',
          fileName: created.name,
          exported: created.facts,
          now: ArchiveYears.now,
        ),
        throwsA(isA<ArchiveRefusedException>()
            .having((e) => e.reason, 'reason', ArchiveRefusal.runPending)),
      );

      while (await again.removeChunk(pending, baseDecimals: 0, limit: 4) > 0) {}
      expect(await again.complete(pending, now: ArchiveYears.now), isTrue);
      expect(await again.pendingRun(), isNull);
      expect(await figuresOf(shop.db), before);
      expect(await invoicesIn(2025), 0);
      expect((await again.runs()).single.isComplete, isTrue);

      // Finishing twice writes one audit line.
      expect(await again.complete(pending), isTrue);
      expect(await shop.audit(AuditAction.archiveYear.db), hasLength(1));

      // The same days as a run that was never interrupted.
      final interrupted =
          await rowsOf(
          shop.db,
          'archived_days',
          orderBy: 'day_start',
          except: syncColumns,
        );
      await sameShopAgain();
      await bench.archive(shop.db);
      expect(
        await rowsOf(
          shop.db,
          'archived_days',
          orderBy: 'day_start',
          except: syncColumns,
        ),
        interrupted,
      );
    });

    test('a chunk that fails half way changes nothing', () async {
      final before = await figuresOf(shop.db);
      final created = await bench.export(shop.db);
      final run = await repo.begin(
        from: ArchiveYears.from,
        to: ArchiveYears.to,
        label: '2025',
        fileName: created.name,
        exported: created.facts,
        now: ArchiveYears.now,
      );
      // The delete of the chunk is refused (a trigger of the test's own):
      // its days must not stay behind.
      await shop.db.execute(
        'CREATE TRIGGER test_no_delete BEFORE DELETE ON invoices '
        "BEGIN SELECT RAISE(ABORT, 'no'); END",
      );
      await expectLater(
        repo.removeChunk(run, baseDecimals: 0, limit: 3),
        throwsA(anything),
      );
      expect(await shop.count('archived_days'), 0);
      expect(await invoicesIn(2025), ArchiveYears.invoices2025);
      expect(await figuresOf(shop.db), before);
      await shop.db.execute('DROP TRIGGER test_no_delete');
      while (await repo.removeChunk(run, baseDecimals: 0, limit: 3) > 0) {}
      expect(await figuresOf(shop.db), before);
    });

    test('THE LEDGER IS UNTOUCHED: every entry byte for byte, only the links '
        'to the removed rows cleared', () async {
      const links = {'invoice_id', 'return_id'};
      final before = await rowsOf(shop.db, 'debt_transactions');
      expect(before.length, greaterThanOrEqualTo(3));
      final linked2025 = before
          .where((r) =>
              r['invoice_id'] == years.debt.id ||
              r['return_id'] == years.debtReturn.id)
          .toList();
      expect(linked2025, isNotEmpty);
      final balance = await shop.debts.balanceOf(shop.ahmad);

      await bench.archive(shop.db, chunk: 2);

      final after = await rowsOf(shop.db, 'debt_transactions');
      expect(after.length, before.length);
      expect(
        await rowsOf(shop.db, 'debt_transactions', except: links),
        [
          for (final row in before)
            {
              for (final e in row.entries)
                if (!links.contains(e.key)) e.key: e.value,
            },
        ],
      );
      for (var i = 0; i < before.length; i++) {
        final was = before[i];
        final now = after[i];
        final gone = linked2025.any((r) => r['id'] == was['id']);
        expect(now['invoice_id'], gone ? isNull : was['invoice_id']);
        expect(now['return_id'], gone ? isNull : was['return_id']);
        // The paper trail stays: the invoice's and the return's NUMBER.
        expect(now['invoice_no'], was['invoice_no']);
        expect(now['return_no'], was['return_no']);
      }
      expect(await shop.debts.balanceOf(shop.ahmad), balance);
    });

    test('sold cards, customers, accounts, products and expenses stay as '
        'they are', () async {
      const codeLinks = {'invoice_id', 'invoice_item_id'};
      final codes = await rowsOf(shop.db, 'voucher_codes', except: codeLinks);
      expect(codes.where((c) => c['status'] == 'SOLD'), hasLength(2));
      expect(codes.first['sold_invoice_no'], years.cards.invoiceNo);
      final kept = <String, List<Map<String, Object?>>>{
        for (final table in [
          'customers',
          'customer_accounts',
          'products',
          'expenses',
          'expense_categories',
          'voucher_batches',
          'currencies',
          'settings',
        ])
          table: await shop.db.query(table),
      };
      final audits = await shop.count('audit_log');

      await bench.archive(shop.db, chunk: 3);

      expect(
        await rowsOf(shop.db, 'voucher_codes', except: codeLinks),
        codes,
      );
      for (final entry in kept.entries) {
        expect(await shop.db.query(entry.key), entry.value, reason: entry.key);
      }
      // One line more, and none less: the archive's own.
      expect(await shop.count('audit_log'), audits + 1);
      // The codes of the archived sale can still be read where they are
      // kept: the code stock.
      expect(await shop.codeStatuses(), ['SOLD', 'SOLD']);
    });

    test('THE ACTIVITY LOG of the year stays, and can be read and searched '
        '(app 2.0.4): its sales, their amounts, whose they were — only the '
        'paper itself is in the archive', () async {
      final log = ActivityRepository(shop.db);
      final filter = ActivityFilter(
        kind: ActivityKind.sales,
        customerId: shop.ahmad,
      );
      List<(int, int?, Object?)> of(ActivityPage page) => [
            for (final e in page.entries)
              (e.id, e.amountMinor, e.details['invoice_no']),
          ];
      final before = of(await log.page(filter));
      expect(before, isNotEmpty);
      await bench.archive(shop.db);
      expect(of(await log.page(filter)), before);
      final gone = [
        for (final entry in (await log.page(filter)).entries)
          await activityTargetOf(shop.db, entry, may: (_) => true),
      ];
      expect(
        [for (final target in gone) target?.kind],
        everyElement(ActivityTargetKind.invoice),
      );
      expect([for (final target in gone) target?.id], contains(isNull),
          reason: 'the archived ones are said to be gone from here');
    });

    test('the run and its audit line: label, invoices, file, amount',
        () async {
      final facts = await repo.facts(ArchiveYears.from, ArchiveYears.to);
      final run = await bench.archive(shop.db);
      expect(run.isComplete, isTrue);
      expect(run.label, '2025');
      expect(run.fileName, 'souqi-archive-2025.souqi-archive');
      expect(run.invoiceCount, ArchiveYears.invoices2025);
      expect(run.returnCount, 2);
      expect(run.totalBaseMinor, facts.totalBaseMinor);
      expect(run.from, ArchiveYears.from);
      expect(run.to, ArchiveYears.to);

      final line = (await shop.audit(AuditAction.archiveYear.db)).single;
      expect(line['entity_type'], 'archive');
      expect(line['entity_id'], run.id);
      expect(jsonDecode(line['details']! as String), {
        'label': '2025',
        'invoices': ArchiveYears.invoices2025,
        'file': 'souqi-archive-2025.souqi-archive',
        'amount': facts.totalBaseMinor,
      });

      // The year is no longer offered; the older one still is.
      expect(
        (await repo.years(now: ArchiveYears.now)).map((y) => y.year),
        [2024],
      );
    });

    test('ROUND TRIP: the removed year is in its file, whole', () async {
      final expected = await repo.facts(ArchiveYears.from, ArchiveYears.to);
      final run = await bench.archive(shop.db, chunk: 4);
      final file = bench.out(run.fileName);

      final extracted = await bench.service.inspect(file);
      final opened = await bench.service.open(extracted, ArchiveBench.password);
      addTearDown(opened.close);
      await extracted.discard();
      expect(await YearArchiveService.factsOf(opened), expected);
      expect(opened.manifest.label, '2025');

      // The figures of 2025, read from the FILE alone, are the figures the
      // shop still shows for its sales of 2025 — what was kept per day is
      // what was exported.
      final inFile = StatsRepository(opened.database.db);
      final inShop = StatsRepository(shop.db);
      final file2025 = await inFile.summary(
        from: DateTime(2025),
        to: DateTime(2026),
        baseDecimals: 0,
      );
      final shop2025 = await inShop.summary(
        from: DateTime(2025),
        to: DateTime(2026),
        baseDecimals: 0,
      );
      expect(file2025.includesArchived, isFalse);
      expect(shop2025.includesArchived, isTrue);
      expect(file2025.invoiceCount, shop2025.invoiceCount);
      expect(file2025.totalBaseMinor, shop2025.totalBaseMinor);
      expect(file2025.discountBaseMinor, shop2025.discountBaseMinor);
      // The shop still has the return of the invoice of 2024, live.
      expect(file2025.returnCount, shop2025.returnCount - 1);

      final fileProfit = await ProfitRepository(opened.database.db)
          .summary(from: DateTime(2025, 2), to: DateTime(2026));
      final shopProfit = await ProfitRepository(shop.db)
          .summary(from: DateTime(2025, 2), to: DateTime(2026));
      expect(fileProfit.netSalesBaseMinor, shopProfit.netSalesBaseMinor);
      expect(fileProfit.coveredNetBaseMinor, shopProfit.coveredNetBaseMinor);
      expect(fileProfit.cogsBaseMinor, shopProfit.cogsBaseMinor);

      // A second year, afterwards: its own file, its own run.
      final second = await bench.archive(
        shop.db,
        from: DateTime(2024),
        to: DateTime(2025),
        label: '2024',
      );
      expect(second.fileName, 'souqi-archive-2024.souqi-archive');
      expect(await invoicesIn(2024), 0);
      expect((await repo.runs()).map((r) => r.label), ['2024', '2025']);
      expect(await repo.years(now: ArchiveYears.now), isEmpty);
    });

    test('a custom period: only its invoices go', () async {
      final before = await figuresOf(shop.db);
      final from = DateTime(2025, 6);
      final to = DateTime(2025, 10);
      expect(await repo.refusalOf(from, to, now: ArchiveYears.now), isNull);
      final run = await bench.archive(
        shop.db,
        from: from,
        to: to,
        label: '2025-06-01 – 2025-09-30',
      );
      expect(run.fileName, 'souqi-archive-20250601-20250930.souqi-archive');
      expect(run.invoiceCount, 4);
      expect(await invoicesIn(2025), ArchiveYears.invoices2025 - 4);
      expect(await figuresOf(shop.db), before);
    });
  });
}
