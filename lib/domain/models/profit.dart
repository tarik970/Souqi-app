/// COST & PROFIT (app 1.2.0). Pure math — no Flutter, no database — so every
/// rule here is unit-tested directly (test/domain/profit_math_test.dart).
///
/// THE RULE
///
///     profit = net sales − cost of goods sold
///
/// - NET SALES of a line: its total (the price the seller gave it, so a
///   lowered price is already in it), less its pro-rata share of the invoice
///   discount, WITHOUT the tax when the tax display is on — in the BASE
///   currency at the sale's own rate. Stored on the line when the sale is
///   saved (`invoice_items.net_base_minor`); the lines of an invoice add up
///   to exactly `total_base_minor − tax_base_minor`.
/// - COST of a line: the product's (or the package's, or the card batch's)
///   cost × the quantity, at the cost currency's rate that day, in the base
///   currency (`invoice_items.cost_base_minor`). A product without a cost
///   has NONE: the line is "cost unknown", it is left out of the profit, and
///   the COVERAGE says how much of the sales the profit speaks for.
/// - A RETURN takes back its share of both, cumulatively — the returns of a
///   line add up to exactly the line — on the day of the return. A voided
///   invoice counts nowhere.
///
/// ONE ROUNDING PER FIGURE: every stored figure is an exact BigInt fraction
/// rounded half-up once (`divRoundHalfUp`), and a part of a whole is always
/// "the running total rounded, minus what was handed out before" — so parts
/// add up to their whole to the last minor unit. Sums of stored figures are
/// plain integer sums.
library;

import '../../core/money/exchange.dart';
import '../../core/money/rounding.dart';
import 'tax.dart';

/// What "one unit" of a cost snapshot is (`invoice_items.cost_basis`).
enum CostBasis {
  /// The unit the line was sold by: the product's own unit, or the package
  /// of a package line that has a cost of its own.
  unit('UNIT'),

  /// The product's BASE unit, for a line sold by a package that has no cost
  /// of its own: the cost is counted on the line's base quantity.
  base('BASE'),

  /// Prepaid cards: the sum of the batch costs of the cards handed out.
  codes('CODES');

  const CostBasis(this.db);

  final String db;

  static CostBasis? fromDb(String? value) {
    for (final basis in values) {
      if (basis.db == value) return basis;
    }
    return null;
  }
}

/// The cost of one line as it was when the sale was saved.
class CostSnapshot {
  const CostSnapshot({
    this.unitMinor,
    required this.currencyCode,
    required this.rate,
    required this.basis,
    required this.baseMinor,
  });

  /// The cost of one unit ([basis] says of what), in minor units of
  /// [currencyCode]. Null for [CostBasis.codes].
  final int? unitMinor;
  final String currencyCode;

  /// [currencyCode]'s rate to the base currency at the sale.
  final RateFraction rate;
  final CostBasis basis;

  /// THE LINE'S COST in the base currency.
  final int baseMinor;

  /// The `invoice_items` columns.
  Map<String, Object?> toRow() => {
        'cost_unit_minor': unitMinor,
        'cost_currency_code': currencyCode,
        'cost_rate_num': rate.numerator,
        'cost_rate_den': rate.denominator,
        'cost_basis': basis.db,
        'cost_base_minor': baseMinor,
      };

  /// Null when the row has no cost (cost unknown, or a line from before
  /// version 12).
  static CostSnapshot? fromRow(Map<String, Object?> row) {
    final base = row['cost_base_minor'] as int?;
    final basis = CostBasis.fromDb(row['cost_basis'] as String?);
    final currency = row['cost_currency_code'] as String?;
    final num = row['cost_rate_num'] as int?;
    final den = row['cost_rate_den'] as int?;
    if (base == null || basis == null || currency == null) return null;
    return CostSnapshot(
      unitMinor: row['cost_unit_minor'] as int?,
      currencyCode: currency,
      rate: num == null || den == null
          ? RateFraction.one
          : RateFraction(num, den),
      basis: basis,
      baseMinor: base,
    );
  }
}

/// What the catalog knows about the cost of ONE product.
class ProductCost {
  const ProductCost({
    this.costMinor,
    this.currencyCode,
    this.packageCosts = const {},
    this.averageE6,
  });

