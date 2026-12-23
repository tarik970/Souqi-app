import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/core/utils/shop_clock.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/invoice_correction_repository.dart';
import 'package:souqi/data/repositories/invoice_repository.dart';
import 'package:souqi/data/repositories/location_repository.dart';
import 'package:souqi/data/repositories/place_reports.dart';
import 'package:souqi/data/repositories/purchase_repository.dart';
import 'package:souqi/data/repositories/purchase_switch.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/stock_ledger.dart';
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/data/repositories/stocktake_repository.dart';
import 'package:souqi/data/repositories/supplier_repository.dart';
import 'package:souqi/data/repositories/transfer_repository.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/data/sync/sync_spec.dart';
import 'package:souqi/data/sync/transfer_rules.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/currency.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/domain/models/purchase.dart';
import 'package:souqi/domain/models/stock.dart';
import 'package:souqi/domain/models/stocktake.dart';
import 'package:souqi/domain/models/supplier.dart';
import 'package:souqi/domain/models/transfer.dart';
import 'package:souqi/domain/models/voucher.dart' show AuditAction;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// SEVERAL LOCATIONS (app 2.0.2, docs/inventory-design.md §3, §6.4, §10):
/// the places and where each device sells from, transfers and what became
/// of them, stocktakes from opening to applying, "take from", the places
/// that still have a product, the reports per place, and the purchase
/// leftovers of 2.0.1.
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase appDb;
  late Database db;
  late int unit;
  late int sugar;
  late int tea;
  late int shop;
  late int store;
  late int van;
  late StockRepository stock;
  late LocationRepository places;
  late TransferRepository transfers;
  late StocktakeRepository takes;

  setUp(() async {
    ShopClock.reset();
    appDb = await openTestDb();
    db = appDb.db;
    unit = await insertUnit(db);
    sugar = await insertProduct(db, name: 'Sugar', unitId: unit);
    tea = await insertProduct(db, name: 'Tea', unitId: unit);
    stock = StockRepository(db);
    await stock.switchOn();
    shop = (await stock.here())!.id;
    places = LocationRepository(db);
    await places.switchOn();
    store = await places.add(name: 'Store', kind: StockLocation.warehouse);
    van = await places.add(name: 'Van 1', kind: StockLocation.van);
    transfers = TransferRepository(db);
    takes = StocktakeRepository(db);
    for (final (product, qty) in [(sugar, 100), (tea, 50)]) {
      await stock.count(
        productId: product,
        locationId: shop,
        countedThousandths: qty * 1000,
      );
    }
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

  Future<int> onTheWay(int product) async =>
      level(product, (await places.transit())!.id);

  Future<void> role(String value) =>
      db.update('local_state', {'role': value});

  TransferDraftLine line(int product, int qty) => TransferDraftLine(
        productId: product,
        productName: product == sugar ? 'Sugar' : 'Tea',
        qtyThousandths: qty * 1000,
        baseQtyThousandths: qty * 1000,
      );

  Future<int> send(int to, List<TransferDraftLine> lines, {int? from}) =>
      transfers.send(fromId: from ?? shop, toId: to, lines: lines);

  Future<StockTransfer> transfer(int id) async => (await transfers.transfer(id))!;

  /// Line id → quantity, for every line of transfer [id] whose product is
  /// in [qty] (product → whole units).
  Future<Map<int, int>> qtyOf(int id, Map<int, int> qty) async => {
        for (final l in (await transfer(id)).lines)
          if (qty[l.productId] case final int q) l.id: q * 1000,
      };

  Matcher refused(Object refusal) => throwsA(
        predicate(
          (e) =>
              (e is TransferException && e.refusal == refusal) ||
              (e is StocktakeException && e.refusal == refusal) ||
              (e is LocationException && e.refusal == refusal),
          '$refusal',
        ),
      );

  group('the places (§3)', () {
    test('switched on: "on the way" is made once and never offered; a van '
        'receives with confirmation and sells only what it holds, a '
        'warehouse takes goods in one step', () async {
      await places.switchOff();
      await places.switchOn();
      final transit = await db.query('stock_locations',
          where: 'kind = ?', whereArgs: [StockLocation.transit]);
      expect(transit, hasLength(1));
      final all = await places.places();
      expect([for (final p in all) p.id], [shop, store, van]);
      expect(all[1].needsReceipt, isFalse);
      expect(all[1].belowZero, BelowZero.warn);
      expect(all[2].needsReceipt, isTrue);
      expect(all[2].belowZero, BelowZero.forbid);
      expect(await LocationRepository.isOn(db), isTrue);
    });

    test('a name is needed, and only once (letters and spaces as the shop '
        'writes them)', () async {
      await expectLater(
        places.add(name: '  ', kind: StockLocation.warehouse),
        refused(LocationRefusal.noName),
      );
      await expectLater(
        places.add(name: ' STORE ', kind: StockLocation.warehouse),
        refused(LocationRefusal.nameTaken),
      );
      await expectLater(
        places.rename(van, 'store'),
        refused(LocationRefusal.nameTaken),
      );
      await places.rename(store, 'Back   store');
      expect((await stock.location(store))!.name, 'Back store');
    });

    test('where a device sells from: set on the main device, never a place '
        'that is off; a place in use is not switched off; off and on '
        'again, nothing is lost', () async {
      await db.insert('devices', {
        'device_no': 3,
        'install_id': 'x',
        'paired_at': 1,
        'name': 'Phone of the van',
      });
      final ledger = (await StockLedger.open(db))!;
      await places.setDeviceLocation(3, van);
      expect(await ledger.sellsFrom(deviceNo: 3), van);
      expect((await places.deviceLocations())[3], van);
      await expectLater(
        places.setActive(van, false),
        throwsA(
          isA<LocationException>()
              .having((e) => e.refusal, 'refusal', LocationRefusal.inUse)
              .having((e) => e.devices, 'devices', ['Phone of the van']),
        ),
      );
      await expectLater(
        places.setActive(shop, false),
        refused(LocationRefusal.fixed),
      );
      // The shop itself is written as "the shop".
      await places.setDeviceLocation(3, shop);
      expect((await places.deviceLocations())[3], isNull);
      await places.setActive(van, false);
      expect([for (final p in await places.places()) p.id], [shop, store]);
      expect(await places.places(all: true), hasLength(3));
      await expectLater(
        places.setDeviceLocation(3, van),
        refused(LocationRefusal.fixed),
      );
      // Several places off: every device sells from the shop again.
      await places.setDeviceLocation(3, store);
      await places.switchOff();
      expect(await ledger.sellsFrom(deviceNo: 3), shop);
      await places.switchOn();
      expect(await ledger.sellsFrom(deviceNo: 3), store);
      final log = await db.query('audit_log',
          where: 'action = ?', whereArgs: [AuditAction.stockLocation.db]);
      expect(log.length, greaterThan(5));
    });

    test('a counter changes no place', () async {
      await role('C');
      await expectLater(
        places.add(name: 'Back', kind: StockLocation.warehouse),
        throwsA(isA<HubOnlyException>()),
      );
      await expectLater(places.switchOff(), throwsA(isA<HubOnlyException>()));
    });
  });

  group('transfers (§10)', () {
    test('to a warehouse beside the shop: there at once, nothing to '
        'receive', () async {
      final id = await send(store, [line(sugar, 30)]);
      expect(await level(sugar, shop), 70);
      expect(await level(sugar, store), 30);
      expect(await onTheWay(sugar), 0);
      expect((await transfer(id)).status, TransferStatus.moved);
      await expectLater(
        transfers.receive(id, await qtyOf(id, {sugar: 30})),
        refused(TransferRefusal.notOpen),
      );
      expect(await transfers.waitingAt(null), 0);
    });

    test('to a van: on the way until the van says what came; the first '
        'word is said once', () async {
      final id = await send(van, [line(sugar, 30), line(tea, 5)]);
      expect(await level(sugar, shop), 70);
      expect(await level(sugar, van), 0);
      expect(await onTheWay(sugar), 30);
      expect((await transfer(id)).status, TransferStatus.onTheWay);
      expect(await transfers.waitingAt(van), 1);
      expect(await transfers.waitingAt(store), 0);
      expect((await transfers.list(open: true)).single.id, id);
      await transfers.receive(id, await qtyOf(id, {sugar: 30, tea: 5}));
      expect(await level(sugar, van), 30);
      expect(await level(tea, van), 5);
      expect(await onTheWay(sugar), 0);
      expect((await transfer(id)).status, TransferStatus.received);
      expect(await transfers.list(open: true), isEmpty);
      await expectLater(
        transfers.receive(id, await qtyOf(id, {sugar: 30})),
        throwsA(
          isA<TransferException>()
              .having((e) => e.refusal, 'refusal', TransferRefusal.alreadyDone)
              .having((e) => e.receipt?.kind, 'kind', ReceiptKind.received),
        ),
      );
      await expectLater(transfers.cancel(id), refused(TransferRefusal.alreadyDone));
    });

    test('SHORT: what is missing stays on the way, then came later, never '
        'left or is lost — never more than is still on the way; sent = '
        'received + on the way + lost + returned', () async {
      final id = await send(van, [line(sugar, 30)]);
      await transfers.receive(id, await qtyOf(id, {sugar: 25}));
      expect(await level(sugar, van), 25);
      expect(await onTheWay(sugar), 5);
      expect((await transfer(id)).status, TransferStatus.short);
      expect((await transfers.list(open: true)).single.id, id);

      await transfers.resolve(id, ReceiptKind.later, await qtyOf(id, {sugar: 2}));
      await transfers.resolve(id, ReceiptKind.lost, await qtyOf(id, {sugar: 1}));
      await expectLater(
        transfers.resolve(id, ReceiptKind.returned, await qtyOf(id, {sugar: 3})),
        refused(TransferRefusal.tooMuch),
      );
      await transfers.resolve(
          id, ReceiptKind.returned, await qtyOf(id, {sugar: 2}));
      final done = await transfer(id);
      final l = done.lines.single;
      expect(done.status, TransferStatus.received);
      expect(l.receivedThousandths, 27000);
      expect(l.lostThousandths, 1000);
      expect(l.returnedThousandths, 2000);
      expect(l.onTheWayThousandths, 0);
      expect(
        l.receivedThousandths +
            l.onTheWayThousandths +
            l.lostThousandths +
            l.returnedThousandths,
        l.baseQtyThousandths,
      );
      expect(await level(sugar, van), 27);
      expect(await level(sugar, shop), 72);
      expect(await onTheWay(sugar), 0);
      await expectLater(
        transfers.resolve(id, ReceiptKind.later, await qtyOf(id, {sugar: 1})),
        refused(TransferRefusal.tooMuch),
      );
      expect(
        () => transfers.resolve(id, ReceiptKind.received, const {}),
        throwsArgumentError,
      );
    });

    test('EXTRA: more came than was sent — taken in, the difference leaves '
        'the sender', () async {
      final id = await send(van, [line(sugar, 30)]);
      await transfers.receive(id, await qtyOf(id, {sugar: 32}));
      expect(await level(sugar, van), 32);
      expect(await level(sugar, shop), 68);
      expect(await onTheWay(sugar), 0);
      final l = (await transfer(id)).lines.single;
      expect(l.extraThousandths, 2000);
      expect((await transfer(id)).status, TransferStatus.received);
    });

    test('CANCELLED before anything was received: everything goes back; '
        'nothing to receive after', () async {
      final id = await send(van, [line(sugar, 30)]);
      await transfers.cancel(id, note: 'van broke down');
      expect(await level(sugar, shop), 100);
      expect(await onTheWay(sugar), 0);
      expect((await transfer(id)).status, TransferStatus.cancelled);
      await expectLater(
        transfers.receive(id, await qtyOf(id, {sugar: 30})),
        refused(TransferRefusal.alreadyDone),
      );
      expect(await transfers.waitingAt(van), 0);
    });

    test('NOT RECEIVED FOR 3 DAYS: the main device is reminded until it is '
        'received', () async {
      final id = await send(van, [line(sugar, 30)]);
      final later = DateTime.now().add(const Duration(days: 4));
      expect(await transfers.forgotten(), isEmpty);
      expect([for (final t in await transfers.forgotten(now: later)) t.id], [id]);
      await transfers.receive(id, await qtyOf(id, {sugar: 29}));
      // One piece is still on the way: still reminded.
      expect(await transfers.forgotten(now: later), hasLength(1));
      await transfers.resolve(id, ReceiptKind.lost, await qtyOf(id, {sugar: 1}));
      expect(await transfers.forgotten(now: later), isEmpty);
      // One step: never on the way, never reminded.
      await send(store, [line(sugar, 1)]);
      expect(await transfers.forgotten(now: later), isEmpty);
    });

    test('refused: the same place, a place that is off, nothing to send',
        () async {
      await expectLater(send(shop, [line(sugar, 1)]),
          refused(TransferRefusal.places));
      await expectLater(send(store, [line(sugar, 0)]),
          refused(TransferRefusal.empty));
      await places.setActive(store, false);
      await expectLater(send(store, [line(sugar, 1)]),
          refused(TransferRefusal.places));
      expect(await level(sugar, shop), 100);
    });

    test('RECEIVED TWICE on two phones offline: the main device keeps the '
        'first and takes the second back, and says so', () async {
      final id = await send(van, [line(sugar, 30)]);
      await transfers.receive(id, await qtyOf(id, {sugar: 30}));
      final item = (await transfer(id)).lines.single;
      // The second phone's paper, as it arrives.
      final paper = await db.insert('transfer_receipts', {
        'receipt_no': 2 * SyncSchema.numberSpan + 1,
        'transfer_id': id,
        'kind': ReceiptKind.received.db,
        'location_id': van,
        'received_at': DateTime.now().millisecondsSinceEpoch,
      });
      await db.insert('transfer_receipt_items', {
        'receipt_id': paper,
        'transfer_item_id': item.id,
        'product_id': sugar,
        'sort_order': 0,
        'product_name': 'Sugar',
        'base_qty_thousandths': 30000,
      });
      final ledger = (await StockLedger.open(db))!;
      await ledger.receiptWritten(paper);
      expect(await level(sugar, van), 60);
      await role('H');
      await db.transaction((txn) async {
        final l = (await StockLedger.open(txn))!;
        await l.settleAsMain(await TransferRules.decide(txn, l, id));
      });
      expect(await level(sugar, van), 30);
      expect(await level(sugar, shop), 70);
      final read = await transfer(id);
      expect([for (final r in read.receipts) r.undone], [false, true]);
      expect(read.status, TransferStatus.received);
      expect(await ReviewList(db).count(), 1);
      // Decided again (a new main device): the same, said once.
      await db.transaction((txn) async {
        final l = (await StockLedger.open(txn))!;
        await TransferRules.decide(txn, l, id);
      });
      expect(await level(sugar, van), 30);
      expect(await ReviewList(db).count(), 1);
    });
  });

  group('stocktakes (§6.4)', () {
    test('opened with the expected numbers hidden; lines are added, a '
        'mistake replaced; review and apply in one step; applied, never '
        'edited', () async {
      final id = await takes.open(name: 'Year end', locationId: shop);
      final take = (await takes.stocktake(id))!;
      expect(take.hideExpected, isTrue);
      expect(take.isOpen, isTrue);
      expect(await takes.size(take), 2);
      await takes.count(id, productId: sugar, countedThousandths: 40000);
      final wrong =
          await takes.count(id, productId: sugar, countedThousandths: 58000);
      expect(await takes.countedSoFar(id, sugar), 98000);
      await takes.count(id,
          productId: sugar, countedThousandths: 59000, replacesId: wrong);
      expect(await takes.countedSoFar(id, sugar), 99000);
      final lines = await takes.lines(id, productId: sugar, here: true);
      expect(lines, hasLength(3));
      expect([for (final l in lines) if (l.replaced) l.id], [wrong]);

      final review = await takes.review(id);
      expect(review.matches, isEmpty);
      expect(review.differences.single.productId, sugar);
      expect(review.differences.single.differenceThousandths, -1000);
      expect(review.missing.single.productId, tea);
      expect(review.twice, isEmpty);

      expect(
        await takes.apply(id,
            choices: const StocktakeChoices(missingToZero: true)),
        2,
      );
      expect(await level(sugar, shop), 99);
      expect(await level(tea, shop), 0);
      expect((await takes.stocktake(id))!.status, StocktakeStatus.applied);
      await expectLater(
        takes.count(id, productId: sugar, countedThousandths: 1000),
        refused(StocktakeRefusal.closed),
      );
      await expectLater(takes.apply(id), refused(StocktakeRefusal.closed));
      await expectLater(takes.cancel(id), refused(StocktakeRefusal.closed));
      final movements = await db.query('stock_movements',
          where: 'stocktake_id IS NOT NULL');
      expect(movements, hasLength(2));
      final log = await db.query('audit_log',
          where: 'action = ?', whereArgs: [AuditAction.stocktakeApplied.db]);
      expect(log, hasLength(1));
    });

    test('COUNTED TWICE by two devices: added up, or one device kept',
        () async {
      final id = await takes.open(name: 'Shelf', locationId: shop);
      await takes.count(id, productId: sugar, countedThousandths: 100000);
      await db.update('local_state', {'device_no': 2});
      await takes.count(id, productId: sugar, countedThousandths: 100000);
      await db.update('local_state', {'device_no': 0});
      final review = await takes.review(id);
      final twice = review.twice.single;
      expect(twice.byDevice, {0: 100000, 2: 100000});
      expect(twice.countedThousandths, 200000);
      await takes.apply(id);
      // Added up: 200. A second stocktake keeps one device's lines.
      expect(await level(sugar, shop), 200);
      final again = await takes.open(name: 'Again', locationId: shop);
      await takes.count(again, productId: sugar, countedThousandths: 90000);
      await db.update('local_state', {'device_no': 2});
      await takes.count(again, productId: sugar, countedThousandths: 95000);
      await db.update('local_state', {'device_no': 0});
      await takes.apply(again,
          choices: StocktakeChoices(keepDevice: {sugar: 2}));
      expect(await level(sugar, shop), 95);
    });

    test('COUNT AGAIN in the review (2.0.5): one number in place of all that '
        'was counted, by every device; a line that comes in later shows '
        'beside it', () async {
      final id = await takes.open(name: 'Shelf', locationId: shop);
      await takes.count(id, productId: sugar, countedThousandths: 30000);
      await takes.count(id, productId: sugar, countedThousandths: 20000);
      await db.update('local_state', {'device_no': 2});
      await takes.count(id, productId: sugar, countedThousandths: 40000);
      await db.update('local_state', {'device_no': 0});
      expect((await takes.review(id)).twice, hasLength(1));

      await takes.recount(id, productId: sugar, countedThousandths: 98000);
      var review = await takes.review(id);
      expect(review.twice, isEmpty);
      expect(review.differences.single.countedThousandths, 98000);
      expect(review.differences.single.differenceThousandths, -2000);
      expect((await takes.stocktake(id))!.lineCount, 1);
      expect(
        [
          for (final line in await takes.lines(id, here: true))
            if (!line.replaced) line.countedThousandths,
        ],
        [98000],
      );
      // Again, and it was not there at all.
      await takes.recount(id, productId: sugar, countedThousandths: 0);
      review = await takes.review(id);
      expect(review.differences.single.countedThousandths, 0);
      expect((await takes.stocktake(id))!.lineCount, 1);
      await takes.recount(id, productId: sugar, countedThousandths: 99000);

      // A device that was away sends what it counted: shown, not lost.
      await db.update('local_state', {'device_no': 2});
      await takes.count(id, productId: sugar, countedThousandths: 1000);
      await db.update('local_state', {'device_no': 0});
      review = await takes.review(id);
      expect(review.twice.single.byDevice, {0: 99000, 2: 1000});
      await takes.apply(
        id,
        choices: StocktakeChoices(keepDevice: {sugar: 0}),
      );
      expect(await level(sugar, shop), 99);
      await expectLater(
        takes.recount(id, productId: sugar, countedThousandths: 1000),
        refused(StocktakeRefusal.closed),
      );
    });

    test('A COUNTER opens a stocktake (2.0.5) and counts in it; without '
        'users only where counters may move stock', () async {
      await role('C');
      final id = await takes.open(name: 'Van', locationId: shop);
      await takes.count(id, productId: sugar, countedThousandths: 1000);
      expect((await takes.stocktake(id))!.isOpen, isTrue);
      await db.insert(
        'settings',
        {'key': SettingsKeys.countersStock, 'value': '0', 'updated_at': 0},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await expectLater(
        takes.open(name: 'No', locationId: shop),
        throwsA(isA<HubOnlyException>()),
      );
      await role('S');
    });

    test('SOLD WHILE COUNTING: the sale between two lines is shown; the '
        'count is dated at the last line (or the first)', () async {
      final invoices = InvoiceRepository(db);
      Future<void> sell(int qty, DateTime at) => invoices.save(
            Invoice.fromCart(
              cart: const Cart().add(CartLine(
                productId: sugar,
                name: 'Sugar',
                kind: ProductKind.goods,
                unitPriceMinor: 1000,
                priceCurrencyCode: 'SYP',
                qtyThousandths: qty * 1000,
              )),
              ctx: _ctx(),
              createdAt: at,
            ),
          );
      final id = await takes.open(name: 'Busy day', locationId: shop);
      await takes.count(id, productId: sugar, countedThousandths: 40000);
      await sell(5, DateTime.now().add(const Duration(minutes: 1)));
      ShopClock.offsetMs = const Duration(minutes: 2).inMilliseconds;
      await takes.count(id, productId: sugar, countedThousandths: 55000);
      final review = await takes.review(id);
      final item = review.soldMeanwhile.single;
      expect(item.soldMeanwhileThousandths, -5000);
      expect(item.expectedThousandths, 95000);
      expect(review.matches.single.productId, sugar);
      await takes.apply(id);
      expect(await level(sugar, shop), 95);

      // "Counted before the sale": dated at the first line.
      final second = await takes.open(name: 'Again', locationId: shop);
      ShopClock.offsetMs = const Duration(minutes: 3).inMilliseconds;
      await takes.count(second, productId: sugar, countedThousandths: 50000);
      await sell(5, DateTime.now().add(const Duration(minutes: 4)));
      ShopClock.offsetMs = const Duration(minutes: 5).inMilliseconds;
      await takes.count(second, productId: sugar, countedThousandths: 40000);
      await takes.apply(second,
          choices: StocktakeChoices(countedBefore: {sugar}));
      // 90 counted before the sale of 5.
      expect(await level(sugar, shop), 85);
    });

    test('A PART: a group — only its products are missing; the part means '
        'the same on every device (uuids)', () async {
      final group = await db.insert(
          'product_groups', {'name': 'Drinks', 'name_norm': 'drinks'});
      await db.update('products', {'group_id': group},
          where: 'id = ?', whereArgs: [tea]);
      final part = await takes.uuidsOf('product_groups', [group]);
      final id = await takes.open(
        name: 'Drinks',
        locationId: shop,
        scope: StocktakeScope.group,
        part: part,
        hideExpected: false,
      );
      final take = (await takes.stocktake(id))!;
      expect(take.part, part);
      expect(take.hideExpected, isFalse);
      expect(await takes.size(take), 1);
      expect(await takes.partNames(take), ['Drinks']);
      expect([for (final m in (await takes.review(id)).missing) m.productId],
          [tea]);
      expect(() => takes.uuidsOf('users', [1]), throwsArgumentError);
    });

    test('CANCELLED: nothing is applied, the lines stay; a counter neither '
        'applies nor cancels', () async {
      final id = await takes.open(name: 'Try', locationId: shop);
      await takes.count(id, productId: sugar, countedThousandths: 1000);
      await role('C');
      await expectLater(takes.apply(id), throwsA(isA<HubOnlyException>()));
      await expectLater(takes.cancel(id), throwsA(isA<HubOnlyException>()));
      await role('S');
      await takes.cancel(id);
      expect(await level(sugar, shop), 100);
      expect((await takes.stocktake(id))!.status, StocktakeStatus.cancelled);
      expect(await takes.lines(id), hasLength(1));
    });

    test('LATE LINES: counted after it was applied — one line on the review '
        'list per stocktake while it waits; nothing is applied', () async {
      await role('H');
      final id = await takes.open(name: 'Late', locationId: shop);
      await takes.count(id, productId: sugar, countedThousandths: 100000);
      final open = (await takes.stocktake(id))!;
      WireRow late() => WireRow(
            table: 'stocktake_lines',
            uuid: Uint8List(16),
            seq: 1,
            parents: {'stocktake_id': open.uuid},
          );
      // Still open: not late.
      await db.transaction(
          (txn) => StocktakeRepository.afterBatch(txn, 2, [late()]));
      expect(await ReviewList(db).count(), 0);
      await takes.apply(id);
      await db.transaction(
          (txn) => StocktakeRepository.afterBatch(txn, 2, [late(), late()]));
      expect(await ReviewList(db).count(), 1);
      final said = await db.query('audit_log',
          where: 'action = ?', whereArgs: [AuditAction.syncLateCount.db]);
      expect(said.single['details'], contains('"lines":2'));
      await db.transaction(
          (txn) => StocktakeRepository.afterBatch(txn, 2, [late()]));
      expect(await ReviewList(db).count(), 1);
      expect(await level(sugar, shop), 100);
    });
  });

  group('take from (§3)', () {
    Future<int?> placeOfSale(int? from) async {
      final saved = await InvoiceRepository(db).save(
        Invoice.fromCart(
          cart: const Cart().add(CartLine(
            productId: sugar,
            name: 'Sugar',
            kind: ProductKind.goods,
            unitPriceMinor: 1000,
            priceCurrencyCode: 'SYP',
            qtyThousandths: 2000,
          )),
          ctx: _ctx(),
          createdAt: DateTime.now(),
        ),
        takeFrom: from,
      );
      final row = await db.query('invoices',
          columns: ['location_id'], where: 'id = ?', whereArgs: [saved.id]);
      return row.single['location_id'] as int?;
    }

    test('one sale from another place; off or switched off: from where the '
        'device sells', () async {
      expect(await placeOfSale(store), store);
      expect(await level(sugar, store), -2);
      expect(await placeOfSale(null), shop);
      expect(await level(sugar, shop), 98);
      expect(await placeOfSale((await places.transit())!.id), shop);
      await places.switchOff();
      expect(await placeOfSale(store), shop);
      expect(await level(sugar, store), -2);
    });
  });

  group('take from, line by line (app 2.0.5)', () {
    test('two lines of one sale from two places; a void puts each back where '
        'it was; a place that is off is the sale\'s', () async {
      final line = CartLine(
        productId: sugar,
        name: 'Sugar',
        kind: ProductKind.goods,
        unitPriceMinor: 1000,
        priceCurrencyCode: 'SYP',
        qtyThousandths: 2000,
      );
      final cart = const Cart()
          .add(line)
          .add(line.copyWith(locationId: () => store, qtyThousandths: 5000))
          .add(line);
      // The place is part of what a line is.
      expect(
        [for (final line in cart.lines) (line.locationId, line.qtyThousandths)],
        [(null, 4000), (store, 5000)],
      );
      Future<Invoice> sell(Cart cart) => InvoiceRepository(db).save(
            Invoice.fromCart(
              cart: cart,
              ctx: _ctx(),
              createdAt: DateTime.now(),
            ),
          );
      Future<List<Object?>> own(int id) async => [
            for (final row in await db.query('invoice_items',
                columns: ['location_id'],
                where: 'invoice_id = ?',
                whereArgs: [id],
                orderBy: 'sort_order'))
              row['location_id'],
          ];
      final sale = await sell(cart);
      expect(await own(sale.id!), [null, store]);
      expect((await InvoiceRepository(db).getById(sale.id!))!.items.last.locationId,
          store);
      expect((await level(sugar, shop), await level(sugar, store)), (96, -5));
      await InvoiceCorrectionRepository(db)
          .voidInvoice(sale.id!, reason: 'twice');
      expect((await level(sugar, shop), await level(sugar, store)), (100, 0));

      await places.setActive(store, false);
      final after = await sell(cart);
      expect(await own(after.id!), [null, null]);
      expect(await level(sugar, shop), 91);
    });
  });

  group('low stock: the place that still has it', () {
    test('"move 7" before "buy"; nothing with one place', () async {
      await stock.count(
          productId: sugar, locationId: shop, countedThousandths: 3000);
      await stock.setMinimum(
          productId: sugar, locationId: shop, minThousandths: 5000);
      await stock.count(
          productId: sugar, locationId: store, countedThousandths: 40000);
      await stock.setMinimum(
          productId: sugar, locationId: store, minThousandths: 10000);
      // The van has a little, but not more than nothing.
      final reports = PlaceReports(db);
      final here = await stock.stockOf([sugar], locationId: shop);
      final found = await reports.elsewhere(here, locationId: shop);
      final there = found[sugar]!.single;
      expect(there.place.id, store);
      expect(there.qtyThousandths, 40000);
      expect(there.moveThousandths, 7000);
      await places.switchOff();
      expect(await reports.elsewhere(here, locationId: shop), isEmpty);
    });
  });

  group('reports per place', () {
    test('stock per place, "on the way" only while something is on it; '
        'movements and losses of one place', () async {
      final reports = PlaceReports(db);
      expect([for (final l in await reports.stockPerPlace()) l.place.id],
          [shop, store, van]);
      final id = await send(van, [line(sugar, 10)]);
      final transit = (await places.transit())!.id;
      expect([for (final l in await reports.stockPerPlace()) l.place.id],
          [shop, store, van, transit]);
      await transfers.receive(id, await qtyOf(id, {sugar: 10}));
      await stock.writeOff(
        productId: sugar,
        locationId: van,
        qtyThousandths: 2000,
        reason: WriteOffReason.lost,
      );
      final from = DateTime.now().subtract(const Duration(days: 1));
      final to = DateTime.now().add(const Duration(days: 1));
      final losses = await reports.losses(from: from, to: to, locationId: van);
      expect(losses.single.reason, WriteOffReason.lost);
      expect(losses.single.isCount, isFalse);
      expect(await reports.losses(from: from, to: to, locationId: store),
          isEmpty);
      final moves = await reports.moves(from: from, to: to, locationId: van);
      expect(moves.fold<int>(0, (s, m) => s + m.inThousandths), 10000);
      expect(moves.fold<int>(0, (s, m) => s + m.outThousandths), 2000);
      final everywhere = await reports.moves(from: from, to: to);
      expect(everywhere.fold<int>(0, (s, m) => s + m.lines),
          greaterThan(moves.fold<int>(0, (s, m) => s + m.lines)));
    });
  });

  group('purchases (2.0.1 leftovers)', () {
    late PurchaseRepository purchases;
    late int supplier;

    setUp(() async {
      await PurchaseSwitch(db).on();
      purchases = PurchaseRepository(db);
      supplier =
          await SupplierRepository(db).save(const Supplier(name: 'Ahmad'));
    });

    PurchaseDraft draft({int? place, int? corrects, String? reason}) =>
        PurchaseDraft(
          supplierId: supplier,
          currencyCode: 'SYP',
          lines: [
            PurchaseLine(
              productId: sugar,
              name: 'Sugar',
              qtyThousandths: 10000,
              priceMinor: 500,
            ),
          ],
          locationId: place,
          correctsId: corrects,
          correctionReason: reason,
        );

    test('received at a place of its own; one that is off: where the '
        'device sells', () async {
      final id = await purchases.receive(draft(place: store));
      expect(await level(sugar, store), 10);
      expect((await purchases.byId(id))!.locationId, store);
      await places.setActive(store, false);
      await purchases.receive(draft(place: store));
      expect(await level(sugar, shop), 110);
    });

    test('A CORRECTION IN PROGRESS is kept as a draft, with its reason and '
        'its place', () async {
      final id = await purchases.receive(draft());
      expect(await purchases.correctionDraftOf(id), isNull);
      final kept = await purchases.saveDraft(
          draft(corrects: id, reason: 'wrong price', place: store));
      final found = (await purchases.correctionDraftOf(id))!;
      expect(found.id, kept);
      expect(found.draft.correctionReason, 'wrong price');
      expect(found.draft.locationId, store);
      expect(await purchases.drafts(), hasLength(1));
      await purchases.receive(found.draft,
          draftId: kept, correctionReason: 'wrong price');
      expect(await purchases.correctionDraftOf(id), isNull);
    });
  });

  test('several places off: the setting decides, and nothing else changes',
      () async {
    await places.switchOff();
    expect(
      await SettingsRepository(db).getString(SettingsKeys.multiLocationEnabled),
      '0',
    );
    expect(await stock.here(), isNotNull);
    expect((await stock.here())!.id, shop);
  });
}

Currency _currency(String code) => Currency(
      code: code,
      nameAr: code,
      nameEn: code,
      decimalPlaces: 0,
      rate: RateFraction.one,
      rateUpdatedAt: DateTime.utc(2026, 1, 1),
    );

CurrencyContext _ctx() =>
    CurrencyContext.of([_currency('SYP')], baseCode: 'SYP');
