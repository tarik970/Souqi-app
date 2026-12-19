/// IS THE SHOP'S DATABASE FILE SOUND? — asked BEFORE it is opened (app 1.4.5).
///
/// WHY BEFORE. On Android a database that SQLite reports as corrupt while
/// it is opened for writing is DELETED by the system (Android's default
/// `DatabaseErrorHandler`, which sqflite's ordinary open uses) and an empty
/// one is created in its place: the shop would start as a new shop, with
/// nothing left to send anyone. So the file is looked at first, in ways
/// that cannot harm it:
///
///  1. ITS BYTES ([readHeaderSigns]): the 100-byte header every SQLite file
///     begins with — the magic text, the page size, and the number of pages
///     the file says it has against the bytes that are really there (a file
///     cut short).
///  2. A READ-ONLY OPEN (sqflite opens read-only with an error handler that
///     does nothing): the schema is read, nothing is written.
///  3. THE FULL CHECK, `PRAGMA quick_check` on that read-only connection:
///     every page of every table and index is walked. This is the one that
///     costs time (it reads the whole file), so it is not run at every
///     start — see [DatabaseHealth.checkAtStart] for when.
///
/// A file that is found damaged is NEVER deleted, never overwritten and
/// never opened for writing. It is SET ASIDE: renamed, with the journal
/// files that belong to it, to `souqi.damaged-<date>-<time>.db` in the same
/// folder, and a marker (`souqi.damaged.json`) is written first so that a
/// start killed half-way finishes the renaming instead of opening anything.
/// While the marker is there the app opens no database at all — it shows
/// the screen of lib/features/startup/damaged_database_app.dart — and the
/// background engine of the daily job stays away.
///
/// ONLY EVIDENCE COUNTS. The file is called damaged for what it shows: a
/// wrong header, missing pages, SQLite's own "malformed" or "not a
/// database", a failed `quick_check`. A look that merely could not be taken
/// (a file busy for a moment, an error of another kind) decides nothing,
/// and the app starts as it always did — a phone on which the look itself
/// fails must not lock a shop out of its sound data.
///
/// No Flutter and no platform channel here: the same code runs in the app,
/// in the background engine and in the tests.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// What one look at a database file found.
enum FileState {
  /// No file (or an empty one): SQLite would create a new database here.
  absent,

  /// Nothing wrong was found, as far as the look went.
  sound,

  /// Evidence of damage: [FileLook.reason] says which.
  damaged,

  /// The look could not be taken. Evidence of nothing.
  unsure,
}

class FileLook {
  const FileLook(
    this.state, {
    this.reason = '',
    this.full = false,
    this.hotJournal = false,
    this.lengthBytes = 0,
    this.pageSize = 0,
  });

  final FileState state;

  /// For the developer, in plain English: what was found, or why the look
  /// failed.
  final String reason;

  /// The full check ran (and, with [FileState.sound], passed).
  final bool full;

  /// A rollback journal with a transaction in it lies beside the file: the
  /// file alone is not the database until SQLite has rolled it back.
  final bool hotJournal;

  final int lengthBytes;
  final int pageSize;

  bool get isSound => state == FileState.sound;

  @override
  String toString() => 'FileLook($state, $reason, full: $full)';
}

/// What SQLite's journal files are called, beside the database's own name.
const List<String> databaseSidecars = ['', '-journal', '-wal', '-shm'];

const List<int> _sqliteMagic = [
  0x53, 0x51, 0x4c, 0x69, 0x74, 0x65, 0x20, 0x66, //
  0x6f, 0x72, 0x6d, 0x61, 0x74, 0x20, 0x33, 0x00,
];

const List<int> _journalMagic = [
  0xd9, 0xd5, 0x05, 0xf9, 0x20, 0xa1, 0x63, 0xd7, //
];

int _be32(List<int> bytes, int at) =>
    (bytes[at] << 24) | (bytes[at + 1] << 16) | (bytes[at + 2] << 8) | bytes[at + 3];

Future<Uint8List> _firstBytes(File file, int count) async {
  final handle = await file.open();
  try {
    return await handle.read(count);
  } finally {
    await handle.close();
  }
}

Future<bool> _startsWith(File file, List<int> magic) async {
  try {
    if (!await file.exists() || await file.length() < magic.length) {
      return false;
    }
    final head = await _firstBytes(file, magic.length);
    for (var i = 0; i < magic.length; i++) {
      if (head[i] != magic[i]) return false;
    }
    return true;
  } on FileSystemException {
    return false;
  }
}

