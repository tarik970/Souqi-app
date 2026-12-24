/// WHAT TO ORDER, AND WHAT WAS ORDERED (app 2.0.6,
/// docs/inventory-design.md §11.2). Plain Dart — no Flutter, no database.
library;

import '../../core/format/document_number.dart';
import '../../core/money/quantity.dart';
import '../../core/money/rounding.dart';
import 'pricing.dart' show baseQuantityThousandths;

/// How far back "sold per day" looks. It is worked out over the days of them
/// the product WAS in stock ([daysWithoutStock]).
const int orderSalesDays = 30;

/// A product that is new is judged by the days it was there, but never by
/// fewer than these: two days of sales say little.
const int orderSalesDaysMin = 7;

/// Until its delivery days are typed in, a supplier is taken to need one.
const int orderDefaultDeliveryDays = 1;

/// What a shop covers with one order unless it says otherwise.
const int orderDefaultCoverDays = 7;

/// OVER HOW MANY DAYS WHAT WAS SOLD WAS SOLD: the days the product is known
/// ([knownDays], at least [orderSalesDaysMin]) less those it was out of
/// stock. A day without goods says nothing about how much is wanted: a
/// product that was often out is suggested HIGHER for it, never lower.
int orderDaysInStock({required int knownDays, required int daysOut}) {
  final days = knownDays - daysOut;
  return days < 1 ? 1 : days;
}

/// One thing that moved a product, for [daysWithoutStock].
typedef StockStep = ({int at, int place, int qty, bool sale});

/// ON HOW MANY OF THE LAST [window] DAYS BEFORE [at] (epoch ms) A PRODUCT
/// WAS NOWHERE TO BE HAD, rounded half up. [levels]: what each place has at
/// [at]; [steps]: what moved it since, the newest first; [start]: nothing
/// before it is looked at.
///
/// Out of stock = no place has any. A DAY ON WHICH SOMETHING WAS SOLD ALTHOUGH
/// THE BOOK SAID ZERO COUNTS AS A DAY WITH GOODS: they were there, only
/// nobody had typed them in.
int daysWithoutStock({
  required Map<int, int> levels,
  required Iterable<StockStep> steps,
  required int start,
  required int at,
  int window = orderSalesDays,
}) {
  const day = Duration.millisecondsPerDay;
  final left = {...levels};
  final without = List<int>.filled(window, 0);
  final sold = <int>{};
  final from = start > at - window * day ? start : at - window * day;
  var there = left.values.where((qty) => qty > 0).length;
  var until = at;
  void stretch(int begin) {
    // Day 0 is the last 24 hours.
    while (until > begin) {
      final index = (at - until) ~/ day;
      final edge = at - (index + 1) * day;
      final stop = edge > begin ? edge : begin;
      if (there == 0 && index < window) without[index] += until - stop;
      until = stop;
    }
  }

  for (final step in steps) {
    final moved = step.at < from ? from : (step.at > at ? at : step.at);
    stretch(moved);
    final after = left[step.place] ?? 0;
    final before = after - step.qty;
    left[step.place] = before;
    if (after > 0 && before <= 0) there--;
    if (after <= 0 && before > 0) there++;
    if (step.sale && before <= 0) sold.add((at - moved) ~/ day);
  }
  stretch(from);
  var sum = 0;
  for (var i = 0; i < window; i++) {
    if (!sold.contains(i)) sum += without[i];
  }
  return (sum + day ~/ 2) ~/ day;
}

/// THE SUGGESTED "FILL UP TO": sold per day × (days until delivery + days to
/// cover). [soldThousandths] in [days] days in stock ([orderDaysInStock]);
/// rounded half up.
int suggestedFillTo({
  required int soldThousandths,
  required int days,
  required int deliveryDays,
  required int coverDays,
}) {
  if (soldThousandths <= 0 || days <= 0) return 0;
  return divRoundHalfUp(
    BigInt.from(soldThousandths) * BigInt.from(deliveryDays + coverDays),
    BigInt.from(days),
  );
}

/// [baseThousandths] in whole packages of [factorThousandths] base units,
/// rounded UP; without a package in whole base units. In thousandths of the
/// package (or of the base unit).
int wholePackages(int baseThousandths, int? factorThousandths) {
  if (baseThousandths <= 0) return 0;
  final factor = factorThousandths == null || factorThousandths <= 0
      ? quantityScale
      : factorThousandths;
  return (baseThousandths + factor - 1) ~/ factor * quantityScale;
}

/// A package a product can be ordered in.
class OrderPackage {
  const OrderPackage({
    this.id,
    required this.unitAr,
    required this.unitEn,
    required this.factorThousandths,
  });