  /// THE AVERAGE COST of one base unit (app 2.0.1), in MILLIONTHS of a minor
  /// unit of [currencyCode]: what the shop paid for what it has. It stands
  /// in for the product's own cost and for its packages' — a carton costs
  /// what its pieces do. Null = this product has none.
  final int? averageE6;

  /// Out of the average: the cost of one base unit as a screen and a line
  /// show it, rounded — the cost of a whole line is worked out from
  /// [averageE6] itself.
  factory ProductCost.average(int averageE6, String currencyCode) =>
      ProductCost(
        costMinor: divRoundHalfUp(
          BigInt.from(averageE6),
          BigInt.from(averageScale),
        ),
        currencyCode: currencyCode,
        averageE6: averageE6,
      );

  /// What [averageE6] is a fraction of, and how many more decimals than its
  /// currency it has.
  static const int averageScale = 1000000;
  static const int averageDecimals = 6;

  /// "Cost unknown".
  static const ProductCost unknown = ProductCost();

  /// The cost of one BASE unit, in minor units of [currencyCode]; null =
  /// unknown.
  final int? costMinor;

  /// The product's cost currency — of [costMinor] and of every package cost.
  final String? currencyCode;

  /// package id → the cost of one package (only the packages that have a
  /// cost of their own).
  final Map<int, int> packageCosts;

  bool get isKnown => costMinor != null && currencyCode != null;

  /// The cost to count for a line: of one [packageId] when that package has
  /// its own cost, else of one base unit. Null = unknown.
  ({int unitMinor, CostBasis basis})? costFor({int? packageId}) {
    if (currencyCode == null) return null;
    final own = packageId == null ? null : packageCosts[packageId];
    if (own != null) return (unitMinor: own, basis: CostBasis.unit);
    final base = costMinor;
    if (base == null) return null;
    return (
      unitMinor: base,
      basis: packageId == null ? CostBasis.unit : CostBasis.base,
    );
  }
}

/// A line's cost in the BASE currency: `cost × quantity × rate`, one
/// rounding. [qtyThousandths] is the quantity the cost is counted on — the
/// line's own, or its base quantity for [CostBasis.base].
int lineCostBaseMinor({
  required int costUnitMinor,
  required int qtyThousandths,
  required int costDecimals,
  required RateFraction costRate,
  required int baseDecimals,
}) =>
    convertLineTotalMinor(
      unitPriceMinor: costUnitMinor,
      qtyThousandths: qtyThousandths,
      fromDecimals: costDecimals,
      fromRate: costRate,
      toDecimals: baseDecimals,
      toRate: RateFraction.one,
    );

/// The cost snapshot of a line sold from the catalog, or null when the cost
/// is unknown. [qtyThousandths] / [baseQtyThousandths] are the line's (the
/// second only for a package line).
CostSnapshot? snapshotCost({
  required ProductCost cost,
  int? packageId,
  required int qtyThousandths,
  int? baseQtyThousandths,
  required int costDecimals,
  required RateFraction costRate,
  required int baseDecimals,
}) {
  final picked = cost.costFor(packageId: packageId);
  if (picked == null) return null;
  final qty = picked.basis == CostBasis.base
      ? (baseQtyThousandths ?? qtyThousandths)
      : qtyThousandths;
  // (An average is kept to a millionth, so that cheap pieces do not lose
  // their cents: the whole line is rounded, not its one piece.)
  final average = cost.averageE6;
  return CostSnapshot(
    unitMinor: picked.unitMinor,
    currencyCode: cost.currencyCode!,
    rate: costRate,
    basis: picked.basis,
    baseMinor: lineCostBaseMinor(
      costUnitMinor: average ?? picked.unitMinor,
      qtyThousandths: qty,
      costDecimals: average == null
          ? costDecimals
          : costDecimals + ProductCost.averageDecimals,
      costRate: costRate,
      baseDecimals: baseDecimals,
    ),
  );
}

