import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/database_health.dart';
import 'package:souqi/data/dev/invoice_seeder.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// A factory whose every open fails with an error that says nothing about
/// the file — a phone on which the look itself cannot be taken.
class _CannotOpen implements DatabaseFactory {
  @override
  Future<Database> openDatabase(String path, {OpenDatabaseOptions? options}) =>
      throw StateError('the file is busy');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A DAMAGED DATABASE IS FOUND BEFORE IT IS OPENED, AND SET ASIDE AS IT IS
/// (app 1.4.5, lib/data/db/database_health.dart).
///
/// Real database FILES made by the app's own `AppDatabase.open`, with a few
/// hundred invoices in them, damaged the ways a phone damages a file: its
/// first bytes overwritten, cut short, a page inside a table overwritten.
/// What is asserted, every time: the damage is found without the file being
/// opened for writing, the file is renamed — the SAME BYTES, with the
/// journal files beside it — and nothing is left under the database's name
/// for anything to open.
void main() {
  setUpAll(sqfliteFfiInit);

  late Directory root;
  late String dir;
  late String path;
  late DateTime now;
  late List<String> events;

  /// The page a table begins on, and the size of a page, of the shop made
  /// by [makeShop].
  late int linesRootPage;
  late int pageSize;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('souqi-health-');
    dir = p.join(root.path, 'databases');
    await Directory(dir).create(recursive: true);
    path = p.join(dir, AppDatabase.fileName);
    now = DateTime(2026, 12, 13, 10);
    events = [];
  });

  tearDown(() async {
    try {
      await root.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle for a moment.
    }
  });

  DatabaseHealth health({DatabaseFactory? factory}) => DatabaseHealth(
        dbPath: path,
        factory: factory ?? databaseFactoryFfi,
        clock: () => now,
        onEvent: events.add,
      );

  /// A shop that was set up and has sold [invoices] times — closed, as the
  /// file lies on the phone between two runs of the app.
  Future<void> makeShop({int invoices = 300}) async {
    final appDb =
        await AppDatabase.open(factory: databaseFactoryFfi, path: path);
    await appDb.db.update(
      'currencies',
      {'rate_num': 13000, 'rate_den': 1, 'rate_updated_at': 1},
      where: 'code = ?',
      whereArgs: ['USD'],
    );
    await SettingsRepository(appDb.db).setString(SettingsKeys.setupDone, '1');
    await insertProduct(appDb.db, name: 'Sugar');
    expect(await seedTestInvoices(appDb.db, count: invoices), invoices);
    linesRootPage = (await appDb.db.rawQuery(
      "SELECT rootpage FROM sqlite_master WHERE name = 'invoice_items'",
    ))
        .single['rootpage']! as int;
    pageSize = (await appDb.db.rawQuery('PRAGMA page_size'))
        .single
        .values
        .single! as int;
    await appDb.close();
  }

  /// What the running app writes down after a start (`DatabaseGuard`).
  Future<void> appRan({
    String role = 'S',
    bool leftProperly = true,
    bool hadData = true,
  }) =>
      health().noteOpened(role: role, hadData: hadData, inUse: !leftProperly);

  Uint8List bytes([String? of]) => File(of ?? path).readAsBytesSync();

  void write(List<int> content, [String? to]) =>
      File(to ?? path).writeAsBytesSync(content, flush: true);

  /// Everything in the database folder, by name.
  List<String> names() => [
        for (final entry in Directory(dir).listSync())
          p.basename(entry.path),
      ]..sort();

  Future<int> invoicesIn(String file) async {
    final db = await databaseFactoryFfi.openDatabase(
      file,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    try {
      return (await db.rawQuery('SELECT COUNT(*) AS n FROM invoices'))
          .single['n']! as int;
    } finally {
      await db.close();
    }
  }

  // ---- The ways a file is damaged ---------------------------------------

  /// Its first bytes are something else (a file written over from its
  /// beginning).
  void breakHeader() {
    final content = bytes();
    content.setRange(0, 16, List.filled(16, 0x5a));
    write(content);
  }

  /// The second half of it is not there (a write that never finished, a
  /// full disk): cut in the middle of a page.
  void cutShort({bool atAPage = false}) {
    final content = bytes();
    final pages = content.length ~/ pageSize;
    final keep = atAPage
        ? (pages ~/ 2) * pageSize
        : (pages ~/ 2) * pageSize + pageSize ~/ 3;
    write(content.sublist(0, keep));
  }

  /// One page in the middle of the invoice lines is noise; the header and
  /// the length of the file are as they were.
  void breakATablePage() {
    final content = bytes();
    final at = (linesRootPage - 1) * pageSize;
    expect(at, greaterThan(pageSize), reason: 'not the first page');
    expect(at + pageSize, lessThanOrEqualTo(content.length));
    for (var i = 0; i < pageSize; i++) {
      content[at + i] = (i * 31 + 7) & 0xff;
    }
    write(content);
  }

  /// What every set-aside is held to: [damaged] — the bytes as they were
  /// found — is in the folder under the name the screen shows, nothing is
  /// under the database's own name, and neither engine may open anything.
  Future<void> expectSetAside(
    DatabaseTrouble? trouble,
    Uint8List damaged, {
    String role = 'S',
  }) async {
    expect(trouble, isNotNull, reason: 'the damage was not found');
    expect(trouble!.lost, isFalse);
    expect(trouble.role, role);
    final kept = trouble.keptAs;
    expect(kept, 'souqi.damaged-20261213-100000.db');
    expect(File(path).existsSync(), isFalse,
        reason: 'nothing is left for an open to find — or to write over');
    expect(bytes(p.join(dir, kept)), damaged,
        reason: 'the file that was set aside is the damaged file, byte for '
            'byte');
    final h = health();
    expect(await h.pending(), isTrue);
    expect(await h.safeForBackground(), isFalse,
        reason: 'the background engine stays away');
    expect(Directory(p.join(dir, 'souqi.health-check')).existsSync(), isFalse);
  }

  group('a sound database', () {
    test('starts as before: the file is not written, nothing is moved, and '
        'the day of the check is noted', () async {
      await makeShop();
      final before = bytes();
      final stamp = File(path).lastModifiedSync();

      expect(await health().checkAtStart(), isNull);

      expect(bytes(), before);
      expect(File(path).lastModifiedSync(), stamp);
      expect(names(), ['souqi.db', 'souqi.health.json']);
      final note = (await health().readNote())!;
      expect(note.fullCheckAtMs, now.millisecondsSinceEpoch);
      expect(await health().pending(), isFalse);
      expect(await health().trouble(), isNull);
      expect(await health().safeForBackground(), isTrue);
      expect(events, isEmpty);
    });

    test('a new phone — no file at all — and a database made a moment ago '
        'start with nothing said', () async {
      expect(await health().checkAtStart(), isNull);
      expect(names(), isEmpty, reason: 'nothing is created by looking');
      expect(await health().safeForBackground(), isTrue);

      final appDb =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      await appDb.close();
      expect(await health().checkAtStart(), isNull);
      await appRan(hadData: false);
      expect(await health().checkAtStart(), isNull);
      expect(await health().pending(), isFalse);
    });

    test('the full check runs when nothing is known yet, when the app was '
        'last seen in use, when the background engine saw something, when '
        'the clock went back — and otherwise once a day', () async {
      await makeShop();
      Future<int> checkedAt() async =>
          (await health().readNote())!.fullCheckAtMs;
      Future<void> start() async =>
          expect(await health().checkAtStart(), isNull);
      final t0 = now;

      // Nothing known: the first start of this version.
      await start();
      expect(await checkedAt(), t0.millisecondsSinceEpoch);

      // The app ran and went to the background as it should.
      await appRan();
      now = t0.add(const Duration(hours: 1));
      await start();
      expect(await checkedAt(), t0.millisecondsSinceEpoch,
          reason: 'checked today: only the cheap look');
      now = t0.add(const Duration(hours: 23, minutes: 59));
      await start();
      expect(await checkedAt(), t0.millisecondsSinceEpoch);

      // A day later.
      now = t0.add(const Duration(hours: 24));
      await start();
      expect(await checkedAt(), now.millisecondsSinceEpoch);
      final day2 = now;

      // Killed with the shop on the screen.
      await appRan(leftProperly: false);
      now = day2.add(const Duration(minutes: 5));
      await start();
      expect(await checkedAt(), now.millisecondsSinceEpoch,
          reason: 'last seen in use: the full check');
      final afterKill = now;

      // It came to the screen and left it again (`DatabaseGuard`).
      await health().noteInUse(true);
      await health().noteInUse(false);
      now = afterKill.add(const Duration(minutes: 5));
      await start();
      expect(await checkedAt(), afterKill.millisecondsSinceEpoch);

      // The phone's clock was set back two days.
      now = afterKill.subtract(const Duration(days: 2));
      await start();
      expect(await checkedAt(), now.millisecondsSinceEpoch,
          reason: 'a clock that went back does not skip a check');
    });

    test('the nightly check holds nobody up (app 1.4.6): it runs on a copy — '
        'a sale is saved while it runs, and nothing of the copy stays',
        () async {
      await makeShop(invoices: 40);
      await appRan();
      final live = await databaseFactoryFfi.openDatabase(path);
      addTearDown(live.close);
      String? checked;
      var sales = 0;
      final sound = await health().safeForBackground(
        pause: Duration.zero,
        quickCheck: (copy) async {
          checked = copy;
          expect(File(copy).existsSync(), isTrue);
          // A long check of a large shop — and the shop goes on selling.
          for (var i = 0; i < 20; i++) {
            final watch = Stopwatch()..start();
            await live.transaction(
              (txn) => txn.insert('customers', {
                'name': 'Sale $i',
                'name_norm': 'sale $i',
                'created_at': 1,
              }),
            );
            expect(watch.elapsedMilliseconds, lessThan(1000));
            sales++;
          }
          return ['ok'];
        },
      );
      expect(sound, isTrue);
      expect(sales, 20);
      expect(p.basename(p.dirname(checked!)), 'souqi.night-check');
      expect(Directory(p.dirname(checked!)).existsSync(), isFalse);
    });

    test('a shop that writes all the time is not checked tonight — and not '
        'kept waiting; a fault is believed only when a second copy has it',
        () async {
      await makeShop();
      await appRan();
      final copy = p.join(dir, 'copy.db');
      // Somebody saves while each copy is made.
      var writes = 0;
      final live = await databaseFactoryFfi.openDatabase(path);
      addTearDown(live.close);
      var going = true;
      final writer = () async {
        while (going) {
          await live.insert('customers', {
            'name': 'x$writes',
            'name_norm': 'x$writes',
            'created_at': 1,
          });
          writes++;
        }
      }();
      final made = await copyWhileStill(
        path,
        copy,
        tries: 3,
        pause: const Duration(milliseconds: 50),
      );
      going = false;
      await writer;
      expect(writes, greaterThan(0));
      // Either a still moment was found — then the copy is whole — or none.
      if (made) {
        final probe = await probeReadOnly(
          copy,
          factory: databaseFactoryFfi,
          full: true,
        );
        expect(probe.state, isNot(FileState.damaged));
      } else {
        expect(File(copy).existsSync(), isFalse);
      }

      var looks = 0;
      expect(
        await health().safeForBackground(
          pause: Duration.zero,
          quickCheck: (_) async {
            looks++;
            return ['Page 7 is never used'];
          },
        ),
        isFalse,
      );
      expect(looks, 2);
    });

    test('a look that cannot be taken decides nothing: the app starts as it '
        'always did, and the file stays where it is', () async {
      await makeShop();
      await appRan(leftProperly: false);
      final before = bytes();

      final blind = health(factory: _CannotOpen());
      expect(await blind.checkAtStart(), isNull);
      expect(await blind.safeForBackground(), isTrue);

      expect(bytes(), before);
      expect(await blind.pending(), isFalse);
      expect(events.single, contains('database not checked'));
    });

    test('a database with a transaction that never finished beside it (the '
        'phone lost power in the middle of a sale) is not a damaged one: it '
        'is checked on a copy, and SQLite rolls it back when the app opens '
        'it', () async {
      await makeShop(invoices: 40);
      await appRan(leftProperly: false);
      final sold = await invoicesIn(path);

      // A write caught half-way: pages of it are in the file already, the
      // journal that undoes them lies beside it. (A table of the test's
      // own, so that no rule of the shop's tables is in the way.)
      const fill = 'WITH RECURSIVE n(i) AS '
          '(SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 400) ';
      final live = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      await live.execute('CREATE TABLE zz_fill (i INTEGER PRIMARY KEY, x TEXT)');
      await live.execute(
        '${fill}INSERT INTO zz_fill SELECT i, hex(randomblob(200)) FROM n',
      );
      Future<Object?> filled(DatabaseExecutor db) async =>
          (await db.rawQuery('SELECT group_concat(x) AS all_x FROM zz_fill'))
              .single['all_x'];
      final committed = await filled(live);
      final asCommitted = bytes();
      await live.execute('PRAGMA cache_size = 5');
      await live.execute('BEGIN IMMEDIATE');
      await live.execute('UPDATE zz_fill SET x = hex(randomblob(200))');
      final halfWritten = bytes();
      final journal = bytes('$path-journal');
      await live.execute('COMMIT');
      await live.close();
      expect(halfWritten, isNot(asCommitted),
          reason: 'the test wrote nothing into the file before its commit');
      write(halfWritten);
      write(journal, '$path-journal');
      expect((await readHeaderSigns(path)).hotJournal, isTrue,
          reason: 'the test did not make a hot journal');

      expect(await health().checkAtStart(), isNull);

      expect(bytes(), halfWritten, reason: 'only the copy was opened');
      expect(bytes('$path-journal'), journal);
      expect(names(), ['souqi.db', 'souqi.db-journal', 'souqi.health.json']);
      // And the app's own open finds the shop as it was before that write.
      final appDb =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      expect(await filled(appDb.db), committed);
      expect(
        (await appDb.db.rawQuery('SELECT COUNT(*) AS n FROM invoices'))
            .single['n'],
        sold,
      );
      await appDb.close();
    });
  });

  group('damage is found before the database is opened', () {
    test('a broken header', () async {
      await makeShop();
      await appRan();
      breakHeader();
      final damaged = bytes();

      final trouble = await health().checkAtStart();

      await expectSetAside(trouble, damaged);
      expect(trouble!.reason, contains('does not begin as an SQLite database'));
      expect(names(), [
        'souqi.damaged-20261213-100000.db',
        'souqi.damaged.json',
        'souqi.health.json',
      ]);
      expect(events.single, contains('set aside'));
    });

    test('a file cut short in the middle', () async {
      await makeShop();
      await appRan();
      cutShort();
      final damaged = bytes();

      final trouble = await health().checkAtStart();

      await expectSetAside(trouble, damaged);
      expect(trouble!.reason, contains('cut short'));
    });

    test('a file cut short at the end of a page (half its pages are gone)',
        () async {
      await makeShop();
      await appRan();
      cutShort(atAPage: true);
      final damaged = bytes();

      final trouble = await health().checkAtStart();

      await expectSetAside(trouble, damaged);
      expect(trouble!.reason, contains('cut short'));
      expect(trouble.reason, contains('pages are there'));
    });

    test('a file of a few bytes, and one that is no database at all',
        () async {
      await makeShop();
      await appRan();
      write(utf8.encode('SQLite format 3'));
      var damaged = bytes();
      var trouble = await health().checkAtStart();
      await expectSetAside(trouble, damaged);
      expect(trouble!.reason, contains('header'));

      // The owner starts empty; later the new file is written over too.
      await health().resolved();
      now = now.add(const Duration(minutes: 1));
      write(List.generate(8192, (i) => (i * 7) & 0xff));
      damaged = bytes();
      trouble = await health().checkAtStart();
      expect(trouble!.keptAs, 'souqi.damaged-20261213-100100.db');
      expect(bytes(p.join(dir, trouble.keptAs)), damaged);
      expect(File(path).existsSync(), isFalse);
      expect(File(p.join(dir, 'souqi.damaged-20261213-100000.db')).existsSync(),
          isTrue,
          reason: 'the first one is still kept');
    });

    test('a page inside a table (the invoice lines), the app having been '
        'killed in use: the full check finds it', () async {
      await makeShop();
      await appRan(leftProperly: false);
      breakATablePage();
      final damaged = bytes();
      // Neither the bytes of the header nor the schema show it.
      expect((await readHeaderSigns(path)).isSound, isTrue);
      expect(
        (await probeReadOnly(path, factory: databaseFactoryFfi, full: false))
            .isSound,
        isTrue,
      );

      final trouble = await health().checkAtStart();

      await expectSetAside(trouble, damaged);
      expect(saysDatabaseIsDamaged(trouble!.reason) ||
          trouble.reason.contains('quick_check'), isTrue,
          reason: trouble.reason);
    });

    test('a page inside a table, on the first start of this version (nothing '
        'is known about the file yet)', () async {
      await makeShop();
      breakATablePage();
      final damaged = bytes();

      final trouble = await health().checkAtStart();

      await expectSetAside(trouble, damaged, role: '');
    });

    test('a page inside a table of a shop that was closed properly and '
        'checked today: the start is as fast as before and does not see it '
        '— the background engine finds it that night and stays away, and '
        'the next start sets it aside', () async {
      await makeShop();
      expect(await health().checkAtStart(), isNull);
      await appRan();
      breakATablePage();
      final damaged = bytes();

      now = now.add(const Duration(hours: 2));
      expect(await health().checkAtStart(), isNull,
          reason: 'THE LIMIT of the cheap look: a page deep in the file is '
              'read by the full check only');
      expect(bytes(), damaged);
      await appRan();

      // The night's job, in its own engine.
      expect(await health().safeForBackground(), isFalse);
      expect(bytes(), damaged, reason: 'it sets nothing aside itself');
      expect(File(path).existsSync(), isTrue);
      expect((await health().readNote())!.suspect, isTrue);
      expect(await health().safeForBackground(), isFalse);

      now = DateTime(2026, 12, 13, 10);
      await expectSetAside(await health().checkAtStart(), damaged);
    });

    test('…and without a job that night, the next day\'s start finds it',
        () async {
      await makeShop();
      expect(await health().checkAtStart(), isNull);
      await appRan();
      breakATablePage();
      final damaged = bytes();
      final found = now.add(const Duration(hours: 24));
      now = found.subtract(const Duration(minutes: 1));
      expect(await health().checkAtStart(), isNull);

      now = found;
      final trouble = await health().checkAtStart();

      expect(trouble, isNotNull);
      expect(trouble!.keptAs, 'souqi.damaged-20261214-100000.db');
      expect(bytes(p.join(dir, trouble.keptAs)), damaged);
      expect(File(path).existsSync(), isFalse);
    });

    test('the background engine looks at every page also when the note says '
        'the app is in use — the note an app that was KILLED leaves behind',
        () async {
      await makeShop();
      expect(await health().checkAtStart(), isNull);
      await appRan(leftProperly: false);
      breakATablePage();
      final damaged = bytes();

      expect(await health().safeForBackground(), isFalse);

      expect((await health().readNote())!.suspect, isTrue);
      expect(bytes(), damaged);
      expect(await health().pending(), isFalse);
    });

    test('the background engine stays away from a broken header and a cut '
        'file too, and moves nothing', () async {
      await makeShop();
      await appRan();
      breakHeader();
      final damaged = bytes();

      expect(await health().safeForBackground(), isFalse);

      expect(bytes(), damaged);
      expect(await health().pending(), isFalse,
          reason: 'what is done about it is the app\'s, on the screen');
      expect((await health().readNote())!.suspect, isTrue);
      expect(events.single, contains('background'));
    });
  });

  group('what is set aside', () {
    test('the journal files go with the database, each byte for byte',
        () async {
      await makeShop();
      await appRan(role: 'H');
      breakHeader();
      write(List.generate(700, (i) => i & 0xff), '$path-journal');
      write(List.generate(900, (i) => (i * 3) & 0xff), '$path-wal');
      write(List.generate(300, (i) => (i * 5) & 0xff), '$path-shm');
      final damaged = {
        for (final suffix in databaseSidecars) suffix: bytes('$path$suffix'),
      };

      final trouble = await health().checkAtStart();

      await expectSetAside(trouble, damaged['']!, role: 'H');
      for (final suffix in databaseSidecars) {
        expect(File('$path$suffix').existsSync(), isFalse, reason: suffix);
        expect(
          bytes(p.join(dir, '${trouble!.keptAs}$suffix')),
          damaged[suffix],
          reason: suffix,
        );
      }
    });

    test('a name that is taken is never written over', () async {
      await makeShop();
      await appRan();
      breakHeader();
      final damaged = bytes();
      final taken = p.join(dir, 'souqi.damaged-20261213-100000.db');
      write(utf8.encode('an earlier one'), taken);
      write(utf8.encode('its journal'),
          p.join(dir, 'souqi.damaged-20261213-100000-2.db-journal'));

      final trouble = await health().checkAtStart();

      expect(trouble!.keptAs, 'souqi.damaged-20261213-100000-3.db');
      expect(bytes(p.join(dir, trouble.keptAs)), damaged);
      expect(utf8.decode(bytes(taken)), 'an earlier one');
    });

    test('the next start shows the same file again: nothing is looked at, '
        'moved or opened a second time', () async {
      await makeShop();
      await appRan(role: 'C');
      breakHeader();
      final damaged = bytes();
      final first = await health().checkAtStart();
      final listed = names();

      now = now.add(const Duration(days: 3));
      final again = await health().checkAtStart();

      expect(again!.keptAs, first!.keptAs);
      expect(again.reason, first.reason);
      expect(again.role, 'C');
      expect(again.atMs, first.atMs);
      expect(names(), listed);
      expect(bytes(p.join(dir, again.keptAs)), damaged);
      expect((await health().trouble())!.keptAs, first.keptAs);
    });

    test('a start killed half-way through the renaming is finished by the '
        'next one', () async {
      await makeShop();
      await appRan();
      breakHeader();
      write(List.generate(700, (i) => i & 0xff), '$path-journal');
      final damaged = bytes();
      final journal = bytes('$path-journal');
      // The marker was written, the database renamed — and then the phone
      // went off.
      File(p.join(dir, 'souqi.damaged.json')).writeAsStringSync(jsonEncode({
        'v': 1,
        'state': 'moving',
        'reason': 'header: the file does not begin as an SQLite database',
        'role': 'S',
        'at': now.millisecondsSinceEpoch,
        'moves': [
          ['souqi.db', 'souqi.damaged-20261213-100000.db'],
          ['souqi.db-journal', 'souqi.damaged-20261213-100000.db-journal'],
        ],
      }));
      File(path).renameSync(p.join(dir, 'souqi.damaged-20261213-100000.db'));

      final trouble = await health().checkAtStart();

      await expectSetAside(trouble, damaged);
      expect(File('$path-journal').existsSync(), isFalse);
      expect(
        bytes(p.join(dir, 'souqi.damaged-20261213-100000.db-journal')),
        journal,
      );
    });

    test('a marker that cannot be read still keeps every database closed',
        () async {
      File(p.join(dir, 'souqi.damaged.json')).writeAsStringSync('{"v":1,"sta');

      final trouble = await health().checkAtStart();

      expect(trouble, isNotNull);
      expect(trouble!.keptAs, isNull);
      expect(await health().safeForBackground(), isFalse);
      expect(File(path).existsSync(), isFalse);
    });
  });

  group('the file is gone', () {
    test('a shop was here and there is no file: said, not started as a new '
        'shop', () async {
      await makeShop();
      await appRan(role: 'C');
      File(path).deleteSync();

      final trouble = await health().checkAtStart();

      expect(trouble!.lost, isTrue);
      expect(trouble.keptAs, isNull);
      expect(trouble.role, 'C');
      expect(File(path).existsSync(), isFalse);
      expect(await health().safeForBackground(), isFalse);
      expect((await health().tryAgain())!.lost, isTrue);
      expect((await health().checkAtStart())!.lost, isTrue);
    });

    test('an EMPTY file where the shop was is set aside like any other',
        () async {
      await makeShop();
      await appRan();
      write(const []);

      final trouble = await health().checkAtStart();

      expect(trouble!.lost, isFalse);
      expect(trouble.keptAs, 'souqi.damaged-20261213-100000.db');
      expect(bytes(p.join(dir, trouble.keptAs)), isEmpty);
      expect(File(path).existsSync(), isFalse);
    });

    test('a phone that never held a shop starts on no file as it always did',
        () async {
      final appDb =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      await appDb.close();
      await appRan(hadData: false);
      File(path).deleteSync();

      expect(await health().checkAtStart(), isNull);
      expect(await health().pending(), isFalse);
    });
  });

  group('"Try again"', () {
    test('a file that is still damaged stays where it was kept', () async {
      await makeShop();
      await appRan();
      breakATablePage();
      await health().noteInUse(true);
      final damaged = bytes();
      final trouble = await health().checkAtStart();
      final listed = names();

      final still = await health().tryAgain();

      expect(still!.keptAs, trouble!.keptAs);
      expect(names(), listed);
      expect(bytes(p.join(dir, still.keptAs)), damaged);
      expect(File(path).existsSync(), isFalse);
      expect(events.last, contains('still damaged'));
    });

    test('a file that is sound after all goes back under its own name, with '
        'its journal files, and the app may open it', () async {
      await makeShop();
      await appRan(leftProperly: false);
      final sound = bytes();
      // Set aside by a start that could not read it (written by hand here:
      // no damage the check finds can heal).
      const kept = 'souqi.damaged-20261212-080000.db';
      File(path).renameSync(p.join(dir, kept));
      write(const [], p.join(dir, '$kept-journal'));
      File(p.join(dir, 'souqi.damaged.json')).writeAsStringSync(jsonEncode({
        'v': 1,
        'state': 'aside',
        'reason': 'open: disk I/O error',
        'role': 'S',
        'at': 1,
        'moves': [
          ['souqi.db', kept],
          ['souqi.db-journal', '$kept-journal'],
        ],
      }));
      expect((await health().checkAtStart())!.keptAs, kept);

      expect(await health().tryAgain(), isNull);

      expect(bytes(), sound);
      expect(names(), ['souqi.db', 'souqi.db-journal', 'souqi.health.json']);
      expect(await health().pending(), isFalse);
      expect(await health().checkAtStart(), isNull);
      expect(await invoicesIn(path), 300);
      final note = (await health().readNote())!;
      expect(note.inUse, isFalse);
      expect(note.fullCheckAtMs, now.millisecondsSinceEpoch);
    });

    test('an EMPTY database an interrupted choice left in its place is moved '
        'out of the way — not deleted — and the kept file goes back',
        () async {
      await makeShop();
      await appRan();
      final sound = bytes();
      const kept = 'souqi.damaged-20261212-080000.db';
      File(path).renameSync(p.join(dir, kept));
      File(p.join(dir, 'souqi.damaged.json')).writeAsStringSync(jsonEncode({
        'v': 1,
        'state': 'aside',
        'reason': 'open: disk I/O error',
        'role': 'S',
        'at': 1,
        'moves': [
          ['souqi.db', kept],
        ],
      }));
      // "Restore a backup" had opened a new database, and the app was
      // killed before anything was restored into it.
      final fresh =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      await fresh.close();
      final empty = bytes();
      expect((await health().checkAtStart())!.keptAs, kept,
          reason: 'an empty database decides nothing');

      expect(await health().tryAgain(), isNull);

      expect(bytes(), sound);
      expect(bytes(p.join(dir, 'souqi.unused-20261213-100000.db')), empty);
      expect(await health().pending(), isFalse);
    });

    test('a database WITH A SHOP in its place is never moved: the kept file '
        'stays kept, and the app starts on the shop that is there', () async {
      await makeShop();
      await appRan();
      const kept = 'souqi.damaged-20261212-080000.db';
      File(path).copySync(p.join(dir, kept));
      final shop = bytes();
      File(p.join(dir, 'souqi.damaged.json')).writeAsStringSync(jsonEncode({
        'v': 1,
        'state': 'aside',
        'reason': 'open: disk I/O error',
        'role': 'S',
        'at': 1,
        'moves': [
          ['souqi.db', kept],
        ],
      }));

      // A restore was committed just as the app was killed: the marker is
      // stale.
      expect(await health().tryAgain(), isNull);

      expect(bytes(), shop);
      expect(bytes(p.join(dir, kept)), shop);
      expect(await health().pending(), isFalse);
    });
  });

  group('the owner decided', () {
    test('after a restore or a start with an empty shop the marker goes, '
        'the kept file stays, and the app starts again', () async {
      await makeShop();
      await appRan();
      breakHeader();
      final damaged = bytes();
      final trouble = await health().checkAtStart();

      // What "Start with an empty shop" does.
      final fresh =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      await health().resolved();
      await fresh.close();

      expect(await health().pending(), isFalse);
      expect(bytes(p.join(dir, trouble!.keptAs)), damaged);
      expect(await health().checkAtStart(), isNull);
      expect(await health().safeForBackground(), isTrue);
      expect(bytes(p.join(dir, trouble.keptAs)), damaged,
          reason: 'nothing in the app ever deletes it');
    });

    test('a decision the app was killed in the middle of is asked again: an '
        'empty database at the path does not end the waiting', () async {
      await makeShop();
      await appRan();
      breakHeader();
      final trouble = await health().checkAtStart();
      final fresh =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      await fresh.close();

      final again = await health().checkAtStart();

      expect(again!.keptAs, trouble!.keptAs);
      expect(await health().safeForBackground(), isFalse);
    });
  });

  group('what SQLite says', () {
    test('its two "the file is damaged" answers are known in every wording',
        () {
      for (final text in [
        'DatabaseException(database disk image is malformed (code 11 '
            'SQLITE_CORRUPT))',
        'file is not a database (code 26 SQLITE_NOTADB)',
        'SqliteException(11): database disk image is malformed',
        'android.database.sqlite.SQLiteDatabaseCorruptException: …',
        'SQLITE_CORRUPT_VTAB',
      ]) {
        expect(saysDatabaseIsDamaged(text), isTrue, reason: text);
      }
      for (final text in [
        'DatabaseException(open_failed /data/user/0/…/souqi.db)',
        'database is locked (code 5 SQLITE_BUSY)',
        'attempt to write a readonly database (code 8 SQLITE_READONLY)',
        'disk I/O error (code 10 SQLITE_IOERR)',
        'unable to open database file (code 14 SQLITE_CANTOPEN)',
        'StateError: the file is busy',
      ]) {
        expect(saysDatabaseIsDamaged(text), isFalse, reason: text);
      }
    });

    test('the note survives a file that cannot be read: nothing known, and '
        'the next start checks in full', () async {
      await makeShop();
      File(p.join(dir, 'souqi.health.json')).writeAsStringSync('{"v":1,"fu');
      expect(await health().readNote(), isNull);

      expect(await health().checkAtStart(), isNull);

      expect((await health().readNote())!.fullCheckAtMs,
          now.millisecondsSinceEpoch);
    });
  });
}
