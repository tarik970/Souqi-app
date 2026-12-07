import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../config/features.dart';
import '../data/db/app_database.dart';
import '../data/repositories/archive_repository.dart';
import '../data/repositories/audit_repository.dart';
import '../data/repositories/currency_repository.dart';
import '../data/repositories/customer_repository.dart';
import '../data/repositories/debt_repository.dart';
import '../data/repositories/expense_repository.dart';
import '../data/repositories/hub_absence_repository.dart';
import '../data/repositories/invoice_correction_repository.dart';
import '../data/repositories/invoice_repository.dart';
import '../data/repositories/pin_repository.dart';
import '../data/repositories/price_change_repository.dart';
import '../data/repositories/pricing_repository.dart';
import '../data/repositories/product_catalog_repository.dart';
import '../data/repositories/product_merge_repository.dart';
import '../data/repositories/product_repository.dart';
import '../data/repositories/profit_repository.dart';
import '../data/repositories/settings_repository.dart';
import '../data/repositories/shift_repository.dart';
import '../data/repositories/stats_repository.dart';
import '../data/repositories/sync_repository.dart';
import '../data/repositories/unit_repository.dart';
import '../data/repositories/user_repository.dart';
import '../data/repositories/voucher_repository.dart';
import '../domain/models/currency.dart';
import '../domain/models/pricing.dart';
import '../domain/models/unit.dart';
import 'constants/settings_keys.dart';
import 'licensing/license_service.dart';
import 'licensing/license_status.dart';
import 'money/exchange.dart';
import 'security/code_cipher.dart';
import 'security/secure_key_store.dart';
import 'format/region_format.dart';

/// Overridden in main() with the opened database.
final databaseProvider = Provider<AppDatabase>(
  (ref) => throw StateError('databaseProvider must be overridden in main()'),
);

/// What opens database files: sqflite on the phone; tests override it with
/// sqflite_common_ffi. Backups use it for the snapshot and the restore.
final databaseFactoryProvider = Provider<DatabaseFactory>(
  (ref) => databaseFactory,
);

/// RESTARTS THE APP STATE on another database — after a restore — or on the
/// same one after an activation: every provider, the cipher with its loaded
/// keys and every screen are built again from scratch, and the license is
/// checked again (see `SouqiRoot` in app_root.dart). The default does
/// nothing (tests that pump a screen have no root to restart).
final appRestartProvider = Provider<
    Future<void> Function(AppDatabase db, AppRestartNotice? notice)>(
  (ref) => (_, _) async {},
);

/// What the app says once it has started over (see [appRestartProvider]).
enum AppRestartNotice {
  restored,
  restoreFailed,

  /// An activation code was accepted: the app starts over with what the
  /// license turns on.
  activated,

  /// SEVERAL DEVICES (1.4.0): this phone joined a shop — its data is the
  /// shop's now, and what it held before is in the backup made first.
  joinedShop,

  /// Joining a shop failed while the phone's data was being replaced:
  /// everything was put back as it was.
  joinFailed,
}

/// The notice of THIS start, shown once over the first screen; null on a
/// normal start.
final appStartNoticeProvider = Provider<AppRestartNotice?>((ref) => null);

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(ref.watch(databaseProvider).db),
);

final productRepositoryProvider = Provider<ProductRepository>(
  (ref) => ProductRepository(ref.watch(databaseProvider).db),
);

/// Takes the Database itself: a merge is one transaction.
final productMergeRepositoryProvider = Provider<ProductMergeRepository>(
  (ref) => ProductMergeRepository(ref.watch(databaseProvider).db),
);

final priceChangeRepositoryProvider = Provider<PriceChangeRepository>(
  (ref) => PriceChangeRepository(ref.watch(databaseProvider).db),
);

/// Price levels, packages and special prices (wholesale).
final pricingRepositoryProvider = Provider<PricingRepository>(
  (ref) => PricingRepository(ref.watch(databaseProvider).db),
);

/// The product form's Save (product + level prices + packages in one
/// transaction) and the audited save of a price level (wholesale).
final productCatalogRepositoryProvider = Provider<ProductCatalogRepository>(
  (ref) => ProductCatalogRepository(ref.watch(databaseProvider).db),
);

/// The price level slots, by id — every one of the five, active or not.
/// Invalidate after saving a level.
final priceLevelsProvider = FutureProvider<Map<int, PriceLevel>>(
  (ref) => ref.watch(pricingRepositoryProvider).levelMap(),
);

/// The levels a sale, a customer or a price field can choose from: the
/// active ones in their order, Retail first. Only Retail while price levels
/// are off.
final activePriceLevelsProvider = FutureProvider<List<PriceLevel>>((ref) async {
  final levels = await ref.watch(priceLevelsProvider.future);
  final active = [
    for (final level in levels.values)
      if (level.isRetail ||
          (featureOn(Feature.priceLevels) && level.isActive))
        level,
  ]..sort((a, b) => a.sortOrder != b.sortOrder
      ? a.sortOrder.compareTo(b.sortOrder)
      : a.id.compareTo(b.id));
  return active;
});