/// STEP 1 — the file's own bytes, without SQLite: a few hundred bytes are
/// read, whatever the size of the shop.
///
/// The sizes are judged only when the file stands alone. With a hot
/// rollback journal or a write-ahead log beside it, the file is not the
/// whole database, and how long it should be is SQLite's to say.
Future<FileLook> readHeaderSigns(String path) async {
  final file = File(path);
  final int length;
  final Uint8List head;
  try {
    if (!await file.exists()) return const FileLook(FileState.absent);
    length = await file.length();
    if (length == 0) {
      return const FileLook(FileState.absent, reason: 'the file is empty');
    }
    head = await _firstBytes(file, 100);
  } on FileSystemException catch (error) {
    return FileLook(FileState.unsure, reason: 'reading the file: $error');
  }
  if (head.length < 100) {
    return FileLook(
      FileState.damaged,
      reason: 'header: the file is only $length bytes long',
      lengthBytes: length,
    );
  }
  for (var i = 0; i < _sqliteMagic.length; i++) {
    if (head[i] != _sqliteMagic[i]) {
      return FileLook(
        FileState.damaged,
        reason: 'header: the file does not begin as an SQLite database',
        lengthBytes: length,
      );
    }
  }
  var pageSize = (head[16] << 8) | head[17];
  if (pageSize == 1) pageSize = 65536;
  if (pageSize < 512 || (pageSize & (pageSize - 1)) != 0) {
    return FileLook(
      FileState.damaged,
      reason: 'header: page size $pageSize',
      lengthBytes: length,
    );
  }
  final hot = await _startsWith(File('$path-journal'), _journalMagic);
  var wal = false;
  try {
    final log = File('$path-wal');
    wal = await log.exists() && await log.length() > 0;
  } on FileSystemException {
    wal = true;
  }
  if (!hot && !wal) {
    if (length % pageSize != 0) {
      return FileLook(
        FileState.damaged,
        reason: 'cut short: $length bytes is not a whole number of '
            '$pageSize-byte pages',
        lengthBytes: length,
        pageSize: pageSize,
      );
    }
    // The page count in the header is to be believed when the header's
    // two change counters agree (SQLite's own rule).
    final pages = _be32(head, 28);
    if (pages > 0 && _be32(head, 24) == _be32(head, 92)) {
      final there = length ~/ pageSize;
      if (there < pages) {
        return FileLook(
          FileState.damaged,
          reason: 'cut short: $there of $pages pages are there',
          lengthBytes: length,
          pageSize: pageSize,
        );
      }
    }
  }
  return FileLook(
    FileState.sound,
    hotJournal: hot,
    lengthBytes: length,
    pageSize: pageSize,
  );
}

/// Whether [error] is SQLite itself saying the file is damaged — the two
/// result codes that mean it (SQLITE_CORRUPT 11, SQLITE_NOTADB 26), in the
/// words every SQLite build and Android's exceptions use for them.
bool saysDatabaseIsDamaged(Object error) {
  final text = '$error'.toLowerCase();
  return text.contains('malformed') ||
      text.contains('not a database') ||
      text.contains('sqlite_corrupt') ||
      text.contains('sqlite_notadb') ||
      text.contains('databasecorruptexception');
}

/// Whether [error] is a read-only connection refusing to roll back a hot
/// journal (SQLITE_READONLY and its kin): the file may be perfectly sound,
/// it only cannot be read without writing first.
bool _saysReadOnly(Object error) {
  final text = '$error'.toLowerCase();
  return text.contains('readonly') || text.contains('read-only');
}

String _short(Object error) {
  final text = '$error'.replaceAll(RegExp(r'\s+'), ' ').trim();
  return text.length <= 240 ? text : '${text.substring(0, 240)}…';
}

/// What `PRAGMA quick_check` answered: null when it said "ok".
String? _quickCheckFault(List<Map<String, Object?>> rows) {
  final lines = [
    for (final row in rows)
      if (row.values.isNotEmpty) '${row.values.first}',
  ];
  if (lines.length == 1 && lines.single.toLowerCase() == 'ok') return null;
  if (lines.isEmpty) return 'quick_check: no answer';
  return _short('quick_check: ${lines.take(3).join('; ')}');
}

String _fullCheck(bool deep) =>
    deep ? 'PRAGMA integrity_check' : 'PRAGMA quick_check';