  final int? id;
  final String? unitAr;
  final String? unitEn;
  final int factorThousandths;
}

/// ONE PRODUCT ON THE PAGE "WHAT TO ORDER", with everything the page says
/// about why.
class OrderSuggestion {
  const OrderSuggestion({
    required this.productId,
    required this.name,
    this.code,
    this.unitAr,
    this.unitEn,
    this.supplierId,
    this.supplierChosen = false,
    this.stockThousandths = 0,
    this.onTheWayThousandths = 0,
    this.orderedThousandths = 0,
    this.soldThousandths = 0,
    this.salesDays = orderSalesDays,
    this.daysOut = 0,
    this.fillToThousandths = 0,
    this.fillToTyped = false,
    this.minThousandths,
    this.package,
    this.lastPriceMinor,
    this.lastPriceCurrency,
    this.fromCodeStock = false,
    this.belowZero = false,
    this.counted = true,
  });

  final int productId;
  final String name;
  final String? code;
  final String? unitAr;
  final String? unitEn;

  /// The product's own supplier, or the one it was last bought from.
  final int? supplierId;
  final bool supplierChosen;

  /// At every place that is counted, none below zero…
  final int stockThousandths;

  /// …on the way between two of them, and ordered and not received yet.
  final int onTheWayThousandths;
  final int orderedThousandths;

  /// Sold (less returns) in the last 30 days, of which it was in stock on
  /// [salesDays] and out of stock on [daysOut].
  final int soldThousandths;
  final int salesDays;
  final int daysOut;

  /// What to fill up to, typed by hand or worked out.
  final int fillToThousandths;
  final bool fillToTyped;
  final int? minThousandths;

  /// What it is ordered in; null = its own unit.
  final OrderPackage? package;

  /// What it cost last time, of [package] (or of the unit).
  final int? lastPriceMinor;
  final String? lastPriceCurrency;

  /// Sold from card codes: the stock is the codes.
  final bool fromCodeStock;

  /// Somewhere more was sold than there was: count it before ordering.
  final bool belowZero;

  /// Counted somewhere. What nobody counted is never suggested, but can be
  /// put on the list by hand.
  final bool counted;

  int get missingThousandths {
    final missing = fillToThousandths -
        stockThousandths -
        onTheWayThousandths -
        orderedThousandths;
    return missing < 0 ? 0 : missing;
  }

  /// WHAT TO ORDER, in the unit it is ordered in: whole cartons.
  int get orderThousandths =>
      wholePackages(missingThousandths, package?.factorThousandths);
}

/// A supplier on that page, with how many products it says to order.
class OrderSupplier {
  const OrderSupplier({
    required this.id,
    required this.name,
    required this.products,
    this.phone,
    this.deliveryDays,
  });

  /// Null = products without a supplier.
  final int? id;
  final String name;
  final int products;
  final String? phone;
  final int? deliveryDays;
}

/// A line of an order being put together.
class OrderLine {
  const OrderLine({
    required this.productId,
    required this.name,
    this.code,
    this.packageId,
    this.packageFactorThousandths,
    this.unitName,
    this.baseUnitName,
    required this.qtyThousandths,
    this.priceMinor,
  });

  final int productId;
  final String name;
  final String? code;
  final int? packageId;
  final int? packageFactorThousandths;
  final String? unitName;
  final String? baseUnitName;
  final int qtyThousandths;

  /// For the paper, when the shop wants prices on it; of one of the line's
  /// unit.
  final int? priceMinor;

  int get baseThousandths => packageFactorThousandths == null
      ? qtyThousandths
      : baseQuantityThousandths(qtyThousandths, packageFactorThousandths!);

  OrderLine copyWith({int? qtyThousandths, int? Function()? priceMinor}) =>
      OrderLine(
        productId: productId,
        name: name,
        code: code,
        packageId: packageId,
        packageFactorThousandths: packageFactorThousandths,
        unitName: unitName,
        baseUnitName: baseUnitName,
        qtyThousandths: qtyThousandths ?? this.qtyThousandths,
        priceMinor: priceMinor == null ? this.priceMinor : priceMinor(),
      );
}

/// What became of an order.
enum OrderState {
  /// Nothing, or not everything, has come yet.
  open,
  partly,
  received,

  /// Nothing more is expected: cancelled before anything came, or what was
  /// still open of it.
  cancelled,
  restCancelled;

  bool get isOpen => this == open || this == partly;
}

