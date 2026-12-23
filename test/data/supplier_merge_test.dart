import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/purchase_repository.dart';
import 'package:souqi/data/repositories/purchase_switch.dart';
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/data/repositories/supplier_merge_repository.dart';
import 'package:souqi/data/repositories/supplier_repository.dart';
import 'package:souqi/domain/models/purchase.dart';
import 'package:souqi/domain/models/supplier.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// TWO SUPPLIERS THAT ARE ONE (app 2.0.5): what a merge moves, what stays
/// where it was written, and the way back.
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase appDb;
  late Database db;
  late int sugar;
  late int ahmad;
  late int twin;
  late PurchaseRepository purchases;
  late SupplierRepository suppliers;
  late SupplierMergeRepository merges;
  final due = DateTime(2030, 3, 1, 12);

  setUp(() async {
    appDb = await openTestDb();
    db = appDb.db;
    await db.update(
      'currencies',
      {'rate_num': 10000, 'rate_den': 1, 'rate_updated_at': 1},
      where: "code = 'USD'",
    );
    sugar =
        await insertProduct(db, name: 'Sugar', unitId: await insertUnit(db));
    await StockRepository(db).switchOn();
    await PurchaseSwitch(db).on();
    suppliers = SupplierRepository(db);
    purchases = PurchaseRepository(db);
    merges = SupplierMergeRepository(db);
    ahmad = await suppliers.save(const Supplier(name: 'Ahmad Wholesale'));
    twin = await suppliers.save(
      const Supplier(name: 'Ahmad W.', phone: '0933 111 222', deliveryDays: 3),
    );
  });
  tearDown(() => appDb.close());

  Future<int> buy(
    int from,
    int price, {
    String currency = 'SYP',
    int paid = 0,
    DateTime? due,
    int minutesAgo = 5,
  }) =>
      purchases.receive(
        PurchaseDraft(
          supplierId: from,
          currencyCode: currency,
          lines: [
            PurchaseLine(
              productId: sugar,
              name: 'Sugar',
              qtyThousandths: 1000,
              priceMinor: price,
            ),
          ],
          dueAt: due,
          purchasedAt: DateTime.now().subtract(Duration(minutes: minutesAgo)),
          payment: paid == 0 ? null : PurchasePayment(amountMinor: paid),
        ),
      );

  Future<Map<String, int>> owed(int id) async => {
        for (final one in await suppliers.balancesOf(id))
          one.currencyCode: one.minor,
      };

  Future<int?> supplierOf(int purchase) async => (await db.query(
        'purchases',
        where: 'id = ?',
        whereArgs: [purchase],
      ))
          .single['supplier_id'] as int?;

  Future<void> merge() => merges.merge(keepId: ahmad, mergeId: twin);

  test('balances of every currency, purchases and facts move; "to pay" says '
      'the same bills with their days', () async {
    await buy(ahmad, 700);
    final half = await buy(twin, 5000, paid: 2000, due: due, minutesAgo: 9);
    final dollars = await buy(twin, 1500, currency: 'USD');
    final before = await suppliers.owed();
    List<(String, int, DateTime?)> bills(List<ToPay> of) => [
          for (final bill in of)
            (bill.currencyCode, bill.unpaidMinor, bill.dueAt?.toUtc()),
        ]..sort((a, b) => a.$2.compareTo(b.$2));
    final billsBefore = bills(await suppliers.toPay());

    await merge();

    expect(await owed(twin), isEmpty);
    expect(await owed(ahmad), {'SYP': 3700, 'USD': 1500});
    expect(
      [for (final one in await suppliers.owed()) (one.currencyCode, one.minor)],
      [for (final one in before) (one.currencyCode, one.minor)],
    );
    expect(bills(await suppliers.toPay()), billsBefore);
    expect(await supplierOf(half), ahmad);
    expect(await supplierOf(dollars), ahmad);
    expect(await suppliers.unpaidOfPurchase(half), 3000);
    expect(await suppliers.unpaidOfPurchase(dollars), 1500);
    final kept = (await suppliers.byId(ahmad))!;
    expect((kept.name, kept.phone, kept.deliveryDays),
        ('Ahmad Wholesale', '0933 111 222', 3));
    expect((await suppliers.byId(twin))!.isActive, isFalse);
    // A row is never pointed at another supplier.
    final paid = (await db.query(
      'supplier_transactions',
      where: "type = 'PAYMENT'",
    ))
        .single;
    expect(paid['supplier_id'], twin);
  });

  test('undo puts everything back; what happened on the kept account since '
      'stays there', () async {
    final old = await buy(twin, 5000, due: due);
    await merge();
    final since = await buy(ahmad, 900);
    await suppliers.pay(
      supplierId: ahmad,
      amountMinor: 400,
      currencyCode: 'SYP',
    );

    await merges.undo(twin);

    expect(await owed(twin), {'SYP': 5000});
    expect(await owed(ahmad), {'SYP': 500});
    expect(await supplierOf(old), twin);
    expect(await supplierOf(since), ahmad);
    expect((await suppliers.byId(ahmad))!.phone, isNull);
    expect((await suppliers.byId(twin))!.isActive, isTrue);
    expect((await merges.infoOf(ahmad)).isEmpty, isTrue);
    // And it can be merged again.
    await merge();
    expect(await owed(ahmad), {'SYP': 5500});
    expect(await owed(twin), isEmpty);
  });

  test('a purchase from before the merge is voided and corrected on the kept '
      'account', () async {
    final first = await buy(twin, 5000);
    final second = await buy(twin, 800, paid: 800);
    await merge();
    await purchases.voidPurchase(first, reason: 'wrong');
    expect(await owed(ahmad), isEmpty);
    expect(await owed(twin), isEmpty);

    final draft = await purchases.draftToCorrect((await purchases.byId(second))!);
    expect(draft.supplierId, ahmad);
    expect(draft.payment?.amountMinor, 800);
    await purchases.receive(draft);
    expect(await owed(ahmad), isEmpty);
    expect(await owed(twin), isEmpty);
  });

  test('a supplier that owes the shop is moved the other way round', () async {
    await suppliers.pay(
      supplierId: twin,
      amountMinor: 600,
      currencyCode: 'SYP',
    );
    await merge();
    expect(await owed(ahmad), {'SYP': -600});
    await merges.undo(twin);
    expect(await owed(twin), {'SYP': -600});
    expect(await owed(ahmad), isEmpty);
  });

  test('refused: itself, the built-in one, twice, into a merged one; undo of '
      'nothing and of a merge whose kept one was merged on', () async {
    Matcher refused(SupplierMergeRefusal reason) => throwsA(
          isA<SupplierMergeException>()
              .having((it) => it.reason, 'reason', reason),
        );
    final cash = (await db.query('suppliers', where: 'is_cash = 1'))
        .single['id']! as int;
    final third = await suppliers.save(const Supplier(name: 'Third'));
    await expectLater(merges.merge(keepId: ahmad, mergeId: ahmad),
        refused(SupplierMergeRefusal.same));
    await expectLater(merges.merge(keepId: ahmad, mergeId: cash),
        refused(SupplierMergeRefusal.cash));
    await expectLater(
        merges.undo(twin), refused(SupplierMergeRefusal.notMerged));
    await merge();
    await expectLater(merge(), refused(SupplierMergeRefusal.alreadyMerged));
    await expectLater(merges.merge(keepId: twin, mergeId: third),
        refused(SupplierMergeRefusal.keptIsMerged));
    await merges.merge(keepId: third, mergeId: ahmad);
    await expectLater(
        merges.undo(twin), refused(SupplierMergeRefusal.keptIsMerged));
    await merges.undo(ahmad);
    await merges.undo(twin);
    expect((await suppliers.byId(twin))!.isActive, isTrue);
  });
}
