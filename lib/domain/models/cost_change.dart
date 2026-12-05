/// Bulk COST change (app 1.2.0): raise or lower many saved costs by one
/// percentage — the supplier's new price list — with the record that undoes
/// it. The twin of the bulk price change (price_change.dart), whose math,
/// rounding steps and scopes it reuses: a cost is an INTEGER amount in minor
/// units of the product's COST currency, the percentage is in basis points.
library;

import 'price_change.dart';

export 'price_change.dart'
    show
        PriceChangeLine,
        PriceChangeScope,
        PriceRounding,
        PriceUndoResult,
        bulkNewPrice,
        formatBasisPoints,
        minPercentBasisPoints,
        parsePercentBasisPoints;

/// What the preview shows before anything is written.
///
/// Its lines are [PriceChangeLine]s read as costs: `currencyCode` is the
/// product's COST currency, `oldPriceMinor` / `newPriceMinor` the cost
/// before and after, `packageId` 0 for the product's own cost and the
/// package otherwise (only a package that has a cost of its own: one costed
/// as base × factor follows its product).
class CostChangePlan {
  const CostChangePlan({
    required this.basisPoints,
    required this.rounding,
    required this.scope,
    this.scopeCurrency,
    required this.lines,
    this.withoutCost = 0,
  });

  final int basisPoints;
  final PriceRounding rounding;
  final PriceChangeScope scope;

  /// For [PriceChangeScope.currency]: the COST currency.
  final String? scopeCurrency;

  /// Every cost in scope, changing or not, by product name.
  final List<PriceChangeLine> lines;

  /// Products in scope that have NO cost — neither their own nor one on a
  /// package: there is nothing to scale, they are left as they are. Counted
  /// so the screen can say so.
  final int withoutCost;

  List<PriceChangeLine> get changing => [
        for (final line in lines)
          if (line.changes) line,
      ];
}

/// The last bulk cost change, as kept for "undo".
class CostChangeRecord {
  const CostChangeRecord({
    required this.id,
    required this.createdAt,
    required this.basisPoints,
    required this.rounding,
    required this.scope,
    this.scopeCurrency,
    required this.costCount,
  });

  final int id;
  final DateTime createdAt;
  final int basisPoints;
  final PriceRounding rounding;
  final PriceChangeScope scope;
  final String? scopeCurrency;

  /// How many costs it changed (products' own and packages').
  final int costCount;
}
