/// SHIFTS & THE CASH DRAWER (app 1.3.0): the model and its arithmetic. Pure
/// Dart — everything is an integer of minor units of ONE currency; a shift
/// is counted currency by currency and never mixes them.
library;

import 'dart:convert';

import '../../core/format/series_number.dart';
import '../../core/money/exchange.dart';

/// What moved in a shift's drawer in ONE currency.
///
/// EXPECTED CASH = opening + cash sales − cash refunds + cash debt payments
///                 − drawer expenses + cash in − cash out
///
/// - CASH SALES: what each sale of the shift took in money — its total less
///   the part charged to the customer's account. A sale voided IN THE SAME
///   SHIFT took nothing.
/// - CASH REFUNDS: the cash part of every return made in the shift, and the
///   money of every sale of ANOTHER shift (or of no shift) that was voided
///   in this one.
/// - CASH DEBT PAYMENTS: ledger payments by cash recorded in the shift. One
///   that was reversed in the same shift counts nowhere (a slip of the
///   hand); one reversed later stays where it was — a closed shift is
///   never edited — and if money really went back, that is a cash out.
/// - DRAWER EXPENSES: expenses marked "paid from the cash drawer".
/// - CASH IN / CASH OUT: the entries with a reason.
class CashFlow {
  const CashFlow({
    required this.currencyCode,
    this.openingMinor = 0,
    this.salesMinor = 0,
    this.refundsMinor = 0,
    this.paymentsMinor = 0,
    this.expensesMinor = 0,
    this.cashInMinor = 0,
    this.cashOutMinor = 0,
    this.suppliersMinor = 0,
  });

  /// Paid to suppliers out of the drawer, less what they gave back into it
  /// (app 2.0.1; always 0 in a shop that does not enter what it buys).
  final int suppliersMinor;

  final String currencyCode;
  final int openingMinor;
  final int salesMinor;
  final int refundsMinor;
  final int paymentsMinor;
  final int expensesMinor;
  final int cashInMinor;
  final int cashOutMinor;

  /// What should be in the drawer.
  int get expectedMinor =>
      openingMinor +
      salesMinor -
      refundsMinor +
      paymentsMinor -
      expensesMinor +
      cashInMinor -
      cashOutMinor -
      suppliersMinor;

  /// Whether anything at all is on this currency's line.
  bool get isEmpty =>
      openingMinor == 0 &&
      salesMinor == 0 &&
      refundsMinor == 0 &&
      paymentsMinor == 0 &&
      expensesMinor == 0 &&
      cashInMinor == 0 &&
      cashOutMinor == 0 &&
      suppliersMinor == 0;

  CashFlow withOpening(int opening) => CashFlow(
        currencyCode: currencyCode,
        openingMinor: opening,
        salesMinor: salesMinor,
        refundsMinor: refundsMinor,
        paymentsMinor: paymentsMinor,
        expensesMinor: expensesMinor,
        cashInMinor: cashInMinor,
        cashOutMinor: cashOutMinor,
        suppliersMinor: suppliersMinor,
      );
}

/// Over (+) or short (−): what was counted less what was expected.
int overShortMinor({required int countedMinor, required int expectedMinor}) =>
    countedMinor - expectedMinor;

/// The value of a count by denomination: Σ face value × pieces. Faces are
/// in minor units (a 5,000-pound note is 5000 for SYP, a 5-dollar note 500).
int denominationTotalMinor(Map<int, int> pieces) {
  var total = 0;
  for (final MapEntry(key: face, value: count) in pieces.entries) {
    if (face <= 0 || count < 0) {
      throw ArgumentError('a denomination is a positive face and a count >= 0');
    }
    total += face * count;
  }
  return total;
}

/// The banknotes (and coins) offered when a currency is counted by
/// denomination, largest first, in MINOR units — until the shop edits the
/// list (the `cash_denominations` setting). A currency without a list is
/// counted as one amount.
const Map<String, List<int>> defaultDenominations = {
  'SYP': [5000, 2000, 1000, 500, 200, 100, 50],
  'TRY': [20000, 10000, 5000, 2000, 1000, 500, 100, 50, 25, 10],
  'USD': [10000, 5000, 2000, 1000, 500, 200, 100, 25, 10, 5, 1],
};

