import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/utils/normalize.dart';
import 'package:souqi/core/vouchers/code_import.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/currency_repository.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/voucher_repository.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/features/archive/archive_screen.dart';
import 'package:souqi/features/backup/backup_screen.dart';
import 'package:souqi/features/currencies/currencies_screen.dart';
import 'package:souqi/features/currencies/currency_form_screen.dart';
import 'package:souqi/features/customers/customer_detail_screen.dart';
import 'package:souqi/features/customers/customer_picker_screen.dart';
import 'package:souqi/features/customers/due_screen.dart';
import 'package:souqi/features/invoice/invoice_settings_screen.dart';
import 'package:souqi/features/products/product_form_screen.dart';
import 'package:souqi/features/products/products_screen.dart';
import 'package:souqi/features/sale/rates_sheet.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/features/security/pin_dialogs.dart';
import 'package:souqi/features/settings/settings_screen.dart';
import 'package:souqi/features/shifts/shift_detail_screen.dart';
import 'package:souqi/features/units/units_screen.dart';
import 'package:souqi/features/vouchers/card_stock_screen.dart';
import 'package:souqi/features/year_archive/year_archive_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'hub_only_test_kit.dart';
import 'turkish_test_kit.dart' show loadAppFonts;
import 'users/users_test_kit.dart' show pumpUsersApp, seedOwner, seedUser;

