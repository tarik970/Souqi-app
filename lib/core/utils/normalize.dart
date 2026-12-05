/// Text normalizers used for search columns and voucher-code hashing.
///
/// Normalized values are stored in dedicated `*_norm` columns; the original
/// text is always stored exactly as entered.
library;

const _arabicIndicZero = 0x0660; // ٠..٩
const _extendedArabicIndicZero = 0x06F0; // ۰..۹ (Persian/Urdu keyboards)
const _asciiZero = 0x30;

/// Converts Arabic-Indic (٠-٩) and Extended Arabic-Indic (۰-۹) digits to 0-9.
/// All other characters pass through unchanged.
String normalizeDigits(String input) {
  final codes = input.codeUnits;
  StringBuffer? out;
  for (var i = 0; i < codes.length; i++) {
    final c = codes[i];
    int mapped = c;
    if (c >= _arabicIndicZero && c <= _arabicIndicZero + 9) {
      mapped = _asciiZero + (c - _arabicIndicZero);
    } else if (c >= _extendedArabicIndicZero &&
        c <= _extendedArabicIndicZero + 9) {
      mapped = _asciiZero + (c - _extendedArabicIndicZero);
    }
    if (mapped != c && out == null) {
      out = StringBuffer(input.substring(0, i));
    }
    out?.writeCharCode(mapped);
  }
  return out?.toString() ?? input;
}

/// Phone normalization: digits only (after Arabic-Indic conversion).
/// Everything that is not 0-9 is removed.
String normalizePhone(String input) {
  return normalizeDigits(input).replaceAll(RegExp(r'[^0-9]'), '');
}

final _spacesAndDashes = RegExp(r'[\s \-‐‑‒–—]');

/// Account-number / voucher-code normalization (ALPHANUMERIC):
/// trim, remove spaces and dashes, convert Arabic-Indic digits to 0-9,
/// uppercase letters. Letters are never stripped.
String normalizeCode(String input) {
  return normalizeDigits(input.trim())
      .replaceAll(_spacesAndDashes, '')
      .toUpperCase();
}

/// A voucher code the way it is PRINTED and compared by eye: trimmed, no
/// spaces or dashes, Arabic-Indic digits as 0-9. Unlike [normalizeCode] the
/// letters keep their case — that form is only for hashing and lookup, while
/// this one is what the customer types into the provider's page.
String stripCodeSeparators(String input) =>
    normalizeDigits(input.trim()).replaceAll(_spacesAndDashes, '');

/// Inclusive code-unit ranges dropped from names: tatweel, Arabic diacritics
/// (tashkeel, Quranic marks, superscript alef) and the invisible direction /
/// joiner marks keyboards sometimes insert. Written as numbers on purpose:
/// literal invisible characters in source code are a trap.
const _nameNoiseRanges = <(int, int)>[
  (0x0640, 0x0640), // tatweel
  (0x0610, 0x061A),
  (0x064B, 0x065F), // the common tashkeel
  (0x0670, 0x0670), // superscript alef
  (0x06D6, 0x06DC),
  (0x06DF, 0x06E8),
  (0x06EA, 0x06ED),
  (0x200B, 0x200F), // zero-width space and joiners, LRM, RLM
  (0x202A, 0x202E), // direction embeddings
  (0x2066, 0x2069), // direction isolates
  (0xFEFF, 0xFEFF),
];

bool _isNameNoise(int codeUnit) {
  for (final (from, to) in _nameNoiseRanges) {
    if (codeUnit >= from && codeUnit <= to) return true;
  }
  return false;
}

String _stripNameNoise(String input) {
  if (!input.codeUnits.any(_isNameNoise)) return input;
  return String.fromCharCodes(input.codeUnits.where((c) => !_isNameNoise(c)));
}

/// Letters the same word is commonly typed with, folded to one spelling.
const _arabicFold = <String, String>{
  'أ': 'ا',
  'إ': 'ا',
  'آ': 'ا',
  'ٱ': 'ا',
  'ة': 'ه',
  'ى': 'ي',
  // Persian / Urdu keyboard variants of the same letters.
  'ی': 'ي',
  'ک': 'ك',
};

final _arabicFoldPattern = RegExp('[${_arabicFold.keys.join()}]');

/// The four Turkish i's as ONE letter, before lowercasing. Turkish has a
/// dotted pair (İ / i) and a dotless pair (I / ı); a phone keyboard, a
/// spreadsheet and a seller in a hurry mix all four, and Dart's own
/// `toLowerCase` is not Turkish-aware ("IŞIK" becomes "işik", "İ" becomes
/// "i" plus a combining dot). So for SEARCH all four are "i": "İSTANBUL" =
/// "istanbul", "IŞIK" = "ışık". The combining dot above (U+0307) goes too —
/// it is what a decomposed "İ" leaves behind. English and Arabic names have
/// none of these letters and normalize exactly as before.
/// ([_foldLatinLetters] then reads ş as s: the search form of both is
/// "isik".)
///
/// Written as numbers, like the ranges above: a literal combining mark in
/// source code is a trap.
String _foldTurkishI(String input) {
  if (!input.codeUnits.any(
    (unit) =>
        unit == _capitalDottedI ||
        unit == _smallDotlessI ||
        unit == _combiningDotAbove,
  )) {
    return input;
  }
  final out = StringBuffer();
  for (final unit in input.codeUnits) {
    if (unit == _combiningDotAbove) continue;
    out.writeCharCode(
      unit == _capitalDottedI || unit == _smallDotlessI ? _smallI : unit,
    );
  }
  return out.toString();
}

