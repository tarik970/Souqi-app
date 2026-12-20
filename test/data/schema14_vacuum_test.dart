import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/migrations/migration_v14.dart';
import 'package:souqi/data/repositories/maintenance_repository.dart';
import 'package:souqi/data/repositories/schema14_followup.dart';
import 'package:souqi/features/settings/storage_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';
import 'schema14_test_kit.dart';
import 'v13_test_kit.dart';

/// THE ONE REWRITE OF THE FILE AFTER SCHEMA 14 (app 1.4.1;
/// `Schema14Followup.vacuumOnce`).
///
/// Schema 14 makes every row smaller and drops the old change log, but the
/// file only shrinks when it is rewritten — and a VACUUM cannot run inside
/// a migration. The migration leaves a flag; once the database is open the
/// file is rewritten ONCE, when the phone has free storage of at least
/// twice the database. With less room it is left to the housekeeping's
/// ordinary VACUUM. Measured here on a shop of 3,000 sales: 4.2 MB before,
/// 2.9 MB after.
void main() {
  setUpAll(sqfliteFfiInit);

  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('souqi-vacuum14-test-');
  });

  tearDown(() async {
    try {
      await root.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle for a moment.
    }
  });

  String pathOf(String name) => p.join(root.path, name);

  Future<int?> flag(Database db) async {
    final rows = await db.query(
      'counters',
      where: 'name = ?',
      whereArgs: [Schema14Followup.vacuumCounter],
    );
    return rows.isEmpty ? null : rows.single['value'] as int?;
  }

  /// A shop of 1.3 on a file, migrated by this version: flagged. (Large
  /// enough that the new tables of schema 15 — a fixed hundred pages or so,
  /// whatever the shop — do not use up what schema 14 freed.)
  Future<AppDatabase> migratedShop(String name, {int invoices = 10000}) async {
    final path = pathOf(name);
    await writeShop13(path, invoices: invoices);
    return AppDatabase.open(factory: databaseFactoryFfi, path: path);
  }

  /// One start's question, with the phone's free storage as [free] bytes
  /// (a function of the database's size) and a real VACUUM. [ran] counts
  /// the rewrites.
  Future<Schema14Vacuum> start(
    AppDatabase database, {
    required int? Function(int size) free,
    List<int>? ran,
    bool busy = false,
    Object? fails,
  }) {
    final maintenance =
        MaintenanceRepository(database.db, filePath: database.path);
    return Schema14Followup(database.db).vacuumOnce(
      databaseBytes: maintenance.databaseSizeBytes,
      freeBytes: () async => free(await maintenance.databaseSizeBytes()),
      vacuum: () async {
        if (busy) return false;
        ran?.add(1);
        if (fails != null) throw fails;
        await maintenance.vacuum();
        return true;
      },
    );
  }

  const gigabyte = 1024 * 1024 * 1024;

  group('the flag the migration leaves', () {
    test('a populated version-13 database is flagged; an empty one (a new '
        'install of 1.3) and a newly created database are not', () async {
      final shop = await migratedShop('shop.db', invoices: 50);
      expect(await flag(shop.db), MigrationV14.vacuumDue);
      expect(await flag(shop.db), Schema14Followup.due);
      await shop.close();

      final emptyPath = pathOf('empty13.db');
      await (await openAtVersion(emptyPath, 13)).close();
      final empty =
          await AppDatabase.open(factory: databaseFactoryFfi, path: emptyPath);
      expect(await pragmaOf(empty.db, 'user_version'), AppDatabase.schemaVersion);
      expect(await flag(empty.db), isNull);
      await empty.close();

      final fresh = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: pathOf('fresh.db'),
      );
      expect(await flag(fresh.db), isNull);
      await fresh.close();
    });

    test('a shop that only has customers, or only products, is a shop',
        () async {
      for (final only in ['customers', 'products']) {
        final path = pathOf('only-$only.db');
        final old = await openAtVersion(path, 13);
        only == 'customers'
            ? await insertCustomer(old)
            : await insertProduct(old);
        await old.close();
        final app =
            await AppDatabase.open(factory: databaseFactoryFfi, path: path);
        expect(await flag(app.db), Schema14Followup.due, reason: only);
        await app.close();
      }
    });

    test('opening the database again does not flag it again', () async {
      final path = pathOf('again.db');
      await writeShop13(path, invoices: 50);
      var app = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      expect(
        await start(app, free: (_) => gigabyte),
        Schema14Vacuum.done,
      );
      await app.close();
      app = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      expect(await flag(app.db), Schema14Followup.done);
      await app.close();
    });
  });

  group('once the database is open', () {
    test('with room for it the file is rewritten — smaller, nothing unused '
        'in it, no row lost — and never a second time', () async {
      final app = await migratedShop('roomy.db');
      final db = app.db;
      final sizeBefore = File(app.path).lengthSync();
      expect(await pragmaOf(db, 'freelist_count'), greaterThan(0));
      final rowsBefore = [
        for (final table in ['invoices', 'invoice_items', 'debt_transactions'])
          await db.rawQuery('SELECT COUNT(*) AS n, SUM(id) AS s FROM "$table"'),
      ];

      final ran = <int>[];
      expect(
        await start(app, free: (_) => gigabyte, ran: ran),
        Schema14Vacuum.done,
      );
      expect(ran, hasLength(1));
      expect(await flag(db), Schema14Followup.done);
      expect(await pragmaOf(db, 'freelist_count'), 0);
      final sizeAfter = File(app.path).lengthSync();
      // Measured: 4.2 MB → 2.9 MB. A fifth is the least it must give.
      expect(sizeAfter, lessThan(sizeBefore * 4 ~/ 5));
      expect(
        [
          for (final table in ['invoices', 'invoice_items', 'debt_transactions'])
            await db.rawQuery('SELECT COUNT(*) AS n, SUM(id) AS s FROM "$table"'),
        ],
        rowsBefore,
      );
      expect((await db.rawQuery('PRAGMA integrity_check')).single.values.single,
          'ok');
      expect(await db.query('change_log'), isEmpty);

      // The next start, and the one after: settled, nothing is rewritten.
      expect(
        await start(app, free: (_) => gigabyte, ran: ran),
        Schema14Vacuum.settled,
      );
      expect(
        await start(app, free: (_) => gigabyte, ran: ran),
        Schema14Vacuum.settled,
      );
      expect(ran, hasLength(1));
      expect(File(app.path).lengthSync(), sizeAfter);
      await app.close();
    });

    test('free storage of exactly twice the database is enough; a byte '
        'less is not — then nothing is rewritten, and it is not asked '
        'again (the ordinary housekeeping is all there is)', () async {
      final enough = await migratedShop('exact.db', invoices: 300);
      final ran = <int>[];
      expect(
        await start(enough,
            free: (size) => Schema14Followup.roomFactor * size, ran: ran),
        Schema14Vacuum.done,
      );
      expect(Schema14Followup.roomFactor, 2);
      expect(ran, hasLength(1));
      await enough.close();

      final short = await migratedShop('short.db', invoices: 300);
      final sizeBefore = File(short.path).lengthSync();
      ran.clear();
      expect(
        await start(short, free: (size) => 2 * size - 1, ran: ran),
        Schema14Vacuum.noRoom,
      );
      expect(ran, isEmpty);
      expect(File(short.path).lengthSync(), sizeBefore);
      expect(await flag(short.db), Schema14Followup.done);
      // The phone has room later: this one-time rewrite is over.
      expect(
        await start(short, free: (_) => gigabyte, ran: ran),
        Schema14Vacuum.settled,
      );
      expect(ran, isEmpty);
      await short.close();
    });

    test('free storage that cannot be read decides nothing: the flag stays '
        'and the next start asks again', () async {
      final app = await migratedShop('unknown.db', invoices: 300);
      final ran = <int>[];
      expect(await start(app, free: (_) => null, ran: ran),
          Schema14Vacuum.later);
      expect(ran, isEmpty);
      expect(await flag(app.db), Schema14Followup.due);

      expect(await start(app, free: (_) => gigabyte, ran: ran),
          Schema14Vacuum.done);
      expect(ran, hasLength(1));
      await app.close();
    });

    test('another cleanup owns the database: not now, the flag stays',
        () async {
      final app = await migratedShop('busy.db', invoices: 300);
      expect(
        await start(app, free: (_) => gigabyte, busy: true),
        Schema14Vacuum.later,
      );
      expect(await flag(app.db), Schema14Followup.due);
      expect(await start(app, free: (_) => gigabyte), Schema14Vacuum.done);
      await app.close();
    });

    test('a rewrite that fails never reaches the app: tried once more at '
        'the next start, then dropped', () async {
      final app = await migratedShop('fails.db', invoices: 300);
      final ran = <int>[];
      final full = StateError('database or disk is full');
      expect(
        await start(app, free: (_) => gigabyte, ran: ran, fails: full),
        Schema14Vacuum.failed,
      );
      expect(await flag(app.db), Schema14Followup.retry);
      expect(
        await start(app, free: (_) => gigabyte, ran: ran, fails: full),
        Schema14Vacuum.failed,
      );
      expect(await flag(app.db), Schema14Followup.done);
      expect(
        await start(app, free: (_) => gigabyte, ran: ran, fails: full),
        Schema14Vacuum.settled,
      );
      expect(ran, hasLength(2));
      // The database is as usable as before.
      expect(await insertProduct(app.db, name: 'After'), greaterThan(0));
      await app.close();
    });

    test('a failed first try that works the second time', () async {
      final app = await migratedShop('second.db', invoices: 300);
      expect(
        await start(app, free: (_) => gigabyte, fails: StateError('busy')),
        Schema14Vacuum.failed,
      );
      expect(await start(app, free: (_) => gigabyte), Schema14Vacuum.done);
      expect(await pragmaOf(app.db, 'freelist_count'), 0);
      expect(await flag(app.db), Schema14Followup.done);
      await app.close();
    });

    test('a database without a file (in memory) has nothing to rewrite',
        () async {
      final app = await openTestDb();
      await app.db.insert('counters', {
        'name': Schema14Followup.vacuumCounter,
        'value': Schema14Followup.due,
      });
      final ran = <int>[];
      expect(await start(app, free: (_) => gigabyte, ran: ran),
          Schema14Vacuum.notNeeded);
      expect(ran, isEmpty);
      expect(await flag(app.db), Schema14Followup.done);
      await app.close();
    });
  });

  group('a database that was at 14 before this version (no flag)', () {
    /// As app 1.4.0 left a shop it migrated: schema 14, a share of the file
    /// unused, no flag.
    Future<AppDatabase> asLeftBy140(String name) async {
      final app = await migratedShop(name);
      await app.db.delete('counters', where: "name LIKE 'schema14_%'");
      return app;
    }

    test('migrated by 1.4.0 — a share of the file is visibly unused: '
        'rewritten once, by the same rule', () async {
      final app = await asLeftBy140('left.db');
      final db = app.db;
      final free = await pragmaOf(db, 'freelist_count');
      final pages = await pragmaOf(db, 'page_count');
      // What the migration leaves on the free list of a real shop's file
      // (measured: 10 % at 3,000 sales, 15 % at 20,000) is well over the
      // line the rule draws.
      expect(free, greaterThanOrEqualTo(Schema14Followup.minFreePages));
      expect(free * Schema14Followup.freeShare, greaterThanOrEqualTo(pages));
      expect(free * 15, greaterThanOrEqualTo(pages));
      final sizeBefore = File(app.path).lengthSync();

      final ran = <int>[];
      expect(await start(app, free: (_) => gigabyte, ran: ran),
          Schema14Vacuum.done);
      expect(File(app.path).lengthSync(), lessThan(sizeBefore * 4 ~/ 5));
      expect(await flag(db), Schema14Followup.done);
      expect(await start(app, free: (_) => gigabyte, ran: ran),
          Schema14Vacuum.settled);
      expect(ran, hasLength(1));
      await app.close();
    });

    test('…and without room it is left alone, for good', () async {
      final app = await asLeftBy140('left-short.db');
      final ran = <int>[];
      expect(await start(app, free: (size) => size, ran: ran),
          Schema14Vacuum.noRoom);
      expect(await start(app, free: (_) => gigabyte, ran: ran),
          Schema14Vacuum.settled);
      expect(ran, isEmpty);
      await app.close();
    });

    test('a new install does not rewrite its file for nothing — nor does '
        'a shop that grew on schema 14', () async {
      final fresh = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: pathOf('new.db'),
      );
      final ran = <int>[];
      expect(await start(fresh, free: (_) => gigabyte, ran: ran),
          Schema14Vacuum.notNeeded);
      expect(await flag(fresh.db), Schema14Followup.done);

      // Months later the file is big and has the odd free page: the
      // question was settled at the first start.
      final batch = fresh.db.batch();
      for (var i = 1; i <= 2000; i++) {
        batch.insert('invoices', {
          'invoice_no': i,
          'created_at': 1772600000000 + i,
          'currency_code': 'SYP',
          'base_currency_code': 'SYP',
          'rate_num': 1,
          'rate_den': 1,
          'subtotal_minor': 1000,
          'total_minor': 1000,
          'total_base_minor': 1000,
        });
      }
      await batch.commit(noResult: true);
      await fresh.db.delete('invoices', where: 'invoice_no > 500');
      expect(await start(fresh, free: (_) => gigabyte, ran: ran),
          Schema14Vacuum.settled);
      expect(ran, isEmpty);
      await fresh.close();
    });

    test('a file with a few free pages only (a copy received from the main '
        'device, a small shop) is not worth it', () async {
      final app = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: pathOf('few.db'),
      );
      final db = app.db;
      // A little is deleted: some pages are free, far from a share of the
      // file.
      final batch = db.batch();
      for (var i = 1; i <= 300; i++) {
        batch.insert('invoices', {
          'invoice_no': i,
          'created_at': 1772600000000 + i,
          'currency_code': 'SYP',
          'base_currency_code': 'SYP',
          'rate_num': 1,
          'rate_den': 1,
          'subtotal_minor': 1000,
          'total_minor': 1000,
          'total_base_minor': 1000,
        });
      }
      await batch.commit(noResult: true);
      await db.delete('invoices', where: 'invoice_no > 150');
      final free = await pragmaOf(db, 'freelist_count');
      expect(free, lessThan(Schema14Followup.minFreePages));

      final ran = <int>[];
      expect(await start(app, free: (_) => gigabyte, ran: ran),
          Schema14Vacuum.notNeeded);
      expect(ran, isEmpty);
      expect(await flag(db), Schema14Followup.done);
      await app.close();
    });
  });

  group('as part of a launch (the housekeeping)', () {
    Future<
        ({
          ProviderContainer container,
          List<HousekeepingPhase> phases,
          List<String> asked,
        })> launch(AppDatabase app, {required int? free}) async {
      final asked = <String>[];
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(app),
          freeStorageBytesProvider.overrideWithValue((directory) async {
            asked.add(directory);
            return free;
          }),
        ],
      );
      addTearDown(container.dispose);
      final phases = <HousekeepingPhase>[];
      container.listen(
        housekeepingProvider,
        (_, next) {
          if (phases.isEmpty || phases.last != next.phase) {
            phases.add(next.phase);
          }
        },
        fireImmediately: true,
      );
      return (container: container, phases: phases, asked: asked);
    }

    test('the first launch after the migration rewrites the file with the '
        '"optimizing" pill up, asks about the database\'s own folder, and '
        'the launch after it does nothing', () async {
      final app = await migratedShop('launch.db');
      final sizeBefore = File(app.path).lengthSync();
      final (:container, :phases, :asked) = await launch(app, free: gigabyte);
      final housekeeping = container.read(housekeepingProvider.notifier);

      await housekeeping.runOnAppStart();
      expect(asked, [p.dirname(app.path)]);
      expect(phases, [
        HousekeepingPhase.idle,
        HousekeepingPhase.optimizing,
        HousekeepingPhase.idle,
      ]);
      expect(File(app.path).lengthSync(), lessThan(sizeBefore * 4 ~/ 5));
      expect(await flag(app.db), Schema14Followup.done);
      // The links were looked at in the same launch.
      expect(
        (await app.db.query('counters',
                where: 'name = ?',
                whereArgs: [Schema14Followup.linksCounter]))
            .single['value'],
        Schema14Followup.done,
      );

      phases.clear();
      asked.clear();
      await housekeeping.runOnAppStart();
      expect(asked, isEmpty);
      expect(phases, isEmpty);
      expect(await housekeeping.afterSchema14(), Schema14Vacuum.settled);
      await app.close();
    });

    test('a phone that is nearly full: the launch goes on, nothing is '
        'rewritten', () async {
      final app = await migratedShop('full.db', invoices: 300);
      final sizeBefore = File(app.path).lengthSync();
      final (:container, :phases, :asked) = await launch(app, free: 4096);
      final housekeeping = container.read(housekeepingProvider.notifier);

      await housekeeping.runOnAppStart();
      expect(asked, hasLength(1));
      expect(phases, [HousekeepingPhase.idle]);
      expect(File(app.path).lengthSync(), sizeBefore);
      expect(await flag(app.db), Schema14Followup.done);
      await app.close();
    });

    test('a platform that does not say how much is free (a test, another '
        'system): nothing is rewritten and nothing is decided', () async {
      final app = await migratedShop('silent.db', invoices: 300);
      // The real reader: there is no Android side here.
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(app)],
      );
      addTearDown(container.dispose);
      TestWidgetsFlutterBinding.ensureInitialized();
      expect(
        await container.read(housekeepingProvider.notifier).afterSchema14(),
        Schema14Vacuum.later,
      );
      expect(await flag(app.db), Schema14Followup.due);
      await app.close();
    });
  });
}
