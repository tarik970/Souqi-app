/// THE Z REPORT OF SEVERAL SHIFTS (app 1.4.5): one device's shifts of a day
/// or a period added up, or the whole shop's with a line per device. Pure
/// Dart — sums of what each shift wrote down when it was closed, nothing
/// worked out again.
///
/// WHAT IS ADDED UP: CLOSED shifts only. A closed shift's figures are the
/// ones written once at closing (`shift_cash`, `shifts.summary`) and never
/// change; an open shift has none yet — its drawer is still moving, and
/// under blind close its expected cash is not to be seen. So a shift that is
/// still open is LISTED (and counted in [ZTotals.openCount]) and is in no
/// total. The totals of a Z report are therefore exactly the sum of the
/// single shifts' own reports.
///
/// MONEY: every drawer figure is in the minor units of ITS currency and the
/// currencies are never mixed ([ZCash], one per currency). The figures a
/// shift keeps in the shop's base currency (sales, returns, over/short in
/// base) are added up per base currency ([ZBase]) — one line in every shop
/// that never changed its base currency.
library;

import 'shift.dart';

/// One currency of the drawers of several closed shifts, added up.
class ZCash {
  const ZCash({
    required this.flow,
    this.countedMinor = 0,
    this.adjustmentMinor = 0,
  });

  /// What moved, added up; its opening is the sum of the floats.
  final CashFlow flow;

  /// What was counted at closing, added up.
  final int countedMinor;

  /// The adjustments made since, added up (signed).
  final int adjustmentMinor;

  String get currencyCode => flow.currencyCode;
  int get expectedMinor => flow.expectedMinor;

  /// Over (+) / short (−) at closing: the sum of the shifts' differences.
  int get differenceMinor => overShortMinor(
        countedMinor: countedMinor,
        expectedMinor: flow.expectedMinor,
      );

  /// …as it stands today, with the adjustments.
  int get adjustedDifferenceMinor => differenceMinor + adjustmentMinor;

  /// This line as a shift's own (for the words every shift paper uses).
  ShiftCash get asShiftCash => ShiftCash(flow: flow, countedMinor: countedMinor);

  ZCash _plus(ShiftCash line, int adjustment) => ZCash(
        flow: CashFlow(
          currencyCode: flow.currencyCode,
          openingMinor: flow.openingMinor + line.flow.openingMinor,
          salesMinor: flow.salesMinor + line.flow.salesMinor,
          refundsMinor: flow.refundsMinor + line.flow.refundsMinor,
          paymentsMinor: flow.paymentsMinor + line.flow.paymentsMinor,
          expensesMinor: flow.expensesMinor + line.flow.expensesMinor,
          cashInMinor: flow.cashInMinor + line.flow.cashInMinor,
          cashOutMinor: flow.cashOutMinor + line.flow.cashOutMinor,
        ),
        countedMinor: countedMinor + (line.countedMinor ?? 0),
        adjustmentMinor: adjustmentMinor + adjustment,
      );
}

/// What several closed shifts keep in ONE base currency, added up.
class ZBase {
  const ZBase({
    required this.currencyCode,
    this.summary = const ShiftSummary(),
    this.differenceBaseMinor = 0,
    this.adjustmentsBaseMinor = 0,
  });

  final String currencyCode;

  /// Invoices, sales, credit, discounts, returns, voids, payments, expenses.
  final ShiftSummary summary;

  /// Every currency's over/short at closing, in base (each at the rate of
  /// the day its shift was closed).
  final int differenceBaseMinor;

  /// The adjustments made since, in base.
  final int adjustmentsBaseMinor;

  int get adjustedDifferenceBaseMinor =>
      differenceBaseMinor + adjustmentsBaseMinor;

  ZBase _plus(Shift shift) {
    final a = summary;
    final b = shift.summary ?? const ShiftSummary();
    return ZBase(
      currencyCode: currencyCode,
      summary: ShiftSummary(
        invoiceCount: a.invoiceCount + b.invoiceCount,
        salesBaseMinor: a.salesBaseMinor + b.salesBaseMinor,
        creditSalesBaseMinor: a.creditSalesBaseMinor + b.creditSalesBaseMinor,
        discountBaseMinor: a.discountBaseMinor + b.discountBaseMinor,
        returnCount: a.returnCount + b.returnCount,
        returnsBaseMinor: a.returnsBaseMinor + b.returnsBaseMinor,
        voidCount: a.voidCount + b.voidCount,
        voidsBaseMinor: a.voidsBaseMinor + b.voidsBaseMinor,
        paymentCount: a.paymentCount + b.paymentCount,
        paymentsBaseMinor: a.paymentsBaseMinor + b.paymentsBaseMinor,
        expenseCount: a.expenseCount + b.expenseCount,
        expensesBaseMinor: a.expensesBaseMinor + b.expensesBaseMinor,
      ),
      differenceBaseMinor:
          differenceBaseMinor + (shift.differenceBaseMinor ?? 0),
      adjustmentsBaseMinor: adjustmentsBaseMinor + shift.adjustmentsBaseMinor,
    );
  }
}

