import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/core/utils/shop_clock.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/invoice_correction_repository.dart';
import 'package:souqi/data/repositories/invoice_repository.dart';
import 'package:souqi/data/repositories/location_repository.dart';
import 'package:souqi/data/repositories/purchase_switch.dart';
import 'package:souqi/data/repositories/stock_ledger.dart';
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/data/repositories/transfer_repository.dart';
import 'package:souqi/data/repositories/van_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/currency.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/domain/models/stock.dart';
import 'package:souqi/domain/models/transfer.dart';
import 'package:souqi/domain/models/van.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// VANS (app 2.0.7, docs/inventory-design.md §16): what a load starts from,
/// what a van sold and earned, and the end of its day written in one go.
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase appDb;
  late Database db;
  late int unit;
  late int sugar;
  late int tea;
  late int oil;
  late int shop;
  late int van;
  late StockRepository stock;
  late LocationRepository places;
  late TransferRepository transfers;
  late VanRepository vans;

  final today = DateTime(2026, 5, 20);
  DateTime at(int hour, {int day = 0}) =>
      DateTime(today.year, today.month, today.day + day, hour);

  void now(DateTime moment) => ShopClock.apply(
        moment.difference(DateTime.now()).inMilliseconds,
      );

  setUp(() async {
    now(at(6, day: -2));
    appDb = await openTestDb();
    db = appDb.db;
    unit = await insertUnit(db);
    sugar = await insertProduct(db, name: 'Sugar', unitId: unit);
    tea = await insertProduct(db, name: 'Tea', unitId: unit);
    oil = await insertProduct(db, name: 'Oil', unitId: unit);
    stock = StockRepository(db);
    await stock.switchOn();
    await PurchaseSwitch(db).on();
    shop = (await stock.here())!.id;
    places = LocationRepository(db);
    await places.switchOn();
    van = await places.add(name: 'Van 1', kind: StockLocation.van);
    transfers = TransferRepository(db);
    vans = VanRepository(db);
    for (final product in [sugar, tea, oil]) {
      await stock.count(
        productId: product,
        locationId: shop,
        countedThousandths: 100000,
      );
      await StockLedger.setCost(db,
          productId: product,
          costE6: 600 * 1000000,
          currencyCode: 'SYP',
          at: at(7, day: -2));
    }
    await stock.restIsZero(locationId: van);
  });
  tearDown(() async {
    ShopClock.reset();
    await appDb.close();
  });

  Future<int> level(int product, int place) async {
    final rows = await db.query(
      'stock_levels',
      columns: ['qty_thousandths'],
      where: 'product_id = ? AND location_id = ?',
      whereArgs: [product, place],
    );
    return rows.isEmpty ? 0 : (rows.first['qty_thousandths']! as int) ~/ 1000;
  }

  Future<int> load(Map<int, int> goods) async {
    final id = await transfers.send(
      fromId: shop,
      toId: van,
      lines: [
        for (final MapEntry(key: product, value: qty) in goods.entries)
          TransferDraftLine(
            productId: product,
            productName: 'P$product',
            qtyThousandths: qty * 1000,
            baseQtyThousandths: qty * 1000,
          ),
      ],
    );
    await transfers.receive(id, {
      for (final line in (await transfers.transfer(id))!.lines)
        line.id: line.baseQtyThousandths,
    });
    return id;
  }

  Future<Invoice> sell(int product, int qty, DateTime when) {
    now(when);
    return InvoiceRepository(db).save(
      Invoice.fromCart(
        cart: const Cart().add(CartLine(
          productId: product,
          name: 'P$product',
          kind: ProductKind.goods,
          unitPriceMinor: 1000,
          priceCurrencyCode: 'SYP',
          qtyThousandths: qty * 1000,
        )),
        ctx: _ctx(),
        createdAt: when,
      ),
      takeFrom: van,
    );
  }

  Future<List<VanDayLine>> day() =>
      vans.day(van, from: today, to: at(0, day: 1));

  VanCount said(
    VanDayLine line, {
    int back = 0,
    int damaged = 0,
    int stays = 0,
  }) =>
      VanCount(
        productId: line.productId,
        name: line.name,
        expectedThousandths: line.expectedThousandths,
        backThousandths: back * 1000,
        damagedThousandths: damaged * 1000,
        staysThousandths: stays * 1000,
      );

  test('no van in the shop: nothing', () async {
    await places.setActive(van, false);
    expect(await vans.any(), isFalse);
    expect(await vans.vans(), isEmpty);
  });

  test('a van, its phone, what waits at either end, what it holds', () async {
    expect(await vans.any(), isTrue);
    var one = (await vans.vans()).single;
    expect((one.deviceNo, one.products), (null, 0));
    expect(one.onTheWay, isEmpty);

    await db.insert('devices', {
      'device_no': 3,
      'install_id': 'x',
      'paired_at': 1,
      'name': 'Phone of the van',
    });
    await db.insert('sync_peers', {
      'device_no': 3,
      'public_key': Uint8List(32),
      'last_seen_at': at(9).millisecondsSinceEpoch,
    });
    await places.setDeviceLocation(3, van);
    final id = await transfers.send(fromId: shop, toId: van, lines: [
      TransferDraftLine(
        productId: sugar,
        productName: 'Sugar',
        qtyThousandths: 5000,
        baseQtyThousandths: 5000,
      ),
    ]);
    one = (await vans.vans()).single;
    expect((one.deviceNo, one.deviceName), (3, 'Phone of the van'));
    expect(one.lastContactAt!.isAtSameMomentAs(at(9)), isTrue);
    expect(one.onTheWay, [id]);
    expect(one.products, 0);

    await transfers.receive(id, {
      for (final line in (await transfers.transfer(id))!.lines) line.id: 5000,
    });
    one = (await vans.vans()).single;
    expect(one.onTheWay, isEmpty);
    expect(one.products, 1);
  });

  test('a load starts from what the van sold — voided sales and returns '
      'taken off, the shop\'s own sales not in it — or from its last load',
      () async {
    await load({sugar: 40, tea: 20});
    await sell(sugar, 7, at(10, day: -1));
    final wrong = await sell(tea, 5, at(11, day: -1));
    await InvoiceCorrectionRepository(db).voidInvoice(wrong.id!, reason: 'x');
    final yesterday = await vans.lastSaleBefore(van, today);
    expect(yesterday!.isAtSameMomentAs(at(10, day: -1)), isTrue);
    final sold = await vans.soldGoods(van, from: at(0, day: -1), to: today);
    expect([for (final g in sold) (g.productId, g.qtyThousandths)],
        [(sugar, 7000)]);
    expect(sold.single.unitId, unit);

    final last = await vans.lastLoad(van);
    expect({for (final g in last) g.productId: g.qtyThousandths},
        {sugar: 40000, tea: 20000});
    // Called back: not a load.
    final back = await transfers.send(fromId: shop, toId: van, lines: [
      TransferDraftLine(
        productId: oil,
        productName: 'Oil',
        qtyThousandths: 1000,
        baseQtyThousandths: 1000,
      ),
    ]);
    await transfers.cancel(back);
    expect(await vans.lastLoad(van), hasLength(2));
  });

  test('the day: loaded, sold, left — and its end in one go: damaged written '
      'off, missing counted, the rest sent back for the shop to count',
      () async {
    now(at(7));
    await load({sugar: 30, tea: 10, oil: 4});
    await sell(sugar, 12, at(10));
    now(at(18));
    var lines = {for (final line in await day()) line.productId: line};
    expect(lines.keys, unorderedEquals([sugar, tea, oil]));
    expect(
      (
        lines[sugar]!.loadedThousandths,
        lines[sugar]!.soldThousandths,
        lines[sugar]!.expectedThousandths,
        lines[sugar]!.isCounted,
      ),
      (30000, 12000, 18000, true),
    );

    // Sugar: 15 back, 1 damaged, 2 missing. Tea stays. Oil goes back.
    final id = await vans.endDay(
      vanId: van,
      shopId: shop,
      counts: [
        said(lines[sugar]!, back: 15, damaged: 1),
        said(lines[tea]!, stays: 10),
        said(lines[oil]!, back: 4),
      ],
      note: 'road',
    );
    expect(await level(sugar, van), 0);
    expect(await level(tea, van), 10);
    expect(await level(oil, van), 0);
    expect(await level(sugar, shop), 70, reason: 'not before it is received');
    final sent = (await transfers.transfer(id!))!;
    expect(sent.needsReceipt, isTrue, reason: 'the shop counts what comes');
    expect({for (final l in sent.lines) l.productId: l.baseQtyThousandths},
        {sugar: 15000, oil: 4000});
    expect((await vans.vans()).single.comingBack, [id]);
    final moves = await db.query(
      'stock_movements',
      where: "location_id = ? AND product_id = ? AND type IN "
          "('WRITE_OFF', 'COUNT', 'TRANSFER_OUT')",
      whereArgs: [van, sugar],
      orderBy: 'moved_at',
    );
    expect([
      for (final m in moves.skip(moves.length - 3))
        (m['type'], m['qty_thousandths']),
    ], [
      ('WRITE_OFF', -1000),
      ('COUNT', -2000),
      ('TRANSFER_OUT', -15000),
    ]);
    // Tea is as it should be: nothing was written about it.
    expect(
      await db.query('stock_movements',
          where: "location_id = ? AND product_id = ? AND type = 'COUNT' "
              'AND moved_at >= ?',
          whereArgs: [van, tea, at(18).millisecondsSinceEpoch]),
      isEmpty,
    );
    final said_ = (await db.query('audit_log',
            where: 'action = ?', whereArgs: ['VAN_DAY_END']))
        .single;
    expect('${said_['details']}', contains('"back":2'));
    expect('${said_['details']}', contains('"damaged":1'));
    expect('${said_['details']}', contains('"missing":1'));

    // The shop finds 14 of the 15.
    await transfers.receive(id, {
      for (final l in sent.lines)
        l.id: l.productId == sugar ? 14000 : l.baseQtyThousandths,
    });
    expect(await level(sugar, shop), 84);
    expect(await level(oil, shop), 100);

    // What the van sold and earned, and what was lost there (3 × 600).
    final figures = await vans.figures(
      van,
      from: today,
      to: at(0, day: 1),
      withProfit: true,
    );
    expect((figures.invoiceCount, figures.salesBaseMinor), (1, 12000));
    expect((figures.damagedLines, figures.missingLines), (1, 1));
    expect(figures.profit!.grossProfitBaseMinor, 12000 - 12 * 600);
    expect(figures.lossBaseMinor, 1800);
    expect(figures.netBaseMinor, 4800 - 1800);
    final blind = await vans.figures(
      van,
      from: today,
      to: at(0, day: 1),
      withProfit: false,
    );
    expect((blind.profit, blind.lossBaseMinor, blind.netBaseMinor),
        (null, null, null));
  });

  test('everything stays, all as it should be: no movement, no transfer; '
      'more than the books say is an extra', () async {
    now(at(7));
    await load({sugar: 3});
    now(at(18));
    final before = (await db.query('stock_movements')).length;
    final line = (await day()).single;
    expect(
      await vans.endDay(
        vanId: van,
        shopId: shop,
        counts: [said(line, stays: 3)],
      ),
      isNull,
    );
    expect((await db.query('stock_movements')).length, before);

    now(at(19));
    await vans.endDay(vanId: van, shopId: shop, counts: [said(line, back: 5)]);
    expect(await level(sugar, van), 0);
    expect(await onTheWay(db), 5);
  });

  test('a sale between reading the page and ending the day is not lost',
      () async {
    now(at(7));
    await load({sugar: 10});
    final line = (await day()).single;
    await sell(sugar, 4, at(17));
    now(at(18));
    // Counted while the page said 10: 9 there, so 1 missing.
    await vans.endDay(vanId: van, shopId: shop, counts: [said(line, stays: 9)]);
    expect(await level(sugar, van), 5);
  });

  test('a product made after the van was empty starts at none there',
      () async {
    final late = await insertProduct(db, name: 'New', unitId: unit);
    await stock.count(
      productId: late,
      locationId: shop,
      countedThousandths: 50000,
    );
    now(at(7));
    await load({late: 6});
    final found = (await stock.stockOf([late], locationId: van))[late]!;
    expect((found.isCounted, found.qtyThousandths), (true, 6000));
  });
}

Future<int> onTheWay(Database db) async {
  final rows = await db.rawQuery(
    'SELECT COALESCE(SUM(l.qty_thousandths), 0) AS n FROM stock_levels l '
    'JOIN stock_locations p ON p.id = l.location_id '
    "WHERE p.kind = 'TRANSIT'",
  );
  return (rows.single['n']! as int) ~/ 1000;
}

CurrencyContext _ctx() => CurrencyContext.of(
      [
        Currency(
          code: 'SYP',
          nameAr: 'SYP',
          nameEn: 'SYP',
          decimalPlaces: 0,
          rate: RateFraction.one,
          rateUpdatedAt: DateTime.utc(2026, 1, 1),
        ),
      ],
      baseCode: 'SYP',
    );
