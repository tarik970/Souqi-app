import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/vouchers/code_import.dart';
import 'package:souqi/core/widgets/hub_only_notice.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/currency_repository.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/voucher_repository.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/expense.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/currencies/currencies_screen.dart';
import 'package:souqi/features/currencies/currency_form_screen.dart';
import 'package:souqi/features/customers/account_form_screen.dart';
import 'package:souqi/features/customers/due_screen.dart';
import 'package:souqi/features/customers/special_prices_screen.dart';
import 'package:souqi/features/expenses/expense_categories_screen.dart';
import 'package:souqi/features/expenses/recurring_expenses_screen.dart';
import 'package:souqi/features/invoice/legal_settings_screen.dart';
import 'package:souqi/features/pricing/price_levels_screen.dart';
import 'package:souqi/features/region/region_settings_screen.dart';
import 'package:souqi/features/shifts/shift_settings.dart';
import 'package:souqi/features/units/units_screen.dart';
import 'package:souqi/features/users/roles_screen.dart';
import 'package:souqi/features/users/user_form_screen.dart';
import 'package:souqi/features/users/users_screen.dart';
import 'package:souqi/features/vouchers/card_stock_screen.dart';
import 'package:souqi/features/vouchers/expired_codes_screen.dart';
import 'package:souqi/features/vouchers/product_stock_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'hub_only_test_kit.dart';
import 'users/users_test_kit.dart' show presetRole, seedOwner, seedUser;

/// What a page of the matrix is opened with: the page, and who is signed in
/// (null = a shop without users).
typedef _Opened = (Widget home, int? userId);

/// One page that only the main device changes.
class _Page {
  const _Page(
    this.name,
    this.open, {
    this.banner,
    this.allow = const [],
    this.reads,
  });

  final String name;

  /// Puts into the database what the page needs, and gives the page.
  final Future<_Opened> Function(AppDatabase database, SecretKeyStore keys)
      open;

  /// The sentence of the page's banner (null = "Changed on the main device
  /// only").
  final String Function(AppLocalizations l10n)? banner;

  /// What stays open on a client, by a piece of its name (see
  /// `openControls`): only what READS — opening a row, searching.
  final List<Pattern> allow;

  /// A row of [allow] and the page it opens — which must itself be
  /// read-only on a client, under the banner.
  final (Finder Function() row, Type opens)? reads;
}

Future<int> _card(AppDatabase database) => insertProduct(
      database.db,
      name: 'Card 5000',
      code: '301',
      kind: 'SERVICE',
      soldFromCodeStock: 1,
    );

Future<void> _codes(
  AppDatabase database,
  SecretKeyStore keys,
  int productId, {
  bool expired = false,
}) =>
    VoucherRepository(database.db, CodeCipher(keys)).addBatch(
      productId: productId,
      parsed: parseCodeList(
        expired
            ? '9111222233334444\n9555666677778888'
            : '1111222233334444\n5555666677778888',
        columns: CodeColumns.codeOnly,
      ),
      // A batch loaded in May whose cards were good until the 1st of June.
      expiryAt: expired ? expiryFromDate(DateTime(2026, 6)) : null,
      now: expired ? DateTime(2026, 5) : null,
    );

Future<int> _customer(AppDatabase database) =>
    CustomerRepository(database.db).insert(const Customer(name: 'Ahmad'));

Future<int> _account(AppDatabase database, int customerId) =>
    CustomerRepository(database.db).insertAccount(
      CustomerAccount(
        customerId: customerId,
        accountNumber: '0011-2233',
        provider: 'MTN',
        renewalDays: 30,
        // Due yesterday (the screens' "now" is the 5th).
        nextDueAt: DateTime(2026, 12, 4),
      ),
    );

Future<int> _recurring(AppDatabase database) async {
  final rent = (await database.db.query(
    'expense_categories',
    where: 'preset_key = ?',
    whereArgs: ['RENT'],
  ))
      .single['id']! as int;
  return ExpenseRepository(database.db).saveRecurring(
    RecurringExpense(
      categoryId: rent,
      amountMinor: 500000,
      currencyCode: 'SYP',
      dayOfMonth: 1,
      startMonth: '2026-12',
    ),
  );
}

