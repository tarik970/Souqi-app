/// RECEIVING GOODS (app 2.0.1, docs/inventory-design.md §7.4, §8.2, §8.3).
/// Plain Dart — no Flutter, no database.
library;

import 'dart:convert';

import '../../core/format/series_number.dart';
import '../../core/money/exchange.dart';
import '../../core/money/quantity.dart';
import '../../core/money/rounding.dart';
import 'debt.dart';
import 'price_change.dart';
import 'pricing.dart' show baseQuantityThousandths;
import 'product.dart';

/// Hands [amount] out over [weights] in proportion — CUMULATIVELY, as the
/// invoice discount is: each running total is rounded once, so the shares
/// add up to [amount] to the last minor unit. Without any weight the first
/// one gets it all.
List<int> shareOut(int amount, List<int> weights) {
  if (weights.isEmpty) return const [];
  final whole = weights.fold(BigInt.zero, (sum, w) => sum + BigInt.from(w));
  if (whole == BigInt.zero) {
    return [amount, ...List.filled(weights.length - 1, 0)];
  }
  final out = <int>[];
  var running = BigInt.zero;
  var given = 0;
  for (final weight in weights) {
    running += BigInt.from(weight);
    final upTo = divRoundHalfUp(BigInt.from(amount) * running, whole);
    out.add(upTo - given);
    given = upTo;
  }
  return out;
}

int _inBase(int qtyThousandths, int? factorThousandths) =>
    factorThousandths == null
        ? qtyThousandths
        : baseQuantityThousandths(qtyThousandths, factorThousandths);

/// What ONE line of a delivery is, while it is being typed in.
class PurchaseLine {
  const PurchaseLine({
    required this.productId,
    required this.name,
    this.code,
    this.kind = ProductKind.goods,
    this.fromCodeStock = false,
    this.packageId,
    this.packageFactorThousandths,
    this.unitName,
    this.baseUnitName,
    required this.qtyThousandths,
    this.freeThousandths = 0,
    this.priceMinor,
    this.pricePerPiece = false,
    this.discountMinor = 0,
    this.expiresAt,
    this.shelfThousandths,
    this.orderItemId,
  });

  final int productId;
  final String name;
  final String? code;
  final ProductKind kind;

  /// Sold from card codes: bought and paid like goods, but its stock is the
  /// codes themselves (§12).
  final bool fromCodeStock;

  /// The package the goods came in, and how many base units one holds; null
  /// = counted in the product's own unit.
  final int? packageId;
  final int? packageFactorThousandths;

  /// The names as the papers store them (the app's language, like a
  /// sale's).
  final String? unitName;
  final String? baseUnitName;

  /// How many, in the line's unit, without the free ones.
  final int qtyThousandths;

  /// How many came on top without being charged, in the line's unit.
  final int freeThousandths;

  /// What one costs; null = THE PRICE IS MISSING (whoever received it may
  /// not see costs). Of one of the line's unit — or, with [pricePerPiece],
  /// of one BASE unit of a package line.
  final int? priceMinor;
  final bool pricePerPiece;

  /// Taken off this line alone.
  final int discountMinor;
  final DateTime? expiresAt;

  /// "In the shop before this delivery": counts a product that was never
  /// counted, in base units; null = not asked.
  final int? shelfThousandths;

  /// The line of an order it is received for (app 2.0.6); null = none.
  final int? orderItemId;

  /// In base units: what is paid for…
  int get paidBaseThousandths =>
      _inBase(qtyThousandths, packageFactorThousandths);

  /// …and everything that came.
  int get baseThousandths =>
      _inBase(qtyThousandths + freeThousandths, packageFactorThousandths);

  /// What one of the line's unit costs, as it is stored and printed.
  int? get unitPriceMinor {
    final price = priceMinor;
    final factor = packageFactorThousandths;
    if (price == null || !pricePerPiece || factor == null) return price;
    return lineTotalMinor(unitPriceMinor: price, qtyThousandths: factor);
  }

  /// What one BASE unit of a package line costs; null for a line in base
  /// units (it is the price itself), or without a price. Rounded: to look
  /// at, not to count with.
  int? get piecePriceMinor {
    final price = priceMinor;
    final factor = packageFactorThousandths;
    if (price == null || factor == null || factor <= 0) return null;
    if (pricePerPiece) return price;
    return divRoundHalfUp(
      BigInt.from(price) * BigInt.from(quantityScale),
      BigInt.from(factor),
    );
  }