/// The stored form of the denominations setting: a JSON object of currency
/// code → list of faces (minor units). Unknown shapes fall back to
/// [defaultDenominations].
Map<String, List<int>> decodeDenominations(String? stored) {
  if (stored == null || stored.isEmpty) return defaultDenominations;
  try {
    final decoded = jsonDecode(stored);
    if (decoded is! Map) return defaultDenominations;
    final out = <String, List<int>>{};
    for (final MapEntry(key: code, value: faces) in decoded.entries) {
      if (code is! String || faces is! List) continue;
      final list = <int>{
        for (final face in faces)
          if (face is int && face > 0) face,
      }.toList()
        ..sort((a, b) => b.compareTo(a));
      out[code] = list;
    }
    return out;
  } on FormatException {
    return defaultDenominations;
  }
}

String encodeDenominations(Map<String, List<int>> denominations) =>
    jsonEncode(denominations);

/// A count as it is stored on a shift's currency row: face → pieces.
Map<int, int>? decodeCount(String? stored) {
  if (stored == null || stored.isEmpty) return null;
  try {
    final decoded = jsonDecode(stored);
    if (decoded is! Map) return null;
    return {
      for (final MapEntry(key: face, value: count) in decoded.entries)
        if (int.tryParse('$face') != null && count is int)
          int.parse('$face'): count,
    };
  } on FormatException {
    return null;
  }
}

String? encodeCount(Map<int, int>? pieces) => pieces == null || pieces.isEmpty
    ? null
    : jsonEncode({
        for (final MapEntry(key: face, value: count) in pieces.entries)
          '$face': count,
      });

/// One currency of a shift: its float, and — once the shift is closed — the
/// snapshot of what moved, what was expected and what was counted.
class ShiftCash {
  const ShiftCash({
    required this.flow,
    this.countedMinor,
    this.denominations,
    this.rate,
    this.differenceBaseMinor,
  });

  /// Live while the shift is open; the stored snapshot once it is closed.
  final CashFlow flow;

  /// Null while the shift is open.
  final int? countedMinor;

  /// The count by denomination (face → pieces), when it was made that way.
  final Map<int, int>? denominations;

  /// The currency's rate when the shift was closed.
  final RateFraction? rate;

  /// [differenceMinor] in the base currency at [rate].
  final int? differenceBaseMinor;

  String get currencyCode => flow.currencyCode;
  int get expectedMinor => flow.expectedMinor;

  /// Over (+) / short (−); null while the shift is open.
  int? get differenceMinor => countedMinor == null
      ? null
      : overShortMinor(
          countedMinor: countedMinor!,
          expectedMinor: flow.expectedMinor,
        );
}

/// What was counted in one currency at closing.
class ShiftCount {
  const ShiftCount({
    required this.currencyCode,
    required this.countedMinor,
    this.denominations,
  });

  /// A count made note by note.
  factory ShiftCount.byDenomination(
    String currencyCode,
    Map<int, int> pieces,
  ) =>
      ShiftCount(
        currencyCode: currencyCode,
        countedMinor: denominationTotalMinor(pieces),
        denominations: {
          for (final entry in pieces.entries)
            if (entry.value > 0) entry.key: entry.value,
        },
      );

  final String currencyCode;
  final int countedMinor;
  final Map<int, int>? denominations;
}

/// The figures of a shift for its report (all in the base currency), stored
/// as JSON when it is closed.
class ShiftSummary {
  const ShiftSummary({
    this.invoiceCount = 0,
    this.salesBaseMinor = 0,
    this.creditSalesBaseMinor = 0,
    this.discountBaseMinor = 0,
    this.returnCount = 0,
    this.returnsBaseMinor = 0,
    this.voidCount = 0,
    this.voidsBaseMinor = 0,
    this.paymentCount = 0,
    this.paymentsBaseMinor = 0,
    this.expenseCount = 0,
    this.expensesBaseMinor = 0,
  });