final _pages = <_Page>[
  _Page('Units', (database, _) async {
    await insertUnit(database.db);
    return (const UnitsScreen(), null);
  }),
  _Page(
    'Currencies',
    (database, _) async => (const CurrenciesScreen(), null),
    // A row opens the currency to be read.
    allow: const ['ListTile "'],
    reads: (() => find.text('US Dollar (USD)'), CurrencyFormScreen),
  ),
  _Page(
    'A new currency',
    (database, _) async => (const CurrencyFormScreen(), null),
  ),
  _Page('A currency, opened', (database, _) async {
    final dollar = await CurrencyRepository(
      database.db,
      SettingsRepository(database.db),
    ).getByCode('USD');
    return (CurrencyFormScreen(currency: dollar), null);
  }),
  _Page(
    'Users, before the first one',
    (database, _) async => (const UsersScreen(), null),
  ),
  _Page(
    'Users',
    (database, _) async {
      final owner = await seedOwner(database);
      await seedUser(database, 'Sami');
      return (const UsersScreen(), owner.id);
    },
    // A row opens the user, the button the roles: both to be read.
    allow: const ['ListTile[user-row-', 'IconButton[users-roles]'],
    reads: (() => find.text('Sami'), UserFormScreen),
  ),
  _Page('A new user', (database, _) async {
    final owner = await seedOwner(database);
    return (const UserFormScreen(), owner.id);
  }),
  _Page('A user, opened', (database, _) async {
    final owner = await seedOwner(database);
    final sami = await seedUser(database, 'Sami');
    return (UserFormScreen(user: sami), owner.id);
  }),
  _Page(
    'Roles',
    (database, _) async {
      final owner = await seedOwner(database);
      return (const RolesScreen(), owner.id);
    },
    allow: const ['ListTile[role-row-'],
    reads: (() => find.text('Cashier'), RoleEditScreen),
  ),
  _Page('A new role', (database, _) async {
    final owner = await seedOwner(database);
    return (const RoleEditScreen(), owner.id);
  }),
  _Page('A role, opened', (database, _) async {
    final owner = await seedOwner(database);
    final cashier = await presetRole(database, RolePreset.cashier);
    return (RoleEditScreen(role: cashier), owner.id);
  }),
  _Page(
    'Expense categories',
    (database, _) async => (const ExpenseCategoriesScreen(), null),
  ),
  _Page(
    'Monthly expenses',
    (database, _) async {
      await _recurring(database);
      return (const RecurringExpensesScreen(), null);
    },
    allow: const ['ListTile[expense-recurring-row-'],
    reads: (() => find.text('Rent'), RecurringExpenseFormScreen),
  ),
  _Page(
    'A new monthly expense',
    (database, _) async => (const RecurringExpenseFormScreen(), null),
  ),
  _Page('A monthly expense, opened', (database, _) async {
    await _recurring(database);
    final saved = (await ExpenseRepository(database.db).recurring()).single;
    return (RecurringExpenseFormScreen(recurring: saved), null);
  }),
  _Page(
    'Price levels',
    (database, _) async => (const PriceLevelsScreen(), null),
  ),
  // (App 1.4.3: the due renewals and a customer's accounts left this list —
  // a counter makes, changes and renews accounts like the main device; see
  // "accounts and renewals are every device's" at the end of this file.)
  _Page("A customer's special prices", (database, _) async {
    final customerId = await _customer(database);
    final sugar = await insertProduct(database.db);
    await PricingRepository(database.db).setCustomerPrice(
      customerId: customerId,
      productId: sugar,
      priceMinor: 900,
    );
    return (SpecialPricesScreen(customerId: customerId), null);
  }),
  _Page(
    'Card stock',
    (database, keys) async {
      await _codes(database, keys, await _card(database));
      return (const CardStockScreen(), null);
    },
    banner: (l10n) => l10n.hubOnlyCardCodes,
    // Looking a card up by its code reads, behind the PIN.
    allow: const ['IconButton[stock-lookup]'],
  ),
  _Page(
    "A card's batches",
    (database, keys) async {
      final card = await _card(database);
      await _codes(database, keys, card);
      return (ProductStockScreen(productId: card), null);
    },
    banner: (l10n) => l10n.hubOnlyCardCodes,
    // A batch opens the list of its cards.
    allow: const ['ListTile[batch-'],
  ),
  _Page(
    'Expired codes',
    (database, keys) async {
      await _codes(database, keys, await _card(database), expired: true);
      return (const ExpiredCodesScreen(), null);
    },
    banner: (l10n) => l10n.hubOnlyCardCodes,
  ),
  _Page(
    'Legal and tax settings',
    (database, _) async => (const LegalSettingsScreen(), null),
  ),
  _Page(
    'Region settings',
    (database, _) async => (const RegionSettingsScreen(), null),
  ),
  _Page(
    'Notes and coins of the drawer',
    (database, _) async => (const ShiftDenominationsScreen(), null),
  ),
];

