import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

/// WHAT THIS DEVICE KNOWS ABOUT THE SYNC — the local table `sync_state`
/// (key → value), never copied to another device, emptied by a restore.
class SyncStore {
  SyncStore(this._db);

  final DatabaseExecutor _db;

  /// WHO IS SIGNED IN ON THIS DEVICE (app 1.4.6, `SessionMemory`): the
  /// user, what their PIN was when they entered it, and whether the next
  /// start of the app may go on with them. "0" = the shop has users and
  /// nobody is signed in. Absent = a shop without users, a new or restored
  /// database: asked as ever.
  static const String sessionUser = 'session_user';

  /// CLIENT: the line of the Hub's change log this device has applied
  /// everything up to. Moved only in the transaction that applied the rows.
  static const String cursor = 'cursor';

  /// CLIENT: the Hub's static public key (32 bytes) — who this device
  /// talks to, and nobody else.
  static const String hubKey = 'hub_key';

  /// CLIENT: where the Hub was last reached ("192.168.1.20:48621").
  static const String hubAddress = 'hub_address';

  /// CLIENT: the Hub's name, for the status sheet.
  static const String hubName = 'hub_name';

  /// CLIENT: when rows of the Hub were last applied, or it said "nothing
  /// new" (epoch ms, this device's clock).
  static const String lastSyncAt = 'last_sync_at';

  /// CLIENT: when the Hub was last reached at all.
  static const String lastSeenAt = 'last_seen_at';

  /// CLIENT: why the sync cannot go on by itself (a `SyncProblem` name);
  /// absent = nothing is wrong.
  static const String problem = 'problem';

  /// CLIENT: rows of the Hub that could not be applied yet — each waits for
  /// a row that has not arrived. Key: [pendingPrefix] + line + uuid.
  static const String pendingPrefix = 'pend:';

  /// HUB: the port the server was last bound to.
  static const String hubPort = 'hub_port';

  // ---- Client → Hub (app 1.4b) ---------------------------------------------

  /// CLIENT: the line of THIS device's change log the Hub has acknowledged
  /// everything up to. Moved only in the transaction that removes the
  /// acknowledged lines.
  static const String pushed = 'pushed';

  /// CLIENT: which version's rules this device's database last took on
  /// (`SyncRepository.adoptVersion`).
  static const String rulesVersion = 'rules';

  /// CLIENT: when everything this device had made was last on the Hub
  /// (epoch ms, this device's clock).
  static const String lastPushAt = 'last_push_at';

  /// CLIENT: when this device last KNEW the Hub was at the other end of an
  /// open connection (epoch ms, this device's clock) — written every few
  /// seconds while connected. Recent = the Hub can be reached right now.
  static const String hubLiveAt = 'hub_live_at';

  /// CLIENT: until when the owner allowed this device to go on selling
  /// although the Hub has not been seen for too long (epoch ms).
  static const String absenceExtendedUntil = 'absence_until';

  /// CLIENT: the automatic backup was switched off here because everything
  /// this device made is on the Hub (1 = done; the switch is flipped once).
  static const String backupHandedOver = 'backup_handed_over';

  /// HUB: rows a client sent that cannot be written yet — each waits for a
  /// row that has not arrived. Key: [waitPrefix] + device + ':' + line +
  /// ':' + table + ':' + uuid.
  static const String waitPrefix = 'wait:';

  /// HUB: "the row a device knows as uuid A is the row the Hub holds as
  /// uuid B" (`SyncSpec.sameRowKeys`). Key: [aliasPrefix] + table + ':' +
  /// uuid A (hex); value: uuid B (hex).
  static const String aliasPrefix = 'alias:';

  /// HUB: what a device last said about itself. Key: [devicePrefix] +
  /// device number + one of the names below.
  static const String devicePrefix = 'dev:';

  /// …how many records it had not sent yet (int).
  static const String devicePending = ':pending';

  /// …when it last sent or took something (epoch ms, the Hub's clock).
  static const String deviceSyncAt = ':sync_at';

  static String deviceKey(int deviceNo, String name) =>
      '$devicePrefix$deviceNo$name';

  static String waitKeyPrefix(int deviceNo) => '$waitPrefix$deviceNo:';

  /// The keys that start with [prefix] and their values, by key.
  Future<Map<String, Object?>> readPrefix(String prefix) async {
    final rows = await _db.query(
      'sync_state',
      where: 'key >= ? AND key < ?',
      whereArgs: [prefix, '$prefix~'],
      orderBy: 'key ASC',
    );
    return {for (final row in rows) row['key']! as String: row['value']};
  }

  Future<int> countPrefix(String prefix) async => ((await _db.rawQuery(
        'SELECT COUNT(*) AS n FROM sync_state WHERE key >= ? AND key < ?',
        [prefix, '$prefix~'],
      ))
          .first['n'] as int?) ??
      0;

  Future<void> deletePrefix(String prefix) => _db.delete(
        'sync_state',
        where: 'key >= ? AND key < ?',
        whereArgs: [prefix, '$prefix~'],
      );

  Future<Object?> read(String key) async {
    final rows = await _db.query(
      'sync_state',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['value'];
  }

  Future<int> readInt(String key, {int orElse = 0}) async {
    final value = await read(key);
    return value is int ? value : orElse;
  }

  Future<String?> readString(String key) async {
    final value = await read(key);
    return value is String ? value : null;
  }

  Future<Uint8List?> readBytes(String key) async {
    final value = await read(key);
    return value is Uint8List ? value : null;
  }

  /// Writes [value] (null removes the key). No `INSERT OR REPLACE`: an
  /// update, and an insert when there was nothing to update.
  Future<void> write(String key, Object? value) async {
    if (value == null) {
      await _db.delete('sync_state', where: 'key = ?', whereArgs: [key]);
      return;
    }
    final updated = await _db.update(
      'sync_state',
      {'value': value},
      where: 'key = ?',
      whereArgs: [key],
    );
    if (updated == 0) {
      await _db.insert('sync_state', {'key': key, 'value': value});
    }
  }

  /// The rows that wait ([pendingPrefix]), oldest line first.
  Future<List<Map<String, Object?>>> pending() async {
    final rows = await _db.query(
      'sync_state',
      where: 'key >= ? AND key < ?',
      whereArgs: [pendingPrefix, '$pendingPrefix~'],
      orderBy: 'key ASC',
    );
    return [
      for (final row in rows)
        (jsonDecode(row['value']! as String) as Map).cast<String, Object?>(),
    ];
  }

  Future<int> pendingCount() async => ((await _db.rawQuery(
        'SELECT COUNT(*) AS n FROM sync_state WHERE key >= ? AND key < ?',
        [pendingPrefix, '$pendingPrefix~'],
      ))
          .first['n'] as int?) ??
      0;

  /// Replaces the waiting rows by [rows] (each a `WireRow.toJson`).
  Future<void> replacePending(List<Map<String, Object?>> rows) async {
    await _db.delete(
      'sync_state',
      where: 'key >= ? AND key < ?',
      whereArgs: [pendingPrefix, '$pendingPrefix~'],
    );
    for (final row in rows) {
      final seq = (row['s']! as int).toString().padLeft(15, '0');
      await _db.insert('sync_state', {
        'key': '$pendingPrefix$seq:${row['t']}:${row['u']}',
        'value': jsonEncode(row),
      });
    }
  }

  /// Forgets everything (leaving a shop, becoming a Hub).
  Future<void> clear() => _db.delete('sync_state');
}
