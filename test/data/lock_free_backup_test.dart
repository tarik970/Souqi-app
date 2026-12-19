import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/core/backup/backup_crypto.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/backup/backup_service.dart';
import 'package:souqi/data/backup/database_snapshot.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/database_health.dart';
import 'package:souqi/data/dev/invoice_seeder.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';
import 'quick_database.dart';

/// THE AUTOMATIC BACKUP NEVER MAKES A SALE WAIT: not one statement of it
/// goes to the shop's own database. It copies the file, and everything that
/// takes time is done on that copy.
void main() {
  setUpAll(sqfliteFfiInit);

  late Directory root;
  late String path;
  late AppDatabase shop;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('souqi-lockfree-');
    path = p.join(root.path, 'databases', AppDatabase.fileName);
    await File(path).parent.create(recursive: true);
    shop = await AppDatabase.open(factory: quickDatabaseFactory, path: path);
    // As on a phone: what "is the file still?" looks at — the head of the
    // journal — is written differently when a commit does not wait for the
    // disk (the quick factory's way).
    await shop.db.execute('PRAGMA synchronous = FULL');
    await shop.db.update(
      'currencies',
      {'rate_num': 13000, 'rate_den': 1, 'rate_updated_at': 1},
      where: 'code = ?',
      whereArgs: ['USD'],
    );
    await insertProduct(shop.db, name: 'Sugar');
    await insertCustomer(shop.db, name: 'Ahmad');
    await seedTestInvoices(shop.db, count: 120);
    // A row deleted since: its number must not be handed out again.
    final gone = await insertCustomer(shop.db, name: 'Gone');
    await shop.db.delete('customers', where: 'id = ?', whereArgs: [gone]);
  });

  tearDown(() async {
    await shop.close();
    try {
      await root.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle for a moment.
    }
  });

  BackupService service({SqlRunner? runSql, int tries = 60}) => BackupService(
        factory: databaseFactoryFfi,
        keys: InMemoryKeyStore(),
        workDir: () async => Directory(p.join(root.path, 'work')),
        lockFree: true,
        runSql: runSql,
        stillTries: tries,
        stillPause: const Duration(milliseconds: 5),
      );

  /// Everything in the file at [file]: its schema and every row.
  Future<Map<String, Object?>> contentOf(String file) async {
    final db = await databaseFactoryFfi.openDatabase(
      file,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    try {
      final schema = await db.rawQuery(
        'SELECT type, name, sql FROM sqlite_master ORDER BY type, name',
      );
      return {
        'version': await db.rawQuery('PRAGMA user_version'),
        'schema': schema,
        'sequence':
            await db.rawQuery('SELECT * FROM sqlite_sequence ORDER BY name'),
        for (final row in schema)
          if (row['type'] == 'table' &&
              !(row['name']! as String).startsWith('sqlite_'))
            row['name']! as String: [
              for (final line in await db.rawQuery(
                'SELECT * FROM "${row['name']}"',
              ))
                line.toString(),
            ]..sort(),
      };
    } finally {
      await db.close();
    }
  }

  test('a snapshot of a still copy is the snapshot of the database itself, '
      'row for row', () async {
    final live = p.join(root.path, 'live.db');
    final still = p.join(root.path, 'still.db');
    final apart = p.join(root.path, 'apart.db');
    final a =
        await snapshotDatabase(shop.db, live, factory: databaseFactoryFfi);
    expect(await copyWhileStill(path, still), isTrue);
    final b = await snapshotStillCopy(
      still,
      apart,
      run: sqlRunnerOf(databaseFactoryFfi),
    );
    expect(b.schemaVersion, a.schemaVersion);
    expect(b.counts, a.counts);
    expect(a.counts.invoices, 120);
    expect(b.logoBase64, a.logoBase64);
    expect(await contentOf(apart), await contentOf(live));
  });

  test('no statement goes to the shop\'s database, and sales are saved while '
      'every one of them runs', () async {
    final run = sqlRunnerOf(databaseFactoryFfi);
    final files = <String>[];
    var sales = 0;
    var no = 1000;
    final made = await service(
      runSql: (file, steps) async {
        files.add(file);
        // The sale goes through although the work on the copy has begun and
        // has not ended.
        final work = run(file, steps);
        await insertInvoice(shop.db, invoiceNo: no++);
        sales++;
        return work;
      },
    ).create(
      shop.db,
      key: await newBackupKey('nightly-1', iterations: 1000),
      appVersion: '1.4.6+14',
      outPath: p.join(root.path, 'out.souqi'),
    );
    expect(sales, greaterThanOrEqualTo(4));
    for (final file in files) {
      expect(p.equals(file, path), isFalse, reason: file);
      expect(p.isWithin(p.join(root.path, 'work'), file), isTrue, reason: file);
    }
    // The shop of the moment of the copy, whole.
    expect(made.manifest.counts.invoices, 120);
    expect(
      (await shop.db.rawQuery('SELECT COUNT(*) AS n FROM invoices'))
          .single['n'],
      120 + sales,
    );
    // It opens again: the checksums and the signature were made right.
    final opened = await service().inspect(made.path);
    await service().unlock(opened, 'nightly-1');
    await opened.discard();
    // The copy, as large as the shop, is gone.
    expect(Directory(p.join(root.path, 'work')).listSync(), isEmpty);
  });

  test('a sale that is being saved, and not yet in the file, does not stop '
      'it: the backup is the shop before that sale', () async {
    await shop.db.execute('BEGIN IMMEDIATE');
    await insertInvoice(shop.db, invoiceNo: 2000);
    final made = await service(tries: 1).create(
      shop.db,
      key: await newBackupKey('nightly-1', iterations: 1000),
      appVersion: '1.4.6+14',
      outPath: p.join(root.path, 'out.souqi'),
    );
    expect(made.manifest.counts.invoices, 120);
    await shop.db.execute('COMMIT');
  });

  test('no still moment: no backup this time — the shop\'s database is not '
      'read in its place', () async {
    // What lies beside the file while pages are written into it.
    final journal = File('$path-journal');
    await journal.writeAsBytes(
      [0xd9, 0xd5, 0x05, 0xf9, 0x20, 0xa1, 0x63, 0xd7, 0, 0, 0, 0],
      flush: true,
    );
    await expectLater(
      service(
        tries: 3,
        runSql: (_, _) async => fail('nothing to read'),
      ).create(
        shop.db,
        key: await newBackupKey('nightly-1', iterations: 1000),
        appVersion: '1.4.6+14',
        outPath: p.join(root.path, 'out.souqi'),
      ),
      throwsA(isA<NoStillCopyException>()),
    );
    await journal.delete();
    expect(File(p.join(root.path, 'out.souqi')).existsSync(), isFalse);
  });
}
