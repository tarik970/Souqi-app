import 'package:sqflite/sqflite.dart';

import '../../domain/models/voucher.dart';
import '../db/migrations/migration_v14.dart';
import '../db/soft_link_repair.dart';
import 'audit_repository.dart';
import 'sync_repository.dart';

/// How [Schema14Followup.vacuumOnce] ended.
enum Schema14Vacuum {
  /// Decided at an earlier start: nothing is asked any more.
  settled,

  /// Nothing to gain (a new database, a copy that is compact already): no
  /// rewrite, and nothing is asked again.
  notNeeded,

  /// Less free storage than twice the database: left to the ordinary
  /// housekeeping (the VACUUM after a big delete). Not asked again.
  noRoom,

  /// The free storage could not be read, or another cleanup owned the
  /// database: nothing was decided — the next start asks again.
  later,

  /// The file was rewritten.
  done,

  /// The rewrite failed. Tried once more at the next start, then dropped.
  failed,
}

/// WHAT SCHEMA 14 LEFT TO DO ONCE THE DATABASE IS OPEN (app 1.4.1) — two
/// things that happen ONCE per database and that a migration cannot do
/// itself, each remembered in the local table `counters` (it is not synced,
/// and — unlike `sync_state` — a backup carries it, so a restored database
/// is not asked a second time).
///
/// 1. THE REWRITE OF THE FILE ([vacuumOnce]). Schema 14 made every row
///    smaller (16-byte ids, the device as a number) and dropped the old
///    change log, but an SQLite file only shrinks when it is rewritten, and
///    a VACUUM cannot run inside the transaction of a migration. The
///    migration leaves [vacuumCounter] = [due]; here the file is rewritten
///    when the phone has free storage for it — at least TWICE the size of
///    the database (a VACUUM writes a full second copy, and its journal can
///    grow as large again). With less room nothing happens and nothing is
///    asked again: the space comes back with the housekeeping's ordinary
///    VACUUM after a big delete.
///
/// 2. THE LINKS THAT POINT AT A WRONG ROW ([repairLinksOnce]) — see
///    [SoftLinkRepair]. A database that comes from version 13 is repaired
///    by the migration itself; a database app 1.4.0 had already brought to
///    14 is repaired here.
///
/// A DATABASE THAT WAS AT 14 BEFORE THIS VERSION has neither counter: it
/// was migrated by 1.4.0 (which left no flag), or created new, or it is the
/// copy a device received when it joined a shop. Its links are checked
/// once; its file is rewritten once when a share of it is visibly unused
/// ([minFreePages], [freeShare] — the dropped change log and the old id
/// indexes sit on the free list of a migrated file), and never otherwise:
/// a new install does not pay for a rewrite that gives nothing back.
class Schema14Followup {
  Schema14Followup(this._db);

  final Database _db;

  static const String vacuumCounter = MigrationV14.vacuumCounter;
  static const String linksCounter = 'schema14_links';

  /// What a counter says. No row = never looked at.
  static const int due = MigrationV14.vacuumDue;
  static const int done = 2;

  /// [vacuumCounter] only: the rewrite failed once and is tried once more.
  static const int retry = 3;

  /// A file nobody flagged is rewritten when at least this many pages are
  /// unused (256 KB at SQLite's 4 KB page) AND they are at least one
  /// [freeShare]-th of the file.
  static const int minFreePages = 64;
  static const int freeShare = 25;

  /// "Free storage ≥ 2× the database."
  static const int roomFactor = 2;

  /// Clears the links that are not proven right — ONCE, on a device that
  /// owns its data: a shop of one device, or the shop's main device (what
  /// it clears reaches the other devices like any change). A CLIENT does
  /// nothing and is not marked: its copy is corrected by the main device,
  /// and it is looked at again should it ever be on its own.
  ///
  /// Returns what was cleared; null when there was nothing to look at.
  Future<LinkRepairResult?> repairLinksOnce() => _db.transaction((txn) async {
        if (await _read(txn, linksCounter) == done) return null;
        if (await SyncRepository(txn).role() == DeviceRole.client) return null;
        final result = await SoftLinkRepair.run(txn);
        if (result.total > 0) {
          await AuditRepository(txn).log(
            AuditAction.linkRepair,
            details: result.details,
          );
        }
        await _write(txn, linksCounter, done);
        return result;
      });