/// STEPS 2 AND 3 on the file at [path], through a READ-ONLY connection of
/// its own: the schema is read, and with [full] every page is walked.
///
/// Returns [FileState.unsure] with [FileLook.hotJournal] when SQLite will
/// not read the file without rolling a journal back first — the caller
/// then looks at a copy ([inspectCopy]); the original is not written.
///
/// [deep]: `PRAGMA integrity_check` in place of `quick_check` — the same
/// walk, and every index held against its table as well. A missing index
/// entry stops a sale with "malformed" although `quick_check` finds
/// nothing wrong, so this is the one that is asked when a statement has
/// already failed.
Future<FileLook> probeReadOnly(
  String path, {
  required DatabaseFactory factory,
  required bool full,
  bool deep = false,
}) async {
  final Database db;
  try {
    db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
  } on Object catch (error) {
    if (saysDatabaseIsDamaged(error)) {
      return FileLook(FileState.damaged, reason: 'open: ${_short(error)}');
    }
    return FileLook(
      FileState.unsure,
      reason: 'open: ${_short(error)}',
      hotJournal: _saysReadOnly(error),
    );
  }
  try {
    await db.rawQuery('PRAGMA user_version');
    await db.rawQuery('SELECT count(*) FROM sqlite_master');
    if (full) {
      final fault = _quickCheckFault(await db.rawQuery(_fullCheck(deep)));
      if (fault != null) return FileLook(FileState.damaged, reason: fault);
    }
    return FileLook(FileState.sound, full: full);
  } on Object catch (error) {
    if (saysDatabaseIsDamaged(error)) {
      return FileLook(FileState.damaged, reason: _short(error));
    }
    return FileLook(
      FileState.unsure,
      reason: _short(error),
      hotJournal: _saysReadOnly(error),
    );
  } finally {
    try {
      await db.close();
    } on Object {
      // Closing is all that was left to do with it.
    }
  }
}

/// THE FULL CHECK ON A THROWAWAY COPY — for a file with a hot journal,
/// which only a writing connection can read: the file and its journal are
/// copied into a folder of their own, the COPY is opened for writing (SQLite
/// rolls the journal back there), checked, and deleted. The original is
/// read, never written.
///
/// [expectTables]: the database is known to hold the shop's tables. A copy
/// that opens EMPTY then counts as damage — on Android that is what is
/// left when the system threw a corrupt copy away and made a new one.
Future<FileLook> inspectCopy(
  String path, {
  required DatabaseFactory factory,
  required bool expectTables,
  bool deep = false,
}) async {
  final scratch = Directory(p.join(p.dirname(path), 'souqi.health-check'));
  try {
    if (await scratch.exists()) await scratch.delete(recursive: true);
    await scratch.create(recursive: true);
    final copy = p.join(scratch.path, 'copy.db');
    await File(path).copy(copy);
    for (final suffix in const ['-journal', '-wal']) {
      final side = File('$path$suffix');
      if (await side.exists()) await side.copy('$copy$suffix');
    }
    final Database db;
    try {
      db = await factory.openDatabase(
        copy,
        options: OpenDatabaseOptions(singleInstance: false),
      );
    } on Object catch (error) {
      return FileLook(
        saysDatabaseIsDamaged(error) ? FileState.damaged : FileState.unsure,
        reason: 'copy, open: ${_short(error)}',
      );
    }
    try {
      final tables = Sqflite.firstIntValue(
            await db.rawQuery('SELECT count(*) FROM sqlite_master'),
          ) ??
          0;
      final fault = _quickCheckFault(await db.rawQuery(_fullCheck(deep)));
      if (fault != null) {
        return FileLook(FileState.damaged, reason: 'copy, $fault');
      }
      if (tables == 0 && expectTables) {
        return const FileLook(
          FileState.damaged,
          reason: 'copy: no tables are left after rolling back its journal',
        );
      }
      return const FileLook(FileState.sound, full: true);
    } on Object catch (error) {
      return FileLook(
        saysDatabaseIsDamaged(error) ? FileState.damaged : FileState.unsure,
        reason: 'copy: ${_short(error)}',
      );
    } finally {
      try {
        await db.close();
      } on Object {
        // Closing is all that was left to do with it.
      }
    }
  } on FileSystemException catch (error) {
    return FileLook(FileState.unsure, reason: 'copy: ${_short(error)}');
  } finally {
    try {
      if (await scratch.exists()) await scratch.delete(recursive: true);
    } on FileSystemException {
      // The next check starts by deleting it.
    }
  }
}

/// THE CHECK OF A COPY, as [DatabaseHealth.safeForBackground] wants it: the
/// lines `PRAGMA quick_check` answers for the database file at [path] —
/// "ok" alone when it is sound. Throws when the file cannot be read.
typedef QuickCheck = Future<List<String>> Function(String path);