/// THE NET REVENUE OF EACH LINE of an invoice, in the base currency — what
/// `invoice_items.net_base_minor` stores.
///
/// The whole is [netBaseMinor] = `total_base_minor − tax_base_minor`: the
/// invoice total after the discount, without the tax, at the sale's rate.
/// Each line gets its share of it in proportion to its EXACT net worth:
///
/// - no tax, or prices that EXCLUDE the tax: its line total (the invoice
///   discount is pro rata, so the proportion of the line totals is the
///   proportion of the discounted ones);
/// - prices that INCLUDE the tax: its line total ÷ (1 + its rate) — two
///   lines of the same total at 20 % and at 0 % do not earn the same.
///
/// Cumulative: the share up to and including a line is rounded once, and the
/// line gets that minus what the lines before it got — so the shares add up
/// to [netBaseMinor] exactly, whatever the rounding.
///
/// [lines] are (line total in the invoice currency, tax rate in basis points
/// — ignored unless [taxMode] is [TaxMode.included]).
List<int> allocateNetBase({
  required List<(int lineTotalMinor, int taxRateBp)> lines,
  required int netBaseMinor,
  TaxMode? taxMode,
}) {
  if (lines.isEmpty) return const [];
  final included = taxMode == TaxMode.included;
  // Integer weights with a common denominator: a line at rate r is worth
  // total / (10000 + r), i.e. total × the product of the OTHER rates'
  // (10000 + r).
  final rates = <int>{
    if (included)
      for (final line in lines) line.$2,
  };
  BigInt weight((int, int) line) {
    var value = BigInt.from(line.$1 < 0 ? 0 : line.$1);
    if (!included) return value;
    for (final rate in rates) {
      if (rate != line.$2) value *= BigInt.from(10000 + rate);
    }
    return value;
  }

  final weights = [for (final line in lines) weight(line)];
  final whole = weights.fold(BigInt.zero, (sum, w) => sum + w);
  final net = BigInt.from(netBaseMinor);
  if (whole == BigInt.zero) {
    // Nothing to share by (every line is free): the invoice's net — zero in
    // every real case — sits on the first line, so the sum still holds.
    return [netBaseMinor, ...List.filled(lines.length - 1, 0)];
  }
  final shares = <int>[];
  var running = BigInt.zero;
  var given = 0;
  for (final w in weights) {
    running += w;
    final upTo = divRoundHalfUp(net * running, whole);
    shares.add(upTo - given);
    given = upTo;
  }
  return shares;
}

/// The part of a line's stored figure ([totalMinor]: its cost or its net
/// revenue) that a RETURN of [returning] takes back when [returnedBefore] of
/// the [soldQty] sold were returned earlier — all in thousandths. The
/// difference of two running totals, each rounded once: the returns of a
/// line add up to exactly [totalMinor] however it comes back in parts.
int returnedShareMinor({
  required int totalMinor,
  required int soldQty,
  required int returnedBefore,
  required int returning,
}) {
  if (soldQty <= 0) return 0;
  int upTo(int qty) {
    if (qty <= 0) return 0;
    if (qty >= soldQty) return totalMinor;
    return divRoundHalfUp(
      BigInt.from(totalMinor) * BigInt.from(qty),
      BigInt.from(soldQty),
    );
  }

  return upTo(returnedBefore + returning) - upTo(returnedBefore);
}

/// Whether a unit PRICE is below a unit COST, compared exactly across two
/// currencies (no rounding: the two are cross-multiplied). Both are for the
/// same unit. With prices that include the tax, the price is compared
/// without it — the shop does not keep the tax.
bool isBelowCost({
  required int priceMinor,
  required int priceDecimals,
  required RateFraction priceRate,
  required int costMinor,
  required int costDecimals,
  required RateFraction costRate,
  int includedTaxRateBp = 0,
}) {
  BigInt pow10(int exp) => BigInt.from(10).pow(exp);
  // price × priceRate / 10^priceDec × 10000 / (10000 + r)
  //   <  cost × costRate / 10^costDec
  final left = BigInt.from(priceMinor) *
      BigInt.from(priceRate.numerator) *
      BigInt.from(10000) *
      BigInt.from(costRate.denominator) *
      pow10(costDecimals);
  final right = BigInt.from(costMinor) *
      BigInt.from(costRate.numerator) *
      BigInt.from(10000 + includedTaxRateBp) *
      BigInt.from(priceRate.denominator) *
      pow10(priceDecimals);
  return left < right;
}