  /// Sales saved in the shift and not voided: how many, their totals, the
  /// part of them charged to customers' accounts, the discounts given.
  final int invoiceCount;
  final int salesBaseMinor;
  final int creditSalesBaseMinor;
  final int discountBaseMinor;

  /// Returns made in the shift (whatever way the refund went).
  final int returnCount;
  final int returnsBaseMinor;

  /// Invoices voided in the shift.
  final int voidCount;
  final int voidsBaseMinor;

  /// Debt payments recorded in the shift, by any method.
  final int paymentCount;
  final int paymentsBaseMinor;

  /// Expenses recorded in the shift, from the drawer or not.
  final int expenseCount;
  final int expensesBaseMinor;

  Map<String, Object?> toJson() => {
        'invoices': invoiceCount,
        'sales': salesBaseMinor,
        'credit_sales': creditSalesBaseMinor,
        'discounts': discountBaseMinor,
        'returns': returnCount,
        'returns_total': returnsBaseMinor,
        'voids': voidCount,
        'voids_total': voidsBaseMinor,
        'payments': paymentCount,
        'payments_total': paymentsBaseMinor,
        'expenses': expenseCount,
        'expenses_total': expensesBaseMinor,
      };

  String encode() => jsonEncode(toJson());

  static ShiftSummary? decode(String? stored) {
    if (stored == null || stored.isEmpty) return null;
    try {
      final decoded = jsonDecode(stored);
      if (decoded is! Map) return null;
      int n(String key) => decoded[key] is int ? decoded[key] as int : 0;
      return ShiftSummary(
        invoiceCount: n('invoices'),
        salesBaseMinor: n('sales'),
        creditSalesBaseMinor: n('credit_sales'),
        discountBaseMinor: n('discounts'),
        returnCount: n('returns'),
        returnsBaseMinor: n('returns_total'),
        voidCount: n('voids'),
        voidsBaseMinor: n('voids_total'),
        paymentCount: n('payments'),
        paymentsBaseMinor: n('payments_total'),
        expenseCount: n('expenses'),
        expensesBaseMinor: n('expenses_total'),
      );
    } on FormatException {
      return null;
    }
  }
}

/// A cash movement of a shift.
enum CashMovementKind {
  /// Money put into the drawer during the shift.
  cashIn('IN'),

  /// Money taken out of the drawer during the shift.
  cashOut('OUT'),

  /// A correction of a CLOSED shift (signed: + = there was more).
  adjustment('ADJUSTMENT');

  const CashMovementKind(this.db);

  final String db;

  static CashMovementKind fromDb(String? value) => switch (value) {
        'OUT' => cashOut,
        'ADJUSTMENT' => adjustment,
        _ => cashIn,
      };
}

class CashMovement {
  const CashMovement({
    this.id,
    required this.shiftId,
    required this.kind,
    required this.amountMinor,
    required this.currencyCode,
    required this.reason,
    required this.createdAt,
    this.userName,
    this.createdByUserId,
    this.approvedByUserId,
  });

  final int? id;
  final int shiftId;
  final CashMovementKind kind;

  /// Positive for cash in / out; signed for an adjustment.
  final int amountMinor;
  final String currencyCode;
  final String reason;
  final DateTime createdAt;
  final String? userName;
  final int? createdByUserId;
  final int? approvedByUserId;

  factory CashMovement.fromMap(Map<String, Object?> row) => CashMovement(
        id: row['id'] as int?,
        shiftId: row['shift_id'] as int,
        kind: CashMovementKind.fromDb(row['kind'] as String?),
        amountMinor: row['amount_minor'] as int,
        currencyCode: row['currency_code'] as String,
        reason: (row['reason'] as String?) ?? '',
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          row['created_at'] as int,
          isUtc: true,
        ),
        userName: row['user_name'] as String?,
        createdByUserId: row['created_by_user_id'] as int?,
        approvedByUserId: row['approved_by_user_id'] as int?,
      );
}

