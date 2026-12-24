/// WHAT THE APP MAY SHOW AND DO: the compile-time flags, the license, and
/// the one question the rest of the code asks — [featureOn].
///
/// When a feature is off, nothing related to it may appear anywhere in the
/// UI (menus, buttons, invoice lines, stats). The database tables always
/// exist from schema version 1, so turning a feature on later needs no
/// migration — and turning one off deletes nothing.
library;

import '../core/licensing/license_codec.dart';

// ---- Compile-time flags: the UPPER LIMIT ---------------------------------
//
// A flag that is false here is off in this build whatever a license says.
// Nothing outside this file reads these constants: everything asks
// [featureOn].
const bool debtEnabled = true;
const bool barcodeEnabled = true;
const bool discountEnabled = true;
const bool customersEnabled = true;
const bool accountsEnabled = true;
const bool voucherStockEnabled = true;
const bool multiCurrencyEnabled = true;
const bool dailyReportEnabled = true;
const bool backupEnabled = true;
const bool priceLevelsEnabled = true;
const bool packagesEnabled = true;
const bool a4Enabled = true;
const bool profitEnabled = true;
const bool dailySummaryEnabled = true;
const bool usersEnabled = true;
const bool shiftsEnabled = true;
const bool inventoryEnabled = true;

const bool purchasesEnabled = true;

/// Warehouses, transfers and stocktakes (app 2.0.2).
const bool multiLocationEnabled = true;

/// Accounts and debt both require customers. Asserted at startup.
const bool featureFlagsConsistent =
    customersEnabled || (!debtEnabled && !accountsEnabled);

/// The parts of the app a license can turn on or off. Each has a bit in the
/// license's feature mask ([licenseFeatureBits], by [wire] name) and a
/// compile-time flag above.
enum Feature {
  /// The customer debt ledger.
  debt('debt', debtEnabled),

  /// Customers (and attaching one to a sale).
  customers('customers', customersEnabled),

  /// Cards / accounts and renewals.
  accounts('accounts', accountsEnabled),

  /// Prepaid card codes sold from stock.
  vouchers('vouchers', voucherStockEnabled),

  /// Product barcodes and scanning them.
  barcode('barcode', barcodeEnabled),

  /// A discount on an invoice.
  discount('discount', discountEnabled),

  /// Prices, invoices and payments in more than the base currency.
  multiCurrency('multiCurrency', multiCurrencyEnabled),

  /// The daily automatic debt report.
  dailyReport('dailyReport', dailyReportEnabled),

  /// Backup and restore (by hand and the daily automatic one).
  backup('backup', backupEnabled),

  /// WHOLESALE: price levels (Retail / Wholesale / …), a customer's level
  /// and special prices.
  priceLevels('priceLevels', priceLevelsEnabled, optIn: true),

  /// WHOLESALE: packages of a product (carton of 12) with their own
  /// barcodes and prices.
  packages('packages', packagesEnabled, optIn: true),

  /// WHOLESALE: A4 documents (PDF, the system print dialog).
  a4('a4', a4Enabled, optIn: true),

  /// PROFIT & REPORTS (app 1.2.0): cost prices, the cost snapshot of every
  /// sale, the profit reports and the expenses. OPT-IN like the wholesale
  /// features: a shop that never switches it on (Settings → Profit &
  /// expenses) sees nothing of it.
  profit('profit', profitEnabled, optIn: true),

  /// The daily summary notification and its screen (app 1.2.0). Not an
  /// opt-in feature: it has its own on/off like the daily debt report, and
  /// nothing but its settings tile shows until that is turned on.
  dailySummary('dailySummary', dailySummaryEnabled),

  /// USERS & PERMISSIONS (app 1.3.0): users with a PIN of their own, roles
  /// and what each may do. Not an opt-in switch: it is on when the shop HAS
  /// users — a shop that never adds a second one sees no login and nothing
  /// else of it but the "Users" tile in the settings.
  users('users', usersEnabled),