/// THE PAGES ONLY THE MAIN DEVICE CHANGES (app 1.4.1), each opened as a
/// client, as the main device and on a shop with one device.
///
/// On a CLIENT every one of them says so UP FRONT — the banner — and holds
/// nothing that still reacts: no switch that moves, no field that takes
/// text, no Save, no Add. (Before, the page looked like the main device's
/// and the answer came after the tap or after Save.) Everywhere else the
/// page is what it always was, without the banner.
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late SecretKeyStore keys;
  final en = textsOf('en');

  setUp(() async {
    database = await openTestDb();
    keys = InMemoryKeyStore();
    FeatureGate.switchOn(
      [...Feature.wholesale, Feature.profit, Feature.shifts],
    );
  });

  tearDown(() async {
    DeviceGate.reset();
    FeatureGate.reset();
    await database.close();
  });

  for (final page in _pages) {
    final banner = page.banner?.call(en) ?? en.hubOnlyBanner;

    group(page.name, () {
      hubOnlyTest('on a client: the banner, and nothing on it reacts',
          (tester) async {
        final (home, userId) =
            await onDb(tester, () => page.open(database, keys));
        await pumpAs(
          tester,
          database,
          As.client,
          home,
          userId: userId,
          keyStore: keys,
        );

        expect(find.byType(home.runtimeType), findsOneWidget);
        expect(find.byType(HubOnlyBanner), findsWidgets);
        expect(find.text(banner), findsWidgets);
        expect(
          openControls(tester, allow: page.allow),
          isEmpty,
          reason: 'still reacts on a client',
        );
        expect(tester.takeException(), isNull);

        // What a row opens is read there too: the banner, nothing that
        // reacts but the way back, no Save.
        if (page.reads case (final row, final opens)) {
          await tester.tap(row());
          await animated(tester);
          final opened = find.byType(opens);
          expect(opened, findsOneWidget);
          expect(
            find.descendant(of: opened, matching: find.byType(HubOnlyBanner)),
            findsWidgets,
          );
          expect(
            openControls(tester, within: opened, allow: const ['"Back"']),
            isEmpty,
            reason: 'what the row opens still reacts on a client',
          );
          expect(tester.takeException(), isNull);
        }
      });

      for (final device in const [As.hub, As.standalone]) {
        hubOnlyTest(
            'on ${device == As.hub ? 'the main device' : 'a shop with one '
                'device'}: no banner, and the page works', (tester) async {
          final (home, userId) =
              await onDb(tester, () => page.open(database, keys));
          await pumpAs(
            tester,
            database,
            device,
            home,
            userId: userId,
            keyStore: keys,
          );

          expect(find.byType(home.runtimeType), findsOneWidget);
          expect(find.text(banner), findsNothing);
          expect(find.byType(HubOnlyLocked), findsNothing);
          // (Card stock itself has nothing to change: its cards are loaded
          // and corrected on the pages it opens.)
          expect(
            openControls(tester),
            isNotEmpty,
            reason: 'nothing to change it with',
          );
          expect(tester.takeException(), isNull);
        });
      }
    });
  }

  // ---- No longer the main device's alone (app 1.4.3) -----------------------

  group('accounts and renewals are every device\'s', () {
    final pages = <String, Future<Widget> Function()>{
      'the due renewals': () async {
        await _account(database, await _customer(database));
        return const DueScreen();
      },
      'a customer\'s new account': () async =>
          AccountFormScreen(customerId: await _customer(database)),
      'a customer\'s account, opened': () async {
        final customerId = await _customer(database);
        final accountId = await _account(database, customerId);
        return AccountFormScreen(
          customerId: customerId,
          account: await CustomerRepository(database.db).getAccount(accountId),
        );
      },
    };
    for (final MapEntry(key: name, value: open) in pages.entries) {
      for (final device in const [As.client, As.hub, As.standalone]) {
        hubOnlyTest('$name on ${device.name}: no banner, and it works',
            (tester) async {
          final home = await onDb(tester, open);
          await pumpAs(tester, database, device, home, keyStore: keys);
          expect(find.byType(home.runtimeType), findsOneWidget);
          expect(find.byType(HubOnlyBanner), findsNothing);
          expect(find.byType(HubOnlyLocked), findsNothing);
          expect(openControls(tester), isNotEmpty);
          if (home is AccountFormScreen) {
            final save = tester.widget<FilledButton>(
              find.byKey(const ValueKey('account-save')),
            );
            expect(save.onPressed, isNotNull);
          }
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