/// Several shifts added up (see the library comment for what counts).
class ZTotals {
  const ZTotals({
    this.closedCount = 0,
    this.openCount = 0,
    this.cash = const [],
    this.base = const [],
  });

  /// The shifts that are in the totals.
  final int closedCount;

  /// The shifts that are still open: listed, in no total.
  final int openCount;

  /// One line per currency, the base currency first.
  final List<ZCash> cash;

  /// One line per base currency (one, in practice).
  final List<ZBase> base;

  int get shiftCount => closedCount + openCount;

  /// The line of [currencyCode]; null = nothing moved in it.
  ZCash? cashOf(String currencyCode) {
    for (final line in cash) {
      if (line.currencyCode == currencyCode) return line;
    }
    return null;
  }

  /// The base figures in [currencyCode]; null = no closed shift kept any.
  ZBase? baseOf(String currencyCode) {
    for (final line in base) {
      if (line.currencyCode == currencyCode) return line;
    }
    return null;
  }

  factory ZTotals.of(Iterable<Shift> shifts) {
    var closed = 0;
    var open = 0;
    final cash = <String, ZCash>{};
    final base = <String, ZBase>{};
    for (final shift in shifts) {
      if (shift.isOpen) {
        open++;
        continue;
      }
      closed++;
      for (final line in shift.cash) {
        final code = line.currencyCode;
        cash[code] = (cash[code] ?? ZCash(flow: CashFlow(currencyCode: code)))
            ._plus(line, shift.adjustmentMinor(code));
      }
      final baseCode = shift.baseCurrencyCode;
      base[baseCode] =
          (base[baseCode] ?? ZBase(currencyCode: baseCode))._plus(shift);
    }
    final baseCodes = base.keys.toList()..sort();
    final others = [
      for (final code in cash.keys)
        if (!base.containsKey(code)) code,
    ]..sort();
    return ZTotals(
      closedCount: closed,
      openCount: open,
      cash: [
        for (final code in [...baseCodes, ...others])
          if (cash[code] != null) cash[code]!,
      ],
      base: [for (final code in baseCodes) base[code]!],
    );
  }
}

/// One device's part of a Z report.
class ZDevice {
  const ZDevice({required this.deviceNo, required this.totals});

  /// The device's number in its shop (0 = the main device).
  final int deviceNo;
  final ZTotals totals;
}

/// A Z REPORT: the shifts OPENED in a period — one device's, one user's or
/// everybody's — and their sums.
class ZReport {
  ZReport({
    required this.from,
    required this.to,
    required List<Shift> shifts,
    this.deviceNo,
    this.userId,
  })  : shifts = List.unmodifiable(shifts),
        total = ZTotals.of(shifts),
        devices = _byDevice(shifts);

  /// The period: inclusive / exclusive, about when a shift was OPENED.
  final DateTime from;
  final DateTime to;

  /// Only the shifts of that device (0 = the main device); null = every
  /// device's.
  final int? deviceNo;

  /// Only that user's shifts (0 = the shifts without a user); null =
  /// everybody's.
  final int? userId;

  /// Every shift of the report, open and closed, newest first.
  final List<Shift> shifts;

  /// All of them added up.
  final ZTotals total;

  /// The same per device, by device number — one entry per device that has
  /// a shift in the report.
  final List<ZDevice> devices;

  bool get isEmpty => shifts.isEmpty;

  /// The device a shift belongs to (`opened_device_id` is its number as
  /// text).
  static int deviceOf(Shift shift) => int.tryParse(shift.openedDeviceId) ?? 0;

  static List<ZDevice> _byDevice(List<Shift> shifts) {
    final groups = <int, List<Shift>>{};
    for (final shift in shifts) {
      groups.putIfAbsent(deviceOf(shift), () => []).add(shift);
    }
    final numbers = groups.keys.toList()..sort();
    return List.unmodifiable([
      for (final number in numbers)
        ZDevice(deviceNo: number, totals: ZTotals.of(groups[number]!)),
    ]);
  }
}
