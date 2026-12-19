import 'dart:math';
import 'dart:typed_data';

import 'package:souqi/data/db/app_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A NEW DATABASE WITHOUT RUNNING THE MIGRATIONS EVERY TIME.
///
/// Every test starts from a database of its own. Until app 1.4.6 each of
/// them was made by all the migrations, one statement after the other — up
/// to a second each, thousands of times a run: about a third of the suite's
/// hours. Now the migrations make ONE database per test file, its finished
/// schema and its first rows are read, and every further new database is
/// written from them in one go.
///
/// It is the same database: the same objects in the same order with the
/// same SQL, the same rows — and what is NEW in every new database is new
/// here too: the rows' random ids, the device's own id, the stamps that say
/// "now". quick_database_test.dart compares it with one made by the
/// migrations. A test ABOUT the migrations uses `databaseFactoryFfi`.
///
/// Opening a file that exists is the ordinary opening (upgrades included).
final DatabaseFactory quickDatabaseFactory = _QuickFactory(databaseFactoryFfi);

class _QuickFactory implements DatabaseFactory {
  _QuickFactory(this._factory);

  final DatabaseFactory _factory;

  /// Made once, also when two tests of a file ask at the same time.
  Future<_Template>? _template;

  @override
  Future<Database> openDatabase(
    String path, {
    OpenDatabaseOptions? options,
  }) async {
    if (options == null ||
        options.onCreate == null ||
        options.version != AppDatabase.schemaVersion) {
      return _factory.openDatabase(path, options: options);
    }
    return _factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: options.version,
        onConfigure: (db) async {
          await options.onConfigure?.call(db);
          // Every commit of a database FILE waits until the disk has it —
          // against a power cut, which no test makes. (An app that is
          // killed loses nothing without it: Windows has the bytes.) A
          // test about the journal itself turns it on again.
          if (options.readOnly != true) {
            await db.execute('PRAGMA synchronous = OFF');
          }
        },
        onCreate: (db, version) async {
          final template = await (_template ??= _Template.make());
          await template.writeInto(db);
        },
        onUpgrade: options.onUpgrade,
        onDowngrade: options.onDowngrade,
        onOpen: options.onOpen,
        readOnly: options.readOnly,
        singleInstance: options.singleInstance,
      ),
    );
  }

  @override
  Future<bool> databaseExists(String path) => _factory.databaseExists(path);

  @override
  Future<void> deleteDatabase(String path) => _factory.deleteDatabase(path);

  @override
  Future<String> getDatabasesPath() => _factory.getDatabasesPath();

  @override
  Future<void> setDatabasesPath(String path) =>
      _factory.setDatabasesPath(path);

  @override
  Future<Uint8List> readDatabaseBytes(String path) =>
      _factory.readDatabaseBytes(path);

  @override
  Future<void> writeDatabaseBytes(String path, Uint8List bytes) =>
      _factory.writeDatabaseBytes(path, bytes);
}

class _Template {
  _Template._(this._tables, this._rest, this._rows, this._from, this._to);

  /// `CREATE TABLE …`, then everything else (indexes, triggers, views), each
  /// in the order the migrations made them.
  final List<String> _tables;
  final List<String> _rest;

  /// Table → its first rows, in the order of their row ids.
  final Map<String, List<Map<String, Object?>>> _rows;

  /// When it was made (epoch ms): a stamp in between means "now".
  final int _from;
  final int _to;

  static int _ms() => DateTime.now().toUtc().millisecondsSinceEpoch;

  static Future<_Template> make() async {
    final from = _ms();
    // (A database of its own, whatever `:memory:` another one holds open.)
    final db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: AppDatabase.schemaVersion,
        singleInstance: false,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) async {
          for (final migration in AppDatabase.migrations) {
            await migration.apply(db);
          }
        },
      ),
    );
    try {
      final master = await db.rawQuery(
        'SELECT type, name, sql FROM sqlite_master '
        'WHERE sql IS NOT NULL ORDER BY rowid',
      );
      final tables = [
        for (final row in master)
          if (row['type'] == 'table' &&
              !(row['name']! as String).startsWith('sqlite_'))
            row,
      ];
      return _Template._(
        [for (final row in tables) row['sql']! as String],
        [
          for (final row in master)
            if (row['type'] != 'table') row['sql']! as String,
        ],
        {
          for (final name in [
            for (final row in tables) row['name']! as String,
            'sqlite_sequence',
          ])
            name: [...await db.rawQuery('SELECT * FROM "$name"')],
        },
        from,
        _ms(),
      );
    } finally {
      await db.close();
    }
  }

  static final Random _random = Random.secure();

  /// A device's own id, as `MigrationV13` makes one (a version 4 UUID).
  static String _deviceId() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')]
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }

  Future<void> writeInto(Database db) async {
    final now = _ms();
    Object? fresh(String table, String column, Object? value) {
      if (column == 'uuid' && value is Uint8List && value.length == 16) {
        // The time it was made stays in front: such ids grow.
        return Uint8List.fromList([
          ...value.take(6),
          for (var i = 6; i < 16; i++) _random.nextInt(256),
        ]);
      }
      if (table == 'local_state' && column == 'device_id') return _deviceId();
      if (value is int && value >= _from && value <= _to) return now;
      return value;
    }

    final batch = db.batch()
      // (Rows may name one another; checked when all are there.)
      ..execute('PRAGMA defer_foreign_keys = ON');
    _tables.forEach(batch.execute);
    for (final MapEntry(key: table, value: rows) in _rows.entries) {
      if (table == 'sqlite_sequence') batch.execute('DELETE FROM "$table"');
      for (final row in rows) {
        batch.insert(table, {
          for (final MapEntry(key: column, :value) in row.entries)
            column: fresh(table, column, value),
        });
      }
    }
    // The triggers last: they must not log the first rows as changes.
    _rest.forEach(batch.execute);
    await batch.commit(noResult: true);
  }
}
