import '../../data/repositories/sync_repository.dart';
import '../utils/bidi.dart';

// `deviceNumberSpan`, `seriesNumberOf`, `deviceNumberOf`: the arithmetic of
// a stored number lives in a file without the database behind it, so the
// models can use it; everyone who imports this file has it as before.
export 'series_number.dart';

/// AN INVOICE, RETURN OR RECEIPT NUMBER AS IT IS SHOWN (app 1.3.0) — on
/// paper, on a screen and in a shared text.
///
/// [number] is the SERIES number (`seriesNumberOf` of the stored one —
/// `Invoice.seriesNo`, `InvoiceReturn.seriesNo`, `DebtEntry.receiptSeriesNo`
/// …; app 1.4.0), the way the place already writes it (its digits
/// in the language of the paper). Without a "Device prefix" — every shop
/// until it sets one in Settings → This device — the answer is [number]
/// itself, character for character: nothing that was printed before looks
/// any different.
///
/// With a prefix it is "B-123" (`SyncRepository.displayNumber`), pinned left
/// to right: inside an Arabic line the bidi algorithm would otherwise put
/// the digits before the letter. The prefix itself is never translated into
/// other digits — "K2" is a name, not a quantity.
String documentNumber(String number, String? prefix) =>
    prefix == null || prefix.isEmpty
        ? number
        : ltrIsolate(SyncRepository.displayNumber(number, prefix));

/// The same for a FILE NAME ("invoice-B-123.pdf"): no invisible marks.
String documentFileNumber(Object number, String? prefix) =>
    SyncRepository.displayNumber('$number', prefix);
