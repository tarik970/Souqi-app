import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/data/repositories/profit_repository.dart';
import 'package:souqi/domain/models/expense.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// EXPENSES (app 1.2.0): amounts in the base currency at the rate of the
/// day, no silent edit or delete, the totals a month's net profit is made
/// of, the categories, and the monthly reminder.
///
/// The test database is the app's own: SYP (no decimals) is the base and
/// USD (two decimals) has no rate until one is entered.
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase appDb;
  late Database db;
  late ExpenseRepository expenses;

  setUp(() async {
    appDb = await openTestDb();
    db = appDb.db;
    expenses = ExpenseRepository(db);
  });

  tearDown(() => appDb.close());

  Future<void> rateUsd(int num, [int den = 1]) => db.update(
        'currencies',
        {'rate_num': num, 'rate_den': den, 'rate_updated_at': 1},
        where: 'code = ?',
        whereArgs: ['USD'],
      );

  Future<int> category(String presetKey) async =>
      (await db.query('expense_categories',
              where: 'preset_key = ?', whereArgs: [presetKey]))
          .single['id'] as int;

  Future<Map<String, Object?>> row(int id) async =>
      (await db.query('expenses', where: 'id = ?', whereArgs: [id])).single;

  /// The audit log as [action, details, entity id] — lists, which `expect`
  /// compares piece by piece.
  Future<List<List<Object?>>> audit() async => [
        for (final line in await db.query('audit_log', orderBy: 'id ASC'))
          [
            line['action'],
            line['details'] == null
                ? const <String, Object?>{}
                : jsonDecode(line['details'] as String),
            line['entity_id'],
          ],
      ];

  final day = DateTime(2026, 12, 5, 10, 30);

  ExpenseDraft draft(
    int categoryId,
    int amountMinor, {
    String currency = 'SYP',
    DateTime? at,
    String? note,
    bool drawer = false,
  }) =>
      ExpenseDraft(
        categoryId: categoryId,
        amountMinor: amountMinor,
        currencyCode: currency,
        spentAt: at ?? day,
        note: note,
        fromDrawer: drawer,
      );

  group('the amount in the base currency', () {
    test('an expense in the base currency is worth itself, at 1/1', () async {
      final rent = await category('RENT');
      final id = await expenses.add(draft(rent, 500000, note: '  December '));
      final saved = await row(id);
      expect(saved['amount_minor'], 500000);
      expect(saved['currency_code'], 'SYP');
      expect(saved['rate_num'], 1);
      expect(saved['rate_den'], 1);
      expect(saved['amount_base_minor'], 500000);
      expect(saved['note'], 'December');
      expect(saved['from_drawer'], 0);
      expect(saved['recurring_id'], isNull);

      final read = (await expenses.get(id))!;
      expect(read.categoryPresetKey, 'RENT');
      expect(read.categoryName, isNull);
      expect(read.spentAt, day);
      expect(read.amountBaseMinor, 500000);
    });

    test('another currency: the exact rate fraction, one half-up rounding',
        () async {
      final other = await category('OTHER');
      // 1 USD = 13,500.5 SYP, held as the fraction 27001/2.
      await rateUsd(27001, 2);
      // 12.35 $ × 13,500.5 = 166,731.175 → 166,731.
      var id = await expenses.add(draft(other, 1235, currency: 'USD'));
      var saved = await row(id);
      expect(saved['rate_num'], 27001);
      expect(saved['rate_den'], 2);
      expect(saved['amount_base_minor'], 166731);
      // 0.01 $ = 135.005 → 135; 0.03 $ = 405.015 → 405 (not 3 × 135).
      id = await expenses.add(draft(other, 1, currency: 'USD'));
      expect((await row(id))['amount_base_minor'], 135);
      id = await expenses.add(draft(other, 3, currency: 'USD'));
      expect((await row(id))['amount_base_minor'], 405);
      // Exactly a half goes up: 0.50 $ at 12,345 = 6,172.5 → 6,173.
      await rateUsd(12345);
      id = await expenses.add(draft(other, 50, currency: 'USD'));
      saved = await row(id);
      expect(saved['rate_num'], 12345);
      expect(saved['amount_base_minor'], 6173);
      // A blank note is no note.
      expect(saved['note'], isNull);
    });

    test('a currency without a rate is refused, and nothing is written',
        () async {
      final other = await category('OTHER');
      await expectLater(
        expenses.add(draft(other, 1000, currency: 'USD')),
        throwsA(isA<ExpenseRateMissingException>()
            .having((e) => e.currencyCode, 'currency', 'USD')),
      );
      await expectLater(
        expenses.add(draft(other, 1000, currency: 'EUR')),
        throwsA(isA<ExpenseRateMissingException>()),
      );
      await expectLater(
        expenses.add(draft(other, 0)),
        throwsArgumentError,
      );
      expect(await db.query('expenses'), isEmpty);
    });
  });

  group('no silent edit, no silent delete', () {
    test('an edit keeps the figure of the day unless the amount or the '
        'currency changed; both edits and the delete are logged', () async {
      final rent = await category('RENT');
      final other = await category('OTHER');
      await rateUsd(13000);
      final id = await expenses.add(
        draft(rent, 1000, currency: 'USD', note: 'first'),
        now: day,
      );
      expect((await row(id))['amount_base_minor'], 130000);
      expect(await audit(), isEmpty, reason: 'recording is not logged');

      // The dollar moved since. A corrected note, date, category and drawer
      // mark leave the amount as it was recorded.
      await rateUsd(15000);
      final later = DateTime(2026, 12, 6, 9);
      await expenses.update(
        id,
        draft(other, 1000,
            currency: 'USD',
            at: DateTime(2026, 12, 4, 8),
            note: 'corrected',
            drawer: true),
        categoryLabel: 'Other',
        now: later,
      );
      var saved = await row(id);
      expect(saved['amount_base_minor'], 130000);
      expect(saved['rate_num'], 13000);
      expect(saved['category_id'], other);
      expect(saved['note'], 'corrected');
      expect(saved['from_drawer'], 1);
      expect(saved['spent_at'],
          DateTime(2026, 12, 4, 8).toUtc().millisecondsSinceEpoch);
      expect(saved['updated_at'], later.toUtc().millisecondsSinceEpoch);
      expect(saved['created_at'], day.toUtc().millisecondsSinceEpoch);

      // A changed amount is worked out again, with today's rate.
      await expenses.update(
        id,
        draft(other, 2000, currency: 'USD', note: 'corrected'),
        categoryLabel: 'Other',
      );
      saved = await row(id);
      expect(saved['amount_minor'], 2000);
      expect(saved['rate_num'], 15000);
      expect(saved['amount_base_minor'], 300000);

      // …and so is a changed currency.
      await expenses.update(
        id,
        draft(other, 2000, note: 'corrected'),
        categoryLabel: 'Other',
      );
      saved = await row(id);
      expect(saved['currency_code'], 'SYP');
      expect(saved['rate_num'], 1);
      expect(saved['amount_base_minor'], 2000);

      await expenses.delete(id, categoryLabel: 'Other');
      expect(await db.query('expenses'), isEmpty);

      expect(await audit(), [
        // The amount did not change: no "was".
        ['EXPENSE_EDIT', {'category': 'Other', 'amount': 130000}, id],
        [
          'EXPENSE_EDIT',
          {'category': 'Other', 'amount': 300000, 'was': 130000},
          id,
        ],
        [
          'EXPENSE_EDIT',
          {'category': 'Other', 'amount': 2000, 'was': 300000},
          id,
        ],
        [
          'EXPENSE_DELETE',
          {'category': 'Other', 'amount': 2000, 'text': 'corrected'},
          id,
        ],
      ]);
      final lines = await db.query('audit_log', orderBy: 'id ASC');
      expect(lines.first['entity_type'], 'expense');
      expect(lines.first['created_at'], later.toUtc().millisecondsSinceEpoch);
    });

    test('an edit to a currency without a rate changes nothing and logs '
        'nothing', () async {
      final rent = await category('RENT');
      final id = await expenses.add(draft(rent, 5000));
      await expectLater(
        expenses.update(
          id,
          draft(rent, 5000, currency: 'USD', note: 'new'),
          categoryLabel: 'Rent',
        ),
        throwsA(isA<ExpenseRateMissingException>()),
      );
      final saved = await row(id);
      expect(saved['currency_code'], 'SYP');
      expect(saved['note'], isNull);
      expect(await audit(), isEmpty);
    });

    test('an expense that is not there: nothing happens, nothing is logged',
        () async {
      final rent = await category('RENT');
      await expenses.update(99, draft(rent, 1), categoryLabel: 'Rent');
      await expenses.delete(99, categoryLabel: 'Rent');
      expect(await audit(), isEmpty);
      expect(await expenses.get(99), isNull);
    });
  });

  group('totals', () {
    test('a period: from inclusive, to exclusive; the part paid from the '
        'drawer; by category, the biggest first', () async {
      final rent = await category('RENT');
      final power = await category('ELECTRICITY');
      final other = await category('OTHER');
      await rateUsd(10000);
      final december = DateTime(2026, 12);
      final january = DateTime(2027);
      // In December.
      await expenses.add(draft(rent, 500000, at: december));
      await expenses.add(draft(power, 40000, at: day, drawer: true));
      await expenses.add(
          draft(power, 250, currency: 'USD', at: day, drawer: true)); // 25,000
      await expenses.add(draft(other, 7000,
          at: january.subtract(const Duration(seconds: 1))));
      // Not in December.
      await expenses.add(draft(rent, 500000,
          at: december.subtract(const Duration(seconds: 1))));
      await expenses.add(draft(other, 999, at: january, drawer: true));

      final totals = await expenses.totals(from: december, to: january);
      expect(totals.count, 4);
      expect(totals.totalBaseMinor, 500000 + 40000 + 25000 + 7000);
      expect(totals.drawerBaseMinor, 65000);

      final by = await expenses.byCategory(from: december, to: january);
      expect(
        [for (final c in by) (c.presetKey, c.count, c.totalBaseMinor)],
        [('RENT', 1, 500000), ('ELECTRICITY', 2, 65000), ('OTHER', 1, 7000)],
      );

      final list = await expenses.list(from: december, to: january);
      expect(list, hasLength(4));
      // The newest first.
      expect(list.first.categoryPresetKey, 'OTHER');
      expect(list.last.categoryPresetKey, 'RENT');
      expect(
        await expenses.list(from: december, to: january, categoryId: power),
        hasLength(2),
      );

      final empty =
          await expenses.totals(from: DateTime(2025), to: DateTime(2026));
      expect(empty.count, 0);
      expect(empty.totalBaseMinor, 0);
      expect(empty.drawerBaseMinor, 0);
    });

    test('NET PROFIT of a month = its gross profit − its expenses, against '
        'a month worked out by hand', () async {
      final rent = await category('RENT');
      final wages = await category('SALARIES');
      await rateUsd(10000);
      final december = DateTime(2026, 12);
      final january = DateTime(2027);

      // Two sales in December: 100,000 that cost 60,000, and 50,000 whose
      // cost is unknown (in the sales, in no profit). One in November.
      Future<void> sale(int no, DateTime at, int net, int? cost) async {
        final invoice = await insertInvoice(db,
            invoiceNo: no, createdAt: at, subtotalMinor: net);
        final item = await insertInvoiceItem(db,
            invoiceId: invoice, unitPriceMinor: net);
        await db.update(
          'invoice_items',
          {'net_base_minor': net, 'cost_base_minor': cost},
          where: 'id = ?',
          whereArgs: [item],
        );
      }

      await sale(1, day, 100000, 60000);
      await sale(2, day, 50000, null);
      await sale(3, DateTime(2026, 11, 20), 80000, 10000);

      // December's expenses: 15,000 of rent and 0.50 $ (5,000) of wages.
      await expenses.add(draft(rent, 15000, at: day));
      await expenses.add(draft(wages, 50, currency: 'USD', at: day));
      // November's are November's.
      await expenses.add(draft(rent, 15000, at: DateTime(2026, 11, 2)));

      final gross =
          await ProfitRepository(db).summary(from: december, to: january);
      final spent = await expenses.totals(from: december, to: january);
      expect(gross.netSalesBaseMinor, 150000);
      expect(gross.grossProfitBaseMinor, 40000);
      expect(spent.totalBaseMinor, 20000);
      expect(gross.netProfitBaseMinor(spent.totalBaseMinor), 20000);

      // A month that spent more than it earned is a loss, not zero.
      await expenses.add(draft(rent, 45000, at: day));
      final more = await expenses.totals(from: december, to: january);
      expect(gross.netProfitBaseMinor(more.totalBaseMinor), -25000);
    });
  });

  group('categories', () {
    test('the five presets in their order; a new one comes last', () async {
      final seeded = await expenses.categories();
      expect(
        [for (final c in seeded) c.presetKey],
        ['RENT', 'ELECTRICITY', 'SALARIES', 'TRANSPORT', 'OTHER'],
      );
      expect(seeded.every((c) => c.isPreset && c.name == null), isTrue);

      final id = await expenses.addCategory('  Internet ');
      final all = await expenses.categories();
      expect(all.last.id, id);
      expect(all.last.name, 'Internet');
      expect(all.last.isPreset, isFalse);
      expect(all.last.isActive, isTrue);
    });

    test('rename: a preset renamed to nothing gets its built-in name back; '
        'one of the shop\'s own keeps the name it had', () async {
      final rent = await category('RENT');
      await expenses.renameCategory(rent, ' Shop rent ');
      expect((await expenses.categories()).first.name, 'Shop rent');
      expect((await expenses.categories()).first.presetKey, 'RENT');
      await expenses.renameCategory(rent, '   ');
      expect((await expenses.categories()).first.name, isNull);

      final own = await expenses.addCategory('Internet');
      await expenses.renameCategory(own, 'Fibre');
      expect((await expenses.categories()).last.name, 'Fibre');
      await expenses.renameCategory(own, '');
      expect((await expenses.categories()).last.name, 'Fibre');
    });

    test('hide and show: a hidden category is not offered and keeps its '
        'expenses', () async {
      final transport = await category('TRANSPORT');
      final id = await expenses.add(draft(transport, 3000));
      await expenses.setCategoryActive(transport, false);
      expect(
        [for (final c in await expenses.categories()) c.presetKey],
        isNot(contains('TRANSPORT')),
      );
      final all = await expenses.categories(includeInactive: true);
      expect(all, hasLength(5));
      expect(all.firstWhere((c) => c.id == transport).isActive, isFalse);
      expect((await expenses.get(id))!.categoryPresetKey, 'TRANSPORT');
      await expenses.setCategoryActive(transport, true);
      expect(await expenses.categories(), hasLength(5));
    });

    test('delete: only a category nothing uses', () async {
      final rent = await category('RENT');
      final wages = await category('SALARIES');
      final own = await expenses.addCategory('Internet');
      await expenses.add(draft(rent, 1000));
      await expenses.saveRecurring(RecurringExpense(
        categoryId: wages,
        amountMinor: 1000,
        currencyCode: 'SYP',
        dayOfMonth: 28,
        startMonth: '2026-12',
      ));

      expect(await expenses.categoryInUse(rent), isTrue);
      expect(await expenses.categoryInUse(wages), isTrue);
      expect(await expenses.categoryInUse(own), isFalse);
      for (final used in [rent, wages]) {
        await expectLater(
          expenses.deleteCategory(used),
          throwsA(isA<ExpenseCategoryInUseException>()),
        );
      }
      // The database refuses it too, whoever asks.
      await expectLater(
        db.delete('expense_categories', where: 'id = ?', whereArgs: [rent]),
        throwsA(isA<DatabaseException>()),
      );
      await expenses.deleteCategory(own);
      expect(await expenses.categories(includeInactive: true), hasLength(5));
    });
  });

  group('monthly recurring expenses', () {
    Future<int> template({
      int day = 15,
      String start = '2026-12',
      int amount = 500000,
      String currency = 'SYP',
      bool active = true,
      bool drawer = false,
      String? note,
    }) async =>
        expenses.saveRecurring(RecurringExpense(
          categoryId: await category('RENT'),
          amountMinor: amount,
          currencyCode: currency,
          dayOfMonth: day,
          startMonth: start,
          isActive: active,
          fromDrawer: drawer,
          note: note,
        ));

    Future<List<int?>> dueOn(DateTime now) async => [
          for (final due in await expenses.dueRecurring(now: now))
            due.recurring.id,
        ];

    test('saved, read back and changed — the first month stays', () async {
      final id = await template(note: ' shop ', drawer: true);
      var saved = (await expenses.recurring()).single;
      expect(saved.id, id);
      expect(saved.categoryPresetKey, 'RENT');
      expect(saved.amountMinor, 500000);
      expect(saved.dayOfMonth, 15);
      expect(saved.note, 'shop');
      expect(saved.fromDrawer, isTrue);
      expect(saved.isActive, isTrue);
      expect(saved.startMonth, '2026-12');

      expect(
        await expenses.saveRecurring(RecurringExpense(
          id: id,
          categoryId: saved.categoryId,
          amountMinor: 600000,
          currencyCode: 'SYP',
          dayOfMonth: 1,
          // Whatever a form passes, the month it began in is kept.
          startMonth: '2030-01',
        )),
        id,
      );
      saved = (await expenses.recurring()).single;
      expect(saved.amountMinor, 600000);
      expect(saved.dayOfMonth, 1);
      expect(saved.note, isNull);
      expect(saved.startMonth, '2026-12');

      await expectLater(template(amount: 0), throwsArgumentError);
    });

    test('due on its day and after it — not before, and never for a month '
        'before it began', () async {
      final id = await template(day: 15, start: '2026-12');
      expect(await dueOn(DateTime(2026, 12, 14, 23, 59)), isEmpty);
      expect(await dueOn(DateTime(2026, 12, 15)), [id]);
      expect(await dueOn(DateTime(2026, 12, 31, 22)), [id]);
      // November was before it existed.
      expect(await dueOn(DateTime(2026, 11, 20)), isEmpty);

      final dues = await expenses.dueRecurring(now: DateTime(2026, 12, 20));
      expect(dues.single.month, '2026-12');
      expect(dues.single.recurring.categoryPresetKey, 'RENT');
    });

    test('the last day stands in for the 31st in a shorter month', () async {
      final id = await template(day: 31, start: '2026-12');
      expect(await dueOn(DateTime(2026, 12, 30)), isEmpty);
      expect(await dueOn(DateTime(2026, 12, 31)), [id]);
      // February 2027 has 28 days, April 30.
      expect(await dueOn(DateTime(2027, 2, 27)), isEmpty);
      expect(await dueOn(DateTime(2027, 2, 28)), [id]);
      expect(await dueOn(DateTime(2027, 4, 29)), isEmpty);
      expect(await dueOn(DateTime(2027, 4, 30)), [id]);
      // A leap year: the 29th.
      expect(await dueOn(DateTime(2028, 2, 28)), isEmpty);
      expect(await dueOn(DateTime(2028, 2, 29)), [id]);
      expect(recurringDayIn(DateTime(2027, 2, 10), 31), 28);
      expect(recurringDayIn(DateTime(2027, 2, 10), 15), 15);
    });

    test('once a month: recorded, it is not due again until the next month; '
        'a second tap records nothing', () async {
      final id = await template(day: 5, drawer: true, note: 'shop');
      final now = DateTime(2026, 12, 7, 12);
      final due = (await expenses.dueRecurring(now: now)).single;

      final expenseId = await expenses.recordRecurring(due, now: now);
      expect(expenseId, isNotNull);
      // The second tap: nothing.
      expect(await expenses.recordRecurring(due, now: now), isNull);
      final saved = (await db.query('expenses')).single;
      expect(saved['id'], expenseId);
      expect(saved['recurring_id'], id);
      expect(saved['recurring_month'], '2026-12');
      expect(saved['amount_base_minor'], 500000);
      expect(saved['from_drawer'], 1);
      expect(saved['note'], 'shop');
      expect(saved['spent_at'], now.toUtc().millisecondsSinceEpoch);

      expect(await dueOn(now), isEmpty);
      expect(await dueOn(DateTime(2026, 12, 31)), isEmpty);
      // January: not before its day, then due again.
      expect(await dueOn(DateTime(2027, 1, 4)), isEmpty);
      expect(await dueOn(DateTime(2027, 1, 5)), [id]);

      // The database itself holds "one per month".
      await expectLater(
        db.insert('expenses', {
          ...saved,
          'id': null,
        }),
        throwsA(isA<DatabaseException>()),
      );
      // An expense of another origin in the same month answers nothing.
      await expenses.add(draft(await category('RENT'), 1, at: now));
      expect(await dueOn(DateTime(2027, 1, 5)), [id]);
    });

    test('recorded with the amount changed first: still THE expense of '
        'that month', () async {
      final power = await category('ELECTRICITY');
      await template(day: 1);
      final now = DateTime(2026, 12, 3, 9);
      final due = (await expenses.dueRecurring(now: now)).single;
      final id = await expenses.recordRecurring(
        due,
        now: now,
        draft: draft(power, 432100, at: now, note: 'bill'),
      );
      final saved = await row(id!);
      expect(saved['amount_minor'], 432100);
      expect(saved['category_id'], power);
      expect(saved['note'], 'bill');
      expect(saved['recurring_month'], '2026-12');
      expect(await dueOn(now), isEmpty);
      // The template is what it was.
      expect((await expenses.recurring()).single.amountMinor, 500000);
    });

    test('a paused one is not due; a currency without a rate cannot be '
        'recorded yet and stays due', () async {
      await template(day: 1, active: false);
      final dollars = await template(day: 1, amount: 2500, currency: 'USD');
      final now = DateTime(2026, 12, 10);
      expect(await dueOn(now), [dollars]);

      final due = (await expenses.dueRecurring(now: now)).single;
      await expectLater(
        expenses.recordRecurring(due, now: now),
        throwsA(isA<ExpenseRateMissingException>()),
      );
      expect(await db.query('expenses'), isEmpty);
      expect(await dueOn(now), [dollars]);

      await rateUsd(14000);
      await expenses.recordRecurring(due, now: now);
      expect((await db.query('expenses')).single['amount_base_minor'], 350000);
      expect(await dueOn(now), isEmpty);
    });

    test('several are due in the order of their day; deleting a template '
        'keeps what it recorded', () async {
      final late = await template(day: 20);
      final early = await template(day: 2);
      final now = DateTime(2026, 12, 25);
      expect(await dueOn(now), [early, late]);

      final due = (await expenses.dueRecurring(now: now)).first;
      final expenseId = await expenses.recordRecurring(due, now: now);
      await expenses.deleteRecurring(early);
      final kept = await row(expenseId!);
      expect(kept['recurring_id'], isNull);
      expect(kept['amount_base_minor'], 500000);
      expect(await dueOn(now), [late]);
      expect((await expenses.recurring()).single.id, late);
    });

    test('the month key is the LOCAL month', () {
      expect(expenseMonthKey(DateTime(2026, 12, 31, 23, 59)), '2026-12');
      expect(expenseMonthKey(DateTime(2027, 1, 1)), '2027-01');
      expect(expenseMonthKey(DateTime(987, 3, 9)), '0987-03');
    });
  });
}