final unitRepositoryProvider = Provider<UnitRepository>(
  (ref) => UnitRepository(ref.watch(databaseProvider).db),
);

/// Where the card-code keys are kept: the Android Keystore. Tests override
/// it with an in-memory store.
final secretKeyStoreProvider = Provider<SecretKeyStore>(
  (ref) => const SecureStorageKeyStore(),
);

/// One cipher for the life of the app — it holds the loaded keys.
final codeCipherProvider = Provider<CodeCipher>(
  (ref) => CodeCipher(ref.watch(secretKeyStoreProvider)),
);

/// OFFLINE LICENSING (phase 5b): the service that checks the activation
/// code of this device, the trial and the clock — started by `AppStart` and
/// put here by `SouqiRoot`, like the database.
///
/// Null = no licensing in this scope: a widget test that pumps one screen
/// sells and prints freely. The app itself ALWAYS has one — `SouqiRoot`
/// cannot be built without it.
final licenseServiceProvider = Provider<LicenseService?>((ref) => null);

/// WHAT STANDS IN FRONT OF EVERY SALE, RETURN, VOID AND LEDGER ENTRY: the
/// license (when this scope has one) and — on a client of a shop — "the
/// main device was met recently enough" (app 1.4.1, `SellingGuard`). The
/// time it judges by is the licensing clock, which does not follow a date
/// that was set back; without a license service, the phone's own.
final sellingGuardProvider = Provider<LicenseGuard>((ref) {
  final license = ref.watch(licenseServiceProvider);
  return SellingGuard(
    ref.watch(databaseProvider).db,
    license: license,
    clock: license == null ? null : () => license.now,
  );
});

/// The rule itself, for the screens (`HubAbsence`): read with the same
/// clock as [sellingGuardProvider].
final hubAbsenceRepositoryProvider = Provider<HubAbsenceRepository>((ref) {
  final license = ref.watch(licenseServiceProvider);
  return HubAbsenceRepository(
    ref.watch(databaseProvider).db,
    clock: license == null ? null : () => license.now,
  );
});

final invoiceRepositoryProvider = Provider<InvoiceRepository>(
  (ref) => InvoiceRepository(
    ref.watch(databaseProvider).db,
    // With the feature off no code is ever taken: a product marked "sold
    // from code stock" then sells like any other service.
    codeCipher:
        featureOn(Feature.vouchers) ? ref.watch(codeCipherProvider) : null,
    // The license is checked again before every sale is saved.
    guard: ref.watch(sellingGuardProvider),
  ),
);

/// Voiding an invoice and returns (phase 7). Like a sale: the card codes
/// only come into it while their feature is on, and the license is checked
/// again before anything is written.
final invoiceCorrectionRepositoryProvider =
    Provider<InvoiceCorrectionRepository>(
  (ref) => InvoiceCorrectionRepository(
    ref.watch(databaseProvider).db,
    codeCipher:
        featureOn(Feature.vouchers) ? ref.watch(codeCipherProvider) : null,
    guard: ref.watch(sellingGuardProvider),
  ),
);

final voucherRepositoryProvider = Provider<VoucherRepository>(
  (ref) => VoucherRepository(
    ref.watch(databaseProvider).db,
    ref.watch(codeCipherProvider),
  ),
);

final auditRepositoryProvider = Provider<AuditRepository>(
  (ref) => AuditRepository(ref.watch(databaseProvider).db),
);

final pinRepositoryProvider = Provider<PinRepository>(
  (ref) => PinRepository(ref.watch(settingsRepositoryProvider)),
);

/// The check of a developer-signed, device-bound, single-use "PIN reset"
/// code against the licensing public key — for a shop that lost both its PIN
/// and its recovery code (`LicenseService.pinReset`). Null without a license
/// service: "Forgot PIN?" then takes the recovery code only.
final signedPinResetProvider = Provider<SignedPinReset?>(
  (ref) => ref.watch(licenseServiceProvider)?.pinReset,
);

final archiveRepositoryProvider = Provider<ArchiveRepository>(
  (ref) => ArchiveRepository(ref.watch(databaseProvider).db),
);

final customerRepositoryProvider = Provider<CustomerRepository>(
  (ref) => CustomerRepository(ref.watch(databaseProvider).db),
);

final debtRepositoryProvider = Provider<DebtRepository>(
  (ref) => DebtRepository(
    ref.watch(databaseProvider).db,
    // A new ledger entry needs the license; reading the ledger never does.
    guard: ref.watch(sellingGuardProvider),
  ),
);

final statsRepositoryProvider = Provider<StatsRepository>(
  (ref) => StatsRepository(ref.watch(databaseProvider).db),
);

/// Profit reports (app 1.2.0): read-only sums over the cost snapshots.
final profitRepositoryProvider = Provider<ProfitRepository>(
  (ref) => ProfitRepository(ref.watch(databaseProvider).db),
);

