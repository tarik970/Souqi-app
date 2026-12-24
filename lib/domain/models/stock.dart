/// STOCK (app 2.0.0, docs/inventory-design.md). Plain Dart — no Flutter, no
/// database.
library;

import '../../core/money/exchange.dart';
import '../../core/money/rounding.dart';
import 'product.dart';

/// What a stock movement is (`stock_movements.type`). The database checks
/// type and sign itself (`MigrationV15`, `trg_stock_movement_check`).
enum StockMovementType {
  /// The first count of a product at a location.
  opening('OPENING'),
  sale('SALE'),
  saleVoid('SALE_VOID'),
  customerReturn('RETURN'),
  purchase('PURCHASE'),
  purchaseVoid('PURCHASE_VOID'),
  purchaseReturn('PURCHASE_RETURN'),
  transferOut('TRANSFER_OUT'),
  transferIn('TRANSFER_IN'),
  count('COUNT'),

  /// The main device's correction to a count (design §6.2).
  countFix('COUNT_FIX'),
  writeOff('WRITE_OFF'),
  merge('MERGE'),

  /// The cost was set by hand; moves nothing.
  cost('COST'),

  /// Cancels a write-off.
  reversal('REVERSAL');

  const StockMovementType(this.db);

  final String db;

  static StockMovementType? fromDb(Object? value) {
    for (final type in values) {
      if (type.db == value) return type;
    }
    return null;
  }

  bool get isCount => this == opening || this == count;
}

/// Why goods were written off.
enum WriteOffReason {
  damaged('DAMAGED'),
  expired('EXPIRED'),
  ownUse('OWN_USE'),
  theft('THEFT'),
  other('OTHER'),

  /// Lost on the way between two places (app 2.0.2): what a transfer sent
  /// and nobody received, written off at "on the way".
  lost('LOST');

  /// What a person chooses on the write-off form ([lost] is the transfer's).
  static const List<WriteOffReason> chosen = [
    damaged,
    expired,
    ownUse,
    theft,
    other,
  ];

  const WriteOffReason(this.db);

  final String db;

  static WriteOffReason? fromDb(Object? value) {
    for (final reason in values) {
      if (reason.db == value) return reason;
    }
    return null;
  }
}

/// What the sale screen does about selling more than there is
/// (`stock_locations.below_zero`).
enum BelowZero {
  warn('WARN'),
  forbid('FORBID'),
  off('OFF');

  const BelowZero(this.db);

  final String db;

  static BelowZero fromDb(Object? value) {
    for (final mode in values) {
      if (mode.db == value) return mode;
    }
    return BelowZero.warn;
  }
}

/// A place goods are kept at.
class StockLocation {
  const StockLocation({
    required this.id,
    required this.name,
    required this.kind,
    this.belowZero = BelowZero.warn,
    this.isActive = true,
    this.needsReceipt = true,
    this.sortOrder = 0,
  });

  static const String shop = 'SHOP';
  static const String warehouse = 'WAREHOUSE';
  static const String van = 'VAN';
  static const String transit = 'TRANSIT';

  final int id;

  /// '' = the shop itself (and "on the way"): shown in the app's language.
  final String name;
  final String kind;
  final BelowZero belowZero;
  final bool isActive;

  /// Goods sent here wait "on the way" until somebody here says what came
  /// (app 2.0.2, design §10, Q18). Off = one step, nothing on the way — for
  /// one person who carries the box across the yard.
  final bool needsReceipt;
  final int sortOrder;

  bool get isShop => kind == shop;
  bool get isTransit => kind == transit;

  factory StockLocation.fromMap(Map<String, Object?> map) => StockLocation(
        id: map['id']! as int,
        name: (map['name'] as String?) ?? '',
        kind: (map['kind'] as String?) ?? shop,
        belowZero: BelowZero.fromDb(map['below_zero']),
        isActive: map['is_active'] != 0,
        needsReceipt: map['needs_receipt'] != 0,
        sortOrder: (map['sort_order'] as int?) ?? 0,
      );
}

/// What this device knows about the stock of ONE product at one location.
class StockOnHand {
  const StockOnHand({
    required this.productId,
    this.qtyThousandths = 0,
    this.countedAt,
    this.lastSaleAt,
    this.minThousandths,
    this.fillToThousandths,
  });

  final int productId;
  final int qtyThousandths;

  /// When it was last counted since inventory was switched on; null = NOT
  /// COUNTED YET: the number is shown as "–", never warned about, never a
  /// reason to refuse a sale (design §4.2).
  final DateTime? countedAt;
  final DateTime? lastSaleAt;
  final int? minThousandths;
  final int? fillToThousandths;

