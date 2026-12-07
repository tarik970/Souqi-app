import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// KEEPING THE CHANGE LOG SMALL, BY WHAT THE DEVICE IS (schema 14,
/// `SyncRepository.compact`).
///
/// - A CLIENT's log is the shop's unsent sales: lines of one row are folded
///   into one and NOTHING ELSE ever leaves it — not for its age, not for
///   the size of the log.
/// - A HUB's log is what its clients read: nothing is folded; a line goes
///   once every device has pulled past it, and otherwise only at the Hub's
///   own bounds (90 days / 250,000 lines).
///
/// (A standalone device — fold, then 30 days / 20,000 lines — is in
/// sync_tables_test.dart.)
void main() {
  sqfliteFfiInit();

  late AppDatabase appDb;
  late Database db;
  late SyncRepository sync;

  setUp(() async {
    appDb = await openTestDb();
    db = appDb.db;
    sync = SyncRepository(db);
    // A new database starts with an empty log.
    expect(await sync.changeCount(), 0);
    expect(await sync.head(), 0);
    expect(await sync.floor(), 0);
  });

  tearDown(() => appDb.close());

  Future<void> become(String role, {int deviceNo = 0}) => db.update(
        'local_state',
        {'role': role, 'device_no': deviceNo},
        where: 'id = 1',
      );

  Future<Uint8List> uuidOf(int product) async => (await db.query(
        'products',
        columns: ['uuid'],
        where: 'id = ?',
        whereArgs: [product],
      ))
          .single['uuid']! as Uint8List;

  Future<void> set(int product, Map<String, Object?> values) async {
    expect(
      await db.update('products', values, where: 'id = ?', whereArgs: [product]),
      1,
    );
  }

  /// The mask bit of a column of `products`.
  Future<int> bit(String column) async {
    final index = (await SyncSchema.mergeColumns(db, 'products')).indexOf(column);
    expect(index, isNonNegative, reason: column);
    return 1 << SyncSchema.columnBit(index);
  }

  Future<List<ChangeLogEntry>> linesOf(Uint8List uuid) async {
    final text = SyncSchema.uuidText(uuid);
    return [
      for (final line in await sync.changes())
        if (line.rowUuid == text) line,
    ];
  }

  Future<List<int>> seqs() async =>
      [for (final line in await sync.changes()) line.seq];

  /// One product changed [times] times: [times] + 1 lines about one row.
  Future<int> churn(int times, {String name = 'Churn'}) async {
    final id = await insertProduct(db, name: name);
    final batch = db.batch();
    for (var i = 0; i < times; i++) {
      batch.update('products', {'price_minor': 5000 + i},
          where: 'id = ?', whereArgs: [id]);
    }
    await batch.commit(noResult: true);
    return id;
  }

  final farFuture = DateTime.utc(2100);
  const ancient = 1000;

  group('a client', () {
    test('folds the lines of a row into one and drops nothing else — not by '
        'age, not by size, even asked to keep nothing', () async {
      await become('C', deviceNo: 3);

      // A: made here and changed twice — three lines.
      final a = await insertProduct(db, name: 'A');
      await set(a, {'price_minor': 1});
      await set(a, {'name': 'A2'});
      // B: made here, never touched again — one line.
      final b = await insertProduct(db, name: 'B');
      // C: its insert already reached the Hub (that line is gone); since
      // then its price and its name changed — two update lines.
      final c = await insertProduct(db, name: 'C');
      await set(c, {'price_minor': 2});
      await set(c, {'name': 'C2'});
      final uuidA = await uuidOf(a);
      final uuidB = await uuidOf(b);
      final uuidC = await uuidOf(c);
      expect(
        await db.delete(
          'change_log',
          where: 'row_uuid = ? AND op = ?',
          whereArgs: [uuidC, SyncSchema.opInsert],
        ),
        1,
      );
      // D: made and deleted — two lines and a tombstone.
      final d = await insertProduct(db, name: 'D');
      final uuidD = await uuidOf(d);
      await db.delete('products', where: 'id = ?', whereArgs: [d]);

      expect((await linesOf(uuidA)).map((e) => e.op), ['I', 'U', 'U']);
      expect((await linesOf(uuidB)).map((e) => e.op), ['I']);
      expect((await linesOf(uuidC)).map((e) => e.op), ['U', 'U']);
      expect((await linesOf(uuidD)).map((e) => e.op), ['I', 'D']);
      expect((await sync.changes()).map((e) => e.deviceNo).toSet(), {3});
      final price = await bit('price_minor');
      final name = await bit('name');
      expect(price, isNot(name));
      expect((await linesOf(uuidC)).map((e) => e.cols), [price, name]);
      final lastOf = {
        for (final uuid in [uuidA, uuidB, uuidC, uuidD])
          SyncSchema.uuidText(uuid): (await linesOf(uuid)).last.seq,
      };
      final unsentB = (await linesOf(uuidB)).single;

      // Every line and the tombstone are from 1970, and the log may hold
      // ONE line: a standalone device would keep nothing of this.
      await db.update('change_log', {'at': ancient});
      await db.update('deleted_rows', {'deleted_at': ancient});
      expect(await sync.changeCount(), 8);

      final removed = await sync.compact(
        now: farFuture,
        keepFor: Duration.zero,
        maxLines: 1,
      );

      // ONE LINE PER ROW, the newest of each — four rows, four lines.
      expect(removed, 4);
      final left = await sync.changes();
      expect(left, hasLength(4));
      expect(
        {for (final line in left) line.rowUuid: line.seq},
        lastOf,
      );
      // An insert among the folded lines: the line that stays still says
      // "made here" (app 1.4.1 — that is how a client knows a row never
      // reached the Hub), and with it "all the columns" (no mask).
      final lineA = (await linesOf(uuidA)).single;
      expect(lineA.op, 'I');
      expect(lineA.cols, isNull);
      // Updates only: the OR of their masks.
      final lineC = (await linesOf(uuidC)).single;
      expect(lineC.op, 'U');
      expect(lineC.cols, price | name);
      // The row nobody touched again: its one unsent line is still there,
      // as it was — however old.
      final lineB = (await linesOf(uuidB)).single;
      expect(lineB.seq, unsentB.seq);
      expect(lineB.op, 'I');
      expect(lineB.at.millisecondsSinceEpoch, ancient);
      // The delete, and its tombstone.
      expect((await linesOf(uuidD)).single.op, 'D');
      expect(await db.query('deleted_rows'), hasLength(1));
      // Nothing a reader has not seen was cut.
      expect(await sync.floor(), 0);

      // Again: nothing left to fold, nothing goes.
      expect(
        await sync.compact(
          now: farFuture,
          keepFor: Duration.zero,
          maxLines: 1,
        ),
        0,
      );
      expect(await sync.changeCount(), 4);
      expect(await sync.floor(), 0);
    });

    test('a line whose columns are not known makes the folded line say '
        '"all of them"', () async {
      await become('C', deviceNo: 1);
      final id = await insertProduct(db, name: 'A');
      final uuid = await uuidOf(id);
      await db.delete('change_log');
      await set(id, {'price_minor': 1});
      await set(id, {'name': 'A2'});
      await set(id, {'price_minor': 3});
      final lines = await linesOf(uuid);
      expect(lines.map((e) => e.cols),
          [await bit('price_minor'), await bit('name'), await bit('price_minor')]);
      // The middle one lost its mask (a line written by something that did
      // not know which columns it changed).
      await db.update('change_log', {'cols': null},
          where: 'seq = ?', whereArgs: [lines[1].seq]);

      expect(await sync.compact(), 2);
      final folded = (await linesOf(uuid)).single;
      expect(folded.seq, lines.last.seq);
      expect(folded.op, 'U');
      expect(folded.cols, isNull);
    });

    test('the same masks folded: the OR, on the newest line', () async {
      await become('C', deviceNo: 1);
      final id = await insertProduct(db, name: 'A');
      final uuid = await uuidOf(id);
      await db.delete('change_log');
      await set(id, {'price_minor': 1});
      await set(id, {'price_minor': 2});
      await set(id, {'is_favorite': 1});
      final lines = await linesOf(uuid);
      expect(lines, hasLength(3));

      expect(await sync.compact(), 2);
      final folded = (await linesOf(uuid)).single;
      expect(folded.seq, lines.last.seq);
      expect(folded.cols, (await bit('price_minor')) | (await bit('is_favorite')));
      expect(await sync.floor(), 0);
    });

    test('compactIfDue never cuts by age on a client — the same log on a '
        'standalone device is cut at once', () async {
      await become('C', deviceNo: 2);
      for (var i = 0; i < 5; i++) {
        await insertProduct(db, name: 'P$i');
      }
      final gone = await insertProduct(db, name: 'Gone');
      await db.delete('products', where: 'id = ?', whereArgs: [gone]);
      await db.update('change_log', {'at': ancient});
      await db.update('deleted_rows', {'deleted_at': ancient});
      final lines = await sync.changeCount();
      expect(lines, 7);

      // Old as they are: not due, nothing goes.
      expect(await sync.compactIfDue(now: farFuture), 0);
      expect(await sync.changeCount(), lines);
      expect(await db.query('deleted_rows'), hasLength(1));
      expect(await sync.floor(), 0);

      // Enough new lines: due — and still only the fold.
      await churn(SyncRepository.compactEvery + 10);
      expect(
        await sync.compactIfDue(now: farFuture),
        SyncRepository.compactEvery + 10 + 1,
      );
      // 5 products, the churned one, the deleted one: a line each.
      expect(await sync.changeCount(), 7);
      expect(
        (await sync.changes())
            .where((e) => e.at.millisecondsSinceEpoch == ancient),
        hasLength(6),
      );
      expect(await db.query('deleted_rows'), hasLength(1));
      expect(await sync.floor(), 0);
      // Not due again.
      expect(await sync.compactIfDue(now: farFuture), 0);

      // THE SAME LOG ON A DEVICE NOBODY READS: everything that old goes.
      await become('S');
      expect(await sync.compactIfDue(now: farFuture), 7);
      expect(await sync.changeCount(), 0);
      expect(await db.query('deleted_rows'), isEmpty);
      expect(await sync.floor(), greaterThan(0));
    });
  });

  group('a hub', () {
    final base = DateTime.utc(2026, 6, 1);

    /// Line n was written n seconds after [base].
    Future<void> spreadTimes() => db.rawUpdate(
          'UPDATE change_log SET at = ? + seq * 1000',
          [base.millisecondsSinceEpoch],
        );

    Future<void> peer(int deviceNo, int pulledSeq) => db.insert('sync_peers', {
          'device_no': deviceNo,
          'public_key': Uint8List.fromList([deviceNo]),
          'pulled_seq': pulledSeq,
        });

    test('with no other device, everything up to the head goes and the '
        'floor is the head', () async {
      await become('H');
      await churn(9);
      final gone = await insertProduct(db, name: 'Gone');
      await db.delete('products', where: 'id = ?', whereArgs: [gone]);
      final head = await sync.head();
      expect(head, 12);
      expect(await sync.changeCount(), 12);
      expect(await db.query('deleted_rows'), hasLength(1));
      expect(await db.query('sync_peers'), isEmpty);

      expect(await sync.compact(), 12);
      expect(await sync.changeCount(), 0);
      expect(await sync.floor(), head);
      // A tombstone is needed as long as its line is in the log.
      expect(await db.query('deleted_rows'), isEmpty);

      // The sequence goes on above the floor.
      await insertProduct(db, name: 'Next');
      final next = (await sync.changes()).single;
      expect(next.seq, head + 1);
      expect(await sync.head(), head + 1);
    });

    test('with devices at 5 and 9: the lines up to 5 go, 6 and above stay as '
        'they are — the lines of one row are NOT folded', () async {
      await become('H');
      // Lines 1 and 2: a product made and deleted (its tombstone).
      final gone = await insertProduct(db, name: 'Gone');
      await db.delete('products', where: 'id = ?', whereArgs: [gone]);
      // Lines 3 … 12: ONE product, made and changed nine times.
      final id = await churn(9);
      final uuid = await uuidOf(id);
      // Lines 13 and 14: another one made and deleted.
      final later = await insertProduct(db, name: 'Later');
      final laterUuid = await uuidOf(later);
      await db.delete('products', where: 'id = ?', whereArgs: [later]);
      expect(await seqs(), [for (var i = 1; i <= 14; i++) i]);
      await spreadTimes();
      await db.rawUpdate(
        'UPDATE deleted_rows SET deleted_at = ? WHERE row_uuid = ?',
        [base.millisecondsSinceEpoch + 14000, laterUuid],
      );
      await db.rawUpdate(
        'UPDATE deleted_rows SET deleted_at = ? WHERE row_uuid != ?',
        [base.millisecondsSinceEpoch + 2000, laterUuid],
      );
      final before = await sync.changes();
      await peer(1, 5);
      await peer(2, 9);

      final removed =
          await sync.compact(now: base.add(const Duration(hours: 1)));

      expect(removed, 5);
      expect(await seqs(), [for (var i = 6; i <= 14; i++) i]);
      expect(await sync.floor(), 5);
      // Seven lines of the same row above the cut, each as it was written.
      final mine = await linesOf(uuid);
      expect(mine.map((e) => e.seq), [for (var i = 6; i <= 12; i++) i]);
      expect(mine.every((e) => e.op == 'U'), isTrue);
      final price = await bit('price_minor');
      expect(mine.every((e) => e.cols == price), isTrue);
      final after = await sync.changes();
      for (var i = 0; i < after.length; i++) {
        final was = before[i + 5];
        expect(after[i].seq, was.seq);
        expect(after[i].op, was.op);
        expect(after[i].rowUuid, was.rowUuid);
        expect(after[i].cols, was.cols);
        expect(after[i].at, was.at);
      }
      // The tombstone whose line went is gone; the one whose line stays,
      // stays.
      final tombstones = await db.query('deleted_rows');
      expect(tombstones, hasLength(1));
      expect(tombstones.single['row_uuid'], laterUuid);

      // Nothing more to gain until a device pulls further.
      expect(await sync.compact(now: base.add(const Duration(hours: 1))), 0);
      await db.update('sync_peers', {'pulled_seq': 9},
          where: 'device_no = ?', whereArgs: [1]);
      expect(await sync.compact(now: base.add(const Duration(hours: 1))), 4);
      expect(await seqs(), [for (var i = 10; i <= 14; i++) i]);
      expect(await sync.floor(), 9);
    });

    test('a device that has pulled nothing holds everything back — up to the '
        'bounds', () async {
      await become('H');
      await churn(9);
      await spreadTimes();
      await peer(1, 0);
      await peer(2, 9);

      expect(await sync.compact(now: base.add(const Duration(hours: 1))), 0);
      expect(await sync.changeCount(), 10);
      expect(await sync.floor(), 0);
    });

    test('the bounds: a line older than 90 days goes whoever has not pulled '
        'it, and so do the lines beyond the size — and the floor says so',
        () async {
      await become('H');
      final gone = await insertProduct(db, name: 'Gone');
      await db.delete('products', where: 'id = ?', whereArgs: [gone]);
      await churn(7);
      expect(await seqs(), [for (var i = 1; i <= 10; i++) i]);
      final now = base;
      int daysAgo(int days) =>
          now.subtract(Duration(days: days)).millisecondsSinceEpoch;
      // 1 … 6 are a hundred days old, 7 is forty (past a standalone
      // device's thirty, not past the Hub's ninety), 8 … 10 are of today.
      await db.rawUpdate(
          'UPDATE change_log SET at = ? WHERE seq <= 6', [daysAgo(100)]);
      await db.rawUpdate(
          'UPDATE change_log SET at = ? WHERE seq = 7', [daysAgo(40)]);
      await db.rawUpdate(
          'UPDATE change_log SET at = ? WHERE seq >= 8', [daysAgo(0) - 1000]);
      await db.update('deleted_rows', {'deleted_at': daysAgo(100)});
      await peer(1, 2);

      // 1 and 2 were pulled by everyone; 3 … 6 are past the age.
      expect(await sync.compact(now: now), 6);
      expect(await seqs(), [7, 8, 9, 10]);
      expect(await sync.floor(), 6);
      expect(await db.query('deleted_rows'), isEmpty);

      // The size: the newest two stay.
      expect(await sync.compact(now: now, maxLines: 2), 2);
      expect(await seqs(), [9, 10]);
      expect(await sync.floor(), 8);

      // The floor never goes back.
      expect(await sync.compact(now: now), 0);
      expect(await sync.floor(), 8);
    });

    test('compactIfDue on a Hub goes by the Hub\'s bounds, not a standalone '
        'device\'s', () async {
      await become('H');
      await churn(4);
      await peer(1, 0);
      final now = DateTime.now();
      int daysAgo(int days) =>
          now.subtract(Duration(days: days)).millisecondsSinceEpoch;
      await db.update('change_log', {'at': daysAgo(40)});
      // Forty days: past a standalone device's limit, not past the Hub's.
      expect(SyncRepository.keepFor.inDays, lessThan(40));
      expect(SyncRepository.hubKeepFor.inDays, greaterThan(40));
      expect(await sync.compactIfDue(now: now), 0);
      expect(await sync.changeCount(), 5);

      await db.update('change_log', {'at': daysAgo(91)});
      expect(await sync.compactIfDue(now: now), 5);
      expect(await sync.changeCount(), 0);
      expect(await sync.floor(), 5);
    });
  });
}
