import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/average_costs.dart';
import 'package:souqi/data/repositories/order_repository.dart';
import 'package:souqi/data/repositories/purchase_repository.dart';
import 'package:souqi/data/repositories/stock_ledger.dart';
import 'package:souqi/data/repositories/stock_levels.dart';
import 'package:souqi/data/repositories/stock_reports.dart';
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/data/repositories/year_archive_repository.dart';
import 'package:souqi/domain/models/purchase.dart';
import 'package:souqi/domain/models/stock.dart';
import 'package:souqi/domain/models/stock_reports.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// ARCHIVING A YEAR TAKES ITS STOCK MOVEMENTS TOO (app 2.0.7,
/// docs/inventory-design.md §16.4).
///
/// THE LAW: nobody can tell. Two copies of one shop — one archives 2025, the
/// other does not — say the same stock and the same average cost of every
/// product before, half way, after, and whatever happens to them next.
void main() {
  setUpAll(sqfliteFfiInit);

  late Directory root;
  late Database db;
  late Database twin;

  Future<Database> open(String name) async {
    final path = p.join(root.path, name);
    await File('test/fixtures/sync_2_0_6/hub.db').copy(path);
    final db = (await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
      ownConnection: true,
    ))
        .db;
    // (The random steps the fixture was made with left unfinished runs.)
    await db.execute('UPDATE archive_runs SET completed_at = 1 '
        'WHERE completed_at IS NULL');
    return db;
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('souqi-stock-archive-');
    db = await open('a.db');
    twin = await open('b.db');
  });
  tearDown(() async {
    await db.close();
    await twin.close();
    try {
      await root.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle for a moment.
    }
  });

  final from = DateTime(2025);
  final to = DateTime(2026);

  Future<ArchiveRun> begin([Database? on]) async {
    final years = YearArchiveRepository(on ?? db);
    return years.begin(
      from: from,
      to: to,
      label: '2025',
      fileName: '2025.souqiarchive',
      exported: await years.facts(from, to),
    );
  }

  Future<void> finish(ArchiveRun run) async {
    final years = YearArchiveRepository(db);
    while (await years.removeChunk(run, baseDecimals: 0, limit: 1) > 0) {}
    expect(await years.complete(run), isTrue);
  }

  Future<List<Map<String, Object?>>> levels(Database db) => db.query(
        'stock_levels',
        orderBy: 'product_id, location_id',
      );
  Future<List<Map<String, Object?>>> costs(Database db) async {
    await AverageCosts.refresh(db);
    return db.query('stock_costs', orderBy: 'product_id');
  }

  /// Nobody can tell — and the numbers are what their rows add up to.
  Future<void> same(String when) async {
    expect(await levels(db), await levels(twin), reason: 'levels $when');
    expect(await costs(db), await costs(twin), reason: 'averages $when');
    final check = await StockLevels.check(db);
    expect((check.wrong, check.countFixes), (0, 0), reason: when);
    await db.execute('UPDATE stock_costs SET stale = 1');
    expect(await costs(db), await costs(twin), reason: 'replayed $when');
  }

  Future<int> idOf(String name) async => (await db.query('products',
          columns: ['id'], where: 'name = ?', whereArgs: [name]))
      .single['id']! as int;

  Future<int> movements(String where) async => (await db.rawQuery(
        'SELECT COUNT(*) AS n FROM stock_movements WHERE $where',
      ))
          .single['n']! as int;

  final inYear = 'moved_at >= ${from.toUtc().millisecondsSinceEpoch} '
      'AND moved_at < ${to.toUtc().millisecondsSinceEpoch}';
  const ofSales = "type IN ('SALE', 'SALE_VOID', 'RETURN')";

  test('the levels and the averages are what they were before, at every step '
      'and after; what was sold is gone from the ledger, every delivery and '
      'count is still there; the other devices are told once', () async {
    final sales = await movements('$ofSales AND $inYear');
    final others = await movements('NOT ($ofSales)');
    expect(sales, greaterThan(5));
    await same('before');
    final run = await begin();
    expect(run.stockCutMs, 0);
    await same('begun');
    final years = YearArchiveRepository(db);
    var steps = 0;
    var left = sales;
    while (await years.removeChunk(run, baseDecimals: 0, limit: 1) > 0) {
      steps++;
      await same('after $steps invoices');
      final now = await movements('$ofSales AND $inYear');
      expect(now, lessThanOrEqualTo(left));
      left = now;
    }
    expect(steps, greaterThan(3));
    expect(await movements('$ofSales AND $inYear'), 0);
    expect(await movements('NOT ($ofSales)'), others);
    int no(String table) => SyncSchema.tableNo[table]!;
    Future<int> lines(String table) async => (await db.rawQuery(
          'SELECT COUNT(*) AS n FROM change_log WHERE tbl = ${no(table)}',
        ))
            .single['n']! as int;
    expect(await lines('archived_stock'), 0);
    expect(await years.complete(run), isTrue);
    await same('after');
    final kept = await db.query('archived_stock');
    expect(kept, isNotEmpty);
    expect(await lines('archived_stock'), kept.length);
    expect(await lines('stock_movements'),
        await twinLines(twin, no('stock_movements')));
    for (final row in kept) {
      expect(row['uuid'], isNotNull);
      expect(row['row_version'], greaterThan(1));
    }
    final tea = await idOf('Tea');
    final ofTea = kept.where((row) => row['product_id'] == tea).single;
    // 4 + 3 − 1 back − (6 sold and voided).
    expect(ofTea['qty_thousandths'], -6000);
    expect(ofTea['sold_thousandths'], 7000);
    expect((await db.query('archived_costs')), isNotEmpty);
    expect((await db.query('archive_runs', where: 'id = ?', whereArgs: [run.id]))
        .single['stock_cut'], to.toUtc().millisecondsSinceEpoch);
  });

  test('what happens afterwards costs the same as in a shop that archived '
      'nothing: a delivery, one that is voided, a cost set by hand, a count, '
      'a delivery dated between them', () async {
    await finish(await begin());
    final tea = await idOf('Tea');
    final mill = (await db.query('suppliers',
            where: 'name = ?', whereArgs: ['The mill']))
        .single['id']! as int;
    final shop = (await db.query('stock_locations',
            where: "kind = 'SHOP'", orderBy: 'id', limit: 1))
        .single['id']! as int;
    final base = DateTime.now().add(const Duration(hours: 1));

    Future<void> both(Future<void> Function(Database db) what) async {
      await what(db);
      await what(twin);
    }

    Future<int> buy(Database db, int price, DateTime at) =>
        PurchaseRepository(db).receive(PurchaseDraft(
          supplierId: mill,
          currencyCode: 'SYP',
          purchasedAt: at,
          lines: [
            PurchaseLine(
              productId: tea,
              name: 'Tea',
              unitName: 'kg',
              baseUnitName: 'kg',
              qtyThousandths: 7000,
              priceMinor: price,
            ),
          ],
        ));

    Future<void> alike(String when) async {
      List<Object?> of(List<Map<String, Object?>> rows) => [
            for (final row in rows)
              if (row['product_id'] == tea)
                {...row}..remove('counted_at')..remove('last_sale_at'),
          ];
      expect(of(await levels(db)), of(await levels(twin)), reason: when);
      expect(of(await costs(db)), of(await costs(twin)), reason: when);
      expect((await StockLevels.check(db)).wrong, 0, reason: when);
    }

    final ids = <Database, int>{};
    await both((db) async => ids[db] = await buy(db, 1100, base));
    await alike('a delivery');
    await both((db) async =>
        buy(db, 900, DateTime(2026, 1, 15)));
    await alike('one dated back, after the archived year');
    await both((db) => PurchaseRepository(db)
        .voidPurchase(ids[db]!, reason: 'not ours'));
    await alike('the first one voided');
    await both((db) async {
      await StockLedger.setCost(db,
          productId: tea, costE6: 650 * 1000000, currencyCode: 'SYP');
    });
    await alike('a cost by hand');
    await both((db) async {
      final ledger = (await StockLedger.open(db))!;
      await ledger.count(
          productId: tea,
          locationId: shop,
          countedThousandths: 3000,
          at: base.add(const Duration(minutes: 5)));
      await ledger.settleAsMain({StockKey(tea, shop)});
    });
    await alike('a count');
    // The stock on a day after the cut.
    for (final day in [DateTime(2026, 1, 1), DateTime(2026, 6, 1)]) {
      final a = (await StockLedger.open(db))!;
      final b = (await StockLedger.open(twin))!;
      expect(await a.stockAt(tea, shop, day), await b.stockAt(tea, shop, day),
          reason: '$day');
      final since = await AverageCosts.since(db);
      expect(await AverageCosts.at(db, [tea], day, since: since),
          await AverageCosts.at(twin, [tea], day, since: since),
          reason: '$day');
    }
  });

  test('the reports: a day after the year reads the same, a day in it says '
      'that its sales were archived; the history keeps no running number '
      'there; "What to order" looks at the days since', () async {
    await db.execute("UPDATE settings SET value = '1' "
        "WHERE key = 'inventory_since'");
    await twin.execute("UPDATE settings SET value = '1' "
        "WHERE key = 'inventory_since'");
    await finish(await begin());
    List<Object?> lines(PastStock stock) => [
          for (final line in [...stock.lines, ...stock.belowZero])
            (line.name, line.qtyThousandths, line.valueBaseMinor),
        ];
    for (final day in [
      DateTime(2025, 12, 31),
      DateTime(2026, 1, 1),
      DateTime.now(),
    ]) {
      final mine = await StockReports(db).onDay(day);
      expect(mine.archivedUntil, isNull);
      expect(lines(mine), lines(await StockReports(twin).onDay(day)),
          reason: '$day');
    }
    final inside = await StockReports(db).onDay(DateTime(2025, 12, 30));
    expect(inside.archivedUntil!.toLocal(), to);
    expect(inside.lines, isEmpty);

    final tea = await idOf('Tea');
    final shop = (await db.query('stock_locations',
            where: "kind = 'SHOP'", orderBy: 'id', limit: 1))
        .single['id']! as int;
    for (final line in await StockRepository(db)
        .history(productId: tea, locationId: shop, limit: 1000)) {
      expect(line.runningThousandths == null, line.movedAt.isBefore(to.toUtc()),
          reason: '${line.type} ${line.movedAt}');
    }

    final at = DateTime(2026, 1, 11);
    for (final (shopOf, days) in [(db, 10), (twin, 30)]) {
      final line = (await OrderRepository(shopOf)
              .suggestions(only: {tea}, now: at))
          .single;
      expect(line.salesDays + line.daysOut, lessThanOrEqualTo(days));
    }
  });

  test('a delivery of the archived year that arrives after the archive '
      'changes the average as of its end; one voided later is taken off',
      () async {
    await finish(await begin());
    final tea = await idOf('Tea');
    final before = await AverageCosts.of(db, tea);
    final mill = (await db.query('suppliers',
            where: 'name = ?', whereArgs: ['The mill']))
        .single['id']! as int;
    // (The averages were kept a while ago.)
    await db.execute('UPDATE archived_costs SET made_at = made_at - 1000');
    final late = await PurchaseRepository(db).receive(PurchaseDraft(
      supplierId: mill,
      currencyCode: 'SYP',
      purchasedAt: DateTime(2025, 11, 1),
      lines: [
        PurchaseLine(
          productId: tea,
          name: 'Tea',
          unitName: 'kg',
          baseUnitName: 'kg',
          qtyThousandths: 50000,
          priceMinor: 5000,
        ),
      ],
    ));
    final after = await AverageCosts.of(db, tea);
    expect(after.averageE6, greaterThan(before.averageE6!));
    await PurchaseRepository(db).voidPurchase(late, reason: 'not ours');
    expect(await AverageCosts.of(db, tea), before);
    expect((await StockLevels.check(db)).wrong, 0);
  });

  test('killed while the averages are kept: it starts again and nothing has '
      'gone before they are all there', () async {
    final run = await begin();
    final years = YearArchiveRepository(db);
    // A half-written step of an app that was killed.
    final tea = await idOf('Tea');
    await db.insert('archived_costs', {
      'archive_id': run.id,
      'product_id': tea,
      'average_e6': 1,
      'cost_currency_code': 'SYP',
      'made_at': 1,
    });
    await same('half kept');
    await years.removeChunk(run, baseDecimals: 0, limit: 1);
    expect((await db.query('archived_costs',
            where: 'product_id = ?', whereArgs: [tea]))
        .single['average_e6'], isNot(1));
    await same('one removed');
    await finish(run);
    await same('after');
  });

  test('a run an older version had begun leaves the movements where they are',
      () async {
    final run = await begin();
    await db.update('archive_runs', {'stock_cut': null},
        where: 'id = ?', whereArgs: [run.id]);
    final before = await movements('1');
    await finish(run);
    expect(await movements('1'), before);
    expect(await db.query('archived_stock'), isEmpty);
    await same('after');
  });

  test('an earlier year archived after a later one: the averages still start '
      'at the later end', () async {
    await finish(await begin());
    final years = YearArchiveRepository(db);
    final older = await years.begin(
      from: DateTime(2020),
      to: DateTime(2025),
      label: 'older',
      fileName: 'older',
      exported: await years.facts(DateTime(2020), DateTime(2025)),
    ).then<ArchiveRun?>((run) => run, onError: (Object _) => null);
    // (The fixture may hold nothing that old: then there is nothing to do.)
    if (older != null) await finish(older);
    await same('after');
  });

  test('a stocktake begun in the year is finished first', () async {
    final shop = (await db.query('stock_locations',
            where: "kind = 'SHOP'", orderBy: 'id', limit: 1))
        .single['id']! as int;
    await db.insert('stocktakes', {
      'location_id': shop,
      'opened_at': DateTime(2025, 12, 30).toUtc().millisecondsSinceEpoch,
    });
    final years = YearArchiveRepository(db);
    expect(await years.refusalOf(from, to), ArchiveRefusal.stocktakeOpen);
    await expectLater(
      begin(),
      throwsA(isA<ArchiveRefusedException>()
          .having((e) => e.reason, 'reason', ArchiveRefusal.stocktakeOpen)),
    );
    expect(await db.query('archive_runs', where: "label = '2025'"), isEmpty);
  });

  test('a movement type an archive takes is one of a sale', () {
    expect(StockMovementType.sale.db, 'SALE');
    expect(StockMovementType.saleVoid.db, 'SALE_VOID');
    expect(StockMovementType.customerReturn.db, 'RETURN');
  });
}

Future<int> twinLines(Database twin, int table) async => (await twin.rawQuery(
      'SELECT COUNT(*) AS n FROM change_log WHERE tbl = $table',
    ))
        .single['n']! as int;
