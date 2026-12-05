import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/domain/models/expense.dart';
import 'package:souqi/features/customers/customers_providers.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';

import 'catalog_test_kit.dart';
import 'invoice_test_utils.dart';

export 'catalog_test_kit.dart' show settle, animated, onDb;

/// What the EXPENSES widget tests share (app 1.2.0).

/// "Now" in these tests: Sunday 20 December 2026, mid-morning. The screens
/// read the app's clock, so a test neither depends on the day it runs nor
/// breaks at midnight.
final expenseNow = DateTime(2026, 12, 20, 10, 30);

/// Pumps [home] alone in [locale] with the clock at [now]. With [realTheme]
/// the app's own theme (and so its fonts, once loaded) — for the tests of
/// what fits.
Future<void> pumpExpenses(
  WidgetTester tester,
  AppDatabase database,
  Widget home, {
  String locale = 'en',
  Size size = const Size(600, 1300),
  double textScale = 1.0,
  DateTime? now,
  bool realTheme = false,
}) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = size * 2;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final clock = now ?? expenseNow;
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        databaseProvider.overrideWithValue(database),
        appLocaleProvider.overrideWith(() => AppLocaleNotifier(Locale(locale))),
        clockProvider.overrideWithValue(() => clock),
        nativeBridgeProvider.overrideWithValue(FakeNativeBridge()),
        secretKeyStoreProvider.overrideWithValue(InMemoryKeyStore()),
      ],
      child: MaterialApp(
        locale: Locale(locale),
        theme: realTheme ? buildTheme(locale) : null,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    ),
  );
  await settle(tester);
}

/// The id of the preset category [presetKey].
Future<int> presetCategory(AppDatabase database, String presetKey) async =>
    (await database.db.query('expense_categories',
            where: 'preset_key = ?', whereArgs: [presetKey]))
        .single['id'] as int;

/// Records an expense straight into the database.
Future<int> seedExpense(
  AppDatabase database, {
  String preset = 'RENT',
  int amountMinor = 500000,
  String currency = 'SYP',
  DateTime? at,
  String? note,
  bool drawer = false,
}) async =>
    ExpenseRepository(database.db).add(ExpenseDraft(
      categoryId: await presetCategory(database, preset),
      amountMinor: amountMinor,
      currencyCode: currency,
      spentAt: at ?? expenseNow.subtract(const Duration(days: 2)),
      note: note,
      fromDrawer: drawer,
    ));

/// A monthly expense due since the 5th of every month from December 2026.
Future<int> seedRecurring(
  AppDatabase database, {
  String preset = 'RENT',
  int amountMinor = 500000,
  String currency = 'SYP',
  int day = 5,
  String? note,
  bool active = true,
}) async =>
    ExpenseRepository(database.db).saveRecurring(RecurringExpense(
      categoryId: await presetCategory(database, preset),
      amountMinor: amountMinor,
      currencyCode: currency,
      dayOfMonth: day,
      note: note,
      isActive: active,
      startMonth: '2026-12',
    ));

/// 1 USD = 13,000 SYP.
Future<void> rateDollar(AppDatabase database) => database.db.update(
      'currencies',
      {'rate_num': 13000, 'rate_den': 1, 'rate_updated_at': 1},
      where: 'code = ?',
      whereArgs: ['USD'],
    );