  /// Rewrites the file ONCE, when it is worth it and the phone has room.
  ///
  /// [databaseBytes]: the size of the database on disk (0 = no file).
  /// [freeBytes]: the free storage where it lives; null = unknown.
  /// [vacuum]: does the rewrite; false = could not start now (another
  /// cleanup owns the database). Never throws.
  ///
  /// Asked for again by a phone that became a distributor's (app 2.0.7,
  /// [askForRewrite]).
  Future<Schema14Vacuum> vacuumOnce({
    required Future<int> Function() databaseBytes,
    required Future<int?> Function() freeBytes,
    required Future<bool> Function() vacuum,
  }) async {
    final int? state;
    try {
      state = await _read(_db, vacuumCounter);
      if (state == done) return Schema14Vacuum.settled;
      if (state == null && !await _visiblyUnused()) {
        await _write(_db, vacuumCounter, done);
        return Schema14Vacuum.notNeeded;
      }
      final size = await databaseBytes();
      if (size <= 0) {
        await _write(_db, vacuumCounter, done);
        return Schema14Vacuum.notNeeded;
      }
      final free = await freeBytes();
      if (free == null) return Schema14Vacuum.later;
      if (free < roomFactor * size) {
        await _write(_db, vacuumCounter, done);
        return Schema14Vacuum.noRoom;
      }
    } on Object {
      // A locked database, a platform that does not answer: the next start
      // asks again.
      return Schema14Vacuum.later;
    }
    try {
      if (!await vacuum()) return Schema14Vacuum.later;
    } on Object {
      // The phone filled up meanwhile, or another connection held the
      // file. Once more at the next start; after that the ordinary
      // housekeeping is all there is.
      try {
        await _write(_db, vacuumCounter, state == retry ? done : retry);
      } on Object {
        // Asked again at the next start.
      }
      return Schema14Vacuum.failed;
    }
    try {
      await _write(_db, vacuumCounter, done);
    } on Object {
      // The file is rewritten; a second rewrite at the next start is the
      // worst that follows.
    }
    return Schema14Vacuum.done;
  }

  /// THE NEXT START REWRITES THE FILE: a phone that holds less of the shop
  /// than it did (`FieldPhone.forget`, app 2.0.7). What it deletes now is
  /// overwritten; what was deleted or changed in its file BEFORE — the name
  /// of a supplier taken off the books last month — is still on the unused
  /// parts of the pages, where no screen shows it and only a rewrite ends it.
  static Future<void> askForRewrite(DatabaseExecutor db) =>
      _write(db, vacuumCounter, due);

  /// "A share of the file is unused" — what a file that went through
  /// migration 14 shows, and a new one does not.
  Future<bool> _visiblyUnused() async {
    final free = await _pragma('freelist_count');
    final pages = await _pragma('page_count');
    return free >= minFreePages && free * freeShare >= pages;
  }

  Future<int> _pragma(String name) async =>
      ((await _db.rawQuery('PRAGMA $name')).first.values.first as int?) ?? 0;

  static Future<int?> _read(DatabaseExecutor db, String name) async {
    final rows = await db.query(
      'counters',
      columns: ['value'],
      where: 'name = ?',
      whereArgs: [name],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['value'] as int?;
  }

  static Future<void> _write(
    DatabaseExecutor db,
    String name,
    int value,
  ) async {
    final updated = await db.rawUpdate(
      'UPDATE counters SET value = ? WHERE name = ?',
      [value, name],
    );
    if (updated == 0) {
      await db.insert('counters', {'name': name, 'value': value});
    }
  }
}
