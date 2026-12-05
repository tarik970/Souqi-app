/// SALES TAX (KDV / VAT) — app 1.1.1. Pure math, no Flutter, no database.
///
/// OFF BY DEFAULT. With it off nothing here is ever asked: an invoice has no
/// tax mode, no breakdown, and its total is subtotal − discount as it always
/// was.
///
/// WITH IT ON, every line of a sale has a RATE in basis points (2000 = 20 %):
/// the product's own rate, or the shop's default rate when the product has
/// none. The lines of one rate form a GROUP, and the tax is worked out PER
/// GROUP — never per line, never on the whole invoice:
///
/// - the invoice discount is shared between the groups in proportion to
///   their line totals (cumulatively, so the shares add up to the discount
///   to the last minor unit);
/// - prices INCLUDE the tax (the default): of a group's amount G at rate r,
///   the base ("matrah") is round(G × 10000 / (10000 + r)) and the tax is
///   G − base — one rounding per group, and base + tax is G exactly, so the
///   invoice total does not move by switching the tax display on;
/// - prices EXCLUDE the tax: the base is G, the tax is round(G × r / 10000)
///   — one rounding per group — and the invoice total is the sum of
///   base + tax over the groups.
///
/// All rounding is the money module's half-up (`divRoundHalfUp`), on exact
/// BigInt fractions.
///
/// This is a DISPLAY of the tax inside a shop's own document. Souqi issues
/// no official fiscal document in any country.
library;

import 'dart:convert';

import '../../core/constants/settings_keys.dart';
import '../../core/money/rounding.dart';

/// Whether the prices of a sale had the tax inside them.
enum TaxMode {
  /// Prices include the tax: the total is what the lines add up to.
  included('INCLUDED'),

  /// Prices exclude it: the tax is added on top.
  excluded('EXCLUDED');

  const TaxMode(this.db);

  final String db;

  static TaxMode? fromDb(String? value) {
    for (final mode in values) {
      if (mode.db == value) return mode;
    }
    return null;
  }
}

/// The highest rate a product or the settings can carry: 100 %.
const int maxTaxRateBp = 10000;

/// The rates a new shop chooses from: 0, 1, 10 and 20 % (Turkey's KDV
/// rates). Only a default — the list is the shop's own.
const List<int> defaultTaxRatesBp = [0, 100, 1000, 2000];

/// The shop's tax settings (Settings → Invoice → Legal & tax).
class TaxConfig {
  const TaxConfig({
    this.enabled = false,
    this.pricesIncludeTax = true,
    this.defaultRateBp = 2000,
    this.ratesBp = defaultTaxRatesBp,
  });

  /// No tax: what every shop has until it turns the switch on.
  static const TaxConfig off = TaxConfig();

  final bool enabled;

  /// True (the default): a product's price is what the customer pays.
  final bool pricesIncludeTax;

  /// The rate of a product that has none of its own.
  final int defaultRateBp;

  /// The rates a product can be given, ascending, without duplicates.
  final List<int> ratesBp;

  /// From stored settings rows layered over the defaults.
  factory TaxConfig.fromMap(Map<String, String> stored) {
    String value(String key) => stored[key] ?? SettingsKeys.defaults[key] ?? '';
    final rates = parseTaxRates(value(SettingsKeys.taxRatesBp));
    final fallback = rates.isEmpty ? defaultTaxRatesBp : rates;
    final defaultRate = int.tryParse(value(SettingsKeys.taxDefaultRateBp));
    return TaxConfig(
      enabled: value(SettingsKeys.taxEnabled) == '1',
      pricesIncludeTax: value(SettingsKeys.taxPricesInclude) != '0',
      defaultRateBp: defaultRate != null && isValidTaxRate(defaultRate)
          ? defaultRate
          : fallback.last,
      ratesBp: fallback,
    );
  }

  Map<String, String> toMap() => {
        SettingsKeys.taxEnabled: enabled ? '1' : '0',
        SettingsKeys.taxPricesInclude: pricesIncludeTax ? '1' : '0',
        SettingsKeys.taxDefaultRateBp: '$defaultRateBp',
        SettingsKeys.taxRatesBp: ratesBp.join(','),
      };

  /// How a sale made now is taxed; null while the tax is off.
  TaxMode? get mode => !enabled
      ? null
      : (pricesIncludeTax ? TaxMode.included : TaxMode.excluded);

  /// The rate a line is taxed at: the product's own, else the default.
  int rateFor(int? productRateBp) => productRateBp ?? defaultRateBp;

  /// [ratesBp] plus the default rate and [also] (a product's own rate that
  /// is no longer in the list), ascending — what a rate picker offers.
  List<int> choices({int? also}) {
    final all = <int>{...ratesBp, defaultRateBp, ?also}.toList()..sort();
    return all;
  }

  TaxConfig copyWith({
    bool? enabled,
    bool? pricesIncludeTax,
    int? defaultRateBp,
    List<int>? ratesBp,
  }) =>
      TaxConfig(
        enabled: enabled ?? this.enabled,
        pricesIncludeTax: pricesIncludeTax ?? this.pricesIncludeTax,
        defaultRateBp: defaultRateBp ?? this.defaultRateBp,
        ratesBp: ratesBp ?? this.ratesBp,
      );

  @override
  bool operator ==(Object other) =>
      other is TaxConfig &&
      other.enabled == enabled &&
      other.pricesIncludeTax == pricesIncludeTax &&
      other.defaultRateBp == defaultRateBp &&
      _sameList(other.ratesBp, ratesBp);

  @override
  int get hashCode => Object.hash(
        enabled,
        pricesIncludeTax,
        defaultRateBp,
        Object.hashAll(ratesBp),
      );
}