/// A COPY OF THE DATABASE THAT HOLDS NOBODY UP (app 1.4.6): the file at
/// [path] is copied to [target] as it lies there — no SQLite, so no lock: a
/// sale is saved meanwhile as if nothing were going on. Such a copy is only
/// worth something when nothing was written while it was made, and that is
/// PROVED, not hoped for: no transaction open before or after (no hot
/// journal, no write-ahead log), and the header's change counter — every
/// transaction that writes raises it — the size and the time of the file
/// the same at both ends. Otherwise it is made again, a moment later; after
/// [tries] the answer is false and nothing is left at [target].
///
/// (The order of the looks matters. Before: the counter, then the journal;
/// after: the journal, then the counter. A transaction that was running at
/// either look is seen as a journal, one that ended by then as a counter.)
Future<bool> copyWhileStill(
  String path,
  String target, {
  int tries = 5,
  Duration pause = const Duration(seconds: 2),
}) async {
  final file = File(path);
  Future<String> mark() async {
    final stat = await file.stat();
    final head = await _firstBytes(file, 100);
    if (head.length < 100) return '';
    return '${stat.size}:${stat.modified.microsecondsSinceEpoch}:'
        '${_be32(head, 24)}:${_be32(head, 28)}:${_be32(head, 92)}';
  }

  Future<bool> writing() async {
    if (await _startsWith(File('$path-journal'), _journalMagic)) return true;
    final log = File('$path-wal');
    return await log.exists() && await log.length() > 0;
  }

  for (var i = 0; i < tries; i++) {
    if (i > 0) await Future<void>.delayed(pause);
    try {
      await File(target).parent.create(recursive: true);
      final before = await mark();
      if (before.isEmpty || await writing()) continue;
      await file.copy(target);
      if (!await writing() && await mark() == before) return true;
    } on FileSystemException {
      // No room, or the file moved: no copy this time.
    }
  }
  try {
    if (await File(target).exists()) await File(target).delete();
  } on FileSystemException {
    // Whoever asked deletes the folder it is in.
  }
  return false;
}

/// What the app remembers about its database between starts
/// (`souqi.health.json`, beside the database): when the full check last
/// passed, whether the app was in use when it was last seen, and two facts
/// the damaged-database screen needs when the database itself cannot be
/// read any more.
class HealthNote {
  const HealthNote({
    this.fullCheckAtMs = 0,
    this.inUse = false,
    this.suspect = false,
    this.hadData = false,
    this.role = '',
  });

  /// When the full check last passed (wall clock; only "is it a day ago").
  final int fullCheckAtMs;

  /// The app was on screen with the database open when this was written.
  /// Found true at a start, the app did not leave by going to the
  /// background: it was killed in use, or the phone lost power.
  final bool inUse;

  /// The background engine's own look found something: the next start
  /// runs the full check whatever the day.
  final bool suspect;

  /// The database held a shop's data (set up, or anything sold or listed).
  final bool hadData;

  /// What this device was in its shop: 'S' on its own, 'H' the main
  /// device, 'C' a counter; '' = not known.
  final String role;

  HealthNote copyWith({
    int? fullCheckAtMs,
    bool? inUse,
    bool? suspect,
    bool? hadData,
    String? role,
  }) =>
      HealthNote(
        fullCheckAtMs: fullCheckAtMs ?? this.fullCheckAtMs,
        inUse: inUse ?? this.inUse,
        suspect: suspect ?? this.suspect,
        hadData: hadData ?? this.hadData,
        role: role ?? this.role,
      );

  Map<String, Object?> toJson() => {
        'v': 1,
        'full': fullCheckAtMs,
        'inUse': inUse,
        'suspect': suspect,
        'data': hadData,
        'role': role,
      };

  static HealthNote fromJson(Object? json) {
    if (json is! Map) return const HealthNote();
    final full = json['full'];
    final role = json['role'];
    return HealthNote(
      fullCheckAtMs: full is int ? full : 0,
      inUse: json['inUse'] == true,
      suspect: json['suspect'] == true,
      hadData: json['data'] == true,
      role: role is String ? role : '',
    );
  }
}

/// THE SHOP'S DATA CANNOT BE OPENED, and the owner has not yet said what
/// to do: what the damaged-database screen shows.
class DatabaseTrouble {
  const DatabaseTrouble({
    required this.lost,
    required this.reason,
    required this.role,
    required this.atMs,
    this.keptAs,
  });

  /// The file is GONE (nothing could be set aside): it held a shop's data
  /// when the app last ran, and is not there now.
  final bool lost;

  /// For the developer.
  final String reason;

  /// The name the damaged file was set aside under, in the database
  /// folder; null when [lost].
  final String? keptAs;

  /// [HealthNote.role] as it was last known.
  final String role;

  final int atMs;

  @override
  String toString() => 'DatabaseTrouble(${lost ? 'lost' : keptAs}, $reason)';
}

class _Marker {
  _Marker({
    required this.state,
    required this.reason,
    required this.role,
    required this.atMs,
    required this.moves,
  });

  /// 'moving' (the renaming may be half done), 'aside', or 'lost'.
  String state;
  final String reason;
  final String role;
  final int atMs;

  /// [from, to] file names in the database folder.
  final List<List<String>> moves;

  String? get keptAs => moves.isEmpty ? null : moves.first[1];

  DatabaseTrouble get trouble => DatabaseTrouble(
        lost: state == 'lost',
        reason: reason,
        role: role,
        atMs: atMs,
        keptAs: keptAs,
      );

  Map<String, Object?> toJson() => {
        'v': 1,
        'state': state,
        'reason': reason,
        'role': role,
        'at': atMs,
        'moves': moves,
      };