/// A ratio in basis points, rounded half-up; null when there is nothing to
/// divide by. Negative ratios round away from zero the same way.
int? ratioBp(int part, int whole) {
  if (whole <= 0) return null;
  final negative = part < 0;
  final value = divRoundHalfUp(
    BigInt.from(part.abs()) * BigInt.from(10000),
    BigInt.from(whole),
  );
  return negative ? -value : value;
}

/// THE PROFIT FIGURES of a period, a product, a customer or one invoice —
/// all in the BASE currency, all net of returns.
class ProfitFigures {
  const ProfitFigures({
    this.netSalesBaseMinor = 0,
    this.coveredNetBaseMinor = 0,
    this.cogsBaseMinor = 0,
    this.includesArchived = false,
    this.archivedLeftOut = false,
  });

  /// Part of it comes from ARCHIVED days: invoices that were exported to an
  /// archive file and removed, of which the database keeps the sums per day.
  /// The screens mark such a figure "archived". Not part of equality.
  final bool includesArchived;

  /// ONE DEVICE'S figures (app 1.4.1) of a period that has archived days:
  /// what is kept of an archived day is one sum for the whole shop, so
  /// those days are NOT in these figures. Not part of equality.
  final bool archivedLeftOut;

  static const ProfitFigures zero = ProfitFigures();

  /// Net sales of EVERYTHING: after discounts and returns, without the tax
  /// — lines with a cost and lines without.
  final int netSalesBaseMinor;

  /// The part of [netSalesBaseMinor] whose cost is known.
  final int coveredNetBaseMinor;

  /// Cost of goods sold, of that part.
  final int cogsBaseMinor;

  /// GROSS PROFIT — of the covered part only.
  int get grossProfitBaseMinor => coveredNetBaseMinor - cogsBaseMinor;

  /// Profit ÷ covered net sales, in basis points; null without covered
  /// sales.
  int? get marginBp => ratioBp(grossProfitBaseMinor, coveredNetBaseMinor);

  /// "Profit covers 87 % of sales": covered ÷ all net sales, in basis
  /// points (0…10000); null for a period without sales.
  int? get coverageBp {
    final ratio = ratioBp(coveredNetBaseMinor, netSalesBaseMinor);
    if (ratio == null) return null;
    return ratio < 0 ? 0 : (ratio > 10000 ? 10000 : ratio);
  }

  /// Every sale of it has a cost.
  ///
  /// Told at the precision of the coverage (a hundredth of a percent): the
  /// net sales come from the invoice totals and the covered part from the
  /// lines, and the two can differ by a minor unit of rounding per return.
  bool get isFullyCovered {
    final coverage = coverageBp;
    return coverage == null || coverage == 10000;
  }

  /// Nothing of it has a cost: there is no profit to show.
  bool get hasCost => coveredNetBaseMinor != 0 || cogsBaseMinor != 0;

  ProfitFigures operator +(ProfitFigures other) => ProfitFigures(
        netSalesBaseMinor: netSalesBaseMinor + other.netSalesBaseMinor,
        coveredNetBaseMinor: coveredNetBaseMinor + other.coveredNetBaseMinor,
        cogsBaseMinor: cogsBaseMinor + other.cogsBaseMinor,
        includesArchived: includesArchived || other.includesArchived,
        archivedLeftOut: archivedLeftOut || other.archivedLeftOut,
      );

  /// NET PROFIT: this gross profit less [expensesBaseMinor], the expenses
  /// of the same period.
  int netProfitBaseMinor(int expensesBaseMinor) =>
      grossProfitBaseMinor - expensesBaseMinor;

  @override
  bool operator ==(Object other) =>
      other is ProfitFigures &&
      other.netSalesBaseMinor == netSalesBaseMinor &&
      other.coveredNetBaseMinor == coveredNetBaseMinor &&
      other.cogsBaseMinor == cogsBaseMinor;

  @override
  int get hashCode =>
      Object.hash(netSalesBaseMinor, coveredNetBaseMinor, cogsBaseMinor);

  @override
  String toString() => 'ProfitFigures(net: $netSalesBaseMinor, '
      'covered: $coveredNetBaseMinor, cogs: $cogsBaseMinor)';
}