bool _sameList(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool isValidTaxRate(int rateBp) => rateBp >= 0 && rateBp <= maxTaxRateBp;

/// "0,100,1000,2000" → the valid rates in it, ascending, each once.
List<int> parseTaxRates(String stored) {
  final rates = <int>{};
  for (final part in stored.split(',')) {
    final rate = int.tryParse(part.trim());
    if (rate != null && isValidTaxRate(rate)) rates.add(rate);
  }
  return rates.toList()..sort();
}

/// The lines of one rate.
class TaxGroup {
  const TaxGroup({
    required this.rateBp,
    required this.baseMinor,
    required this.taxMinor,
  });

  final int rateBp;

  /// The amount the tax is worked out on ("matrah"), after the discount.
  final int baseMinor;
  final int taxMinor;

  /// Base + tax: what the customer pays for this group.
  int get grossMinor => baseMinor + taxMinor;

  @override
  bool operator ==(Object other) =>
      other is TaxGroup &&
      other.rateBp == rateBp &&
      other.baseMinor == baseMinor &&
      other.taxMinor == taxMinor;

  @override
  int get hashCode => Object.hash(rateBp, baseMinor, taxMinor);

  @override
  String toString() => 'TaxGroup($rateBp: $baseMinor + $taxMinor)';
}

/// The tax of one invoice: its groups, ascending by rate. What the invoice
/// stores (a snapshot, like every other number of it) and every paper
/// prints.
class TaxBreakdown {
  const TaxBreakdown({required this.mode, required this.groups});

  final TaxMode mode;
  final List<TaxGroup> groups;

  int get baseMinor => groups.fold(0, (sum, g) => sum + g.baseMinor);
  int get taxMinor => groups.fold(0, (sum, g) => sum + g.taxMinor);

  /// What the customer pays: base + tax over the groups.
  int get grossMinor => baseMinor + taxMinor;

  /// `[[rate, base, tax], …]` — the `invoices.tax_breakdown` column.
  String encode() => jsonEncode([
        for (final g in groups) [g.rateBp, g.baseMinor, g.taxMinor],
      ]);

  /// Null for a missing or unreadable column: the invoice then prints
  /// without a breakdown instead of not printing at all.
  static TaxBreakdown? decode(TaxMode? mode, String? stored) {
    if (mode == null || stored == null || stored.isEmpty) return null;
    try {
      final rows = jsonDecode(stored) as List<Object?>;
      return TaxBreakdown(
        mode: mode,
        groups: [
          for (final row in rows.cast<List<Object?>>())
            TaxGroup(
              rateBp: row[0]! as int,
              baseMinor: row[1]! as int,
              taxMinor: row[2]! as int,
            ),
        ],
      );
    } on Object {
      return null;
    }
  }

  @override
  bool operator ==(Object other) {
    if (other is! TaxBreakdown || other.mode != mode) return false;
    if (other.groups.length != groups.length) return false;
    for (var i = 0; i < groups.length; i++) {
      if (other.groups[i] != groups[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(mode, Object.hashAll(groups));
}

final BigInt _bpOne = BigInt.from(10000);

/// The tax of an invoice whose lines — each (rate, line total) — add up to
/// [subtotalMinor] and carry an invoice discount of [discountMinor]. See the
/// library comment for the rule. The groups come out ascending by rate; a
/// group whose lines add up to nothing is left out.
///
/// With [TaxMode.included], `grossMinor` is exactly
/// subtotal − discount; with [TaxMode.excluded], `baseMinor` is.
TaxBreakdown computeTax({
  required TaxMode mode,
  required Iterable<(int rateBp, int lineTotalMinor)> lines,
  required int subtotalMinor,
  required int discountMinor,
}) {
  final byRate = <int, int>{};
  for (final (rate, total) in lines) {
    byRate[rate] = (byRate[rate] ?? 0) + total;
  }
  final rates = byRate.keys.toList()..sort();

  final groups = <TaxGroup>[];
  var seen = 0; // line totals of the groups so far
  var given = 0; // discount handed to the groups so far
  for (final rate in rates) {
    final sum = byRate[rate]!;
    seen += sum;
    // The discount up to and including this group, rounded once on the
    // running total: the last group takes exactly what is left.
    final upTo = subtotalMinor <= 0
        ? 0
        : divRoundHalfUp(
            BigInt.from(discountMinor) * BigInt.from(seen),
            BigInt.from(subtotalMinor),
          );
    final amount = sum - (upTo - given);
    given = upTo;
    if (sum == 0) continue;

    final r = BigInt.from(rate);
    switch (mode) {
      case TaxMode.included:
        final base = divRoundHalfUp(BigInt.from(amount) * _bpOne, _bpOne + r);
        groups.add(TaxGroup(
          rateBp: rate,
          baseMinor: base,
          taxMinor: amount - base,
        ));
      case TaxMode.excluded:
        groups.add(TaxGroup(
          rateBp: rate,
          baseMinor: amount,
          taxMinor: divRoundHalfUp(BigInt.from(amount) * r, _bpOne),
        ));
    }
  }
  return TaxBreakdown(mode: mode, groups: groups);
}

/// The part of an amount [partMinor] — a refund, or an invoice total in
/// another currency — that is tax, for an invoice whose total [totalMinor]
/// holds [taxMinor] of it: the same proportion, rounded once.
int taxShareMinor({
  required int partMinor,
  required int taxMinor,
  required int totalMinor,
}) {
  if (totalMinor <= 0 || taxMinor <= 0 || partMinor <= 0) return 0;
  return divRoundHalfUp(
    BigInt.from(partMinor) * BigInt.from(taxMinor),
    BigInt.from(totalMinor),
  );
}