const _capitalDottedI = 0x0130; // İ
const _smallDotlessI = 0x0131; // ı
const _combiningDotAbove = 0x0307;
const _smallI = 0x69; // i

/// THE TURKISH LETTERS A HURRIED SELLER TYPES WITHOUT THEIR MARKS, folded to
/// the plain letter — after lowercasing, so the capitals come with them.
/// "sut" finds "süt", "cay" finds "çay", "sogan" finds "soğan" and, with the
/// four i's above, "isik" finds "ışık": the same idea as أ → ا. Only the
/// SEARCH form changes; a name is shown and stored as it was typed.
///
/// The circumflex letters of Turkish spelling (kâğıt, dükkân) are folded
/// too: "kagit" must find "kâğıt".
const _latinFold = <int, int>{
  0x015F: 0x73, // ş → s
  0x00E7: 0x63, // ç → c
  0x011F: 0x67, // ğ → g
  0x00F6: 0x6F, // ö → o
  0x00FC: 0x75, // ü → u
  0x00E2: 0x61, // â → a
  0x00EE: 0x69, // î → i
  0x00FB: 0x75, // û → u
};

/// The same letters written in two parts — a plain letter and a combining
/// mark, as a file made on another system can hold them: the mark is
/// dropped after the letters it makes one of [_latinFold] with, and nowhere
/// else.
const _latinFoldMarks = <int, List<int>>{
  0x0327: [0x73, 0x63], // cedilla after s, c
  0x0306: [0x67], // breve after g
  0x0308: [0x6F, 0x75], // diaeresis after o, u
  0x0302: [0x61, 0x69, 0x75], // circumflex after a, i, u
};

/// [lowercased] with the letters of [_latinFold] as plain letters.
String _foldLatinLetters(String lowercased) {
  final units = lowercased.codeUnits;
  if (!units.any(
    (u) => _latinFold.containsKey(u) || _latinFoldMarks.containsKey(u),
  )) {
    return lowercased;
  }
  final out = <int>[];
  for (final unit in units) {
    final bases = _latinFoldMarks[unit];
    if (bases != null && out.isNotEmpty && bases.contains(out.last)) continue;
    out.add(_latinFold[unit] ?? unit);
  }
  return String.fromCharCodes(out);
}

/// Every character whose presence in a name can change what
/// [normalizeName] makes of it since app 1.1.1: the Turkish i's, the
/// letters of [_latinFold] in both cases, and the combining marks. A name
/// with none of them normalizes exactly as it did in 1.1.0 — which is how
/// migration v11 knows the rows it must recompute.
final List<String> foldedLatinLetters = List.unmodifiable([
  for (final unit in [_capitalDottedI, _smallDotlessI, _combiningDotAbove])
    String.fromCharCode(unit),
  for (final unit in _latinFold.keys) ...[
    String.fromCharCode(unit),
    String.fromCharCode(unit).toUpperCase(),
  ],
  for (final unit in _latinFoldMarks.keys) String.fromCharCode(unit),
]);

/// Whether [name] holds one of [foldedLatinLetters].
bool hasFoldedLatinLetter(String name) =>
    foldedLatinLetters.any(name.contains);

/// Name normalization for search columns and the duplicate-product guard
/// (products, customers). Two names that normalize to the same text are the
/// same name as far as the app is concerned:
///
/// - trim and collapse internal whitespace;
/// - Arabic-Indic digits → 0-9, Latin letters lowercased;
/// - the Turkish İ / I / ı / i all read as "i" ("IŞIK" = "ışık"), and
///   ş ç ğ ö ü (â î û) as s c g o u (a i u): "sut" = "süt", "isik" = "ışık";
/// - tatweel and diacritics removed ("سُكَّر" = "سكر", "ســكر" = "سكر");
/// - أ / إ / آ → ا, ة → ه, ى → ي;
/// - a leading "ال" dropped from every word ("السكر الناعم" = "سكر ناعم"),
///   as long as at least two letters remain, so short words that merely
///   start with those letters ("الف" from "ألف") are left alone.
///
/// Stored in `name_norm`; the search query goes through the same function,
/// which is what makes "السكر" find "سكر".
String normalizeName(String input) {
  final folded = _stripNameNoise(normalizeDigits(input))
      .replaceAllMapped(_arabicFoldPattern, (m) => _arabicFold[m[0]]!);
  return _wordsOf(
    _foldLatinLetters(_foldTurkishI(folded).toLowerCase()).trim(),
  );
}

