/// Locale-aware display formatting and parsing of money amounts.
/// Display only — all arithmetic stays in integer minor units.
///
/// HOW A NUMBER IS WRITTEN is decided in ONE place, `RegionFormats`
/// (lib/core/format/region_format.dart): by the language of the text —
/// 1,250.50 in Arabic and English, 1.250,50 in Turkish — or by the format
/// the shop chose for everything. Every function here that takes a `locale`
/// asks it; nothing in the app builds a `NumberFormat` of its own.
///
/// WHAT THE SELLER TYPES is read by [parseAmountMinor] — see its comment
/// for the rule. Two kinds of text must never be confused:
///
/// - TYPED text: a text field. Prefilled with the `*ToInputText` functions
///   (the decimal separator of the screens), read with [parseAmountMinor] /
///   [parseQuantityThousandths] / `parseRateFraction`.
/// - PLAIN text: the buffer of the app's own number pad, a cell of the
///   Excel report. Always ASCII digits and '.', never grouped: written by
///   the `*ToPlainText` functions, read with [parsePlainAmountMinor] /
///   [parsePlainQuantityThousandths].
library;

import '../format/region_format.dart';
import 'exchange.dart';
import 'number_input.dart';

export 'number_input.dart';

int _pow10(int exp) {
  var v = 1;
  for (var i = 0; i < exp; i++) {
    v *= 10;
  }
  return v;
}

/// [asciiDigits] in the digit shapes of [symbols].
String _digits(String asciiDigits, NumberSymbols symbols) {
  final zero = symbols.zeroDigit;
  if (zero == 0x30) return asciiDigits;
  return String.fromCharCodes(
    asciiDigits.codeUnits.map((c) => zero + (c - 0x30)),
  );
}

/// A whole number (ASCII digits, no sign) with its thousands grouped.
String _grouped(String asciiDigits, NumberSymbols symbols) {
  if (asciiDigits.length <= 3) return _digits(asciiDigits, symbols);
  final out = StringBuffer();
  final head = asciiDigits.length % 3;
  if (head > 0) out.write(_digits(asciiDigits.substring(0, head), symbols));
  for (var i = head; i < asciiDigits.length; i += 3) {
    if (out.isNotEmpty) out.write(symbols.group);
    out.write(_digits(asciiDigits.substring(i, i + 3), symbols));
  }
  return out.toString();
}

/// Formats [minor] minor units as a localized number with [decimals]
/// fraction digits (grouping, decimal separator and digit shapes follow
/// [locale] and the shop's number format: "1,250.50", "1.250,50").
String formatMinor(
  int minor, {
  required int decimals,
  required String locale,
  String symbol = '',
}) {
  final s = RegionFormats.symbolsFor(locale);
  final p = _pow10(decimals);
  final abs = minor.abs();
  var text = _grouped('${abs ~/ p}', s);
  if (decimals > 0) {
    final frac = (abs % p).toString().padLeft(decimals, '0');
    text = '$text${s.decimal}${_digits(frac, s)}';
  }
  if (minor < 0) {
    text = '${s.minus}$text';
  }
  return symbol.isEmpty ? text : '$text $symbol';
}

/// Replaces the ASCII digits in [text] with [locale]'s digit shapes and the
/// '.' with its decimal separator. For on-screen keypads and the text the
/// user is typing into them — display only.
String localizeDigits(String text, String locale) {
  final s = RegionFormats.symbolsFor(locale);
  final out = StringBuffer();
  for (final char in text.split('')) {
    if (char == '.') {
      out.write(s.decimal);
    } else if (char.codeUnitAt(0) >= 0x30 && char.codeUnitAt(0) <= 0x39) {
      out.write(_digits(char, s));
    } else {
      out.write(char);
    }
  }
  return out.toString();
}

