import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/average_costs.dart';
import 'package:souqi/data/repositories/cost_change_repository.dart';
import 'package:souqi/data/repositories/daily_summary_repository.dart';
import 'package:souqi/data/repositories/product_group_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/profit_repository.dart';
import 'package:souqi/data/repositories/purchase_repository.dart';
import 'package:souqi/data/repositories/purchase_switch.dart';
import 'package:souqi/data/repositories/sale_costing.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/stock_ledger.dart';
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/data/repositories/supplier_repository.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/domain/models/cost_change.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/product.dart' show ProductKind;
import 'package:souqi/domain/models/product_group.dart';
import 'package:souqi/domain/models/purchase.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/domain/models/stock.dart';
import 'package:souqi/domain/models/supplier.dart';
import 'package:souqi/domain/models/voucher.dart' show AuditAction;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// RECEIVING GOODS (app 2.0.1, docs/inventory-design.md §7, §8): what a
/// purchase moves, costs and owes; voiding, correcting and returning; the
/// moving average against its definition; the switch.
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase appDb;
  late Database db;
  late int unit;
  late int sugar;
  late int supplier;
  late PurchaseRepository purchases;
  late SupplierRepository suppliers;
  late StockRepository stock;
  late int place;

  DateTime ago(int minutes) =>
      DateTime.now().subtract(Duration(minutes: minutes));

  setUp(() async {
    appDb = await openTestDb();
    db = appDb.db;
    await db.update(
      'currencies',
      {'rate_num': 10000, 'rate_den': 1, 'rate_updated_at': 1},
      where: "code = 'USD'",
    );
    unit = await insertUnit(db);
    sugar = await insertProduct(db, name: 'Sugar', unitId: unit);
    stock = StockRepository(db);
    await stock.switchOn();
    await PurchaseSwitch(db).on();
    place = (await stock.here())!.id;
    suppliers = SupplierRepository(db);
    purchases = PurchaseRepository(db);
    supplier = await suppliers.save(const Supplier(name: 'Ahmad Wholesale'));
  });
  tearDown(() => appDb.close());

  PurchaseLine line(
    int product,
    int qty, {
    int? price,
    int? factor,
    int free = 0,
    int? shelf,
    bool perPiece = false,
    int discount = 0,
  }) =>
      PurchaseLine(
        productId: product,
        name: 'P$product',
        qtyThousandths: qty * 1000,
        freeThousandths: free * 1000,
        packageFactorThousandths: factor == null ? null : factor * 1000,
        priceMinor: price,
        pricePerPiece: perPiece,
        discountMinor: discount,
        shelfThousandths: shelf == null ? null : shelf * 1000,
      );

  PurchaseDraft draft(
    List<PurchaseLine> lines, {
    String currency = 'SYP',
    int? from,
    int transport = 0,
    bool elsewhere = false,
    int discount = 0,
    int tax = 0,
    bool taxInCost = true,
    PurchasePayment? payment,
    DateTime? at,
    int? corrects,
    String? docNo,
  }) =>
      PurchaseDraft(
        supplierId: from ?? supplier,
        supplierDocNo: docNo,
        currencyCode: currency,
        lines: lines,
        transportMinor: transport,
        transportElsewhere: elsewhere,
        discountMinor: discount,
        taxMinor: tax,
        taxInCost: taxInCost,
        payment: payment,
        purchasedAt: at,
        correctsId: corrects,
      );

  Future<double?> average([int? product]) async {
    final now = await db.query(
      'stock_costs',
      where: 'product_id = ?',
      whereArgs: [product ?? sugar],
    );
    final value = now.isEmpty ? null : now.first['average_e6'] as int?;
    return value == null ? null : value / 1000000;
  }

  Future<int> inStock([int? product]) async {
    final rows = await db.query(
      'stock_levels',
      where: 'product_id = ?',
      whereArgs: [product ?? sugar],
    );
    return rows.isEmpty ? 0 : (rows.first['qty_thousandths']! as int) ~/ 1000;
  }

  Future<void> count(int qty, {int? product}) => stock.count(
        productId: product ?? sugar,
        locationId: place,
        countedThousandths: qty * 1000,
      );

  group('what a purchase costs (§7.4)', () {
    test('free goods, a share of the transport: 88.20 for 132 pieces', () async {
      final tea = await insertProduct(db, name: 'Tea', unitId: unit);
      final id = await purchases.receive(draft(
        [
          line(sugar, 10, free: 1, factor: 12, price: 840),
          line(tea, 1, price: 11600),
        ],
        currency: 'USD',
        transport: 1000,
      ));
      final saved = (await purchases.byId(id))!;
      expect(saved.items.first.costTotalMinor, 8820);
      expect(saved.items.first.baseThousandths, 132000);
      expect(saved.totalMinor, 21000);
      expect(
        saved.items.fold(0, (sum, item) => sum + item.costTotalMinor!),
        21000,
      );
      expect(await inStock(), 132);
      // Kept in the currency it was bought in: 66.8182 cents each.
      expect(await average(), closeTo(66.818182, 0.000001));
      // …and a sale of one carton costs 12 of them, in the base currency.
      final cost = await SaleCosting.costOf(db, sugar);
      expect(cost.currencyCode, 'USD');
    });

    test('a discount, a tax that is part of the cost and one that is not',
        () async {
      final first = await purchases.receive(
        draft([line(sugar, 10, price: 100)], discount: 100, tax: 90),
      );
      expect((await purchases.byId(first))!.items.single.costTotalMinor, 990);
      expect((await purchases.byId(first))!.totalMinor, 990);
      final second = await purchases.receive(draft(
        [line(sugar, 10, price: 100)],
        tax: 180,
        taxInCost: false,
      ));
      expect((await purchases.byId(second))!.items.single.costTotalMinor, 1000);
      expect((await purchases.byId(second))!.totalMinor, 1180);
    });

    test('a price per piece of a carton line', () {
      final carton = line(sugar, 2, price: 7, factor: 12, perPiece: true);
      expect(carton.totalMinor, 168);
      expect(carton.unitPriceMinor, 84);
      expect(carton.baseThousandths, 24000);
    });
  });

  group('the moving average (§7.3)', () {
    test('the table of the design', () async {
      await count(100);
      await ProductRepository(db)
          .setCost(sugar, costMinor: 10000, currencyCode: 'SYP');
      await purchases.receive(draft([line(sugar, 50, price: 13000)]));
      expect(await average(), 11000);
      await stock.writeOff(
        productId: sugar,
        locationId: place,
        qtyThousandths: 50000,
        reason: WriteOffReason.damaged,
      );
      expect(await average(), 11000);
      await purchases.receive(draft([line(sugar, 100, price: 12000)]));
      expect(await average(), 11500);
      expect(await inStock(), 200);
    });

    test('a purchase without a price brings goods and leaves the cost',
        () async {
      await count(10);
      await ProductRepository(db)
          .setCost(sugar, costMinor: 500, currencyCode: 'SYP');
      final id = await purchases.receive(draft([line(sugar, 10)]));
      expect(await average(), isNull);
      expect(await inStock(), 20);
      expect((await purchases.byId(id))!.pricesMissing, isTrue);
      expect(await purchases.pricesMissingCount(), 1);
      expect(await suppliers.balancesOf(supplier), isEmpty);
      // The prices come later: corrected, dated like it.
      final again = await purchases.draftToCorrect((await purchases.byId(id))!);
      await purchases.receive(again.copyWith(
        lines: [again.lines.single.copyWith(priceMinor: () => 700)],
      ));
      expect(await average(), 600);
      expect(await inStock(), 20);
      expect(await purchases.pricesMissingCount(), 0);
      expect(await suppliers.balancesOf(supplier),
          [const MoneyOf('SYP', 7000)]);
    });

    test('one step of the formula is what reading everything back gives — '
        'random purchases, voids, returns, counts and costs', () async {
      for (var seed = 1; seed <= 12; seed++) {
        final random = Random(seed);
        final product =
            await insertProduct(db, name: 'R$seed', unitId: unit);
        final made = <int>[];
        for (var step = 0; step < 14; step++) {
          switch (random.nextInt(7)) {
            case 0 || 1 || 2:
              made.add(await purchases.receive(draft(
                [
                  line(
                    product,
                    1 + random.nextInt(40),
                    price: random.nextInt(8) == 0
                        ? null
                        : 1 + random.nextInt(9000),
                    free: random.nextInt(3),
                  ),
                ],
                currency: random.nextInt(4) == 0 ? 'USD' : 'SYP',
                transport: random.nextInt(2) * random.nextInt(500),
                at: random.nextInt(3) == 0 ? ago(random.nextInt(500)) : null,
              )));
            case 3:
              if (made.isEmpty) continue;
              final id = made[random.nextInt(made.length)];
              if (await purchases.blockerOf(id) != null) continue;
              await purchases.voidPurchase(id, reason: 'wrong');
            case 4:
              if (made.isEmpty) continue;
              final id = made[random.nextInt(made.length)];
              final of = (await purchases.byId(id))!;
              final left = of.items.single.returnableThousandths;
              if (of.isVoided || left < 1000) continue;
              await purchases.returnGoods(id, {of.items.single.id: 1000});
            case 5:
              await count(random.nextInt(60), product: product);
            case 6:
              await ProductRepository(db).setCost(
                product,
                costMinor: 1 + random.nextInt(5000),
                currencyCode: 'SYP',
              );
          }
          final kept = await db.query(
            'stock_costs',
            where: 'product_id = ?',
            whereArgs: [product],
          );
          final real = await AverageCosts.of(db, product);
          final why = 'seed $seed step $step';
          if (kept.isNotEmpty) {
            expect(kept.single['stale'], 0, reason: why);
            expect(kept.single['average_e6'], real.averageE6, reason: why);
            expect(kept.single['cost_currency_code'], real.currencyCode,
                reason: why);
          } else {
            expect(real.averageE6, isNull, reason: why);
          }
          // The stock is the sum of what moved.
          final sum = await db.rawQuery(
            'SELECT COALESCE(SUM(qty_thousandths), 0) AS n '
            'FROM stock_movements WHERE product_id = ?',
            [product],
          );
          expect(await inStock(product), (sum.single['n']! as int) ~/ 1000,
              reason: why);
        }
      }
      // All of them read at once (app 2.0.6, stock on a past day): the same.
      final all = [
        for (final row in await db.query('products', columns: ['id']))
          row['id']! as int,
      ];
      final together = await AverageCosts.at(
        db,
        all,
        DateTime.now().add(const Duration(days: 1)),
        since: await AverageCosts.since(db),
      );
      expect(together, isNotEmpty);
      for (final id in all) {
        final alone = await AverageCosts.of(db, id);
        expect(together[id]?.averageE6, alone.averageE6, reason: 'product $id');
        expect(together[id]?.currencyCode,
            alone.averageE6 == null ? isNull : alone.currencyCode,
            reason: 'product $id');
      }
    });

    test('changed costs, with the price that keeps the margin', () async {
      await count(10);
      await ProductRepository(db)
          .setCost(sugar, costMinor: 1000, currencyCode: 'SYP');
      await db.update('products', {'price_minor': 1500});
      final id = await purchases.receive(draft([line(sugar, 10, price: 1200)]));
      final changed = (await purchases.changedCosts(id)).single;
      expect(changed.oldCostE6, 1000 * 1000000);
      expect(changed.newCostE6, 1100 * 1000000);
      expect(changed.suggestedMinor, 1650);
      final same = await purchases.receive(draft([line(sugar, 1, price: 1100)]));
      expect(await purchases.changedCosts(same), isEmpty);
    });
  });

  group('putting it right (§8.3)', () {
    test('a void takes back the goods, the debt and the money', () async {
      final id = await purchases.receive(draft(
        [line(sugar, 10, price: 100)],
        payment: const PurchasePayment(amountMinor: 400),
      ));
      expect(await suppliers.balancesOf(supplier), [const MoneyOf('SYP', 600)]);
      await purchases.voidPurchase(id, reason: 'wrong');
      expect(await suppliers.balancesOf(supplier), isEmpty);
      expect(await inStock(), 0);
      expect(await average(), isNull);
      expect(
        () => purchases.voidPurchase(id, reason: 'again'),
        throwsA(isA<PurchaseException>()
            .having((e) => e.why, 'why', PurchaseBlocker.alreadyVoided)),
      );
    });

    test('a correction: one number more, the same day, the payment stays',
        () async {
      final at = ago(60 * 24 * 3);
      final id = await purchases.receive(draft(
        [line(sugar, 10, price: 100)],
        payment: const PurchasePayment(amountMinor: 400),
        at: at,
      ));
      final old = (await purchases.byId(id))!;
      final again = await purchases.draftToCorrect(old);
      expect(again.payment!.amountMinor, 400);
      final next = await purchases.receive(
        again.copyWith(lines: [line(sugar, 12, price: 100)]),
        correctionReason: 'two more',
      );
      final corrected = (await purchases.byId(next))!;
      expect(corrected.purchasedAt, old.purchasedAt);
      expect(corrected.correctsId, id);
      expect(corrected.seriesNo, old.seriesNo + 1);
      expect(await purchases.correctedBy(id), next);
      expect((await purchases.byId(id))!.isVoided, isTrue);
      expect(await inStock(), 12);
      expect(await suppliers.balancesOf(supplier), [const MoneyOf('SYP', 800)]);
      final payments = await db.query('supplier_transactions',
          where: "type = 'PAYMENT'");
      expect(payments, hasLength(1));
      // Corrected once more, and then voided: everything is undone.
      final last = await purchases.draftToCorrect(corrected);
      expect(last.payment!.amountMinor, 400);
      final third = await purchases.receive(
        last.copyWith(payment: () => const PurchasePayment(amountMinor: 500)),
      );
      expect(await suppliers.balancesOf(supplier), [const MoneyOf('SYP', 700)]);
      await purchases.voidPurchase(third, reason: 'never came');
      expect(await suppliers.balancesOf(supplier), isEmpty);
      expect(await inStock(), 0);
    });

    test('goods that go back: up to what came, the shares add up', () async {
      final id = await purchases.receive(draft(
        [line(sugar, 3, price: 100)],
        discount: 100,
      ));
      final item = (await purchases.byId(id))!.items.single;
      var total = 0;
      for (var i = 0; i < 3; i++) {
        final back = await purchases.returnGoods(id, {item.id: 1000});
        total += (await purchases.returnById(back))!.totalMinor;
      }
      expect(total, 200);
      expect(await suppliers.balancesOf(supplier), isEmpty);
      expect(await inStock(), 0);
      expect(await purchases.blockerOf(id), PurchaseBlocker.hasReturns);
      expect(
        () => purchases.returnGoods(id, {item.id: 1000}),
        throwsA(isA<PurchaseException>()
            .having((e) => e.why, 'why', PurchaseBlocker.tooMuch)),
      );
    });

    test('the money of a return: into the drawer, the rest off the debt',
        () async {
      final id = await purchases.receive(
        draft([line(sugar, 10, price: 100)]),
      );
      final item = (await purchases.byId(id))!.items.single;
      await purchases.returnGoods(id, {item.id: 4000}, cashMinor: 150);
      expect(await suppliers.balancesOf(supplier), [const MoneyOf('SYP', 750)]);
    });
  });

  group('the cash purchase', () {
    Future<int> cash() => PurchaseSwitch.makeCashSupplier(db);

    test('is paid in full, and its account is always empty', () async {
      final id = await cash();
      expect(
        () => purchases.receive(draft([line(sugar, 1, price: 100)], from: id)),
        throwsA(isA<PurchaseException>()
            .having((e) => e.why, 'why', PurchaseBlocker.cashMustBePaid)),
      );
      final made = await purchases.receive(draft(
        [line(sugar, 1, price: 100)],
        from: id,
        payment: const PurchasePayment(amountMinor: 100),
      ));
      expect(await suppliers.balancesOf(id), isEmpty);
      final item = (await purchases.byId(made))!.items.single;
      await purchases.returnGoods(made, {item.id: 1000}, cashMinor: 100);
      expect(await suppliers.balancesOf(id), isEmpty);
    });

    test('transport paid to somebody else is part of the cost, and not of '
        'what the supplier is owed', () async {
      final id = await purchases.receive(draft(
        [line(sugar, 10, price: 100)],
        transport: 50,
        elsewhere: true,
      ));
      final saved = (await purchases.byId(id))!;
      expect(saved.totalMinor, 1000);
      expect(saved.transportElsewhere, isTrue);
      expect(await average(), 105);
      expect(await suppliers.balancesOf(supplier), [const MoneyOf('SYP', 1000)]);
      expect(await suppliers.balancesOf(await cash()), isEmpty);
      await purchases.voidPurchase(id, reason: 'wrong');
      expect(
        (await db.rawQuery(
          'SELECT SUM(amount_minor * direction) AS n '
          'FROM supplier_transactions',
        ))
            .single['n'],
        0,
      );
    });
  });

  group('what is owed (§8.4)', () {
    test('per currency; the oldest is paid first; both amounts are kept',
        () async {
      await purchases.receive(
          draft([line(sugar, 10, price: 100)], at: ago(3000)));
      await purchases.receive(draft([line(sugar, 1, price: 5000)],
          currency: 'USD', at: ago(2000)));
      final last = await purchases.receive(
          draft([line(sugar, 5, price: 100)], at: ago(1000)));
      final paid = await suppliers.pay(
        supplierId: supplier,
        amountMinor: 2500,
        currencyCode: 'USD',
        paidMinor: 250000,
        paidCurrencyCode: 'SYP',
      );
      expect(paid.receiptSeriesNo, 1);
      await suppliers.pay(
          supplierId: supplier, amountMinor: 1200, currencyCode: 'SYP');
      expect(await suppliers.balancesOf(supplier), [
        const MoneyOf('SYP', 300),
        const MoneyOf('USD', 2500),
      ]);
      final open = await suppliers.toPay();
      expect(open.map((o) => (o.currencyCode, o.unpaidMinor)),
          [('USD', 2500), ('SYP', 300)]);
      expect(await suppliers.unpaidOfPurchase(last), 300);
      await suppliers.reverse(paid.id, reason: 'typed twice');
      expect((await suppliers.balancesOf(supplier)).last,
          const MoneyOf('USD', 5000));
      await expectLater(suppliers.reverse(paid.id, reason: 'x'),
          throwsA(isA<SupplierEntryException>()));
      final statement = await suppliers.statement(supplier);
      expect(statement.parts.map((p) => (p.currencyCode, p.closingMinor)),
          [('SYP', 300), ('USD', 5000)]);
    });
  });

  test('the same number on the supplier\'s paper is found', () async {
    final id =
        await purchases.receive(draft([line(sugar, 1, price: 1)], docNo: '77'));
    expect(
      (await purchases.sameDelivery(supplierId: supplier, supplierDocNo: ' 77'))
          ?.id,
      id,
    );
    expect(
      await purchases.sameDelivery(
          supplierId: supplier, supplierDocNo: '77', exceptId: id),
      isNull,
    );
  });

  test('"in the shop before" counts the shelf as it was', () async {
    await purchases.receive(draft([line(sugar, 10, price: 100, shelf: 7)]));
    expect(await inStock(), 17);
    final items = await stock.list(locationId: place);
    expect(items.single.stock.isCounted, isTrue);
  });

  test('a draft is kept and comes back as it was', () async {
    final before = draft(
      [line(sugar, 2, price: 7, factor: 12, perPiece: true, shelf: 3)],
      payment: const PurchasePayment(amountMinor: 5, method: PaymentMethod.transfer),
    );
    final id = await purchases.saveDraft(before);
    expect(await purchases.saveDraft(before, id: id), id);
    final kept = (await purchases.drafts()).single;
    expect(kept.draft.encode(), before.encode());
    await purchases.receive(kept.draft, draftId: id);
    expect(await purchases.drafts(), isEmpty);
  });

  group('the switch', () {
    test('off: the averages become the products\' own cost, and nothing else '
        'is left of them', () async {
      await purchases.receive(draft([line(sugar, 3, price: 100)]));
      await PurchaseSwitch(db).off();
      expect(await average(), isNull);
      final product = (await db.query('products')).single;
      expect(product['cost_minor'], 100);
      expect(
        () => purchases.receive(draft([line(sugar, 3, price: 100)])),
        throwsStateError,
      );
      // On again: it starts from there, the old deliveries say nothing.
      await Future<void>.delayed(const Duration(milliseconds: 3));
      await PurchaseSwitch(db).on();
      expect(await average(), isNull);
      await purchases.receive(draft([line(sugar, 3, price: 200)]));
      expect(await average(), 150);
    });

    test('stock off and on again: purchases go with it', () async {
      await purchases.receive(draft([line(sugar, 3, price: 100)]));
      await stock.switchOff();
      expect(await PurchaseSwitch.isOn(db), isFalse);
      expect((await db.query('products')).single['cost_minor'], 100);
      await stock.switchOn();
      expect(await PurchaseSwitch.isOn(db), isTrue);
      expect(await average(), isNull);
    });
  });

  group('a cost set by hand', () {
    // Found while looking at chaos seed 26010.
    test('the owner puts a lost cost back from the review list: the average '
        'starts from it again', () async {
      await ProductRepository(db)
          .setCost(sugar, costMinor: 100, currencyCode: 'SYP');
      await purchases.receive(draft([line(sugar, 10, price: 200, shelf: 10)]));
      expect(await average(), 150);
      final uuid = (await db.rawQuery(
        'SELECT lower(hex(uuid)) AS u FROM products WHERE id = ?',
        [sugar],
      ))
          .single['u'];
      // (Only a main device asks.)
      await db.update('local_state', {'role': 'H'}, where: 'id = 1');
      final question = await AuditRepository(db).log(
        AuditAction.syncConflict,
        details: {
          'table': 'products',
          'row': uuid,
          'lost': {'cost_minor': 300},
        },
      );
      await ReviewList.open(db, question);
      final review = ReviewList(db);
      final asked = (await review.items())
          .singleWhere((l) => l.action == AuditAction.syncConflict.db);
      expect(await review.restore(asked), ReviewRestore.done);
      expect(await average(), 250);
    });

    test('typed by the package (app 2.0.5): the carton costs exactly what was '
        'typed, its pieces a twelfth', () async {
      await purchases.receive(draft([line(sugar, 24, price: 90)]));
      await ProductRepository(db).setCost(
        sugar,
        costMinor: 1000,
        currencyCode: 'SYP',
        reason: 'price list',
        package: (name: 'Carton', factorThousandths: 12000),
      );
      final entry =
          (await db.query('stock_movements', where: "type = 'COST'")).single;
      expect(entry['unit_cost_e6'], 83333333);
      final cost = await SaleCosting.costOf(db, sugar);
      expect(cost.costMinor, 83);
      expect(
        packageCostMinorOf(cost.averageE6!, factorThousandths: 12000),
        1000,
      );
      // A line of three cartons: worked out from the average itself.
      final costing = await SaleCosting.load(db, baseCurrencyCode: 'SYP');
      final snapshot = await costing.forLine(
        db,
        productId: sugar,
        item: const InvoiceItem(
          productName: 'Sugar',
          packageId: 1,
          kind: ProductKind.goods,
          qtyThousandths: 3000,
          baseQtyThousandths: 36000,
          origUnitPriceMinor: 1500,
          origCurrencyCode: 'SYP',
          origRate: RateFraction.one,
          unitPriceMinor: 1500,
          lineTotalMinor: 4500,
        ),
      );
      expect(snapshot!.baseMinor, 3000);
      final said = (await AuditRepository(db).list())
          .firstWhere((entry) => entry.action == AuditAction.costSet.db);
      expect(said.details['package'], 'Carton');
      expect(said.details['cash_amount'], 1000);
    });

    test('a product with an average gets an entry; a bulk change too, and it '
        'is taken back', () async {
      await purchases.receive(draft([line(sugar, 10, price: 1000)]));
      await ProductRepository(db)
          .setCost(sugar, costMinor: 900, currencyCode: 'SYP', reason: 'typo');
      expect(await average(), 900);
      final changes = CostChangeRepository(db);
      final plan = await changes.preview(
        basisPoints: 1000,
        rounding: PriceRounding.none,
        scope: PriceChangeScope.all,
      );
      expect(plan.lines.single.oldPriceMinor, 900);
      expect(plan.lines.single.newPriceMinor, 990);
      expect(await changes.apply(plan), 1);
      expect(await average(), 990);
      expect((await db.query('products')).single['cost_minor'], isNull);
      final undone = await changes.undoLast();
      expect(undone!.restored, 1);
      expect(await average(), 900);
    });
  });

  group('losses and the check (§7.5)', () {
    test('what is missing is lost; a first count is not; the rest is said as '
        'cost differences', () async {
      final from = ago(60);
      await ProductRepository(db)
          .setCost(sugar, costMinor: 10000, currencyCode: 'SYP');
      await count(100);
      await purchases.receive(draft([line(sugar, 50, price: 13000)]));
      await count(149);
      await stock.writeOff(
        productId: sugar,
        locationId: place,
        qtyThousandths: 2000,
        reason: WriteOffReason.damaged,
      );
      final lost = await ProfitRepository(db)
          .losses([(from: from, to: ago(-60)), (from: ago(90), to: from)]);
      expect(lost, [3 * 11000, 0]);
      // Twenty more had been sold at the old cost, before the delivery.
      final invoice =
          await insertInvoice(db, invoiceNo: 5, createdAt: DateTime.now());
      final item = await insertInvoiceItem(db,
          invoiceId: invoice, productId: sugar, qtyThousandths: 20000);
      await db.update('invoice_items', {'cost_base_minor': 200000},
          where: 'id = ?', whereArgs: [item]);
      await (await StockLedger.open(db))!.sold(invoice, locationId: place);
      final check = (await stock.costCheck(locationId: place))!;
      expect(check.openingBaseMinor, 1000000);
      expect(check.purchasesBaseMinor, 650000);
      expect(check.salesBaseMinor, 200000);
      expect(check.lossesBaseMinor, 33000);
      expect(check.nowBaseMinor, 127 * 11000);
      expect(check.differenceBaseMinor, -20000);
    });

    test('nothing at all while purchases are off', () async {
      await PurchaseSwitch(db).off();
      expect(await stock.costCheck(locationId: place), isNull);
    });
  });

  group('product groups', () {
    test('made once, renamed, switched off; products in and out', () async {
      final groups = ProductGroupRepository(db);
      final drinks = await groups.create('Drinks');
      expect(await groups.create(' drinks '), drinks);
      final dairy = await groups.create('Dairy');
      expect(() => groups.rename(dairy, 'DRINKS'),
          throwsA(isA<ProductGroupTakenException>()));
      await groups.rename(drinks, 'Cold drinks');
      // The name is free again: another group, not the renamed one.
      expect(await groups.create('Drinks'), isNot(drinks));
      expect(await groups.assign([sugar], drinks), 1);
      expect(await groups.assign([sugar], drinks), 0);
      final products = ProductRepository(db);
      expect((await products.list(groupId: drinks)).single.id, sugar);
      expect(await products.list(groupId: dairy), isEmpty);
      expect(await products.list(groupId: ProductRepository.withoutGroup),
          isEmpty);
      // Saving the product does not touch its group.
      await products.update((await products.getById(sugar))!);
      expect((await products.getById(sugar))!.groupId, drinks);
      expect((await groups.list()).first.products, 1);
      await groups.setActive(drinks, active: false);
      expect((await groups.list()).any((g) => g.id == drinks), isFalse);
      expect((await groups.list(all: true)).last.id, drinks);
      expect((await stock.progress(locationId: place, groupId: dairy)).products,
          0);
      expect(await stock.list(locationId: place, groupId: drinks),
          hasLength(1));
    });
  });

  group('the drawer (§8.4)', () {
    late ShiftRepository shifts;

    setUp(() => shifts = ShiftRepository(db));

    Future<int> expected(int shift, [String currency = 'SYP']) async =>
        [
          for (final cash in (await shifts.byId(shift))!.cash)
            if (cash.currencyCode == currency) cash.expectedMinor,
        ].firstOrNull ??
        0;

    test('what suppliers are paid leaves the open shift, in the currency it '
        'was handed over in; money that comes back goes in', () async {
      final shift = (await shifts.open(openingMinor: {'SYP': 500000})).id;
      // From the drawer, from the bank, dollars paid with pounds.
      final id = await purchases.receive(draft(
        [line(sugar, 10, price: 10000)],
        payment: const PurchasePayment(amountMinor: 40000),
      ));
      expect(await expected(shift), 460000);
      await suppliers.pay(
        supplierId: supplier,
        amountMinor: 10000,
        currencyCode: 'SYP',
        fromDrawer: false,
      );
      expect(await expected(shift), 460000);
      await suppliers.adjust(
        supplierId: supplier,
        signedMinor: 500,
        currencyCode: 'USD',
        opening: true,
      );
      await suppliers.pay(
        supplierId: supplier,
        amountMinor: 500,
        currencyCode: 'USD',
        paidMinor: 51000,
        paidCurrencyCode: 'SYP',
      );
      expect(await expected(shift), 409000);
      expect(await expected(shift, 'USD'), 0);

      final bought = (await purchases.byId(id))!;
      await purchases.returnGoods(
        id,
        {bought.items.single.id: 2000},
        cashMinor: 5000,
      );
      expect(await expected(shift), 414000);

      final closed = await shifts.close(
        shift,
        counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 414000)],
      );
      final pounds = closed.cash.firstWhere((c) => c.currencyCode == 'SYP');
      expect(pounds.differenceMinor, 0);
      expect(pounds.flow.suppliersMinor, 86000);

      // The day: the same money, and the same on the Z report.
      final day = await DailySummaryRepository(db)
          .forDay(DateTime.now(), withProfit: false);
      expect(day.cashSuppliersBaseMinor, 86000);
      expect(day.expectedCashBaseMinor, -86000);
      expect((await shifts.byId(shift))!.cash.first.flow.suppliersMinor, 86000,
          reason: 'the closed report keeps it');
    });

    test('a purchase paid in one shift and voided in the next gives the money '
        'back to the next one', () async {
      final first = (await shifts.open(openingMinor: {'SYP': 100000})).id;
      final id = await purchases.receive(draft(
        [line(sugar, 1, price: 30000)],
        payment: const PurchasePayment(amountMinor: 30000),
      ));
      await shifts.close(
        first,
        counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 70000)],
      );
      final second = (await shifts.open(openingMinor: {'SYP': 70000})).id;
      await purchases.voidPurchase(id, reason: 'twice');
      expect(await expected(second), 100000);
      expect(await expected(first), 70000);
    });

    test('voided in its own shift: nothing left the drawer', () async {
      final shift = (await shifts.open(openingMinor: {'SYP': 100000})).id;
      final id = await purchases.receive(draft(
        [line(sugar, 1, price: 30000)],
        payment: const PurchasePayment(amountMinor: 30000),
      ));
      await purchases.voidPurchase(id, reason: 'twice');
      expect(await expected(shift), 100000);
    });
  });

  test('with purchases off a sale costs what the product says', () async {
    await PurchaseSwitch(db).off();
    await ProductRepository(db)
        .setCost(sugar, costMinor: 70, currencyCode: 'SYP');
    expect((await SaleCosting.costOf(db, sugar)).costMinor, 70);
    expect(
      await SettingsRepository(db).getBool(SettingsKeys.purchasesEnabled),
      isFalse,
    );
  });
}