  /// SHIFTS & THE CASH DRAWER (app 1.3.0). OPT-IN: Settings → Shifts →
  /// "Use shifts".
  shifts('shifts', shiftsEnabled, optIn: true),

  /// STOCK (app 2.0.0): how many are left — counting, write-offs, low
  /// stock, the stock value. OPT-IN: Settings → Stock. Its switch does more
  /// than the others': `StockRepository.switchOn` makes the shop's place and
  /// remembers since when. THE LEDGER FOLLOWS THE SHOP'S SWITCH, NEVER THE
  /// LICENSE OF THE DEVICE ([StockLedger.open] reads the setting): a counter
  /// whose license ended still moves the goods it sells.
  inventory('inventory', inventoryEnabled, optIn: true),

  /// Suppliers, goods received, what we owe, average cost (app 2.0.1).
  /// OPT-IN, and only beside [inventory]: Settings → Stock → "Purchases and
  /// suppliers". Like the stock's, its switch does more than the others'
  /// (`PurchaseSwitch`): the built-in "cash purchase" supplier, and the
  /// average costs written back into the products when it goes off.
  purchases('purchases', purchasesEnabled, optIn: true),

  /// Warehouses, transfers, stocktakes with several people (app 2.0.2).
  /// OPT-IN, and only beside [inventory]: Settings → Stock → "Several
  /// locations". Its switch does more than the others' too
  /// (`LocationRepository.switchOn`): the hidden place "on the way".
  multiLocation('multiLocation', multiLocationEnabled, optIn: true);

  const Feature(this.wire, this.compiledIn, {this.optIn = false});

  /// The three wholesale features.
  static const List<Feature> wholesale = [priceLevels, packages, a4];

  /// An OPT-IN feature is on only when, beside the build and the license,
  /// THE SHOP switched it on (shop type "Wholesale", or Settings →
  /// Wholesale). Everything a grocery or cards shop sees is exactly what it
  /// was before these features existed — also during a trial, which has
  /// every feature.
  final bool optIn;

  /// Its name in a license and in the key generator's `--features`.
  final String wire;

  /// The compile-time flag: false = not in this build at all.
  final bool compiledIn;

  /// Its bit in a license's feature mask.
  int get bit => licenseFeatureBits[wire]!;

  /// What it cannot work without (accounts and debt need customers, the
  /// daily report needs the ledger, purchases and locations need stock).
  List<Feature> get requires => [
        for (final name in licenseFeatureRequires[wire] ?? const <String>[])
          Feature.values.firstWhere((f) => f.wire == name),
      ];
}

/// THE question: is [feature] on — compiled into this build, allowed by the
/// license (or the trial), and so is everything it requires?
///
/// Used everywhere, with or without a `ref`: screens, providers, the invoice
/// renderer, and the background engine of the daily job. Nothing reads the
/// flags above or the license's mask directly.
///
/// The answer changes only when a license is activated; the app then starts
/// its state over (`appRestartProvider`), so no widget keeps an old answer.
bool featureOn(Feature feature) => FeatureGate.isOn(feature);

/// COSTS AND PROFIT ARE SHOWN ON THIS DEVICE (app 2.0.7): the profit
/// feature is on, and this is not a distributor's phone, which holds none
/// of them. The expenses go on asking [featureOn] for `Feature.profit`: a
/// distributor records theirs.
bool get costsOn => featureOn(Feature.profit) && !FeatureGate.withoutCosts;

/// What the license allows, as [featureOn] reads it.
///
/// Set from the checked license on every app start, on activation, and by
/// the background engine before it runs the daily job (`LicenseService`).
/// Until then — and in tests that do not care — everything the build has is
/// on. This is only the switchboard of what is SHOWN: selling, printing and
/// the ledger each check the license itself again (`LicenseGuard`).
abstract final class FeatureGate {
  static int _licensed = allLicenseFeatures;

