/// THE BARCODE NORMALIZER — the one form a barcode is stored, compared and
/// looked up in, wherever it comes from: the camera, a hardware scanner (a
/// keyboard that types the code), the product form, the sale search box,
/// and the database's unique index on `products.barcode`.
///
/// Why it exists: the same packet of biscuits can reach the app spelled in
/// several ways. The camera may report a UPC-A code as its 12 digits one day
/// and as the 13-digit EAN-13 form (the same digits after a leading 0) the
/// next; a scanner may type a UPC-E code as its 8 digits or expanded; a
/// keyboard may add an invisible direction mark or Arabic-Indic digits.
/// Stored as read, each spelling was "a different barcode" and the shop was
/// asked for the product's name again.
///
/// Pure Dart, no Flutter: unit-tested in test/core/barcode_test.dart.
library;

import 'normalize.dart';

/// The symbologies the camera is allowed to read (retail codes and QR).
/// Independent of the scanner package so this file stays pure.
enum BarcodeSymbology { ean13, ean8, upcA, upcE, code128, code39, itf, qr }

/// Code units dropped from a barcode: C0/C1 control characters (a scanner's
/// GS separator, CR/LF/TAB, NUL), the invisible format characters keyboards
/// and copy-paste insert (zero-width space and joiners, LRM/RLM, direction
/// embeddings and isolates, word joiner, BOM, soft hyphen), every kind of
/// space, and dashes — the separators [normalizeCode] always removed, so
/// barcodes stored by earlier versions keep their form.
bool _isNoise(int c) =>
    c <= 0x20 ||
    (c >= 0x7F && c <= 0xA0) ||
    c == 0xAD ||
    c == 0x1680 ||
    (c >= 0x2000 && c <= 0x200F) ||
    (c >= 0x2010 && c <= 0x2015) || // the dashes
    (c >= 0x2028 && c <= 0x202F) ||
    (c >= 0x205F && c <= 0x206F) ||
    c == 0x3000 ||
    c == 0xFEFF ||
    c == 0x2D; // '-'

final _allDigits = RegExp(r'^[0-9]+$');

/// Trimmed, without spaces, dashes, control or invisible characters, with
/// Arabic-Indic digits as 0-9 and letters upper-cased (Code 39 knows only
/// capitals; a typed "abc" is the same label). Nothing else is changed.
String cleanBarcode(String raw) {
  final digits = normalizeDigits(raw);
  final out = StringBuffer();
  for (final c in digits.codeUnits) {
    if (!_isNoise(c)) out.writeCharCode(c);
  }
  return out.toString().toUpperCase();
}

/// The GS1 mod-10 check: the last digit of an EAN-8, UPC-A, EAN-13 or
/// GTIN-14 is computed from the others (weights 3 and 1 from the right).
bool hasValidGtinCheckDigit(String digits) {
  if (digits.length < 2 || !_allDigits.hasMatch(digits)) return false;
  return gtinCheckDigit(digits.substring(0, digits.length - 1)) ==
      digits.codeUnitAt(digits.length - 1) - 0x30;
}

/// The check digit that completes [body] (all digits, without its check).
int gtinCheckDigit(String body) {
  var sum = 0;
  var weight = 3;
  for (var i = body.length - 1; i >= 0; i--) {
    sum += (body.codeUnitAt(i) - 0x30) * weight;
    weight = weight == 3 ? 1 : 3;
  }
  return (10 - sum % 10) % 10;
}

/// The 12-digit UPC-A a UPC-E code stands for, or null when [upcE] is not
/// one: 8 digits (number system 0 or 1, six data digits, the check digit of
/// the expanded code) whose check digit is right.
String? expandUpcE(String upcE) {
  if (upcE.length != 8 || !_allDigits.hasMatch(upcE)) return null;
  final system = upcE[0];
  if (system != '0' && system != '1') return null;
  final d = upcE.substring(1, 7);
  final last = d[5];
  final String manufacturer;
  final String product;
  switch (last) {
    case '0' || '1' || '2':
      manufacturer = '${d.substring(0, 2)}${last}00';
      product = '00${d.substring(2, 5)}';
    case '3':
      manufacturer = '${d.substring(0, 3)}00';
      product = '000${d.substring(3, 5)}';
    case '4':
      manufacturer = '${d.substring(0, 4)}0';
      product = '0000${d[4]}';
    default:
      manufacturer = d.substring(0, 5);
      product = '0000$last';
  }
  final body = '$system$manufacturer$product';
  final upcA = '$body${gtinCheckDigit(body)}';
  return upcA[11] == upcE[7] ? upcA : null;
}

