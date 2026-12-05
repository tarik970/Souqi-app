import 'dart:ui' show Locale;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/app_root.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/money/money_format.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/utils/date_ranges.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/currency_repository.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/region/region_presets.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/licensing/license_test_kit.dart';
import '../data/db_test_utils.dart';

/// COUNTRY PRESETS (app 1.1.1): what choosing Syria, Turkey or "Other"
/// fills in — and what it never touches. A preset is a set of defaults, not
/// a mode: every value it writes is an ordinary setting.
void main() {
  setUpAll(sqfliteFfiInit);
  tearDown(RegionFormats.reset);

  late AppDatabase database;
  late ProviderContainer container;
  late SettingsRepository settings;

  setUp(() async {
    database = await openTestDb();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(database)],
    );
    settings = SettingsRepository(database.db);
  });
  tearDown(() async {
    container.dispose();
    await database.close();
  });

  CurrencyRepository currencies() =>
      CurrencyRepository(database.db, settings);

  Future<Map<String, String>> stored() => settings.getAll();

  /// What every start of the app does (main.dart), on a phone of the tests.
  Future<AppStart> startApp() {
    addTearDown(FeatureGate.reset);
    return AppStart.load(
      database,
      keys: InMemoryKeyStore(),
      platform: FakeLicensePlatform(androidId: 'aaaaaaaa11111111'),
    );
  }

  group('a new shop that chooses Turkey', () {
    test('gets Turkish, lira with two decimals, dd.MM.yyyy and Monday',
        () async {
      final outcome = await applyRegionPreset(container, Country.turkey);
      expect(outcome, PresetCurrencyOutcome.applied);

      final rows = await stored();
      expect(rows[SettingsKeys.country], 'TR');
      expect(rows[SettingsKeys.appLanguage], 'tr');
      expect(rows[SettingsKeys.invoiceLanguage], 'tr');
      expect(rows[SettingsKeys.defaultCountryCode], '90');
      expect(rows[SettingsKeys.dateFormat], 'DMY_DOT');
      expect(rows[SettingsKeys.weekStart], 'MONDAY');
      // The number format stays "by language": a Turkish screen writes
      // 1.250,50 and an Arabic invoice of the same shop 1,250.50.
      expect(rows[SettingsKeys.numberFormat], 'AUTO');

      // The base currency: the lira, two decimals, the ₺ sign, rate 1.
      expect(await currencies().baseCode(), 'TRY');
      final lira = (await currencies().getByCode('TRY'))!;
      expect(lira.decimalPlaces, 2);
      expect(lira.symbol, '₺');
      expect(lira.rate.numerator, lira.rate.denominator);
      expect(lira.isActive, isTrue);
      // The currencies the shop had are still there, each waiting for its
      // rate against the lira — never usable at a stale one.
      for (final code in ['SYP', 'USD']) {
        final other = (await currencies().getByCode(code))!;
        expect(other.rateUpdatedAt, isNull, reason: code);
      }

      // In force at once, without a restart.
      expect(container.read(appLocaleProvider), const Locale('tr'));
      expect(container.read(regionFormatProvider).dateStyle, DateStyle.dmyDot);
      expect(RegionFormats.appLanguage, 'tr');
      expect(formatMinor(125050, decimals: 2, locale: 'tr', symbol: '₺'),
          '1.250,50 ₺');
      expect(paperDate(DateTime(2026, 12, 31), language: 'tr'), '31.12.2026');
      expect(
        startOfWeek(DateTime(2026, 11, 24, 15)), // a Tuesday
        DateTime(2026, 11, 23),
      );
      expect(await container.read(countryProvider.future), Country.turkey);

      // The Turkish papers get their built-in titles and legal line from
      // the language alone; the tax stays OFF.
      final invoice = await container.read(invoiceSettingsProvider.future);
      expect(invoice.language, 'tr');
      expect(invoice.legal.footerOn('tr'), isTrue);
      expect(invoice.legal.tax.enabled, isFalse);
      expect(rows.containsKey(SettingsKeys.taxEnabled), isFalse);
    });

    test('and the next start of the app reads it all back', () async {
      await applyRegionPreset(container, Country.turkey);
      RegionFormats.reset();
      final start = await startApp();
      expect(start.locale.languageCode, 'tr');
      expect(RegionFormats.current,
          const RegionFormat(dateStyle: DateStyle.dmyDot, weekStart: WeekStart.monday));
      expect(RegionFormats.appLanguage, 'tr');
      expect(RegionFormats.inputStyle, NumberStyle.dotComma);
    });

    test('the setup screen keeps the language the owner is looking at',
        () async {
      // The owner tapped Turkey (the screen went Turkish), then chose
      // English above it, then "Start".
      await container
          .read(appLocaleProvider.notifier)
          .set(const Locale('en'));
      await applyRegionPreset(container, Country.turkey, keepAppLanguage: true);
      final rows = await stored();
      expect(rows[SettingsKeys.appLanguage], 'en');
      expect(rows[SettingsKeys.invoiceLanguage], 'tr');
      expect(container.read(appLocaleProvider), const Locale('en'));
      expect(await currencies().baseCode(), 'TRY');
    });
  });

  group('Syria and Other', () {
    test('Syria is what a new shop always was', () async {
      final outcome = await applyRegionPreset(container, Country.syria);
      expect(outcome, PresetCurrencyOutcome.unchanged);
      final rows = await stored();
      expect(rows[SettingsKeys.country], 'SY');
      expect(rows[SettingsKeys.appLanguage], 'ar');
      expect(rows[SettingsKeys.invoiceLanguage], 'ar');
      expect(rows[SettingsKeys.defaultCountryCode], '963');
      expect(rows[SettingsKeys.numberFormat], 'AUTO');
      expect(rows[SettingsKeys.dateFormat], 'AUTO');
      expect(rows[SettingsKeys.weekStart], 'SATURDAY');
      expect(await currencies().baseCode(), 'SYP');
      expect((await currencies().getByCode('SYP'))!.decimalPlaces, 0);
      expect(startOfWeek(DateTime(2026, 11, 24, 15)), DateTime(2026, 11, 21));
    });

    test('Other remembers the choice and fills in nothing', () async {
      await container
          .read(appLocaleProvider.notifier)
          .set(const Locale('en'));
      final before = await stored();
      final outcome = await applyRegionPreset(container, Country.other);
      expect(outcome, PresetCurrencyOutcome.unchanged);
      final after = await stored();
      expect(after[SettingsKeys.country], 'OTHER');
      expect(Map.of(after)..remove(SettingsKeys.country), before);
      expect(await currencies().baseCode(), 'SYP');
      expect(container.read(appLocaleProvider), const Locale('en'));
      expect(RegionFormats.current, const RegionFormat());
    });
  });

  group('never forced', () {
    test('an existing shop is not changed by the update: no country, '
        'everything automatic', () async {
      // A database that simply opens in 1.1.1.
      final start = await startApp();
      expect(start.locale.languageCode, 'ar');
      expect(await container.read(countryProvider.future), isNull);
      expect(RegionFormats.current, const RegionFormat());
      expect(await currencies().baseCode(), 'SYP');
      final rows = await stored();
      for (final key in [
        SettingsKeys.country,
        SettingsKeys.numberFormat,
        SettingsKeys.dateFormat,
        SettingsKeys.weekStart,
      ]) {
        expect(rows.containsKey(key), isFalse, reason: key);
      }
      // What it prints and shows is what it printed and showed.
      expect(formatMinor(125050, decimals: 2, locale: 'ar'), '1,250.50');
      expect(paperDate(DateTime(2026, 12, 31), language: 'ar'), '2026/12/31');
      expect(startOfWeek(DateTime(2026, 11, 24, 15)), DateTime(2026, 11, 21));
    });

    test('a shop with products keeps its base currency', () async {
      await insertProduct(database.db, name: 'Sugar');
      final outcome = await applyRegionPreset(container, Country.turkey);
      expect(outcome, PresetCurrencyOutcome.kept);
      expect(await currencies().baseCode(), 'SYP');
      expect(await currencies().getByCode('TRY'), isNull,
          reason: 'not even added: nothing was asked for');
      // Everything else of the preset is still filled in.
      final rows = await stored();
      expect(rows[SettingsKeys.invoiceLanguage], 'tr');
      expect(rows[SettingsKeys.dateFormat], 'DMY_DOT');
    });

    test('a shop with sales or debts keeps its base currency', () async {
      final invoice = await insertInvoice(database.db, invoiceNo: 1);
      await insertInvoiceItem(database.db, invoiceId: invoice);
      expect(
        await applyRegionPreset(container, Country.turkey),
        PresetCurrencyOutcome.kept,
      );
      expect(await currencies().baseCode(), 'SYP');
    });

    test('a customer who owes keeps it too', () async {
      final customer = await insertCustomer(database.db);
      await DebtRepository(database.db)
          .addManualDebt(customerId: customer, amountBaseMinor: 5000);
      expect(
        await applyPresetCurrency(database.db, RegionPreset.turkey.currency),
        PresetCurrencyOutcome.kept,
      );
      expect(await currencies().baseCode(), 'SYP');
    });

    test('a lira the shop already added is reused, not duplicated', () async {
      await database.db.insert('currencies', {
        'code': 'TRY',
        'name_ar': 'ليرة تركية',
        'name_en': 'Turkish Lira',
        'symbol': 'TL',
        'decimal_places': 2,
        'rate_num': 400,
        'rate_den': 1,
        'rate_updated_at': 1,
        'is_active': 0,
        'sort_order': 2,
      });
      expect(
        await applyPresetCurrency(database.db, RegionPreset.turkey.currency),
        PresetCurrencyOutcome.applied,
      );
      final lira = (await currencies().getByCode('TRY'))!;
      expect(lira.symbol, 'TL', reason: 'the shop\'s own row is kept');
      expect(lira.rate.numerator, lira.rate.denominator);
      expect(lira.isActive, isTrue);
      expect(
        await database.db
            .query('currencies', where: 'code = ?', whereArgs: ['TRY']),
        hasLength(1),
      );
    });

    test('everything a preset filled in can be changed afterwards',
        () async {
      await applyRegionPreset(container, Country.turkey);
      await container.read(regionFormatProvider.notifier).set(
            const RegionFormat(
              numberStyle: NumberStyle.commaDot,
              dateStyle: DateStyle.dmySlash,
              weekStart: WeekStart.sunday,
            ),
          );
      await container
          .read(appLocaleProvider.notifier)
          .set(const Locale('ar'));
      expect(formatMinor(125050, decimals: 2, locale: 'tr'), '1,250.50');
      expect(paperDate(DateTime(2026, 12, 31), language: 'tr'), '31/12/2026');
      expect(startOfWeek(DateTime(2026, 11, 24, 15)), DateTime(2026, 11, 22));
      final rows = await stored();
      expect(rows[SettingsKeys.country], 'TR', reason: 'still the country');
      expect(rows[SettingsKeys.numberFormat], 'COMMA_DOT');
      expect(rows[SettingsKeys.appLanguage], 'ar');
    });

    test('the presets themselves', () {
      expect(RegionPreset.of(Country.turkey).currency!.code, 'TRY');
      expect(RegionPreset.of(Country.turkey).currency!.decimalPlaces, 2);
      expect(RegionPreset.of(Country.syria).currency!.code, 'SYP');
      expect(RegionPreset.of(Country.other).currency, isNull);
      expect(RegionPreset.of(Country.other).format, isNull);
      expect(Country.fromDb('TR'), Country.turkey);
      expect(Country.fromDb(''), isNull);
      expect(Country.fromDb(null), isNull);
      expect(Country.fromDb('XX'), isNull);
    });
  });
}
