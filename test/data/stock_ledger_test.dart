import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/stock_ledger.dart';
import 'package:souqi/data/repositories/stock_levels.dart';
import 'package:souqi/domain/models/stock.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';
import 'stock_rows.dart';

/// THE STOCK LEDGER (app 2.0.0, docs/inventory-design.md §2, §5.3, §6.2, §7):
/// what a sale, a void, a return, a count and a write-off move, the rule of a
/// count, the calculated ids, and the numbers that are added up.
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase appDb;
  late Database db;
  late int shop;
  late int unit;
  late int sugar;

  /// Inventory on since this moment; every sale below is later.
  final since = DateTime.utc(2026, 12, 1, 8);
  DateTime at(int minutes) => since.add(Duration(minutes: minutes));
  int ms(DateTime time) => time.toUtc().millisecondsSinceEpoch;

  Future<void> switchOn(DateTime when) async {
    final settings = SettingsRepository(db);
    await settings.setString(SettingsKeys.inventoryEnabled, '1');
    await settings.setString(SettingsKeys.inventorySince, '${ms(when)}');
  }

  setUp(() async {
    appDb = await openTestDb();
    db = appDb.db;
    shop = await insertLocation(db);
    unit = await insertUnit(db);
    sugar = await insertProduct(db, name: 'Sugar', unitId: unit);
    await switchOn(since);
  });
  tearDown(() => appDb.close());

  var number = 100;

  /// A sale as the database holds it; its id.
  Future<int> sale(
    List<(int, int)> lines, {
    required DateTime when,
    int? base,
    int? cost,
  }) async {
    final id = await insertInvoice(db, invoiceNo: ++number, createdAt: when);
    for (final (index, (product, qty)) in lines.indexed) {
      final line = await insertInvoiceItem(db,
          invoiceId: id,
          productId: product,
          qtyThousandths: qty,
          sortOrder: index);
      await db.update(
        'invoice_items',
        {'base_qty_thousandths': base, 'cost_base_minor': cost},
        where: 'id = ?',
        whereArgs: [line],
      );
    }
    return id;
  }

  Future<StockLedger> ledger() async => (await StockLedger.open(db))!;

  Future<int> stock([int? product, int? location]) async {
    final rows = await db.query('stock_levels',
        where: 'product_id = ? AND location_id = ?',
        whereArgs: [product ?? sugar, location ?? shop]);
    return rows.isEmpty ? 0 : rows.single['qty_thousandths']! as int;
  }

  Future<List<Map<String, Object?>>> movements([String? type]) => db.query(
        'stock_movements',
        where: type == null ? null : 'type = ?',
        whereArgs: type == null ? null : [type],
        orderBy: 'id',
      );

  Future<int> count(int qty, {required DateTime when, int? product}) async =>
      (await ledger()).count(
        productId: product ?? sugar,
        locationId: shop,
        countedThousandths: qty,
        at: when,
      );

  group('the switch', () {
    test('off: no ledger — nothing can be written; on: since when', () async {
      await SettingsRepository(db).setString(SettingsKeys.inventoryEnabled, '0');
      expect(await StockLedger.open(db), isNull);
      expect(await StockLedger.switchedOnAt(db), isNull);
      await switchOn(since);
      expect((await ledger()).sinceMs, ms(since));
    });

    test('a device without a place of its own sells from the shop', () async {
      final ware = await insertLocation(db, name: 'W', kind: 'WAREHOUSE');
      expect(await (await ledger()).sellsFrom(), shop);
      await db.insert('devices', {
        'device_no': 3,
        'install_id': 'x',
        'paired_at': 1,
        'location_id': ware,
      });
      // One place (app 2.0.2): the shop, whatever a device was once given.
      expect(await (await ledger()).sellsFrom(deviceNo: 3), shop);
      await SettingsRepository(db)
          .setString(SettingsKeys.multiLocationEnabled, '1');
      expect(await (await ledger()).sellsFrom(deviceNo: 3), ware);
      expect(await (await ledger()).sellsFrom(deviceNo: 4), shop);
      // A place switched off: the shop again.
      await db.update('stock_locations', {'is_active': 0},
          where: 'id = ?', whereArgs: [ware]);
      expect(await (await ledger()).sellsFrom(deviceNo: 3), shop);
    });
  });

  group('a sale', () {
    test('every goods line moves its goods once, with the date of the sale, '
        'the base quantity, the unit and what it cost', () async {
      final tea = await insertProduct(db, name: 'Tea', unitId: unit);
      final id = await sale([(sugar, 2000), (tea, 1000)],
          when: at(10), base: 24000, cost: 700);
      await (await ledger()).sold(id, locationId: shop);
      final rows = await movements();
      expect([for (final r in rows) r['type']], ['SALE', 'SALE']);
      expect(rows.first['qty_thousandths'], -24000);
      expect(rows.first['moved_at'], ms(at(10)));
      expect(rows.first['value_base_minor'], -700);
      expect(rows.first['invoice_id'], id);
      expect(rows.first['doc_no'], '$number');
      expect(await stock(), -24000);
      // The same sale again: the ids are calculated, nothing is written.
      expect(await (await ledger()).sold(id, locationId: shop), isEmpty);
      expect(await movements(), rows);
    });

    test('a service, a card from code stock and a typed line move nothing; '
        'a service that says so does, goods that say no do not', () async {
      final service =
          await insertProduct(db, name: 'Service', kind: 'SERVICE');
      final card = await insertProduct(db,
          name: 'Card', kind: 'SERVICE', soldFromCodeStock: 1);
      final counted = await insertProduct(db, name: 'Plain card', kind: 'SERVICE');
      final never = await insertProduct(db, name: 'Bags');
      await db.update('products', {'track_stock': 1},
          where: 'id IN (?, ?)', whereArgs: [counted, card]);
      await db.update('products', {'track_stock': 0},
          where: 'id = ?', whereArgs: [never]);
      final id = await sale(
        [(service, 1000), (card, 1000), (counted, 1000), (never, 1000)],
        when: at(1),
      );
      await insertInvoiceItem(db, invoiceId: id, name: 'Typed');
      await (await ledger()).sold(id, locationId: shop);
      expect([for (final r in await movements()) r['product_id']], [counted]);
    });

    test('a line with a place of its own leaves from there (Q10)', () async {
      final ware = await insertLocation(db, name: 'W', kind: 'WAREHOUSE');
      final tea = await insertProduct(db, name: 'Tea');
      final id = await sale([(sugar, 1000), (tea, 1000)], when: at(1));
      await db.update('invoice_items', {'location_id': ware},
          where: 'product_id = ?', whereArgs: [tea]);
      await (await ledger()).sold(id, locationId: shop);
      expect(await stock(sugar), -1000);
      expect(await stock(tea), 0);
      expect(await stock(tea, ware), -1000);
    });

    test('voided: every movement gets its opposite, dated like the sale, '
        'once', () async {
      final id = await sale([(sugar, 3000)], when: at(5), cost: 90);
      await (await ledger()).sold(id, locationId: shop);
      await (await ledger()).voided(id);
      await (await ledger()).voided(id);
      final rows = await movements('SALE_VOID');
      expect(rows, hasLength(1));
      expect(rows.single['qty_thousandths'], 3000);
      expect(rows.single['moved_at'], ms(at(5)));
      expect(rows.single['value_base_minor'], 90);
      expect(await stock(), 0);
    });

    test('returned: today, to where it was sold from; "damaged" goes into '
        'the bin as well, so the loss is seen', () async {
      final tea = await insertProduct(db, name: 'Tea');
      final id = await sale([(sugar, 5000), (tea, 5000)], when: at(5));
      await (await ledger()).sold(id, locationId: shop);
      final items = await db.query('invoice_items', orderBy: 'id');
      final paper = await db.insert('invoice_returns', {
        'return_no': 9,
        'invoice_id': id,
        'invoice_no': number,
        'created_at': ms(at(60)),
        'currency_code': 'SYP',
        'base_currency_code': 'SYP',
        'rate_num': 1,
        'rate_den': 1,
        'refund_minor': 1,
        'refund_base_minor': 1,
        'refund_method': 'CASH',
        'cash_minor': 1,
      });
      for (final item in items) {
        await db.insert('invoice_return_items', {
          'return_id': paper,
          'invoice_item_id': item['id'],
          'product_id': item['product_id'],
          'product_name': 'x',
          'product_name_norm': 'x',
          'kind': 'GOODS',
          'qty_thousandths': 2000,
          'cost_base_minor': 40,
          'gross_minor': 1,
          'refund_minor': 1,
        });
      }
      final damaged = {items.last['id']! as int};
      await (await ledger()).returned(paper, damaged: damaged);
      await (await ledger()).returned(paper, damaged: damaged);
      expect(await stock(sugar), -3000);
      expect(await stock(tea), -5000);
      final back = await movements('RETURN');
      expect([for (final r in back) r['moved_at']], [ms(at(60)), ms(at(60))]);
      final bin = (await movements('WRITE_OFF')).single;
      expect(bin['reason'], 'DAMAGED');
      expect(bin['qty_thousandths'], -2000);
      expect(bin['value_base_minor'], -40);
      expect(
        [
          for (final r in await db.query('invoice_return_items'))
            r['location_id'],
        ],
        [shop, shop],
      );
    });
  });

  group('a count', () {
    test('the first one is the opening stock, the next a count: the number '
        'is what was counted, the movement what it differs by', () async {
      final id = await sale([(sugar, 3000)], when: at(1));
      await (await ledger()).sold(id, locationId: shop);
      await count(40000, when: at(2));
      expect(await stock(), 40000);
      await count(37000, when: at(3));
      expect(await stock(), 37000);
      final rows = await movements();
      expect([for (final r in rows) r['type']], ['SALE', 'OPENING', 'COUNT']);
      expect([for (final r in rows) r['qty_thousandths']],
          [-3000, 43000, -3000]);
      expect(rows.last['counted_thousandths'], 37000);
      final level = (await db.query('stock_levels')).single;
      expect(level['counted_at'], ms(at(3)));
      expect(level['last_sale_at'], ms(at(1)));
    });

    test('switched off and on again: not counted until it is counted again, '
        'and that count is an opening stock', () async {
      await count(5000, when: at(1));
      await switchOn(at(100));
      await count(7000, when: at(101));
      expect((await movements()).map((r) => r['type']), ['OPENING', 'OPENING']);
      expect(await stock(), 7000);
    });

    test('THE EXAMPLE OF THE DESIGN (§6.1): a sale from before the count '
        'arrives after it — 35, not 32; once, however often it is checked',
        () async {
      final l = await ledger();
      await count(40000, when: at(0));
      // 11:00 the shelf is counted: 37 (the books said 40).
      await count(37000, when: at(120));
      // 13:00 counter 2's two sales arrive: 3 from 10:00, 2 from 12:00.
      final early = await sale([(sugar, 3000)], when: at(60));
      final late = await sale([(sugar, 2000)], when: at(180));
      await l.sold(early, locationId: shop);
      await l.sold(late, locationId: shop);
      expect(await stock(), 32000, reason: 'plain adding up');
      final key = {StockKey(sugar, shop)};
      expect(await l.settle(key), key);
      expect(await stock(), 35000);
      expect(await l.settle(key), isEmpty);
      final fix = (await movements('COUNT_FIX')).single;
      expect(fix['moved_at'], ms(at(120)));
      expect(fix['qty_thousandths'], 3000);
      // The early sale never happened: 37 were on the shelf at 11:00 all
      // the same.
      await l.voided(early);
      await l.settle(key);
      expect(await stock(), 35000);
      // …and the late one neither: two more than there would be.
      await l.voided(late);
      await l.settle(key);
      expect(await stock(), 37000);
    });

    test('the count of a later hour wins over one that arrives after it',
        () async {
      final l = await ledger();
      await count(10000, when: at(60));
      await insertMovement(db,
          productId: sugar,
          locationId: shop,
          type: 'COUNT',
          qty: 8000,
          counted: 8000,
          at: ms(at(30)));
      await l.settle({StockKey(sugar, shop)});
      expect(await stock(), 10000);
    });

    test('a counter corrects nothing itself; the main device does', () async {
      await db.update('local_state', {'role': 'C'});
      final l = await ledger();
      await count(10000, when: at(60));
      final id = await sale([(sugar, 1000)], when: at(30));
      await l.sold(id, locationId: shop);
      await l.settleAsMain({StockKey(sugar, shop)});
      expect(await movements('COUNT_FIX'), isEmpty);
      await db.update('local_state', {'role': 'H'});
      await l.settleAsMain({StockKey(sugar, shop)});
      expect(await stock(), 10000);
    });
  });

  group('a write-off', () {
    test('takes the goods away, says why and what they were worth; '
        'cancelled once, dated like it', () async {
      await db.update('products', {'cost_minor': 50, 'cost_currency_code': 'SYP'},
          where: 'id = ?', whereArgs: [sugar]);
      final l = await ledger();
      await count(10000, when: at(1));
      final id = await l.writeOff(
        productId: sugar,
        locationId: shop,
        qtyThousandths: 2500,
        reason: WriteOffReason.expired,
        note: ' behind the fridge ',
        at: at(2),
      );
      expect(await stock(), 7500);
      final row = (await movements('WRITE_OFF')).single;
      expect(row['reason'], 'EXPIRED');
      expect(row['value_base_minor'], -125);
      expect(row['note'], 'behind the fridge');
      // Counted since: 7. Cancelling it does not make it 9.5.
      await count(7000, when: at(3));
      expect(await l.cancelWriteOff(id), isTrue);
      expect(await stock(), 7000);
      expect(await l.cancelWriteOff(id), isFalse);
      final back = (await movements('REVERSAL')).single;
      expect(back['reverses_id'], id);
      expect(back['moved_at'], ms(at(2)));
    });

    test('nothing, or a movement that is no write-off: refused', () async {
      final l = await ledger();
      expect(
        () => l.writeOff(
          productId: sugar,
          locationId: shop,
          qtyThousandths: 0,
          reason: WriteOffReason.other,
        ),
        throwsArgumentError,
      );
      final counted = await count(1000, when: at(1));
      expect(await l.cancelWriteOff(counted), isFalse);
    });
  });

  group('two products become one', () {
    test('both counted: the stock of both', () async {
      final twin = await insertProduct(db, name: 'Sugar 2');
      await count(10000, when: at(1));
      await count(4000, when: at(2), product: twin);
      await (await ledger()).merged(fromId: twin, toId: sugar);
      expect(await stock(sugar), 14000);
      expect(await stock(twin), 0);
    });

    test('only the kept one counted: what the other moved since that count',
        () async {
      final twin = await insertProduct(db, name: 'Sugar 2');
      final l = await ledger();
      final before = await sale([(twin, 1000)], when: at(1));
      await l.sold(before, locationId: shop);
      await count(10000, when: at(2));
      final after = await sale([(twin, 2000)], when: at(3));
      await l.sold(after, locationId: shop);
      await l.merged(fromId: twin, toId: sugar);
      expect(await stock(sugar), 8000);
      expect(await stock(twin), 0);
    });
  });

  group('the numbers that are added up', () {
    test('the nightly check finds and repairs a wrong number, a missing one '
        'and one of nothing', () async {
      final tea = await insertProduct(db, name: 'Tea');
      final rice = await insertProduct(db, name: 'Rice');
      await count(10000, when: at(1));
      await count(6000, when: at(1), product: tea);
      expect((await StockLevels.check(db, block: 1)).wrong, 0);
      await db.update('stock_levels', {'qty_thousandths': 1},
          where: 'product_id = ?', whereArgs: [sugar]);
      await db.delete('stock_levels',
          where: 'product_id = ?', whereArgs: [tea]);
      await db.insert('stock_levels',
          {'product_id': rice, 'location_id': shop, 'qty_thousandths': 5});
      final found = await StockLevels.check(db, block: 1);
      expect(found.wrong, 3);
      expect(await stock(sugar), 10000);
      expect(await stock(tea), 6000);
      expect(await stock(rice), 0);
      expect((await StockLevels.check(db)).wrong, 0);
    });

    test('made again from nothing they are the same', () async {
      await count(10000, when: at(1));
      final id = await sale([(sugar, 1000)], when: at(2));
      await (await ledger()).sold(id, locationId: shop);
      final before = await db.query('stock_levels');
      await db.transaction(StockLevels.rebuild);
      expect(await db.query('stock_levels'), before);
    });
  });

  group('the ids are calculated (§5.3)', () {
    final line = SyncSchema.uuidFromText('0192f0c1a2b37c4d8e5f60718293a4b5')!;

    test('the same line and event: the same id, always; another event or '
        'another line: another one; the time stays in front', () {
      final sale = StockIds.of(line, StockIds.sale);
      expect(SyncSchema.uuidText(sale), hasLength(32));
      expect(StockIds.of(line, StockIds.sale), sale);
      expect(sale.sublist(0, 6), line.sublist(0, 6));
      final other = Uint8List.fromList([...line]..[15] ^= 1);
      expect(
        {
          SyncSchema.uuidText(sale),
          for (final kind in [StockIds.back, StockIds.damaged, StockIds.cancelled])
            SyncSchema.uuidText(StockIds.of(line, kind)),
          SyncSchema.uuidText(StockIds.of(other, StockIds.sale)),
        },
        hasLength(5),
      );
      // Pinned: a later version must calculate what this one did.
      expect(SyncSchema.uuidText(sale), startsWith('0192f0c1a2b3'));
    });

    test('the shop\'s place is the same row whoever makes it', () {
      final id = Uint8List.fromList(List.filled(16, 7));
      expect(StockIds.shopLocation(id), StockIds.shopLocation(id));
      expect(StockIds.shopLocation(id), isNot(StockIds.shopLocation(null)));
    });
  });

  group('the average cost (§7.1)', () {
    CostEvent buy(int qty, int cost, {int? line, String currency = 'USD'}) =>
        CostEvent(
          type: StockMovementType.purchase,
          qtyThousandths: qty * 1000,
          unitCostE6: cost * 1000000,
          currencyCode: currency,
          purchaseLine: line,
        );
    CostEvent sold(int qty) => CostEvent(
        type: StockMovementType.sale, qtyThousandths: -qty * 1000);
    int? average(List<CostEvent> events, {int? start}) => replayAverageCost(
          events,
          start: start == null ? null : start * 1000000,
          startCurrency: 'USD',
        ).averageE6;

    test('a purchase mixes with what is there; an empty shelf starts again',
        () {
      expect(average([buy(10, 100), buy(10, 200)]), 150 * 1000000);
      expect(average([buy(10, 100), sold(10), buy(10, 200)]), 200 * 1000000);
      expect(average([buy(10, 100), sold(15), buy(10, 200)]), 200 * 1000000);
      expect(
        average([buy(10, 100), sold(5), buy(5, 200)]),
        150 * 1000000,
      );
    });

    test('a voided purchase never was; what went back makes it smaller', () {
      const gone = CostEvent(
        type: StockMovementType.purchaseVoid,
        qtyThousandths: -10000,
        purchaseLine: 2,
      );
      expect(average([buy(10, 100, line: 1), buy(10, 200, line: 2), gone]),
          100 * 1000000);
      const back = CostEvent(
        type: StockMovementType.purchaseReturn,
        qtyThousandths: -5000,
        purchaseLine: 2,
      );
      expect(average([buy(5, 100, line: 1), buy(10, 200, line: 2), back]),
          150 * 1000000);
    });

    test('voided on one device, sent back on another (chaos 29482): the '
        'goods that went back are gone, and the next purchase mixes with what '
        'is really there', () {
      const gone = CostEvent(
        type: StockMovementType.purchaseVoid,
        qtyThousandths: -10000,
        purchaseLine: 2,
      );
      const back = CostEvent(
        type: StockMovementType.purchaseReturn,
        qtyThousandths: -5000,
        purchaseLine: 2,
      );
      final both = [buy(10, 100, line: 1), buy(10, 200, line: 2), gone, back];
      // 5 at 100 and 5 at 200 (it was 10 at 100).
      expect(average([...both, buy(5, 200, line: 3)]), 150 * 1000000);
      // The return taken back as well: 10 at 100 and 10 at 200.
      expect(
        average([
          ...both,
          const CostEvent(
            type: StockMovementType.reversal,
            qtyThousandths: 5000,
          ),
          buy(10, 200, line: 3),
        ]),
        150 * 1000000,
      );
      // Its purchase has not arrived yet: the same.
      expect(
        average([buy(10, 100, line: 1), back, buy(5, 200, line: 3)]),
        150 * 1000000,
      );
    });

    test('set by hand, another currency, the product\'s own cost', () {
      expect(
        average([
          buy(10, 100),
          const CostEvent(
            type: StockMovementType.cost,
            unitCostE6: 70 * 1000000,
            currencyCode: 'USD',
          ),
        ]),
        70 * 1000000,
      );
      final other = replayAverageCost(
        [buy(10, 100), buy(1, 900, currency: 'SYP')],
      );
      expect(other, (averageE6: 900 * 1000000, currencyCode: 'SYP'));
      expect(average(const [], start: 33), 33 * 1000000);
      expect(average(const []), isNull);
    });

    test('what goods are worth: one rounding, for the whole quantity', () {
      expect(
        stockValueBaseMinor(
          qtyThousandths: 3500,
          unitCostE6: 125 * 1000000,
          costDecimals: 2,
          costRate: RateFraction(13000, 1),
          baseDecimals: 0,
        ),
        // 3.5 × 1.25 USD × 13,000
        56875,
      );
    });
  });
}