/// [text] with its ASCII digits in [locale]'s digit shapes and NOTHING else
/// touched — for a date, a number of an invoice, a phone: text whose dots
/// are not decimal points ("31.12.2026" must not become "31,12,2026").
String localizeDigitShapes(String text, String locale) {
  final s = RegionFormats.symbolsFor(locale);
  if (s.zeroDigit == 0x30) return text;
  return String.fromCharCodes(text.codeUnits.map(
    (c) => c >= 0x30 && c <= 0x39 ? s.zeroDigit + (c - 0x30) : c,
  ));
}

/// The number a keypad buffer holds ("1250000", "20.", "9999.99"), shown the
/// way the locale writes numbers: thousands grouped, its digit shapes and
/// decimal separator ("1,250,000", "20.", "9,999.99"). What was typed after
/// the separator is kept as typed — a trailing "." or "0" is the seller
/// still typing. Display only.
String formatTypedNumber(String plain, String locale) {
  final dot = plain.indexOf('.');
  final whole = dot < 0 ? plain : plain.substring(0, dot);
  final value = int.tryParse(whole);
  if (value == null || value < 0) return localizeDigits(plain, locale);
  final s = RegionFormats.symbolsFor(locale);
  final grouped = _grouped('$value', s);
  if (dot < 0) return grouped;
  return '$grouped${s.decimal}${_digits(plain.substring(dot + 1), s)}';
}

/// The locale's decimal separator, for the keypad's decimal key.
String decimalSeparator(String locale) =>
    RegionFormats.symbolsFor(locale).decimal;

/// Formats a quantity held as INTEGER thousandths (500 → "0.5"), dropping
/// trailing zeros, localized for display.
String formatQuantity(int qtyThousandths, {required String locale}) {
  final s = RegionFormats.symbolsFor(locale);
  final abs = qtyThousandths.abs();
  var frac = (abs % 1000).toString().padLeft(3, '0');
  while (frac.endsWith('0')) {
    frac = frac.substring(0, frac.length - 1);
  }
  var text = _grouped('${abs ~/ 1000}', s);
  if (frac.isNotEmpty) {
    text = '$text${s.decimal}${_digits(frac, s)}';
  }
  return qtyThousandths < 0 ? '${s.minus}$text' : text;
}

/// Plain ASCII text of a quantity for prefilling a keypad buffer ("0.5", "2").
String quantityToPlainText(int qtyThousandths) {
  final sign = qtyThousandths < 0 ? '-' : '';
  final abs = qtyThousandths.abs();
  var frac = (abs % 1000).toString().padLeft(3, '0');
  while (frac.endsWith('0')) {
    frac = frac.substring(0, frac.length - 1);
  }
  return frac.isEmpty ? '$sign${abs ~/ 1000}' : '$sign${abs ~/ 1000}.$frac';
}

/// Parses a user-entered quantity into INTEGER thousandths. Returns null for
/// invalid input or more than 3 decimal places. TYPED text: see
/// [parseAmountMinor] for how separators are read.
int? parseQuantityThousandths(String input) =>
    parseAmountMinor(input, decimals: 3);

/// [parseQuantityThousandths] for a number-pad buffer (PLAIN text).
int? parsePlainQuantityThousandths(String plain) =>
    parsePlainAmountMinor(plain, decimals: 3);

/// The digits of an exact rate after its decimal point, at most twelve,
/// trailing zeros dropped.
String _rateFraction(RateFraction rate) {
  final den = BigInt.from(rate.denominator);
  var rem = BigInt.from(rate.numerator) % den;
  if (rem == BigInt.zero) return '';
  final frac = StringBuffer();
  final ten = BigInt.from(10);
  for (var i = 0; i < 12 && rem != BigInt.zero; i++) {
    rem *= ten;
    frac.write((rem ~/ den).toString());
    rem %= den;
  }
  var digits = frac.toString();
  while (digits.endsWith('0')) {
    digits = digits.substring(0, digits.length - 1);
  }
  return digits;
}

