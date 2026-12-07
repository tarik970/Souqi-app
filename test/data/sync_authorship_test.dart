import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/repositories/archive_repository.dart';
import 'package:souqi/data/repositories/cost_change_repository.dart';
import 'package:souqi/data/repositories/counter_repository.dart';
import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/price_change_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/expense.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/domain/models/price_change.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';

/// WHO DID IT, AND UNDER WHICH NUMBER (app 1.3.0) — through the app's own
/// repositories, the way the screens write: every record carries the user
/// who was signed in; a shop without users carries nobody; and the
/// per-device series stands next to the numbers the shop always had.
void main() {
  setUpAll(sqfliteFfiInit);

  late TestShop shop;
  late Database db;
  late SyncRepository sync;

  setUp(() async {
    shop = await TestShop.open();
    db = shop.db;
    sync = SyncRepository(db);
  });

  tearDown(() => shop.close());

  Future<Map<String, Object?>> row(String table, int id) async =>
      (await db.query(table, where: 'id = ?', whereArgs: [id])).single;

  Future<AppUser> addCashier() async {
    final users = UserRepository(db);
    await PinRepository(SettingsRepository(db)).set('1234');
    await users.createPrimaryOwner(name: 'Tarek');
    return users.createUser(
      name: 'Sami',
      roleId:
          (await users.roles()).firstWhere((r) => r.presetKey == 'CASHIER').id!,
      pin: '5678',
    );
  }

  /// A day at the counter: sales (cash, on credit, a card), a void, a
  /// return, a payment and its reversal, an expense, a bulk price and a
  /// bulk cost change, a card code looked at and one voided.
  Future<
      ({
        Invoice cash,
        Invoice credit,
        Invoice voided,
        Invoice cardSale,
        InvoiceReturn returned,
        DebtEntry payment,
        DebtEntry reversal,
        int expense,
      })> aDay() async {
    await shop.loadCodes('CODE-1111\nCODE-2222\nCODE-3333');
    final cash = await shop.sell([shop.sugar(), shop.tea()]);
    final credit = await shop.sell([shop.sugar(qty: 2000)],
        customer: true, paid: 6000);
    final voided = await shop.sell([shop.tea()]);
    await shop.corrections.voidInvoice(voided.id!, reason: 'wrong item');
    final cardSale = await shop.sell([shop.card()]);
    final returned = await shop.corrections.saveReturn(ReturnDraft(
      invoiceId: cash.id!,
      lines: [
        ReturnLineRequest(
          invoiceItemId: cash.items.first.id!,
          qtyThousandths: 1000,
        ),
      ],
    ));
    final payment = await shop.debts.recordPayment(
      customerId: shop.ahmad,
      amountMinor: 4000,
      currencyCode: 'SYP',
      currencyDecimals: 0,
      baseCode: 'SYP',
      baseDecimals: 0,
    );
    final mistaken = await shop.debts.recordPayment(
      customerId: shop.ahmad,
      amountMinor: 1000,
      currencyCode: 'SYP',
      currencyDecimals: 0,
      baseCode: 'SYP',
      baseDecimals: 0,
    );
    final reversal =
        await shop.debts.reverse(mistaken.id, reason: 'typed twice');
    final expense = await ExpenseRepository(db).add(ExpenseDraft(
      categoryId: 1,
      amountMinor: 2500,
      currencyCode: 'SYP',
      spentAt: DateTime.now(),
      fromDrawer: true,
    ));
    final prices = PriceChangeRepository(db);
    await prices.apply(await prices.preview(
      basisPoints: 1000,
      rounding: PriceRounding.none,
      scope: PriceChangeScope.all,
    ));
    await db.update('products', {'cost_minor': 500, 'cost_currency_code': 'SYP'},
        where: 'id = ?', whereArgs: [shop.sugarId]);
    final costs = CostChangeRepository(db);
    await costs.apply(await costs.preview(
      basisPoints: 1000,
      rounding: PriceRounding.none,
      scope: PriceChangeScope.all,
    ));
    final codes = await db.query('voucher_codes', orderBy: 'id');
    final sold = codes.firstWhere((c) => c['status'] == 'SOLD')['id']! as int;
    final free =
        codes.firstWhere((c) => c['status'] == 'AVAILABLE')['id']! as int;
    await shop.vouchers.reveal(sold);
    expect(await shop.vouchers.voidCode(free, reason: 'scratched'), isTrue);
    return (
      cash: cash,
      credit: credit,
      voided: voided,
      cardSale: cardSale,
      returned: returned,
      payment: payment,
      reversal: reversal,
      expense: expense,
    );
  }

  group('who did it', () {
    test('with a user signed in every record of the day carries them: '
        'invoices, the void, the return, ledger entries, payments, the '
        'expense, price and cost changes, card-code actions, the audit log',
        () async {
      final cashier = await addCashier();
      final before = {
        for (final table in ['audit_log', 'products'])
          table: await shop.count(table),
      };
      await sync.setCurrentUser(cashier.id);
      final day = await aDay();
      final me = cashier.id;

      // Invoices and their lines; the cashier's name is a snapshot.
      for (final invoice in [day.cash, day.credit, day.voided, day.cardSale]) {
        final r = await row('invoices', invoice.id!);
        expect(r['created_by_user_id'], me);
        expect(r['cashier_name'], 'Sami');
      }
      for (final line in await db.query('invoice_items')) {
        expect(line['created_by_user_id'], me);
      }
      // The void: who voided is on the invoice itself.
      final voided = await row('invoices', day.voided.id!);
      expect(voided['voided_at'], isNotNull);
      expect(voided['voided_by_user_id'], me);
      expect(voided['updated_by_user_id'], me);
      expect((await row('invoices', day.cash.id!))['voided_by_user_id'], isNull);

      // The return document and its lines.
      final returned = await row('invoice_returns', day.returned.id);
      expect(returned['created_by_user_id'], me);
      expect(returned['cashier_name'], 'Sami');
      for (final line in await db.query('invoice_return_items')) {
        expect(line['created_by_user_id'], me);
      }

      // Every ledger entry: the debt of the credit sale, both payments, the
      // reversal.
      final ledger = await shop.ledgerRows();
      expect(
        {for (final e in ledger) e['type']},
        {'DEBT', 'PAYMENT', 'REVERSAL'},
      );
      for (final entry in ledger) {
        expect(entry['created_by_user_id'], me, reason: '${entry['type']}');
        expect(entry['cashier_name'], 'Sami', reason: '${entry['type']}');
      }
      expect((await row('debt_transactions', day.payment.id))['receipt_no'],
          isNotNull);

      // The expense.
      expect((await row('expenses', day.expense))['created_by_user_id'], me);

      // The bulk changes: their undo records, and the products they
      // changed.
      expect((await db.query('price_changes')).single['created_by_user_id'], me);
      expect((await db.query('cost_changes')).single['created_by_user_id'], me);
      final sugar = await row('products', shop.sugarId);
      expect(sugar['updated_by_user_id'], me);
      expect(sugar['created_by_user_id'], isNull,
          reason: 'made before anyone signed in');

      // Card codes: the batch and its codes; the sale and the void of a
      // code are changes of the code by this user; looking at a code and
      // voiding one are in the audit log.
      expect((await db.query('voucher_batches')).single['created_by_user_id'],
          me);
      for (final code in await db.query('voucher_codes')) {
        expect(code['created_by_user_id'], me);
        if (code['status'] != 'AVAILABLE') {
          expect(code['updated_by_user_id'], me, reason: '${code['status']}');
        }
      }
      final audit = await db.query('audit_log', orderBy: 'id');
      expect(audit.length, greaterThan(before['audit_log']! + 5));
      final mine = audit.skip(before['audit_log']!).toList();
      for (final line in mine) {
        expect(line['created_by_user_id'], me, reason: '${line['action']}');
      }
      expect(
        {for (final line in mine) line['action']},
        containsAll([
          AuditAction.codeReveal.db,
          AuditAction.codeVoid.db,
          AuditAction.invoiceVoid.db,
        ]),
      );

      // Another user takes over: what THEY write is theirs, what was
      // written stays the first one's.
      final owner = (await UserRepository(db).users())
          .firstWhere((u) => u.isPrimary);
      await sync.setCurrentUser(owner.id);
      final next = await shop.sell([shop.tea()]);
      expect((await row('invoices', next.id!))['created_by_user_id'], owner.id);
      expect((await row('invoices', next.id!))['cashier_name'], 'Tarek');
      expect((await row('invoices', day.cash.id!))['created_by_user_id'], me);
      // A renamed user: the name on the old invoice is the name of that day.
      await UserRepository(db)
          .updateUser(cashier.id!, name: 'Samir', roleId: cashier.roleId);
      expect((await row('invoices', day.cash.id!))['cashier_name'], 'Sami');
    });

    test('in a shop without users nothing carries anybody — and nothing is '
        'attached to a shift nobody opened', () async {
      expect(await sync.currentUserId(), isNull);
      final day = await aDay();
      for (final table in [
        'invoices',
        'invoice_items',
        'invoice_returns',
        'invoice_return_items',
        'debt_transactions',
        'expenses',
        'voucher_batches',
        'voucher_codes',
        'audit_log',
        'products',
      ]) {
        for (final r in await db.query(table)) {
          expect(r['created_by_user_id'], isNull, reason: table);
          expect(r['updated_by_user_id'], isNull, reason: table);
        }
      }
      for (final r in await db.query('invoices')) {
        expect(r['cashier_name'], isNull);
        expect(r['voided_by_user_id'], isNull);
        expect(r['shift_id'], isNull);
        expect(r['void_shift_id'], isNull);
      }
      for (final r in await shop.ledgerRows()) {
        expect(r['cashier_name'], isNull);
        expect(r['shift_id'], isNull);
      }
      expect((await db.query('price_changes')).single['created_by_user_id'],
          isNull);
      expect((await db.query('cost_changes')).single['created_by_user_id'],
          isNull);
      expect((await row('expenses', day.expense))['shift_id'], isNull);
      expect(await db.query('users'), isEmpty);
      expect(await db.query('shifts'), isEmpty);
    });

    test('with a shift open, what moves cash is attached to it — the '
        'cashier\'s own, not a colleague\'s', () async {
      final cashier = await addCashier();
      final owner = (await UserRepository(db).users())
          .firstWhere((u) => u.isPrimary);
      final shifts = ShiftRepository(db);
      await sync.setCurrentUser(owner.id);
      final ownersShift = await shifts.open();
      await sync.setCurrentUser(cashier.id);
      final mine = await shifts.open(openingMinor: {'SYP': 1000});
      expect(mine.id, isNot(ownersShift.id));

      final day = await aDay();
      for (final invoice in [day.cash, day.credit, day.voided, day.cardSale]) {
        expect((await row('invoices', invoice.id!))['shift_id'], mine.id);
      }
      expect((await row('invoices', day.voided.id!))['void_shift_id'], mine.id);
      expect((await row('invoice_returns', day.returned.id))['shift_id'],
          mine.id);
      for (final entry in await shop.ledgerRows()) {
        expect(entry['shift_id'], mine.id, reason: '${entry['type']}');
      }
      expect((await row('expenses', day.expense))['shift_id'], mine.id);
    });
  });

  group('numbers: the per-device series next to the shop\'s own', () {
    test('without a prefix a number is what it always was', () async {
      expect((await sync.identity())!.numberPrefix, '');
      final sale = await shop.sell([shop.sugar()], customer: true, paid: 0);
      final r = await row('invoices', sale.id!);
      expect(r['series_no'], sale.invoiceNo);
      expect(r['series_prefix'], isNull);
      expect(
        SyncRepository.displayNumber('${sale.invoiceNo}',
            r['series_prefix'] as String?),
        '${sale.invoiceNo}',
      );
      expect(SyncRepository.displayNumber('12', ''), '12');
      expect(SyncRepository.displayNumber('12', 'B2'), 'B2-12');
    });

    test('with a prefix every NEW invoice, return and receipt carries it; '
        'the old ones stay as they were printed', () async {
      final old = await shop.sell([shop.sugar()], customer: true, paid: 0);
      final oldPayment = await shop.debts.recordPayment(
        customerId: shop.ahmad,
        amountMinor: 1000,
        currencyCode: 'SYP',
        currencyDecimals: 0,
        baseCode: 'SYP',
        baseDecimals: 0,
      );

      await sync.setNumberPrefix(' b2 ');
      expect((await sync.identity())!.numberPrefix, 'B2');

      final sale = await shop.sell([shop.sugar()], customer: true, paid: 0);
      final returned = await shop.corrections.saveReturn(ReturnDraft(
        invoiceId: sale.id!,
        method: RefundMethod.debt,
        lines: [
          ReturnLineRequest(
            invoiceItemId: sale.items.single.id!,
            qtyThousandths: 500,
          ),
        ],
      ));
      final payment = await shop.debts.recordPayment(
        customerId: shop.ahmad,
        amountMinor: 1000,
        currencyCode: 'SYP',
        currencyDecimals: 0,
        baseCode: 'SYP',
        baseDecimals: 0,
      );
      final manual = await shop.debts
          .addManualDebt(customerId: shop.ahmad, amountBaseMinor: 500);

      final invoice = await row('invoices', sale.id!);
      expect(invoice['series_prefix'], 'B2');
      expect(invoice['series_no'], sale.invoiceNo);
      expect(invoice['invoice_no'], old.invoiceNo + 1,
          reason: 'the shop\'s own number goes on as before');
      final doc = await row('invoice_returns', returned.id);
      expect(doc['series_prefix'], 'B2');
      expect(doc['series_no'], returned.returnNo);
      final receipt = await row('debt_transactions', payment.id);
      expect(receipt['series_prefix'], 'B2');
      expect(receipt['series_no'], receipt['receipt_no']);
      // An entry without a document number has no series and no prefix.
      final debt = await row('debt_transactions', manual.id);
      expect(debt['receipt_no'], isNull);
      expect(debt['series_no'], isNull);
      expect(debt['series_prefix'], isNull);

      // The account's entries that SHOW a document's number — the debt of
      // the sale ("Invoice B2-2"), the return ("Return B2-1") — carry that
      // document's prefix, and no series number of their own.
      final ledger = await shop.debts.ledger(shop.ahmad);
      DebtEntry entryOf(DebtEntryType type, int? invoiceNo) => ledger
          .map((line) => line.entry)
          .firstWhere((e) => e.type == type && e.invoiceNo == invoiceNo);
      final saleDebt = entryOf(DebtEntryType.debt, sale.invoiceNo);
      expect(saleDebt.seriesPrefix, 'B2');
      expect((await row('debt_transactions', saleDebt.id))['series_no'],
          isNull);
      final returnEntry = entryOf(DebtEntryType.saleReturn, sale.invoiceNo);
      expect(returnEntry.returnNo, returned.returnNo);
      expect(returnEntry.seriesPrefix, 'B2');
      expect(entryOf(DebtEntryType.debt, old.invoiceNo).seriesPrefix, isNull);

      // What the repositories hand to the screens and the papers.
      expect(sale.seriesPrefix, 'B2', reason: 'the invoice just saved');
      expect(old.seriesPrefix, isNull);
      expect((await shop.invoices.getById(sale.id!))!.seriesPrefix, 'B2');
      expect(returned.seriesPrefix, 'B2');
      expect(returned.invoiceSeriesPrefix, 'B2');
      expect(payment.seriesPrefix, 'B2');
      expect(oldPayment.seriesPrefix, isNull);
      final page = await ArchiveRepository(db).page();
      expect(
        {for (final entry in page) entry.invoiceNo: entry.seriesPrefix},
        {old.invoiceNo: null, sale.invoiceNo: 'B2'},
      );
      expect(
        {
          for (final line in await shop.customers.history(shop.ahmad))
            line.invoiceNo: line.seriesPrefix,
        },
        {old.invoiceNo: null, sale.invoiceNo: 'B2'},
      );

      // A return made AFTER the prefix changed: its own number has the new
      // prefix, the invoice it comes from keeps the one it was sold under.
      await sync.setNumberPrefix('K');
      final later = await shop.corrections.saveReturn(ReturnDraft(
        invoiceId: sale.id!,
        method: RefundMethod.debt,
        lines: [
          ReturnLineRequest(
            invoiceItemId: sale.items.single.id!,
            qtyThousandths: 250,
          ),
        ],
      ));
      expect(later.seriesPrefix, 'K');
      expect(later.invoiceSeriesPrefix, 'B2');
      expect(
        (await shop.corrections.returnsOf(sale.id!))
            .map((r) => (r.seriesPrefix, r.invoiceSeriesPrefix)),
        [('B2', 'B2'), ('K', 'B2')],
      );

      // A receipt cancelled: the reversal names it with ITS prefix.
      final reversal = await shop.debts.reverse(payment.id, reason: 'mistake');
      expect(reversal.reversedReceiptNo, payment.receiptNo);
      expect(reversal.receiptNo, isNull);
      expect(reversal.seriesPrefix, 'B2',
          reason: 'not K, the prefix the device has now');
      expect((await row('debt_transactions', reversal.id))['series_no'],
          isNull);
      // …and the reversal of an entry from before any prefix has none.
      final oldReversal =
          await shop.debts.reverse(oldPayment.id, reason: 'mistake');
      expect(oldReversal.seriesPrefix, isNull);
      await sync.setNumberPrefix('B2');

      // The old ones.
      expect((await row('invoices', old.id!))['series_prefix'], isNull);
      expect(
          (await row('debt_transactions', oldPayment.id))['series_prefix'],
          isNull);

      // Taken away again: new numbers are plain again, the prefixed keep it.
      await sync.setNumberPrefix('');
      final plain = await shop.sell([shop.sugar()]);
      expect((await row('invoices', plain.id!))['series_prefix'], isNull);
      expect((await row('invoices', sale.id!))['series_prefix'], 'B2');
    });

    test('a prefix is 1 to 4 Latin letters or digits, stored upper case',
        () async {
      expect(SyncRepository.normalizePrefix(''), '');
      expect(SyncRepository.normalizePrefix('  '), '');
      expect(SyncRepository.normalizePrefix('a'), 'A');
      expect(SyncRepository.normalizePrefix('k2'), 'K2');
      expect(SyncRepository.normalizePrefix('ABCD'), 'ABCD');
      for (final bad in ['ABCDE', 'A-B', 'A B', 'ب', 'ş', '١٢', 'A/']) {
        expect(
          () => SyncRepository.normalizePrefix(bad),
          throwsA(isA<InvalidNumberPrefixException>()),
          reason: bad,
        );
        await expectLater(
          sync.setNumberPrefix(bad),
          throwsA(isA<InvalidNumberPrefixException>()),
        );
      }
      expect((await sync.identity())!.numberPrefix, '');
    });

    test('a counter that was handed a block stops at its end, and the sale '
        'that would pass it writes nothing', () async {
      const counters = CounterRepository();
      final first = await shop.sell([shop.sugar()]);
      // No block: no limit.
      expect((await db.query('counters')).every((c) => c['block_end'] == null),
          isTrue);

      await db.update('counters', {'block_end': first.invoiceNo + 2},
          where: 'name = ?', whereArgs: [CounterRepository.invoiceNo]);
      await shop.sell([shop.sugar()]);
      final last = await shop.sell([shop.sugar()]);
      expect(last.invoiceNo, first.invoiceNo + 2);

      final invoices = await shop.count('invoices');
      final lines = await shop.count('invoice_items');
      await expectLater(
        shop.sell([shop.sugar()]),
        throwsA(isA<CounterBlockExhaustedException>()),
      );
      expect(await shop.count('invoices'), invoices);
      expect(await shop.count('invoice_items'), lines);
      expect(
        (await db.query('counters',
                where: 'name = ?', whereArgs: [CounterRepository.invoiceNo]))
            .single['value'],
        last.invoiceNo,
      );
      await expectLater(
        db.transaction(
            (txn) => counters.next(txn, CounterRepository.invoiceNo)),
        throwsA(isA<CounterBlockExhaustedException>()),
      );
      // A new block: on it goes.
      await db.update('counters', {'value': 1000, 'block_end': 1100},
          where: 'name = ?', whereArgs: [CounterRepository.invoiceNo]);
      expect((await shop.sell([shop.sugar()])).invoiceNo, 1001);
      // A counter drawn for the first time has no block.
      expect(await db.transaction((txn) => counters.next(txn, 'zz_new')), 1);
      expect(
        (await db.query('counters', where: "name = 'zz_new'"))
            .single['block_end'],
        isNull,
      );
    });

    test('a card code reserved for another device is never sold here; one '
        'reserved for this device, or for none, is', () async {
      await shop.loadCodes('CODE-1111\nCODE-2222\nCODE-3333');
      final codes = await db.query('voucher_codes', orderBy: 'id');
      // A code is reserved to a device NUMBER (as text). In a shop of one
      // device nothing reserves a code by itself.
      expect(codes.every((c) => c['reserved_device_id'] == null), isTrue);
      final own = '${(await sync.identity())!.deviceNo}';
      await db.update('voucher_codes', {'reserved_device_id': '7'},
          where: 'id = ?', whereArgs: [codes[0]['id']]);
      await db.update('voucher_codes', {'reserved_device_id': own},
          where: 'id = ?', whereArgs: [codes[1]['id']]);

      // The first in line is the other device's: it is passed over.
      await shop.sell([shop.card()]);
      expect(await shop.codeStatuses(), ['AVAILABLE', 'SOLD', 'AVAILABLE']);
      await shop.sell([shop.card()]);
      expect(await shop.codeStatuses(), ['AVAILABLE', 'SOLD', 'SOLD']);
      // Nothing left that this device may sell.
      final invoices = await shop.count('invoices');
      await expectLater(
        shop.sell([shop.card()]),
        throwsA(isA<InsufficientCodeStockException>()),
      );
      expect(await shop.count('invoices'), invoices);
      expect(await shop.codeStatuses(), ['AVAILABLE', 'SOLD', 'SOLD']);
      // Released: sold.
      await db.update('voucher_codes', {'reserved_device_id': null},
          where: 'id = ?', whereArgs: [codes[0]['id']]);
      await shop.sell([shop.card()]);
      expect(await shop.codeStatuses(), ['SOLD', 'SOLD', 'SOLD']);
    });
  });
}
