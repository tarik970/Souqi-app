import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../core/backup/archive_file.dart';
import '../../core/backup/backup_crypto.dart';
import '../../core/backup/backup_file.dart';
import '../../core/constants/settings_keys.dart';
import '../db/app_database.dart';
import '../repositories/sync_repository.dart';
import '../repositories/year_archive_repository.dart';
import 'backup_service.dart';

/// An archive file just written.
class CreatedArchiveFile {
  const CreatedArchiveFile({
    required this.path,
    required this.manifest,
    required this.facts,
  });

  final String path;
  final ArchiveManifest manifest;

  /// What the file holds, counted inside the transaction that copied it.
  final ArchiveRangeFacts facts;

  String get name => p.basename(path);
}

/// An archive file opened with its password: its database, decrypted into a
/// folder of the app's own and open READ-ONLY in spirit — nothing in the app
/// writes to it, and [close] deletes it.
class OpenedArchiveFile {
  OpenedArchiveFile({
    required this.database,
    required this.manifest,
    required this.dir,
  });

  final AppDatabase database;
  final ArchiveManifest manifest;
  final Directory dir;
  bool _closed = false;

  /// Closes the database and deletes the decrypted copy.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await database.close();
    } on Object {
      // Closed already.
    }
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } on FileSystemException {
      // The app's own temporary folder: swept at the next start.
    }
  }
}

/// The archive file does not hold what was exported — it is not trusted,
/// and nothing is removed because of it.
class ArchiveVerifyFailedException implements Exception {
  const ArchiveVerifyFailedException(this.detail);

  final String detail;

  @override
  String toString() => 'ArchiveVerifyFailedException($detail)';
}

/// "souqi-archive-2025.souqi-archive", or with the two dates of a period
/// that is no calendar year.
String archiveFileName(DateTime from, DateTime to) {
  String two(int v) => v.toString().padLeft(2, '0');
  String day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}${two(d.month)}${two(d.day)}';
  final f = from.toLocal();
  final t = to.toLocal();
  final wholeYear = f == DateTime(f.year) && t == DateTime(f.year + 1);
  final period = wholeYear
      ? f.year.toString().padLeft(4, '0')
      // The last day IN the period.
      : '${day(f)}-${day(t.subtract(const Duration(days: 1)))}';
  return 'souqi-archive-$period.$archiveFileExtension';
}

/// Writing, checking and opening `.souqi-archive` files (app 1.2.0). No
/// Flutter and no platform: the same code runs in the app and in the tests.
///
/// The database inside is THE APP'S OWN SCHEMA — every table, with only the
/// invoices, their lines, the returns and their lines filled in (and the
/// currencies, without which their amounts cannot be read). So the reader is
/// the app's own code, and an archive made by an older version is brought up
/// to date by the same migrations as the shop's database when it is opened.
///
/// An archived invoice keeps every SNAPSHOT it carries (the customer's name
/// and phone, each product's name) and loses its links to rows that stay in
/// the shop's database (the customer, the account, the products): opened
/// years later, or on another phone, "customer 12" would be somebody else.
class YearArchiveService {
  YearArchiveService({
    required this.factory,
    required this.workDir,
    this.clock = DateTime.now,
  });

  final DatabaseFactory factory;

  /// A folder of the app's own for the temporary files.
  final Future<Directory> Function() workDir;
  final DateTime Function() clock;

  /// The tables an archive takes out of the shop's database, parents first.
  static const List<String> tables = [
    'invoices',
    'invoice_items',
    'invoice_returns',
    'invoice_return_items',
  ];

  Future<Directory> _fresh(String what) async {
    final base = await workDir();
    final dir = Directory(p.join(
      base.path,
      '$what-${clock().microsecondsSinceEpoch}',
    ));
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
    return dir;
  }

