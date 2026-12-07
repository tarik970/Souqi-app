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
