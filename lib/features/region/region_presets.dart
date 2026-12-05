/// COUNTRY PRESETS (app 1.1.1) — setup and Settings → Region.
///
/// A country is NEVER a mode of the app: it only fills in defaults, every
/// one of which the owner can change afterwards in its own place — the base
/// currency (Settings → Currencies, while no sale exists), the app language
/// (Settings), the invoice language (Settings → Invoice), the number and
/// date format and the first day of the week (Settings → Region), the phone
/// country code (the invoice settings). An existing shop is not touched by
/// an update: its country is "not chosen" until the owner picks one.
library;

import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/format/region_format.dart';
import '../../core/money/exchange.dart';
import '../../core/providers.dart';
import '../../data/repositories/currency_repository.dart';
import '../../data/repositories/settings_repository.dart';
import '../../domain/models/currency.dart';
import '../invoice/invoice_providers.dart';

/// The countries with a preset.
enum Country {
  syria('SY'),
  turkey('TR'),

  /// Any other country: nothing is filled in.
  other('OTHER');

  const Country(this.db);

  final String db;

  /// Null for a shop that never chose (every shop from before 1.1.1).
  static Country? fromDb(String? value) {
    for (final country in values) {
      if (country.db == value) return country;
    }
    return null;
  }
}

/// A currency a preset makes the base currency.
class CurrencyPreset {
  const CurrencyPreset({
    required this.code,
    required this.nameAr,
    required this.nameEn,
    required this.symbol,
    required this.decimalPlaces,
  });

  final String code;
  final String nameAr;
  final String nameEn;
  final String symbol;
  final int decimalPlaces;
}

/// What a country fills in. Null fields are left as they are.
class RegionPreset {
  const RegionPreset({
    required this.country,
    this.appLanguage,
    this.invoiceLanguage,
    this.currency,
    this.format,
    this.phoneCountryCode,
  });

  final Country country;
  final String? appLanguage;
  final String? invoiceLanguage;
  final CurrencyPreset? currency;
  final RegionFormat? format;
  final String? phoneCountryCode;

  static const RegionPreset syria = RegionPreset(
    country: Country.syria,
    appLanguage: 'ar',
    invoiceLanguage: 'ar',
    currency: CurrencyPreset(
      code: 'SYP',
      nameAr: 'ليرة سورية',
      nameEn: 'Syrian Pound',
      symbol: 'ل.س',
      decimalPlaces: 0,
    ),
    // What Souqi always did: 1,250.50, the dates of each language, and a
    // week that starts on Saturday.
    format: RegionFormat(weekStart: WeekStart.saturday),
    phoneCountryCode: '963',
  );

  static const RegionPreset turkey = RegionPreset(
    country: Country.turkey,
    appLanguage: 'tr',
    invoiceLanguage: 'tr',
    currency: CurrencyPreset(
      code: 'TRY',
      nameAr: 'ليرة تركية',
      nameEn: 'Turkish Lira',
      symbol: '₺',
      decimalPlaces: 2,
    ),
    // Numbers stay "by language" — a Turkish screen and a Turkish invoice
    // write 1.250,50, an Arabic invoice of the same shop 1,250.50 — while
    // the date and the week are the country's whatever the language.
    format: RegionFormat(
      dateStyle: DateStyle.dmyDot,
      weekStart: WeekStart.monday,
    ),
    phoneCountryCode: '90',
  );

  static const RegionPreset other = RegionPreset(country: Country.other);

  static RegionPreset of(Country country) => switch (country) {
        Country.syria => syria,
        Country.turkey => turkey,
        Country.other => other,
      };
}

/// What applying a preset did about the base currency.
enum PresetCurrencyOutcome {
  /// The preset has no currency, or it already is the base currency.
  unchanged,

  /// The base currency is now the preset's.
  applied,

  /// The shop already has sales, debts or products: its base currency is
  /// not something a preset may change.
  kept,
}

/// The country the shop chose; null = never chosen.
final countryProvider = FutureProvider<Country?>((ref) async {
  final stored = await ref
      .watch(settingsRepositoryProvider)
      .getStringOrNull(SettingsKeys.country);
  return Country.fromDb(stored);
});

/// Makes the preset's currency the base currency of [db] — only in a shop
/// that has nothing stored in a currency yet: no sale, no debt, no credit
/// limit ([`canChangeBase`]) and no product (its price would be left in a
/// currency without a rate).
Future<PresetCurrencyOutcome> applyPresetCurrency(
  Database db,
  CurrencyPreset? preset,
) async {
  if (preset == null) return PresetCurrencyOutcome.unchanged;
  return db.transaction((txn) async {
    final currencies = CurrencyRepository(txn, SettingsRepository(txn));
    if (await currencies.baseCode() == preset.code) {
      return PresetCurrencyOutcome.unchanged;
    }
    final hasProducts = Sqflite.firstIntValue(
          await txn.rawQuery('SELECT EXISTS(SELECT 1 FROM products)'),
        ) ==
        1;
    if (hasProducts || !await currencies.canChangeBase()) {
      return PresetCurrencyOutcome.kept;
    }
    if (await currencies.getByCode(preset.code) == null) {
      await currencies.insert(Currency(
        code: preset.code,
        nameAr: preset.nameAr,
        nameEn: preset.nameEn,
        symbol: preset.symbol,
        decimalPlaces: preset.decimalPlaces,
        rate: const RateFraction(1, 1),
      ));
    }
    await currencies.setBase(preset.code);
    return PresetCurrencyOutcome.applied;
  });
}

/// Fills in the defaults of [country] and remembers it as the shop's
/// country. [keepAppLanguage]: the setup screen has already switched the
/// app language when the country was tapped, and the owner may have changed
/// it again since.
///
/// Goes through the [container], not a widget's `ref`: a preset that
/// changes the language rebuilds the screen it was started from.
Future<PresetCurrencyOutcome> applyRegionPreset(
  ProviderContainer container,
  Country country, {
  bool keepAppLanguage = false,
}) async {
  final preset = RegionPreset.of(country);
  final settings = container.read(settingsRepositoryProvider);
  await settings.setMany({
    SettingsKeys.country: country.db,
    SettingsKeys.invoiceLanguage: ?preset.invoiceLanguage,
    SettingsKeys.defaultCountryCode: ?preset.phoneCountryCode,
  });
  final outcome = await applyPresetCurrency(
    container.read(databaseProvider).db,
    preset.currency,
  );
  final format = preset.format;
  if (format != null) {
    await container.read(regionFormatProvider.notifier).set(format);
  }
  final language = preset.appLanguage;
  if (language != null && !keepAppLanguage) {
    await container.read(appLocaleProvider.notifier).set(Locale(language));
  }
  // Everything that read what was just written reads it again.
  container
    ..invalidate(countryProvider)
    ..invalidate(invoiceSettingsProvider)
    ..invalidate(currenciesProvider)
    ..invalidate(baseCurrencyCodeProvider);
  return outcome;
}