  bool get isCounted => countedAt != null;

  bool get isBelowZero => isCounted && qtyThousandths < 0;

  /// At or under its minimum (a product without one is low when
  /// none is left).
  bool get isLow => isCounted && qtyThousandths <= (minThousandths ?? 0);
}

/// Which products the stock list shows.
enum StockFilter { all, low, belowZero, notCounted }

/// One product of the stock list.
class StockItem {
  const StockItem({required this.product, required this.stock});

  final Product product;
  final StockOnHand stock;
}

/// How far the shop is with counting, and what to look at.
class StockProgress {
  const StockProgress({
    this.products = 0,
    this.counted = 0,
    this.low = 0,
    this.belowZero = 0,
  });

  /// Products on sale whose stock is kept.
  final int products;
  final int counted;
  final int low;
  final int belowZero;
}

/// One product of the stock value report.
class StockValueLine {
  const StockValueLine({
    required this.productId,
    required this.name,
    required this.qtyThousandths,
    this.unitAr,
    this.unitEn,
    this.valueBaseMinor,
  });

  final int productId;
  final String name;
  final String? unitAr;
  final String? unitEn;
  final int qtyThousandths;

  /// Null = the cost is not known.
  final int? valueBaseMinor;
}

/// What the goods on the shelves are worth.
class StockValueReport {
  const StockValueReport({
    this.lines = const [],
    this.belowZero = const [],
    this.unknownCost = 0,
  });

  /// More than none, the most valuable first.
  final List<StockValueLine> lines;

  /// Fewer than none: a mistake to look at. Not subtracted.
  final List<StockValueLine> belowZero;

  /// Of [lines]: how many have no cost (and are in no total).
  final int unknownCost;

  int get totalBaseMinor =>
      lines.fold(0, (sum, line) => sum + (line.valueBaseMinor ?? 0));
}

/// WHERE THE VALUE OF THE GOODS CAME FROM (app 2.0.1, design §7.5), of the
/// counted products of a place, in the base currency: what was there, what
/// was bought, what the sales took, what was lost — and what the shelves are
/// worth now. What is left over is the COST DIFFERENCES: goods that had been
/// sold at the cost known then, before a later purchase changed it. Shown,
/// and no part of the profit.
class StockCostCheck {
  const StockCostCheck({
    this.openingBaseMinor = 0,
    this.purchasesBaseMinor = 0,
    this.salesBaseMinor = 0,
    this.lossesBaseMinor = 0,
    this.otherBaseMinor = 0,
    this.nowBaseMinor = 0,
  });

  /// First counts.
  final int openingBaseMinor;

  /// Purchases, less what was voided or sent back.
  final int purchasesBaseMinor;

  /// The cost of what was sold, less what came back.
  final int salesBaseMinor;

  /// Written off, and missing when it was counted; negative = more was found
  /// than was missing.
  final int lossesBaseMinor;

  /// Products that were merged, goods moved between places.
  final int otherBaseMinor;

  /// What the goods are worth now — those below zero with their minus.
  final int nowBaseMinor;

  int get expectedBaseMinor =>
      openingBaseMinor +
      purchasesBaseMinor -
      salesBaseMinor -
      lossesBaseMinor +
      otherBaseMinor;

  int get differenceBaseMinor => nowBaseMinor - expectedBaseMinor;
}

/// One line of a product's history.
class StockMovement {
  const StockMovement({
    required this.id,
    required this.type,
    required this.movedAt,
    required this.qtyThousandths,
    this.locationId,
    this.baseUnitName,
    this.countedThousandths,
    this.valueBaseMinor,
    this.reason,
    this.note,
    this.docNo,
    this.invoiceId,
    this.returnId,
    this.reversed = false,
    this.undoesCount = false,
    this.userName,
    this.runningThousandths,
  });

  final int id;

  /// Null = a type this version does not know.
  final StockMovementType? type;
  final DateTime movedAt;
  final int qtyThousandths;
  final int? locationId;
  final String? baseUnitName;
  final int? countedThousandths;
  final int? valueBaseMinor;
  final WriteOffReason? reason;
  final String? note;

  /// The number of the paper, as it is read ("B-12").
  final String? docNo;
  final int? invoiceId;
  final int? returnId;

  /// A write-off that was cancelled.
  final bool reversed;

  /// A REVERSAL of a count — the undo of an import (app 2.0.6) —, not of a
  /// write-off.
  final bool undoesCount;
  final String? userName;