/// The 8-digit UPC-E form of a 12-digit UPC-A, or null when it has none
/// (only some number-system 0 and 1 codes can be written short).
String? compressUpcA(String upcA) {
  if (upcA.length != 12 || !hasValidGtinCheckDigit(upcA)) return null;
  final system = upcA[0];
  if (system != '0' && system != '1') return null;
  final m = upcA.substring(1, 6);
  final p = upcA.substring(6, 11);
  final check = upcA[11];
  final candidates = <String>[
    // Manufacturer X X {0,1,2} 0 0, product 0 0 X X X.
    if (m.endsWith('00') && '012'.contains(m[2]) && p.startsWith('00'))
      '${m.substring(0, 2)}${p.substring(2)}${m[2]}',
    // Manufacturer X X X 0 0, product 0 0 0 X X.
    if (m.endsWith('00') && p.startsWith('000'))
      '${m.substring(0, 3)}${p.substring(3)}3',
    // Manufacturer X X X X 0, product 0 0 0 0 X.
    if (m.endsWith('0') && p.startsWith('0000'))
      '${m.substring(0, 4)}${p[4]}4',
    // Manufacturer X X X X X, product 0 0 0 0 {5..9}.
    if (p.startsWith('0000') && '56789'.contains(p[4])) '$m${p[4]}',
  ];
  for (final six in candidates) {
    final upcE = '$system$six$check';
    if (expandUpcE(upcE) == upcA) return upcE;
  }
  return null;
}

/// THE canonical form of a barcode; '' when nothing is left of [raw].
///
/// [cleanBarcode] first. Then, for codes of digits only, the GS1 family is
/// brought to one spelling — always the same answer for the same digits,
/// whatever the scanner said the symbology was, so a code read by the
/// camera and typed by a hardware scanner can never come out different:
///
/// - a GTIN-14 starting with 0 (valid check digit) is the EAN-13 after it;
/// - a UPC-A (12 digits, valid check digit) is written as its EAN-13 form,
///   a leading 0 — "036000291452" and "0036000291452" are one code;
/// - a UPC-E (8 digits, number system 0/1, valid UPC-E check digit) is
///   expanded to its UPC-A and so to the EAN-13 — UNLESS the same 8 digits
///   are also a valid EAN-8, in which case they stay as they are (the
///   lookups try the other reading too, see [barcodeLookupKeys]);
/// - anything else (EAN-13, EAN-8, Code 128, Code 39, ITF, a QR payload, a
///   12-digit code whose check digit is wrong) stays as cleaned.
String normalizeBarcode(String raw) {
  var code = cleanBarcode(raw);
  if (code.isEmpty || !_allDigits.hasMatch(code)) return code;
  if (code.length == 14 && code.startsWith('0') && hasValidGtinCheckDigit(code)) {
    code = code.substring(1);
  }
  if (code.length == 12 && hasValidGtinCheckDigit(code)) return '0$code';
  if (code.length == 8 && !hasValidGtinCheckDigit(code)) {
    final upcA = expandUpcE(code);
    if (upcA != null) return '0$upcA';
  }
  return code;
}

/// [normalizeBarcode], or null when nothing is left — the column's value.
String? normalizeBarcodeOrNull(String? raw) {
  if (raw == null) return null;
  final code = normalizeBarcode(raw);
  return code.isEmpty ? null : code;
}

