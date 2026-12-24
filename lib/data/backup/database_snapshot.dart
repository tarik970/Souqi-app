import 'dart:io';

import 'package:sqflite/sqflite.dart';

import '../../core/backup/backup_file.dart';
import '../../core/constants/settings_keys.dart';

/// THE TABLES A SNAPSHOT LEAVES EMPTY (schema version 13): they belong to
/// the DEVICE, not to the shop's data.
/// - `local_state`: the device's identity. A backup restored on another
///   phone must not make that phone a clone of the first — and a file
///   without this row is not a live database: its sync triggers stand still
///   (see `SyncSchema`), which is also what lets the rows be copied as they
///   are.
/// - `change_log`: this device's own sequence of changes.
/// - `sync_state`, `sync_peers` (schema version 14): what this device knows
///   about the other devices of its shop — its cursors, the Hub's address,
///   the devices that may connect. A restored backup is a shop of one
///   device again.
/// - `stock_levels`, `stock_costs` (schema version 15): what this device's
///   stock movements add up to — worked out again where the file becomes a
///   device's database (`StockLevels.rebuild`).
const List<String> snapshotLocalTables = [
  'local_state',
  'change_log',
  'sync_state',
  'sync_peers',
  'stock_levels',
  'stock_costs',
];

/// What the snapshot read, inside the same transaction as the copy.
class SnapshotInfo {
  const SnapshotInfo({
    required this.schemaVersion,
    required this.counts,
    required this.logoBase64,
  });

  final int schemaVersion;
  final BackupCounts counts;

  /// The shop logo as stored in the settings ('' = none).
  final String logoBase64;
}

/// One statement of a [SqlRunner]'s work; [read]: its rows are wanted.
typedef SqlStep = ({String sql, List<Object?> args, bool read});

/// Opens the database FILE at [path] for itself alone, runs [steps] on it
/// one after another and closes it. Answers the rows of every step that
/// reads, in order; the first statement that fails ends it with its error.
typedef SqlRunner = Future<List<List<Map<String, Object?>>>> Function(
  String path,
  List<SqlStep> steps,
);

SqlStep _do(String sql, [List<Object?> args = const []]) =>
    (sql: sql, args: args, read: false);

SqlStep _ask(String sql, [List<Object?> args = const []]) =>
    (sql: sql, args: args, read: true);

/// A [SqlRunner] through sqflite — for the tests. On a phone the steps run
/// on a thread of their own (`MethodChannelReportPlatform.runSql`).
SqlRunner sqlRunnerOf(DatabaseFactory factory) => (path, steps) async {
      final db = await factory.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        final answers = <List<Map<String, Object?>>>[];
        for (final step in steps) {
          if (step.read) {
            answers.add(await db.rawQuery(step.sql, step.args));
          } else {
            await db.execute(step.sql, step.args);
          }
        }
        return answers;
      } finally {
        await db.close();
      }
    };

/// The schema as it is copied: tables first, then indexes, then triggers.
const String _schemaSql = "SELECT type, name, sql FROM sqlite_master "
    "WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite_%' "
    // Android's own table (the locale): Android makes it again on open.
    "AND name != 'android_metadata' "
    "ORDER BY CASE type WHEN 'table' THEN 0 WHEN 'index' THEN 1 ELSE 2 END, "
    "rowid";

/// WHAT FILLS THE SNAPSHOT, once it is attached as `snap`: every table but
/// [snapshotLocalTables], the AUTOINCREMENT counters, and the settings of
/// the device taken out again. [columns] = the columns of each table.
List<SqlStep> _copySteps(
  Map<String, List<String>> columns, {
  required bool hasSequence,
  SnapshotFilter? filter,
}) {
  final marks =
      List.filled(SettingsKeys.deviceBoundKeys.length, '?').join(', ');
  return [
    for (final MapEntry(key: table, value: names) in columns.entries)
      if (!snapshotLocalTables.contains(table) &&
          filter?.where(table) != '0')
        _do(_copySql(
          table,
          filter == null
              ? names
              : [
                  for (final name in names)
                    if (!filter.without(table).contains(name)) name,
                ],
          filter?.where(table),
        )),
    // AUTOINCREMENT counters: an id handed out before (and deleted since)
    // must never be handed out again after a restore.
    if (hasSequence) ...[
      _do('DELETE FROM snap.sqlite_sequence'),
      _do('INSERT INTO snap.sqlite_sequence (name, seq) '
          'SELECT name, seq FROM main.sqlite_sequence'),
    ],
    // The license stays on the phone it was issued for.
    if (columns.containsKey('settings'))
      _do(
        'DELETE FROM snap.settings WHERE key IN ($marks)',
        SettingsKeys.deviceBoundKeys,
      ),
  ];
}