/// Expenses and the monthly recurring ones (app 1.2.0).
final expenseRepositoryProvider = Provider<ExpenseRepository>(
  (ref) => ExpenseRepository(ref.watch(databaseProvider).db),
);

/// Users and roles (app 1.3.0).
final userRepositoryProvider = Provider<UserRepository>(
  (ref) => UserRepository(ref.watch(databaseProvider).db),
);

/// This device's identity and the change log (app 1.3.0).
final syncRepositoryProvider = Provider<SyncRepository>(
  (ref) => SyncRepository(ref.watch(databaseProvider).db),
);

/// Shifts and the cash drawer (app 1.3.0).
final shiftRepositoryProvider = Provider<ShiftRepository>(
  (ref) => ShiftRepository(ref.watch(databaseProvider).db),
);

/// DEMO MODE (app 1.2.0): true in the scope `SouqiRoot` builds over the
/// separate demo database. Screens hide what must not run on made-up data
/// (licensing, backup, the daily jobs, archiving) and every paper carries
/// the DEMO mark. False everywhere else — and in tests.
final demoModeProvider = Provider<bool>((ref) => false);

final currencyRepositoryProvider = Provider<CurrencyRepository>(
  (ref) => CurrencyRepository(
    ref.watch(databaseProvider).db,
    ref.watch(settingsRepositoryProvider),
  ),
);

class AppLocaleNotifier extends Notifier<Locale> {
  AppLocaleNotifier([this._initial = const Locale('ar')]);

  final Locale _initial;

  @override
  Locale build() {
    // The formatters ask [RegionFormats] what "automatic" means for what
    // the seller types and for the week: the language of the screens.
    RegionFormats.setAppLanguage(_initial.languageCode);
    return _initial;
  }

  /// Applies the locale instantly and persists it.
  Future<void> set(Locale locale) async {
    RegionFormats.setAppLanguage(locale.languageCode);
    state = locale;
    await ref
        .read(settingsRepositoryProvider)
        .setString(SettingsKeys.appLanguage, locale.languageCode);
  }

  /// The locale is the same but what is written with it is not (the number
  /// or date format changed): rebuilds everything that watches the locale.
  void formatsChanged() => ref.notifyListeners();
}

/// Current UI locale. Seeded from settings in main(), persisted on change.
final appLocaleProvider =
    NotifierProvider<AppLocaleNotifier, Locale>(AppLocaleNotifier.new);

/// How numbers and dates are written and where the week starts (app 1.1.1,
/// Settings → Region). The formatters read [RegionFormats] directly; this
/// provider is how the setting is CHANGED: it persists the three rows, puts
/// the new format in force and makes every screen that shows a number or a
/// date build again.
class RegionFormatNotifier extends Notifier<RegionFormat> {
  @override
  RegionFormat build() => RegionFormats.current;

  Future<void> set(RegionFormat format) async {
    RegionFormats.apply(format);
    state = format;
    await ref.read(settingsRepositoryProvider).setMany(format.toMap());
    // Every screen that formats watches the locale: tell them all.
    ref.read(appLocaleProvider.notifier).formatsChanged();
  }
}

final regionFormatProvider =
    NotifierProvider<RegionFormatNotifier, RegionFormat>(
  RegionFormatNotifier.new,
);

class SetupDoneNotifier extends Notifier<bool> {
  SetupDoneNotifier([this._initial = false]);

  final bool _initial;

  @override
  bool build() => _initial;

  void complete() => state = true;
}

/// Whether first-launch setup has been completed. Seeded in main().
final setupDoneProvider =
    NotifierProvider<SetupDoneNotifier, bool>(SetupDoneNotifier.new);

/// Active units, presets first.
final unitsProvider = FutureProvider<List<Unit>>(
  (ref) => ref.watch(unitRepositoryProvider).list(),
);

/// All currencies including disabled ones (screens filter as needed).
final currenciesProvider = FutureProvider<List<Currency>>(
  (ref) => ref.watch(currencyRepositoryProvider).list(includeInactive: true),
);

final baseCurrencyCodeProvider = FutureProvider<String>(
  (ref) => ref.watch(currencyRepositoryProvider).baseCode(),
);

/// The base currency itself — statistics need its decimal places to turn
/// stored rate snapshots into base minor units.
final baseCurrencyProvider = FutureProvider<Currency>((ref) async {
  final currencies = await ref.watch(currenciesProvider.future);
  final code = await ref.watch(baseCurrencyCodeProvider.future);
  return currencies.firstWhere(
    (c) => c.code == code,
    // The base currency cannot be deleted, but a 0-decimal stand-in is a
    // better answer than a crashed statistics screen.
    orElse: () => Currency(
      code: code,
      nameAr: code,
      nameEn: code,
      decimalPlaces: 0,
      rate: RateFraction.one,
    ),
  );
});
