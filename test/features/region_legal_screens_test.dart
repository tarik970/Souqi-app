import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/money/money_format.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/invoice/legal_settings_screen.dart';
import 'package:souqi/features/region/region_settings_screen.dart';
import 'package:souqi/features/setup/setup_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'invoice_test_utils.dart';

/// THE SCREENS OF 1.1.1 over a real database: the country in the setup and
/// in Settings → Region (a preset that only fills defaults), the number and
/// date format and the first day of the week, and Settings → Invoice →
/// Legal & tax (titles, the legal line behind the PIN, the "Fatura"
/// warning shown once, the tax switch and its rates).
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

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

  Future<T> db<T extends Object>(
    WidgetTester tester,
    Future<T> Function() action,
  ) async {
    final result = await tester.runAsync(action);
    if (result == null) throw StateError('runAsync returned no result');
    return result;
  }

  /// The settings in force: what is stored, over the built-in defaults (a
  /// setting has no row until it is changed).
  Future<Map<String, String>> stored(WidgetTester tester) => db(
        tester,
        () async => {
          ...SettingsKeys.defaults,
          ...await SettingsRepository(database.db).getAll(),
        },
      );

  Future<void> store(WidgetTester tester, Map<String, String> values) =>
      tester.runAsync(() => SettingsRepository(database.db).setMany(values));

  Future<List<Map<String, Object?>>> audit(WidgetTester tester) =>
      db(tester, () => database.db.query('audit_log', orderBy: 'id'));

  Future<Map<String, Object?>> currency(WidgetTester tester, String code) =>
      db(
        tester,
        () async => (await database.db.query(
          'currencies',
          where: 'code = ?',
          whereArgs: [code],
        ))
            .single,
      );

  /// The app around [home]: its language follows the language provider, as
  /// in the real app, so a screen that switches the language is seen
  /// switching.
  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    String language = 'en',
  }) async {
    tester.view.physicalSize = const Size(1200, 7000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          databaseProvider.overrideWithValue(database),
          appLocaleProvider
              .overrideWith(() => AppLocaleNotifier(Locale(language))),
          nativeBridgeProvider.overrideWithValue(FakeNativeBridge()),
        ],
        child: Consumer(
          builder: (context, ref, _) => MaterialApp(
            locale: ref.watch(appLocaleProvider),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: home,
          ),
        ),
      ),
    );
    await settle(tester);
    expect(tester.takeException(), isNull);
  }

  Finder key(String value) => find.byKey(ValueKey(value));

  Future<void> tapKey(WidgetTester tester, String value) async {
    await tester.ensureVisible(key(value));
    await settle(tester, 2);
    await tester.tap(key(value));
    await animated(tester);
    expect(tester.takeException(), isNull);
  }

  String subtitleOf(WidgetTester tester, String tile) =>
      (tester.widget<ListTile>(key(tile)).subtitle! as Text).data!;

  /// Types [text] into the dialog that is open and saves it.
  Future<void> typeAndSave(WidgetTester tester, String text) async {
    expect(key('legal-text-dialog'), findsOneWidget);
    await tester.enterText(key('legal-text-field'), text);
    await tester.tap(key('legal-text-save'));
    await animated(tester);
  }

  Future<void> enterPin(WidgetTester tester, [String pin = '2580']) async {
    expect(key('pin-entry-dialog'), findsOneWidget);
    await tester.enterText(key('pin-entry-field'), pin);
    await tester.tap(key('pin-entry-ok'));
    await animated(tester);
  }

  group('setup', () {
    testWidgets('choosing Turkey: the screen turns Turkish at once, and '
        'Start fills in the Turkish defaults', (tester) async {
      await pump(tester, const SetupScreen(), language: 'ar');
      // The three languages and the three countries are offered.
      for (final choice in [
        'language-ar',
        'language-en',
        'language-tr',
        'country-SY',
        'country-TR',
        'country-OTHER',
      ]) {
        expect(key(choice), findsOneWidget, reason: choice);
      }

      await tapKey(tester, 'country-TR');
      expect(find.text('Başla'), findsOneWidget);
      expect(find.text('Türkiye'), findsOneWidget);

      await tapKey(tester, 'setup-start');
      await settle(tester, 30);
      final settings = await stored(tester);
      expect(settings[SettingsKeys.setupDone], '1');
      expect(settings[SettingsKeys.country], 'TR');
      expect(settings[SettingsKeys.appLanguage], 'tr');
      expect(settings[SettingsKeys.invoiceLanguage], 'tr');
      expect(settings[SettingsKeys.baseCurrencyCode], 'TRY');
      expect(settings[SettingsKeys.dateFormat], 'DMY_DOT');
      expect(settings[SettingsKeys.weekStart], 'MONDAY');
      // Numbers stay "by language": Turkish screens and papers write
      // 1.250,50, an Arabic invoice of the same shop 1,250.50.
      expect(settings[SettingsKeys.numberFormat], 'AUTO');
      expect(settings[SettingsKeys.defaultCountryCode], '90');
      // Nothing legal is switched on or stored: the defaults are built in.
      expect(settings[SettingsKeys.taxEnabled], '0');
      expect(settings.containsKey(SettingsKeys.legalFooterEnabled), isFalse);

      final lira = await currency(tester, 'TRY');
      expect(lira['decimal_places'], 2);
      expect(lira['symbol'], '₺');
      expect(lira['rate_num'], lira['rate_den']);

      // In force at once, without a restart.
      expect(formatMinor(125050, decimals: 2, locale: 'tr'), '1.250,50');
      expect(RegionFormats.current.dateStyle, DateStyle.dmyDot);
      expect(RegionFormats.firstWeekday, DateTime.monday);
    });

    testWidgets('Turkey with the app in English: the language chosen last '
        'stays, the papers are Turkish', (tester) async {
      await pump(tester, const SetupScreen(), language: 'ar');
      await tapKey(tester, 'country-TR');
      await tapKey(tester, 'language-en');
      expect(find.text('Start'), findsOneWidget);
      await tapKey(tester, 'setup-start');
      await settle(tester, 30);

      final settings = await stored(tester);
      expect(settings[SettingsKeys.appLanguage], 'en');
      expect(settings[SettingsKeys.invoiceLanguage], 'tr');
      expect(settings[SettingsKeys.baseCurrencyCode], 'TRY');
      expect(settings[SettingsKeys.weekStart], 'MONDAY');
    });

    testWidgets('untouched, the setup is what it always was: Syria, Arabic '
        'papers, the Syrian pound, a week from Saturday', (tester) async {
      await pump(tester, const SetupScreen(), language: 'ar');
      await tapKey(tester, 'setup-start');
      await settle(tester, 30);

      final settings = await stored(tester);
      expect(settings[SettingsKeys.country], 'SY');
      expect(settings[SettingsKeys.invoiceLanguage], 'ar');
      expect(settings[SettingsKeys.baseCurrencyCode], 'SYP');
      expect(settings[SettingsKeys.numberFormat], 'AUTO');
      expect(settings[SettingsKeys.dateFormat], 'AUTO');
      expect(settings[SettingsKeys.weekStart], 'SATURDAY');
      expect(settings[SettingsKeys.defaultCountryCode], '963');
      expect(RegionFormats.firstWeekday, DateTime.saturday);
    });

    testWidgets('"Other" fills in nothing', (tester) async {
      final before = await stored(tester);
      await pump(tester, const SetupScreen(), language: 'en');
      await tapKey(tester, 'country-OTHER');
      await tapKey(tester, 'setup-start');
      await settle(tester, 30);

      final settings = await stored(tester);
      expect(settings[SettingsKeys.country], 'OTHER');
      for (final unchanged in [
        SettingsKeys.invoiceLanguage,
        SettingsKeys.baseCurrencyCode,
        SettingsKeys.numberFormat,
        SettingsKeys.dateFormat,
        SettingsKeys.weekStart,
        SettingsKeys.defaultCountryCode,
      ]) {
        expect(settings[unchanged], before[unchanged], reason: unchanged);
      }
    });
  });

  group('Settings → Region', () {
    testWidgets('a shop from before 1.1.1 has no country, and everything is '
        'automatic', (tester) async {
      await pump(tester, const RegionSettingsScreen());
      for (final country in ['SY', 'TR', 'OTHER']) {
        expect(
          tester.widget<ListTile>(key('country-$country')).selected,
          isFalse,
          reason: country,
        );
      }
      expect(
        tester
            .widget<DropdownButton<NumberStyle>>(key('region-number-format'))
            .value,
        NumberStyle.auto,
      );
      expect(
        tester.widget<DropdownButton<DateStyle>>(key('region-date-format')).value,
        DateStyle.auto,
      );
      expect(
        tester.widget<DropdownButton<WeekStart>>(key('region-week-start')).value,
        WeekStart.auto,
      );
    });

    testWidgets('Turkey is asked first; cancelled, nothing changes; applied, '
        'the app is Turkish — and a shop with products keeps its currency',
        (tester) async {
      await tester.runAsync(
        () => insertProduct(database.db, name: 'Sugar', code: '101'),
      );
      final before = await stored(tester);
      await pump(tester, const RegionSettingsScreen());

      await tapKey(tester, 'country-TR');
      expect(find.byType(RegionPresetDialog), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await animated(tester);
      expect(await stored(tester), before);

      await tapKey(tester, 'country-TR');
      await tapKey(tester, 'region-apply');
      await settle(tester, 30);
      final settings = await stored(tester);
      expect(settings[SettingsKeys.country], 'TR');
      expect(settings[SettingsKeys.appLanguage], 'tr');
      expect(settings[SettingsKeys.invoiceLanguage], 'tr');
      expect(settings[SettingsKeys.dateFormat], 'DMY_DOT');
      expect(settings[SettingsKeys.weekStart], 'MONDAY');
      // Prices are stored in it: the currency is not a preset's to change.
      expect(settings[SettingsKeys.baseCurrencyCode], 'SYP');
      expect(
        find.text(
          'Ana para birimi SYP olarak kaldı: dükkânda ürün, satış veya borç '
          'varken değiştirilemez.',
        ),
        findsOneWidget,
      );
      // The page is Turkish now, with Turkey checked.
      expect(find.text('Bölge'), findsOneWidget);
      expect(tester.widget<ListTile>(key('country-TR')).selected, isTrue);
    });

    testWidgets('the number format, the date format and the first day of '
        'the week are each the owner\'s to set', (tester) async {
      await pump(tester, const RegionSettingsScreen());

      Future<void> choose<T>(String dropdown, String label) async {
        await tapKey(tester, dropdown);
        await tester.tap(find.text(label).last);
        await animated(tester);
        expect(tester.takeException(), isNull);
      }

      await choose<NumberStyle>('region-number-format', '1.250,50');
      expect((await stored(tester))[SettingsKeys.numberFormat], 'DOT_COMMA');
      // At once, on an English screen too.
      expect(formatMinor(125050, decimals: 2, locale: 'en'), '1.250,50');

      await choose<NumberStyle>('region-number-format', '1,250.50');
      expect((await stored(tester))[SettingsKeys.numberFormat], 'COMMA_DOT');
      expect(formatMinor(125050, decimals: 2, locale: 'tr'), '1,250.50');

      await tapKey(tester, 'region-date-format');
      final dotted = find.textContaining(RegExp(r'^\d\d\.\d\d\.\d{4}$'));
      await tester.tap(dotted.last);
      await animated(tester);
      expect((await stored(tester))[SettingsKeys.dateFormat], 'DMY_DOT');
      expect(
        paperDate(DateTime(2026, 11, 24), language: 'ar'),
        '24.11.2026',
      );

      await choose<WeekStart>('region-week-start', 'Sunday');
      expect((await stored(tester))[SettingsKeys.weekStart], 'SUNDAY');
      expect(RegionFormats.firstWeekday, DateTime.sunday);
      await choose<WeekStart>('region-week-start', 'Monday');
      expect(RegionFormats.firstWeekday, DateTime.monday);
    });
  });

  group('Settings → Invoice → Legal & tax', () {
    testWidgets('the note that these are not fiscal documents is always '
        'there, in every language', (tester) async {
      for (final (language, note) in [
        (
          'en',
          'Souqi documents are not official fiscal documents; check with '
              'your accountant.'
        ),
        (
          'tr',
          'Souqi belgeleri resmî mali belge değildir; mali müşavirinize '
              'danışın.'
        ),
        ('ar', 'مستندات Souqi ليست مستندات ضريبية رسمية؛ راجع محاسبك.'),
      ]) {
        await pump(tester, const LegalSettingsScreen(), language: language);
        expect(tester.widget<Text>(key('legal-note')).data, note);
      }
    });

    testWidgets('a Turkish invoice starts with "Bilgi Fişi", "Satış Belgesi" '
        'and the legal line on; Arabic and English with none of them',
        (tester) async {
      await store(tester, {SettingsKeys.invoiceLanguage: 'tr'});
      await pump(tester, const LegalSettingsScreen());
      expect(subtitleOf(tester, 'legal-title-thermal'), 'Bilgi Fişi');
      expect(subtitleOf(tester, 'legal-title-a4'), 'Satış Belgesi');
      expect(
        subtitleOf(tester, 'legal-footer-text'),
        'Bilgi Fişi — Mali değeri yoktur',
      );
      expect(
        tester.widget<SwitchListTile>(key('legal-footer-switch')).value,
        isTrue,
      );
      expect(tester.widget<SwitchListTile>(key('tax-switch')).value, isFalse);

      // The texts of another invoice language, without leaving the page.
      await tapKey(tester, 'language-en');
      expect(
        tester.widget<SwitchListTile>(key('legal-footer-switch')).value,
        isFalse,
      );
      expect(subtitleOf(tester, 'legal-title-thermal'), isNot('Bilgi Fişi'));
      await tapKey(tester, 'language-ar');
      expect(
        tester.widget<SwitchListTile>(key('legal-footer-switch')).value,
        isFalse,
      );
    });

    testWidgets('a title is the shop\'s to write, per language; "Fatura" is '
        'answered once with what Souqi does not issue', (tester) async {
      await store(tester, {SettingsKeys.invoiceLanguage: 'tr'});
      await pump(tester, const LegalSettingsScreen());

      await tapKey(tester, 'legal-title-thermal');
      await typeAndSave(tester, 'Satış Fişi');
      expect(find.byType(FaturaWarningDialog), findsNothing);
      expect(subtitleOf(tester, 'legal-title-thermal'), 'Satış Fişi');
      var settings = await stored(tester);
      expect(settings['doc_title_thermal_tr'], 'Satış Fişi');
      expect(settings.containsKey('doc_title_thermal_en'), isFalse);
      expect(settings[SettingsKeys.faturaWarningShown], '0');

      // "Fatura": saved as typed — the title is the owner's — with the
      // warning.
      await tapKey(tester, 'legal-title-a4');
      await typeAndSave(tester, 'Fatura');
      expect(find.byType(FaturaWarningDialog), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(FaturaWarningDialog),
          matching: find.textContaining(
            'Souqi does not issue official e-Fatura or e-Arşiv documents.',
          ),
        ),
        findsOneWidget,
      );
      await tester.tap(key('fatura-warning-ok'));
      await animated(tester);
      settings = await stored(tester);
      expect(settings['doc_title_a4_tr'], 'Fatura');
      expect(settings[SettingsKeys.faturaWarningShown], '1');

      // Once: not a second time.
      await tapKey(tester, 'legal-title-thermal');
      await typeAndSave(tester, 'FATURA');
      expect(find.byType(FaturaWarningDialog), findsNothing);
      expect((await stored(tester))['doc_title_thermal_tr'], 'FATURA');

      // Emptied: the paper prints no title at all.
      await tapKey(tester, 'legal-title-thermal');
      await typeAndSave(tester, '');
      expect((await stored(tester))['doc_title_thermal_tr'], '');
    });

    testWidgets('the legal line is changed behind the PIN and written to '
        'the audit log', (tester) async {
      await tester.runAsync(() async {
        final settings = SettingsRepository(database.db);
        await settings.setString(SettingsKeys.invoiceLanguage, 'tr');
        await PinRepository(settings).set('2580');
      });
      await pump(tester, const LegalSettingsScreen());

      // A wrong PIN: nothing changes, nothing is logged.
      await tapKey(tester, 'legal-footer-switch');
      expect(key('pin-entry-dialog'), findsOneWidget);
      await tester.enterText(key('pin-entry-field'), '0000');
      await tester.tap(key('pin-entry-ok'));
      await animated(tester);
      await tester.binding.handlePopRoute();
      await animated(tester);
      expect(
        (await stored(tester)).containsKey(SettingsKeys.legalFooterEnabled),
        isFalse,
      );
      expect(await audit(tester), isEmpty);

      // The right one: off.
      await tapKey(tester, 'legal-footer-switch');
      await enterPin(tester);
      await settle(tester, 20);
      expect((await stored(tester))[SettingsKeys.legalFooterEnabled], '0');
      expect(
        tester.widget<SwitchListTile>(key('legal-footer-switch')).value,
        isFalse,
      );
      var log = await audit(tester);
      expect(log.map((row) => row['action']), ['LEGAL_FOOTER_CHANGE']);

      // Its text too.
      await tapKey(tester, 'legal-footer-text');
      await typeAndSave(tester, 'Mali değeri yoktur');
      await enterPin(tester);
      await settle(tester, 20);
      expect(
        (await stored(tester))['legal_footer_text_tr'],
        'Mali değeri yoktur',
      );
      log = await audit(tester);
      expect(
        log.map((row) => row['action']),
        ['LEGAL_FOOTER_CHANGE', 'LEGAL_FOOTER_CHANGE'],
      );
      expect('${log.last['details']}', contains('Mali değeri yoktur'));
    });

    testWidgets('the identity fields are optional and saved as typed',
        (tester) async {
      await pump(tester, const LegalSettingsScreen());
      for (final (tile, row, value) in [
        ('legal-tax-number', SettingsKeys.bizTaxNumber, '1234567890'),
        ('legal-tax-office', SettingsKeys.bizTaxOffice, 'Kadıköy'),
        ('legal-mersis', SettingsKeys.bizMersisNo, '0123456789012345'),
        ('legal-trade-registry', SettingsKeys.bizTradeRegistryNo, '98765'),
        (
          'legal-address',
          SettingsKeys.bizAddress,
          'Çarşı Cad. No: 5, Kadıköy / İstanbul'
        ),
      ]) {
        expect((await stored(tester))[row], '', reason: row);
        await tapKey(tester, tile);
        await typeAndSave(tester, value);
        expect((await stored(tester))[row], value, reason: row);
        expect(subtitleOf(tester, tile), value);
      }
    });

    testWidgets('the tax is off until switched on; then its name, whether '
        'prices include it, the default rate and the list of rates',
        (tester) async {
      await pump(tester, const LegalSettingsScreen());
      for (final hidden in [
        'tax-name',
        'tax-included',
        'tax-default-rate',
        'tax-rate-add',
      ]) {
        expect(key(hidden), findsNothing, reason: hidden);
      }

      await tapKey(tester, 'tax-switch');
      var settings = await stored(tester);
      expect(settings[SettingsKeys.taxEnabled], '1');
      expect(settings[SettingsKeys.taxPricesInclude], '1');
      expect(settings[SettingsKeys.taxDefaultRateBp], '2000');
      expect(settings[SettingsKeys.taxRatesBp], '0,100,1000,2000');
      for (final rate in [0, 100, 1000, 2000]) {
        expect(key('tax-rate-$rate'), findsOneWidget);
      }

      // A rate of the shop's own: 8 %.
      await tapKey(tester, 'tax-rate-add');
      expect(find.byType(TaxRateDialog), findsOneWidget);
      await tester.enterText(key('tax-rate-field'), '8');
      await tester.tap(key('tax-rate-save'));
      await animated(tester);
      settings = await stored(tester);
      expect(settings[SettingsKeys.taxRatesBp], '0,100,800,1000,2000');
      expect(key('tax-rate-800'), findsOneWidget);

      // Prices without the tax.
      await tapKey(tester, 'tax-included');
      expect((await stored(tester))[SettingsKeys.taxPricesInclude], '0');

      // Its name on paper, in the invoice language.
      await tapKey(tester, 'tax-name');
      await typeAndSave(tester, 'TVA');
      expect(
        (await stored(tester)).entries.where(
              (row) => row.key.startsWith('tax_name_') && row.value == 'TVA',
            ),
        hasLength(1),
      );

      // Off again: the rates stay stored for the next time.
      await tapKey(tester, 'tax-switch');
      settings = await stored(tester);
      expect(settings[SettingsKeys.taxEnabled], '0');
      expect(settings[SettingsKeys.taxRatesBp], '0,100,800,1000,2000');
      expect(key('tax-rate-add'), findsNothing);
    });
  });
}
