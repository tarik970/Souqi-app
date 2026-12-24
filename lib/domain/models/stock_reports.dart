/// THE REPORTS OF STOCK AND PURCHASES (app 2.0.6,
/// docs/inventory-design.md §19.1). Plain Dart — no Flutter, no database.
library;

import 'debt.dart' show AgingBucket;
import 'supplier.dart';

/// A product that is there and is not sold.
class SlowLine {
  const SlowLine({
    required this.productId,
    required this.name,
    this.unitAr,
    this.unitEn,
    required this.qtyThousandths,
    this.valueBaseMinor,
    this.lastSaleAt,
    this.since,
  });

  final int productId;
  final String name;
  final String? unitAr;
  final String? unitEn;
  final int qtyThousandths;
  final int? valueBaseMinor;

  /// Null = never sold as far as this device knows.
  final DateTime? lastSaleAt;

  /// Never sold: how long it has been there.
  final DateTime? since;
}

/// How the purchases of a period are added up.
enum PurchaseGrouping { supplier, product, month }

/// One line of that report.
class PurchaseSumLine {
  const PurchaseSumLine({
    this.id,
    required this.name,
    this.month,
    required this.purchases,
    this.qtyThousandths,
    this.unitAr,
    this.unitEn,
    required this.boughtBaseMinor,
    required this.returnedBaseMinor,
    this.pricesMissing = 0,
  });

  /// The supplier or the product; null = a month, or a product that was
  /// deleted.
  final int? id;
  final String name;
  final DateTime? month;

  /// How many purchases it is made of.
  final int purchases;

  /// Of a product: what came less what went back, in base units.
  final int? qtyThousandths;
  final String? unitAr;
  final String? unitEn;
  final int boughtBaseMinor;
  final int returnedBaseMinor;

  /// Purchases (or lines) whose price is still missing: not in the amount.
  final int pricesMissing;

  int get netBaseMinor => boughtBaseMinor - returnedBaseMinor;
}

/// WHAT A PRODUCT COST EACH TIME IT WAS BOUGHT.
class PricePoint {
  const PricePoint({
    required this.purchaseId,
    required this.at,
    required this.supplierName,
    required this.currencyCode,
    required this.qtyThousandths,
    this.unitName,
    this.unitPriceMinor,
    this.packageFactorThousandths,
    this.costE6,
    this.changeBp,
  });

  final int purchaseId;
  final DateTime at;
  final String supplierName;
  final String currencyCode;
  final int qtyThousandths;

  /// Of what was bought (a carton, a piece), and its price; null = missing.
  final String? unitName;
  final int? unitPriceMinor;
  final int? packageFactorThousandths;

  /// What one BASE unit cost with its share of discount, transport and tax,
  /// in millionths of a minor unit of [currencyCode].
  final int? costE6;

  /// Against the purchase before it in the same currency, in hundredths of
  /// a per cent; null = nothing to compare with.
  final int? changeBp;
}

/// WHAT WE OWE one supplier in one currency, by how old it is.
class OwedByAge {
  const OwedByAge({
    required this.supplier,
    required this.currencyCode,
    required this.byAge,
    this.overdueMinor = 0,
  });

  final Supplier supplier;
  final String currencyCode;

  /// One amount per [AgingBucket].
  final List<int> byAge;

  /// Of it: past the day it is due.
  final int overdueMinor;

  int get totalMinor => byAge.fold(0, (sum, amount) => sum + amount);
}

/// One product on a past day.
class PastStockLine {
  const PastStockLine({
    required this.productId,
    required this.name,
    this.unitAr,
    this.unitEn,
    required this.qtyThousandths,
    this.valueBaseMinor,
  });

  final int productId;
  final String name;
  final String? unitAr;
  final String? unitEn;
  final int qtyThousandths;
  final int? valueBaseMinor;
}

/// STOCK ON A PAST DAY.
class PastStock {
  const PastStock({
    this.lines = const [],
    this.belowZero = const [],
    this.unknownCost = 0,
    this.before = false,
    this.archivedUntil,
  });

  final List<PastStockLine> lines;

  /// Listed apart and never subtracted.
  final List<PastStockLine> belowZero;

  /// Of [lines]: without a cost, in no total.
  final int unknownCost;

  /// Nothing was counted yet on that day.
  final bool before;

  /// The day lies in a year whose sales were archived: what there was cannot
  /// be told before this moment.
  final DateTime? archivedUntil;

  int get valueBaseMinor =>
      lines.fold(0, (sum, line) => sum + (line.valueBaseMinor ?? 0));
}