  /// WHAT THE LINE COSTS, its own discount taken off; null = no price.
  int? get totalMinor {
    final price = priceMinor;
    if (price == null) return null;
    final net = lineTotalMinor(
          unitPriceMinor: price,
          qtyThousandths: pricePerPiece ? paidBaseThousandths : qtyThousandths,
        ) -
        discountMinor;
    return net < 0 ? 0 : net;
  }

  PurchaseLine copyWith({
    int? Function()? packageId,
    int? Function()? packageFactorThousandths,
    String? Function()? unitName,
    int? qtyThousandths,
    int? freeThousandths,
    int? Function()? priceMinor,
    bool? pricePerPiece,
    int? discountMinor,
    DateTime? Function()? expiresAt,
    int? Function()? shelfThousandths,
  }) =>
      PurchaseLine(
        productId: productId,
        name: name,
        code: code,
        kind: kind,
        fromCodeStock: fromCodeStock,
        packageId: packageId == null ? this.packageId : packageId(),
        packageFactorThousandths: packageFactorThousandths == null
            ? this.packageFactorThousandths
            : packageFactorThousandths(),
        unitName: unitName == null ? this.unitName : unitName(),
        baseUnitName: baseUnitName,
        qtyThousandths: qtyThousandths ?? this.qtyThousandths,
        freeThousandths: freeThousandths ?? this.freeThousandths,
        priceMinor: priceMinor == null ? this.priceMinor : priceMinor(),
        pricePerPiece: pricePerPiece ?? this.pricePerPiece,
        discountMinor: discountMinor ?? this.discountMinor,
        expiresAt: expiresAt == null ? this.expiresAt : expiresAt(),
        shelfThousandths: shelfThousandths == null
            ? this.shelfThousandths
            : shelfThousandths(),
        orderItemId: orderItemId,
      );

  Map<String, Object?> toJson() => {
        'product': productId,
        'name': name,
        'code': ?code,
        'kind': kind.db,
        if (fromCodeStock) 'codes': 1,
        'package': ?packageId,
        'factor': ?packageFactorThousandths,
        'unit': ?unitName,
        'base_unit': ?baseUnitName,
        'qty': qtyThousandths,
        if (freeThousandths != 0) 'free': freeThousandths,
        'price': ?priceMinor,
        if (pricePerPiece) 'per_piece': 1,
        if (discountMinor != 0) 'discount': discountMinor,
        'expires': ?expiresAt?.millisecondsSinceEpoch,
        'shelf': ?shelfThousandths,
        'order_item': ?orderItemId,
      };

  factory PurchaseLine.fromJson(Map<String, Object?> json) => PurchaseLine(
        productId: json['product']! as int,
        name: json['name']! as String,
        code: json['code'] as String?,
        kind: ProductKind.fromDb(json['kind']! as String),
        fromCodeStock: json['codes'] == 1,
        packageId: json['package'] as int?,
        packageFactorThousandths: json['factor'] as int?,
        unitName: json['unit'] as String?,
        baseUnitName: json['base_unit'] as String?,
        qtyThousandths: json['qty']! as int,
        freeThousandths: (json['free'] as int?) ?? 0,
        priceMinor: json['price'] as int?,
        pricePerPiece: json['per_piece'] == 1,
        discountMinor: (json['discount'] as int?) ?? 0,
        expiresAt: _at(json['expires']),
        shelfThousandths: json['shelf'] as int?,
        orderItemId: json['order_item'] as int?,
      );
}

DateTime? _at(Object? ms) => ms is int
    ? DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true)
    : null;

/// "PAID NOW", when a purchase is received.
class PurchasePayment {
  const PurchasePayment({
    required this.amountMinor,
    this.method = PaymentMethod.cash,
    this.fromDrawer = true,
    this.paidMinor,
    this.paidCurrencyCode,
  });

  /// In the purchase's currency: how much of it is paid.
  final int amountMinor;
  final PaymentMethod method;
  final bool fromDrawer;

  /// What was handed over, where that was another currency.
  final int? paidMinor;
  final String? paidCurrencyCode;

  Map<String, Object?> toJson() => {
        'amount': amountMinor,
        'method': method.db,
        'drawer': fromDrawer ? 1 : 0,
        'paid': ?paidMinor,
        'paid_currency': ?paidCurrencyCode,
      };

