import 'package:sqflite/sqflite.dart';

import '../../domain/models/voucher.dart' show AuditAction;
import '../db/sync_schema.dart';
import 'audit_repository.dart';

/// This device, as `local_state` holds it.
class DeviceIdentity {
  const DeviceIdentity({
    required this.deviceId,
    this.deviceName = '',
    this.numberPrefix = '',
    this.createdAt,
  });

  /// A UUID made once, when the database first reached version 13 (or was
  /// created). Never shown as anything but its first characters.
  final String deviceId;

  /// What the owner calls this device ("Counter 1"); '' = not named.
  final String deviceName;

  /// The "Device prefix" of invoice, return and receipt numbers; '' = none:
  /// numbers look as they always did.
  final String numberPrefix;
  final DateTime? createdAt;

  /// The short form of [deviceId] for a screen.
  String get shortId =>
      deviceId.length <= 8 ? deviceId : deviceId.substring(0, 8);
}

/// One line of the change log.
class ChangeLogEntry {
  const ChangeLogEntry({
    required this.seq,
    required this.table,
    required this.rowUuid,
    required this.op,
    required this.at,
    this.deviceId,
  });

  final int seq;
  final String table;
  final String rowUuid;

  /// 'I', 'U' or 'D'.
  final String op;
  final DateTime at;
  final String? deviceId;
}

/// A number prefix that cannot be used.
class InvalidNumberPrefixException implements Exception {
  const InvalidNumberPrefixException(this.prefix);

  final String prefix;

  @override
  String toString() => 'InvalidNumberPrefixException($prefix)';
}

/// THIS DEVICE and the CHANGE LOG — the groundwork of the multi-device sync
/// (app 1.3.0; no networking yet). See `SyncSchema` for the columns and the
/// triggers that fill them.
class SyncRepository {
  SyncRepository(this._db);

  final DatabaseExecutor _db;

  /// A number prefix is 1 to 4 Latin letters or digits ("B", "K2").
  static const int maxPrefixLength = 4;

  /// The counter that remembers how far the change log was cut.
  static const String floorCounter = 'change_log_floor';

  /// Lines older than this are dropped by [compact]…
  ///
  /// SMALL ON PURPOSE (app 1.3.0): no device is paired with another yet, so
  /// nobody reads the log — and it is paid for in megabytes on the phone
  /// (about 100 bytes a line, as much again for a tombstone). A device that
  /// is further behind than the log reaches takes a full copy instead
  /// ([floor]); when pairing comes (1.4) a paired device can keep more.
  static const Duration keepFor = Duration(days: 30);

  /// …and so is everything beyond this many lines, oldest first (about
  /// 2 MB), with the tombstones older than the oldest line that stays.
  static const int maxLines = 20000;

  /// The counter that remembers how many lines the log had after it was
  /// last compacted ([compactIfDue]). A counter, not a setting: it is this
  /// device's own business and no change of the shop's data.
  static const String compactedCounter = 'change_log_compacted';

  /// [compactIfDue] goes to work once this many lines came on top.
  static const int compactEvery = 2000;

  /// The prefix as it is stored: trimmed, upper case. Throws
  /// [InvalidNumberPrefixException] for anything but '' or 1–4 letters and
  /// digits.
  static String normalizePrefix(String input) {
    final prefix = input.trim().toUpperCase();
    if (prefix.isEmpty) return '';
    if (prefix.length > maxPrefixLength ||
        !RegExp(r'^[A-Z0-9]+$').hasMatch(prefix)) {
      throw InvalidNumberPrefixException(input);
    }
    return prefix;
  }

  /// A document number as it is shown: "123", or "B-123" with a prefix.
  static String displayNumber(String number, String? prefix) =>
      prefix == null || prefix.isEmpty ? number : '$prefix-$number';

  // ---- This device -------------------------------------------------------

