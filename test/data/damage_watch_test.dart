import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/damage_watch.dart';
import 'package:souqi/data/db/database_health.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// A DATABASE THAT TURNS OUT DAMAGED WHILE IT IS OPEN: the statement that
/// meets the damage is heard whoever ran it, and the look that follows finds
/// what stopped it — a missing index entry too, which `quick_check` passes.
/// What the app does then: test/features/running_damage_test.dart.
void main() {
  setUpAll(sqfliteFfiInit);

  late Directory root;
  late String path;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('souqi-watch-');
    path = p.join(root.path, AppDatabase.fileName);
  });

  tearDown(() async {
    DamageWatch.onDamage = null;
    try {
      await root.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle for a moment.
    }
  });

  DatabaseHealth health() =>
      DatabaseHealth(dbPath: path, factory: databaseFactoryFfi);

  test('Android does not delete the file: the app\'s sqflite_android opens '
      'with an error handler that does nothing', () {
    // (The one change of third_party/sqflite_android; an upgrade that loses
    // it would bring the deleting back without any other test noticing.)
    final java = File(
      'third_party/sqflite_android/android/src/main/java/com/tekartik/sqflite/'
      'Database.java',
    ).readAsStringSync();
    expect(
      java,
      contains('SQLiteDatabase.openDatabase(path, null, flags, '
          'new DatabaseErrorHandler() {'),
    );
    expect(java, isNot(contains('openDatabase(path, null, flags);')));
    final lock = File('pubspec.lock').readAsStringSync();
    expect(lock, contains('path: "third_party/sqflite_android"'));
  });

  test('without a listener the factory is the one that was given', () {
    expect(DamageWatch.over(databaseFactoryFfi), same(databaseFactoryFfi));
  });

  test('a damaged page met by a statement is heard, and the caller gets the '
      'error as always; an ordinary error is not heard', () async {
    final heard = <Object>[];
    DamageWatch.onDamage = heard.add;
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
    addTearDown(db.close);
    await db.db.transaction((txn) async {
      for (var i = 0; i < 400; i++) {
        await insertProduct(txn, name: 'Shelf item $i with a long name');
      }
    });

    await expectLater(
      db.db.rawQuery('SELECT * FROM no_such_table'),
      throwsA(isA<DatabaseException>()),
    );
    expect(heard, isEmpty);

    await damageTableUnder(db.db, path, 'products');
    await expectLater(
      db.db.rawQuery('SELECT name FROM products'),
      throwsA(predicate(saysDatabaseIsDamaged)),
    );
    expect(heard, hasLength(1));
    // Inside a transaction as well: a sale that fails on the page.
    await expectLater(
      db.db.transaction((txn) => txn.rawQuery('SELECT name FROM products')),
      throwsA(predicate(saysDatabaseIsDamaged)),
    );
    expect(heard, hasLength(2));
    // The file is where it was.
    expect(File(path).existsSync(), isTrue);
  });

  test('an index that says something else than its table: quick_check passes it, the look after a '
      'failed statement does not, and it is set aside', () async {
    final db = await databaseFactoryFfi.openDatabase(path);
    await db.execute('CREATE TABLE t (id INTEGER PRIMARY KEY, code TEXT)');
    await db.execute('CREATE INDEX t_code ON t (code)');
    await db.insert('t', {'code': 'a'});
    await db.insert('t', {'code': 'b'});
    final page = (await db.rawQuery(
      "SELECT rootpage FROM sqlite_master WHERE name = 't_code'",
    ))
        .single['rootpage']! as int;
    final size =
        (await db.rawQuery('PRAGMA page_size')).single.values.single! as int;
    final at = (page - 1) * size;
    final before = File(path).readAsBytesSync().sublist(at, at + size);
    await db.update('t', {'code': 'c'}, where: "code = 'b'");
    await db.close();
    // The index as it was before the change.
    final bytes = File(path).readAsBytesSync()..setRange(at, at + size, before);
    File(path).writeAsBytesSync(bytes, flush: true);

    final h = health();
    expect((await h.look(path, full: true)).state, FileState.sound);
    final deep = await h.look(path, full: true, deep: true);
    expect(deep.state, FileState.damaged);
    expect(deep.reason, contains('index'));

    final trouble = await h.setAsideIfDamaged();
    expect(trouble, isNotNull);
    expect(File(path).existsSync(), isFalse);
    expect(
      File(p.join(root.path, trouble!.keptAs)).readAsBytesSync(),
      Uint8List.fromList(bytes),
    );
    // "Try again" looks as closely as the look that set it aside.
    expect(await h.tryAgain(), isNotNull);
  });

  test('a sound file is left where it is, and "look closer at the next start" '
      'is written down', () async {
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
    await db.close();
    final h = health();
    await h.noteOpened(role: 'S', hadData: true, inUse: false);
    await h.noteSuspect();
    expect((await h.readNote())!.suspect, isTrue);
    expect(await h.setAsideIfDamaged(), isNull);
    expect(File(path).existsSync(), isTrue);
    expect(await h.pending(), isFalse);
  });
}
