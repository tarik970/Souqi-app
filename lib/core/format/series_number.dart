/// THE TWO HALVES OF A STORED DOCUMENT NUMBER (app 1.4.0). Pure numbers —
/// no database, no Flutter — so the domain models can say `seriesNo`.
/// `document_number.dart` exports this file: import that one for the text
/// ("B-123"), this one for the arithmetic alone.
library;

/// HOW MANY NUMBERS ONE DEVICE HAS (app 1.4.0). The number a document is
/// stored under is `device number x deviceNumberSpan + its number in the
/// device's own series` - unique in the whole shop without any device
/// asking another. The first device of a shop is device 0, so its stored
/// numbers ARE its series numbers, as they always were.
const int deviceNumberSpan = 1000000000;

/// The number in the device's own series - what a paper and a screen show -
/// of a document stored under [storedNumber].
///
/// EVERYTHING A PERSON READS OR TYPES IS THIS NUMBER: a screen, a paper, a
/// shared text, a file name, an export, a search box. The stored number is
/// an identity (a lookup, a link between two rows, a sort order) and is
/// never shown — test/core/format/series_number_guard_test.dart keeps the
/// screens to that.
int seriesNumberOf(int storedNumber) => storedNumber % deviceNumberSpan;

/// [seriesNumberOf] for a number that may not be there (a ledger entry
/// without a receipt, a card that was not sold).
int? seriesNumberOrNull(int? storedNumber) =>
    storedNumber == null ? null : seriesNumberOf(storedNumber);

/// The device a stored document number belongs to.
int deviceNumberOf(int storedNumber) => storedNumber ~/ deviceNumberSpan;

/// THE PREFIX A DOCUMENT IS SHOWN WITH (app 1.4.1): [stamped] — the "Device
/// prefix" its device had when it gave the number (`series_prefix`) — and,
/// for a document that was given none, the answer for its device.
///
/// WHY THERE IS A SECOND ANSWER. In a shop with several devices two of them
/// both have an invoice 17. What tells them apart on a screen, on a paper
/// and in the audit log is the prefix — so a number without one may belong
/// to ONE device only: the shop's first (device 0, the main device), whose
/// numbers always looked that way. A document of any other device that was
/// stamped without a prefix (its owner emptied the box in Settings → This
/// device) is shown with [fallbackPrefixOfDevice]: "D2-17". Never bare.
///
/// A shop of one device that never set a prefix is device 0: null, and the
/// number is shown exactly as it always was.
///
/// [storedNumber] is the number the document is STORED under (the device
/// is in it); null = there is no number, so there is no prefix either.
String? shownPrefixOf(String? stamped, int? storedNumber) {
  if (stamped != null && stamped.isNotEmpty) return stamped;
  if (storedNumber == null) return null;
  final device = deviceNumberOf(storedNumber);
  return device > 0 ? fallbackPrefixOfDevice(device) : null;
}

/// What stands in for the prefix of device [deviceNo] (1 or more) while it
/// has none of its own: "D2" — a letter and its number in the shop, unique
/// by construction.
String fallbackPrefixOfDevice(int deviceNo) => 'D$deviceNo';

/// A DOCUMENT NUMBER AS A PERSON TYPES IT into a search box (app 1.4.1):
/// "17", "B-17", "b17", "B 17", "٢-١٧"… — the series number and, when one
/// was typed, the prefix in upper case.
class TypedDocumentNumber {
  const TypedDocumentNumber(this.seriesNo, [this.prefix]);

  /// The number in the device's own series.
  final int seriesNo;

  /// The prefix as typed, upper case; null = none was typed, which finds
  /// the number on EVERY device of the shop.
  final String? prefix;

  /// The device a [fallbackPrefixOfDevice] names ("D2" → 2), or null: the
  /// typed prefix may be one that was never stamped on the document.
  int? get fallbackDevice {
    final typed = prefix;
    if (typed == null) return null;
    final match = RegExp(r'^D([0-9]{1,6})$').firstMatch(typed);
    final device = match == null ? null : int.tryParse(match.group(1)!);
    return device == null || device < 1 ? null : device;
  }

  /// The invisible direction marks and isolates (U+200E, U+200F, U+202A to
  /// U+202E, U+2066 to U+2069), built from their numbers: none of them is
  /// ever typed into this file.
  static final RegExp _directionMarks = RegExp(
    '[${String.fromCharCodes(const [
          0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E, //
          0x2066, 0x2067, 0x2068, 0x2069,
        ])}]',
  );

  /// Reads [text] — already in Western digits (`normalizeDigits`) — or null
  /// when it is not a document number: the caller then searches by name.
  ///
  /// The series number is the run of digits at the END; what stands before
  /// it (1–4 Latin letters or digits, then an optional "-" or space) is the
  /// prefix. Digits alone are a number without a prefix — also "2017",
  /// which is invoice 2017 and not "20-17": a prefix that ends in a digit
  /// has to be typed with its dash.
  static TypedDocumentNumber? parse(String text) {
    // A number copied off a screen brings the marks that keep "B-17" left
    // to right inside an Arabic line: they are not part of it.
    final typed = text.replaceAll(_directionMarks, '').trim().toUpperCase();
    if (typed.isEmpty) return null;
    final plain = int.tryParse(typed);
    if (plain != null) return plain < 0 ? null : TypedDocumentNumber(plain);
    final dashed =
        RegExp(r'^([A-Z0-9]{1,4})\s*[-–—]\s*([0-9]{1,9})$').firstMatch(typed) ??
            RegExp(r'^([A-Z0-9]{1,4})\s+([0-9]{1,9})$').firstMatch(typed) ??
            RegExp(r'^([A-Z0-9]{0,3}[A-Z])([0-9]{1,9})$').firstMatch(typed);
    if (dashed == null) return null;
    return TypedDocumentNumber(
      int.parse(dashed.group(2)!),
      dashed.group(1)!,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TypedDocumentNumber &&
      other.seriesNo == seriesNo &&
      other.prefix == prefix;

  @override
  int get hashCode => Object.hash(seriesNo, prefix);

  @override
  String toString() => prefix == null ? '$seriesNo' : '$prefix-$seriesNo';
}
