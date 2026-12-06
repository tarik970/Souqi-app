import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/core/backup/backup_crypto.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/backup/backup_service.dart';
import 'package:souqi/data/backup/database_snapshot.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/archive_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/data/repositories/year_archive_repository.dart';
import 'package:souqi/features/demo/demo_catalog.dart';
import 'package:souqi/features/demo/demo_mode.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';
import 'db_test_utils.dart';
import 'v13_test_kit.dart';
import 'year_archive_test_kit.dart';

typedef _Phone = ({AppDatabase db, InMemoryKeyStore keys, BackupService service});

/// THE SYNC COLUMNS IN EVERY FILE THE APP WRITES (app 1.3.0): a backup, a
/// restore — on the same phone and on another —, an archive file, the demo
/// database. Rows keep their uuid wherever they go; a DEVICE is never
/// copied.
void main() {
  setUpAll(sqfliteFfiInit);

  const iterations = 1000;
  const password = 'souq-2026';

  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('souqi-sync-backup-test-');
  });

  tearDown(() async {
    try {
      await root.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle for a moment.
    }
  });

  Future<_Phone> phone(String name) async {
    final dir = Directory(p.join(root.path, name, 'databases'));
    await dir.create(recursive: true);
    final db = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: p.join(dir.path, AppDatabase.fileName),
    );
    final keys = InMemoryKeyStore();
    final service = BackupService(
      factory: databaseFactoryFfi,
      keys: keys,
      workDir: () async => Directory(p.join(root.path, name, 'work')),
    );
    return (db: db, keys: keys, service: service);
  }

  /// A shop with rows in many tables, a few of them changed and one deleted
  /// (versions above 1, a tombstone), two users, a named device.
  Future<void> populate(Database db, {String name = 'Counter 1'}) async {
    final unit = await insertUnit(db);
    final tea = await insertProduct(db, name: 'Tea', unitId: unit);
    final gone = await insertProduct(db, name: 'Gone');
    await db.update('products', {'price_minor': 2000},
        where: 'id = ?', whereArgs: [tea]);
    await db.delete('products', where: 'id = ?', whereArgs: [gone]);
    final ahmad = await insertCustomer(db);
    final invoice = await insertInvoice(db, invoiceNo: 1);
    await insertInvoiceItem(db, invoiceId: invoice, productId: tea);
    await db.insert('debt_transactions', {
      'customer_id': ahmad,
      'type': 'MANUAL_DEBT',
      'direction': 1,
      'amount_base_minor': 700,
      'created_at': 1000,
      'recorded_at': 1000,
    });
    await db.update('counters', {'value': 1},
        where: 'name = ?', whereArgs: ['invoice_no']);
    final settings = SettingsRepository(db);
    await settings.setString(SettingsKeys.shopName, 'Al-Baraka');
    await PinRepository(settings).set('1234');
    final users = UserRepository(db);
    await users.createPrimaryOwner(name: 'Tarek');
    await users.createUser(
      name: 'Sami',
      roleId:
          (await users.roles()).firstWhere((r) => r.presetKey == 'CASHIER').id!,
      pin: '5678',
    );
    final sync = SyncRepository(db);
    await sync.setDeviceName(name);
  }

  Future<Map<String, List<Map<String, Object?>>>> syncRows(Database db) async =>
      {
        for (final table in SyncSchema.tables)
          table: [
            for (final row
                in await db.rawQuery('SELECT * FROM "$table" ORDER BY rowid'))
              Map<String, Object?>.of(row),
          ],
      };

  Future<CreatedBackup> backUp(_Phone from, {String name = 'a.souqi'}) async =>
      from.service.create(
        from.db.db,
        key: await newBackupKey(password, iterations: iterations),
        appVersion: '1.3.0+7',
        outPath: p.join(root.path, 'out', name),
      );

  Future<AppDatabase> restoreOn(_Phone phone, CreatedBackup backup) async {
    final unlocked = await phone.service
        .unlock(await phone.service.inspect(backup.path), password);
    return phone.service
        .restore(unlocked, live: phone.db, closeLive: phone.db.close);
  }

  /// Every row [before] had is in [after] exactly as it was — uuid, device,
  /// version and all — but for what a restore itself writes: its audit
  /// line, and the "daily backup" switch it turns off on a phone that has
  /// no password for it.
  void expectSameRows(
    Map<String, List<Map<String, Object?>>> before,
    Map<String, List<Map<String, Object?>>> after,
  ) {
    for (final table in SyncSchema.tables) {
      switch (table) {
        case 'audit_log':
          expect(after[table]!.sublist(0, before[table]!.length), before[table],
              reason: table);
          expect(after[table], hasLength(before[table]!.length + 1));
          expect(after[table]!.last['action'], 'BACKUP_RESTORE');
        case 'settings':
          final now = {for (final row in after[table]!) row['key']: row};
          for (final row in before[table]!) {
            if (row['key'] == SettingsKeys.backupAutoEnabled) continue;
            expect(now[row['key']], row, reason: 'settings ${row['key']}');
          }
        default:
          expect(after[table], before[table], reason: table);
      }
    }
  }

  group('a backup', () {
    test('carries every row with its uuid, device and version, the '
        'tombstones too — and neither the device nor its change log',
        () async {
      final a = await phone('a');
      await populate(a.db.db);
      final live = await syncRows(a.db.db);
      final tombstones = await a.db.db.query('deleted_rows');
      expect(tombstones, hasLength(1));
      expect(await SyncRepository(a.db.db).changeCount(), greaterThan(10));
      final logBefore = await SyncRepository(a.db.db).changeCount();

      final created = await backUp(a);
      // Making a backup only reads: not a line more in the log.
      expect(await SyncRepository(a.db.db).changeCount(), logBefore);
      expect(await syncRows(a.db.db), live);

      final extracted = await a.service.inspect(created.path);
      final snapshot = await databaseFactoryFfi.openDatabase(
        extracted.database.path,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
      );
      for (final table in snapshotLocalTables) {
        expect(await snapshot.query(table), isEmpty, reason: table);
      }
      expect(await syncRows(snapshot), live);
      expect(await snapshot.query('deleted_rows'), tombstones);
      for (final table in SyncSchema.tables) {
        for (final row in live[table]!) {
          expect(SyncSchema.isUuid(row['uuid'] as String?), isTrue,
              reason: table);
        }
      }
      await snapshot.close();
      await extracted.discard();
      await a.db.close();
    });
  });

  group('a restore', () {
    test('on the same phone: every row is what it was — uuid, version, '
        'device; the phone is who it was; its change log starts again, and '
        'the floor says so', () async {
      final a = await phone('a');
      await populate(a.db.db);
      var sync = SyncRepository(a.db.db);
      await sync.setNumberPrefix('A');
      final identity = (await sync.identity())!;
      final before = await syncRows(a.db.db);
      final lastSeq = (await sync.changes()).last.seq;
      final created = await backUp(a);

      // The shop goes on after the backup…
      final later = await insertProduct(a.db.db, name: 'After the backup');
      await a.db.db.update('products', {'price_minor': 1},
          where: 'name = ?', whereArgs: ['Tea']);
      await sync.setCurrentUser(1);
      expect(later, isPositive);

      // …and goes back to it.
      final restored = await restoreOn(a, created);
      final db = restored.db;
      sync = SyncRepository(db);
      expectSameRows(before, await syncRows(db));
      expect(
        await db.query('products', where: "name = 'After the backup'"),
        isEmpty,
      );

      final now = (await sync.identity())!;
      expect(now.deviceId, identity.deviceId);
      expect(now.deviceName, 'Counter 1');
      expect(now.numberPrefix, 'A');
      expect(await db.query('local_state'), hasLength(1));
      // Nobody is signed in on restored data until they sign in.
      expect(await sync.currentUserId(), isNull);
      expect((await db.query('local_state')).single['paused'], 0);

      // The restore's own audit line is this device's, with a uuid.
      final line = (await db.query('audit_log', orderBy: 'id DESC', limit: 1))
          .single;
      expect(SyncSchema.isUuid(line['uuid'] as String?), isTrue);
      expect(line['device_id'], identity.deviceId);

      // The log: empty, the sequence goes on after everything the backup
      // had seen, and the floor tells a reader that what was before is gone.
      expect(await sync.changeCount(), 0);
      expect(await sync.floor(), lastSeq);
      await insertProduct(db, name: 'After the restore');
      final next = (await sync.changes()).single;
      expect(next.seq, greaterThan(lastSeq));
      expect(next.deviceId, identity.deviceId);
      // The tombstone came back with the data.
      expect(await db.query('deleted_rows'), hasLength(1));
      await restored.close();
    });

    test('on ANOTHER phone: the rows keep their uuids, and the phone stays '
        'itself — its own id, name and prefix, never the other one\'s',
        () async {
      final a = await phone('a');
      await populate(a.db.db);
      final idA = (await SyncRepository(a.db.db).identity())!;
      final rowsA = await syncRows(a.db.db);
      final created = await backUp(a);
      await a.db.close();

      final b = await phone('b');
      await insertProduct(b.db.db, name: 'Only on B');
      final syncB = SyncRepository(b.db.db);
      await syncB.setDeviceName('Counter 2');
      await syncB.setNumberPrefix('B');
      final idB = (await syncB.identity())!;
      expect(idB.deviceId, isNot(idA.deviceId));

      final restored = await restoreOn(b, created);
      final db = restored.db;
      final sync = SyncRepository(db);

      // The data is A's, row for row: same uuids, same versions, and the
      // rows still say which device wrote them last.
      final rows = await syncRows(db);
      expectSameRows(rowsA, rows);
      expect(await db.query('products', where: "name = 'Only on B'"), isEmpty);
      expect(rows['products']!.every((r) => r['device_id'] == idA.deviceId),
          isTrue);

      // THE DEVICE IS B.
      final now = (await sync.identity())!;
      expect(now.deviceId, idB.deviceId);
      expect(now.deviceId, isNot(idA.deviceId));
      expect(now.deviceName, 'Counter 2');
      expect(now.numberPrefix, 'B');
      expect(now.createdAt, idB.createdAt);
      expect(await sync.changeCount(), 0);

      // What B writes from now on is B's, under B's prefix.
      final invoice = await insertInvoice(db, invoiceNo: 2);
      final row =
          (await db.query('invoices', where: 'id = ?', whereArgs: [invoice]))
              .single;
      expect(row['device_id'], idB.deviceId);
      expect(row['series_prefix'], 'B');
      await db.update('products', {'price_minor': 3000},
          where: 'name = ?', whereArgs: ['Tea']);
      final tea = (await db.query('products', where: "name = 'Tea'")).single;
      expect(tea['uuid'], rowsA['products']!.first['uuid']);
      expect(tea['row_version'], 3);
      expect(tea['device_id'], idB.deviceId);
      // The users came with the shop; their PINs work.
      final users = UserRepository(db);
      expect((await users.users()).map((u) => u.name), ['Tarek', 'Sami']);
      expect(await users.verifyPin(2, '5678'), isA<PinCorrect>());
      await restored.close();
    });

    test('of a backup made before 1.3.0 (schema 12): every row gets a uuid '
        'and belongs to the phone it is restored on', () async {
      final oldPath = p.join(root.path, 'old', 'souqi.db');
      await Directory(p.dirname(oldPath)).create(recursive: true);
      final old = await openAtVersion(oldPath, 12);
      final sugar = await insertProduct(old, name: 'Sugar', code: '101');
      final ahmad = await insertCustomer(old);
      final invoice = await insertInvoice(old, invoiceNo: 1);
      await insertInvoiceItem(old, invoiceId: invoice, productId: sugar);
      await old.insert('debt_transactions', {
        'customer_id': ahmad,
        'type': 'PAYMENT',
        'direction': -1,
        'amount_base_minor': 700,
        'payment_method': 'CASH',
        'receipt_no': 1,
        'created_at': 1000,
        'recorded_at': 1000,
      });
      final service = BackupService(
        factory: databaseFactoryFfi,
        keys: InMemoryKeyStore(),
        workDir: () async => Directory(p.join(root.path, 'old-work')),
      );
      final created = await service.create(
        old,
        key: await newBackupKey(password, iterations: iterations),
        appVersion: '1.2.0+6',
        outPath: p.join(root.path, 'out', 'old.souqi'),
      );
      await old.close();
      expect(created.manifest.schemaVersion, 12);

      final b = await phone('b');
      await SyncRepository(b.db.db).setDeviceName('Counter 2');
      final idB = (await SyncRepository(b.db.db).identity())!;
      final restored = await restoreOn(b, created);
      final db = restored.db;
      expect((await db.rawQuery('PRAGMA user_version')).first.values.first,
          AppDatabase.schemaVersion);

      final sync = SyncRepository(db);
      final now = (await sync.identity())!;
      expect(now.deviceId, idB.deviceId);
      expect(now.deviceName, 'Counter 2');
      // No row belongs to the device the migration invented for a moment.
      final uuids = <String>{};
      for (final MapEntry(key: table, value: rows)
          in (await syncRows(db)).entries) {
        for (final row in rows) {
          expect(SyncSchema.isUuid(row['uuid'] as String?), isTrue,
              reason: table);
          expect(uuids.add(row['uuid']! as String), isTrue, reason: table);
          expect(row['device_id'], idB.deviceId, reason: table);
          expect(row['row_version'], 1, reason: table);
        }
      }
      expect((await db.query('invoices')).single['series_no'], 1);
      expect((await db.query('debt_transactions')).single['series_no'], 1);
      expect(await sync.changeCount(), 0);
      expect(await db.query('roles'), hasLength(3));
      expect(await db.query('users'), isEmpty);
      // From here on it is a database like any other.
      await insertProduct(db, name: 'Tea');
      expect((await sync.changes()).single.seq, greaterThan(await sync.floor()));
      await restored.close();
    });
  });

  group('archive files and the removal', () {
    late TestShop shop;
    late ArchiveBench bench;

    setUp(() async {
      shop = await TestShop.open();
      await ArchiveYears.seed(shop);
      bench = await ArchiveBench.open();
    });

    tearDown(() async {
      await bench.close();
      await shop.close();
    });

    test('an archive file is nobody\'s device; its rows carry the uuids they '
        'had in the shop; and the removal leaves ONE record — the archive '
        'run — not a tombstone per invoice', () async {
      final db = shop.db;
      final sync = SyncRepository(db);
      final from = ArchiveYears.from.toUtc().millisecondsSinceEpoch;
      final to = ArchiveYears.to.toUtc().millisecondsSinceEpoch;
      final period = await db.query('invoices',
          where: 'created_at >= ? AND created_at < ?', whereArgs: [from, to]);
      expect(period, hasLength(ArchiveYears.invoices2025));
      final uuids = {for (final row in period) row['uuid']! as String};
      expect(uuids.every(SyncSchema.isUuid), isTrue);

      // ---- The file.
      final created = await bench.export(db);
      final extracted = await bench.service.inspect(created.path);
      final opened = await bench.service.open(extracted, ArchiveBench.password);
      await extracted.discard();
      final file = opened.database.db;
      expect(await file.query('local_state'), isEmpty);
      expect(await file.query('change_log'), isEmpty);
      expect(await SyncRepository(file).identity(), isNull);
      expect(
        {for (final row in await file.query('invoices')) row['uuid']},
        uuids,
      );
      for (final table in [
        'invoices',
        'invoice_items',
        'invoice_returns',
        'invoice_return_items',
      ]) {
        final rows = await file.query(table);
        expect(rows, isNotEmpty, reason: table);
        for (final row in rows) {
          expect(SyncSchema.isUuid(row['uuid'] as String?), isTrue,
              reason: table);
          expect(row['row_version'], isNotNull, reason: table);
        }
      }
      await opened.close();

      // ---- The removal.
      final ledgerBefore = await shop.ledgerRows();
      final codesBefore = await db.query('voucher_codes', orderBy: 'id');
      final tombstones = await shop.count('deleted_rows');
      final logBefore = (await sync.changes()).length;
      final run = await bench.archive(db, chunk: 2);
      expect(run.completedAt, isNotNull);
      expect(
        await db.query('invoices',
            where: 'created_at >= ? AND created_at < ?', whereArgs: [from, to]),
        isEmpty,
      );

      // No tombstone, for the invoices or for anything of theirs.
      expect(await shop.count('deleted_rows'), tombstones);
      // The log speaks of the run, its days and the audit line — of no
      // invoice, no line, no ledger entry, no card code.
      final lines = (await sync.changes()).skip(logBefore).toList();
      expect(lines, isNotEmpty);
      expect(
        {for (final e in lines) e.table},
        {'archive_runs', 'archived_days', 'audit_log'},
      );
      expect(lines.any((e) => uuids.contains(e.rowUuid)), isFalse);
      // The record of the period: a row with a uuid, its range, its file.
      final record =
          (await db.query('archive_runs', where: 'id = ?', whereArgs: [run.id]))
              .single;
      expect(SyncSchema.isUuid(record['uuid'] as String?), isTrue);
      expect(record['range_from'], from);
      expect(record['range_to'], to);
      // The ledger and the card codes: their links were cleared, and that
      // is all — not even a version moved.
      final ledgerAfter = await shop.ledgerRows();
      expect(ledgerAfter, hasLength(ledgerBefore.length));
      for (var i = 0; i < ledgerBefore.length; i++) {
        expect(ledgerAfter[i]['uuid'], ledgerBefore[i]['uuid']);
        expect(ledgerAfter[i]['row_version'], ledgerBefore[i]['row_version']);
        expect(ledgerAfter[i]['updated_at'], ledgerBefore[i]['updated_at']);
      }
      final codesAfter = await db.query('voucher_codes', orderBy: 'id');
      for (var i = 0; i < codesBefore.length; i++) {
        expect(codesAfter[i]['row_version'], codesBefore[i]['row_version']);
      }
      // The triggers are back at work.
      expect((await db.query('local_state')).single['paused'], 0);
      final id = await insertProduct(db, name: 'After');
      expect(
        SyncSchema.isUuid(
          (await db.query('products', where: 'id = ?', whereArgs: [id]))
              .single['uuid'] as String?,
        ),
        isTrue,
      );
    });

    test('between two chunks of a removal the triggers are at work again',
        () async {
      final db = shop.db;
      final repo = YearArchiveRepository(db);
      final created = await bench.export(db);
      final run = await repo.begin(
        from: ArchiveYears.from,
        to: ArchiveYears.to,
        label: '2025',
        fileName: created.name,
        exported: created.facts,
        now: ArchiveYears.now,
      );
      expect(await repo.removeChunk(run, baseDecimals: 0, limit: 2), 2);
      expect((await db.query('local_state')).single['paused'], 0);
      final logBefore = await SyncRepository(db).changeCount();
      await insertProduct(db, name: 'Sold meanwhile');
      expect(await SyncRepository(db).changeCount(), logBefore + 1);
      expect(await db.query('deleted_rows'), isEmpty);
    });

    test('deleting invoices in the archive screen: one tombstone and one '
        'line per invoice, none for its lines and returns', () async {
      final db = shop.db;
      final sync = SyncRepository(db);
      final archive = ArchiveRepository(db);
      final invoices = await shop.count('invoices');
      expect(await shop.count('invoice_items'), greaterThan(invoices));
      expect(await shop.count('invoice_returns'), greaterThan(0));
      final logBefore = (await sync.changes()).length;

      var deleted = 0;
      while (true) {
        final n = await archive.deleteMatchingChunk(const ArchiveFilter());
        if (n == 0) break;
        deleted += n;
      }
      expect(deleted, invoices);
      expect(await shop.count('invoice_items'), 0);
      expect(await shop.count('invoice_returns'), 0);
      final tombstones = await db.query('deleted_rows');
      expect(tombstones, hasLength(invoices));
      expect({for (final t in tombstones) t['table_name']}, {'invoices'});
      final lines = (await sync.changes()).skip(logBefore).toList();
      expect(lines.where((e) => e.op == 'D'), hasLength(invoices));
      expect(
        {for (final e in lines.where((e) => e.op == 'D')) e.table},
        {'invoices'},
      );
      // What pointed at an invoice was changed (its link cleared), and says
      // so.
      expect(
        {for (final e in lines.where((e) => e.op == 'U')) e.table},
        {'debt_transactions', 'voucher_codes'},
      );
    });
  });

  group('the demo', () {
    test('is a device of its own in a file of its own: its rows carry its '
        'own id, and nothing of it reaches the shop\'s database or its '
        'change log', () async {
      final real = (await phone('real')).db;
      await populate(real.db);
      final sync = SyncRepository(real.db);
      final identity = (await sync.identity())!;
      final rows = await syncRows(real.db);
      final log = await sync.changeCount();
      final lastSeq = (await sync.changes()).last.seq;

      final session = await openDemoSession(
        real: real,
        request: const DemoRequest(type: DemoShopType.cards, language: 'en'),
        factory: databaseFactoryFfi,
      );
      final demo = session.database.db;
      expect(session.database.path, isNot(real.path));
      final demoIdentity = (await SyncRepository(demo).identity())!;
      expect(demoIdentity.deviceId, isNot(identity.deviceId));
      expect(demoIdentity.deviceName, '');
      expect(demoIdentity.numberPrefix, '');

      // Every demo row has a uuid and is the demo device's — and no uuid of
      // the shop's is among them (but for none at all: both start from the
      // same empty database, each with uuids of its own).
      final realUuids = {
        for (final list in rows.values)
          for (final row in list) row['uuid'],
      };
      var demoRows = 0;
      for (final MapEntry(key: table, value: list)
          in (await syncRows(demo)).entries) {
        for (final row in list) {
          expect(SyncSchema.isUuid(row['uuid'] as String?), isTrue,
              reason: table);
          expect(row['device_id'], demoIdentity.deviceId, reason: table);
          expect(realUuids.contains(row['uuid']), isFalse, reason: table);
          demoRows++;
        }
      }
      expect(demoRows, greaterThan(5000));
      expect((await demo.query('local_state')).single['paused'], 0);
      // The year of made-up sales is not a year of changes.
      expect(await SyncRepository(demo).changeCount(), lessThan(1000));

      // A sale in the demo is written like any sale — into the demo.
      final invoice = await insertInvoice(demo, invoiceNo: 999999);
      expect(
        (await demo.query('invoices', where: 'id = ?', whereArgs: [invoice]))
            .single['device_id'],
        demoIdentity.deviceId,
      );

      // The shop: not a row, not a line, not a name changed.
      expect(await syncRows(real.db), rows);
      expect(await sync.changeCount(), log);
      expect((await sync.changes()).last.seq, lastSeq);
      final still = (await sync.identity())!;
      expect(still.deviceId, identity.deviceId);
      expect(still.deviceName, 'Counter 1');

      await closeDemoSession(session, factory: databaseFactoryFfi);
      expect(File(session.database.path).existsSync(), isFalse);
      await real.close();
    });
  });
}