  static _Marker fromJson(Object? json) {
    final map = json is Map ? json : const <Object?, Object?>{};
    final moves = <List<String>>[];
    final raw = map['moves'];
    if (raw is List) {
      for (final move in raw) {
        if (move is List &&
            move.length == 2 &&
            move[0] is String &&
            move[1] is String) {
          moves.add([move[0] as String, move[1] as String]);
        }
      }
    }
    final state = map['state'];
    final reason = map['reason'];
    final role = map['role'];
    final at = map['at'];
    return _Marker(
      // A marker cut short is a setting-aside that had begun.
      state: state is String ? state : 'moving',
      reason: reason is String ? reason : 'the marker could not be read',
      role: role is String ? role : '',
      atMs: at is int ? at : 0,
      moves: moves,
    );
  }
}

/// The health of the database at [dbPath]: the check of a start, the
/// setting-aside, and what the owner's choices on the screen do to the
/// files.
class DatabaseHealth {
  DatabaseHealth({
    required this.dbPath,
    DatabaseFactory? factory,
    DateTime Function()? clock,
    this.onEvent,
  })  : factory = factory ?? databaseFactory,
        _now = clock ?? DateTime.now;

  /// The live database file (`…/databases/souqi.db`).
  final String dbPath;
  final DatabaseFactory factory;
  final DateTime Function() _now;

  /// Told what the check found, in plain English — for the error log.
  final void Function(String message)? onEvent;

  /// The full check passes at most this long before it is run again.
  static const Duration fullCheckEvery = Duration(hours: 24);

  String get _dir => p.dirname(dbPath);

  String get notePath => p.join(_dir, 'souqi.health.json');

  String get markerPath => p.join(_dir, 'souqi.damaged.json');

  void _say(String message) {
    try {
      onEvent?.call(message);
    } on Object {
      // The log is not worth a start.
    }
  }

  // ---- The note ----------------------------------------------------------

  Future<HealthNote?> readNote() async {
    try {
      final file = File(notePath);
      if (!await file.exists()) return null;
      return HealthNote.fromJson(jsonDecode(await file.readAsString()));
    } on Object {
      // Unreadable is "nothing known": the next start checks in full.
      return null;
    }
  }

  Future<void> _writeJson(String path, Object json) async {
    final tmp = File('$path.tmp');
    await tmp.writeAsString(jsonEncode(json), flush: true);
    await tmp.rename(path);
  }

  /// Notes are a convenience: one that cannot be written costs a full
  /// check at the next start, never a start.
  Future<void> _writeNote(HealthNote note) async {
    try {
      await _writeJson(notePath, note.toJson());
    } on Object catch (error) {
      _say('health note not written: $error');
    }
  }

  Future<void> _updateNote(HealthNote Function(HealthNote note) change) async =>
      _writeNote(change(await readNote() ?? const HealthNote()));

  /// The database was opened and read: what it is, for the day it cannot
  /// be asked. [inUse] as [noteInUse].
  Future<void> noteOpened({
    required String role,
    required bool hadData,
    bool inUse = true,
  }) =>
      _updateNote(
        (note) => note.copyWith(
          role: role,
          hadData: note.hadData || hadData,
          inUse: inUse,
        ),
      );

  /// The app came to the screen ([inUse] true) or left it (false).
  Future<void> noteInUse(bool inUse) async {
    final note = await readNote();
    if (note == null || note.inUse == inUse) return;
    await _writeNote(note.copyWith(inUse: inUse));
  }

  // ---- The marker --------------------------------------------------------

  Future<_Marker?> _readMarker() async {
    final file = File(markerPath);
    if (!await file.exists()) return null;
    try {
      return _Marker.fromJson(jsonDecode(await file.readAsString()));
    } on Object {
      return _Marker.fromJson(null);
    }
  }

  /// Whether a damaged database waits for the owner's decision.
  Future<bool> pending() => File(markerPath).exists();

  /// What is being waited on, for the screen; null when nothing is.
  Future<DatabaseTrouble?> trouble() async => (await _readMarker())?.trouble;

  /// Finishes a renaming a killed start left half done. Never overwrites:
  /// a name that is taken is left alone.
  Future<void> _finishMoves(_Marker marker) async {
    if (marker.state != 'moving') return;
    for (final move in marker.moves) {
      final from = File(p.join(_dir, move[0]));
      final to = File(p.join(_dir, move[1]));
      if (await from.exists() && !await to.exists()) await from.rename(to.path);
    }
    marker.state = 'aside';
    await _writeJson(markerPath, marker.toJson());
  }

  String _two(int n) => n.toString().padLeft(2, '0');

  /// A name no file in the folder has yet.
  Future<String> _freeName() async {
    final now = _now();
    final stamp = '${now.year}${_two(now.month)}${_two(now.day)}-'
        '${_two(now.hour)}${_two(now.minute)}${_two(now.second)}';
    for (var n = 1;; n++) {
      final name = n == 1
          ? 'souqi.damaged-$stamp.db'
          : 'souqi.damaged-$stamp-$n.db';
      var taken = false;
      for (final suffix in databaseSidecars) {
        if (await File(p.join(_dir, '$name$suffix')).exists()) taken = true;
      }
      if (!taken) return name;
    }
  }

