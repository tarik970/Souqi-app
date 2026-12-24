import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/order_repository.dart';
import 'package:souqi/data/repositories/product_merge_repository.dart';
import 'package:souqi/data/repositories/purchase_repository.dart';
import 'package:souqi/data/repositories/purchase_switch.dart';
import 'package:souqi/data/repositories/stock_ledger.dart';
import 'package:souqi/data/repositories/stock_reports.dart';
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/data/repositories/supplier_merge_repository.dart';
import 'package:souqi/data/repositories/supplier_repository.dart';
import 'package:souqi/domain/models/expiry.dart';
import 'package:souqi/domain/models/purchase.dart';
import 'package:souqi/domain/models/purchase_order.dart';
import 'package:souqi/domain/models/stock.dart';
import 'package:souqi/domain/models/stock_reports.dart';
import 'package:souqi/domain/models/supplier.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';
import 'stock_rows.dart';

/// WHAT TO ORDER, ORDERS, EXPIRY AND THE REPORTS (app 2.0.6,
/// docs/inventory-design.md §11.2, §11.3, §19.1).
void main() {
  setUpAll(sqfliteFfiInit);

  group('the arithmetic', () {
    test('fill up to = sold per day × (delivery + cover); whole cartons, '
        'rounded up', () {
      expect(
        suggestedFillTo(
            soldThousandths: 60000, days: 30, deliveryDays: 2, coverDays: 7),
        18000,
      );
      expect(
        suggestedFillTo(
            soldThousandths: 10000, days: 30, deliveryDays: 1, coverDays: 7),
        2667,
      );
      expect(
        suggestedFillTo(
            soldThousandths: -500, days: 30, deliveryDays: 1, coverDays: 7),
        0,
      );
      expect(wholePackages(18000, 24000), 1000);
      expect(wholePackages(24001, 24000), 2000);
      expect(wholePackages(2667, null), 3000);
      expect(wholePackages(0, 24000), 0);
      expect(wholePackages(-5, null), 0);
    });

    test('THE DAYS IT WAS IN STOCK: a day without goods lowers nothing', () {
      const day = Duration.millisecondsPerDay;
      const now = 100 * day;
      StockStep step(num ago, int qty, {int place = 1, bool sale = false}) => (
            at: now - (ago * day).round(),
            place: place,
            qty: qty,
            sale: sale,
          );
      int out(
        Map<int, int> levels,
        List<StockStep> steps, {
        num known = 60,
      }) =>
          daysWithoutStock(
            levels: levels,
            steps: steps,
            start: now - (known * day).round(),
            at: now,
          );
      // Never moved: with goods all along, or without.
      expect(out({1: 5}, []), 0);
      expect(out({1: 0}, []), 30);
      expect(out({1: 0}, [], known: 12), 12);
      // Came 10 days ago; before that there was nothing.
      expect(out({1: 5}, [step(10, 5)]), 20);
      // Sold out 12 days ago, came again 7 days ago.
      expect(
        out({1: 5}, [step(7, 5), step(12, -10, sale: true)]),
        5,
      );
      // Out here, but there was some at another place.
      expect(out({1: 0, 2: 3}, [step(12, -10, sale: true)]), 0);
      expect(
        out({1: 0, 2: 0},
            [step(4, -3, place: 2, sale: true), step(12, -10, sale: true)]),
        4,
      );
      // Sold below zero every second day: on those days it was there.
      expect(
        out({1: -15}, [
          for (var i = 1; i < 30; i += 2) step(i + 0.5, -1, sale: true),
        ]),
        15,
      );
      // Half days: rounded.
      expect(out({1: 0}, [step(1.5, -1, sale: true)]), 2);
      expect(out({1: 0}, [step(0.4, -1, sale: true)]), 0);

      expect(orderDaysInStock(knownDays: 30, daysOut: 0), 30);
      expect(orderDaysInStock(knownDays: 30, daysOut: 12), 18);
      expect(orderDaysInStock(knownDays: 30, daysOut: 30), 1);
      // Out more often = never less.
      var before = 0;
      for (var out = 0; out <= 30; out++) {
        final fill = suggestedFillTo(
          soldThousandths: 60000,
          days: orderDaysInStock(knownDays: 30, daysOut: out),
          deliveryDays: 2,
          coverDays: 7,
        );
        expect(fill, greaterThanOrEqualTo(before));
        before = fill;
      }
    });

    test('what is left is from the latest deliveries', () {
      DateTime day(int n) => DateTime.utc(2026, 1, n);
      ExpiryLot lot(int at, int qty, int? expires, {bool count = false}) =>
          ExpiryLot(
            at: day(at),
            qtyThousandths: qty,
            expiresAt: expires == null ? null : day(expires),
            isCount: count,
          );
      List<(int, int)> left(int stock, List<ExpiryLot> lots) => [
            for (final l in leftByDate(stock, lots))
              (l.expiresAt.day, l.qtyThousandths),
          ];
      final two = [lot(1, 10, 20), lot(5, 10, 28)];
      expect(left(20, two), [(20, 10), (28, 10)]);
      expect(left(14, two), [(20, 4), (28, 10)]);
      expect(left(10, two), [(28, 10)]);
      expect(left(3, two), [(28, 3)]);
      expect(left(0, two), isEmpty);
      expect(left(-4, two), isEmpty);
      // More than ever came: the rest has no date.
      expect(left(50, two), [(20, 10), (28, 10)]);
      // A newer delivery without a date is there first.
      expect(left(12, [...two, lot(9, 10, null)]), [(28, 2)]);
      // Written off: exactly the oldest goes.
      expect(left(20 - 10, two), [(28, 10)]);
      // A count with a date speaks for goods older deliveries brought.
      expect(left(8, [...two, lot(9, 8, 25, count: true)]), [(25, 8)]);
      expect(
        left(16, [...two, lot(9, 12, 25, count: true)]),
        // (12 counted: all of the second delivery and 2 of the first.)
        [(20, 4), (25, 12)],
      );
    });
  });

  late AppDatabase appDb;
  late Database db;
  late int unit;
  late int sugar;
  late int ahmad;
  late int place;
  late OrderRepository orders;
  late PurchaseRepository purchases;
  late SupplierRepository suppliers;
  late StockRepository stock;
  late StockReports reports;

  DateTime ago(int days) => DateTime.now().subtract(Duration(days: days));

  setUp(() async {
    appDb = await openTestDb();
    db = appDb.db;
    unit = await insertUnit(db);
    sugar = await insertProduct(db, name: 'Sugar', unitId: unit);
    stock = StockRepository(db);
    await stock.switchOn();
    await PurchaseSwitch(db).on();
    await db.update('settings', {'value': '1000'},
        where: "key IN ('inventory_since', 'purchases_since')");
    place = (await stock.here())!.id;
    orders = OrderRepository(db);
    suppliers = SupplierRepository(db);
    purchases = PurchaseRepository(db);
    reports = StockReports(db);
    ahmad = await suppliers.save(
        const Supplier(name: 'Ahmad', phone: '0933', deliveryDays: 3));
  });
  tearDown(() => appDb.close());

  Future<int> count(int product, int qty, {DateTime? at, DateTime? expires}) =>
      db.transaction((txn) async => (await StockLedger.open(txn))!.count(
            productId: product,
            locationId: place,
            countedThousandths: qty,
            at: at,
            expiresAt: expires,
          ));

  Future<void> sold(int product, int qty, DateTime at) => insertMovement(
        db,
        productId: product,
        locationId: place,
        type: 'SALE',
        qty: -qty,
        at: at.toUtc().millisecondsSinceEpoch,
      );

  Future<int> carton(int product, int factor) => db.insert('product_packages', {
        'product_id': product,
        'unit_id': unit,
        'factor_thousandths': factor,
        'created_at': 1,
      });

  Future<int> receive(
    List<PurchaseLine> lines, {
    DateTime? at,
    int? from,
  }) =>
      purchases.receive(PurchaseDraft(
        supplierId: from ?? ahmad,
        currencyCode: 'SYP',
        lines: lines,
        purchasedAt: at,
      ));

  PurchaseLine line(
    int product,
    int qty, {
    int? price = 100,
    int? orderItem,
    int? package,
    int? factor,
    DateTime? expires,
  }) =>
      PurchaseLine(
        productId: product,
        name: 'Sugar',
        qtyThousandths: qty,
        priceMinor: price,
        packageId: package,
        packageFactorThousandths: factor,
        orderItemId: orderItem,
        expiresAt: expires,
      );

  Future<OrderSuggestion> need([int cover = 7]) async =>
      (await orders.suggestions(coverDays: cover, only: {sugar})).single;

  group('WHAT TO ORDER', () {
    test('fill up to, less the stock, what is on the way and what is ordered; '
        'in cartons; from the supplier it was last bought from', () async {
      final box = await carton(sugar, 12000);
      await count(sugar, 100000, at: ago(40));
      await receive([line(sugar, 1000, package: box, factor: 12000)],
          at: ago(35));
      for (var day = 30; day > 0; day--) {
        await sold(sugar, 3000, ago(day).add(const Duration(hours: 1)));
      }
      // 112 − 90 = 22 left; 3 a day × (3 + 7) = 30 → 8 → one carton.
      var now = await need();
      expect(now.stockThousandths, 22000);
      expect(now.soldThousandths, 90000);
      expect(now.salesDays, 30);
      expect(now.fillToThousandths, 30000);
      expect(now.missingThousandths, 8000);
      expect(now.package!.id, box);
      expect(now.orderThousandths, 1000);
      expect(now.supplierId, ahmad);
      expect(now.supplierChosen, isFalse);

      // Covering longer needs more.
      now = await need(30);
      expect(now.fillToThousandths, 99000);
      expect(now.orderThousandths, 7000);

      // Ordered: not suggested twice.
      final id = await orders.save(supplierId: ahmad, lines: [
        OrderLine(
          productId: sugar,
          name: 'Sugar',
          packageId: box,
          packageFactorThousandths: 12000,
          qtyThousandths: 1000,
        ),
      ]);
      now = await need();
      expect(now.orderedThousandths, 12000);
      expect(now.orderThousandths, 0);
      // Cancelled: it is wanted again.
      expect(await orders.cancel(id), isTrue);
      expect((await need()).orderThousandths, 1000);

      // On the way between two places counts as there.
      final way = await insertLocation(db, kind: 'TRANSIT');
      await insertMovement(db,
          productId: sugar,
          locationId: way,
          type: 'TRANSFER_IN',
          qty: 9000,
          at: ago(1).millisecondsSinceEpoch);
      now = await need();
      expect(now.onTheWayThousandths, 9000);
      expect(now.orderThousandths, 0);
    });

    test('a typed "fill up to" wins; without sales twice the minimum; the '
        'chosen supplier wins over the last one', () async {
      await count(sugar, 4000, at: ago(40));
      expect((await need()).orderThousandths, 0);
      await stock.setMinimum(
          productId: sugar, locationId: place, minThousandths: 5000);
      expect((await need()).fillToThousandths, 10000);
      expect((await need()).orderThousandths, 6000);
      await stock.setMinimum(
        productId: sugar,
        locationId: place,
        minThousandths: 5000,
        fillToThousandths: () => 50000,
      );
      final typed = await need();
      expect(typed.fillToTyped, isTrue);
      expect(typed.orderThousandths, 46000);

      await receive([line(sugar, 1000)]);
      final other = await suppliers.save(const Supplier(name: 'Basel'));
      await db.update('products', {'supplier_id': other},
          where: 'id = ?', whereArgs: [sugar]);
      expect((await need()).supplierId, other);
      expect((await need()).supplierChosen, isTrue);
      final all = await orders.suggestions();
      expect(
        (await orders.suppliersOf(all)).map((s) => (s.name, s.products)),
        [('Basel', 1)],
      );
      // Switched off: back to the one it was bought from.
      await db.update('suppliers', {'is_active': 0},
          where: 'id = ?', whereArgs: [other]);
      expect((await need()).supplierId, ahmad);
    });

    test('a place below zero hides nothing at another; what nobody counted is '
        'not suggested and can be asked for', () async {
      final store = await insertLocation(db, name: 'Store', kind: 'WAREHOUSE');
      await stock.setMinimum(
          productId: sugar, locationId: place, minThousandths: 5000);
      var now = await need();
      expect(now.counted, isFalse);
      expect(await orders.suppliersOf(await orders.suggestions()), isEmpty);
      await count(sugar, 1000, at: ago(3));
      await sold(sugar, 4000, ago(2));
      await db.transaction((txn) async => (await StockLedger.open(txn))!.count(
          productId: sugar, locationId: store, countedThousandths: 2000));
      now = await need();
      expect(now.stockThousandths, 2000);
      expect(now.belowZero, isTrue);
      expect(now.counted, isTrue);
    });

    test('days without stock raise it: sold per day is that of the days it '
        'was there', () async {
      final tea = await insertProduct(db, name: 'Tea', unitId: unit);
      Future<OrderSuggestion> of(int id) async =>
          (await orders.suggestions(only: {id})).single;
      await count(sugar, 10000, at: ago(20));
      await count(tea, 50000, at: ago(20));
      await sold(sugar, 10000, ago(12));
      await sold(tea, 10000, ago(12));
      expect((await need()).daysOut, 12);
      expect((await need()).salesDays, 8);
      await receive([line(sugar, 5000)], at: ago(7));
      // Known for 20 days, out on 5 of them: ten sold in 15 days, and not in
      // 20 — × (3 + 7) days.
      final now = await need();
      expect(now.daysOut, 5);
      expect(now.salesDays, 15);
      expect(now.soldThousandths, 10000);
      expect(now.fillToThousandths, 6667);
      // The same sales without a day out: less.
      final steady = await of(tea);
      expect(steady.daysOut, 0);
      expect(steady.salesDays, 20);
      expect(steady.fillToThousandths, lessThan(now.fillToThousandths));
      // There at another place meanwhile: not out.
      final store = await insertLocation(db, name: 'Store', kind: 'WAREHOUSE');
      await db.transaction((txn) async => (await StockLedger.open(txn))!.count(
            productId: sugar,
            locationId: store,
            countedThousandths: 1000,
            at: ago(20),
          ));
      expect((await need()).daysOut, 0);
      expect((await need()).salesDays, 20);
    });

    test('merging two products moves the lines of open orders, and what is '
        'received for them', () async {
      final twin = await insertProduct(db, name: 'sugar', unitId: unit);
      final box = await carton(sugar, 12000);
      final other = await carton(twin, 12000);
      OrderLine want(int product, int qty, {int? package}) => OrderLine(
            productId: product,
            name: 'sugar',
            packageId: package,
            packageFactorThousandths: package == null ? null : 12000,
            qtyThousandths: qty,
          );
      final open = await orders.save(
          supplierId: ahmad,
          lines: [want(twin, 2000, package: other), want(twin, 3000)]);
      final gone = await orders.save(supplierId: ahmad, lines: [
        want(twin, 1000),
      ]);
      await orders.cancel(gone);
      final done = await orders.save(supplierId: ahmad, lines: [
        want(twin, 1000),
      ]);
      final came = (await orders.order(done))!.items.single.id;
      await receive([line(twin, 1000, orderItem: came)]);
      // Begun before the merge, saved after it.
      final late = await orders.draftToReceive(open, currencyCode: 'SYP');

      await ProductMergeRepository(db).merge(keepId: sugar, mergeIds: [twin]);
      final moved = (await orders.order(open))!;
      expect(moved.items.map((i) => i.productId), [sugar, sugar]);
      expect(moved.items.map((i) => i.packageId), [box, null]);
      expect(moved.items.map((i) => i.name), ['sugar', 'sugar']);
      expect((await orders.order(gone))!.items.single.productId, twin);
      expect((await orders.order(done))!.items.single.productId, twin);
      expect(await orders.orderedOpen(), {sugar: 27000});
      final now = await need();
      expect(now.orderedThousandths, 27000);

      final draft = await orders.draftToReceive(open, currencyCode: 'SYP');
      expect(draft.lines.map((l) => l.productId), [sugar, sugar]);
      await purchases.receive(late.copyWith(lines: [late.lines.first]));
      expect(await orders.orderedOpen(), {sugar: 3000});

      // An order another device had made for the one merged away.
      final offline = await orders.save(supplierId: ahmad, lines: [
        want(twin, 4000),
      ]);
      expect((await orders.order(offline))!.items.single.productId, twin);
      expect(await orders.orderedOpen(), {sugar: 7000});
      final into = await orders.draftToReceive(offline, currencyCode: 'SYP');
      expect(into.lines.single.productId, sugar);
      await purchases.receive(into);
      expect(await orders.orderedOpen(), {sugar: 3000});
    });

    test('cards are ordered by the codes that are left', () async {
      final card = await insertProduct(db,
          name: 'Card 10', kind: 'SERVICE', soldFromCodeStock: 1);
      await db.update('products', {'low_stock_threshold': 3},
          where: 'id = ?', whereArgs: [card]);
      final now = (await orders.suggestions(only: {card})).single;
      expect(now.fromCodeStock, isTrue);
      expect(now.orderThousandths, 6000);
      expect(now.daysOut, 0);
    });
  });

  group('AN ORDER', () {
    late int id;
    late PurchaseOrder order;

    setUp(() async {
      await count(sugar, 0, at: ago(3));
      id = await orders.save(
        supplierId: ahmad,
        note: ' by Monday ',
        lines: [
          OrderLine(productId: sugar, name: 'Sugar', qtyThousandths: 10000),
        ],
      );
      order = (await orders.order(id))!;
    });

    test('is kept with a number, moves nothing and owes nothing', () async {
      expect(order.seriesNo, 1);
      expect(order.note, 'by Monday');
      expect(order.state, OrderState.open);
      expect(order.supplierPhone, '0933');
      expect((await db.query('stock_levels')).single['qty_thousandths'], 0);
      expect(await db.query('supplier_transactions'), isEmpty);
      final log = (await db.query('audit_log',
              where: 'action = ?', whereArgs: ['ORDER_SEND']))
          .single;
      expect('${log['details']}', allOf(contains('Ahmad'), contains('"1"')));
      await expectLater(
        orders.save(supplierId: ahmad, lines: const []),
        throwsA(isA<PurchaseException>()),
      );
    });

    test('partial deliveries leave the rest open; a void opens it again; a '
        'correction stays with the order', () async {
      final item = order.items.single.id;
      var draft = await orders.draftToReceive(id, currencyCode: 'SYP');
      expect(draft.supplierId, ahmad);
      expect(draft.lines.single.qtyThousandths, 10000);
      expect(draft.lines.single.orderItemId, item);
      // (Kept on the phone and opened again.)
      draft = PurchaseDraft.decode(draft.encode())!;
      final first = await purchases.receive(draft.copyWith(lines: [
        draft.lines.single.copyWith(qtyThousandths: 4000, priceMinor: () => 5),
      ]));
      order = (await orders.order(id))!;
      expect(order.state, OrderState.partly);
      expect(order.items.single.openThousandths, 6000);
      expect((await orders.orderedOpen())[sugar], 6000);
      expect((await orders.deliveriesOf(id)).map((d) => d.id), [first]);

      final purchase = (await purchases.byId(first))!;
      final fix = await purchases.draftToCorrect(purchase);
      expect(fix.lines.single.orderItemId, item);
      final second = await purchases.receive(PurchaseDraft(
        supplierId: ahmad,
        currencyCode: 'SYP',
        correctsId: first,
        lines: [fix.lines.single.copyWith(qtyThousandths: 5000)],
      ));
      expect((await orders.order(id))!.items.single.openThousandths, 5000);
      await purchases.voidPurchase(second, reason: 'x');
      expect((await orders.order(id))!.state, OrderState.open);
      expect((await orders.orderedOpen())[sugar], 10000);

      // More than was ordered: nothing is open, nothing below zero.
      await receive([line(sugar, 12000, orderItem: item)]);
      order = (await orders.order(id))!;
      expect(order.state, OrderState.received);
      expect(order.items.single.openThousandths, 0);
      expect(await orders.orderedOpen(), isEmpty);
      expect(await orders.cancel(id), isFalse);
      expect(await orders.list(filter: OrderFilter.open), isEmpty);
      expect(await orders.list(), hasLength(1));
      expect(await orders.openCount(), 0);
    });

    test('cancelled once, with its reason; the rest of a partly received one',
        () async {
      await receive([line(sugar, 4000, orderItem: order.items.single.id)]);
      expect(await orders.openCount(), 1);
      expect(await orders.cancel(id, reason: 'too late'), isTrue);
      expect(await orders.cancel(id), isFalse);
      order = (await orders.order(id))!;
      expect(order.state, OrderState.restCancelled);
      expect(order.cancelReason, 'too late');
      expect(await orders.orderedOpen(), isEmpty);
      expect(await orders.openCount(), 0);
      expect(await orders.list(filter: OrderFilter.cancelled), hasLength(1));
    });

    test('a line of another product, or of an order that is gone, is received '
        'without it', () async {
      final tea = await insertProduct(db, name: 'Tea', unitId: unit);
      await receive([
        line(tea, 1000, orderItem: order.items.single.id),
        line(sugar, 1000, orderItem: 999),
      ]);
      expect(
        (await db.query('purchase_items')).map((r) => r['order_item_id']),
        [null, null],
      );
    });

    test('goes with its supplier into another one, and back', () async {
      final basel = await suppliers.save(const Supplier(name: 'Basel'));
      final merge = SupplierMergeRepository(db);
      await merge.merge(keepId: basel, mergeId: ahmad);
      expect((await orders.order(id))!.supplierId, basel);
      expect(await orders.list(supplierId: basel), hasLength(1));
    });

    test('a product that was ordered is switched off, not deleted; whole '
        'packages stay packages, the rest comes by the piece', () async {
      final box = await carton(sugar, 6000);
      final packed = await orders.save(supplierId: ahmad, lines: [
        OrderLine(
          productId: sugar,
          name: 'Sugar',
          packageId: box,
          packageFactorThousandths: 6000,
          unitName: 'box',
          baseUnitName: 'kg',
          qtyThousandths: 2000,
        ),
      ]);
      final item = (await orders.order(packed))!.items.single.id;
      await receive([line(sugar, 6000, orderItem: item)]);
      var left = (await orders.draftToReceive(packed, currencyCode: 'SYP'))
          .lines
          .single;
      expect((left.packageId, left.qtyThousandths), (box, 1000));
      await receive([line(sugar, 1500, orderItem: item)]);
      left = (await orders.draftToReceive(packed, currencyCode: 'SYP'))
          .lines
          .single;
      expect((left.packageId, left.qtyThousandths, left.unitName),
          (null, 4500, 'kg'));
    });
  });

  group('EXPIRES SOON', () {
    test('from purchase lines, less what went back or was voided; the '
        'earliest first; writing it off takes it off the list', () async {
      final soon = DateTime(2027, 1, 10);
      final later = DateTime(2027, 6);
      await count(sugar, 0, at: ago(20));
      await receive([line(sugar, 10000, expires: soon)], at: ago(10));
      final wrong =
          await receive([line(sugar, 5000, expires: soon)], at: ago(9));
      await receive([line(sugar, 8000, expires: later)], at: ago(5));
      await purchases.voidPurchase(wrong, reason: 'x');
      await sold(sugar, 7000, ago(1));
      var lines = await reports.expiring();
      expect(
        lines.map((l) => (l.expiresAt.toLocal(), l.qtyThousandths)),
        [(soon, 3000), (later, 8000)],
      );
      expect(lines.first.valueBaseMinor, isNotNull);
      expect(await reports.expiring(until: soon), hasLength(1));
      await stock.writeOff(
        productId: sugar,
        locationId: place,
        qtyThousandths: 3000,
        reason: WriteOffReason.expired,
      );
      lines = await reports.expiring();
      expect(lines.map((l) => l.qtyThousandths), [8000]);
    });

    test('from a count', () async {
      final date = DateTime(2027, 2);
      final id = await count(sugar, 6000, at: ago(2), expires: date);
      final found = (await reports.expiring()).single;
      expect((found.expiresAt.toLocal(), found.qtyThousandths), (date, 6000));
      await db.transaction(
          (txn) async => (await StockLedger.open(txn))!.uncount(id));
      expect(await reports.expiring(), isEmpty);
    });
  });

  group('THE REPORTS', () {
    test('slow movers: there, and not sold for so long; new goods and sold '
        'ones are not', () async {
      await db.update('products', {'created_at': 1});
      final tea = await insertProduct(db, name: 'Tea', unitId: unit);
      final fresh = await insertProduct(db, name: 'Fresh', unitId: unit);
      await db.update('products', {'created_at': 1, 'cost_minor': 50,
          'cost_currency_code': 'SYP'}, where: 'id = ?', whereArgs: [tea]);
      for (final id in [sugar, tea, fresh]) {
        await count(id, 10000, at: ago(200));
      }
      await sold(sugar, 1000, ago(45));
      var slow = await reports.slow(days: 30);
      expect(slow.map((l) => l.name), ['Tea', 'Sugar']);
      expect(slow.first.valueBaseMinor, 500);
      expect(slow.first.lastSaleAt, isNull);
      expect(slow.last.lastSaleAt, isNotNull);
      slow = await reports.slow(days: 60);
      expect(slow.map((l) => l.name), ['Tea']);
      // Sold before inventory was on: the invoice says so.
      final invoice = await insertInvoice(db, invoiceNo: 77);
      await db.update('invoices',
          {'created_at': ago(5).millisecondsSinceEpoch},
          where: 'id = ?', whereArgs: [invoice]);
      await insertInvoiceItem(db, invoiceId: invoice, productId: tea);
      expect(await reports.slow(days: 60), isEmpty);
    });

    test('purchases by supplier, product and month, less what went back',
        () async {
      await count(sugar, 0, at: ago(20));
      final id = await receive([line(sugar, 10000, price: 30)]);
      await receive([line(sugar, 1000, price: null)]);
      final item = (await purchases.byId(id))!.items.single;
      await purchases.returnGoods(id, {item.id: 2000});
      for (final by in PurchaseGrouping.values) {
        final sum = (await reports.purchases(
                from: ago(1),
                to: DateTime.now().add(const Duration(days: 1)),
                by: by))
            .single;
        expect((sum.boughtBaseMinor, sum.returnedBaseMinor), (300, 60),
            reason: '$by');
        expect((sum.purchases, sum.pricesMissing), (2, 1), reason: '$by');
        if (by == PurchaseGrouping.product) {
          expect(sum.qtyThousandths, 9000);
        }
      }
      expect(
        await reports.purchases(
            from: ago(9), to: ago(8), by: PurchaseGrouping.month),
        isEmpty,
      );
    });

    test('the price history of a product, each against the one before',
        () async {
      await receive([line(sugar, 1000, price: 100)], at: ago(3));
      await receive([line(sugar, 1000, price: 125)], at: ago(2));
      final box = await carton(sugar, 12000);
      await receive(
          [line(sugar, 1000, price: 1200, package: box, factor: 12000)],
          at: ago(1));
      final history = await reports.priceHistory(sugar);
      expect(history.map((p) => p.changeBp), [-2000, 2500, null]);
      expect(history.first.costE6, 100 * 1000000);
      expect(history.first.supplierName, 'Ahmad');
    });

    test('what we owe, by age', () async {
      await count(sugar, 0, at: ago(200));
      await receive([line(sugar, 1000, price: 100)], at: ago(100));
      await receive([line(sugar, 1000, price: 20)], at: ago(40));
      await receive([line(sugar, 1000, price: 3)]);
      final owed = (await reports.owedByAge()).single;
      expect(owed.byAge, [3, 20, 0, 100]);
      expect(owed.totalMinor, 123);
    });

    test('stock on a past day, at the cost of that day', () async {
      await count(sugar, 10000, at: ago(20));
      await receive([line(sugar, 10000, price: 100)], at: ago(10));
      await sold(sugar, 4000, ago(5));
      await receive([line(sugar, 10000, price: 400)], at: ago(2));
      Future<(int, int?)> on(int days) async {
        final past = await reports.onDay(ago(days));
        final line = past.lines.single;
        return (line.qtyThousandths, line.valueBaseMinor);
      }

      expect((await on(15)).$1, 10000);
      expect(await on(8), (20000, 2000));
      expect(await on(4), (16000, 1600));
      final today = await reports.onDay(DateTime.now(), locationId: place);
      expect(today.lines.single.qtyThousandths, 26000);
      expect(today.lines.single.valueBaseMinor, greaterThan(1600 + 3999));
      expect((await reports.onDay(ago(30))).lines, isEmpty);
    });
  });
}