  /// The opt-in features the shop switched on ([Feature.optIn]).
  static int _switchedOn = 0;

  /// What THIS DEVICE does not have, whatever the license and the shop's
  /// switches say (several devices in one shop).
  ///
  /// App 1.4.0 kept cash-drawer shifts on the Hub, so a CLIENT had none.
  /// SINCE APP 1.4.1 A CLIENT HAS ITS OWN SHIFTS (it opens, counts and
  /// closes them, and they go up to the main device with the rest of its
  /// work): nothing is switched off for an ordinary client any more. A
  /// DISTRIBUTOR'S PHONE (app 2.0.7) has no purchases: it does not hold
  /// them.
  ///
  /// Set by `DeviceGate.apply` (lib/config/device_gate.dart) and by nothing
  /// else; [reset] leaves it alone — `DeviceGate.reset` clears it.
  static int _notOnThisDevice = 0;

  /// This device holds no costs (a distributor's phone): see [costsOn].
  static bool withoutCosts = false;

  /// Puts the device's kind in force: [field] = this device is a
  /// distributor's phone. Only `DeviceGate` calls this.
  static void applyDevice({required bool field}) {
    withoutCosts = field;
    _notOnThisDevice = field ? Feature.purchases.bit : 0;
  }

  /// The mask in force.
  static int get mask => _licensed;

  /// Puts the shop's own switches in force: of the opt-in features, exactly
  /// [on] are switched on. Read from the settings on every app start and
  /// when one of them changes (`featureSwitchesProvider`).
  static void applySwitches(Iterable<Feature> on) => _switchedOn = maskOf(on);

  /// The shop's own switches as they are in force — to tell whether reading
  /// them again changed anything (a counter applies the main device's
  /// change live, app 1.4.5).
  static int get switches => _switchedOn;

  /// Switches [features] on beside what is on already (tests).
  static void switchOn(Iterable<Feature> features) =>
      _switchedOn |= maskOf(features);

  /// Whether the license (and the build) would allow [feature], whatever
  /// the shop's own switch says — what decides if the switch is offered.
  static bool isAvailable(Feature feature) {
    if (_notOnThisDevice & feature.bit != 0) return false;
    final needs = _needs[feature]!;
    return needs.compiledIn && _licensed & needs.mask == needs.mask;
  }

  /// Puts a license's feature mask in force.
  static void apply(int mask) => _licensed = mask;

  /// Everything on except [off] (tests of a feature that is turned off).
  static void applyWithout(Iterable<Feature> off) =>
      _licensed = allLicenseFeatures & ~maskOf(off);

  /// Back to "everything the build has", the opt-in features switched off
  /// (tests).
  static void reset() {
    _licensed = allLicenseFeatures;
    _switchedOn = 0;
  }

  /// For each feature: itself and everything it requires, all the way down —
  /// worked out once, because [isOn] is asked in every build.
  static final Map<Feature, ({int mask, bool compiledIn})> _needs = {
    for (final feature in Feature.values) feature: _closure(feature),
  };

  static ({int mask, bool compiledIn}) _closure(Feature feature) {
    var mask = feature.bit;
    var compiledIn = feature.compiledIn;
    for (final needed in feature.requires) {
      final below = _closure(needed);
      mask |= below.mask;
      compiledIn = compiledIn && below.compiledIn;
    }
    return (mask: mask, compiledIn: compiledIn);
  }

  static bool isOn(Feature feature) {
    if (feature.optIn && _switchedOn & feature.bit == 0) return false;
    // (A shop that switched stock off keeps its choice to enter purchases:
    // they are off with it, and back with it.)
    for (final needed in feature.requires) {
      if (!isOn(needed)) return false;
    }
    return isAvailable(feature);
  }

  /// The mask of [features] (tests and the key generator's own table).
  static int maskOf(Iterable<Feature> features) =>
      features.fold(0, (mask, feature) => mask | feature.bit);
}