  /// Null in a file that is not a device's live database (a snapshot, an
  /// archive file).
  Future<DeviceIdentity?> identity() async {
    final rows = await _db.query('local_state', where: 'id = 1', limit: 1);
    if (rows.isEmpty) return null;
    final row = rows.first;
    return DeviceIdentity(
      deviceId: row['device_id'] as String,
      deviceName: (row['device_name'] as String?) ?? '',
      numberPrefix: (row['number_prefix'] as String?) ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row['created_at'] as int,
        isUtc: true,
      ),
    );
  }

  /// This device's identity; made now when the file has none (a database
  /// that was never a device's own). Rows written while it had none get
  /// their uuid here.
  Future<DeviceIdentity> ensureIdentity() async {
    final existing = await identity();
    if (existing != null) return existing;
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final deviceId = SyncSchema.newUuid();
    await _db.insert('local_state', {
      'id': 1,
      'device_id': deviceId,
      'paused': 1,
      'created_at': now,
    });
    for (final table in SyncSchema.tables) {
      await SyncSchema.fill(_db, table, deviceId: deviceId, at: now);
    }
    await _db.update('local_state', {'paused': 0}, where: 'id = 1');
    return (await identity())!;
  }

  /// Names this device ('' = no name). The audit log says what it was and
  /// what it is now, in the same transaction; a name that does not change
  /// writes nothing.
  Future<void> setDeviceName(String name) => _setIdentity(
        column: 'device_name',
        value: name.trim(),
      );

  /// Sets the "Device prefix". Numbers already given keep the prefix (or
  /// none) they were given with. Audited like [setDeviceName].
  Future<void> setNumberPrefix(String prefix) async {
    await _setIdentity(
      column: 'number_prefix',
      value: normalizePrefix(prefix),
    );
  }

  /// One column of `local_state` and its line in the audit log
  /// (`AuditAction.deviceIdentity`: "device_name" / "number_prefix" with
  /// what it is now, and the same key + "_before" with what it was; '' =
  /// none) — both or neither.
  Future<void> _setIdentity({
    required String column,
    required String value,
  }) {
    Future<void> body(DatabaseExecutor txn) async {
      final rows = await txn.query(
        'local_state',
        columns: [column],
        where: 'id = 1',
        limit: 1,
      );
      if (rows.isEmpty) return;
      final before = (rows.first[column] as String?) ?? '';
      if (before == value) return;
      await txn.update('local_state', {column: value}, where: 'id = 1');
      await AuditRepository(txn).log(
        AuditAction.deviceIdentity,
        entityType: 'device',
        details: {column: value, '${column}_before': before},
      );
    }

    final db = _db;
    if (db is Database) return db.transaction(body);
    return body(db);
  }

  // ---- Who is signed in --------------------------------------------------

  /// The user the triggers stamp on every row written from now on; null =
  /// nobody (a shop without users, or the sign-in screen).
  Future<void> setCurrentUser(int? userId) => _db.update(
        'local_state',
        {'user_id': userId},
        where: 'id = 1',
      );

  Future<int?> currentUserId() async {
    final rows = await _db.query(
      'local_state',
      columns: ['user_id'],
      where: 'id = 1',
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['user_id'] as int?;
  }

  // ---- Writing without logging -------------------------------------------

  /// Runs [action] with the sync triggers standing still: rows it writes get
  /// no uuid, no version and no line in the change log from the triggers —
  /// for a restore's fix-up, a bulk seed (followed by [fillMissing]) and,
  /// later, for applying another device's changes. Always switched back.
  Future<T> paused<T>(Future<T> Function() action) async {
    await _db.update('local_state', {'paused': 1}, where: 'id = 1');
    try {
      return await action();
    } finally {
      await _db.update('local_state', {'paused': 0}, where: 'id = 1');
    }
  }

  /// Gives every row without a uuid one (see [SyncSchema.fill]) — and a
  /// document written meanwhile its number in the series. Returns how many
  /// rows that were.
  Future<int> fillMissing() async {
    final device = await identity();
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await SyncSchema.fillSeries(_db);
    var filled = 0;
    for (final table in SyncSchema.tables) {
      filled += await SyncSchema.fill(
        _db,
        table,
        deviceId: device?.deviceId,
        at: now,
      );
    }
    return filled;
  }

  /// A RESTORE: the restored file becomes THIS device's database — it takes
  /// [own] (the identity of the phone it is restored on) and never the one
  /// of the phone that made the backup. Every row keeps its uuid.
  ///
  /// A backup from before version 13 was given an identity of its own when
  /// it was migrated a moment ago; its rows are handed to [own] as well, so
  /// no row belongs to a device that never existed.
  static Future<void> adoptIdentity(
    DatabaseExecutor db,
    DeviceIdentity own, {
    required bool migratedFromOlder,
  }) async {
    final rows = await db.query('local_state', where: 'id = 1', limit: 1);
    final made = rows.isEmpty ? null : rows.first['device_id'] as String?;
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    if (rows.isEmpty) {
      await db.insert('local_state', {
        'id': 1,
        'device_id': own.deviceId,
        'device_name': own.deviceName,
        'number_prefix': own.numberPrefix,
        'paused': 1,
        'created_at': own.createdAt?.toUtc().millisecondsSinceEpoch ?? now,
      });
    } else {
      await db.update(
        'local_state',
        {
          'device_id': own.deviceId,
          'device_name': own.deviceName,
          'number_prefix': own.numberPrefix,
          'user_id': null,
          'paused': 1,
          'created_at': own.createdAt?.toUtc().millisecondsSinceEpoch ?? now,
        },
        where: 'id = 1',
      );
    }
    if (migratedFromOlder && made != null && made != own.deviceId) {
      for (final table in SyncSchema.tables) {
        await db.rawUpdate(
          'UPDATE "$table" SET device_id = ? WHERE device_id = ?',
          [own.deviceId, made],
        );
      }
    }
    // Rows without a uuid: the restore's own fix-ups, written while the
    // triggers stood still.
    for (final table in SyncSchema.tables) {
      await SyncSchema.fill(db, table, deviceId: own.deviceId, at: now);
    }
    // The change log is a device's own sequence. It starts empty here; the
    // sequence goes on where the backup's stopped, and the floor says that
    // everything before it is gone.
    await db.delete('change_log');
    final last = await db.rawQuery(
      "SELECT seq FROM sqlite_sequence WHERE name = 'change_log'",
    );
    final lastSeq = last.isEmpty ? 0 : (last.first['seq'] as int?) ?? 0;
    if (lastSeq > 0) {
      final updated = await db.rawUpdate(
        'UPDATE counters SET value = ? WHERE name = ? AND value < ?',
        [lastSeq, floorCounter, lastSeq],
      );
      if (updated == 0) {
        await db.rawInsert(
          'INSERT OR IGNORE INTO counters (name, value) VALUES (?, ?)',
          [floorCounter, lastSeq],
        );
      }
    }
    await db.update('local_state', {'paused': 0}, where: 'id = 1');
  }

  /// Makes [db] a file that is NOT a device's live database (an archive
  /// file being filled): without the row the triggers do nothing.
  static Future<void> detach(DatabaseExecutor db) async {
    await db.delete('local_state');
    await db.delete('change_log');
  }

  // ---- The change log ----------------------------------------------------

  /// The lines after [afterSeq], oldest first.
  Future<List<ChangeLogEntry>> changes({int afterSeq = 0, int? limit}) async {
    final rows = await _db.query(
      'change_log',
      where: 'seq > ?',
      whereArgs: [afterSeq],
      orderBy: 'seq ASC',
      limit: limit,
    );
    return [
      for (final row in rows)
        ChangeLogEntry(
          seq: row['seq'] as int,
          table: row['table_name'] as String,
          rowUuid: row['row_uuid'] as String,
          op: row['op'] as String,
          at: DateTime.fromMillisecondsSinceEpoch(
            row['at'] as int,
            isUtc: true,
          ),
          deviceId: row['device_id'] as String?,
        ),
    ];
  }

  Future<int> changeCount() async =>
      ((await _db.rawQuery('SELECT COUNT(*) AS n FROM change_log'))
              .first['n'] as int?) ??
      0;

  /// The highest sequence number [compact] ever cut away for AGE or SIZE: a
  /// reader whose own position is below it has missed lines and must read
  /// everything again. 0 = nothing was ever cut.
  Future<int> floor() async {
    final rows = await _db.query(
      'counters',
      columns: ['value'],
      where: 'name = ?',
      whereArgs: [floorCounter],
      limit: 1,
    );
    return rows.isEmpty ? 0 : (rows.first['value'] as int?) ?? 0;
  }

  /// KEEPS THE CHANGE LOG SMALL. Three rules, in this order:
  ///
  /// 1. ONE LINE PER ROW: of several lines about the same row only the
  ///    newest stays. The row itself (or its tombstone) says what it is
  ///    now; the log only has to say THAT it changed, and when last.
  /// 2. AGE: a line older than [keepFor] is dropped, and the tombstones of
  ///    that age with it.
  /// 3. SIZE: beyond [maxLines] lines the oldest are dropped — and the
  ///    tombstones from before the oldest line that stays: after "delete
  ///    fifty thousand old invoices" the space is free at the next launch,
  ///    not in a month.
  ///
  /// Rules 2 and 3 lose history, so the highest sequence they cut is kept
  /// ([floor]). Rule 1 loses nothing a reader needs.
  ///
  /// Returns how many lines were removed.
  Future<int> compact({
    DateTime? now,
    Duration keepFor = SyncRepository.keepFor,
    int maxLines = SyncRepository.maxLines,
  }) async {
    var removed = await _db.rawDelete(
      'DELETE FROM change_log WHERE seq NOT IN ('
      'SELECT MAX(seq) FROM change_log GROUP BY table_name, row_uuid)',
    );
    final cutoff =
        (now ?? DateTime.now()).subtract(keepFor).toUtc().millisecondsSinceEpoch;
    var cut = 0;
    final aged = await _db.rawQuery(
      'SELECT MAX(seq) AS seq FROM change_log WHERE at < ?',
      [cutoff],
    );
    final agedSeq = aged.first['seq'] as int?;
    if (agedSeq != null) {
      removed += await _db.rawDelete(
        'DELETE FROM change_log WHERE at < ?',
        [cutoff],
      );
      cut = agedSeq;
    }
    await _db.rawDelete(
      'DELETE FROM deleted_rows WHERE deleted_at < ?',
      [cutoff],
    );
    final count = await changeCount();
    if (count > maxLines) {
      final edge = await _db.rawQuery(
        'SELECT seq FROM change_log ORDER BY seq DESC LIMIT 1 OFFSET ?',
        [maxLines],
      );
      if (edge.isNotEmpty) {
        final edgeSeq = edge.first['seq'] as int;
        removed += await _db.rawDelete(
          'DELETE FROM change_log WHERE seq <= ?',
          [edgeSeq],
        );
        final oldest = await _db.rawQuery(
          'SELECT MIN(at) AS at FROM change_log',
        );
        final oldestAt = oldest.first['at'] as int?;
        if (oldestAt == null) {
          await _db.delete('deleted_rows');
        } else {
          await _db.rawDelete(
            'DELETE FROM deleted_rows WHERE deleted_at < ?',
            [oldestAt],
          );
        }
        if (edgeSeq > cut) cut = edgeSeq;
      }
    }
    if (cut > 0 && cut > await floor()) {
      await _setCounter(floorCounter, cut);
    }
    return removed;
  }

  Future<void> _setCounter(String name, int value) async {
    final updated = await _db.rawUpdate(
      'UPDATE counters SET value = ? WHERE name = ?',
      [value, name],
    );
    if (updated == 0) {
      await _db.insert('counters', {'name': name, 'value': value});
    }
  }

  /// [compact], WHEN THERE IS SOMETHING TO GAIN — what the app calls once
  /// per launch (the housekeeping). Compacting reads the whole log; on most
  /// launches of most days there is nothing to cut, and then this costs
  /// three one-row reads. It is due when
  /// - [compactEvery] lines came on top since the last time, or
  /// - the oldest line, or the oldest tombstone, is past [keepFor], or
  /// - the log is over [maxLines].
  ///
  /// Returns how many lines were removed (0 = not due, or nothing to cut).
  /// Run it inside a transaction: the cut and the floor belong together.
  Future<int> compactIfDue({DateTime? now}) async {
    final count = await changeCount();
    final cutoff = (now ?? DateTime.now())
        .subtract(keepFor)
        .toUtc()
        .millisecondsSinceEpoch;
    final oldestLine = await _db.rawQuery(
      'SELECT at FROM change_log ORDER BY seq ASC LIMIT 1',
    );
    final oldestTombstone = await _db.rawQuery(
      'SELECT MIN(deleted_at) AS at FROM deleted_rows',
    );
    bool old(List<Map<String, Object?>> rows) {
      final at = rows.isEmpty ? null : rows.first['at'] as int?;
      return at != null && at < cutoff;
    }

    final counter = await _db.query(
      'counters',
      columns: ['value'],
      where: 'name = ?',
      whereArgs: [compactedCounter],
      limit: 1,
    );
    final last = counter.isEmpty ? 0 : (counter.first['value'] as int?) ?? 0;
    final due = count >= last + compactEvery ||
        count > maxLines ||
        old(oldestLine) ||
        old(oldestTombstone);
    if (!due) return 0;
    final removed = await compact(now: now);
    await _setCounter(compactedCounter, await changeCount());
    return removed;
  }
}