  factory PurchasePayment.fromJson(Map<String, Object?> json) =>
      PurchasePayment(
        amountMinor: json['amount']! as int,
        method: PaymentMethod.fromDb(json['method'] as String?) ??
            PaymentMethod.cash,
        fromDrawer: json['drawer'] == 1,
        paidMinor: json['paid'] as int?,
        paidCurrencyCode: json['paid_currency'] as String?,
      );
}

/// A DELIVERY BEING TYPED IN. Kept on this phone (`stock_drafts`) while the
/// list grows; it is no stock and no debt until "Receive".
class PurchaseDraft {
  const PurchaseDraft({
    this.supplierId,
    this.supplierDocNo,
    this.supplierDocAt,
    this.purchasedAt,
    required this.currencyCode,
    this.lines = const [],
    this.discountMinor = 0,
    this.transportMinor = 0,
    this.transportElsewhere = false,
    this.taxMinor = 0,
    this.taxInCost = true,
    this.payment,
    this.dueAt,
    this.note,
    this.correctsId,
    this.correctionReason,
    this.locationId,
  });

  final int? supplierId;

  /// The number and the date on the supplier's own paper.
  final String? supplierDocNo;
  final DateTime? supplierDocAt;

  /// When the goods came; null = now.
  final DateTime? purchasedAt;
  final String currencyCode;
  final List<PurchaseLine> lines;

  /// Off the whole purchase.
  final int discountMinor;

  /// Transport and other costs, in the purchase's currency. Part of the
  /// cost of the goods in either case; with [transportElsewhere] it is not
  /// on the supplier's bill — somebody else was paid for it, in cash.
  final int transportMinor;
  final bool transportElsewhere;

  final int taxMinor;

  /// Whether [taxMinor] is part of what the goods cost (the shop does not
  /// get it back).
  final bool taxInCost;

  /// "Paid now"; null = nothing.
  final PurchasePayment? payment;
  final DateTime? dueAt;
  final String? note;

  /// This is the CORRECTION of that purchase: receiving it voids the old
  /// one in the same step.
  final int? correctsId;

  /// Why it is corrected (app 2.0.2: a correction in progress is kept as a
  /// draft like a delivery, and says why when it is received).
  final String? correctionReason;

  /// Where the goods come in (app 2.0.2, several locations); null = where
  /// this device sells from (a correction: where the purchase was).
  final int? locationId;

  bool get isEmpty =>
      lines.isEmpty &&
      supplierId == null &&
      (supplierDocNo ?? '').isEmpty &&
      discountMinor == 0 &&
      transportMinor == 0 &&
      taxMinor == 0 &&
      (note ?? '').isEmpty;

  /// At least one line has no price.
  bool get pricesMissing => lines.any((line) => line.priceMinor == null);

  PurchaseTotals get totals => PurchaseTotals.of(this);

  PurchaseDraft copyWith({
    int? Function()? supplierId,
    String? Function()? supplierDocNo,
    DateTime? Function()? supplierDocAt,
    DateTime? Function()? purchasedAt,
    String? currencyCode,
    List<PurchaseLine>? lines,
    int? discountMinor,
    int? transportMinor,
    bool? transportElsewhere,
    int? taxMinor,
    bool? taxInCost,
    PurchasePayment? Function()? payment,
    DateTime? Function()? dueAt,
    String? Function()? note,
    String? Function()? correctionReason,
    int? Function()? locationId,
  }) =>
      PurchaseDraft(
        supplierId: supplierId == null ? this.supplierId : supplierId(),
        supplierDocNo:
            supplierDocNo == null ? this.supplierDocNo : supplierDocNo(),
        supplierDocAt:
            supplierDocAt == null ? this.supplierDocAt : supplierDocAt(),
        purchasedAt: purchasedAt == null ? this.purchasedAt : purchasedAt(),
        currencyCode: currencyCode ?? this.currencyCode,
        lines: lines ?? this.lines,
        discountMinor: discountMinor ?? this.discountMinor,
        transportMinor: transportMinor ?? this.transportMinor,
        transportElsewhere: transportElsewhere ?? this.transportElsewhere,
        taxMinor: taxMinor ?? this.taxMinor,
        taxInCost: taxInCost ?? this.taxInCost,
        payment: payment == null ? this.payment : payment(),
        dueAt: dueAt == null ? this.dueAt : dueAt(),
        note: note == null ? this.note : note(),
        correctsId: correctsId,
        correctionReason: correctionReason == null
            ? this.correctionReason
            : correctionReason(),
        locationId: locationId == null ? this.locationId : locationId(),
      );

