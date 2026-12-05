import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/domain/models/expense.dart';
import 'package:souqi/features/expenses/expense_categories_screen.dart';
import 'package:souqi/features/expenses/expense_dialogs.dart';
import 'package:souqi/features/expenses/expense_form_screen.dart';
import 'package:souqi/features/expenses/expenses_screen.dart';
import 'package:souqi/features/expenses/recurring_expenses_screen.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'expense_test_kit.dart';
import 'turkish_test_kit.dart';

/// THE EXPENSES SCREENS ON THE SMALLEST PHONE (app 1.2.0): 360×640 at font
/// scale 1.3 with the REAL fonts and the app's theme, in Arabic, English
/// and Turkish, with names and amounts as long as real ones get and the
/// keyboard up on the forms — nothing may overflow.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  const phone = Size(360, 640);
  const keyboardInset = 280.0;
  const longCategory = 'صيانة البرادات والمكيفات وأجور الفنيين';
  const longNote =
      'Fatura no. 2026/12-000451 — جزء أول من الدفعة، الباقي في الشهر القادم';

  late AppDatabase database;

  setUp(() async {
    database = await openTestDb();
    FeatureGate.switchOn([Feature.profit]);
  });
  tearDown(() async {
    FeatureGate.reset();
    RegionFormats.reset();
    await database.close();
  });

  Finder key(String value) => find.byKey(ValueKey(value));

  /// A busy month: every preset, a long category of the shop's own, big
  /// amounts, dollars, long notes, drawer marks — and three reminders.
  Future<int> seed(WidgetTester tester) => onDb(tester, () async {
        await rateDollar(database);
        final repository = ExpenseRepository(database.db);
        final own = await repository.addCategory(longCategory);
        for (final (preset, amount) in [
          ('RENT', 125000000),
          ('ELECTRICITY', 4350000),
          ('SALARIES', 987654321),
          ('TRANSPORT', 250000),
          ('OTHER', 99999),
        ]) {
          await seedExpense(database,
              preset: preset, amountMinor: amount, note: longNote, drawer: true);
        }
        await repository.add(ExpenseDraft(
          categoryId: own,
          amountMinor: 123456789,
          currencyCode: 'USD',
          spentAt: expenseNow.subtract(const Duration(days: 1)),
          note: longNote,
          fromDrawer: true,
        ));
        await seedRecurring(database, amountMinor: 125000000, note: longNote);
        await seedRecurring(database,
            preset: 'SALARIES', amountMinor: 987654321, day: 1);
        await repository.saveRecurring(RecurringExpense(
          categoryId: own,
          amountMinor: 123456789,
          currencyCode: 'USD',
          dayOfMonth: 31,
          isActive: false,
          note: longNote,
          startMonth: '2026-12',
        ));
        return own;
      });

  Future<void> pumpPhone(
    WidgetTester tester,
    Widget screen, {
    required String locale,
  }) async {
    await pumpExpenses(
      tester,
      database,
      screen,
      locale: locale,
      size: phone,
      textScale: 1.3,
      realTheme: true,
    );
    await settle(tester, 12);
    expect(tester.takeException(), isNull, reason: 'first frame, $locale');
  }

  Future<void> keyboard(WidgetTester tester, {required bool up}) async {
    tester.view.viewInsets = up
        ? FakeViewPadding(bottom: keyboardInset * tester.view.devicePixelRatio)
        : FakeViewPadding.zero;
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'keyboard up: $up');
  }

  Finder vertical() => find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      );

  /// Drags the page to its end: a lazy list only lays out what it reaches.
  Future<void> scrollThrough(WidgetTester tester) async {
    if (vertical().evaluate().isEmpty) return;
    final list = vertical().first;
    for (var i = 0; i < 60; i++) {
      final position = tester.state<ScrollableState>(list).position;
      if (position.pixels >= position.maxScrollExtent) break;
      await tester.drag(list, const Offset(0, -160));
      await settle(tester, 4);
      expect(tester.takeException(), isNull, reason: 'after $i drags');
    }
  }

  /// A bare screen with one button that opens [show].
  Widget host(Future<void> Function(BuildContext context) show) => Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => TextButton(
              key: const ValueKey('open-it'),
              onPressed: () => show(context),
              child: const Text('open it'),
            ),
          ),
        ),
      );

  Future<void> openIt(WidgetTester tester) async {
    await tester.tap(key('open-it'));
    await animated(tester);
    expect(tester.takeException(), isNull);
  }

  for (final locale in ['en', 'ar', 'tr']) {
    testWidgets('the Expenses screen with its reminders, totals and a busy '
        'month fits ($locale)', (tester) async {
      await seed(tester);
      await pumpPhone(tester, const ExpensesScreen(), locale: locale);
      expect(key('expense-due-card'), findsOneWidget);
      await scrollThrough(tester);

      // The month before (empty) and a row's menu.
      await pumpPhone(tester, const ExpensesScreen(), locale: locale);
      await tester.tap(key('expenses-prev'));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(key('expenses-empty'), findsOneWidget);
      expect(key('expenses-this-month'), findsOneWidget);
      await tester.tap(key('expenses-menu'));
      await animated(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the expense form fits — new, with its errors and the '
        'keyboard, and an edit in dollars ($locale)', (tester) async {
      await seed(tester);
      await pumpPhone(tester, const ExpenseFormScreen(), locale: locale);
      await keyboard(tester, up: true);
      await scrollThrough(tester);
      await tester.tap(key('expense-save'));
      await settle(tester, 4);
      expect(tester.takeException(), isNull);
      await keyboard(tester, up: false);
      await scrollThrough(tester);

      final dollars = await onDb(
        tester,
        () async => (await ExpenseRepository(database.db).list())
            .firstWhere((e) => e.currencyCode == 'USD'),
      );
      await pumpPhone(tester, ExpenseFormScreen(expense: dollars),
          locale: locale);
      await keyboard(tester, up: true);
      await scrollThrough(tester);
    });

    testWidgets('the categories, the name dialog and the questions fit '
        '($locale)', (tester) async {
      final own = await seed(tester);
      await pumpPhone(tester, const ExpenseCategoriesScreen(), locale: locale);
      await scrollThrough(tester);

      await pumpPhone(tester, const ExpenseCategoriesScreen(), locale: locale);
      await tester.tap(key('expense-category-add'));
      await animated(tester);
      expect(tester.takeException(), isNull);
      await keyboard(tester, up: true);
      await tester.tap(key('expense-category-name-save'));
      await settle(tester, 4);
      expect(tester.takeException(), isNull);
      await tester.enterText(key('expense-category-name'), longCategory);
      await tester.tap(key('expense-category-name-save'));
      await settle(tester, 4);
      expect(tester.takeException(), isNull);
      await keyboard(tester, up: false);

      // Renaming a preset: the hint with its built-in name.
      await pumpPhone(tester, const ExpenseCategoriesScreen(), locale: locale);
      final rent = await onDb(tester, () => presetCategory(database, 'RENT'));
      await tester.tap(key('expense-category-menu-$rent'));
      await animated(tester);
      expect(tester.takeException(), isNull);
      await tester.tap(key('expense-category-rename'));
      await animated(tester);
      await keyboard(tester, up: true);
      await keyboard(tester, up: false);

      // "In use" for the long category of the shop's own.
      await pumpPhone(tester, const ExpenseCategoriesScreen(), locale: locale);
      final menu = key('expense-category-menu-$own');
      await tester.scrollUntilVisible(menu, 100, scrollable: vertical().first);
      await settle(tester, 4);
      await tester.ensureVisible(menu);
      await settle(tester, 4);
      await tester.tap(menu);
      await animated(tester);
      await tester.tap(key('expense-category-delete'));
      await animated(tester);
      expect(key('expense-category-in-use'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the monthly expenses, their form and the delete question '
        'fit ($locale)', (tester) async {
      await seed(tester);
      await pumpPhone(tester, const RecurringExpensesScreen(), locale: locale);
      await scrollThrough(tester);

      final templates = await onDb(
        tester,
        () => ExpenseRepository(database.db).recurring(),
      );
      await pumpPhone(
        tester,
        RecurringExpenseFormScreen(recurring: templates.last),
        locale: locale,
      );
      await keyboard(tester, up: true);
      await scrollThrough(tester);
      await keyboard(tester, up: false);

      await pumpPhone(tester, const RecurringExpenseFormScreen(),
          locale: locale);
      // The button is at the end of the page; pressed with nothing filled
      // in, the errors appear at its top.
      await scrollThrough(tester);
      await tester.tap(key('expense-recurring-save'));
      await settle(tester, 4);
      expect(tester.takeException(), isNull);
      await tester.drag(vertical().first, const Offset(0, 2000));
      await settle(tester, 4);
      expect(tester.takeException(), isNull);
      await scrollThrough(tester);

      // Nothing set up yet: the explanation.
      await onDb(tester, () async {
        await database.db.delete('recurring_expenses');
        return true;
      });
      await pumpPhone(tester, const RecurringExpensesScreen(), locale: locale);
      expect(key('expense-recurring-empty'), findsOneWidget);
    });

    testWidgets('the delete question with a long category and a big amount '
        'fits ($locale)', (tester) async {
      await pumpPhone(
        tester,
        host((context) => showDialog<bool>(
              context: context,
              builder: (_) => const ExpenseConfirmDialog(
                title: 'Bu gider silinsin mi? حذف هذا المصروف؟',
                message: '$longCategory — 123,456,789.00 \$. $longNote',
                confirmLabel: 'Delete / Sil / حذف',
              ),
            )),
        locale: locale,
      );
      await openIt(tester);
      expect(find.byType(ExpenseConfirmDialog), findsOneWidget);
    });

    testWidgets('the home screen with the reminder — with the amounts, and '
        'behind the PIN ($locale)', (tester) async {
      await seed(tester);
      await pumpPhone(tester, const HomeScreen(), locale: locale);
      expect(key('expense-due-card'), findsOneWidget);
      await scrollThrough(tester);

      await onDb(tester, () async {
        await SettingsRepository(database.db)
            .setBool(SettingsKeys.adminRequirePin, true);
        return true;
      });
      await pumpPhone(tester, const HomeScreen(), locale: locale);
      expect(key('expense-due-open'), findsOneWidget);
      await scrollThrough(tester);
    });
  }
}
