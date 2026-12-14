import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/utils/voucher_format.dart';
import 'package:souqi/core/vouchers/code_import.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/voucher_repository.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// Counts what is decrypted: a page of a list may decrypt its own rows (for
/// their masks) and nothing else.
class _CountingCipher extends CodeCipher {
  _CountingCipher(super.store);

  int decrypted = 0;

  @override
  Future<String> decrypt(List<int> blob) {
    decrypted++;
    return super.decrypt(blob);
  }
}

/// THE LISTS OF CARD CODES BEYOND 500 (app 1.4.5). Until then every list of
/// codes stopped at 500 rows: the rest of a large batch could not be looked
/// through, and the expired codes were counted as "500" while "Void
/// expired" voided all of them.
///
/// A list is read a page at a time, by key; what is counted is counted by
/// the database over ALL the rows; and what acts on "all" never went by the
/// list.
void main() {
  sqfliteFfiInit();

  late AppDatabase database;
  late _CountingCipher cipher;
  late VoucherRepository vouchers;
  late int cardId;

  final now = DateTime(2026, 11, 25, 12);

  setUp(() async {
    database = await openTestDb();
    cipher = _CountingCipher(InMemoryKeyStore());
    vouchers = VoucherRepository(database.db, cipher);
    cardId = await insertProduct(
      database.db,
      name: 'Card 5000',
      kind: 'SERVICE',
      soldFromCodeStock: 1,
    );
  });

  tearDown(() async => database.close());

  /// The [i]-th code of the series that starts at [from]: sixteen digits.
  String code(int i, {int from = 1000000000000000}) => '${from + i}';

  /// Loads [count] codes as one batch. The batch.
  Future<int> load(
    int count, {
    int from = 1000000000000000,
    int? productId,
    DateTime? lastDay,
  }) async {
    final report = await vouchers.addBatch(
      productId: productId ?? cardId,
      parsed: parseCodeList(
        [for (var i = 0; i < count; i++) code(i, from: from)].join('\n'),
        columns: CodeColumns.codeOnly,
      ),
      expiryAt: lastDay == null ? null : expiryFromDate(lastDay),
      now: now,
    );
    expect(report.added, count);
    return report.batchId!;
  }

  /// Every page of a batch, the way a screen asks for them: the next one
  /// after the last row of the one before, until one comes back short.
  Future<List<List<VoucherCodeView>>> pagesOf(
    int batchId, {
    VoucherRepository? by,
  }) async {
    final pages = <List<VoucherCodeView>>[];
    var after = 0;
    for (;;) {
      final page =
          await (by ?? vouchers).codesOfBatchPage(batchId, afterId: after);
      pages.add(page);
      if (page.length < VoucherRepository.pageSize) return pages;
      after = page.last.id;
    }
  }

  Future<List<int>> ids(String where, List<Object?> args, String orderBy) async =>
      [
        for (final row in await database.db.query(
          'voucher_codes',
          columns: ['id'],
          where: where,
          whereArgs: args,
          orderBy: orderBy,
        ))
          row['id']! as int,
      ];

  Future<List<int>> idsOfBatch(int batchId) =>
      ids('batch_id = ?', [batchId], 'id');

  Future<List<String>> planOf(String sql, List<Object?> args) async => [
        for (final row
            in await database.db.rawQuery('EXPLAIN QUERY PLAN $sql', args))
          row['detail']! as String,
      ];

  /// No step of [plan] reads the codes, or the products, from end to end.
  void expectNoTableRead(List<String> plan) => expect(
        plan.where(
          (step) => RegExp(r'^SCAN (TABLE )?(c|p|voucher_codes)\b')
              .hasMatch(step),
        ),
        isEmpty,
        reason: plan.join('\n'),
      );

  test('a page is a hundred codes', () {
    expect(VoucherRepository.pageSize, 100);
  });

  group('a batch of 1,250 codes, between two others', () {
    late int big;
    late int before;
    late int after;

    setUp(() async {
      before = await load(40, from: 2000000000000000);
      big = await load(1250);
      after = await load(60, from: 3000000000000000);
      cipher.decrypted = 0;
    });

    test('is read to its last code, a page at a time, in the order it was '
        'loaded — masked', () async {
      final pages = await pagesOf(big);
      expect(
        [for (final page in pages) page.length],
        [...List.filled(12, 100), 50],
      );
      final listed = [for (final page in pages) ...page];
      expect([for (final c in listed) c.id], await idsOfBatch(big));
      expect({for (final c in listed) c.batchId}, {big});
      expect({for (final c in listed) c.id}, hasLength(1250));

      // The last four digits of each, and nothing more of it.
      expect(
        [for (final c in listed) c.masked],
        [for (var i = 0; i < 1250; i++) maskCode(code(i))],
      );
      expect(listed.first.masked, '•••• •••• 0000');
      expect(listed.last.masked, '•••• •••• 1249');
      expect(listed.every((c) => !c.unreadable), isTrue);

      // The batches around it are read the same way, and are not in it.
      expect([for (final p in await pagesOf(before)) p.length], [40]);
      expect([for (final p in await pagesOf(after)) p.length], [60]);
      expect((await pagesOf(after)).single.last.masked, '•••• •••• 0059');
    });

    test('a page decrypts its own hundred rows — the first page of 1,250 '
        'codes and its last cost the same', () async {
      final all = await idsOfBatch(big);
      expect(await vouchers.codesOfBatchPage(big), hasLength(100));
      expect(cipher.decrypted, 100);

      final last = await vouchers.codesOfBatchPage(big, afterId: all[1199]);
      expect([for (final c in last) c.id], all.sublist(1200));
      expect(cipher.decrypted, 150);

      // Past the end: nothing, and nothing decrypted.
      expect(await vouchers.codesOfBatchPage(big, afterId: all.last), isEmpty);
      expect(cipher.decrypted, 150);
    });

    test('a page is found in the batch\'s index, wherever it lies: the codes '
        'are never read from end to end', () async {
      final plan = await planOf(
        VoucherRepository.batchPageSql,
        VoucherRepository.batchPageArgs(big, 0, VoucherRepository.pageSize),
      );
      // One short walk per status, each from the key of the last row read.
      expect(
        plan.where(
          (step) =>
              step.contains('idx_codes_batch') && step.contains('rowid>?'),
        ),
        hasLength(VoucherStatus.values.length),
        reason: plan.join('\n'),
      );
      // The rows themselves: by id, the ones the page returns.
      expect(
        plan.where((step) => step.contains('SEARCH c USING INTEGER PRIMARY KEY')),
        hasLength(1),
        reason: plan.join('\n'),
      );
      expectNoTableRead(plan);
    });

    test('sold, voided and unsold codes stay in the order of loading',
        () async {
      await database.db.rawUpdate(
        "UPDATE voucher_codes SET status = 'SOLD', sold_at = 1 "
        'WHERE batch_id = ? AND id % 3 = 0',
        [big],
      );
      await database.db.rawUpdate(
        "UPDATE voucher_codes SET status = 'VOID' "
        "WHERE batch_id = ? AND id % 7 = 0 AND status = 'AVAILABLE'",
        [big],
      );
      final rows = await database.db.query(
        'voucher_codes',
        columns: ['id', 'status'],
        where: 'batch_id = ?',
        whereArgs: [big],
        orderBy: 'id',
      );
      final pages = await pagesOf(big);
      expect(
        [for (final page in pages) page.length],
        [...List.filled(12, 100), 50],
      );
      expect(
        [for (final page in pages) for (final c in page) (c.id, c.status.db)],
        [for (final row in rows) (row['id'], row['status'])],
      );

      // The head of the list counts the whole batch, by status.
      int count(String status) =>
          rows.where((row) => row['status'] == status).length;
      final facts = (await vouchers.batchById(big, now: now))!;
      expect(facts.total, 1250);
      expect(
        (facts.available, facts.sold, facts.voided, facts.expired),
        (count('AVAILABLE'), count('SOLD'), count('VOID'), 0),
      );
      expect(count('SOLD'), greaterThan(400));
      expect(count('VOID'), greaterThan(100));
    });

    test('its head counts the whole batch, and a code past the 500th is '
        'voided and returned to stock like any other', () async {
      final all = await idsOfBatch(big);
      var facts = (await vouchers.batchById(big, now: now))!;
      expect((facts.total, facts.available, facts.voided), (1250, 1250, 0));

      expect(await vouchers.voidCode(all[700], reason: 'lost', now: now), isTrue);
      expect(await vouchers.voidCode(all[1249], reason: 'lost', now: now), isTrue);
      facts = (await vouchers.batchById(big, now: now))!;
      expect((facts.total, facts.available, facts.voided), (1250, 1248, 2));

      // The page that holds it shows it voided.
      final page = await vouchers.codesOfBatchPage(big, afterId: all[1199]);
      expect(page.last.id, all[1249]);
      expect(page.last.status, VoucherStatus.voided);
      expect(page.last.statusNote, 'lost');

      expect(
        await vouchers.returnToStock(all[1249], reason: 'found', now: now),
        isTrue,
      );
      facts = (await vouchers.batchById(big, now: now))!;
      expect((facts.total, facts.available, facts.voided), (1250, 1249, 1));

      // The same numbers as the product's list of batches.
      final listed = (await vouchers.batches(cardId, now: now))
          .firstWhere((batch) => batch.id == big);
      expect(
        (listed.total, listed.available, listed.sold, listed.voided),
        (facts.total, facts.available, facts.sold, facts.voided),
      );
      expect(await vouchers.batchById(987654, now: now), isNull);
    });

    test('export and delete take the whole batch, not what a list showed',
        () async {
      final export =
          await vouchers.exportAvailable(productId: cardId, batchId: big);
      expect(export.lines, hasLength(1250));
      expect(export.lines.first, code(0));
      expect(export.lines.last, code(1249));
      expect(export.unreadable, 0);

      expect(await vouchers.deleteUnsoldBatch(big), 1250);
      expect(await idsOfBatch(big), isEmpty);
      expect(await vouchers.batchById(big, now: now), isNull);
      expect(await vouchers.codesOfBatchPage(big), isEmpty);
      // The others are whole.
      expect(await idsOfBatch(before), hasLength(40));
      expect(await idsOfBatch(after), hasLength(60));
    });

    test('codesOfBatch gives all of them (it used to stop at 500)', () async {
      final all = await vouchers.codesOfBatch(big);
      expect([for (final c in all) c.id], await idsOfBatch(big));
      expect(all, hasLength(1250));
    });

    test('a device that cannot read the codes pages through them all the '
        'same — fully masked — and changes none', () async {
      // What a counter is to the codes it was not handed: the rows, the
      // main device's ciphertext, and no key for it.
      await database.db.update('local_state', {'role': 'C', 'device_no': 2});
      final counter =
          VoucherRepository(database.db, CodeCipher(InMemoryKeyStore()));
      final pages = await pagesOf(big, by: counter);
      expect(
        [for (final page in pages) page.length],
        [...List.filled(12, 100), 50],
      );
      final listed = [for (final page in pages) ...page];
      expect([for (final c in listed) c.id], await idsOfBatch(big));
      expect({for (final c in listed) c.masked}, {codeFullyMasked});
      expect(listed.every((c) => c.unreadable), isTrue);
      expect((await counter.batchById(big, now: now))!.total, 1250);

      await expectLater(
        counter.voidCode(listed.last.id, reason: 'x', now: now),
        throwsA(isA<HubOnlyException>()),
      );
      expect((await counter.batchById(big, now: now))!.voided, 0);
    });
  });

  test('a batch whose codes lie scattered among another\'s is paged all the '
      'same', () async {
    final a = await load(300);
    final b = await load(300, from: 2000000000000000);
    // (Rows that arrived in another order than they were loaded in.)
    await database.db.rawUpdate(
      'UPDATE voucher_codes SET batch_id = CASE WHEN id % 2 = 0 THEN ? '
      'ELSE ? END',
      [a, b],
    );
    for (final batch in [a, b]) {
      final expected = await idsOfBatch(batch);
      expect(expected, hasLength(300));
      final pages = await pagesOf(batch);
      // Three full pages, so a fourth is asked for — and is empty.
      expect([for (final page in pages) page.length], [100, 100, 100, 0]);
      expect([for (final page in pages) for (final c in page) c.id], expected);
    }
    expect((await idsOfBatch(a)).every((id) => id.isEven), isTrue);
  });

  group('expired codes, more than 500 of one product', () {
    late int otherId;
    late int first; // 350 codes, expired on 10 November
    late int second; // 400 codes, expired on 20 November
    late int third; // 30 codes, expired on 10 November too, loaded later

    setUp(() async {
      otherId = await insertProduct(
        database.db,
        name: 'Card 1000',
        kind: 'SERVICE',
        soldFromCodeStock: 1,
      );
      first = await load(350, lastDay: DateTime(2026, 11, 10));
      second = await load(
        400,
        from: 2000000000000000,
        lastDay: DateTime(2026, 11, 20),
      );
      third = await load(
        30,
        from: 3000000000000000,
        lastDay: DateTime(2026, 11, 10),
      );
      // Not expired, and never expiring.
      await load(20, from: 4000000000000000, lastDay: DateTime(2026, 12, 31));
      await load(15, from: 5000000000000000);
      await load(
        5,
        from: 6000000000000000,
        productId: otherId,
        lastDay: DateTime(2026, 11, 1),
      );
      cipher.decrypted = 0;
    });

    Future<List<List<VoucherCodeView>>> expiredPages(int productId) async {
      final pages = <List<VoucherCodeView>>[];
      VoucherCodeView? after;
      for (;;) {
        final page = await vouchers.expiredCodesPage(
          productId,
          after: after,
          now: now,
        );
        pages.add(page);
        if (page.length < VoucherRepository.pageSize) return pages;
        after = page.last;
      }
    }

    test('each product says how many it has — all of them, counted',
        () async {
      final products = await vouchers.expiredProducts(now: now);
      expect(
        [for (final p in products) (p.productId, p.productName, p.count)],
        // The longest expired first.
        [(otherId, 'Card 1000', 5), (cardId, 'Card 5000', 780)],
      );
      // Counted, not listed: nothing was decrypted for it.
      expect(cipher.decrypted, 0);
    });

    test('they are read to the last one, the longest expired first',
        () async {
      final pages = await expiredPages(cardId);
      expect(
        [for (final page in pages) page.length],
        [...List.filled(7, 100), 80],
      );
      final listed = [for (final page in pages) ...page];
      expect(
        [for (final c in listed) c.id],
        await ids(
          "product_id = ? AND status = 'AVAILABLE' AND expiry_at <= ?",
          [cardId, now.toUtc().millisecondsSinceEpoch],
          'expiry_at, id',
        ),
      );
      expect({for (final c in listed) c.id}, hasLength(780));
      // Both batches of 10 November — the one loaded later after the other
      // — then the batch of 20 November: the date changes in mid-page.
      expect(
        [for (final c in listed) c.batchId],
        [
          ...List.filled(350, first),
          ...List.filled(30, third),
          ...List.filled(400, second),
        ],
      );
      expect(listed.every((c) => c.isExpired(now)), isTrue);
      expect(listed.first.masked, '•••• •••• 0000');
      expect(listed.last.masked, '•••• •••• 0399');
      expect(cipher.decrypted, 780);

      // The whole list in one piece agrees (it used to stop at 500).
      final whole = await vouchers.expiredCodes(productId: cardId, now: now);
      expect([for (final c in whole) c.id], [for (final c in listed) c.id]);
      expect(await vouchers.expiredCodes(now: now), hasLength(785));

      expect([for (final p in await expiredPages(otherId)) p.length], [5]);
    });

    test('a page of them is read off the index, in its order: nothing is '
        'sorted, no table read from end to end', () async {
      final at = now.toUtc().millisecondsSinceEpoch;
      for (final (sql, args) in [
        (
          VoucherRepository.expiredPageSql(first: true),
          [at, cardId, VoucherRepository.pageSize],
        ),
        (
          VoucherRepository.expiredPageSql(first: false),
          [at, cardId, at - 5, at - 5, 77, VoucherRepository.pageSize],
        ),
      ]) {
        final plan = await planOf(sql, args);
        expect(
          plan.where((step) => step.contains('idx_codes_status')),
          isNotEmpty,
          reason: plan.join('\n'),
        );
        expect(
          plan.where((step) => step.contains('TEMP B-TREE')),
          isEmpty,
          reason: plan.join('\n'),
        );
        expectNoTableRead(plan);
      }
    });

    test('"Void expired" voids every one of them — the number the screen '
        'showed', () async {
      final shown = (await vouchers.expiredProducts(now: now))
          .firstWhere((p) => p.productId == cardId)
          .count;
      expect(
        await vouchers.voidExpired(
          productId: cardId,
          reason: 'written off',
          now: now,
        ),
        shown,
      );
      expect(
        [for (final p in await vouchers.expiredProducts(now: now)) p.productId],
        [otherId],
      );
      expect(await vouchers.expiredCodesPage(cardId, now: now), isEmpty);
      final stock = (await vouchers.stockOverview(now: now))
          .firstWhere((s) => s.product.id == cardId);
      expect((stock.available, stock.expired, stock.voided), (35, 0, 780));
    });
  });

  test('an invoice that sold 620 cards lists every one of them', () async {
    final batch = await load(700);
    final invoiceId = await insertInvoice(database.db, invoiceNo: 1);
    await database.db.rawUpdate(
      "UPDATE voucher_codes SET status = 'SOLD', sold_at = 1, invoice_id = ?, "
      'sold_invoice_no = 1 WHERE batch_id = ? AND id IN '
      '(SELECT id FROM voucher_codes WHERE batch_id = ? ORDER BY id LIMIT 620)',
      [invoiceId, batch, batch],
    );
    final sold = await vouchers.codesOfInvoice(invoiceId);
    expect(sold, hasLength(620));
    expect([for (final c in sold) c.id], (await idsOfBatch(batch)).sublist(0, 620));
    expect(sold.last.masked, '•••• •••• 0619');
  });
}
