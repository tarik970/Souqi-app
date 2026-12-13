import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/features/archive/archive_screen.dart';
import 'package:souqi/features/currencies/currencies_screen.dart';
import 'package:souqi/features/customers/customers_screen.dart';
import 'package:souqi/features/debts/debtors_screen.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/invoice/invoice_settings_screen.dart';
import 'package:souqi/features/invoice/legal_settings_screen.dart';
import 'package:souqi/features/products/product_form_screen.dart';
import 'package:souqi/features/products/products_screen.dart';
import 'package:souqi/features/region/region_settings_screen.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/features/settings/settings_screen.dart';
import 'package:souqi/features/setup/setup_screen.dart';
import 'package:souqi/features/stats/stats_screen.dart';
import 'package:souqi/features/units/units_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'invoice_test_utils.dart';
import 'turkish_test_kit.dart';

/// THE SMALLEST PHONE, THE LARGEST FONT, IN TURKISH (app 1.1.1): 360×640
/// at font scale 1.3, with the REAL fonts and the app's theme — the test
/// font would make every letter a square of the same width and the check
/// would pass or fail for the wrong reason.
///
/// Two parts: the screens 1.1.1 added (setup with the countries, Region,
/// Legal & tax, the tax on the product form, the sale screen and the
/// statistics) in all three languages, and the main screens of the app in
/// Turkish. The long forms, the sheets and the dialogs are in the matrices
/// of layout_overflow_test.dart, debt_layout_test.dart,
/// returns_layout_test.dart, quantity_sheet_fit_test.dart and
/// wholesale_sale_layout_test.dart, which run in Turkish too.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  const phone = Size(360, 640);
  const keyboardInset = 280.0;

  late AppDatabase database;

  setUp(() async => database = await openTestDb());
  tearDown(() async {
    FeatureGate.reset();
    RegionFormats.reset();
    await database.close();
  });

  Future<void> settle(WidgetTester tester, [int rounds = 12]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    await tester.pump();
  }

  Future<void> animated(WidgetTester tester) async {
    await settle(tester, 28);
    for (var i = 0; i < 20 && tester.binding.transientCallbackCount > 0; i++) {
      await settle(tester, 4);
    }
  }

  Future<void> store(WidgetTester tester, Map<String, String> values) =>
      tester.runAsync(() => SettingsRepository(database.db).setMany(values));

  /// A shop in Turkey that shows the tax and has filled in its identity
  /// with values as long as real ones.
  Future<void> turkishShop(WidgetTester tester) => store(tester, {
        SettingsKeys.invoiceLanguage: 'tr',
        SettingsKeys.taxEnabled: '1',
        SettingsKeys.bizTaxNumber: '1234567890',
        SettingsKeys.bizTaxOffice: 'Büyük Mükellefler Vergi Dairesi Başkanlığı',
        SettingsKeys.bizMersisNo: '0123456789012345',
        SettingsKeys.bizTradeRegistryNo: '987654-5',
        SettingsKeys.bizAddress:
            'Çarşı Mah. Söğütlüçeşme Cad. No: 125/A, Kadıköy / İstanbul',
      });

  Future<void> pumpPhone(
    WidgetTester tester,
    Widget screen, {
    required String locale,
    double textScale = 1.3,
  }) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = phone * tester.view.devicePixelRatio;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          databaseProvider.overrideWithValue(database),
          appLocaleProvider
              .overrideWith(() => AppLocaleNotifier(Locale(locale))),
          nativeBridgeProvider.overrideWithValue(FakeNativeBridge()),
          secretKeyStoreProvider.overrideWithValue(InMemoryKeyStore()),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            final language = ref.watch(appLocaleProvider);
            return MaterialApp(
              locale: language,
              theme: buildTheme(language.languageCode),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: screen,
            );
          },
        ),
      ),
    );
    await settle(tester, 24);
    expect(tester.takeException(), isNull, reason: 'first frame, $locale');
  }

  Finder key(String value) => find.byKey(ValueKey(value));

  Finder verticalScrollable() => find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      );

  /// Drags the page to its end: a lazy list only lays out what it reaches.
  Future<void> scrollThrough(WidgetTester tester, String what) async {
    if (verticalScrollable().evaluate().isEmpty) return;
    final list = verticalScrollable().first;
    for (var i = 0; i < 40; i++) {
      final position = tester.state<ScrollableState>(list).position;
      if (position.pixels >= position.maxScrollExtent) break;
      await tester.drag(list, const Offset(0, -200));
      await settle(tester, 4);
      expect(tester.takeException(), isNull, reason: '$what, drag $i');
    }
  }

  /// Brings [target] on screen, from wherever the page is: back to the top
  /// first, then down until the lazy list has built it.
  Future<void> reach(WidgetTester tester, Finder target) async {
    await tester.drag(verticalScrollable().first, const Offset(0, 20000));
    await settle(tester, 4);
    await tester.scrollUntilVisible(
      target,
      120,
      scrollable: verticalScrollable().first,
    );
    await settle(tester, 4);
  }

  Future<void> raiseKeyboard(WidgetTester tester) async {
    tester.view.viewInsets = FakeViewPadding(
      bottom: keyboardInset * tester.view.devicePixelRatio,
    );
    await settle(tester);
  }

  Future<void> lowerKeyboard(WidgetTester tester) async {
    tester.view.resetViewInsets();
    await settle(tester);
  }

  /// Closes the dialog or menu on top.
  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await animated(tester);
    expect(tester.takeException(), isNull);
  }

  group('the screens of 1.1.1', () {
    for (final locale in ['tr', 'en', 'ar']) {
      testWidgets('[$locale] the setup screen with the three languages and '
          'the three countries', (tester) async {
        await pumpPhone(tester, const SetupScreen(), locale: locale);
        await scrollThrough(tester, 'setup');
        // Turkey chosen: the screen is Turkish now, and still fits.
        await reach(tester, key('country-TR'));
        await tester.tap(key('country-TR'));
        await settle(tester, 12);
        expect(tester.takeException(), isNull);
        await scrollThrough(tester, 'setup in Turkish');
      });

      testWidgets('[$locale] Settings → Region: the page, its three menus '
          'and the question before a preset', (tester) async {
        await pumpPhone(tester, const RegionSettingsScreen(), locale: locale);
        await scrollThrough(tester, 'region');
        for (final menu in [
          'region-number-format',
          'region-date-format',
          'region-week-start',
        ]) {
          await reach(tester, key(menu));
          await tester.tap(key(menu));
          await animated(tester);
          expect(tester.takeException(), isNull, reason: menu);
          await back(tester);
        }
        await reach(tester, key('country-TR'));
        await tester.tap(key('country-TR'));
        await animated(tester);
        expect(find.byType(RegionPresetDialog), findsOneWidget);
        expect(tester.takeException(), isNull);
        await back(tester);
      });

      testWidgets('[$locale] Legal & tax: the page with the tax on, and its '
          'dialogs with the keyboard up', (tester) async {
        await turkishShop(tester);
        await pumpPhone(tester, const LegalSettingsScreen(), locale: locale);
        expect(key('legal-note'), findsOneWidget);
        await scrollThrough(tester, 'legal');

        // The text dialog, on the longest text of the page.
        await reach(tester, key('legal-address'));
        await tester.tap(key('legal-address'));
        await animated(tester);
        expect(find.byType(LegalTextDialog), findsOneWidget);
        await raiseKeyboard(tester);
        expect(tester.takeException(), isNull);
        await lowerKeyboard(tester);
        await back(tester);

        await reach(tester, key('tax-rate-add'));
        await tester.tap(key('tax-rate-add'));
        await animated(tester);
        expect(find.byType(TaxRateDialog), findsOneWidget);
        await raiseKeyboard(tester);
        expect(tester.takeException(), isNull);
        await lowerKeyboard(tester);
        await back(tester);

        // The default-rate menu.
        await reach(tester, key('tax-default-rate'));
        await tester.tap(key('tax-default-rate'));
        await animated(tester);
        expect(tester.takeException(), isNull);
        await back(tester);
      });

      testWidgets('[$locale] the "not an official Fatura" warning',
          (tester) async {
        await pumpPhone(
          tester,
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const FaturaWarningDialog(),
                ),
                child: const Text('open'),
              ),
            ),
          ),
          locale: locale,
        );
        await tester.tap(find.text('open'));
        await animated(tester);
        expect(find.byType(FaturaWarningDialog), findsOneWidget);
        expect(tester.takeException(), isNull);
        // Its button is on the screen, not below it.
        final ok = tester.getRect(key('fatura-warning-ok'));
        expect(ok.bottom, lessThanOrEqualTo(phone.height));
      });

      testWidgets('[$locale] the product form with the tax rate field',
          (tester) async {
        await turkishShop(tester);
        await pumpPhone(tester, const ProductFormScreen(), locale: locale);
        await reach(tester, key('product-tax-rate'));
        expect(tester.takeException(), isNull);
        await scrollThrough(tester, 'product form');
        await raiseKeyboard(tester);
        expect(tester.takeException(), isNull);
      });

      testWidgets('[$locale] the sale screen with the tax line under the '
          'total, prices without the tax', (tester) async {
        await turkishShop(tester);
        await store(tester, {SettingsKeys.taxPricesInclude: '0'});
        await tester.runAsync(() async {
          final id = await insertProduct(
            database.db,
            name: 'Çay 500 g (İthal) — Karadeniz harmanı',
            code: '101',
          );
          // A big price: the totals are at their widest.
          await database.db.update(
              'products', {'is_favorite': 1, 'price_minor': 125050000},
              where: 'id = ?', whereArgs: [id]);
        });
        await pumpPhone(tester, const SaleScreen(), locale: locale);
        await tester.enterText(find.byType(TextField).first, '101');
        await settle(tester);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await settle(tester, 20);
        expect(key('cart-subtotal-tax'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('[$locale] the statistics with "sales excluding tax" and '
          'the tax', (tester) async {
        await tester.runAsync(() async {
          final id = await insertInvoice(
            database.db,
            invoiceNo: 1,
            subtotalMinor: 987654321,
          );
          await database.db.update(
            'invoices',
            {
              'tax_mode': 'INCLUDED',
              'tax_minor': 164609054,
              'tax_base_minor': 164609054,
            },
            where: 'id = ?',
            whereArgs: [id],
          );
          await insertInvoiceItem(database.db, invoiceId: id, name: 'Çay');
        });
        await pumpPhone(tester, const StatsScreen(), locale: locale);
        await settle(tester, 30);
        // 987.654.321 with 164.609.054 of tax in it. (Each card is read
        // while it is on screen: the list is lazy.)
        final group = locale == 'tr' ? '.' : ',';
        await reach(tester, key('stats-ex-tax-value'));
        expect(
          tester.widget<Text>(key('stats-ex-tax-value')).data,
          startsWith(['823', '045', '267'].join(group)),
        );
        await reach(tester, key('stats-tax-value'));
        expect(
          tester.widget<Text>(key('stats-tax-value')).data,
          startsWith(['164', '609', '054'].join(group)),
        );
        expect(tester.takeException(), isNull);
        await scrollThrough(tester, 'statistics');
      });
    }
  });

  group('the main screens in Turkish', () {
    for (final (name, screen) in <(String, Widget)>[
      ('home', const HomeScreen()),
      ('sale', const SaleScreen()),
      ('products', const ProductsScreen()),
      ('new product', const ProductFormScreen()),
      ('archive', const ArchiveScreen()),
      ('statistics', const StatsScreen()),
      ('settings', const SettingsScreen()),
      ('invoice settings', const InvoiceSettingsScreen()),
      ('customers', const CustomersScreen()),
      ('debtors', const DebtorsScreen()),
      ('currencies', const CurrenciesScreen()),
      ('units', const UnitsScreen()),
    ]) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('$name fits, font ×$scale', (tester) async {
          await tester.runAsync(() async {
            final id = await insertProduct(
              database.db,
              name: 'Süzme yoğurt — günlük, 1 kg kova',
              code: '101',
            );
            await database.db.update('products', {'is_favorite': 1},
                where: 'id = ?', whereArgs: [id]);
            final invoice = await insertInvoice(
              database.db,
              invoiceNo: 1,
              customerName: 'Şükrü Öztürk Gıda Toptan Ltd. Şti.',
            );
            await insertInvoiceItem(
              database.db,
              invoiceId: invoice,
              name: 'Süzme yoğurt — günlük, 1 kg kova',
            );
          });
          await pumpPhone(tester, screen, locale: 'tr', textScale: scale);
          await scrollThrough(tester, name);
          expect(tester.takeException(), isNull);
        });
      }
    }

    // ITEMS LAYOUT (1.4.4): the List / Tablo switch under its title and the
    // small preview with the Turkish table in it.
    for (final scale in [1.0, 1.3]) {
      testWidgets('invoice settings with the table layout fit, font ×$scale',
          (tester) async {
        await store(tester, {
          SettingsKeys.invoiceLanguage: 'tr',
          SettingsKeys.invoiceItemsLayout: 'table',
        });
        await pumpPhone(tester, const InvoiceSettingsScreen(),
            locale: 'tr', textScale: scale);
        final form = find
            .descendant(
                of: find.byType(ListView), matching: find.byType(Scrollable))
            .first;
        await tester.scrollUntilVisible(key('invoice-items-layout'), 150,
            scrollable: form);
        await settle(tester, 4);
        expect(find.text('Ürünlerin görünümü'), findsOneWidget);
        expect(find.text('Tablo'), findsOneWidget);
        expect(tester.getRect(key('invoice-items-layout')).right,
            lessThanOrEqualTo(phone.width));
        await tester.scrollUntilVisible(
            key('invoice-items-layout-preview'), 150,
            scrollable: form);
        await settle(tester, 4);
        expect(
          find.descendant(
            of: key('invoice-items-layout-preview'),
            matching: find.text('Ürün'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });
}