/// A shift: one user's time at the drawer on one device.
class Shift {
  const Shift({
    required this.id,
    required this.shiftNo,
    this.seriesPrefix,
    this.userId,
    this.userName,
    required this.openedDeviceId,
    required this.openedAt,
    this.closedAt,
    this.closedByUserId,
    this.closedByName,
    this.blindClose = false,
    required this.baseCurrencyCode,
    this.note,
    this.summary,
    this.differenceBaseMinor,
    this.adjustmentsBaseMinor = 0,
    this.cash = const [],
    this.movements = const [],
  });

  final int id;
  final int shiftNo;
  final String? seriesPrefix;

  /// Null in a shop without users.
  final int? userId;
  final String? userName;
  final String openedDeviceId;
  final DateTime openedAt;
  final DateTime? closedAt;
  final int? closedByUserId;
  final String? closedByName;

  /// Closed without the expected amounts on screen.
  final bool blindClose;
  final String baseCurrencyCode;
  final String? note;

  /// Null while the shift is open.
  final ShiftSummary? summary;

  /// Every currency's over/short at closing, in base. Adjustments made
  /// later are NOT in it: see [adjustedDifferenceBaseMinor].
  final int? differenceBaseMinor;

  /// The adjustments made after closing, added up in base (each at the rate
  /// its currency had when the shift was closed).
  final int adjustmentsBaseMinor;

  /// Over/short as it stands today: at closing, plus the adjustments. Null
  /// while the shift is open.
  int? get adjustedDifferenceBaseMinor => differenceBaseMinor == null
      ? null
      : differenceBaseMinor! + adjustmentsBaseMinor;

  /// One line per currency, the base currency first.
  final List<ShiftCash> cash;

  /// Cash in, cash out and adjustments, oldest first.
  final List<CashMovement> movements;

  bool get isOpen => closedAt == null;

  /// THE NUMBER A PERSON SEES (app 1.4.0): the shift's number in its
  /// device's own series. [shiftNo] is the number it is stored under —
  /// the same one on a shop's first device.
  int get seriesNo => seriesNumberOf(shiftNo);

  /// "12", or "B-12" on a device with a number prefix.
  String get displayNo => seriesPrefix == null || seriesPrefix!.isEmpty
      ? '$seriesNo'
      : '$seriesPrefix-$seriesNo';

  Iterable<CashMovement> get adjustments =>
      movements.where((m) => m.kind == CashMovementKind.adjustment);

  /// The adjustments of [currencyCode], added up (signed).
  int adjustmentMinor(String currencyCode) => adjustments
      .where((m) => m.currencyCode == currencyCode)
      .fold(0, (sum, m) => sum + m.amountMinor);

  static Shift fromMap(
    Map<String, Object?> row, {
    int adjustmentsBaseMinor = 0,
    List<ShiftCash> cash = const [],
    List<CashMovement> movements = const [],
  }) {
    DateTime? at(Object? ms) => ms == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(ms as int, isUtc: true);
    return Shift(
      id: row['id'] as int,
      shiftNo: row['shift_no'] as int,
      seriesPrefix: shownPrefixOf(
        row['series_prefix'] as String?,
        row['shift_no'] as int?,
      ),
      userId: row['user_id'] as int?,
      userName: row['user_name'] as String?,
      openedDeviceId: row['opened_device_id'] as String,
      openedAt: at(row['opened_at'])!,
      closedAt: at(row['closed_at']),
      closedByUserId: row['closed_by_user_id'] as int?,
      closedByName: row['closed_by_name'] as String?,
      blindClose: (row['blind_close'] as int?) == 1,
      baseCurrencyCode: row['base_currency_code'] as String,
      note: row['note'] as String?,
      summary: ShiftSummary.decode(row['summary'] as String?),
      differenceBaseMinor: row['difference_base_minor'] as int?,
      adjustmentsBaseMinor: adjustmentsBaseMinor,
      cash: cash,
      movements: movements,
    );
  }
}

/// What the shop does about a sale with no shift open (while "Use shifts"
/// is on).
enum NoShiftRule {
  /// Offer to open one when the sale screen opens; selling goes on either
  /// way.
  prompt('PROMPT'),

  /// No sale is saved without an open shift.
  forbid('FORBID');

  const NoShiftRule(this.db);

  final String db;

  static NoShiftRule fromDb(String? value) =>
      value == forbid.db ? forbid : prompt;
}