/// Every stored form [raw] may have been saved under, the canonical one
/// first. Only the 8-digit UPC-E codes have two: one that is also a valid
/// EAN-8 is stored as its 8 digits by a hardware scanner but arrives
/// expanded from a scanner set to expand UPC-E, and the other way round.
List<String> barcodeLookupKeys(String raw) {
  final code = normalizeBarcode(raw);
  if (code.isEmpty) return const [];
  final keys = [code];
  if (code.length == 8) {
    final upcA = expandUpcE(code);
    if (upcA != null) keys.add('0$upcA');
  } else if (code.length == 13 && code.startsWith('0')) {
    final upcE = compressUpcA(code.substring(1));
    // Only a short form that stays short (a valid EAN-8 too) is ever
    // stored as 8 digits.
    if (upcE != null && hasValidGtinCheckDigit(upcE)) keys.add(upcE);
  }
  return keys;
}

/// Whether one camera read of [value] as [format] can be trusted at all.
///
/// The EAN/UPC family carries a check digit: a read with the wrong length,
/// a non-digit or a check digit that does not add up is a MISREAD (a bar
/// lost to glare or blur) and is ignored, never offered as a new product.
/// The other symbologies are taken as long as something is left.
bool isPlausibleScan(String value, BarcodeSymbology format) {
  final code = cleanBarcode(value);
  if (code.isEmpty) return false;
  return switch (format) {
    BarcodeSymbology.ean13 =>
      code.length == 13 && hasValidGtinCheckDigit(code),
    BarcodeSymbology.ean8 => code.length == 8 && hasValidGtinCheckDigit(code),
    BarcodeSymbology.upcA =>
      // Some readers report a UPC-A in its EAN-13 form.
      (code.length == 12 || (code.length == 13 && code.startsWith('0'))) &&
          hasValidGtinCheckDigit(code),
    BarcodeSymbology.upcE => switch (code.length) {
        8 => expandUpcE(code) != null,
        // A UPC-E a reader already expanded.
        12 || 13 => hasValidGtinCheckDigit(code),
        _ => false,
      },
    BarcodeSymbology.itf =>
      _allDigits.hasMatch(code) && code.length.isEven && code.length >= 6,
    _ => true,
  };
}

/// Accepts a camera read only when it is CONFIRMED: the same value read
/// twice in a row, the second read within [window] of the first. One frame
/// can misread a bar; two frames in a row agreeing on every digit (and on
/// the check digit, see [isPlausibleScan]) practically cannot. A different
/// value in between starts over.
///
/// Pure: the camera screen feeds it with the time of each read, so the
/// rule is unit-tested without a camera.
class ScanConfirmer {
  ScanConfirmer({
    this.window = const Duration(milliseconds: 400),
    this.repeats = 2,
  });

  /// How far apart two reads may be and still be "in a row".
  final Duration window;

  /// How many identical reads in a row confirm a value.
  final int repeats;

  String? _last;
  Duration? _lastAt;
  int _count = 0;

  /// Feeds one read of [value] (already normalized) seen at [at] (any
  /// monotonic clock). Returns the value once it is confirmed, else null.
  String? offer(String value, Duration at) {
    if (value.isEmpty) return null;
    final lastAt = _lastAt;
    final inRow =
        value == _last && lastAt != null && at - lastAt <= window;
    _count = inRow ? _count + 1 : 1;
    _last = value;
    _lastAt = at;
    if (_count >= repeats) {
      reset();
      return value;
    }
    return null;
  }

  void reset() {
    _last = null;
    _lastAt = null;
    _count = 0;
  }
}

/// One frame's reads, filtered: implausible reads ([isPlausibleScan]) are
/// dropped, the rest normalized, and a value is returned only once the
/// [ScanConfirmer] confirms it. A frame that shows two DIFFERENT valid codes
/// is ambiguous (two packets in view) and confirms nothing.
class BarcodeScanFilter {
  BarcodeScanFilter({ScanConfirmer? confirmer})
      : confirmer = confirmer ?? ScanConfirmer();

  final ScanConfirmer confirmer;

  String? offerFrame(
    Iterable<(String? value, BarcodeSymbology? format)> reads,
    Duration at,
  ) {
    final values = <String>{};
    for (final (value, format) in reads) {
      if (value == null || format == null) continue;
      if (!isPlausibleScan(value, format)) continue;
      final code = normalizeBarcode(value);
      if (code.isNotEmpty) values.add(code);
    }
    if (values.length != 1) return null;
    return confirmer.offer(values.single, at);
  }
}