  /// SETS THE DATABASE ASIDE: the marker first, then the file and its
  /// journal files are renamed — the same bytes under another name.
  Future<DatabaseTrouble> _setAside(String reason, String role) async {
    final name = await _freeName();
    final base = p.basename(dbPath);
    final marker = _Marker(
      state: 'moving',
      reason: reason,
      role: role,
      atMs: _now().millisecondsSinceEpoch,
      moves: [
        for (final suffix in databaseSidecars)
          if (await File('$dbPath$suffix').exists())
            ['$base$suffix', '$name$suffix'],
      ],
    );
    await _writeJson(markerPath, marker.toJson());
    await _finishMoves(marker);
    _say('database set aside as $name: $reason');
    return marker.trouble;
  }

  // ---- Looking -----------------------------------------------------------

  /// One look at the database file at [path]: its bytes, a read-only open,
  /// and with [full] every page — on a throwaway copy when a hot journal
  /// lies beside it. [deep]: the indexes too ([probeReadOnly]).
  Future<FileLook> look(
    String path, {
    required bool full,
    bool expectTables = false,
    bool deep = false,
  }) async {
    final signs = await readHeaderSigns(path);
    if (!signs.isSound) return signs;
    var onCopy = signs.hotJournal;
    if (!onCopy) {
      final probe = await probeReadOnly(
        path,
        factory: factory,
        full: full,
        deep: deep,
      );
      if (probe.state != FileState.unsure || !probe.hotJournal) return probe;
      onCopy = true;
    }
    return inspectCopy(
      path,
      factory: factory,
      // More than a page or two is more than an empty database.
      expectTables:
          expectTables || signs.lengthBytes > 2 * signs.pageSize,
      deep: deep,
    );
  }

  bool _fullCheckDue(HealthNote? note) {
    if (note == null) return true;
    if (note.suspect || note.inUse) return true;
    final since = _now().millisecondsSinceEpoch - note.fullCheckAtMs;
    // A clock that went back is no reason to skip a day's check.
    return since < 0 || since >= fullCheckEvery.inMilliseconds;
  }

  /// THE CHECK OF AN APP START, before the database is opened. Null = the
  /// app may open it. Otherwise the database is NOT to be opened: it was
  /// set aside (or is gone), and the returned trouble is what to show.
  ///
  /// HOW FAR THE LOOK GOES. Steps 1 and 2 — the bytes and the read-only
  /// open — at every start; they cost a few milliseconds whatever the size
  /// of the shop. The full check, which reads the whole file, when there
  /// is a reason to: the app was last seen IN USE (it was killed with the
  /// shop open, or the phone lost power — the moment a file gets damaged),
  /// the background engine's nightly look found something, a hot journal
  /// lies beside the file, nothing is known about the file yet (the first
  /// start of this version) — and otherwise once in [fullCheckEvery].
  Future<DatabaseTrouble?> checkAtStart() async {
    await _sweepNightCopy();
    final marker = await _readMarker();
    if (marker != null) {
      // Still undecided from an earlier start. Nothing is looked at and
      // nothing is opened — except to see that the decision was carried
      // out after all (a restore that finished as the app was killed).
      await _finishMoves(marker);
      if (await _decisionCarriedOut()) {
        await File(markerPath).delete();
        _say('the set-aside marker was stale: a shop is at the path');
        return null;
      }
      return marker.trouble;
    }

    final note = await readNote();
    final full = _fullCheckDue(note);
    final found = await look(
      dbPath,
      full: full,
      expectTables: note?.hadData ?? false,
    );
    switch (found.state) {
      case FileState.absent:
        if (note == null || !note.hadData) return null;
        // A shop was here. An empty file is still a file: it is set aside
        // like any other, so nothing at all is written over.
        final reason = found.reason.isEmpty
            ? 'the database file is not there'
            : 'the database file is empty (0 bytes)';
        if (await File(dbPath).exists()) {
          return _setAside(reason, note.role);
        }
        final lost = _Marker(
          state: 'lost',
          reason: reason,
          role: note.role,
          atMs: _now().millisecondsSinceEpoch,
          moves: [],
        );
        await _writeJson(markerPath, lost.toJson());
        _say('database lost: $reason');
        return lost.trouble;
      case FileState.damaged:
        return _setAside(found.reason, note?.role ?? '');
      case FileState.unsure:
        // Evidence of nothing: the app starts as it always did.
        _say('database not checked: ${found.reason}');
        return null;
      case FileState.sound:
        if (found.full) {
          await _writeNote(
            (note ?? const HealthNote()).copyWith(
              fullCheckAtMs: _now().millisecondsSinceEpoch,
              suspect: false,
            ),
          );
        }
        return null;
    }
  }

