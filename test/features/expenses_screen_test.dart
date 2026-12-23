import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/features/expenses/expense_categories_screen.dart';
import 'package:souqi/features/expenses/expense_dialogs.dart';
import 'package:souqi/features/expenses/expense_form_screen.dart';
import 'package:souqi/features/expenses/expense_text.dart';
import 'package:souqi/features/expenses/expense_widgets.dart';
import 'package:souqi/features/expenses/expenses_screen.dart';
import 'package:souqi/features/expenses/recurring_expenses_screen.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'expense_test_kit.dart';

/// EXPENSES on screen (app 1.2.0): the month and its totals, recording,
/// the PIN and the audit line in front of an edit and a delete, the
/// categories, the monthly expenses and their reminder — and none of it for
/// a shop that did not switch the profit reports on.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late AppDatabase database;

  setUp(() async {
    database = await openTestDb();
    FeatureGate.switchOn([Feature.profit]);
  });
  tearDown(() async {
    FeatureGate.reset();
    await database.close();
  });

  Finder key(String value) => find.byKey(ValueKey(value));

  Future<List<Map<String, Object?>>> rows(
    WidgetTester tester, [
    String table = 'expenses',
  ]) =>
      onDb(tester, () => table == 'audit_log'
          ? sensitive(database.db)
          : database.db.query(table, orderBy: 'id ASC'));

  Future<int> preset(WidgetTester tester, String presetKey) =>
      onDb(tester, () => presetCategory(database, presetKey));

  Future<void> withPin(WidgetTester tester) => onDb(tester, () async {
        await PinRepository(SettingsRepository(database.db)).set('2580');
        return true;
      });

  Future<void> typePin(WidgetTester tester) async {
    await tester.enterText(key('pin-entry-field'), '2580');
    await tester.tap(key('pin-entry-ok'));
    await animated(tester);
  }

  String amountIn(WidgetTester tester, String fieldKey) => tester
      .widget<TextField>(
        find.descendant(of: key(fieldKey), matching: find.byType(TextField)),
      )
      .controller!
      .text;

  group('the month', () {
    testWidgets('an empty month says so; an expense is recorded from the '
        'button, with no PIN, and shows in the total', (tester) async {
      await withPin(tester);
      final rent = await preset(tester, 'RENT');
      await pumpExpenses(tester, database, const ExpensesScreen());

      expect(find.text('Expenses'), findsOneWidget);
      expect(find.text('December 2026'), findsOneWidget);
      expect(key('expenses-empty'), findsOneWidget);
      expect(find.text('No expenses in this period'), findsOneWidget);
      // Nothing is due, so no reminder is drawn.
      expect(key('expense-due-card'), findsNothing);

      await tester.tap(key('expense-add'));
      await animated(tester);
      expect(key('expense-form'), findsOneWidget);
      // Recording asks for no PIN, even though one is set.
      expect(key('pin-entry-dialog'), findsNothing);

      // Saved empty: it says what is missing and nothing is written.
      await tester.tap(key('expense-save'));
      await settle(tester, 4);
      expect(find.text('Choose a category'), findsOneWidget);
      expect(find.text('Enter an amount greater than zero'), findsOneWidget);
      expect(await rows(tester), isEmpty);

      await tester.tap(key('expense-category-$rent'));
      await settle(tester, 2);
      await tester.enterText(key('expense-amount'), '500000');
      await tester.enterText(key('expense-note'), 'December');
      await tester.tap(key('expense-drawer'));
      await settle(tester, 2);
      await tester.tap(key('expense-save'));
      await animated(tester);

      expect(key('expense-form'), findsNothing);
      expect(find.text('Expense saved'), findsOneWidget);
      final saved = (await rows(tester)).single;
      expect(saved['category_id'], rent);
      expect(saved['amount_base_minor'], 500000);
      expect(saved['note'], 'December');
      expect(saved['from_drawer'], 1);
      // Dated now, by the app's clock.
      expect(saved['spent_at'], expenseNow.toUtc().millisecondsSinceEpoch);

      expect(key('expenses-empty'), findsNothing);
      expect(
        find.descendant(
            of: key('expenses-total-card'),
            matching: find.textContaining('500,000')),
        findsWidgets,
      );
      expect(tester.widget<Text>(key('expenses-total')).data,
          contains('500,000'));
      expect(tester.widget<Text>(key('expenses-drawer-total')).data,
          startsWith('From the drawer: 500,000'));
      final row = key('expense-row-${saved['id']}');
      expect(find.descendant(of: row, matching: find.text('Rent')),
          findsOneWidget);
      expect(find.descendant(of: row, matching: find.text('December')),
          findsOneWidget);
      expect(find.descendant(of: row, matching: find.text('From the drawer')),
          findsOneWidget);
      // Recording is not an audited action.
      expect(await rows(tester, 'audit_log'), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('total, the part from the drawer and the categories, the '
        'biggest first; the months before; a custom month comes back with '
        '"This month"', (tester) async {
      await onDb(tester, () async {
        await seedExpense(database, preset: 'RENT', amountMinor: 500000);
        await seedExpense(database,
            preset: 'ELECTRICITY', amountMinor: 40000, drawer: true);
        await seedExpense(database,
            preset: 'ELECTRICITY', amountMinor: 25000, drawer: true);
        await seedExpense(database,
            preset: 'SALARIES',
            amountMinor: 900000,
            at: DateTime(2026, 11, 28),
            note: 'November wages');
        return true;
      });
      final power = await preset(tester, 'ELECTRICITY');
      final rent = await preset(tester, 'RENT');
      await pumpExpenses(tester, database, const ExpensesScreen());

      expect(tester.widget<Text>(key('expenses-total')).data,
          contains('565,000'));
      expect(tester.widget<Text>(key('expenses-drawer-total')).data,
          contains('65,000'));
      // Rent above electricity: by amount.
      expect(
        tester.getTopLeft(key('expenses-category-$rent')).dy,
        lessThan(tester.getTopLeft(key('expenses-category-$power')).dy),
      );
      expect(
        find.descendant(
            of: key('expenses-category-$power'),
            matching: find.textContaining('65,000')),
        findsOneWidget,
      );
      expect(find.text('November wages'), findsNothing);
      // The current month: no later one to go to, nothing to come back to.
      expect(tester.widget<IconButton>(key('expenses-next')).onPressed, isNull);
      expect(key('expenses-this-month'), findsNothing);

      await tester.tap(key('expenses-prev'));
      await settle(tester);
      expect(find.text('November 2026'), findsOneWidget);
      expect(find.text('November wages'), findsOneWidget);
      expect(tester.widget<Text>(key('expenses-total')).data,
          contains('900,000'));
      expect(key('expenses-drawer-total'), findsNothing);
      expect(key('expenses-this-month'), findsOneWidget);
      expect(
          tester.widget<IconButton>(key('expenses-next')).onPressed, isNotNull);

      await tester.tap(key('expenses-prev'));
      await settle(tester);
      expect(find.text('October 2026'), findsOneWidget);
      expect(key('expenses-empty'), findsOneWidget);

      await tester.tap(key('expenses-this-month'));
      await settle(tester);
      expect(find.text('December 2026'), findsOneWidget);
      expect(key('expenses-this-month'), findsNothing);

      await tester.tap(key('expenses-prev'));
      await settle(tester);
      await tester.tap(key('expenses-next'));
      await settle(tester);
      expect(find.text('December 2026'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('another currency: refused until it has a rate, then shown '
        'in its own money and in the base currency', (tester) async {
      final other = await preset(tester, 'OTHER');
      await pumpExpenses(tester, database, const ExpenseFormScreen());

      await tester.tap(key('expense-category-$other'));
      await tester.enterText(key('expense-amount'), '12.50');
      await tester.tap(key('expense-currency-USD'));
      await settle(tester, 2);
      await tester.tap(key('expense-save'));
      await animated(tester);
      expect(
        find.text(
            'Set the exchange rate for USD first (Settings → Currencies)'),
        findsOneWidget,
      );
      expect(key('expense-form'), findsOneWidget);
      expect(await rows(tester), isEmpty);
      // The button works again.
      expect(
          tester.widget<FilledButton>(key('expense-save')).onPressed, isNotNull);

      await onDb(tester, () async {
        await rateDollar(database);
        return true;
      });
      await tester.tap(key('expense-save'));
      await animated(tester);
      final saved = (await rows(tester)).single;
      expect(saved['amount_minor'], 1250);
      expect(saved['currency_code'], 'USD');
      expect(saved['amount_base_minor'], 162500);

      await pumpExpenses(tester, database, const ExpensesScreen());
      final row = key('expense-row-${saved['id']}');
      expect(find.descendant(of: row, matching: find.textContaining('12.50')),
          findsOneWidget);
      expect(
          find.descendant(of: row, matching: find.textContaining('162,500')),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('no silent edit, no silent delete', () {
    testWidgets('without a PIN: a tap opens the expense, the change is '
        'saved and logged with what the amount was', (tester) async {
      final id =
          await onDb(tester, () => seedExpense(database, note: 'December'));
      final power = await preset(tester, 'ELECTRICITY');
      await pumpExpenses(tester, database, const ExpensesScreen());

      await tester.tap(key('expense-row-$id'));
      await animated(tester);
      expect(key('pin-entry-dialog'), findsNothing);
      expect(find.text('Edit expense'), findsOneWidget);
      expect(amountIn(tester, 'expense-amount'), '500000');
      expect(tester.widget<TextField>(key('expense-note')).controller!.text,
          'December');

      await tester.enterText(key('expense-amount'), '450000');
      await tester.tap(key('expense-category-$power'));
      await settle(tester, 2);
      await tester.tap(key('expense-save'));
      await animated(tester);

      final saved = (await rows(tester)).single;
      expect(saved['amount_base_minor'], 450000);
      expect(saved['category_id'], power);
      // The day it counts on did not move.
      expect(
        saved['spent_at'],
        expenseNow
            .subtract(const Duration(days: 2))
            .toUtc()
            .millisecondsSinceEpoch,
      );
      final log = (await rows(tester, 'audit_log')).single;
      expect(log['action'], 'EXPENSE_EDIT');
      expect(log['entity_id'], id);
      expect(jsonDecode(log['details'] as String),
          {'category': 'Electricity', 'amount': 450000, 'was': 500000});
      expect(
        find.descendant(
            of: key('expense-row-$id'), matching: find.text('Electricity')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('with a PIN: an edit and a delete ask for it first — '
        'cancelled, nothing opens and nothing changes', (tester) async {
      await withPin(tester);
      final id = await onDb(tester, () => seedExpense(database));
      await pumpExpenses(tester, database, const ExpensesScreen());

      await tester.tap(key('expense-row-$id'));
      await animated(tester);
      expect(key('pin-entry-dialog'), findsOneWidget);
      expect(find.text('Enter the PIN to edit an expense.'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await animated(tester);
      expect(key('expense-form'), findsNothing);

      await tester.tap(key('expense-menu-$id'));
      await animated(tester);
      await tester.tap(key('expense-menu-delete'));
      await animated(tester);
      expect(key('pin-entry-dialog'), findsOneWidget);
      expect(find.text('Enter the PIN to delete an expense.'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await animated(tester);
      expect(find.byType(ExpenseConfirmDialog), findsNothing);
      expect(await rows(tester), hasLength(1));
      expect(await rows(tester, 'audit_log'), isEmpty);

      // With the PIN the edit opens…
      await tester.tap(key('expense-menu-$id'));
      await animated(tester);
      await tester.tap(key('expense-menu-edit'));
      await animated(tester);
      await typePin(tester);
      expect(key('expense-form'), findsOneWidget);
      await tester.pageBack();
      await animated(tester);

      // …and the delete asks once more, then says what it deletes.
      await tester.tap(key('expense-menu-$id'));
      await animated(tester);
      await tester.tap(key('expense-menu-delete'));
      await animated(tester);
      await typePin(tester);
      expect(key('expense-delete-dialog'), findsOneWidget);
      expect(
        find.textContaining('Rent — 500,000'),
        findsOneWidget,
      );
      // Cancel keeps it.
      await tester.tap(key('expense-confirm-cancel'));
      await animated(tester);
      expect(await rows(tester), hasLength(1));

      await tester.tap(key('expense-menu-$id'));
      await animated(tester);
      await tester.tap(key('expense-menu-delete'));
      await animated(tester);
      await typePin(tester);
      await tester.tap(key('expense-confirm-ok'));
      await animated(tester);

      expect(await rows(tester), isEmpty);
      expect(find.text('Expense deleted'), findsOneWidget);
      expect(key('expense-row-$id'), findsNothing);
      expect(key('expenses-empty'), findsOneWidget);
      final log = (await rows(tester, 'audit_log')).single;
      expect(log['action'], 'EXPENSE_DELETE');
      expect(jsonDecode(log['details'] as String),
          {'category': 'Rent', 'amount': 500000});
      expect(tester.takeException(), isNull);
    });
  });

  group('the monthly reminder', () {
    testWidgets('due: one tap records it for the month and the card goes; '
        'the app recorded nothing by itself', (tester) async {
      final id =
          await onDb(tester, () => seedRecurring(database, note: 'the shop'));
      await pumpExpenses(tester, database, const ExpensesScreen());

      expect(key('expense-due-card'), findsOneWidget);
      expect(find.text('Monthly expenses due'), findsOneWidget);
      expect(find.textContaining('Rent — 500,000'), findsOneWidget);
      expect(find.textContaining('is due this month'), findsOneWidget);
      expect(await rows(tester), isEmpty, reason: 'only a reminder');

      await tester.tap(key('expense-due-record-$id'));
      await animated(tester);

      final saved = (await rows(tester)).single;
      expect(saved['recurring_id'], id);
      expect(saved['recurring_month'], '2026-12');
      expect(saved['amount_base_minor'], 500000);
      expect(saved['note'], 'the shop');
      expect(saved['spent_at'], expenseNow.toUtc().millisecondsSinceEpoch);
      expect(find.text('Rent recorded'), findsOneWidget);
      expect(key('expense-due-card'), findsNothing);
      expect(key('expense-row-${saved['id']}'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('"Change amount" opens it filled in; saved, it is THE '
        'expense of the month', (tester) async {
      final id = await onDb(tester, () => seedRecurring(database));
      final rent = await preset(tester, 'RENT');
      await pumpExpenses(tester, database, const ExpensesScreen());

      await tester.tap(key('expense-due-change-$id'));
      await animated(tester);
      expect(key('expense-form'), findsOneWidget);
      expect(amountIn(tester, 'expense-amount'), '500000');
      expect(
        tester.widget<ChoiceChip>(key('expense-category-$rent')).selected,
        isTrue,
      );
      await tester.enterText(key('expense-amount'), '480000');
      await tester.tap(key('expense-save'));
      await animated(tester);

      final saved = (await rows(tester)).single;
      expect(saved['amount_base_minor'], 480000);
      expect(saved['recurring_id'], id);
      expect(saved['recurring_month'], '2026-12');
      expect(key('expense-due-card'), findsNothing);
      // The template keeps its amount for next month.
      expect((await rows(tester, 'recurring_expenses')).single['amount_minor'],
          500000);
      expect(tester.takeException(), isNull);
    });

    testWidgets('not before its day, and not while paused', (tester) async {
      await onDb(tester, () async {
        await seedRecurring(database, day: 25);
        await seedRecurring(database,
            preset: 'SALARIES', day: 1, active: false);
        return true;
      });
      await pumpExpenses(tester, database, const ExpensesScreen());
      expect(key('expense-due-card'), findsNothing);

      // The 25th has come.
      await pumpExpenses(tester, database, const ExpensesScreen(),
          now: DateTime(2026, 12, 25, 9));
      expect(key('expense-due-card'), findsOneWidget);
      expect(find.textContaining('Rent — 500,000'), findsOneWidget);
      expect(find.textContaining('Salaries'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a currency without a rate: it says so and stays due',
        (tester) async {
      final id = await onDb(
        tester,
        () => seedRecurring(database, amountMinor: 2500, currency: 'USD'),
      );
      await pumpExpenses(tester, database, const ExpensesScreen());
      await tester.tap(key('expense-due-record-$id'));
      await animated(tester);
      expect(
        find.text(
            'Set the exchange rate for USD first (Settings → Currencies)'),
        findsOneWidget,
      );
      expect(await rows(tester), isEmpty);
      expect(key('expense-due-card'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the home screen and the sale menu', () {
    testWidgets('profit reports off: no tile, no reminder, no menu item — '
        'whatever is due', (tester) async {
      FeatureGate.reset();
      await onDb(tester, () => seedRecurring(database));
      await pumpExpenses(tester, database, const HomeScreen());
      expect(find.text('Expenses'), findsNothing);
      expect(key('expense-due-card'), findsNothing);

      await pumpExpenses(tester, database, const SaleScreen());
      await tester.tap(find.byType(PopupMenuButton<void>));
      await animated(tester);
      expect(key('sale-menu-expense'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('profit reports on: the tile opens the screen, and the '
        'reminder records from the home', (tester) async {
      final id = await onDb(tester, () => seedRecurring(database));
      await pumpExpenses(tester, database, const HomeScreen());

      expect(key('expense-due-card'), findsOneWidget);
      expect(find.textContaining('Rent — 500,000'), findsOneWidget);
      await tester.tap(key('expense-due-record-$id'));
      await animated(tester);
      expect((await rows(tester)).single['recurring_id'], id);
      expect(key('expense-due-card'), findsNothing);

      final tile = find.text('Expenses');
      expect(tile, findsOneWidget);
      await tester.ensureVisible(tile);
      await settle(tester, 4);
      await tester.tap(tile);
      await animated(tester);
      expect(find.byType(ExpensesScreen), findsOneWidget);
      expect(key('expenses-total-card'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('figures behind the PIN: the home says only how many are '
        'due, and the way in asks for the PIN', (tester) async {
      await withPin(tester);
      await onDb(tester, () async {
        await SettingsRepository(database.db)
            .setBool(SettingsKeys.adminRequirePin, true);
        await seedRecurring(database);
        await seedRecurring(database, preset: 'SALARIES', day: 1);
        return true;
      });
      await pumpExpenses(tester, database, const HomeScreen());

      expect(key('expense-due-card'), findsOneWidget);
      expect(find.text('Monthly expenses due: 2'), findsOneWidget);
      // No amount, nothing to record.
      expect(find.textContaining('500,000'), findsNothing);
      expect(find.text('Record'), findsNothing);

      await tester.tap(key('expense-due-open'));
      await animated(tester);
      expect(key('pin-entry-dialog'), findsOneWidget);
      expect(find.byType(ExpensesScreen), findsNothing);
      await typePin(tester);
      expect(find.byType(ExpensesScreen), findsOneWidget);
      // Inside, the amounts and the one-tap Record are there.
      expect(find.textContaining('Rent — 500,000'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('"Record expense" in the sale menu opens the form; the '
        'sale is where it was', (tester) async {
      final power = await preset(tester, 'ELECTRICITY');
      await pumpExpenses(tester, database, const SaleScreen());
      await tester.tap(find.byType(PopupMenuButton<void>));
      await animated(tester);
      expect(find.text('Record expense'), findsOneWidget);
      await tester.tap(key('sale-menu-expense'));
      await animated(tester);
      expect(key('expense-form'), findsOneWidget);

      await tester.tap(key('expense-category-$power'));
      await tester.enterText(key('expense-amount'), '7500');
      await tester.tap(key('expense-save'));
      await animated(tester);
      expect(key('expense-form'), findsNothing);
      expect(find.byType(SaleScreen), findsOneWidget);
      expect((await rows(tester)).single['amount_base_minor'], 7500);
      expect(tester.takeException(), isNull);
    });
  });

  group('categories', () {
    testWidgets('add, no two with one name, rename, and a preset renamed '
        'to nothing is itself again', (tester) async {
      final rent = await preset(tester, 'RENT');
      await pumpExpenses(tester, database, const ExpenseCategoriesScreen());

      for (final name in [
        'Rent',
        'Electricity',
        'Salaries',
        'Transport',
        'Other',
      ]) {
        expect(find.text(name), findsOneWidget);
      }

      // A new one.
      await tester.tap(key('expense-category-add'));
      await animated(tester);
      expect(find.byType(ExpenseCategoryNameDialog), findsOneWidget);
      await tester.tap(key('expense-category-name-save'));
      await settle(tester, 4);
      expect(find.text('Enter a name'), findsOneWidget);
      await tester.enterText(key('expense-category-name'), 'rent');
      await tester.tap(key('expense-category-name-save'));
      await settle(tester, 4);
      expect(find.text('There is already a category with this name'),
          findsOneWidget);
      await tester.enterText(key('expense-category-name'), 'Internet');
      await tester.tap(key('expense-category-name-save'));
      await animated(tester);
      expect(find.byType(ExpenseCategoryNameDialog), findsNothing);
      expect(find.text('Internet'), findsOneWidget);
      expect((await rows(tester, 'expense_categories')).last['name'],
          'Internet');

      // The preset gets the shop's own name…
      await tester.tap(key('expense-category-menu-$rent'));
      await animated(tester);
      await tester.tap(key('expense-category-rename'));
      await animated(tester);
      expect(
        find.text('Leave empty to use the built-in name (Rent)'),
        findsOneWidget,
      );
      await tester.enterText(key('expense-category-name'), 'Shop rent');
      await tester.tap(key('expense-category-name-save'));
      await animated(tester);
      expect(find.text('Shop rent'), findsOneWidget);
      expect(find.text('Rent'), findsNothing);

      // …and, renamed to nothing, its built-in one back.
      await tester.tap(key('expense-category-menu-$rent'));
      await animated(tester);
      await tester.tap(key('expense-category-rename'));
      await animated(tester);
      await tester.enterText(key('expense-category-name'), '');
      await tester.tap(key('expense-category-name-save'));
      await animated(tester);
      expect(find.text('Rent'), findsOneWidget);
      expect((await rows(tester, 'expense_categories')).first['name'], isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('hidden with its switch, it is no longer offered; one in '
        'use is not deleted — it is hidden instead; an unused one goes',
        (tester) async {
      final rent = await preset(tester, 'RENT');
      final transport = await preset(tester, 'TRANSPORT');
      final other = await preset(tester, 'OTHER');
      await onDb(tester, () => seedExpense(database));
      await pumpExpenses(tester, database, const ExpenseCategoriesScreen());

      await tester.tap(key('expense-category-active-$transport'));
      await animated(tester);
      expect(
        find.descendant(
            of: key('expense-category-row-$transport'),
            matching: find.text('Hidden')),
        findsOneWidget,
      );

      // In use: explained, with "Hide".
      await tester.tap(key('expense-category-menu-$rent'));
      await animated(tester);
      await tester.tap(key('expense-category-delete'));
      await animated(tester);
      expect(key('expense-category-in-use'), findsOneWidget);
      expect(find.text('This category is in use'), findsOneWidget);
      await tester.tap(key('expense-confirm-ok'));
      await animated(tester);
      var stored = await rows(tester, 'expense_categories');
      expect(stored, hasLength(5));
      expect(stored.firstWhere((c) => c['id'] == rent)['is_active'], 0);
      expect(stored.firstWhere((c) => c['id'] == transport)['is_active'], 0);

      // Unused: asked, then deleted.
      await tester.tap(key('expense-category-menu-$other'));
      await animated(tester);
      await tester.tap(key('expense-category-delete'));
      await animated(tester);
      expect(find.text('Delete "Other"?'), findsOneWidget);
      await tester.tap(key('expense-confirm-ok'));
      await animated(tester);
      stored = await rows(tester, 'expense_categories');
      expect(stored, hasLength(4));
      expect(find.text('Other'), findsNothing);

      // The form offers what is left — and keeps the hidden category of an
      // expense that already has it.
      await pumpExpenses(tester, database, const ExpenseFormScreen());
      expect(key('expense-category-$rent'), findsNothing);
      expect(key('expense-category-$transport'), findsNothing);
      expect(
        find.descendant(
            of: find.byType(ExpenseCategoryChips),
            matching: find.byType(ChoiceChip)),
        findsNWidgets(2),
      );
      final kept = await onDb(
        tester,
        () async => (await ExpenseRepository(database.db).list()).single,
      );
      await pumpExpenses(tester, database, ExpenseFormScreen(expense: kept));
      expect(key('expense-category-$rent'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('monthly expenses', () {
    testWidgets('none yet; one is added with its day; changed; deleted — '
        'what it recorded stays', (tester) async {
      final wages = await preset(tester, 'SALARIES');
      await pumpExpenses(tester, database, const RecurringExpensesScreen());
      expect(key('expense-recurring-empty'), findsOneWidget);

      await tester.tap(key('expense-recurring-add'));
      await animated(tester);
      expect(key('expense-recurring-form'), findsOneWidget);
      await tester.tap(key('expense-recurring-save'));
      await settle(tester, 4);
      expect(find.text('Choose a category'), findsOneWidget);
      await tester.tap(key('expense-category-$wages'));
      await tester.enterText(key('expense-recurring-amount'), '900000');
      // The day: the 28th.
      await tester.tap(key('expense-recurring-day'));
      await animated(tester);
      final day28 = find.text('28');
      await tester.scrollUntilVisible(
        day28,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(day28);
      await animated(tester);
      await tester.tap(key('expense-recurring-save'));
      await animated(tester);

      var stored = (await rows(tester, 'recurring_expenses')).single;
      expect(stored['category_id'], wages);
      expect(stored['amount_minor'], 900000);
      expect(stored['day_of_month'], 28);
      expect(stored['is_active'], 1);
      // From the month it was created in.
      expect(stored['start_month'], '2026-12');
      final id = stored['id'] as int;
      expect(find.text('Monthly expense saved'), findsOneWidget);
      expect(find.text('Salaries'), findsOneWidget);
      expect(find.textContaining('Day 28 of every month · 900,000'),
          findsOneWidget);

      // Paused from its form.
      await tester.tap(key('expense-recurring-row-$id'));
      await animated(tester);
      expect(amountIn(tester, 'expense-recurring-amount'), '900000');
      final active = key('expense-recurring-active');
      await tester.ensureVisible(active);
      await settle(tester, 4);
      await tester.tap(active);
      await settle(tester, 2);
      final save = key('expense-recurring-save');
      await tester.ensureVisible(save);
      await settle(tester, 4);
      await tester.tap(save);
      await animated(tester);
      stored = (await rows(tester, 'recurring_expenses')).single;
      expect(stored['is_active'], 0);
      expect(stored['start_month'], '2026-12');
      expect(find.textContaining('Paused'), findsOneWidget);

      // Deleted: asked first; the expense it once recorded stays.
      await onDb(tester, () async {
        await database.db.insert('expenses', {
          'category_id': wages,
          'amount_minor': 900000,
          'currency_code': 'SYP',
          'rate_num': 1,
          'rate_den': 1,
          'amount_base_minor': 900000,
          'spent_at': 1,
          'recurring_id': id,
          'recurring_month': '2026-12',
          'created_at': 1,
          'updated_at': 1,
        });
        return true;
      });
      await tester.tap(key('expense-recurring-menu-$id'));
      await animated(tester);
      await tester.tap(key('expense-recurring-delete'));
      await animated(tester);
      expect(find.text('Delete this monthly expense?'), findsOneWidget);
      await tester.tap(key('expense-confirm-ok'));
      await animated(tester);
      expect(await rows(tester, 'recurring_expenses'), isEmpty);
      final kept = (await rows(tester)).single;
      expect(kept['recurring_id'], isNull);
      expect(kept['amount_base_minor'], 900000);
      expect(key('expense-recurring-empty'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('in Arabic, English and Turkish', () {
    const words = {
      'en': (
        title: 'Expenses',
        rent: 'Rent',
        power: 'Electricity',
        wages: 'Salaries',
        transport: 'Transport',
        other: 'Other',
        total: 'Total expenses',
        due: 'Monthly expenses due',
        record: 'Record',
        drawer: 'From the drawer',
        add: 'Add expense',
      ),
      'ar': (
        title: 'المصاريف',
        rent: 'الإيجار',
        power: 'الكهرباء',
        wages: 'الرواتب',
        transport: 'النقل',
        other: 'أخرى',
        total: 'إجمالي المصاريف',
        due: 'مصاريف شهرية مستحقة',
        record: 'تسجيل',
        drawer: 'من الدرج',
        add: 'إضافة مصروف',
      ),
      'tr': (
        title: 'Giderler',
        rent: 'Kira',
        power: 'Elektrik',
        wages: 'Maaşlar',
        transport: 'Nakliye',
        other: 'Diğer',
        total: 'Toplam gider',
        due: 'Zamanı gelen aylık giderler',
        record: 'Kaydet',
        drawer: 'Kasadan',
        add: 'Gider ekle',
      ),
    };

    for (final MapEntry(key: locale, value: w) in words.entries) {
      testWidgets('the screen, the reminder and the form ($locale)',
          (tester) async {
        await onDb(tester, () async {
          for (final presetKey in [
            'RENT',
            'ELECTRICITY',
            'SALARIES',
            'TRANSPORT',
            'OTHER',
          ]) {
            await seedExpense(database,
                preset: presetKey, amountMinor: 1000, drawer: true);
          }
          // The shop's own name is shown as it was typed, in any language.
          final own =
              await ExpenseRepository(database.db).addCategory('Çay & قهوة');
          await ExpenseRepository(database.db).renameCategory(own, 'Çay & قهوة');
          await seedRecurring(database, preset: 'SALARIES');
          return true;
        });
        await pumpExpenses(tester, database, const ExpensesScreen(),
            locale: locale);

        expect(find.text(w.title), findsOneWidget);
        expect(find.text(w.total), findsOneWidget);
        expect(find.text(w.due), findsOneWidget);
        expect(find.text(w.record), findsOneWidget);
        expect(find.text(w.add), findsOneWidget);
        expect(find.text(w.drawer), findsNWidgets(5));
        for (final name in [w.rent, w.power, w.transport, w.other]) {
          // Once in "by category", once on its row.
          expect(find.text(name), findsNWidgets(2), reason: name);
        }
        expect(find.textContaining(w.wages), findsNWidgets(3));

        final l10n = lookupAppLocalizations(Locale(locale));
        expect(expenseCategoryLabel(l10n, presetKey: 'RENT'), w.rent);
        expect(expenseCategoryLabel(l10n, presetKey: 'RENT', name: ' '),
            w.rent);
        expect(
          expenseCategoryLabel(l10n, presetKey: 'RENT', name: 'Dükkân'),
          'Dükkân',
        );
        expect(expenseCategoryLabel(l10n, name: 'Çay & قهوة'), 'Çay & قهوة');
        expect(expensePresetLabel(l10n, 'NOPE'), isNull);

        await tester.tap(key('expense-add'));
        await animated(tester);
        expect(find.text(w.add), findsWidgets);
        for (final name in [w.rent, w.power, w.wages, w.transport, w.other]) {
          expect(find.widgetWithText(ChoiceChip, name), findsOneWidget);
        }
        expect(find.widgetWithText(ChoiceChip, 'Çay & قهوة'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
