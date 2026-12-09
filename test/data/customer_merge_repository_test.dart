import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/core/utils/due_dates.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/customer_merge_repository.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/invoice_correction_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../sync/cust_kit.dart';
import 'db_test_utils.dart';

/// MERGING TWO CUSTOMERS (app 1.4.3) on one device: what moves, how the
/// balance moves (a pair of ledger entries — never a re-pointed row), what
/// is refused, and that undo gives back exactly what was moved and nothing
/// that was changed since.
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase appDb;
  late Database db;
  late CustomerMergeRepository merges;
  late DebtRepository debts;
  late int keep;
  late int gone;
  late int sugar;

  final now = DateTime.now();

  setUp(() async {
    appDb = await openTestDb();
    db = appDb.db;
    merges = CustomerMergeRepository(db);
    debts = DebtRepository(db);
    sugar = await insertProduct(db, name: 'Sugar');
    await insertProduct(db, name: 'ADSL 4 Mbps', kind: 'SERVICE');
    keep = await newCustomer(db, 'Ahmad Hasan');
    gone = await newCustomer(db, 'Abu Ali', phone: '0944 123 456');
  });
  tearDown(() => appDb.close());

  Future<Map<String, Object?>> customer(int id) async =>
      (await db.query('customers', where: 'id = ?', whereArgs: [id])).single;

  Future<List<Map<String, Object?>>> ledger(int id) => db.query(
        'debt_transactions',
        where: 'customer_id = ?',
        whereArgs: [id],
        orderBy: 'id',
      );

  Future<void> expectRefused(
    Future<void> Function() action,
    CustomerMergeRefusal reason,
  ) =>
      expectLater(
        action(),
        throwsA(isA<CustomerMergeException>()
            .having((e) => e.reason, 'reason', reason)),
      );

  group('merge', () {
    test('accounts, invoices, sold cards and the balance go to the kept '
        'customer; the merged one is switched off and owes nothing',
        () async {
      final account = await newAccount(db, gone);
      final sale = await sellTo(
        db,
        customerUuid: await uuidOf(db, 'customers', gone),
        at: now.subtract(const Duration(hours: 2)),
        price: 300,
        paid: 0,
      );
      final batch = await insertVoucherBatch(db, productId: sugar);
      final code = await insertVoucherCode(
        db,
        productId: sugar,
        batchId: batch,
        codeHash: 'h1',
      );
      await db.update(
        'voucher_codes',
        {'sold_customer_id': gone},
        where: 'id = ?',
        whereArgs: [code],
      );
      await debts.addManualDebt(customerId: keep, amountBaseMinor: 500);

      await merges.merge(keepId: keep, mergeId: gone, approvedBy: 'Owner');

      expect(await debts.balanceOf(keep), 800);
      expect(await debts.balanceOf(gone), 0);
      expect((await customer(gone))['is_active'], 0);
      expect(
        (await db.query('customer_accounts', where: 'id = ?', whereArgs: [account]))
            .single['customer_id'],
        keep,
      );
      final invoice =
          (await db.query('invoices', where: 'id = ?', whereArgs: [sale.id]))
              .single;
      expect(invoice['customer_id'], keep);
      expect(invoice['customer_name'], 'Abu Ali');
      expect(
        (await db.query('voucher_codes', where: 'id = ?', whereArgs: [code]))
            .single['sold_customer_id'],
        keep,
      );
      // The ledger: the sale's entry stays where it is; a pair moves it.
      final from = await ledger(gone);
      expect(from.map((row) => row['type']), ['DEBT', 'ADJUSTMENT']);
      expect(from.first['customer_id'], gone);
      expect(from.last['direction'], -1);
      expect(from.last['amount_base_minor'], 300);
      expect(from.last['note'], '⇄ «Ahmad Hasan»');
      final to = await ledger(keep);
      expect(to.last['type'], 'ADJUSTMENT');
      expect(to.last['direction'], 1);
      expect(to.last['amount_base_minor'], 300);
      expect(to.last['note'], '⇄ «Abu Ali»');

      final said = (await auditNotes(db, 'CUSTOMER_MERGE')).single;
      expect(said['entity_type'], 'customer');
      expect(said['entity_id'], keep);
      expect(said['details'], {
        // Both uuids, so a device that becomes main without a hand-over
        // can rebuild the merge from this line.
        'row': SyncSchema.uuidText(await uuidOf(db, 'customers', gone)),
        'other': SyncSchema.uuidText(await uuidOf(db, 'customers', keep)),
        'customer': 'Ahmad Hasan',
        'other_name': 'Abu Ali',
        'amount': 300,
        'accounts': 1,
        'invoices': 1,
        'cards': 1,
        'approved_by': 'Owner',
      });
      final info = await merges.infoOf(keep);
      expect(
        info.absorbed.single,
        (id: gone, name: 'Abu Ali', undoable: true),
      );
      expect((await merges.infoOf(gone)).mergedInto,
          (id: keep, name: 'Ahmad Hasan', undoable: true));
      expect((await merges.infoOf(sugar + 100)).isEmpty, isTrue);
    });

    test('the words of the two entries are the screen\'s when it gives them',
        () async {
      await debts.addManualDebt(customerId: gone, amountBaseMinor: 40);
      await merges.merge(
        keepId: keep,
        mergeId: gone,
        noteMerged: 'Merged with Ahmad Hasan',
        noteKept: 'Merged from Abu Ali',
      );
      expect((await ledger(gone)).last['note'], 'Merged with Ahmad Hasan');
      expect((await ledger(keep)).last['note'], 'Merged from Abu Ali');
    });

    test('a debt that moves is as late as it was: due when the merged '
        'customer\'s oldest unpaid debt was due', () async {
      final oldDue = nextDueAfter(now.subtract(const Duration(days: 90)), 30);
      await debts.addManualDebt(
        customerId: gone,
        amountBaseMinor: 100,
        dueAt: oldDue,
        at: now.subtract(const Duration(days: 90)),
      );
      await debts.addManualDebt(customerId: gone, amountBaseMinor: 50);
      await merges.merge(keepId: keep, mergeId: gone);
      final moved = (await ledger(keep)).single;
      expect(moved['amount_base_minor'], 150);
      expect(moved['due_at'], oldDue.toUtc().millisecondsSinceEpoch);
      final summary = await debts.accountSummary(keep, now: now);
      expect(summary.overdueBaseMinor, 150);
    });

    test('a credit balance moves as a credit', () async {
      await debts.recordPayment(
        customerId: gone,
        amountMinor: 70,
        currencyCode: 'SYP',
        currencyDecimals: 0,
        baseCode: 'SYP',
        baseDecimals: 0,
      );
      await merges.merge(keepId: keep, mergeId: gone);
      expect(await debts.balanceOf(gone), 0);
      expect(await debts.balanceOf(keep), -70);
      expect((await ledger(gone)).last['direction'], 1);
      expect((await ledger(keep)).single['direction'], -1);
    });

    test('nothing owed: no ledger entry at all', () async {
      await merges.merge(keepId: keep, mergeId: gone);
      expect(await ledger(gone), isEmpty);
      expect(await ledger(keep), isEmpty);
      expect((await customer(gone))['is_active'], 0);
      final details =
          (await auditNotes(db, 'CUSTOMER_MERGE')).single['details']! as Map;
      expect(details.containsKey('amount'), isFalse);
    });

    test('the kept customer\'s empty phone, address and notes are filled '
        'from the merged one; what it has stays', () async {
      await CustomerRepository(db).update(Customer(
        id: gone,
        name: 'Abu Ali',
        phone: '0944 123 456',
        address: 'Hama',
        notes: 'pays on Fridays',
      ));
      await CustomerRepository(db).update(
        Customer(id: keep, name: 'Ahmad Hasan', notes: 'tall'),
      );
      await merges.merge(keepId: keep, mergeId: gone);
      final row = await customer(keep);
      expect(row['phone'], '0944 123 456');
      expect(row['phone_norm'], (await customer(gone))['phone_norm']);
      expect(row['address'], 'Hama');
      expect(row['notes'], 'tall');
    });

    test('special prices are copied unless the kept customer has its own',
        () async {
      final rice = await insertProduct(db, name: 'Rice');
      final pricing = PricingRepository(db);
      await pricing.setCustomerPrice(
          customerId: gone, productId: sugar, priceMinor: 900);
      await pricing.setCustomerPrice(
          customerId: gone, productId: rice, priceMinor: 700);
      await pricing.setCustomerPrice(
          customerId: keep, productId: rice, priceMinor: 650);
      await merges.merge(keepId: keep, mergeId: gone);
      final prices = {
        for (final price in await pricing.customerPrices(keep))
          price.productId: price.priceMinor,
      };
      expect(prices, {sugar: 900, rice: 650});
    });

    test('refused: a customer with itself, one that is not there, one that '
        'was merged already, into one that was merged away', () async {
      final third = await newCustomer(db, 'Third');
      await expectRefused(
        () => merges.merge(keepId: keep, mergeId: keep),
        CustomerMergeRefusal.same,
      );
      await expectRefused(
        () => merges.merge(keepId: keep, mergeId: 9999),
        CustomerMergeRefusal.missing,
      );
      await merges.merge(keepId: keep, mergeId: gone);
      await expectRefused(
        () => merges.merge(keepId: third, mergeId: gone),
        CustomerMergeRefusal.alreadyMerged,
      );
      await expectRefused(
        () => merges.merge(keepId: gone, mergeId: third),
        CustomerMergeRefusal.keptIsMerged,
      );
      expect(await auditNotes(db, 'CUSTOMER_MERGE'), hasLength(1));
    });
  });

  group('undo', () {
    test('gives back what was moved, to the minor unit, with reversals — '
        'and is audited', () async {
      final account = await newAccount(db, gone);
      await debts.addManualDebt(customerId: gone, amountBaseMinor: 301);
      await debts.addManualDebt(customerId: keep, amountBaseMinor: 499);
      await merges.merge(keepId: keep, mergeId: gone);
      await merges.undo(gone, approvedBy: 'Owner');

      expect(await debts.balanceOf(gone), 301);
      expect(await debts.balanceOf(keep), 499);
      expect((await customer(gone))['is_active'], 1);
      expect(
        (await db.query('customer_accounts', where: 'id = ?', whereArgs: [account]))
            .single['customer_id'],
        gone,
      );
      expect(
        (await ledger(gone)).map((row) => row['type']),
        ['MANUAL_DEBT', 'ADJUSTMENT', 'REVERSAL'],
      );
      expect(
        (await ledger(keep)).map((row) => row['type']),
        ['MANUAL_DEBT', 'ADJUSTMENT', 'REVERSAL'],
      );
      final said = (await auditNotes(db, 'CUSTOMER_MERGE_UNDO')).single;
      expect(said['entity_id'], gone);
      expect(said['details'], {
        'row': SyncSchema.uuidText(await uuidOf(db, 'customers', gone)),
        'other': SyncSchema.uuidText(await uuidOf(db, 'customers', keep)),
        'customer': 'Abu Ali',
        'other_name': 'Ahmad Hasan',
        'amount': 301,
        'approved_by': 'Owner',
      });
      expect((await merges.infoOf(keep)).isEmpty, isTrue);
      expect((await merges.infoOf(gone)).isEmpty, isTrue);
      await expectRefused(
        () => merges.undo(gone),
        CustomerMergeRefusal.notMerged,
      );
    });

    test('what was changed since stays: an account moved on by hand, a '
        'special price the owner changed, a phone number typed anew, a '
        'customer that was switched off before the merge', () async {
      final account = await newAccount(db, gone);
      final third = await newCustomer(db, 'Third');
      final pricing = PricingRepository(db);
      await pricing.setCustomerPrice(
          customerId: gone, productId: sugar, priceMinor: 900);
      await CustomerRepository(db).setActive(gone, false);
      await merges.merge(keepId: keep, mergeId: gone);

      await db.update(
        'customer_accounts',
        {'customer_id': third},
        where: 'id = ?',
        whereArgs: [account],
      );
      await pricing.setCustomerPrice(
          customerId: keep, productId: sugar, priceMinor: 850);
      await CustomerRepository(db).update(
        Customer(id: keep, name: 'Ahmad Hasan', phone: '0999 000 111'),
      );
      await merges.undo(gone);

      expect(
        (await db.query('customer_accounts', where: 'id = ?', whereArgs: [account]))
            .single['customer_id'],
        third,
      );
      expect((await pricing.customerPrices(keep)).single.priceMinor, 850);
      expect((await customer(keep))['phone'], '0999 000 111');
      expect((await customer(gone))['is_active'], 0);
    });

    test('a copied special price and a filled phone number that were not '
        'touched go back', () async {
      final pricing = PricingRepository(db);
      await pricing.setCustomerPrice(
          customerId: gone, productId: sugar, priceMinor: 900);
      await merges.merge(keepId: keep, mergeId: gone);
      expect((await customer(keep))['phone'], '0944 123 456');
      await merges.undo(gone);
      expect(await pricing.customerPrices(keep), isEmpty);
      expect((await pricing.customerPrices(gone)).single.priceMinor, 900);
      expect((await customer(keep))['phone'], isNull);
      expect((await customer(keep))['phone_norm'], isNull);
    });

    test('an entry of the pair somebody cancelled by hand is not '
        'cancelled twice', () async {
      await debts.addManualDebt(customerId: gone, amountBaseMinor: 120);
      await merges.merge(keepId: keep, mergeId: gone);
      final moved = (await ledger(keep)).single;
      await debts.reverse(moved['id']! as int, reason: 'not his');
      expect(await debts.balanceOf(keep), 0);
      await merges.undo(gone);
      expect(await debts.balanceOf(keep), 0);
      expect(await debts.balanceOf(gone), 120);
    });

    test('a merge into a customer that was merged away since waits for '
        'that merge to be taken back', () async {
      final third = await newCustomer(db, 'Third');
      await debts.addManualDebt(customerId: gone, amountBaseMinor: 10);
      await merges.merge(keepId: keep, mergeId: gone);
      await merges.merge(keepId: third, mergeId: keep);
      expect(await debts.balanceOf(third), 10);
      await expectRefused(
        () => merges.undo(gone),
        CustomerMergeRefusal.keptIsMerged,
      );
      await merges.undo(keep);
      await merges.undo(gone);
      expect(await debts.balanceOf(third), 0);
      expect(await debts.balanceOf(keep), 0);
      expect(await debts.balanceOf(gone), 10);
    });

    test('a balance with foreign money in it comes back to the minor unit: '
        'the moving pair is base money, the paper entries are untouched',
        () async {
      // 7.33 USD at 14,750.5 SYP a dollar (an exact fraction, half-up).
      const rate = RateFraction(29501, 2);
      await debts.addManualDebt(customerId: gone, amountBaseMinor: 250001);
      await debts.recordPayment(
        customerId: gone,
        amountMinor: 733,
        currencyCode: 'USD',
        currencyDecimals: 2,
        rate: rate,
        baseCode: 'SYP',
        baseDecimals: 0,
      );
      await debts.addManualDebt(customerId: keep, amountBaseMinor: 99);
      final goneBefore = await debts.balanceOf(gone);
      final paymentBefore = (await ledger(gone))[1];
      expect(paymentBefore['orig_currency_code'], 'USD');

      await merges.merge(keepId: keep, mergeId: gone);
      expect(await debts.balanceOf(gone), 0);
      expect(await debts.balanceOf(keep), 99 + goneBefore);
      for (final row in [...await ledger(gone), ...await ledger(keep)]) {
        if (row['type'] != 'ADJUSTMENT') continue;
        expect(row['orig_currency_code'], isNull);
        expect(row['amount_base_minor'], goneBefore);
      }

      await merges.undo(gone);
      expect(await debts.balanceOf(gone), goneBefore);
      expect(await debts.balanceOf(keep), 99);
      expect((await ledger(gone))[1], paymentBefore);
    });
  });

  // MONEY NEVER STAYS ON A MERGED CUSTOMER, also when THIS device writes on
  // it afterwards (`DebtRepository._insert` → `afterEntry`).
  group('an entry written on the merged customer afterwards', () {
    test('a payment taken from it goes on to the kept customer — and is '
        'its own again after an undo', () async {
      await debts.addManualDebt(customerId: gone, amountBaseMinor: 300);
      await debts.addManualDebt(customerId: keep, amountBaseMinor: 500);
      await merges.merge(keepId: keep, mergeId: gone);
      await debts.recordPayment(
        customerId: gone,
        amountMinor: 50,
        currencyCode: 'SYP',
        currencyDecimals: 0,
        baseCode: 'SYP',
        baseDecimals: 0,
      );
      expect(await debts.balanceOf(gone), 0);
      expect(await debts.balanceOf(keep), 750);
      final late = (await auditNotes(db, 'CUSTOMER_MERGE')).last;
      expect((late['details']! as Map)['late'], 1);
      expect((late['details']! as Map)['amount'], -50);

      await merges.undo(gone);
      expect(await debts.balanceOf(gone), 250);
      expect(await debts.balanceOf(keep), 500);
    });

    test('the void of a credit sale that was the merged customer\'s takes '
        'the debt off the kept customer', () async {
      final sale = await sellTo(
        db,
        customerUuid: await uuidOf(db, 'customers', gone),
        at: now.subtract(const Duration(hours: 1)),
        price: 400,
        paid: 0,
      );
      await merges.merge(keepId: keep, mergeId: gone);
      expect(await debts.balanceOf(keep), 400);
      await InvoiceCorrectionRepository(db)
          .voidInvoice(sale.id!, reason: 'wrong customer');
      expect(await debts.balanceOf(gone), 0);
      expect(await debts.balanceOf(keep), 0);

      await merges.undo(gone);
      expect(await debts.balanceOf(gone), 0);
      expect(await debts.balanceOf(keep), 0);
    });

    test('merge → undo → merge: the second merge moves what is there then',
        () async {
      await debts.addManualDebt(customerId: gone, amountBaseMinor: 300);
      await merges.merge(keepId: keep, mergeId: gone);
      await merges.undo(gone);
      await debts.addManualDebt(customerId: gone, amountBaseMinor: 20);
      await merges.merge(keepId: keep, mergeId: gone);
      expect(await debts.balanceOf(gone), 0);
      expect(await debts.balanceOf(keep), 320);
      await merges.undo(gone);
      expect(await debts.balanceOf(gone), 320);
      expect(await debts.balanceOf(keep), 0);
    });
  });
}