  /// What `stock_drafts.content` holds.
  String encode() => jsonEncode({
        'v': 1,
        'supplier': ?supplierId,
        'doc_no': ?supplierDocNo,
        'doc_at': ?supplierDocAt?.millisecondsSinceEpoch,
        'at': ?purchasedAt?.millisecondsSinceEpoch,
        'currency': currencyCode,
        'lines': [for (final line in lines) line.toJson()],
        if (discountMinor != 0) 'discount': discountMinor,
        if (transportMinor != 0) 'transport': transportMinor,
        if (transportElsewhere) 'elsewhere': 1,
        if (taxMinor != 0) 'tax': taxMinor,
        'tax_in_cost': taxInCost ? 1 : 0,
        'payment': ?payment?.toJson(),
        'due': ?dueAt?.millisecondsSinceEpoch,
        'note': ?note,
        'corrects': ?correctsId,
        'reason': ?correctionReason,
        'place': ?locationId,
      });

  /// Null for a text this version cannot read.
  static PurchaseDraft? decode(String text) {
    try {
      final json = jsonDecode(text) as Map<String, Object?>;
      return PurchaseDraft(
        supplierId: json['supplier'] as int?,
        supplierDocNo: json['doc_no'] as String?,
        supplierDocAt: _at(json['doc_at']),
        purchasedAt: _at(json['at']),
        currencyCode: json['currency']! as String,
        lines: [
          for (final line in json['lines']! as List)
            PurchaseLine.fromJson((line as Map).cast<String, Object?>()),
        ],
        discountMinor: (json['discount'] as int?) ?? 0,
        transportMinor: (json['transport'] as int?) ?? 0,
        transportElsewhere: json['elsewhere'] == 1,
        taxMinor: (json['tax'] as int?) ?? 0,
        taxInCost: json['tax_in_cost'] != 0,
        payment: json['payment'] is Map
            ? PurchasePayment.fromJson(
                (json['payment']! as Map).cast<String, Object?>(),
              )
            : null,
        dueAt: _at(json['due']),
        note: json['note'] as String?,
        correctsId: json['corrects'] as int?,
        correctionReason: json['reason'] as String?,
        locationId: json['place'] as int?,
      );
    } on Object {
      return null;
    }
  }
}

/// WHAT A PURCHASE ADDS UP TO, in its own currency.
class PurchaseTotals {
  const PurchaseTotals({
    required this.subtotalMinor,
    required this.discountMinor,
    required this.transportMinor,
    required this.taxMinor,
    required this.totalMinor,
    required this.costMinor,
  });

  /// The lines that have a price.
  final int subtotalMinor;
  final int discountMinor;

  /// All of the transport, whoever was paid for it.
  final int transportMinor;
  final int taxMinor;

  /// WHAT THE SUPPLIER IS OWED: without a transport somebody else was paid
  /// for.
  final int totalMinor;

  /// What the goods cost the shop: everything, without a tax it gets back.
  final int costMinor;

  factory PurchaseTotals.of(PurchaseDraft draft) {
    final subtotal =
        draft.lines.fold(0, (sum, line) => sum + (line.totalMinor ?? 0));
    final discount =
        draft.discountMinor > subtotal ? subtotal : draft.discountMinor;
    final goods = subtotal - discount;
    return PurchaseTotals(
      subtotalMinor: subtotal,
      discountMinor: discount,
      transportMinor: draft.transportMinor,
      taxMinor: draft.taxMinor,
      totalMinor: goods +
          draft.taxMinor +
          (draft.transportElsewhere ? 0 : draft.transportMinor),
      costMinor: goods +
          draft.transportMinor +
          (draft.taxInCost ? draft.taxMinor : 0),
    );
  }
}

/// WHAT EACH LINE COSTS THE SHOP (§7.4), in the purchase's currency: its
/// price − its share of the discount + its share of transport and tax. Null
/// for a line without a price. Nothing is lost: the shares add up to
/// [PurchaseTotals.costMinor].
List<int?> purchaseLineCosts(PurchaseDraft draft) {
  final lines = draft.lines;
  final priced = [
    for (final line in lines)
      if (line.totalMinor != null) line,
  ];
  if (priced.isEmpty) return List.filled(lines.length, null);
  var weights = [for (final line in priced) line.totalMinor!];
  if (weights.every((w) => w == 0)) {
    // Everything was free: what the transport cost is shared by pieces.
    weights = [for (final line in priced) line.baseThousandths];
  }
  final shares = shareOut(draft.totals.costMinor, weights);
  var at = 0;
  return [
    for (final line in lines) line.totalMinor == null ? null : shares[at++],
  ];
}