  /// A STATEMENT FOUND THE FILE DAMAGED while the app ran: whatever happens
  /// next — the app may be killed before anything is done about it — the
  /// next start runs the full check.
  Future<void> noteSuspect() =>
      _updateNote((note) => note.copyWith(suspect: true));

  /// The same in a running app, ONCE ITS DATABASE IS CLOSED: the file is
  /// looked at in full, indexes included, and set aside when it is damaged
  /// — as at a start ([checkAtStart]), with the same answer. Null = nothing
  /// wrong was found, or it could not be looked at: the app may open it.
  Future<DatabaseTrouble?> setAsideIfDamaged() async {
    final waiting = await trouble();
    if (waiting != null) return waiting;
    final found = await look(dbPath, full: true, expectTables: true, deep: true);
    if (found.state != FileState.damaged) {
      // (A file that is gone is the next check's to report.)
      _say('running: the file was not set aside ($found)');
      return null;
    }
    return _setAside(found.reason, (await readNote())?.role ?? '');
  }

  /// Whether a sound database WITH A SHOP IN IT is at [dbPath] although a
  /// marker says the owner has not decided: a restore that was committed
  /// just as the app was killed. (An empty database there decides nothing:
  /// it is what a choice that was interrupted leaves behind.)
  Future<bool> _decisionCarriedOut() async {
    final signs = await readHeaderSigns(dbPath);
    if (!signs.isSound || signs.hotJournal) return false;
    if (!(await probeReadOnly(dbPath, factory: factory, full: false))
        .isSound) {
      return false;
    }
    return await _holdsAShop(dbPath) == true;
  }

  /// Read-only: whether the database at [path] was set up or holds
  /// anything a shop makes. Null = it could not be asked.
  Future<bool?> _holdsAShop(String path) async {
    try {
      final db = await factory.openDatabase(
        path,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
      );
      try {
        final rows = await db.rawQuery(
          "SELECT (SELECT value FROM settings WHERE key = 'setup_done') "
          "= '1' AS done, "
          'EXISTS (SELECT 1 FROM invoices) AS sold, '
          'EXISTS (SELECT 1 FROM products) AS listed, '
          'EXISTS (SELECT 1 FROM customers) AS known',
        );
        return rows.first.values.any((value) => value == 1);
      } finally {
        await db.close();
      }
    } on Object {
      return null;
    }
  }

  /// THE BACKGROUND ENGINE asks before it opens the database: false = stay
  /// away. It never sets anything aside and never shows anything — it
  /// leaves that to the app's next start, and says what it saw in the note
  /// ([HealthNote.suspect]) so that start checks in full.
  ///
  /// It has the time for the full check, and runs it every night: a
  /// damaged page that a query of the job would have tripped over (on a
  /// connection that Android answers by deleting the file) is found here
  /// first. ALWAYS in full — also when the note says the app is in use: a
  /// note left by an app that was killed says so for ever, and that is the
  /// very night the file may be damaged.
  ///
  /// NO SALE WAITS FOR IT (app 1.4.6). Until 1.4.5 the live file was
  /// checked, under a read lock: a sale saved in that moment waited up to
  /// the database's busy timeout. Now a COPY is checked
  /// ([copyWhileStill]), which touches no lock at all — and by
  /// [quickCheck], the phone's own SQLite on a thread of its own: sqflite
  /// has ONE thread for all the connections of the process, so a long check
  /// through it would hold up the sale although the copy is nobody's. (In
  /// the tests, without [quickCheck], it goes through [factory].) A shop so
  /// busy that no still moment is found, or a phone without room for a
  /// copy: not checked tonight — the app's next start checks once a day by
  /// itself.
  Future<bool> safeForBackground({
    QuickCheck? quickCheck,
    Duration pause = const Duration(seconds: 2),
  }) async {
    if (await pending()) return false;
    final signs = await readHeaderSigns(dbPath);
    if (signs.state == FileState.damaged) {
      await _updateNote((note) => note.copyWith(suspect: true));
      _say('background: database looks damaged (${signs.reason})');
      return false;
    }
    if (signs.state != FileState.sound || signs.hotJournal) {
      // Absent, unreadable for a moment, or mid-write by the app itself:
      // as before this check existed.
      return true;
    }
    var fault = await _faultOfACopy(quickCheck, pause);
    // (A copy that looks damaged is judged twice: the shop's nightly job
    // does not stop for a copy that went wrong.)
    if (fault != null) fault = await _faultOfACopy(quickCheck, pause) ?? fault;
    if (fault != null) {
      await _updateNote((note) => note.copyWith(suspect: true));
      _say('background: database looks damaged ($fault)');
      return false;
    }
    return true;
  }

  Directory get _nightDir => Directory(p.join(_dir, 'souqi.night-check'));