  static Future<void> _delete(Directory dir) async {
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } on FileSystemException {
      // The app's own temporary folder.
    }
  }

  // ---- Export ------------------------------------------------------------

  /// Writes the archive of the invoices made from [from] (inclusive) to [to]
  /// (exclusive) — with all their returns — to [outPath], sealed with [key].
  ///
  /// [db] is only read: nothing is removed here.
  Future<CreatedArchiveFile> export(
    Database db, {
    required DateTime from,
    required DateTime to,
    required String label,
    required BackupKey key,
    required String appVersion,
    required String outPath,
  }) async {
    final work = await _fresh('export');
    try {
      final dbFile = File(p.join(work.path, 'archive.db'));
      // 1. An empty database with the app's whole schema.
      final empty = await AppDatabase.open(
        factory: factory,
        path: dbFile.path,
        ownConnection: true,
      );
      // An archive file is nobody's live database: without a device row its
      // sync triggers stand still, and the rows are copied in as they are —
      // uuid, device and version included.
      await SyncRepository.detach(empty.db);
      await empty.close();

      // 2. The rows, in one transaction on the live connection.
      final copied = await _copy(db, dbFile.path, from: from, to: to);

      // 3. Sealed, described, zipped.
      final sealed = File(p.join(work.path, ArchiveFileEntry.payload));
      final payload =
          await sealArchivePayload(plain: dbFile, sealed: sealed, key: key);
      final manifest = ArchiveManifest(
        appVersion: appVersion,
        schemaVersion: AppDatabase.schemaVersion,
        createdAt: clock().toUtc(),
        rangeFrom: from.toUtc(),
        rangeTo: to.toUtc(),
        label: label,
        counts: ArchiveFileCounts(
          invoices: copied.facts.invoices,
          items: copied.facts.items,
          returns: copied.facts.returns,
          returnItems: copied.facts.returnItems,
        ),
        totalBaseMinor: copied.facts.totalBaseMinor,
        returnsBaseMinor: copied.facts.returnsBaseMinor,
        baseCurrencyCode: copied.baseCurrencyCode,
        baseDecimals: copied.baseDecimals,
        shopName: copied.shopName,
        payload: payload,
        kdf: BackupKdf(iterations: key.iterations, salt: key.salt),
      );
      final bytes = manifest.toBytes();
      await writeArchiveZip(
        outPath,
        manifest: bytes,
        signature: key.sign(bytes),
        payload: sealed,
      );
      return CreatedArchiveFile(
        path: outPath,
        manifest: manifest,
        facts: copied.facts,
      );
    } finally {
      await _delete(work);
    }
  }

  Future<
      ({
        ArchiveRangeFacts facts,
        String baseCurrencyCode,
        int baseDecimals,
        String shopName,
      })> _copy(
    Database source,
    String targetPath, {
    required DateTime from,
    required DateTime to,
  }) async {
    final range = [
      from.toUtc().millisecondsSinceEpoch,
      to.toUtc().millisecondsSinceEpoch,
    ];
    const inRange = 'SELECT id FROM main.invoices '
        'WHERE created_at >= ? AND created_at < ?';
    const where = {
      'invoices': 'created_at >= ? AND created_at < ?',
      'invoice_items': 'invoice_id IN ($inRange)',
      'invoice_returns': 'invoice_id IN ($inRange)',
      'invoice_return_items': 'return_id IN (SELECT r.id '
          'FROM main.invoice_returns r WHERE r.invoice_id IN ($inRange))',
    };

    await source.execute('ATTACH DATABASE ? AS arch', [targetPath]);
    try {
      return await source.transaction((txn) async {
        // Table by table; the foreign keys are checked once, at the end.
        await txn.execute('PRAGMA defer_foreign_keys = ON');
        Future<List<String>> columnsOf(String table) async => [
              for (final c
                  in await txn.rawQuery('PRAGMA main.table_info("$table")'))
                c['name'] as String,
            ];

        for (final table in tables) {
          // A link to a row that stays in the shop's database (the customer,
          // the account, a product) is not taken along: the snapshots on the
          // invoice say everything, as they do once that row is deleted.
          final outside = {
            for (final key in await txn
                .rawQuery('PRAGMA main.foreign_key_list("$table")'))
              if (!tables.contains(key['table'])) key['from'] as String,
          };
          final columns = await columnsOf(table);
          final names = columns.map((c) => '"$c"').join(', ');
          final values = columns
              .map((c) => outside.contains(c) ? 'NULL' : '"$c"')
              .join(', ');
          await txn.execute(
            'INSERT INTO arch."$table" ($names) '
            'SELECT $values FROM main."$table" WHERE ${where[table]}',
            range,
          );
        }

        // The currencies: an amount is an integer of minor units, and only
        // its currency's decimal places say what it means.
        final currencyColumns =
            (await columnsOf('currencies')).map((c) => '"$c"').join(', ');
        await txn.execute('DELETE FROM arch.currencies');
        await txn.execute(
          'INSERT INTO arch.currencies ($currencyColumns) '
          'SELECT $currencyColumns FROM main.currencies',
        );
        Future<int> one(String sql) async =>
            ((await txn.rawQuery(sql)).first.values.first as int?) ?? 0;
        // A setting never changed has no row: its default is its value.
        Future<String> setting(String key) async {
          final rows = await txn.rawQuery(
            'SELECT value FROM main.settings WHERE key = ?',
            [key],
          );
          final stored = rows.isEmpty ? null : rows.first['value'] as String?;
          return stored ?? SettingsKeys.defaults[key] ?? '';
        }

        final baseCode = await setting(SettingsKeys.baseCurrencyCode);
        // Written out, default or not: the archive is read by itself.
        await txn.execute(
          'INSERT OR REPLACE INTO arch.settings (key, value, updated_at) '
          'VALUES (?, ?, ?)',
          [
            SettingsKeys.baseCurrencyCode,
            baseCode,
            clock().toUtc().millisecondsSinceEpoch,
          ],
        );
        final base = await txn.rawQuery(
          'SELECT decimal_places FROM main.currencies WHERE code = ?',
          [baseCode],
        );
        return (
          facts: ArchiveRangeFacts(
            invoices: await one('SELECT COUNT(*) FROM arch.invoices'),
            voided: await one('SELECT COUNT(*) FROM arch.invoices '
                'WHERE voided_at IS NOT NULL'),
            items: await one('SELECT COUNT(*) FROM arch.invoice_items'),
            returns: await one('SELECT COUNT(*) FROM arch.invoice_returns'),
            returnItems:
                await one('SELECT COUNT(*) FROM arch.invoice_return_items'),
            totalBaseMinor: await one(
                'SELECT COALESCE(SUM(total_base_minor), 0) '
                'FROM arch.invoices WHERE voided_at IS NULL'),
            returnsBaseMinor: await one(
                'SELECT COALESCE(SUM(refund_base_minor), 0) '
                'FROM arch.invoice_returns'),
          ),
          baseCurrencyCode: baseCode,
          baseDecimals:
              base.isEmpty ? 0 : (base.first['decimal_places'] as int? ?? 0),
          shopName: await setting(SettingsKeys.shopName),
        );
      });
    } finally {
      await source.execute('DETACH DATABASE arch');
    }
  }

  // ---- Open --------------------------------------------------------------

  /// Takes the file apart and checks it against its manifest. A file from a
  /// NEWER version of the app is refused here ([NewerArchiveFileException]),
  /// before the password is asked; anything that is not a sound archive
  /// throws [CorruptArchiveFileException].
  Future<ExtractedArchiveFile> inspect(String path) async {
    final extracted = await extractArchiveFile(path, await _fresh('open'));
    final manifest = extracted.manifest;
    if (manifest.schemaVersion > AppDatabase.schemaVersion) {
      await extracted.discard();
      throw NewerArchiveFileException(appVersion: manifest.appVersion);
    }
    final iterations = manifest.kdf.iterations;
    if (iterations < backupKdfMinIterations ||
        iterations > backupKdfMaxIterations ||
        manifest.kdf.salt.length < 8) {
      await extracted.discard();
      throw const CorruptArchiveFileException('kdf parameters');
    }
    return extracted;
  }

  /// Opens [extracted] with [password]. A wrong password throws
  /// [WrongBackupPasswordException] and changes nothing — try again with the
  /// same [extracted]. A file altered after it was made fails the signature
  /// or a chunk's seal ([CorruptArchiveFileException]).
  Future<OpenedArchiveFile> open(
    ExtractedArchiveFile extracted,
    String password,
  ) async {
    final manifest = extracted.manifest;
    final key = await deriveBackupKey(
      password,
      salt: manifest.kdf.salt,
      iterations: manifest.kdf.iterations,
    );
    return openWithKey(extracted, key);
  }

  /// [open], with the key already derived.
  Future<OpenedArchiveFile> openWithKey(
    ExtractedArchiveFile extracted,
    BackupKey key,
  ) async {
    final manifest = extracted.manifest;
    final dir = await _fresh('view');
    try {
      final dbFile = File(p.join(dir.path, 'archive.db'));
      await openArchivePayload(
        sealed: extracted.payload,
        plain: dbFile,
        key: key,
        info: manifest.payload,
      );
      if (!key.verify(extracted.manifestBytes, extracted.signature)) {
        throw const CorruptArchiveFileException('signature');
      }
      final int version;
      try {
        version = await AppDatabase.fileVersion(dbFile.path, factory: factory);
      } on Object {
        throw const CorruptArchiveFileException('not a database');
      }
      if (version > AppDatabase.schemaVersion) {
        throw NewerArchiveFileException(appVersion: manifest.appVersion);
      }
      if (version < 1 || version != manifest.schemaVersion) {
        throw CorruptArchiveFileException('schema version $version');
      }
      // Opened as the app's database: an archive made by an older version
      // is migrated — this copy only, the file itself is never rewritten.
      final AppDatabase database;
      try {
        database = await AppDatabase.open(
          factory: factory,
          path: dbFile.path,
          ownConnection: true,
        );
      } on NewerDatabaseException {
        throw NewerArchiveFileException(appVersion: manifest.appVersion);
      }
      return OpenedArchiveFile(
        database: database,
        manifest: manifest,
        dir: dir,
      );
    } on Object {
      await _delete(dir);
      rethrow;
    }
  }

  /// What the opened archive holds, counted from its tables.
  static Future<ArchiveRangeFacts> factsOf(OpenedArchiveFile opened) =>
      YearArchiveRepository(opened.database.db).facts(
        opened.manifest.rangeFrom,
        opened.manifest.rangeTo,
      );

  // ---- Verify ------------------------------------------------------------

  /// READS THE WRITTEN FILE BACK before anything is removed because of it:
  /// taken apart, opened with [key], its database checked (integrity) and
  /// its content counted — it must hold exactly what [created] says was
  /// exported, and nothing outside the period. Throws
  /// [ArchiveVerifyFailedException] (or what opening throws) otherwise.
  Future<void> verify(
    CreatedArchiveFile created, {
    required BackupKey key,
  }) async {
    final extracted = await inspect(created.path);
    try {
      final manifest = extracted.manifest;
      final wanted = created.manifest;
      if (manifest.payload.plainSha256 != wanted.payload.plainSha256 ||
          manifest.counts != wanted.counts) {
        throw const ArchiveVerifyFailedException('manifest');
      }
      final opened = await openWithKey(extracted, key);
      try {
        final db = opened.database.db;
        final integrity = await db.rawQuery('PRAGMA integrity_check');
        if (integrity.length != 1 || integrity.first.values.first != 'ok') {
          throw const ArchiveVerifyFailedException('integrity');
        }
        final facts = await factsOf(opened);
        if (facts != created.facts) {
          throw ArchiveVerifyFailedException('content $facts');
        }
        Future<int> count(String table) async =>
            Sqflite.firstIntValue(
              await db.rawQuery('SELECT COUNT(*) FROM "$table"'),
            ) ??
            0;
        if (await count('invoices') != facts.invoices ||
            await count('invoice_items') != facts.items ||
            await count('invoice_returns') != facts.returns ||
            await count('invoice_return_items') != facts.returnItems) {
          throw const ArchiveVerifyFailedException('rows outside the period');
        }
      } finally {
        await opened.close();
      }
    } finally {
      await extracted.discard();
    }
  }

  /// Removes what earlier runs left in the temporary folder — a decrypted
  /// archive must not outlive the session that opened it. With the default
  /// [olderThan], everything.
  Future<void> sweep({Duration olderThan = Duration.zero}) async {
    try {
      final base = await workDir();
      if (!await base.exists()) return;
      final cutoff = clock().subtract(olderThan);
      await for (final entity in base.list()) {
        if (entity is! Directory) continue;
        if (olderThan > Duration.zero &&
            (await entity.stat()).modified.isAfter(cutoff)) {
          continue;
        }
        await _delete(entity);
      }
    } on FileSystemException {
      // Next time.
    }
  }
}