/// THE COST OF ONE BASE UNIT, in millionths of a minor unit of the COST
/// currency: [costTotalMinor] (in the purchase's currency) over all
/// [baseThousandths] that came, the free ones too. One rounding.
int unitCostE6({
  required int costTotalMinor,
  required int baseThousandths,
  required int purchaseDecimals,
  required RateFraction purchaseRate,
  required int costDecimals,
  required RateFraction costRate,
}) =>
    divRoundHalfUp(
      BigInt.from(costTotalMinor) *
          BigInt.from(purchaseRate.numerator) *
          BigInt.from(costRate.denominator) *
          BigInt.from(10).pow(costDecimals) *
          BigInt.from(1000000) *
          BigInt.from(quantityScale),
      BigInt.from(baseThousandths) *
          BigInt.from(purchaseRate.denominator) *
          BigInt.from(costRate.numerator) *
          BigInt.from(10).pow(purchaseDecimals),
    );

/// A saved purchase.
class Purchase {
  const Purchase({
    required this.id,
    required this.purchaseNo,
    this.seriesPrefix,
    required this.supplierId,
    required this.supplierName,
    this.supplierIsCash = false,
    this.supplierDocNo,
    this.supplierDocAt,
    this.locationId,
    required this.purchasedAt,
    required this.currencyCode,
    required this.baseCurrencyCode,
    required this.rate,
    this.subtotalMinor = 0,
    this.discountMinor = 0,
    this.transportMinor = 0,
    this.taxMinor = 0,
    this.taxInCost = true,
    this.totalMinor = 0,
    this.totalBaseMinor = 0,
    this.paidMinor = 0,
    this.dueAt,
    this.pricesMissing = false,
    this.correctsId,
    this.userName,
    this.note,
    this.voidedAt,
    this.voidReason,
    this.hasReturns = false,
    this.items = const [],
  });

  final int id;
  final int purchaseNo;
  final String? seriesPrefix;
  final int supplierId;

  /// As it was when the goods came; '' for the built-in cash purchase.
  final String supplierName;
  final bool supplierIsCash;
  final String? supplierDocNo;
  final DateTime? supplierDocAt;
  final int? locationId;
  final DateTime purchasedAt;
  final String currencyCode;
  final String baseCurrencyCode;
  final RateFraction rate;
  final int subtotalMinor;
  final int discountMinor;
  final int transportMinor;
  final int taxMinor;
  final bool taxInCost;

  /// What the supplier was owed for it.
  final int totalMinor;
  final int totalBaseMinor;

  /// "Paid now", when it was received.
  final int paidMinor;
  final DateTime? dueAt;
  final bool pricesMissing;
  final int? correctsId;
  final String? userName;
  final String? note;
  final DateTime? voidedAt;
  final String? voidReason;
  final bool hasReturns;
  final List<PurchaseItem> items;

  int get seriesNo => seriesNumberOf(purchaseNo);
  bool get isVoided => voidedAt != null;

  /// The transport is not on the supplier's bill: somebody else was paid.
  bool get transportElsewhere =>
      transportMinor > 0 &&
      totalMinor == subtotalMinor - discountMinor + taxMinor;

  factory Purchase.fromMap(
    Map<String, Object?> map, {
    List<PurchaseItem> items = const [],
  }) {
    final number = map['purchase_no']! as int;
    return Purchase(
      id: map['id']! as int,
      purchaseNo: number,
      seriesPrefix: shownPrefixOf(map['series_prefix'] as String?, number),
      supplierId: map['supplier_id']! as int,
      supplierName: (map['supplier_name'] as String?) ?? '',
      supplierIsCash: map['supplier_is_cash'] == 1,
      supplierDocNo: map['supplier_doc_no'] as String?,
      supplierDocAt: _at(map['supplier_doc_at']),
      locationId: map['location_id'] as int?,
      purchasedAt: _at(map['purchased_at'])!,
      currencyCode: map['currency_code']! as String,
      baseCurrencyCode: map['base_currency_code']! as String,
      rate: RateFraction(map['rate_num']! as int, map['rate_den']! as int),
      subtotalMinor: (map['subtotal_minor'] as int?) ?? 0,
      discountMinor: (map['discount_minor'] as int?) ?? 0,
      transportMinor: (map['transport_minor'] as int?) ?? 0,
      taxMinor: (map['tax_minor'] as int?) ?? 0,
      taxInCost: map['tax_in_cost'] != 0,
      totalMinor: (map['total_minor'] as int?) ?? 0,
      totalBaseMinor: (map['total_base_minor'] as int?) ?? 0,
      paidMinor: (map['paid_minor'] as int?) ?? 0,
      dueAt: _at(map['due_at']),
      pricesMissing: map['prices_missing'] == 1,
      correctsId: map['corrects_id'] as int?,
      userName: map['user_name'] as String?,
      note: map['note'] as String?,
      voidedAt: _at(map['voided_at']),
      voidReason: map['void_reason'] as String?,
      hasReturns: map['has_returns'] == 1,
      items: items,
    );
  }
}