  /// What is wrong with a fresh copy of the database; null = nothing, or it
  /// could not be looked at.
  Future<String?> _faultOfACopy(QuickCheck? quickCheck, Duration pause) async {
    final scratch = _nightDir;
    try {
      if (await scratch.exists()) await scratch.delete(recursive: true);
      final copy = p.join(scratch.path, 'copy.db');
      if (!await copyWhileStill(dbPath, copy, pause: pause)) {
        _say('background: no still copy, the database was not checked');
        return null;
      }
      if (quickCheck == null) {
        final probe = await probeReadOnly(copy, factory: factory, full: true);
        return probe.state == FileState.damaged ? probe.reason : null;
      }
      try {
        return _quickCheckFault([
          for (final line in await quickCheck(copy)) {'quick_check': line},
        ]);
      } on Object catch (error) {
        if (saysDatabaseIsDamaged(error)) return _short(error);
        _say('background: the copy was not checked (${_short(error)})');
        return null;
      }
    } on FileSystemException catch (error) {
      _say('background: the database was not copied (${_short(error)})');
      return null;
    } finally {
      try {
        if (await scratch.exists()) await scratch.delete(recursive: true);
      } on FileSystemException {
        // The next check starts by deleting it.
      }
    }
  }

  /// A copy a killed nightly check left behind (it is as large as the
  /// shop): gone with the next start of the app. One of the last hour may
  /// still be in use.
  Future<void> _sweepNightCopy() async {
    try {
      final scratch = _nightDir;
      if (!await scratch.exists()) return;
      final age = DateTime.now().difference((await scratch.stat()).modified);
      if (age.inMinutes.abs() >= 60) await scratch.delete(recursive: true);
    } on FileSystemException {
      // The next night deletes it.
    }
  }

  // ---- The owner's choices -----------------------------------------------

  /// "TRY AGAIN": the set-aside file is checked once more, in full — and
  /// put back under its own name when nothing is wrong with it (a file
  /// that could not be read for a moment). Null = the app may open the
  /// database; otherwise it is still what it was.
  Future<DatabaseTrouble?> tryAgain() async {
    final marker = await _readMarker();
    if (marker == null) return null;
    await _finishMoves(marker);
    if (await _decisionCarriedOut()) {
      await File(markerPath).delete();
      return null;
    }
    final kept = marker.keptAs;
    if (marker.state == 'lost' || kept == null) return marker.trouble;
    final keptPath = p.join(_dir, kept);
    final found =
        await look(keptPath, full: true, expectTables: true, deep: true);
    if (!found.isSound) {
      _say('try again: still damaged (${found.reason})');
      return marker.trouble;
    }
    // Sound after all. It goes back only to names that are free. A file
    // that is in its place — the EMPTY database an interrupted choice left
    // there — is not deleted either: it is moved out of the way under a
    // name of its own. Anything that is not plainly empty stays, and so
    // does the screen.
    if (await File(dbPath).exists()) {
      final there = await readHeaderSigns(dbPath);
      final empty = there.state == FileState.absent ||
          (there.isSound &&
              !there.hotJournal &&
              (await probeReadOnly(dbPath, factory: factory, full: false))
                  .isSound &&
              await _holdsAShop(dbPath) == false);
      if (!empty) return marker.trouble;
    }
    final unused =
        (await _freeName()).replaceFirst('souqi.damaged-', 'souqi.unused-');
    for (final suffix in databaseSidecars) {
      final file = File('$dbPath$suffix');
      final to = File(p.join(_dir, '$unused$suffix'));
      if (await file.exists() && !await to.exists()) {
        await file.rename(to.path);
      }
    }
    for (final suffix in databaseSidecars) {
      // A journal file under the database's name that is not the kept
      // file's own would be read as its journal: nothing goes back then.
      if (await File('$dbPath$suffix').exists()) return marker.trouble;
    }
    for (final move in marker.moves) {
      final from = File(p.join(_dir, move[1]));
      final to = File(p.join(_dir, move[0]));
      if (await from.exists() && !await to.exists()) await from.rename(to.path);
    }
    await File(markerPath).delete();
    await _updateNote(
      (note) => note.copyWith(
        fullCheckAtMs: _now().millisecondsSinceEpoch,
        suspect: false,
        inUse: false,
      ),
    );
    _say('try again: the file is sound and back in its place');
    return null;
  }

  /// THE OWNER DECIDED — a backup was restored, or the shop starts empty —
  /// and a database is open at [dbPath] again: the marker goes. The file
  /// that was set aside STAYS where it is, under the name it was given;
  /// nothing in the app ever deletes it.
  Future<void> resolved() async {
    final marker = File(markerPath);
    if (await marker.exists()) await marker.delete();
    await _updateNote(
      (note) => note.copyWith(
        fullCheckAtMs: _now().millisecondsSinceEpoch,
        suspect: false,
      ),
    );
  }
}