String _copySql(String table, List<String> names, String? where) =>
    'INSERT INTO snap."$table" (${_quoted(names)}) '
    'SELECT ${_quoted(names)} FROM main."$table" t'
    '${where == null ? '' : ' WHERE $where'}';

/// WHAT A SNAPSHOT LEAVES OUT for whoever it is made for (app 2.0.7, the
/// field copy): it is never written into the file — a row taken out of a
/// file afterwards can still be read in it.
typedef SnapshotFilter = ({
  /// The columns of a table that keep their empty value.
  Set<String> Function(String table) without,

  /// The rows of a table that are copied: SQL over the alias `t`; null =
  /// all, `'0'` = none.
  String? Function(String table) where,
});

String _quoted(List<String> names) =>
    [for (final name in names) '"$name"'].join(', ');

/// The tables a backup's manifest counts.
const List<String> _countedTables = [
  'invoices',
  'customers',
  'products',
  'voucher_codes',
  'debt_transactions',
];

/// What the manifest says about the filled snapshot: one answer per
/// question of [_infoSteps].
List<SqlStep> _infoSteps(Iterable<String> tables) => [
      for (final table in _countedTables)
        tables.contains(table)
            ? _ask('SELECT COUNT(*) AS n FROM snap."$table"')
            : _ask('SELECT 0 AS n'),
      tables.contains('settings')
          ? _ask(
              'SELECT value FROM snap.settings WHERE key = ?',
              [SettingsKeys.shopLogoBase64],
            )
          : _ask('SELECT NULL AS value WHERE 0'),
    ];

SnapshotInfo _infoOf(int version, List<List<Map<String, Object?>>> answers) {
  int count(String table) =>
      answers[_countedTables.indexOf(table)].first['n'] as int;
  final logo = answers[_countedTables.length];
  return SnapshotInfo(
    schemaVersion: version,
    counts: BackupCounts(
      invoices: count('invoices'),
      customers: count('customers'),
      products: count('products'),
      codes: count('voucher_codes'),
      debtEntries: count('debt_transactions'),
    ),
    logoBase64: logo.isEmpty ? '' : (logo.first['value'] as String? ?? ''),
  );
}

/// THE SAME SNAPSHOT AS [snapshotDatabase], OF A COPY NOBODY ELSE USES
/// (`copyWhileStill`) — every statement through [run], which on a phone has
/// a thread of its own. sqflite runs all databases of the app on one
/// thread: a statement that copies the invoices there makes a sale wait
/// until it is done, whichever file it reads.
Future<SnapshotInfo> snapshotStillCopy(
  String copyPath,
  String targetPath, {
  required SqlRunner run,
}) async {
  await _makeRoom(targetPath);
  final [versions, schema, sequence] = await run(copyPath, [
    _ask('PRAGMA user_version'),
    _ask(_schemaSql),
    _ask("SELECT 1 AS n FROM sqlite_master WHERE name = 'sqlite_sequence'"),
  ]);
  final version = versions.first.values.first as int? ?? 0;
  final tables = [
    for (final row in schema)
      if (row['type'] == 'table') row['name'] as String,
  ];
  final described = await run(copyPath, [
    for (final table in tables) _ask('PRAGMA table_info("$table")'),
  ]);
  await run(targetPath, [
    _do('BEGIN'),
    for (final row in schema) _do(row['sql'] as String),
    _do('COMMIT'),
    _do('PRAGMA user_version = $version'),
  ]);
  return _infoOf(
    version,
    await run(copyPath, [
      _do('ATTACH DATABASE ? AS snap', [targetPath]),
      _do('BEGIN'),
      ..._copySteps(
        {
          for (final (i, table) in tables.indexed)
            table: [for (final c in described[i]) c['name'] as String],
        },
        hasSequence: sequence.isNotEmpty,
      ),
      ..._infoSteps(tables),
      _do('COMMIT'),
      _do('DETACH DATABASE snap'),
    ]),
  );
}