/// AN ORDER THAT WAS SENT. It moves no stock and owes nothing.
class PurchaseOrder {
  const PurchaseOrder({
    required this.id,
    required this.orderNo,
    this.seriesPrefix,
    required this.supplierId,
    required this.supplierName,
    this.supplierPhone,
    required this.orderedAt,
    this.currencyCode,
    this.userName,
    this.note,
    this.cancelledAt,
    this.cancelReason,
    this.lineCount = 0,
    this.receivedLines = 0,
    this.touchedLines = 0,
    this.items = const [],
  });

  final int id;
  final int orderNo;
  final String? seriesPrefix;
  final int supplierId;
  final String supplierName;
  final String? supplierPhone;
  final DateTime orderedAt;

  /// The currency of the prices on it; null = it has none.
  final String? currencyCode;
  final String? userName;
  final String? note;
  final DateTime? cancelledAt;
  final String? cancelReason;

  /// Its lines; those that came whole; those of which anything came.
  final int lineCount;
  final int receivedLines;
  final int touchedLines;
  final List<PurchaseOrderItem> items;

  int get seriesNo => seriesNumberOf(orderNo);

  OrderState get state {
    if (receivedLines >= lineCount) return OrderState.received;
    if (cancelledAt != null) {
      return touchedLines > 0
          ? OrderState.restCancelled
          : OrderState.cancelled;
    }
    return touchedLines > 0 ? OrderState.partly : OrderState.open;
  }

  /// What the prices add up to; null when it has none.
  int? get totalMinor {
    if (currencyCode == null) return null;
    var sum = 0;
    for (final item in items) {
      sum += item.totalMinor ?? 0;
    }
    return sum;
  }

  factory PurchaseOrder.fromMap(
    Map<String, Object?> map, {
    List<PurchaseOrderItem> items = const [],
  }) {
    final number = map['order_no']! as int;
    return PurchaseOrder(
      id: map['id']! as int,
      orderNo: number,
      seriesPrefix: shownPrefixOf(map['series_prefix'] as String?, number),
      supplierId: map['supplier_id']! as int,
      supplierName: (map['supplier_name'] as String?) ?? '',
      supplierPhone: map['supplier_phone'] as String?,
      orderedAt: _at(map['ordered_at'])!,
      currencyCode: map['currency_code'] as String?,
      userName: map['user_name'] as String?,
      note: map['note'] as String?,
      cancelledAt: _at(map['cancelled_at']),
      cancelReason: map['cancel_reason'] as String?,
      lineCount: (map['line_count'] as int?) ?? items.length,
      receivedLines: (map['received_lines'] as int?) ?? 0,
      touchedLines: (map['touched_lines'] as int?) ?? 0,
      items: items,
    );
  }
}

DateTime? _at(Object? ms) => ms is int
    ? DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true)
    : null;

/// One line of an order.
class PurchaseOrderItem {
  const PurchaseOrderItem({
    required this.id,
    this.productId,
    int? standingId,
    this.packageId,
    required this.name,
    this.code,
    this.unitName,
    required this.qtyThousandths,
    this.packageFactorThousandths,
    required this.baseThousandths,
    this.baseUnitName,
    this.unitPriceMinor,
    this.receivedThousandths = 0,
  }) : standingId = standingId ?? productId;

  final int id;

  /// Null = the product was deleted since.
  final int? productId;

  /// The product it is received into: [productId], or the one it was
  /// merged into since.
  final int? standingId;
  final int? packageId;
  final String name;
  final String? code;
  final String? unitName;
  final int qtyThousandths;
  final int? packageFactorThousandths;
  final int baseThousandths;
  final String? baseUnitName;
  final int? unitPriceMinor;

  /// What the purchases that stand say came for it, in base units.
  final int receivedThousandths;

  /// Still open, in base units. More than was ordered may come.
  int get openThousandths {
    final open = baseThousandths - receivedThousandths;
    return open < 0 ? 0 : open;
  }

  int? get totalMinor => unitPriceMinor == null
      ? null
      : lineTotalMinor(
          unitPriceMinor: unitPriceMinor!,
          qtyThousandths: qtyThousandths,
        );

  factory PurchaseOrderItem.fromMap(Map<String, Object?> map) =>
      PurchaseOrderItem(
        id: map['id']! as int,
        productId: map['product_id'] as int?,
        standingId: map['standing_id'] as int?,
        packageId: map['package_id'] as int?,
        name: map['product_name']! as String,
        code: map['product_code'] as String?,
        unitName: map['unit_name'] as String?,
        qtyThousandths: map['qty_thousandths']! as int,
        packageFactorThousandths: map['package_factor_thousandths'] as int?,
        baseThousandths: map['base_qty_thousandths']! as int,
        baseUnitName: map['base_unit_name'] as String?,
        unitPriceMinor: map['unit_price_minor'] as int?,
        receivedThousandths: (map['received_thousandths'] as int?) ?? 0,
      );
}
