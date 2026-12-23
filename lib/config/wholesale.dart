/// WHOLESALE (app version 1.1.0): the shop's own switches for the three
/// opt-in features — price levels, packages, A4 documents — and the format
/// each kind of document goes out in.
///
/// A feature of [Feature.wholesale] is on when the build has it, the license
/// has it AND the shop switched it on here. Choosing the shop type
/// "Wholesale" switches all three on (and makes invoices and statements A4);
/// Settings → Wholesale has a switch for each. A grocery or cards shop never
/// switches anything on and sees exactly what it always saw.
library;

import '../core/constants/settings_keys.dart';
import '../data/repositories/settings_repository.dart';
import 'features.dart';

/// The fourth shop type (beside GROCERY / CARDS / BOTH).
const String shopTypeWholesale = 'WHOLESALE';

/// The settings key of each opt-in feature's switch.
const Map<Feature, String> featureSwitchKeys = {
  Feature.priceLevels: SettingsKeys.wholesalePriceLevels,
  Feature.packages: SettingsKeys.wholesalePackages,
  Feature.a4: SettingsKeys.wholesaleA4,
  // Profit & reports (app version 1.2.0): Settings → Profit & expenses.
  Feature.profit: SettingsKeys.profitEnabled,
  // Shifts & the cash drawer (app version 1.3.0): Settings → Shifts.
  Feature.shifts: SettingsKeys.shiftsEnabled,
  // Stock (app version 2.0.0): Settings → Stock. READ here; switched by
  // `StockRepository.switchOn` / `switchOff`, which do more than this.
  Feature.inventory: SettingsKeys.inventoryEnabled,
  // Purchases and suppliers (app version 2.0.1): the same section, switched
  // by `PurchaseSwitch`.
  Feature.purchases: SettingsKeys.purchasesEnabled,
  // Several locations (app version 2.0.2): the same section, switched by
  // `LocationRepository`.
  Feature.multiLocation: SettingsKeys.multiLocationEnabled,
};

/// Reads the shop's switches and puts them in force ([FeatureGate]). Called
/// on every app start, and again after one of them changed.
Future<void> loadFeatureSwitches(SettingsRepository settings) async {
  final on = <Feature>[];
  for (final MapEntry(key: feature, value: key) in featureSwitchKeys.entries) {
    if (await settings.getBool(key)) on.add(feature);
  }
  FeatureGate.applySwitches(on);
}

/// Switches one opt-in feature on or off, and puts it in force. The caller
/// starts the app's state over (`appRestartProvider`): `featureOn` is asked
/// in every build and nothing listens to it.
Future<void> setFeatureSwitch(
  SettingsRepository settings,
  Feature feature,
  bool on,
) async {
  final key = featureSwitchKeys[feature];
  if (key == null) {
    throw ArgumentError.value(feature, 'feature', 'not an opt-in feature');
  }
  if (feature == Feature.inventory) {
    throw ArgumentError('StockRepository.switchOn / switchOff do this');
  }
  if (feature == Feature.purchases) {
    throw ArgumentError('PurchaseSwitch.on / off do this');
  }
  if (feature == Feature.multiLocation) {
    throw ArgumentError('LocationRepository.switchOn / switchOff do this');
  }
  await settings.setBool(key, on);
  await loadFeatureSwitches(settings);
}

/// What choosing the shop type "Wholesale" does: the three features on, and
/// A4 for the two documents a wholesaler hands over — invoices and account
/// statements. Returns and receipts stay on the receipt printer until the
/// shop says otherwise. Nothing is switched for a license that does not
/// have the feature: its switch simply has no effect.
Future<void> applyWholesaleDefaults(SettingsRepository settings) async {
  await settings.setMany({
    SettingsKeys.wholesalePriceLevels: '1',
    SettingsKeys.wholesalePackages: '1',
    SettingsKeys.wholesaleA4: '1',
    SettingsKeys.docFormatInvoice: DocumentFormat.a4.db,
    SettingsKeys.docFormatStatement: DocumentFormat.a4.db,
  });
  await loadFeatureSwitches(settings);
}

/// How a document goes out.
enum DocumentFormat {
  /// The receipt printer / the invoice picture, as always.
  thermal('THERMAL'),

  /// An A4 PDF: the system print dialog, share, save.
  a4('A4');

  const DocumentFormat(this.db);

  final String db;

  static DocumentFormat fromDb(String? value) =>
      value == a4.db ? a4 : thermal;
}

/// The kinds of document that have a format of their own.
enum DocumentKind {
  invoice(SettingsKeys.docFormatInvoice),
  saleReturn(SettingsKeys.docFormatReturn),
  receipt(SettingsKeys.docFormatReceipt),
  statement(SettingsKeys.docFormatStatement),

  /// The four papers of buying (app 2.0.1): goods received, goods sent back,
  /// money paid to a supplier, a supplier's statement. One choice for all.
  purchase(SettingsKeys.docFormatPurchase),

  /// The paper that goes with goods from one place to another (app 2.0.5).
  transfer(SettingsKeys.docFormatTransfer);

  const DocumentKind(this.settingsKey);

  final String settingsKey;
}

/// The format [kind] goes out in: A4 only while the A4 feature is on.
Future<DocumentFormat> documentFormatOf(
  SettingsRepository settings,
  DocumentKind kind,
) async {
  if (!featureOn(Feature.a4)) return DocumentFormat.thermal;
  return DocumentFormat.fromDb(await settings.getString(kind.settingsKey));
}