String _wordsOf(String folded) {
  if (folded.isEmpty) return '';
  return folded.split(RegExp(r'\s+')).map((word) {
    return word.length >= 4 && word.startsWith('ال') ? word.substring(2) : word;
  }).join(' ');
}

/// Converts a phone number the way a shop owner types it into the
/// international form a WhatsApp chat link needs: digits only, country code
/// first, no '+' and no '00'.
///
///   0944 123 456        → 963944123456   (trunk zero replaced by the code)
///   +963 944 123 456    → 963944123456
///   00963944123456      → 963944123456
///   ٠٩٤٤١٢٣٤٥٦          → 963944123456   (Arabic-Indic digits)
///   +963 (0) 944 123456 → 963944123456   (trunk zero typed after the code)
///
/// Returns null when the result cannot be a phone number (E.164 allows at
/// most 15 digits; fewer than 8 is not a subscriber number anywhere).
String? toInternationalPhone(
  String input, {
  String defaultCountryCode = '963',
}) {
  final raw = normalizeDigits(input.trim());
  final hasPlus = raw.startsWith('+');
  var digits = normalizePhone(raw);
  if (digits.isEmpty) return null;
  final cc = normalizePhone(defaultCountryCode).replaceFirst(RegExp('^0+'), '');

  if (hasPlus) {
    // Already international.
  } else if (digits.startsWith('00')) {
    digits = digits.substring(2);
  } else if (digits.startsWith('0')) {
    digits = '$cc${digits.substring(1)}';
  } else if (cc.isNotEmpty &&
      digits.startsWith(cc) &&
      digits.length >= cc.length + 7) {
    // International, typed without '+' or '00'.
  } else {
    digits = '$cc$digits';
  }

  if (cc.isNotEmpty && digits.startsWith('${cc}0')) {
    digits = '$cc${digits.substring(cc.length + 1)}';
  }
  if (digits.length < 8 || digits.length > 15) return null;
  return digits;
}

final _phoneShaped = RegExp(r'^[0-9\s\-‐‑‒–—+()./]+$');

/// Whether [input] can be a phone number, or the beginning of one, at all:
/// digits with nothing but the punctuation phones are written with. Text
/// with a letter in it ("MTN-123") is a name or an account number, never a
/// phone.
bool looksLikePhone(String input) {
  final text = normalizeDigits(input.trim());
  return _phoneShaped.hasMatch(text) && text.contains(RegExp('[0-9]'));
}

/// The digits to look for inside a stored `phone_norm` so that a number is
/// found however it — and the stored one — was typed: with the trunk zero
/// ("0944 123 456"), with the country code ("+963 944 123 456",
/// "00963944123456") or bare.
///
/// The stored column keeps the digits exactly as entered, so the one thing
/// every spelling of a number shares is its subscriber part. This strips the
/// international prefix and the trunk zero from the typed text and returns
/// what is left; a "contains" match on that finds all the spellings.
///
/// Returns '' when [input] is not phone-shaped (see [looksLikePhone]).
///
/// Deliberately cautious, because the same box also searches card numbers
/// and those often start with zeros: "00" is only an international prefix
/// when the country code follows it, and the trunk zero is only dropped
/// once seven digits are typed. Until then the digits are searched exactly
/// as typed, so "0011" still means 0011.
String phoneSearchKey(String input, {String countryCode = '963'}) {
  if (!looksLikePhone(input)) return '';
  final raw = normalizeDigits(input.trim());
  var digits = normalizePhone(raw);
  final cc = normalizePhone(countryCode).replaceFirst(RegExp('^0+'), '');
  if (cc.isNotEmpty) {
    if (digits.startsWith('00$cc')) {
      digits = digits.substring(2 + cc.length);
    } else if (digits.startsWith(cc) &&
        (raw.startsWith('+') || digits.length >= cc.length + 7)) {
      digits = digits.substring(cc.length);
    }
  }
  if (digits.length >= 7 && digits.startsWith('0')) {
    digits = digits.substring(1);
  }
  return digits;
}

/// Hides everything but the last four characters of an account / card number
/// for printing ("0011-2233-4455" → "****-****-4455"). Spaces and dashes are
/// kept so the grouping stays readable. Four characters or fewer are returned
/// unchanged — there would be nothing left to recognise the account by.
String maskAllButLast4(String input, {String maskChar = '*'}) {
  final chars = input.split('');
  final maskable = <int>[
    for (var i = 0; i < chars.length; i++)
      if (!_spacesAndDashes.hasMatch(chars[i])) i,
  ];
  if (maskable.length <= 4) return input;
  for (final index in maskable.take(maskable.length - 4)) {
    chars[index] = maskChar;
  }
  return chars.join();
}
