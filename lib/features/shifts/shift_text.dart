import '../../core/format/region_format.dart';
import '../../core/money/money_format.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/shift.dart';
import '../../l10n/generated/app_localizations.dart';

/// The words and figures of a shift — what the screens, the Z-report on the
/// receipt strip and the one on A4 all say, decided in one place. Pure: no
/// widgets, no database.

/// One "label ... value" line. [strong]: a line the eye should land on.
typedef ShiftLine = ({String label, String value, bool strong});

/// How an amount of a currency is written: by the screens with the
/// currency's symbol, by a paper as its settings say.
typedef ShiftMoney = String Function(int minor, String currencyCode);

/// The money of the SCREENS: "1,250 ل.س" — the symbol, or the code of a
/// currency that has none (or is unknown today).
ShiftMoney screenMoney(Map<String, Currency> currencies, String language) =>
    (minor, code) {
      final currency = currencies[code];
      final symbol = currency == null || currency.symbol.isEmpty
          ? code
          : currency.symbol;
      return formatMinor(
        minor,
        decimals: currency?.decimalPlaces ?? 0,
        locale: language,
        symbol: symbol,
      );
    };

/// "14:35", in the digits of [language].
String shiftClock(DateTime moment, String language) {
  final local = moment.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return localizeDigitShapes('${two(local.hour)}:${two(local.minute)}', language);
}

/// The date and time of [moment] as the papers write it.
String shiftMoment(DateTime moment, String language) => localizeDigitShapes(
      paperDateTime(moment.toLocal(), language: language),
      language,
    );

/// "14:35" for a moment of [now]'s day, the date with the time otherwise.
String shiftSince(DateTime moment, DateTime now, String language) {
  final a = moment.toLocal();
  final b = now.toLocal();
  final sameDay = a.year == b.year && a.month == b.month && a.day == b.day;
  return sameDay ? shiftClock(moment, language) : shiftMoment(moment, language);
}

class ShiftWords {
  ShiftWords(this.l10n, {required this.language, required this.money});

  final AppLocalizations l10n;
  final String language;
  final ShiftMoney money;

  String count(int value) => formatMinor(value, decimals: 0, locale: language);

  /// "Shift 12" / "Shift B-12".
  String number(Shift shift) =>
      l10n.shiftNumber(localizeDigitShapes(shift.displayNo, language));

  /// Whose shift it is: the user's name, or the shop's own word for a shift
  /// from before it had users.
  String owner(Shift shift) {
    final name = shift.userName?.trim() ?? '';
    return name.isEmpty ? l10n.shiftNoUser : name;
  }

  /// "Over 500", "Short 500" or "Exact".
  String difference(int minor, String currencyCode) => minor == 0
      ? l10n.shiftExact
      : minor > 0
          ? l10n.shiftOver(money(minor, currencyCode))
          : l10n.shiftShort(money(-minor, currencyCode));

  /// What moved in one currency, line by line, down to the expected cash. A
  /// part that is zero is left out — but for the opening cash and the cash
  /// sales, which a drawer always has.
  List<ShiftLine> flow(CashFlow flow) {
    final code = flow.currencyCode;
    ShiftLine line(String label, int minor, {bool strong = false}) =>
        (label: label, value: money(minor, code), strong: strong);
    return [
      line(l10n.shiftOpeningCash, flow.openingMinor),
      line(l10n.dailySummaryCashSales, flow.salesMinor),
      if (flow.refundsMinor != 0)
        line(l10n.dailySummaryCashRefunds, -flow.refundsMinor),
      if (flow.paymentsMinor != 0)
        line(l10n.dailySummaryCashPayments, flow.paymentsMinor),
      if (flow.expensesMinor != 0)
        line(l10n.dailySummaryCashExpenses, -flow.expensesMinor),
      if (flow.cashInMinor != 0) line(l10n.shiftCashIn, flow.cashInMinor),
      if (flow.cashOutMinor != 0) line(l10n.shiftCashOut, -flow.cashOutMinor),
      line(l10n.shiftExpected, flow.expectedMinor, strong: true),
    ];
  }

  /// Counted and over/short of a CLOSED shift's currency; nothing while it
  /// is open.
  List<ShiftLine> counted(ShiftCash cash) {
    final counted = cash.countedMinor;
    final difference = cash.differenceMinor;
    if (counted == null || difference == null) return const [];
    return [
      (
        label: l10n.shiftCounted,
        value: money(counted, cash.currencyCode),
        strong: false,
      ),
      (
        label: l10n.shiftDifference,
        value: this.difference(difference, cash.currencyCode),
        strong: true,
      ),
    ];
  }

  /// The count by notes: "5,000 × 3" → its value, largest face first.
  List<ShiftLine> denominations(ShiftCash cash) {
    final pieces = cash.denominations;
    if (pieces == null || pieces.isEmpty) return const [];
    final faces = pieces.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final face in faces)
        if ((pieces[face] ?? 0) > 0)
          (
            label: '${money(face, cash.currencyCode)} × '
                '${count(pieces[face]!)}',
            value: money(face * pieces[face]!, cash.currencyCode),
            strong: false,
          ),
    ];
  }

  /// "Returns (3)".
  String _counted(String label, int n) =>
      l10n.shiftReportWithCount(label, count(n));

  /// The figures of the shift's report, in the base currency. A line with
  /// nothing in it is left out — but for the invoices and the sales.
  List<ShiftLine> summary(ShiftSummary summary, String baseCode) {
    ShiftLine line(String label, int minor) =>
        (label: label, value: money(minor, baseCode), strong: false);
    return [
      (
        label: l10n.dailySummaryInvoices,
        value: count(summary.invoiceCount),
        strong: false,
      ),
      line(l10n.dailySummarySales, summary.salesBaseMinor),
      if (summary.creditSalesBaseMinor != 0)
        line(l10n.shiftReportCreditSales, summary.creditSalesBaseMinor),
      if (summary.discountBaseMinor != 0)
        line(l10n.shiftReportDiscounts, summary.discountBaseMinor),
      if (summary.returnCount > 0)
        line(
          _counted(l10n.dailySummaryReturns, summary.returnCount),
          summary.returnsBaseMinor,
        ),
      if (summary.voidCount > 0)
        line(
          _counted(l10n.shiftReportVoids, summary.voidCount),
          summary.voidsBaseMinor,
        ),
      if (summary.paymentCount > 0)
        line(
          _counted(l10n.shiftReportPayments, summary.paymentCount),
          summary.paymentsBaseMinor,
        ),
      if (summary.expenseCount > 0)
        line(
          _counted(l10n.dailySummaryExpenses, summary.expenseCount),
          summary.expensesBaseMinor,
        ),
    ];
  }

  /// What a cash movement is called.
  String movementKind(CashMovementKind kind) => switch (kind) {
        CashMovementKind.cashIn => l10n.shiftCashIn,
        CashMovementKind.cashOut => l10n.shiftCashOut,
        CashMovementKind.adjustment => l10n.shiftAdjustAction,
      };

  /// A movement's amount with its sign: cash out is money that left.
  String movementAmount(CashMovement move) => money(
        move.kind == CashMovementKind.cashOut
            ? -move.amountMinor
            : move.amountMinor,
        move.currencyCode,
      );

  /// The over/short of the whole shift in base, as it stands today, in
  /// words; null while the shift is open.
  String? totalDifference(Shift shift) {
    final difference = shift.adjustedDifferenceBaseMinor;
    return difference == null
        ? null
        : this.difference(difference, shift.baseCurrencyCode);
  }
}
