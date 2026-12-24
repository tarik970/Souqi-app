import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/invoice_correction_repository.dart';
import 'package:souqi/data/repositories/location_repository.dart';
import 'package:souqi/data/repositories/year_archive_repository.dart';
import 'package:souqi/data/sync/archive_mirror.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/hub_change.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/data/sync/sync_applier.dart';
import 'package:souqi/data/sync/sync_reader.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/stock.dart' show StockLocation;
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/year_archive_test_kit.dart' hide figuresOf;
import '../data/year_archive_test_kit.dart' as kit show figuresOf;
import 'field_sim.dart';
import 'ops_14d.dart';
import 'simulator.dart';
import 'stock_sim.dart';

/// ARCHIVING A YEAR IN A SHOP OF SEVERAL DEVICES (app 1.4.3), against the
/// simulator — the app's own archive, sync and removal, minus the network.
///
/// THE LAW: the statistics, the profit and the figures "from the archive"
/// of every period read the same BEFORE the archive, DURING it (the main
/// device half way; a counter that has only some of the run's rows; a
/// counter half way through removing its own copy; killed and started
/// again) and AFTER it — to the minor unit, on EVERY device. A day is never
/// counted twice and never not at all.
///
/// Told twice: of a shop without stock, and of one that keeps it (app 2.0.7)
/// — there "every figure" is also what is on the shelf and what it cost.
void main() {
  setUpAll(sqfliteFfiInit);
  group('without stock:', () => _archiveOf(stock: false));
  group('WITH STOCK:', () => _archiveOf(stock: true));
}