/// One line of a saved purchase.
class PurchaseItem {
  const PurchaseItem({
    required this.id,
    this.productId,
    this.packageId,
    required this.name,
    this.code,
    this.kind = ProductKind.goods,
    this.unitName,
    required this.qtyThousandths,
    this.freeThousandths = 0,
    this.packageFactorThousandths,
    required this.baseThousandths,
    this.baseUnitName,
    this.unitPriceMinor,
    this.discountMinor = 0,
    this.totalMinor,
    this.costTotalMinor,
    this.expiresAt,
    this.returnedThousandths = 0,
    this.fromCodeStock = false,
    this.codesLoaded = 0,
    this.orderItemId,
  });

  final int id;

  /// Null = the product was deleted since.
  final int? productId;
  final int? packageId;
  final String name;
  final String? code;
  final ProductKind kind;
  final String? unitName;
  final int qtyThousandths;
  final int freeThousandths;
  final int? packageFactorThousandths;

  /// Everything that came, the free ones too, in base units.
  final int baseThousandths;
  final String? baseUnitName;
  final int? unitPriceMinor;
  final int discountMinor;
  final int? totalMinor;

  /// What the line cost the shop, with its share of discount, transport and
  /// tax; null = its price is missing.
  final int? costTotalMinor;
  final DateTime? expiresAt;

  /// Sent back to the supplier since, in base units.
  final int returnedThousandths;

  /// A product sold from card codes, and how many codes were loaded for
  /// this line.
  final bool fromCodeStock;
  final int codesLoaded;

  /// The line of the order it came for (app 2.0.6).
  final int? orderItemId;

  int get returnableThousandths => baseThousandths - returnedThousandths;

  /// Cards bought and not loaded yet.
  int get codesMissing {
    if (!fromCodeStock) return 0;
    final left = returnableThousandths ~/ quantityScale - codesLoaded;
    return left < 0 ? 0 : left;
  }

  factory PurchaseItem.fromMap(Map<String, Object?> map) => PurchaseItem(
        id: map['id']! as int,
        productId: map['product_id'] as int?,
        packageId: map['package_id'] as int?,
        name: map['product_name']! as String,
        code: map['product_code'] as String?,
        kind: ProductKind.fromDb((map['kind'] as String?) ?? 'GOODS'),
        unitName: map['unit_name'] as String?,
        qtyThousandths: map['qty_thousandths']! as int,
        freeThousandths: (map['free_qty_thousandths'] as int?) ?? 0,
        packageFactorThousandths: map['package_factor_thousandths'] as int?,
        baseThousandths: map['base_qty_thousandths']! as int,
        baseUnitName: map['base_unit_name'] as String?,
        unitPriceMinor: map['unit_price_minor'] as int?,
        discountMinor: (map['line_discount_minor'] as int?) ?? 0,
        totalMinor: map['line_total_minor'] as int?,
        costTotalMinor: map['cost_total_minor'] as int?,
        expiresAt: _at(map['expires_at']),
        returnedThousandths: (map['returned_thousandths'] as int?) ?? 0,
        fromCodeStock: map['from_code_stock'] == 1,
        codesLoaded: (map['codes_loaded'] as int?) ?? 0,
        orderItemId: map['order_item_id'] as int?,
      );
}

/// WHAT THE SUPPLIER WAS OWED FOR EACH LINE: the total without the
/// transport, handed out over the lines — "the price paid" a return gives
/// back. A line without a price is 0.
List<int> purchaseLineOwed(Purchase purchase) {
  final weights = [for (final item in purchase.items) item.totalMinor ?? 0];
  if (weights.every((w) => w == 0)) return weights;
  return shareOut(
    purchase.subtotalMinor - purchase.discountMinor + purchase.taxMinor,
    weights,
  );
}