  /// The stock after this movement; null in a year whose sales were archived.
  final int? runningThousandths;
}

/// What goods are worth: [qtyThousandths] (signed) at [unitCostE6] — the
/// cost of one base unit in MILLIONTHS of a minor unit of the cost currency
/// — in minor units of the base currency. One rounding, for the whole
/// quantity.
int stockValueBaseMinor({
  required int qtyThousandths,
  required int unitCostE6,
  required int costDecimals,
  required RateFraction costRate,
  required int baseDecimals,
}) =>
    divRoundHalfUp(
      BigInt.from(qtyThousandths) *
          BigInt.from(unitCostE6) *
          BigInt.from(costRate.numerator) *
          BigInt.from(10).pow(baseDecimals),
      BigInt.from(1000) *
          BigInt.from(1000000) *
          BigInt.from(costRate.denominator) *
          BigInt.from(10).pow(costDecimals),
    );

/// One step of a product's average cost (design §7.1).
class CostEvent {
  const CostEvent({
    required this.type,
    this.qtyThousandths = 0,
    this.unitCostE6,
    this.currencyCode,
    this.purchaseLine,
  });

  final StockMovementType type;
  final int qtyThousandths;
  final int? unitCostE6;
  final String? currencyCode;

  /// The purchase line it is about: what a void or a return to the supplier
  /// takes back belongs to it.
  final int? purchaseLine;
}

/// A product's average cost.
typedef AverageCost = ({int? averageE6, String? currencyCode});

/// THE AVERAGE COST, worked out from all movements of a product in their one
/// fixed order (`moved_at`, then the row's id) — the same on every device.
///
/// - A purchase mixes: `(max(stock, 0) × average + q × cost) ÷
///   (max(stock, 0) + q)`. A stock of zero or below starts again from the
///   price of the purchase.
/// - A voided purchase counts as if it had never been there; what went back
///   to the supplier makes its purchase smaller. What went back of a purchase
///   that was voided as well (two devices, app 2.0.5) left the shop all the
///   same: the stock here is always the one of the movements, or a purchase
///   taken as one step (`AverageCosts.stepBefore`) would find another one.
/// - A cost set by hand starts again from that value.
/// - Everything else changes the stock and not the average.
///
/// [start] = the cost the product had of its own (1.2), in [startCurrency];
/// null = unknown, which a purchase replaces. A purchase in another currency
/// than the average's starts again (the two were never converted into each
/// other; `purchases` converts before it writes).
AverageCost replayAverageCost(
  List<CostEvent> events, {
  int? start,
  String? startCurrency,
}) {
  final came = <int>{};
  final voided = <int>{};
  final returned = <int, int>{};
  for (final event in events) {
    final line = event.purchaseLine;
    if (line == null) continue;
    if (event.type == StockMovementType.purchase) came.add(line);
    if (event.type == StockMovementType.purchaseVoid) voided.add(line);
    if (event.type == StockMovementType.purchaseReturn) {
      returned[line] = (returned[line] ?? 0) + event.qtyThousandths.abs();
    }
  }
  var average = start;
  var currency = start == null ? null : startCurrency;
  var stock = 0;
  for (final event in events) {
    final line = event.purchaseLine;
    switch (event.type) {
      case StockMovementType.cost:
        average = event.unitCostE6;
        currency = event.currencyCode;
      case StockMovementType.purchase:
        if (voided.contains(line)) break;
        final qty = event.qtyThousandths - (returned[line] ?? 0);
        final cost = event.unitCostE6;
        if (qty > 0 && cost != null) {
          final before = stock > 0 ? stock : 0;
          if (average == null || before == 0 || currency != event.currencyCode) {
            average = cost;
            currency = event.currencyCode;
          } else {
            average = divRoundHalfUp(
              BigInt.from(before) * BigInt.from(average) +
                  BigInt.from(qty) * BigInt.from(cost),
              BigInt.from(before + qty),
            );
          }
        }
        stock += qty;
      case StockMovementType.purchaseVoid:
        // (Its purchase was left out — when it is here.)
        if (!came.contains(line)) stock += event.qtyThousandths;
      case StockMovementType.purchaseReturn:
        // (Already taken off its purchase, unless that was left out or has
        // not arrived.)
        if (!came.contains(line) || voided.contains(line)) {
          stock += event.qtyThousandths;
        }
      case _:
        stock += event.qtyThousandths;
    }
  }
  return (averageE6: average, currencyCode: average == null ? null : currency);
}