void _archiveOf({required bool stock}) {
  Future<String> figuresOf(Database db) async => [
        await kit.figuresOf(db),
        if (stock) ...[
          for (final MapEntry(:key, :value)
              in (await SimStock.levels(db)).entries.toList()
                ..sort((a, b) => a.key.compareTo(b.key)))
            '$key: $value',
          for (final MapEntry(:key, :value)
              in (await SimStock.averages(db)).entries.toList()
                ..sort((a, b) => a.key.compareTo(b.key)))
            '$key: $value',
        ],
      ].join('\n');

  late Sim sim;
  late SimShop shop;
  late SimDevice c2;
  late SimDevice c3;
  late ArchiveBench bench;
  late String sugar;
  late String tea;

  Database hub() => sim.hub.db;

  /// Every device sends and takes until nothing moves.
  Future<void> settle([List<SimDevice>? devices]) async {
    for (var round = 0; round < 3; round++) {
      for (final device in devices ?? [c2, c3]) {
        final did = await sim.sync(device);
        expect(did.caughtUp, isTrue, reason: '${device.name} round $round');
        expect(did.stuck, isEmpty);
      }
    }
  }

  Future<int> count(Database db, String table, [String? where]) async =>
      (await db.rawQuery(
        'SELECT COUNT(*) AS n FROM $table ${where == null ? '' : 'WHERE $where'}',
      ))
          .first['n']! as int;

  int ms(DateTime at) => at.toUtc().millisecondsSinceEpoch;

  final in2025 =
      'created_at >= ${DateTime(2025).toUtc().millisecondsSinceEpoch} '
      'AND created_at < ${DateTime(2026).toUtc().millisecondsSinceEpoch}';

  Future<List<Map<String, Object?>>> notes(Database db, String action) async => [
        for (final row in await db.query('audit_log',
            where: 'action = ?', whereArgs: [action], orderBy: 'id'))
          {
            ...row,
            'details': (jsonDecode(row['details']! as String) as Map)
                .cast<String, Object?>(),
          },
      ];

  /// The archived days of a device as the statistics read them: day → the
  /// sums of all runs.
  Future<String> archivedOf(Database db) async => [
        for (final row in await db.rawQuery(
          'SELECT day_start, SUM(invoice_count) AS n, '
          'SUM(total_base_minor) AS total, SUM(return_count) AS r, '
          'SUM(returns_base_minor) AS returned, SUM(cogs_base_minor) AS cogs '
          'FROM archived_days GROUP BY day_start ORDER BY day_start',
        ))
          '${row['day_start']}: ${row['n']} ${row['total']} ${row['r']} '
              '${row['returned']} ${row['cogs']}',
      ].join('\n');

  /// The rows of the two archive tables of a device, as two devices can be
  /// compared.
  Future<Map<String, Object?>> archiveRows(SimDevice device) async {
    final rows = await shopRows(device);
    return {
      'archive_runs': rows['archive_runs'],
      'archived_days': rows['archived_days'],
      'archived_stock': rows['archived_stock'],
      'archived_costs': rows['archived_costs'],
    };
  }

  /// The main device starts the archive of 2025: the file is written and
  /// checked, the run recorded — nothing removed yet.
  Future<ArchiveRun> begin() async {
    final created = await bench.export(hub());
    return YearArchiveRepository(hub()).begin(
      from: ArchiveYears.from,
      to: ArchiveYears.to,
      label: '2025',
      fileName: created.name,
      exported: created.facts,
    );
  }

  Future<int> hubChunk(ArchiveRun run, {int limit = 2}) =>
      YearArchiveRepository(hub()).removeChunk(run, baseDecimals: 0, limit: limit);

  Future<void> hubFinish(ArchiveRun run, {int limit = 2}) async {
    while (await hubChunk(run, limit: limit) > 0) {}
    expect(await YearArchiveRepository(hub()).complete(run), isTrue);
  }

  setUp(() async {
    sim = await Sim.open();
    shop = SimShop(sim);
    bench = await ArchiveBench.open();
    // Old sales are voided in these tests at whatever "now" the machine has.
    await hub().insert('settings', {
      'key': 'void_max_age_days',
      'value': '0',
      'updated_at': 0,
    });
    sugar = await shop.product(sim.hub, 'Sugar', price: 8000);
    tea = await shop.product(sim.hub, 'Tea', price: 3000);
    await hub().rawUpdate(
      "UPDATE products SET cost_minor = price_minor * 6 / 10, "
      "cost_currency_code = 'SYP'",
    );
    if (stock) {
      await SimStock.switchOn(sim.hub);
      // Since before the first sale of these tests.
      await hub().update(
        'settings',
        {'value': '${ms(DateTime(2024, 12, 1))}'},
        where: "key = 'inventory_since'",
      );
      await SimStock.count(sim.hub, sugar, 40, at: DateTime(2024, 12, 2));
      await SimStock.count(sim.hub, tea, 25, at: DateTime(2024, 12, 2));
    }
    c2 = await sim.join('Counter 2');
    c3 = await sim.join('Counter 3');

    // ---- 2025, on three devices ------------------------------------------
    final corrections = InvoiceCorrectionRepository(hub(), codeCipher: sim.hub.cipher);
    final first =
        await shop.sell(sim.hub, {sugar: 2, tea: 1}, at: DateTime(2025, 1, 10, 12));
    // Half of it comes back a month later (another day of the same year).
    await corrections.saveReturn(
      ReturnDraft(
        invoiceId: first.invoice.id!,
        lines: [
          ReturnLineRequest(
            invoiceItemId: first.invoice.items.first.id!,
            qtyThousandths: 1000,
          ),
        ],
      ),
      now: DateTime(2025, 2, 3, 10),
    );
    await shop.sell(sim.hub, {sugar: 1}, at: DateTime(2025, 3, 5, 9));
    await shop.sell(c2, {tea: 3}, at: DateTime(2025, 3, 5, 15));
    await shop.sell(c3, {sugar: 1, tea: 1}, at: DateTime(2025, 6, 1, 18));
    final voided = await shop.sell(sim.hub, {sugar: 1}, at: DateTime(2025, 7, 7, 11));
    await corrections.voidInvoice(
      voided.invoice.id!,
      reason: 'wrong customer',
      now: DateTime(2025, 7, 7, 13),
    );
    await shop.sell(c2, {sugar: 3}, at: DateTime(2025, 8, 1, 12));
    await shop.sell(c3, {tea: 2}, at: DateTime(2025, 11, 2, 12));
    // The last sale of the year, returned in the next one.
    final last = await shop.sell(sim.hub, {tea: 2}, at: DateTime(2025, 12, 31, 23, 30));
    await corrections.saveReturn(
      ReturnDraft(
        invoiceId: last.invoice.id!,
        lines: [
          ReturnLineRequest(
            invoiceItemId: last.invoice.items.first.id!,
            qtyThousandths: 1000,
          ),
        ],
      ),
      now: DateTime(2026, 1, 2, 9),
    );
    // ---- 2026: this year stays -------------------------------------------
    await shop.sell(sim.hub, {sugar: 1}, at: DateTime(2026, 2, 1, 12));
    await shop.sell(c2, {tea: 1}, at: DateTime(2026, 2, 20, 12));
    await shop.sell(c3, {sugar: 2}, at: DateTime(2026, 3, 3, 12));
    await settle();
  });

  tearDown(() async {
    if (stock) {
      // Whatever a test did: the numbers are what their rows add up to, and
      // no device was left with a movement of its own.
      for (final device in [sim.hub, c2, c3]) {
        await SimStock.expectLevelsAreSums(device);
      }
    }
    await sim.close();
    await bench.close();
  });

  test('the shop of the tests: every device holds the same year', () async {
    final figures = await figuresOf(hub());
    expect(await count(hub(), 'invoices', in2025), 8);
    expect(await figuresOf(c2.db), figures);
    expect(await figuresOf(c3.db), figures);
    // Something of everything is in the figures.
    expect(figures, contains('returns 2'));
  });

  test(
      'AN INVOICE THAT ARRIVES AFTER ITS LEDGER ENTRY in the same batch is '
      'not taken for one that went with an archive: the entry keeps its link '
      '(chaos seed 1038)', () async {
    final buyer = await shop.customer(sim.hub, 'Hasan');
    await settle([c2]);
    // An archive the counter has not heard of yet: begun after its cursor.
    await begin();
    // A sale of this year on credit, corrected afterwards: the invoice's
    // newest line comes after its ledger entry's, and a row travels at its
    // newest line — the entry is first in the batch.
    final sale = await shop.sell(c2, {tea: 2},
        customer: buyer, paid: 0, at: DateTime(2026, 4, 1, 12));
    await InvoiceCorrectionRepository(c2.db, codeCipher: c2.cipher)
        .voidInvoice(sale.invoice.id!, reason: 'wrong customer',
            now: DateTime(2026, 4, 1, 13));
    final invoice =
        await SimShop.uuidOf(c2.db, 'invoices', sale.invoice.id!);
    int linked(Map<String, Map<String, Object?>> rows) => [
          for (final row in rows.values)
            if (row['invoice_id'] == invoice) row,
        ].length;
    final made = linked((await shopRows(c2))['debt_transactions']!);
    expect(made, greaterThan(0), reason: 'the counter linked its entries');
    await settle([c2]);

    final hubRows = (await shopRows(sim.hub))['debt_transactions']!;
    final mine = (await shopRows(c2))['debt_transactions']!;
    expect(linked(hubRows), made,
        reason: 'the main device links the entries to the invoice too');
    expect(linked(mine), made, reason: 'and the counter keeps its links');
    expect(mine, hubRows, reason: 'the ledger reads the same everywhere');
    expect(await count(hub(), 'audit_log', "action = 'SYNC_LATE_SALE'"), 0);
  });

  test(
      'BEFORE, DURING AND AFTER: every figure of every period reads the same '
      'on every device, whatever part of the run a counter has', () async {
    final figures = await figuresOf(hub());
    Future<void> same(String when) async {
      for (final device in [sim.hub, c2, c3]) {
        expect(await figuresOf(device.db), figures,
            reason: '$when — ${device.name}');
      }
    }

    // ---- The main device half way ----------------------------------------
    final run = await begin();
    expect(await hubChunk(run), 2);
    await same('first chunk, nobody told');
    await settle([c2]);
    await same('Counter 2 has a run that is not finished and some days');
    // A run that is not finished: a counter removes nothing.
    expect((await ArchiveMirror(c2.db).step()).more, isFalse);
    expect(await count(c2.db, 'invoices', in2025), 8);
    await same('…and its housekeeping ran');
    expect(await hubChunk(run), 2);
    await settle([c2]);
    await same('second chunk');

    // ---- The main device is done; a counter gets the rows in pieces ------
    await hubFinish(run);
    expect(await count(hub(), 'invoices', in2025), 0);
    await same('the main device is done, the counters not told');
    c3.batchLimit = 2;
    for (var cut = 2; cut < 40; cut++) {
      final did = await sim.sync(c3, cutAfter: cut);
      await same('Counter 3 cut after $cut messages');
      // Whatever it has by now, its housekeeping runs — and changes no
      // figure.
      await ArchiveMirror(c3.db).run(limit: 1);
      await same('Counter 3 cut after $cut messages, housekeeping');
      if (did.caughtUp) break;
    }
    await settle();

    // ---- A counter removes its own copy, a chunk at a time ---------------
    for (final device in [c2, c3]) {
      var steps = 0;
      while (true) {
        final step = await ArchiveMirror(device.db).step(limit: 2);
        await same('${device.name} step ${++steps}');
        if (!step.more) {
          expect(step.wait, isNull, reason: device.name);
          break;
        }
        // The app is killed between two chunks.
        if (steps == 2) {
          await device.restart();
          await same('${device.name} killed after step $steps');
        }
      }
      expect(await count(device.db, 'invoices', in2025), 0,
          reason: device.name);
      expect(await count(device.db, 'invoices'), 3, reason: device.name);
      expect(await ArchiveMirror(device.db).hasWork(), isFalse);
    }

    // ---- After: the same rows on every device ----------------------------
    await settle();
    await same('after');
    final archived = await archivedOf(hub());
    expect(archived, isNotEmpty);
    for (final device in [c2, c3]) {
      expect(await archivedOf(device.db), archived, reason: device.name);
      expect(await archiveRows(device), await archiveRows(sim.hub),
          reason: device.name);
      // Nothing of it is a change to send.
      expect(await count(device.db, 'change_log'), 0, reason: device.name);
      expect(
        await SyncStore(device.db).readPrefix(ArchiveMirror.stashPrefix),
        isEmpty,
      );
    }
    // What the shop keeps of the year: the debt ledger, the audit line.
    expect(await notes(c2.db, AuditAction.archiveYear.db), hasLength(1));
  });

  test(
      'a counter that was APART with an unsent sale of the archived year: the '
      'sale is kept as an invoice everywhere, counted once, and the owner is '
      'told', () async {
    // Counter 3 sells on the last day of the year and is not seen again
    // until the year is archived.
    final late_ = await shop.sell(c3, {sugar: 1, tea: 2},
        at: DateTime(2025, 12, 30, 17));
    final before = await figuresOf(hub());
    final withLate = await figuresOf(c3.db);
    expect(withLate, isNot(before));

    final run = await begin();
    await hubFinish(run);
    await settle([c2]);
    expect((await ArchiveMirror(c2.db).run(limit: 3)).wait, isNull);
    expect(await figuresOf(hub()), before);
    expect(await figuresOf(c2.db), before);
    // Apart: Counter 3 knows nothing, and its housekeeping does nothing.
    expect((await ArchiveMirror(c3.db).step()).more, isFalse);
    expect(await figuresOf(c3.db), withLate);

    // IT CONNECTS, sends the sale — and the link is cut before it has read
    // what the main device made of it.
    final cut = await sim.sync(
      c3,
      cutHubBefore: (message) => message.type == SyncMessageType.rows,
    );
    expect(cut.cut, isTrue);
    expect(cut.pushed, greaterThan(0));
    expect(await figuresOf(hub()), withLate, reason: 'the sale counts');
    expect(await SimShop.row(sim.hub, 'invoices', late_.uuid), isNotNull);
    expect(await figuresOf(c3.db), withLate);
    final early = await ArchiveMirror(c3.db).step();
    expect(early.removed, 0, reason: 'it has not read the main device yet');
    expect(await figuresOf(c3.db), withLate);

    // Now it reads everything.
    await settle([c3]);
    expect(await figuresOf(c3.db), withLate);
    var steps = 0;
    while (true) {
      final step = await ArchiveMirror(c3.db).step(limit: 2);
      expect(await figuresOf(c3.db), withLate, reason: 'step ${++steps}');
      if (!step.more) {
        expect(step.wait, isNull);
        break;
      }
    }
    await settle();
    await ArchiveMirror(c2.db).run();

    // ONE INVOICE OF 2025 IS LEFT, on every device: the late one.
    for (final device in [sim.hub, c2, c3]) {
      expect(await figuresOf(device.db), withLate, reason: device.name);
      final left = await device.db.query('invoices', where: in2025);
      expect(left, hasLength(1), reason: device.name);
      expect(SyncSchema.uuidText(left.single['uuid']), late_.uuid);
      expect(await count(device.db, 'invoice_items',
          'invoice_id = ${left.single['id']}'), 2);
      expect(await archiveRows(device), await archiveRows(sim.hub),
          reason: device.name);
    }

    // THE OWNER IS TOLD, once: in the audit log (on every device) and in
    // the review list of the main device.
    final told = await notes(hub(), AuditAction.syncLateSale.db);
    expect(told, hasLength(1));
    final details = told.single['details']! as Map<String, Object?>;
    expect(details['row'], late_.uuid);
    expect(details['device'], (await c3.identity()).deviceNo);
    expect(details['device_name'], 'Counter 3');
    expect(details['year'], '2025');
    expect(details['amount'], 14000);
    expect(details['invoice_no'], late_.invoice.invoiceNo);
    expect(await notes(c2.db, AuditAction.syncLateSale.db), hasLength(1));
    final review = await ReviewList(hub()).items();
    expect(
      review.where((line) => line.action == AuditAction.syncLateSale.db),
      hasLength(1),
    );
    await ReviewList(hub()).keep(review.firstWhere(
      (line) => line.action == AuditAction.syncLateSale.db,
    ));
    expect(await ReviewList(hub()).count(), 0);

    // THE YEAR CAN BE ARCHIVED AGAIN: the second archive takes the late
    // sale, and every counter follows.
    final years = await YearArchiveRepository(hub()).years();
    expect([for (final year in years) year.year], [2025]);
    expect(years.single.facts.invoices, 1);
    final second = await begin();
    await hubFinish(second);
    await settle();
    for (final device in [c2, c3]) {
      expect(await figuresOf(device.db), withLate, reason: device.name);
      expect((await ArchiveMirror(device.db).run()).wait, isNull);
    }
    for (final device in [sim.hub, c2, c3]) {
      expect(await figuresOf(device.db), withLate, reason: device.name);
      expect(await count(device.db, 'invoices', in2025), 0,
          reason: device.name);
      expect(await archiveRows(device), await archiveRows(sim.hub),
          reason: device.name);
      // The movements that stay read the same as well: what was sold in the
      // archived year is gone everywhere.
      expect((await shopRows(device))['stock_movements'],
          (await shopRows(sim.hub))['stock_movements'],
          reason: device.name);
      expect(
        await count(device.db, 'stock_movements',
            "type IN ('SALE', 'SALE_VOID', 'RETURN') AND "
            '${in2025.replaceAll('created_at', 'moved_at')}'),
        0,
        reason: device.name,
      );
    }
  });

  test(
      'a sale that arrives WHILE the main device is still removing is not '
      'taken by that archive: it stays an invoice and the run still finishes',
      () async {
    final late_ =
        await shop.sell(c2, {tea: 5}, at: DateTime(2025, 4, 4, 10));
    final expected = await figuresOf(c2.db);
    final run = await begin();
    expect(await hubChunk(run, limit: 3), 3);
    await settle([c2]);
    expect(await figuresOf(hub()), expected);
    expect(await SimShop.row(sim.hub, 'invoices', late_.uuid), isNotNull);
    // The rest goes; the late sale does not, and nothing waits for it.
    expect(await YearArchiveRepository(hub()).remaining(run), 5);
    await hubFinish(run);
    expect(await SimShop.row(sim.hub, 'invoices', late_.uuid), isNotNull);
    expect(await YearArchiveRepository(hub()).pendingRun(), isNull);
    expect(await figuresOf(hub()), expected);
    await settle();
    for (final device in [c2, c3]) {
      expect((await ArchiveMirror(device.db).run(limit: 2)).wait, isNull);
      expect(await figuresOf(device.db), expected, reason: device.name);
      expect(await count(device.db, 'invoices', in2025), 1,
          reason: device.name);
      expect(await archiveRows(device), await archiveRows(sim.hub));
    }
    expect(await notes(hub(), AuditAction.syncLateSale.db), hasLength(1));
  });

  test(
      'AN INVOICE WITH AN UNSENT LINE IS NEVER REMOVED: the run waits for it '
      'on that counter, and no figure moves', () async {
    final figures = await figuresOf(hub());
    final run = await begin();
    await hubFinish(run);
    await settle();
    // Before its housekeeping runs, Counter 2 writes something about one
    // of its sales of 2025.
    final mine = (await c2.db.query(
      'invoices',
      where: '$in2025 AND invoice_no / ${SyncSchema.numberSpan} = '
          '${(await c2.identity()).deviceNo}',
      orderBy: 'id',
    ))
        .first;
    await c2.db.update('invoices', {'note': 'asked for a bag'},
        // (Any column: what matters is that a line of it is unsent.)
        where: 'id = ?', whereArgs: [mine['id']]);
    expect(await count(c2.db, 'change_log'), 1);

    final did = await ArchiveMirror(c2.db).run(limit: 2);
    expect(did.wait, MirrorWait.unsent);
    expect(did.removed, 7);
    final left = await c2.db.query('invoices', where: in2025);
    expect(left.single['uuid'], mine['uuid']);
    expect(await count(c2.db, 'change_log'), 1, reason: 'still to be sent');
    expect(await figuresOf(c2.db), figures);
    expect(await ArchiveMirror(c2.db).hasWork(), isTrue);

    // Sent: the main device archived that invoice long ago — the note comes
    // too late, and the owner is told. Then the counter is done.
    await settle([c2]);
    expect(await count(c2.db, 'change_log'), 0);
    expect(await count(hub(), 'invoices', in2025), 0,
        reason: 'an archived invoice does not come back');
    expect((await ArchiveMirror(c2.db).run(limit: 2)).wait, isNull);
    expect(await count(c2.db, 'invoices', in2025), 0);
    expect(await figuresOf(c2.db), figures);
    expect(await figuresOf(hub()), figures);
    expect(await archiveRows(c2), await archiveRows(sim.hub));
    final told = await notes(hub(), AuditAction.syncLateSale.db);
    expect(told, hasLength(1));
    expect((told.single['details']! as Map)['kept'], 0);
  });

  test(
      'AN INVOICE A COUNTER IS CORRECTING is left to it: the run waits for '
      'the return, then takes it — counted once everywhere', () async {
    // Counter 2 was given its sale of March to correct (it holds the main
    // device's claim), and goes offline.
    final sale = (await c2.db.query(
      'invoices',
      where: '$in2025 AND invoice_no / ${SyncSchema.numberSpan} = '
          '${(await c2.identity()).deviceNo}',
      orderBy: 'id',
    ))
        .first;
    final hex = SyncSchema.uuidText(sale['uuid']);
    expect(await Ops14d.claimInvoice(sim, c2, hex), isNull);
    await Ops14d.hangUp(c2);

    // The main device archives 2025 meanwhile: everything but that one.
    final run = await begin();
    while (await hubChunk(run, limit: 3) > 0) {}
    expect(await YearArchiveRepository(hub()).remaining(run), 1);
    expect(await YearArchiveRepository(hub()).complete(run), isFalse);
    expect(await count(hub(), 'invoices', in2025), 1);
    final figures = await figuresOf(hub());
    await settle([c3]);
    expect((await ArchiveMirror(c3.db).run()).removed, 0,
        reason: 'the run is not finished');
    expect(await figuresOf(c3.db), figures);

    // Offline, Counter 2 takes back a tea of it; then it connects.
    final item = (await c2.db.query('invoice_items',
            where: 'invoice_id = ?', whereArgs: [sale['id']]))
        .first;
    await InvoiceCorrectionRepository(c2.db, codeCipher: c2.cipher).saveReturn(
      ReturnDraft(
        invoiceId: sale['id']! as int,
        lines: [
          ReturnLineRequest(
            invoiceItemId: item['id']! as int,
            qtyThousandths: 1000,
          ),
        ],
      ),
      now: DateTime(2026, 4, 1, 10),
    );
    final returned = await figuresOf(c2.db);
    expect(returned, isNot(figures));
    await settle();
    expect(await figuresOf(hub()), returned);
    expect(await count(hub(), 'invoice_returns'), greaterThan(0));

    // The claim has done its work: the run takes the invoice and finishes.
    await hubFinish(run);
    await settle();
    for (final device in [c2, c3]) {
      expect((await ArchiveMirror(device.db).run(limit: 2)).wait, isNull,
          reason: device.name);
    }
    for (final device in [sim.hub, c2, c3]) {
      expect(await figuresOf(device.db), returned, reason: device.name);
      expect(await count(device.db, 'invoices', in2025), 0,
          reason: device.name);
      expect(await archiveRows(device), await archiveRows(sim.hub),
          reason: device.name);
    }
    final waiting = await hub().rawQuery(
      "SELECT COUNT(*) AS n FROM sync_state WHERE key LIKE 'wait:%'",
    );
    expect(waiting.single['n'], 0, reason: 'nothing waits');
    expect(await notes(hub(), AuditAction.syncDropped.db), isEmpty);
  });

  test('a device that joins after the archive has nothing to remove', () async {
    final figures = await figuresOf(hub());
    final run = await begin();
    await hubFinish(run);
    final c4 = await sim.join('Counter 4');
    expect(await figuresOf(c4.db), figures);
    expect(await ArchiveMirror(c4.db).hasWork(), isTrue);
    // It has not asked the main device for anything yet.
    expect((await ArchiveMirror(c4.db).step()).wait, MirrorWait.sync);
    await settle([c4]);
    final did = await ArchiveMirror(c4.db).run();
    expect(did.removed, 0);
    expect(did.wait, isNull);
    expect(await ArchiveMirror(c4.db).hasWork(), isFalse);
    expect(await figuresOf(c4.db), figures);
    expect(await archiveRows(c4), await archiveRows(sim.hub));
  });

  test(
      'the days of a run come down once more (a batch applied again, a '
      'device that asks again): nothing is counted twice', () async {
    final figures = await figuresOf(hub());
    final run = await begin();
    await hubFinish(run);
    // Everything the main device has about the archive, read as one batch.
    final from = await c2.cursor();
    final batch = await SyncReader(hub()).read(
      after: from,
      forDevice: (await c2.identity()).deviceNo,
      limit: 500,
    );
    expect((await SyncApplier(c2.db).apply(batch)).accepted, isTrue);
    expect(await figuresOf(c2.db), figures);
    await applyAgain(c2, batch);
    expect(await figuresOf(c2.db), figures);
    // Half way through its own removal, the same rows arrive again.
    expect((await ArchiveMirror(c2.db).step(limit: 3)).removed, 3);
    await applyAgain(c2, batch);
    expect(await figuresOf(c2.db), figures);
    expect((await ArchiveMirror(c2.db).run(limit: 3)).wait, isNull);
    expect(await figuresOf(c2.db), figures);
    await applyAgain(c2, batch);
    expect(await figuresOf(c2.db), figures);
    expect(await archiveRows(c2), await archiveRows(sim.hub));
  });

  test('archiving by hand stays the main device\'s: a counter is refused',
      () async {
    final created = await bench.export(c2.db);
    final counter = YearArchiveRepository(c2.db);
    await expectLater(
      counter.begin(
        from: ArchiveYears.from,
        to: ArchiveYears.to,
        label: '2025',
        fileName: created.name,
        exported: created.facts,
      ),
      throwsA(
        isA<PairedDeviceException>()
            .having((e) => e.what, 'what', PairedRefusal.archive),
      ),
    );
    final run = await begin();
    await hubChunk(run);
    await settle([c2]);
    final mirrored = (await counter.runs()).single;
    await expectLater(
      counter.removeChunk(mirrored, baseDecimals: 0),
      throwsA(isA<PairedDeviceException>()),
    );
    expect(await count(c2.db, 'invoices', in2025), 8);
    expect(await count(c2.db, 'archive_runs'), 1);
  });

  test(
      'THE MAIN DEVICE IS LOST HALF WAY THROUGH: the counter that takes over '
      'archives the year from what it holds — also once it is a counter '
      'again', () async {
    final figures = await figuresOf(hub());
    final run = await begin();
    expect(await hubChunk(run, limit: 3), 3);
    await settle();
    final aside = await SyncStore(c2.db).readPrefix(ArchiveMirror.stashPrefix);
    expect(aside, isNotEmpty, reason: 'days the old one had added up');

    await HubChange.promote(c2.db, approvedBy: 'Owner');
    expect(
      await SyncStore(c2.db).readPrefix(ArchiveMirror.stashPrefix),
      isEmpty,
    );
    final archive = YearArchiveRepository(c2.db);
    final again = (await archive.pendingRun())!;
    while (await archive.removeChunk(again, baseDecimals: 0, limit: 2) > 0) {}
    expect(await archive.complete(again), isTrue);
    expect(await figuresOf(c2.db), figures);
    expect((await ArchiveMirror(c2.db).run()).removed, 0);
    expect(await figuresOf(c2.db), figures);
    // (What a counter does with a finished run: its days stay.)
    await c2.db.rawUpdate("UPDATE local_state SET role = 'C'");
    await SyncStore(c2.db).write(ArchiveMirror.headKey, null);
    final cursor = await SyncStore(c2.db).readInt(SyncStore.cursor);
    final pushed = await SyncStore(c2.db).readInt(SyncStore.pushed);
    await SyncStore(c2.db).write(ArchiveMirror.headKey, '$cursor:$pushed');
    await ArchiveMirror(c2.db).run();
    await c2.db.rawUpdate("UPDATE local_state SET role = 'S'");
    expect(await figuresOf(c2.db), figures);
  });

  test(
      'HALF DONE, AND EVERYBODY COMPARES (a new epoch): what the archive has '
      'taken so far is not brought back, and not added up a second time '
      '(chaos seed 30357)', () async {
    final figures = await figuresOf(hub());
    final run = await begin();
    // (A voided sale is in no day: it may come back, and goes again.)
    final standing = '$in2025 AND voided_at IS NULL';
    for (final limit in [3, 2]) {
      expect(await hubChunk(run, limit: limit), limit);
      final left = await count(hub(), 'invoices', standing);
      await sim.raiseEpoch();
      await settle();
      expect(await count(hub(), 'invoices', standing), left);
      for (final device in [sim.hub, c2, c3]) {
        expect(await figuresOf(device.db), figures, reason: device.name);
      }
    }
    await hubFinish(run);
    await settle();
    for (final device in [c2, c3]) {
      expect((await ArchiveMirror(device.db).run()).wait, isNull);
    }
    final rows = await archiveRows(sim.hub);
    for (final device in [sim.hub, c2, c3]) {
      expect(await count(device.db, 'invoices', in2025), 0);
      expect(await figuresOf(device.db), figures, reason: device.name);
      expect(await archiveRows(device), rows, reason: device.name);
    }
  });

  for (final heard in [false, true]) {
  for (final followed in [false, true]) {
  test(
      'THE COUNTER THAT TAKES OVER ${heard ? 'HAD NOT FOLLOWED THE YEAR YET' : 'NEVER HEARD THAT THE YEAR WAS FINISHED'}: '
      'another one ${followed ? 'had followed it already' : 'did, and has not '
          'followed it yet'} — both end with the same '
      'days, and no sale comes back (chaos seeds 30357, 30797)', () async {
    final figures = await figuresOf(hub());
    final run = await begin();
    await hubChunk(run, limit: 3);
    await settle();
    await hubFinish(run);
    await settle([c3, if (heard) c2]);
    expect(
      await SyncStore(c3.db).readPrefix(ArchiveMirror.stashPrefix),
      isNotEmpty,
    );
    if (followed) {
      expect((await ArchiveMirror(c3.db).run()).wait, isNull);
      expect(await count(c3.db, 'invoices', in2025), 0);
    }

    final old = sim.hub;
    await HubChange.promote(c2.db, approvedBy: 'Owner');
    sim.hub = c2;
    sim.clients.remove(c2);
    await HubMoves.followOverCode(sim, c3, c2);
    expect(await count(c2.db, 'invoices', in2025), 8);
    expect(await ArchiveMirror(c2.db).hasWork(), heard);
    await settle([c3]);
    // It followed before the two compared their sales.
    expect(await count(c2.db, 'invoices', in2025), 0);
    expect(await ArchiveMirror(c2.db).hasWork(), isFalse);
    if (followed) {
      expect(await count(c3.db, 'invoices', in2025), 0);
      expect(await figuresOf(c3.db), figures);
    }
    // The owner begins the year again: nothing of it is left to archive.
    final facts = await YearArchiveRepository(c2.db)
        .facts(ArchiveYears.from, ArchiveYears.to);
    await expectLater(
      YearArchiveRepository(c2.db).begin(
        from: ArchiveYears.from,
        to: ArchiveYears.to,
        label: '2025',
        fileName: 'again.souqiarchive',
        exported: facts,
      ),
      throwsA(isA<ArchiveRefusedException>()),
    );
    expect(await count(c2.db, 'invoices', in2025), 0);
    expect(await figuresOf(c2.db), figures);
    await settle([c3]);
    expect((await ArchiveMirror(c3.db).run()).wait, isNull);
    await settle([c3]);
    expect(await figuresOf(c3.db), figures);
    expect(await archiveRows(c3), await archiveRows(c2));
    await old.close();
  });
  }
  }

  test(
      'MADE AN ORDINARY COUNTER AND A DISTRIBUTOR\'S PHONE AGAIN, the '
      'connection cut in between: what waits here of a year that is being '
      'archived comes again (chaos seed 30820)', () async {
    final run = await begin();
    expect(await hubChunk(run, limit: 3), 3);
    final no = (await c2.identity()).deviceNo;
    final devices = DeviceRepository(hub());
    await devices.setField(no, field: true);
    await settle([c2]);
    Future<int> waiting() async => (await SyncStore(c2.db)
            .readPrefix(ArchiveMirror.stashPrefix))
        .length;
    final days = await waiting();
    expect(days, await count(hub(), 'archived_days'));
    expect(days, greaterThan(0));
    var forgot = 0;
    for (var cut = 2; cut < 16; cut++) {
      await devices.setField(no, field: false);
      await sim.sync(c2, cutAfter: 4);
      await devices.setField(no, field: true);
      await sim.sync(c2, cutAfter: cut);
      if (await waiting() == 0) forgot++;
      await settle([c2]);
      expect(await waiting(), days, reason: 'cut after $cut');
    }
    expect(forgot, greaterThan(0), reason: 'the case itself');
    await hubFinish(run);
    await settle([c2]);
    expect((await ArchiveMirror(c2.db).run()).wait, isNull);
    expect(await count(c2.db, 'invoices', in2025), 0);
    expect(
      [
        for (final row in await c2.db.query('archived_days', orderBy: 'day_start'))
          '${row['day_start']} ${row['total_base_minor']}',
      ],
      [
        for (final row in await hub().query('archived_days', orderBy: 'day_start'))
          '${row['day_start']} ${row['total_base_minor']}',
      ],
    );
  });

  test(
      'A SALE VOIDED JUST BEFORE THE YEAR IS ARCHIVED, which a counter never '
      'heard of: the day it adds up for it does not go to the counter that '
      'takes over while it is still at work (chaos seed 31901)', () async {
    // The only sale of 1 August is Counter 2's.
    final sale = (await hub().query(
      'invoices',
      where: 'created_at = ?',
      whereArgs: [ms(DateTime(2025, 8, 1, 12))],
    ))
        .single['id']! as int;
    await InvoiceCorrectionRepository(hub(), codeCipher: sim.hub.cipher)
        .voidInvoice(sale, reason: 'late', now: DateTime(2026, 3, 4, 9));
    final run = await begin();
    await hubFinish(run);
    await settle();
    // Counter 3 is done with the year, Counter 2 in the middle of it.
    expect((await ArchiveMirror(c3.db).run()).wait, isNull);
    Future<List<String>> own() async =>
        (await SyncStore(c2.db).readPrefix(ArchiveMirror.ownPrefix))
            .keys
            .toList();
    while ((await own()).isEmpty) {
      expect((await ArchiveMirror(c2.db).step(limit: 1)).removed, 1,
          reason: 'the case itself');
    }
    final rows = await archiveRows(c3);

    final old = sim.hub;
    await HubChange.promote(c3.db, approvedBy: 'Owner');
    sim.hub = c3;
    sim.clients.remove(c3);
    await HubMoves.followOverCode(sim, c2, c3);
    await settle([c2]);
    expect((await archiveRows(c3))['archived_days'], rows['archived_days']);
    expect((await ArchiveMirror(c2.db).run()).wait, isNull);
    await settle([c2]);
    expect(await count(c2.db, 'invoices', in2025), 0);
    expect(await archiveRows(c2), await archiveRows(c3));
    expect(await figuresOf(c2.db), await figuresOf(c3.db));
    await old.close();
  });

  if (stock) {
    test(
        'A SALE FROM A PLACE THE COUNTER THAT TOOK OVER NEVER HEARD OF, in a '
        'shop that has archived a year: the sale waits for the place, and its '
        'lines with it (chaos seed 32058)', () async {
      final run = await begin();
      await hubFinish(run);
      await settle();
      for (final device in [c2, c3]) {
        expect((await ArchiveMirror(device.db).run()).wait, isNull);
      }
      await settle();
      final places = LocationRepository(hub());
      await places.switchOn();
      await settle();
      // Only Counter 2 hears of its van.
      await places.setDeviceLocation(
        (await c2.identity()).deviceNo,
        await places.add(name: 'Van', kind: StockLocation.van),
      );
      await settle([c2]);
      final old = sim.hub;
      await HubChange.promote(c3.db, approvedBy: 'Owner');
      sim.hub = c3;
      sim.clients.remove(c3);
      await HubChange.follow(c2.db, await HubMoves.codeOf(c3));
      // (One line: the whole sale goes in the last piece the counter sends.)
      await shop.sell(c2, {sugar: 2});
      await settle([c2]);
      Future<int> lines(Database db) async => (await db.rawQuery(
            'SELECT COUNT(*) AS n FROM invoice_items WHERE invoice_id = '
            '(SELECT id FROM invoices ORDER BY created_at DESC LIMIT 1)',
          ))
              .single['n']! as int;
      expect(await lines(c2.db), 1);
      expect(await lines(c3.db), 1);
      expect(await notes(c3.db, 'SYNC_DROPPED'), isEmpty);
      await SimStock.expectSameShop(c3, [c2], when: 'the sale is there');
      await old.close();
    });

    for (final (first, field) in const [(false, true), (true, true), (false, false)]) {
    test(
        'A PHONE ADDED WHILE THE YEAR IS HALF ARCHIVED, the main device lost: '
        'the half year leaves it — ${field ? 'it is a distributor\'s in a van' : 'it stays a counter'}, '
        'the new main device ${first ? 'has' : 'has not'} archived the year '
        'itself (chaos seed 31960)',
        () async {
      final run = await begin();
      await settle([c2]);
      expect(await hubChunk(run, limit: 3), 3);
      final phone = await sim.join('Phone');
      expect(await count(phone.db, 'archived_stock'), greaterThan(0),
          reason: 'the case itself');

      // Counter 2 has heard nothing of the half year but its beginning.
      final old = sim.hub;
      await HubChange.promote(c2.db, approvedBy: 'Owner');
      sim.hub = c2;
      sim.clients.remove(c2);
      if (first) {
        final archive = YearArchiveRepository(c2.db);
        final again = (await archive.pendingRun())!;
        while (await archive.removeChunk(again, baseDecimals: 0) > 0) {}
        expect(await archive.complete(again), isTrue);
      }
      final places = LocationRepository(c2.db);
      await places.switchOn();
      final van = await places.add(name: 'Van', kind: StockLocation.van);
      await HubMoves.followOverCode(sim, phone, c2);
      final no = (await phone.identity()).deviceNo;
      if (!field) {
        await settle([phone]);
        expect(await figuresOf(phone.db), await figuresOf(c2.db));
        expect(await archiveRows(phone), await archiveRows(c2));
        await old.close();
        return;
      }
      await places.setDeviceLocation(no, van);
      await DeviceRepository(c2.db).setField(no, field: true);
      await settle([phone]);
      expect((await ArchiveMirror(phone.db).run()).wait, isNull);
      await settle([phone]);
      expect(await count(phone.db, 'archived_stock'), 0,
          reason: 'nothing of the shop\'s stock');
      await FieldSim.expectSame(c2, phone, when: 'a van\'s phone');
      await SimStock.expectLevelsAreSums(phone);
      await old.close();
    });
    }

    test(
        'A DISTRIBUTOR\'S PHONE THAT SOLD FROM THE SHOP GETS A VAN while the '
        'year is being archived: what waits there of the shop\'s stock is not '
        'written any more (chaos seed 30900)', () async {
      final no = (await c2.identity()).deviceNo;
      final run = await begin();
      expect(await hubChunk(run, limit: 3), 3);
      // (The comparison brings what the year came to so far.)
      await DeviceRepository(hub()).setField(no, field: true);
      await settle([c2]);
      expect(
        await SyncStore(c2.db).readPrefix(ArchiveMirror.stockPrefix),
        isNotEmpty,
        reason: 'the shop\'s stock of the year waits',
      );
      final places = LocationRepository(hub());
      await places.switchOn();
      await places.setDeviceLocation(
        no,
        await places.add(name: 'Van', kind: StockLocation.van),
      );
      await settle([c2]);
      await hubFinish(run);
      await settle([c2]);
      expect((await ArchiveMirror(c2.db).run()).wait, isNull);
      await settle([c2]);
      expect(await count(c2.db, 'invoices', in2025), 0);
      expect(await count(hub(), 'archived_stock'), greaterThan(0));
      expect(await count(c2.db, 'archived_stock'), 0,
          reason: 'nothing of the shop\'s stock');
      await FieldSim.expectSame(sim.hub, c2, when: 'the year is done');
    });
  }

  test(
      'THE COUNTER THAT TAKES OVER HAD NOT FOLLOWED THE YEAR and is asked to '
      'archive it again before anybody connects: what waits goes first',
      () async {
    final figures = await figuresOf(hub());
    final run = await begin();
    await hubFinish(run);
    await settle([c2]);
    final old = sim.hub;
    await HubChange.promote(c2.db, approvedBy: 'Owner');
    sim.hub = c2;
    sim.clients.remove(c2);
    expect(await count(c2.db, 'invoices', in2025), 8);
    final facts = await YearArchiveRepository(c2.db)
        .facts(ArchiveYears.from, ArchiveYears.to);
    await expectLater(
      YearArchiveRepository(c2.db).begin(
        from: ArchiveYears.from,
        to: ArchiveYears.to,
        label: '2025',
        fileName: 'again.souqiarchive',
        exported: facts,
      ),
      throwsA(isA<ArchiveRefusedException>()),
    );
    expect(await count(c2.db, 'invoices', in2025), 0);
    expect(await figuresOf(c2.db), figures);
    await old.close();
  });

  test(
      'a backup a counter makes half way holds nothing twice: what it '
      'folded and what it still holds add up', () async {
    final figures = await figuresOf(hub());
    final run = await begin();
    await hubFinish(run);
    await settle([c2]);
    expect((await ArchiveMirror(c2.db).step(limit: 3)).removed, 3);
    // What is put aside for the end is this device's own memory — not in a
    // backup, not in the figures. Without it the database still adds up.
    final aside = await SyncStore(c2.db).readPrefix(ArchiveMirror.stashPrefix);
    expect(aside, isNotEmpty);
    await c2.db.delete('sync_state', where: "key LIKE 'arch:%'");
    expect(await figuresOf(c2.db), figures);
  });

  test(
      'WHO HAS NOT BEEN HEARD OF since the year ended: asked before the '
      'archive', () async {
    final devices = await YearArchiveRepository(hub())
        .devicesBehind(DateTime(2026));
    // Both counters connected today.
    expect(devices, isEmpty);
    // Counter 3 was last seen in December.
    final no = (await c3.identity()).deviceNo;
    await hub().update(
      'sync_peers',
      {'last_seen_at': ms(DateTime(2025, 12, 28, 14))},
      where: 'device_no = ?',
      whereArgs: [no],
    );
    final behind =
        await YearArchiveRepository(hub()).devicesBehind(DateTime(2026));
    expect([for (final device in behind) device.name], ['Counter 3']);
    expect(
      behind.single.lastSeenAt?.millisecondsSinceEpoch,
      DateTime(2025, 12, 28, 14).millisecondsSinceEpoch,
    );
    // A device that said it still has work to send is listed too, whenever
    // it was seen.
    await SyncStore(hub()).write(
      SyncStore.deviceKey((await c2.identity()).deviceNo, SyncStore.devicePending),
      4,
    );
    expect(
      [
        for (final device in await YearArchiveRepository(hub())
            .devicesBehind(DateTime(2026)))
          device.name,
      ],
      ['Counter 2', 'Counter 3'],
    );
  });
}
