import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/format/document_number.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/archive_repository.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/counter_repository.dart';
import 'package:souqi/data/repositories/debt_report_repository.dart';
import 'package:souqi/data/repositories/document_prefix_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/features/debts/report/debt_report_xlsx.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';

/// THE PREFIX OF A DOCUMENT THAT IS ONLY KNOWN BY ITS NUMBER (app 1.4.1,
/// the 1.4.0 review: "card-code lists, code lookup, audit log, and anywhere
/// a document number shows: always the device prefix, never the bare
/// series").
///
/// A real database is one device after another — B sells, takes a payment,
/// takes goods back, opens a shift; then the same rows are read as the main
/// device and as another client hold them (the rows of a shop are the same
/// rows on every device) — and everything that names a document by its
/// number alone is asked whose it is.
void main() {
  setUpAll(sqfliteFfiInit);

  const span = deviceNumberSpan;
  const codeA = '1111222233334444';

  late TestShop shop;
  Database db() => shop.db;

  setUp(() async {
    shop = await TestShop.open();
    await SyncRepository(shop.db).ensureIdentity();
  });
  tearDown(() => shop.close());

  /// From here on [shop]'s database is device [deviceNo]'s: its number, its
  /// role, its prefix, and its four counters at the foot of its own block.
  Future<void> becomeDevice(
    int deviceNo, {
    String prefix = '',
    String role = 'S',
  }) async {
    // A client may write only some tables; the prefix is this device's own.
    await db().update(
      'local_state',
      {'device_no': deviceNo, 'role': role, 'ro_mask': 0},
      where: 'id = 1',
    );
    for (final name in const [
      CounterRepository.invoiceNo,
      CounterRepository.receiptNo,
      CounterRepository.returnNo,
      CounterRepository.shiftNo,
    ]) {
      final base = deviceNo * span;
      final updated = await db().update(
        'counters',
        {'value': base},
        where: 'name = ?',
        whereArgs: [name],
      );
      if (updated == 0) {
        await db().insert('counters', {'name': name, 'value': base});
      }
    }
    // `granted`: on a counter the prefix is the main device's to give
    // (1.4.2); here it has said yes.
    await SyncRepository(db()).setNumberPrefix(prefix, granted: true);
    if (role == 'C') {
      await db().update(
        'local_state',
        {'ro_mask': SyncSchema.clientReadOnlyMask},
        where: 'id = 1',
      );
    }
  }

  /// The shop's list of devices, as the main device keeps it.
  Future<void> knowDevice(int deviceNo, String prefix) => db().insert(
        'devices',
        {
          'device_no': deviceNo,
          'install_id': 'install-$deviceNo',
          'name': 'Device $deviceNo',
          'prefix': prefix,
          'is_hub': deviceNo == 0 ? 1 : 0,
          'paired_at': 1,
        },
      );

  Future<String?> of(DocumentKind kind, int stored) =>
      DocumentPrefixRepository(db()).of(kind, stored);

  /// What device B did in a morning: a sale on credit (B-1), a card sold
  /// (B-2), a payment (receipt B-1), half the sugar back (return B-1), a
  /// reprint, a shift (B-1).
  Future<({Invoice sale, Invoice cards, DebtEntry payment, InvoiceReturn back})>
      morningOnB() async {
    await becomeDevice(1, prefix: 'B');
    final sale =
        await shop.sell([shop.sugar(qty: 2000)], customer: true, paid: 0);
    await shop.loadCodes(codeA);
    final cards = await shop.sell([shop.card()]);
    final payment = await shop.debts.recordPayment(
      customerId: shop.ahmad,
      amountMinor: 1000,
      currencyCode: 'SYP',
      currencyDecimals: 0,
      baseCode: 'SYP',
      baseDecimals: 0,
    );
    final back = await shop.corrections.saveReturn(ReturnDraft(
      invoiceId: sale.id!,
      method: RefundMethod.debt,
      lines: [
        ReturnLineRequest(
          invoiceItemId: sale.items.single.id!,
          qtyThousandths: 500,
        ),
      ],
    ));
    await shop.vouchers.logReprint(
      invoiceNo: cards.invoiceNo,
      codeCount: 1,
      output: 'print',
    );
    await ShiftRepository(db()).open();
    return (sale: sale, cards: cards, payment: payment, back: back);
  }

  /// Every "document number + its prefix" the audit log's lines say, as
  /// "kind:shown" — "invoice_no:B-1".
  Future<Set<String>> auditSays() async {
    final said = <String>{};
    for (final entry in await AuditRepository(db()).list(limit: 500)) {
      for (final kind in DocumentKind.values) {
        final stored = entry.details[kind.auditKey];
        if (stored is! int) continue;
        said.add(
          '${kind.auditKey}:'
          '${documentFileNumber(
            seriesNumberOf(stored),
            entry.documentPrefix(kind.auditKey),
          )}',
        );
      }
    }
    return said;
  }

  group('a shop of one device that never set a prefix', () {
    test('nothing has a prefix: every number is shown as it always was',
        () async {
      final sale =
          await shop.sell([shop.sugar(qty: 2000)], customer: true, paid: 0);
      await shop.loadCodes(codeA);
      final cards = await shop.sell([shop.card()]);
      await shop.vouchers.logReprint(
        invoiceNo: cards.invoiceNo,
        codeCount: 1,
        output: 'print',
      );
      await ShiftRepository(db()).open();

      expect(sale.seriesPrefix, isNull);
      expect(await of(DocumentKind.invoice, sale.invoiceNo), isNull);
      expect(await of(DocumentKind.invoice, 999), isNull, reason: 'no such');
      final code = (await shop.vouchers.codesOfInvoice(cards.id!)).single;
      expect(code.soldInvoicePrefix, isNull);
      expect((await shop.vouchers.lookup(codeA)).single.soldInvoicePrefix,
          isNull);

      final said = await auditSays();
      expect(said, isNotEmpty);
      expect(said, contains('invoice_no:2'));
      expect(said, contains('shift_no:1'));
      for (final line in said) {
        expect(line, matches(RegExp(r'^[a-z_]+:[0-9]+$')), reason: line);
      }
    });

    test('a prefix set later is on the new numbers only — also for a number '
        'whose invoice is gone', () async {
      final first = await shop.sell([shop.tea()]);
      final second = await shop.sell([shop.tea()]);
      await SyncRepository(db()).setNumberPrefix('B');
      final third = await shop.sell([shop.tea()]);
      final fourth = await shop.sell([shop.tea()]);
      expect(await of(DocumentKind.invoice, first.invoiceNo), isNull);
      expect(await of(DocumentKind.invoice, third.invoiceNo), 'B');

      // Deleted: the invoice before it says how its device numbered then.
      await db().delete('invoices', where: 'id = ?', whereArgs: [second.id]);
      await db().delete('invoices', where: 'id = ?', whereArgs: [fourth.id]);
      expect(await of(DocumentKind.invoice, second.invoiceNo), isNull);
      expect(await of(DocumentKind.invoice, fourth.invoiceNo), 'B');
      // Nothing before it: the one after it.
      await db().delete('invoices', where: 'id = ?', whereArgs: [first.id]);
      expect(await of(DocumentKind.invoice, first.invoiceNo), 'B');
      // No invoice left at all: the prefix the device has today.
      await db().delete('invoices');
      expect(await of(DocumentKind.invoice, 1), 'B');
      expect(await of(DocumentKind.invoice, 2), 'B');
    });
  });

  group('device B\'s documents on the main device and on another client', () {
    late ({
      Invoice sale,
      Invoice cards,
      DebtEntry payment,
      InvoiceReturn back,
    }) b;

    setUp(() async => b = await morningOnB());

    /// What everybody must read, whoever holds the rows.
    Future<void> expectBEverywhere() async {
      expect(await of(DocumentKind.invoice, b.sale.invoiceNo), 'B');
      expect(await of(DocumentKind.saleReturn, b.back.returnNo), 'B');
      expect(await of(DocumentKind.receipt, b.payment.receiptNo!), 'B');
      expect(await of(DocumentKind.shift, span + 1), 'B');

      // The card-code list and the lookup.
      final listed = (await shop.vouchers.codesOfInvoice(b.cards.id!)).single;
      expect(listed.soldInvoiceNo, span + 2);
      expect(listed.soldInvoiceSeriesNo, 2);
      expect(listed.soldInvoicePrefix, 'B');

      // The audit log.
      final said = await auditSays();
      expect(said, containsAll(<String>{
        'invoice_no:B-1', // the return names its invoice
        'invoice_no:B-2', // the reprint
        'return_no:B-1',
        'shift_no:B-1',
      }));
      for (final line in said.where((l) => l.contains(':B-') == false)) {
        // Whatever else is said is another device's own, with ITS prefix.
        expect(line, isNot(matches(RegExp(r':[0-9]+$'))), reason: line);
      }
    }

    test('on B itself', () async {
      await expectBEverywhere();
      expect((await shop.vouchers.lookup(codeA)).single.soldInvoicePrefix, 'B');
    });

    test('on the main device (prefix A): B-1 stays B-1 beside its own A-1',
        () async {
      await becomeDevice(0, prefix: 'A', role: 'H');
      await knowDevice(0, 'A');
      await knowDevice(1, 'B');
      final own = await shop.sell([shop.tea()]);
      expect(own.invoiceNo, 1);
      expect(own.seriesPrefix, 'A');
      await shop.vouchers.logReprint(
        invoiceNo: own.invoiceNo,
        codeCount: 0,
        output: 'print',
      );

      await expectBEverywhere();
      expect((await shop.vouchers.lookup(codeA)).single.soldInvoicePrefix, 'B');
      expect(await auditSays(), contains('invoice_no:A-1'));

      // Typed as shown: "B-1" finds B's and not the main device's own 1.
      final archive = ArchiveRepository(db());
      expect(
        {
          for (final e
              in await archive.page(filter: const ArchiveFilter(invoiceNo: 1)))
            documentFileNumber(e.seriesNo, e.seriesPrefix),
        },
        {'A-1', 'B-1'},
      );
      expect(
        (await archive.page(
          filter: const ArchiveFilter(invoiceNo: 1, invoicePrefix: 'B'),
        ))
            .map((e) => e.id),
        [b.sale.id],
      );
      expect(
        (await archive.page(
          filter: const ArchiveFilter(invoiceNo: 1, invoicePrefix: 'A'),
        ))
            .map((e) => e.id),
        [own.id],
      );
      expect(
        await archive.page(
          filter: const ArchiveFilter(invoiceNo: 1, invoicePrefix: 'C'),
        ),
        isEmpty,
      );
    });

    test('the main device takes back what B sold: return A-1 of invoice B-1',
        () async {
      await becomeDevice(0, prefix: 'A', role: 'H');
      final hubReturn = await shop.corrections.saveReturn(ReturnDraft(
        invoiceId: b.sale.id!,
        method: RefundMethod.debt,
        lines: [
          ReturnLineRequest(
            invoiceItemId: b.sale.items.single.id!,
            qtyThousandths: 500,
          ),
        ],
      ));
      expect(hubReturn.returnNo, 1);
      expect(hubReturn.seriesPrefix, 'A');
      expect(hubReturn.invoiceNo, span + 1);
      expect(hubReturn.invoiceSeriesPrefix, 'B');

      // Read back, and found by either number as it is shown.
      final read = (await shop.corrections.returnById(hubReturn.id))!;
      expect(read.seriesPrefix, 'A');
      expect(read.invoiceSeriesPrefix, 'B');
      Future<Set<int>> found(String prefix) async => {
            for (final r in await shop.corrections.returnsPage(
              ArchiveFilter(invoiceNo: 1, invoicePrefix: prefix),
            ))
              r.id,
          };
      expect(
        {
          for (final r in await shop.corrections
              .returnsPage(const ArchiveFilter(invoiceNo: 1)))
            r.id,
        },
        {b.back.id, hubReturn.id},
      );
      // "B-1": B's own return B-1, and the returns of invoice B-1.
      expect(await found('B'), {b.back.id, hubReturn.id});
      // "A-1": the return A-1 only — there is no invoice A-1 with returns.
      expect(await found('A'), {hubReturn.id});
      expect(await found('C'), isEmpty);

      // The audit log names both papers of that return, each its own.
      expect(
        await auditSays(),
        containsAll(<String>{'return_no:A-1', 'invoice_no:B-1'}),
      );

      // The ledger entry of the return is stamped A (its own number); the
      // invoice it names is B's — in the daily report's workbook too.
      final data =
          await DebtReportRepository(db()).build(now: DateTime.now());
      final entry = data.movements
          .map((m) => m.entry)
          .singleWhere((e) => e.returnNo == hubReturn.returnNo);
      expect(entry.type, DebtEntryType.saleReturn);
      expect(entry.seriesPrefix, 'A');
      expect(entry.invoicePrefix, 'B');
      final sheets = [
        for (final file
            in ZipDecoder().decodeBytes(buildDebtReportXlsx(data)).files)
          if (file.isFile) utf8.decode(file.content as List<int>),
      ].join();
      expect(sheets, contains('>B-1<'));
      expect(sheets, isNot(contains('100000000')));
    });

    test('on another client (device 2, prefix C)', () async {
      await becomeDevice(2, prefix: 'C', role: 'C');
      await expectBEverywhere();
      // Its own sale beside them: C-1.
      final own = await shop.sell([shop.tea()]);
      expect(own.invoiceNo, 2 * span + 1);
      expect(own.seriesPrefix, 'C');
      expect(await of(DocumentKind.invoice, own.invoiceNo), 'C');
      expect(await of(DocumentKind.invoice, b.sale.invoiceNo), 'B');
    });

    test('the card\'s invoice was deleted: the code still says B-2', () async {
      await becomeDevice(0, prefix: 'A', role: 'H');
      await db()
          .delete('invoices', where: 'id = ?', whereArgs: [b.cards.id]);
      final code = (await shop.vouchers.lookup(codeA)).single;
      expect(code.invoiceId, isNull);
      expect(code.soldInvoiceSeriesNo, 2);
      expect(code.soldInvoicePrefix, 'B', reason: 'B-1 is its neighbour');
      expect(await auditSays(), contains('invoice_no:B-2'));
    });

    test('none of B\'s invoices is left: the shop\'s list of devices says '
        'whose numbers they were', () async {
      await becomeDevice(0, prefix: 'A', role: 'H');
      await knowDevice(1, 'B');
      await db().update('local_state', {'paused': 1}, where: 'id = 1');
      await db().delete('invoice_returns');
      await db().delete('invoices');
      await db().update('local_state', {'paused': 0}, where: 'id = 1');
      expect(await of(DocumentKind.invoice, span + 2), 'B');
      expect(
        (await shop.vouchers.lookup(codeA)).single.soldInvoicePrefix,
        'B',
      );
      // The main device's own, by its own prefix of today.
      expect(await of(DocumentKind.invoice, 7), 'A');
      // A device nobody knows: its stand-in, never a bare number.
      expect(await of(DocumentKind.invoice, 5 * span + 7), 'D5');
    });
  });

  group('a device that was given no prefix', () {
    test('its documents are read under its stand-in everywhere', () async {
      await becomeDevice(3);
      final sale = await shop.sell([shop.tea()]);
      await shop.loadCodes(codeA);
      final cards = await shop.sell([shop.card()]);
      await shop.vouchers.logReprint(
        invoiceNo: cards.invoiceNo,
        codeCount: 1,
        output: 'print',
      );
      expect(sale.invoiceNo, 3 * span + 1);
      expect(sale.seriesPrefix, 'D3');
      expect(
        (await db().query('invoices', where: 'id = ?', whereArgs: [sale.id]))
            .single['series_prefix'],
        isNull,
        reason: 'nothing is written: it is how the number is shown',
      );
      expect((await shop.invoices.getById(sale.id!))!.seriesPrefix, 'D3');
      expect(await of(DocumentKind.invoice, sale.invoiceNo), 'D3');
      expect(
        (await shop.vouchers.lookup(codeA)).single.soldInvoicePrefix,
        'D3',
      );
      expect(await auditSays(), contains('invoice_no:D3-2'));

      // Found by what is shown.
      final archive = ArchiveRepository(db());
      expect(
        (await archive.page(
          filter: const ArchiveFilter(invoiceNo: 1, invoicePrefix: 'D3'),
        ))
            .map((e) => e.id),
        [sale.id],
      );
      expect(
        await archive.page(
          filter: const ArchiveFilter(invoiceNo: 1, invoicePrefix: 'D2'),
        ),
        isEmpty,
      );
    });
  });

  group('many at once', () {
    test('a page of numbers is looked up in a few statements', () async {
      await becomeDevice(1, prefix: 'B');
      final ids = <int>[];
      for (var i = 0; i < 3; i++) {
        ids.add((await shop.sell([shop.tea()])).invoiceNo);
      }
      await becomeDevice(0, prefix: 'A', role: 'H');
      final own = (await shop.sell([shop.tea()])).invoiceNo;

      final wanted = [
        ...ids,
        own,
        // 250 numbers of B that have no invoice: B's neighbours answer.
        for (var n = 100; n < 350; n++) span + n,
        // And of a device without a prefix or a document.
        4 * span + 1,
      ];
      final prefixes =
          await DocumentPrefixRepository(db()).resolve(invoices: wanted);
      for (final stored in wanted) {
        final device = deviceNumberOf(stored);
        expect(
          prefixes.of(DocumentKind.invoice, stored),
          switch (device) { 0 => 'A', 1 => 'B', _ => 'D$device' },
          reason: '$stored',
        );
      }
      // Asked about nothing, it answers by the device alone.
      const none = DocumentPrefixes.none();
      expect(none.of(DocumentKind.invoice, 17), isNull);
      expect(none.of(DocumentKind.invoice, span + 17), 'D1');
      expect(none.of(DocumentKind.invoice, null), isNull);
    });

    test('each seek goes by the index of the number', () async {
      await becomeDevice(1, prefix: 'B');
      await shop.sell([shop.tea()]);
      for (final kind in [
        DocumentKind.invoice,
        DocumentKind.saleReturn,
        DocumentKind.receipt,
      ]) {
        final plan = [
          for (final row in await db().rawQuery(
            'EXPLAIN QUERY PLAN SELECT '
            '${DocumentPrefixRepository.sql(kind, '${span + 1}')}',
          ))
            '${row['detail']}',
        ].join('\n');
        // (Newer SQLite names the alias, older ones the table.)
        expect(
          plan,
          isNot(matches(RegExp('SCAN (TABLE )?(${kind.table}|dp)( |\$)'))),
          reason: plan,
        );
        expect(plan, contains('INDEX'), reason: plan);
      }
    });
  });
}
