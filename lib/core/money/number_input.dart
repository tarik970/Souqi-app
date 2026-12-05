/// HOW A TYPED NUMBER IS READ (app 1.1.1) — the one rule for every text
/// field of the app: amounts, quantities, exchange rates.
///
/// Pure Dart. The only thing it asks is which number format the screens
/// use ([RegionFormats.inputStyle]), and only for rule 5.
library;

import '../format/region_format.dart';
import '../utils/normalize.dart';

final _groupedShape = RegExp(r'^[1-9][0-9]{0,2}(?:[.,][0-9]{3})+$');
// Space, no-break space, narrow no-break space (what a pasted "1 250,50"
// may carry). Written as escapes: an invisible literal is a trap.
final _spaces = RegExp(r'[\s\u00A0\u202F]');

/// What the seller TYPED, as a plain decimal ("1250.50"), or null when it
/// is not a number.
///
/// THE RULE — one answer for every text, tested in
/// test/core/number_input_test.dart:
///
/// 1. Arabic-Indic and Persian digits are read as 0-9; spaces are ignored;
///    '٫' is always the decimal separator and '٬' always a thousands
///    separator (they mean nothing else).
/// 2. BOTH '.' and ',' in the text: the one that comes LAST is the decimal
///    separator, the other one groups thousands — "1.250,50" and "1,250.50"
///    are both 1250.50.
/// 3. ONE kind of separator, MORE THAN ONCE: it groups thousands —
///    "1.250.000" and "1,250,000" are 1250000.
/// 4. ONE separator, ONCE: it is the decimal separator — "1250.50",
///    "1250,50", "0,5", ".5" — whichever of the two it is, so the dot key of
///    a number keyboard always works.
/// 5. THE ONE EXCEPTION to 4, and the only place the number format is
///    asked: in a 1.250,50 app (Turkish), a single DOT followed by exactly
///    three digits and preceded by one to three ("1.250", "12.500",
///    "125.000") is how that format writes thousands, so it is one: 1250.
///    A comma there is always the decimal separator ("1,250" = 1.25), and
///    in a 1,250.50 app (Arabic, English) both stay decimal separators, as
///    they always were — a comma is the decimal key of many Arabic
///    keyboards.
///
/// Thousands must be real groups (one to three digits, then threes), or the
/// text is refused: "1.25,0", "12,34.5" are not numbers.
String? typedNumberToPlain(String input) {
  var s = normalizeDigits(input.trim()).replaceAll(_spaces, '');
  if (s.isEmpty) return null;
  // The Arabic separators are unambiguous: fold them into the two generic
  // roles before the rule looks at dots and commas.
  final arabicDecimal = s.contains('٫');
  final arabicGroup = s.contains('٬');
  if (arabicDecimal || arabicGroup) {
    if (s.contains('.') || s.contains(',')) return null;
    if ('٫'.allMatches(s).length > 1) return null;
    // Groups first (as ','), then the decimal mark (as '.').
    s = s.replaceAll('٬', ',').replaceAll('٫', '.');
    if (!arabicDecimal) {
      // Only thousands: must be real groups.
      return _groupedShape.hasMatch(s) ? s.replaceAll(',', '') : null;
    }
    return _withSeparators(s, decimal: '.', group: ',');
  }

  final dots = '.'.allMatches(s).length;
  final commas = ','.allMatches(s).length;
  if (dots > 0 && commas > 0) {
    // Rule 2: the last one is the decimal separator.
    final decimal = s.lastIndexOf('.') > s.lastIndexOf(',') ? '.' : ',';
    return _withSeparators(
      s,
      decimal: decimal,
      group: decimal == '.' ? ',' : '.',
    );
  }
  if (dots + commas == 0) return s;
  final separator = dots > 0 ? '.' : ',';
  if (dots + commas > 1) {
    // Rule 3: thousands.
    return _groupedShape.hasMatch(s) ? s.replaceAll(separator, '') : null;
  }
  // Rule 5: the thousands dot of a 1.250,50 app.
  if (separator == '.' &&
      RegionFormats.inputStyle == NumberStyle.dotComma &&
      _groupedShape.hasMatch(s)) {
    return s.replaceAll('.', '');
  }
  // Rule 4: the decimal separator.
  return s.replaceAll(',', '.');
}

/// [s] with [decimal] as its (single) decimal separator and [group]
/// between the thousands before it, as a plain decimal; null when the
/// thousands are not real groups or the decimal separator is not single.
String? _withSeparators(
  String s, {
  required String decimal,
  required String group,
}) {
  final at = s.indexOf(decimal);
  if (at != s.lastIndexOf(decimal)) return null;
  final whole = at < 0 ? s : s.substring(0, at);
  final frac = at < 0 ? '' : s.substring(at + 1);
  if (frac.contains(group)) return null;
  if (whole.contains(group) &&
      !_groupedShape.hasMatch(whole.replaceAll(group, ','))) {
    return null;
  }
  final plainWhole = whole.replaceAll(group, '');
  return at < 0 ? plainWhole : '$plainWhole.$frac';
}