/// Renders an exact rate fraction as the decimal number the user entered
/// ("13000", "0.0000769"), localized. Expanded with exact integer division —
/// rates never go through double.
String formatRateValue(RateFraction rate, {required String locale}) {
  final s = RegionFormats.symbolsFor(locale);
  final whole =
      BigInt.from(rate.numerator) ~/ BigInt.from(rate.denominator);
  final text = _grouped('$whole', s);
  final digits = _rateFraction(rate);
  if (digits.isEmpty) return text;
  return '$text${s.decimal}${_digits(digits, s)}';
}

/// Plain ASCII text of a rate ("13000", "0.5").
String rateToPlainText(RateFraction rate) {
  final whole =
      BigInt.from(rate.numerator) ~/ BigInt.from(rate.denominator);
  final digits = _rateFraction(rate);
  return digits.isEmpty ? '$whole' : '$whole.$digits';
}

/// Plain ASCII text of [minor] ("2.50", "1500"). No grouping, no
/// localization — [formatMinor] is for display, [minorToInputText] for
/// prefilling a text field.
String minorToPlainText(int minor, {required int decimals}) {
  final sign = minor < 0 ? '-' : '';
  final abs = minor.abs();
  final p = _pow10(decimals);
  if (decimals == 0) return '$sign$abs';
  return '$sign${abs ~/ p}.${(abs % p).toString().padLeft(decimals, '0')}';
}

/// [plain] ("2.50") as it is put into a TEXT FIELD: with the decimal
/// separator of the screens ("2,50" in a Turkish-format app), never
/// grouped. What [parseAmountMinor] reads back to exactly the same number —
/// which the plain form would not be: "1.250" (1.25 of a three-decimal
/// currency) typed into a Turkish-format app means 1250.
String plainToInputText(String plain) =>
    RegionFormats.inputStyle == NumberStyle.dotComma
        ? plain.replaceAll('.', ',')
        : plain;

/// [minorToPlainText] for prefilling a text field.
String minorToInputText(int minor, {required int decimals}) =>
    plainToInputText(minorToPlainText(minor, decimals: decimals));

/// [quantityToPlainText] for prefilling a text field.
String quantityToInputText(int qtyThousandths) =>
    plainToInputText(quantityToPlainText(qtyThousandths));

/// [rateToPlainText] for prefilling a text field.
String rateToInputText(RateFraction rate) =>
    plainToInputText(rateToPlainText(rate));

final _plainPattern = RegExp(r'^[0-9]+(\.[0-9]*)?$|^\.[0-9]+$');

/// Minor units from a PLAIN decimal ("1250.5"): ASCII digits, at most one
/// '.', nothing else.
int? _minorFromPlain(String s, int decimals) {
  if (s.isEmpty || !_plainPattern.hasMatch(s)) return null;
  final dot = s.indexOf('.');
  final intPart = dot < 0 ? s : s.substring(0, dot);
  var fracPart = dot < 0 ? '' : s.substring(dot + 1);
  if (fracPart.length > decimals) return null;
  fracPart = fracPart.padRight(decimals, '0');
  final digits = '$intPart$fracPart';
  if (digits.length > 15) return null;
  return int.parse(digits.isEmpty ? '0' : digits);
}

/// Parses a number-pad buffer or another PLAIN number ("1500", "2.50",
/// ".5") into minor units with [decimals] places: the dot is always the
/// decimal point, whatever the number format. Null for anything else.
int? parsePlainAmountMinor(String plain, {required int decimals}) =>
    _minorFromPlain(plain.trim(), decimals);

/// Parses a user-entered amount — "1500", "2.50", "1.250,50", "1,250.50",
/// Arabic-Indic digits, '٫' — into minor units with [decimals] places.
/// Returns null for invalid input or more fraction digits than [decimals].
///
/// How the separators are read is [typedNumberToPlain]'s rule.
int? parseAmountMinor(String input, {required int decimals}) {
  final plain = typedNumberToPlain(input);
  return plain == null ? null : _minorFromPlain(plain, decimals);
}