/// "CHANGED ON THE MAIN DEVICE ONLY" ON THE SMALLEST PHONE (app 1.4.1):
/// a CLIENT'S pages at 360×640 and font scale 1.3 with the REAL fonts and
/// the app's theme, in Arabic, English and Turkish — the banner on top of a
/// page, between the parts of a page, in a menu entry, in the PIN dialog
/// with the keyboard up. Nothing may overflow.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  const phone = Size(360, 640);
  const keyboardInset = 280.0;

  late AppDatabase database;
  late SecretKeyStore keys;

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
    RegionFormats.reset();
    await database.close();
  });

  Future<void> pumpPhone(
    WidgetTester tester,
    Widget screen, {
    required String locale,
  }) async {
    await pumpAs(
      tester,
      database,
      As.client,
      screen,
      locale: locale,
      size: phone,
      textScale: 1.3,
      realTheme: true,
      keyStore: keys,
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
    final target = vertical().first;
    for (var i = 0; i < 120; i++) {
      final position = tester.state<ScrollableState>(target).position;
      if (position.pixels >= position.maxScrollExtent) break;
      await tester.drag(target, const Offset(0, -160), warnIfMissed: false);
      await settle(tester, 4);
      expect(tester.takeException(), isNull, reason: 'after $i drags');
    }
  }

  /// The banner (or the line that stands for it) is whole on the screen.
  void onScreen(WidgetTester tester, Finder finder) {
    expect(finder, findsOneWidget);
    final rect = tester.getRect(finder);
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(phone.width));
    expect(rect.width, greaterThan(0));
  }

  Future<int> card() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = await database.db.insert('products', {
      'name': 'بطاقة تعبئة خمسة آلاف ليرة سورية',
      'name_norm': normalizeName('بطاقة تعبئة خمسة آلاف ليرة سورية'),
      'code': '301',
      'kind': 'SERVICE',
      'price_minor': 5000,
      'currency_code': 'SYP',
      'is_favorite': 1,
      'sold_from_code_stock': 1,
      'created_at': now,
      'updated_at': now,
    });
    await VoucherRepository(database.db, CodeCipher(keys)).addBatch(
      productId: id,
      parsed: parseCodeList(
        '1111222233334444\n5555666677778888',
        columns: CodeColumns.codeOnly,
      ),
    );
    return id;
  }

  Future<int> customerWithAccount() async {
    final customers = CustomerRepository(database.db);
    final id = await customers.insert(
      const Customer(name: 'عبد الرحمن عبد اللطيف الحلبي', phone: '0944123456'),
    );
    await customers.insertAccount(
      CustomerAccount(
        customerId: id,
        accountNumber: '0011-2233-4455',
        provider: 'Syriatel',
        renewalDays: 30,
        nextDueAt: DateTime(2026, 12, 4),
      ),
    );
    return id;
  }

  for (final locale in const ['ar', 'en', 'tr']) {
    group(locale, () {
      // ---- Whole pages under the banner ----------------------------------

      final pages = <String, Future<Widget> Function()>{
        'the settings': () async => const SettingsScreen(),
        'the invoice settings': () async => const InvoiceSettingsScreen(),
        'units': () async {
          await insertUnit(database.db);
          return const UnitsScreen();
        },
        'currencies': () async => const CurrenciesScreen(),
        'a currency': () async => CurrencyFormScreen(
              currency: await CurrencyRepository(
                database.db,
                SettingsRepository(database.db),
              ).getByCode('USD'),
            ),
        'due renewals': () async {
          await customerWithAccount();
          return const DueScreen();
        },
        'card stock': () async {
          await card();
          return const CardStockScreen();
        },
        'a customer': () async =>
            CustomerDetailScreen(customerId: await customerWithAccount()),
        'the customer picker': () async {
          await customerWithAccount();
          return const CustomerPickerScreen();
        },
        'a card product': () async => ProductFormScreen(
              product:
                  await ProductRepository(database.db).getById(await card()),
            ),
        'a shift of another device': () async {
          final shift = await ShiftRepository(
            database.db,
            clock: () => hubOnlyNow,
          ).open();
          return ShiftDetailScreen(shiftId: shift.id);
        },
        'archiving a year': () async => const YearArchiveScreen(),
        'backup and restore': () async => const BackupScreen(),
      };

      for (final MapEntry(key: name, value: open) in pages.entries) {
        hubOnlyTest('$name fits', (tester) async {
          final page = await onDb(tester, open);
          await pumpPhone(tester, page, locale: locale);
          await scrollThrough(tester);
        });
      }

      // ---- The banner where it is one line among others -------------------

      hubOnlyTest('the banners are whole on the screen', (tester) async {
        await pumpPhone(tester, const SettingsScreen(), locale: locale);
        onScreen(tester, key('settings-hub-only'));

        await pumpPhone(tester, const InvoiceSettingsScreen(), locale: locale);
        onScreen(tester, key('invoice-settings-hub-only'));

        // (App 1.4.3: a customer's accounts and the customer picker have no
        // banner any more — accounts and renewals are every device's.)
        final id = await onDb(tester, customerWithAccount);
        await pumpPhone(
          tester,
          CustomerDetailScreen(customerId: id),
          locale: locale,
        );
        expect(key('customer-accounts-hub-only'), findsNothing);
        expect(tester.takeException(), isNull);

        await pumpPhone(tester, const CustomerPickerScreen(), locale: locale);
        expect(key('picker-renewal-hub-only'), findsNothing);
        await keyboard(tester, up: true);
        await keyboard(tester, up: false);
      });

      hubOnlyTest('a card on the sale screen: the favorite and the search '
          'row fit', (tester) async {
        final id = await onDb(tester, card);
        await pumpPhone(tester, const SaleScreen(), locale: locale);
        // (App 1.4.2: a counter sells the cards it was handed — the card
        // is a button like any other, with this device's count on it.)
        expect(key('favorite-stock-$id'), findsOneWidget);

        await tester.tap(key('favorite-stock-$id'), warnIfMissed: false);
        await animated(tester);
        expect(tester.takeException(), isNull, reason: 'the line is said');

        await tester.enterText(key('sale-search-field'), 'بطاقة');
        await animated(tester);
        await keyboard(tester, up: true);
        onScreen(tester, key('search-row-detail-$id'));
        await keyboard(tester, up: false);
      });

      hubOnlyTest('the rates of the sale screen fit under the banner',
          (tester) async {
        final currencies = await onDb(
          tester,
          () => CurrencyRepository(
            database.db,
            SettingsRepository(database.db),
          ).list(),
        );
        await pumpPhone(
          tester,
          Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  key: const ValueKey('open-rates'),
                  onPressed: () => openRatesQuickAction(
                    context,
                    baseCode: 'SYP',
                    currencies: currencies,
                  ),
                  child: const Text('Rates'),
                ),
              ),
            ),
          ),
          locale: locale,
        );
        await tester.tap(key('open-rates'));
        await animated(tester);
        expect(find.byType(RatesSheet), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      // ---- Menus ----------------------------------------------------------

      for (final (name, page, entry) in const [
        ('the products menu', ProductsScreen(), 'products-merge-duplicates'),
        ('the archive menu', ArchiveScreen(), 'archive-delete-range'),
      ]) {
        hubOnlyTest('$name: a greyed entry and its reason fit',
            (tester) async {
          await pumpPhone(tester, page, locale: locale);
          await tester.tap(find.byType(PopupMenuButton<void>).first);
          await animated(tester);
          expect(tester.takeException(), isNull);
          onScreen(tester, key(entry));
        });
      }

      // ---- The PIN --------------------------------------------------------

      hubOnlyTest('the PIN dialog says where a forgotten PIN is reset, the '
          'keyboard up', (tester) async {
        await onDb(tester, () async {
          await PinRepository(SettingsRepository(database.db)).set('2580');
          return true;
        });
        await pumpPhone(
          tester,
          Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  key: const ValueKey('ask-pin'),
                  onPressed: () => requirePin(
                    context,
                    reason: 'لتغيير سعر الصرف من شاشة البيع مباشرة',
                  ),
                  child: const Text('Ask'),
                ),
              ),
            ),
          ),
          locale: locale,
        );
        await tester.tap(key('ask-pin'));
        for (var i = 0; i < 4; i++) {
          await animated(tester);
        }
        expect(key('pin-entry-dialog'), findsOneWidget);
        expect(tester.takeException(), isNull);
        onScreen(tester, key('pin-forgot-hub-only'));
        await keyboard(tester, up: true);
        onScreen(tester, key('pin-forgot-hub-only'));
        await keyboard(tester, up: false);
      });

      hubOnlyTest('the sign-in screen says it under the Owner\'s PIN, the '
          'keyboard up', (tester) async {
        final owner = await onDb(tester, () async {
          final owner = await seedOwner(database);
          await seedUser(database, 'Sami');
          return owner;
        });
        become(As.client);
        await pumpUsersApp(
          tester,
          database,
          const Scaffold(body: SizedBox.expand()),
          locale: locale,
          size: phone,
          textScale: 1.3,
          realTheme: true,
        );
        await settle(tester, 12);
        expect(tester.takeException(), isNull);
        await tester.tap(key('user-tile-${owner.id}'));
        await settle(tester, 6);
        await keyboard(tester, up: true);
        expect(key('user-login-forgot'), findsNothing);
        onScreen(tester, key('user-login-forgot-hub-only'));
        await keyboard(tester, up: false);
      });
    });
  }
}