/// No file, and no journal of one, at [targetPath]; its folder is there.
Future<void> _makeRoom(String targetPath) async {
  for (final suffix in const ['', '-journal', '-wal', '-shm']) {
    final f = File('$targetPath$suffix');
    if (await f.exists()) await f.delete();
  }
  await File(targetPath).parent.create(recursive: true);
}

/// Copies the WHOLE database into a new file at [targetPath] — a consistent
/// snapshot, not a copy of a file that may be half-written.
///
/// How: the new file gets the exact schema of the live one (the `CREATE`
/// text of every table, index and trigger, and its `user_version`), is
/// ATTACHed to the live connection, and every table is copied with
/// `INSERT … SELECT` inside ONE transaction. SQLite does the copying itself,
/// so it is quick (no row passes through Dart), and the transaction is what
/// makes it a snapshot: a sale saved meanwhile waits for it, and lands
/// entirely before or entirely after.
///
/// Works on sqlite 3.9 (Android 7): no `VACUUM INTO` (3.27), no backup API.
/// The live database is only read.
///
/// WHAT IS LEFT OUT: the settings that belong to the device and not to the
/// shop ([SettingsKeys.deviceBoundKeys] — the activation code; a license is
/// issued for one phone, a backup never carries it), and the rows of
/// [snapshotLocalTables]. Every other row is copied with all its columns —
/// its uuid, device and version included.
///
/// [alsoRead] runs inside the copy's transaction, before the first row is
/// copied: what it reads is of exactly the moment of the snapshot (the
/// sync reads the position of the change log there — the copy handed to a
/// joining device and the line it goes on from belong together).
Future<SnapshotInfo> snapshotDatabase(
  Database source,
  String targetPath, {
  required DatabaseFactory factory,
  Future<void> Function(Transaction txn)? alsoRead,
  Future<SnapshotFilter?> Function(Transaction txn)? filterOf,
}) async {
  await _makeRoom(targetPath);

  final version = (await source.rawQuery('PRAGMA user_version'))
          .first
          .values
          .first as int? ??
      0;
  final schema = await source.rawQuery(_schemaSql);
  final tables = [
    for (final row in schema)
      if (row['type'] == 'table') row['name'] as String,
  ];

  // 1. The empty file with the same schema.
  final empty = await factory.openDatabase(
    targetPath,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    final existing = {
      for (final row in await empty
          .rawQuery('SELECT name FROM sqlite_master'))
        row['name'],
    };
    await empty.transaction((txn) async {
      for (final row in schema) {
        if (existing.contains(row['name'])) continue;
        await txn.execute(row['sql'] as String);
      }
    });
    await empty.execute('PRAGMA user_version = $version');
  } finally {
    await empty.close();
  }

  // 2. Every row, in one transaction on the live connection.
  await source.execute('ATTACH DATABASE ? AS snap', [targetPath]);
  try {
    return await source.transaction((txn) async {
      // The copy runs table by table; the foreign keys are checked once, at
      // the end, when every table is in.
      await txn.execute('PRAGMA defer_foreign_keys = ON');
      await alsoRead?.call(txn);
      final filter = await filterOf?.call(txn);
      final columns = <String, List<String>>{
        for (final table in tables)
          table: [
            for (final c
                in await txn.rawQuery('PRAGMA main.table_info("$table")'))
              c['name'] as String,
          ],
      };
      final hasSequence = (await txn.rawQuery(
        "SELECT 1 FROM main.sqlite_master WHERE name = 'sqlite_sequence'",
      ))
          .isNotEmpty;
      for (final step
          in _copySteps(columns, hasSequence: hasSequence, filter: filter)) {
        await txn.execute(step.sql, step.args);
      }
      return _infoOf(version, [
        for (final step in _infoSteps(tables))
          await txn.rawQuery(step.sql, step.args),
      ]);
    });
  } finally {
    await source.execute('DETACH DATABASE snap');
  }
}

/// The counts of a database as the restore checks them against the
/// manifest.
Future<BackupCounts> countRows(DatabaseExecutor db) async {
  Future<int> count(String table) async =>
      (await db.rawQuery('SELECT COUNT(*) AS n FROM "$table"')).first['n']
          as int;
  return BackupCounts(
    invoices: await count('invoices'),
    customers: await count('customers'),
    products: await count('products'),
    codes: await count('voucher_codes'),
    debtEntries: await count('debt_transactions'),
  );
}