/// Goods that went back to the supplier.
class PurchaseReturn {
  const PurchaseReturn({
    required this.id,
    required this.returnNo,
    this.seriesPrefix,
    this.purchaseId,
    this.purchaseNo,
    this.purchasePrefix,
    required this.supplierId,
    required this.supplierName,
    this.supplierIsCash = false,
    required this.returnedAt,
    required this.currencyCode,
    required this.baseCurrencyCode,
    required this.rate,
    this.totalMinor = 0,
    this.totalBaseMinor = 0,
    this.cashMinor = 0,
    this.refundMethod,
    this.reason,
    this.userName,
    this.items = const [],
  });

  final int id;
  final int returnNo;
  final String? seriesPrefix;
  final int? purchaseId;
  final int? purchaseNo;
  final String? purchasePrefix;
  final int supplierId;
  final String supplierName;
  final bool supplierIsCash;
  final DateTime returnedAt;
  final String currencyCode;
  final String baseCurrencyCode;
  final RateFraction rate;
  final int totalMinor;
  final int totalBaseMinor;

  /// Of [totalMinor]: what the supplier paid back at once. The rest is less
  /// debt.
  final int cashMinor;
  final PaymentMethod? refundMethod;
  final String? reason;
  final String? userName;
  final List<PurchaseReturnItem> items;

  int get seriesNo => seriesNumberOf(returnNo);

  int? get purchaseSeriesNo => seriesNumberOrNull(purchaseNo);

  factory PurchaseReturn.fromMap(
    Map<String, Object?> map, {
    List<PurchaseReturnItem> items = const [],
  }) {
    final number = map['return_no']! as int;
    final of = map['purchase_no'] as int?;
    return PurchaseReturn(
      id: map['id']! as int,
      returnNo: number,
      seriesPrefix: shownPrefixOf(map['series_prefix'] as String?, number),
      purchaseId: map['purchase_id'] as int?,
      purchaseNo: of,
      purchasePrefix: shownPrefixOf(map['purchase_prefix'] as String?, of),
      supplierId: map['supplier_id']! as int,
      supplierName: (map['supplier_name'] as String?) ?? '',
      supplierIsCash: map['supplier_is_cash'] == 1,
      returnedAt: _at(map['returned_at'])!,
      currencyCode: map['currency_code']! as String,
      baseCurrencyCode: map['base_currency_code']! as String,
      rate: RateFraction(map['rate_num']! as int, map['rate_den']! as int),
      totalMinor: (map['total_minor'] as int?) ?? 0,
      totalBaseMinor: (map['total_base_minor'] as int?) ?? 0,
      cashMinor: (map['cash_minor'] as int?) ?? 0,
      refundMethod: PaymentMethod.fromDb(map['refund_method'] as String?),
      reason: map['reason'] as String?,
      userName: map['user_name'] as String?,
      items: items,
    );
  }
}

class PurchaseReturnItem {
  const PurchaseReturnItem({
    required this.id,
    this.purchaseItemId,
    this.productId,
    required this.name,
    this.unitName,
    required this.qtyThousandths,
    required this.baseThousandths,
    this.baseUnitName,
    this.totalMinor,
  });

  final int id;
  final int? purchaseItemId;
  final int? productId;
  final String name;
  final String? unitName;
  final int qtyThousandths;
  final int baseThousandths;
  final String? baseUnitName;

  /// Null = the price of the purchase is missing.
  final int? totalMinor;

  factory PurchaseReturnItem.fromMap(Map<String, Object?> map) =>
      PurchaseReturnItem(
        id: map['id']! as int,
        purchaseItemId: map['purchase_item_id'] as int?,
        productId: map['product_id'] as int?,
        name: map['product_name']! as String,
        unitName: map['unit_name'] as String?,
        qtyThousandths: map['qty_thousandths']! as int,
        baseThousandths: map['base_qty_thousandths']! as int,
        baseUnitName: map['base_unit_name'] as String?,
        totalMinor: map['total_minor'] as int?,
      );
}

/// A PRODUCT WHOSE COST CHANGED with a purchase: what it cost, what it costs
/// now, and the selling price that keeps the margin.
class ChangedCost {
  const ChangedCost({
    required this.productId,
    this.packageId,
    this.unitId,
    required this.name,
    required this.priceMinor,
    required this.priceCurrencyCode,
    required this.costCurrencyCode,
    required this.newCostE6,
    this.oldCostE6,
    this.marginBp,
    this.suggestedMinor,
  });

  final int productId;

  /// A package with a price of its own, and its unit; null = the product.
  /// The costs are those of one whole package then.
  final int? packageId;
  final int? unitId;
  final String name;

  /// Its Retail price today.
  final int priceMinor;
  final String priceCurrencyCode;

  /// The average of one base unit, in millionths of a minor unit of
  /// [costCurrencyCode]: before this purchase (null = there was none) and
  /// with it.
  final String costCurrencyCode;
  final int newCostE6;
  final int? oldCostE6;

  /// What is left of today's price at the new cost, in basis points of the
  /// price; null = cannot be worked out (no rate, no price).
  final int? marginBp;

  /// The price that keeps the margin there was; null = there was no cost to
  /// compare with.
  final int? suggestedMinor;

  bool get wentUp => oldCostE6 != null && newCostE6 > oldCostE6!;
}

/// THE PRICE THAT KEEPS THE MARGIN: the price grows as the cost did —
/// `price × new ÷ old`, rounded once, to the shop's price step.
int priceKeepingMargin({
  required int priceMinor,
  required int oldCostE6,
  required int newCostE6,
  PriceRounding rounding = PriceRounding.none,
}) {
  if (priceMinor <= 0 || oldCostE6 <= 0 || newCostE6 <= 0) return priceMinor;
  final step = rounding.step;
  final value = divRoundHalfUp(
        BigInt.from(priceMinor) * BigInt.from(newCostE6),
        BigInt.from(oldCostE6) * BigInt.from(step),
      ) *
      step;
  return value < step ? step : value;
}

/// [costE6] (millionths) as whole minor units, for a screen.
int minorOfE6(int costE6) =>
    divRoundHalfUp(BigInt.from(costE6), BigInt.from(1000000));

/// What one BASE unit costs (millionths) when a package of
/// [factorThousandths] base units costs [costMinor]; null = [costMinor] is
/// the cost of one base unit itself (app 2.0.5, "Correct the cost").
int unitCostE6From(int costMinor, {int? factorThousandths}) => divRoundHalfUp(
      BigInt.from(costMinor) * BigInt.from(1000000) * BigInt.from(1000),
      BigInt.from(factorThousandths ?? 1000),
    );

/// …and the way back: what a package of [factorThousandths] costs.
int packageCostMinorOf(int costE6, {int? factorThousandths}) => divRoundHalfUp(
      BigInt.from(costE6) * BigInt.from(factorThousandths ?? 1000),
      BigInt.from(1000000) * BigInt.from(1000),
    );

/// What is left of [priceMinor] after a cost of [costE6], in basis points of
/// the price, across two currencies; null = the price is 0.
int? marginBpOf({
  required int priceMinor,
  required int priceDecimals,
  required RateFraction priceRate,
  required int costE6,
  required int costDecimals,
  required RateFraction costRate,
}) {
  if (priceMinor <= 0) return null;
  BigInt pow10(int exp) => BigInt.from(10).pow(exp);
  // Price and cost over one common denominator.
  final price = BigInt.from(priceMinor) *
      BigInt.from(priceRate.numerator) *
      BigInt.from(costRate.denominator) *
      pow10(costDecimals) *
      BigInt.from(1000000);
  final cost = BigInt.from(costE6) *
      BigInt.from(costRate.numerator) *
      BigInt.from(priceRate.denominator) *
      pow10(priceDecimals);
  final left = (price - cost) * BigInt.from(10000);
  final value = divRoundHalfUp(left.abs(), price);
  return left.isNegative ? -value : value;
}

/// Why a purchase is not received, voided or returned from.
enum PurchaseBlocker {
  alreadyVoided,

  /// Something of it went back to the supplier already.
  hasReturns,

  /// More than what is left of a line.
  tooMuch,

  /// Nothing was chosen.
  nothing,

  /// The built-in "cash purchase" is paid on the spot.
  cashMustBePaid,

  /// More "paid now" than the purchase costs.
  paidTooMuch,

  /// The supplier, or a product of it, is not there any more.
  gone,

  /// The currency has no exchange rate yet.
  noRate,

  /// Not everything of it has arrived on this device yet ([PurchaseException
  /// .name]: the device the rest comes from).
  waiting,
}

class PurchaseException implements Exception {
  const PurchaseException(this.why, {this.name});

  final PurchaseBlocker why;

  /// The line, the currency or the device it is about.
  final String? name;

  @override
  String toString() =>
      'PurchaseException(${why.name}${name == null ? '' : ', $name'})';
}
