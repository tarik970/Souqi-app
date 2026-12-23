import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// NO SCREEN, PAPER OR EXPORT SHOWS A STORED DOCUMENT NUMBER (app 1.4.0).
///
/// A document is stored under `device number x 1,000,000,000 + its number
/// in the device's own series`; a person sees and types the series number
/// (`Invoice.seriesNo`, `InvoiceReturn.seriesNo` / `invoiceSeriesNo`,
/// `DebtEntry.receiptSeriesNo` / `invoiceSeriesNo` / `returnSeriesNo`,
/// `Shift.displayNo`, `VoucherCodeView.soldInvoiceSeriesNo`,
/// `seriesNumberOf` for a number out of the audit log). On the first device
/// of a shop the two are the same number, so a screen that shows the stored
/// one looks right in every test and on every phone of today — and prints
/// "Invoice no. 1000000001" on the second counter of a shop.
///
/// This test reads the SOURCE of everything that presents (lib/features,
/// lib/core, lib/config, the app's own files) and holds it to two rules:
///
/// 1. A stored number is never handed to something that makes text of it
///    (`formatMinor`, `localizeDigits`, `documentNumber`, an Excel cell…).
///    No exceptions.
/// 2. Every other read of a stored number there is on [allowed], file by
///    file with its count and its reason: an identity (a widget key, a
///    lookup, a link), never something a person reads. A new one fails
///    here until somebody decides which of the two it is.
void main() {
  /// The fields that hold a number AS IT IS STORED.
  const stored = 'invoiceNo|returnNo|receiptNo|shiftNo|soldInvoiceNo|'
      'reversedInvoiceNo|reversedReceiptNo';

  /// The keys the audit log keeps a stored number under.
  const storedKeys = 'invoice_no|return_no|receipt_no|shift_no|sold_invoice_no';

  /// A read of one of them: `invoice.invoiceNo`, `details['invoice_no']`.
  final reads = RegExp("\\.($stored)\\b|\\['($storedKeys)'\\]");

  /// Not a document's number at all: the NAME of a counter, the archive's
  /// "search by number" choice.
  final notANumber = RegExp('\\b(CounterRepository|_SearchTarget)\\.($stored)\\b');

  /// Rule 1: a stored number going straight into text.
  final shown = RegExp(
    '\\b(formatMinor|localizeDigits|localizeDigitShapes|digits|'
    'documentNumber|documentFileNumber|XlsxInt|XlsxText|'
    '\\w+Label|shiftNumber|entryInvoice|entryReceipt|returnFromInvoice)'
    '\\([^;]*\\.($stored)\\b',
  );

  /// WHERE A STORED NUMBER MAY STILL BE READ, and how often. Each line says
  /// why it is not something a person reads.
  const allowed = <String, (int, String)>{
    // The search box's own number (what the user typed — a SERIES number,
    // `ArchiveFilter.invoiceNo`) put back into the box; and three widget
    // keys, which must be unique in a list that holds every device's rows.
    'lib/features/archive/archive_screen.dart': (
      5,
      'filter.invoiceNo (is a number typed?), 4 widget keys (app 1.4.5: '
          'the who-and-where line of a row has one)',
    ),
    // The search's own number again: is one typed? (app 1.4.6, finding
    // another user's sale by its number).
    'lib/features/archive/archive_providers.dart': (
      1,
      'filter.invoiceNo != null (is a number typed?)',
    ),
    'lib/features/archive/invoice_detail_screen.dart': (
      3,
      '2 widget keys, and deviceNumberOf(invoiceNo): WHICH DEVICE recorded '
          'it, for the who-and-where line (app 1.4.5) — never shown as a '
          'number',
    ),
    'lib/features/customers/customer_detail_screen.dart': (1, 'a widget key'),
    'lib/features/year_archive/archive_viewer_screen.dart': (
      2,
      '2 widget keys',
    ),
    // `describeReversedOriginal` builds a ledger entry out of a reversal's
    // own fields; `describeEntry` then shows its series numbers.
    'lib/features/debts/debt_text.dart': (
      2,
      'copied into a DebtEntry, shown through its series getters',
    ),
    // Written into the audit log, which keeps the stored number (lossless);
    // the log's screen shows it through `seriesNumberOf`.
    'lib/features/invoice/invoice_actions.dart': (
      1,
      'the audit line of a reprint',
    ),
    'lib/features/invoice/cash_drawer.dart': (
      1,
      'the audit line of a cash drawer that opened with a sale',
    ),
    // `VoidReasonDialog.invoiceNo` is the TEXT the caller already made with
    // `documentNumber(… invoice.seriesNo …)`: a String, not a number.
    'lib/features/returns/void_flow.dart': (
      2,
      'a String field holding the finished text',
    ),
    // The audit log's details: each read is a type test; the number
    // itself is read by its key in `documentNo(key)`, which shows it
    // through `seriesNumberOf` with its device's prefix (app 1.4.1).
    // The lines of the activity log moved out of the screen in app 2.0.4.
    'lib/features/activity/activity_text.dart': (
      3,
      '3 type tests',
    ),
    'lib/features/activity/activity_details_screen.dart': (
      2,
      '2 null tests: which kind of document does "Open" open?',
    ),
    'lib/features/security/audit_user_facts.dart': (
      2,
      '1 type test, 1 through seriesNumberOf()',
    ),
  };

  /// The presenting code: everything but the data layer and the models
  /// (which own the stored numbers), and the few places whose business the
  /// stored number is.
  const roots = ['lib/features', 'lib/core', 'lib/config'];
  bool skipped(String path) =>
      // The trial counts invoices by the counter; it has its own tests.
      path.startsWith('lib/core/licensing/') ||
      // What goes over the wire between devices is the stored number.
      path.startsWith('lib/core/sync/') ||
      path.startsWith('lib/features/sync/') ||
      // The arithmetic itself.
      path.startsWith('lib/core/format/');

  String withoutComment(String line) {
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('//')) return '';
    final at = line.indexOf(' // ');
    return at < 0 ? line : line.substring(0, at);
  }

  /// path → the lines (1-based, with their text) that read a stored number.
  Map<String, List<String>> scan() {
    final found = <String, List<String>>{};
    final files = <File>[
      for (final root in roots)
        if (Directory(root).existsSync())
          for (final entity in Directory(root).listSync(recursive: true))
            if (entity is File && entity.path.endsWith('.dart')) entity,
      for (final entity in Directory('lib').listSync())
        if (entity is File && entity.path.endsWith('.dart')) entity,
    ];
    for (final file in files) {
      final path = file.path.replaceAll('\\', '/');
      if (skipped(path)) continue;
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final code = withoutComment(lines[i]).replaceAll(notANumber, '');
        for (final _ in reads.allMatches(code)) {
          (found[path] ??= []).add('$path:${i + 1}: ${lines[i].trim()}');
        }
      }
    }
    return found;
  }

  test('the scanner sees what it is meant to see', () {
    for (final line in [
      "Text('\${invoice.invoiceNo}')",
      'formatMinor(entry.invoiceNo, decimals: 0, locale: locale)',
      "localizeDigits('\${doc.returnNo}', s.language)",
      'kit.digits(document.invoiceNo)',
      'XlsxInt(e.receiptNo!)',
      "l10n.invoiceNoLabel(number(details['invoice_no']))",
      'documentFileNumber(invoice.invoiceNo, invoice.seriesPrefix)',
      'shift.shiftNo',
      'code.soldInvoiceNo!',
    ]) {
      expect(reads.hasMatch(line), isTrue, reason: line);
    }
    for (final line in [
      'formatMinor(entry.invoiceNo, decimals: 0, locale: locale)',
      "localizeDigits('\${doc.returnNo}', s.language)",
      'kit.digits(document.invoiceNo)',
      'XlsxInt(e.receiptNo!)',
      "documentNumber('\${invoice.invoiceNo}', invoice.seriesPrefix)",
      'documentFileNumber(invoice.invoiceNo, invoice.seriesPrefix)',
      'l10n.invoiceNoLabel(invoice.invoiceNo.toString())',
    ]) {
      expect(shown.hasMatch(line), isTrue, reason: line);
    }
    // The series numbers are not stored numbers.
    for (final line in [
      'formatMinor(entry.seriesNo, decimals: 0, locale: locale)',
      "localizeDigits('\${doc.invoiceSeriesNo}', s.language)",
      'XlsxInt(e.receiptSeriesNo!)',
      'code.soldInvoiceSeriesNo',
      'entry.reversedReceiptSeriesNo',
      'shift.displayNo',
      'invoiceNo: 5',
    ]) {
      expect(reads.hasMatch(line), isFalse, reason: line);
      expect(shown.hasMatch(line), isFalse, reason: line);
    }
    // Names, not numbers.
    expect(
      "'name': CounterRepository.invoiceNo,".replaceAll(notANumber, ''),
      isNot(matches(reads)),
    );
    expect(
      '_target == _SearchTarget.invoiceNo'.replaceAll(notANumber, ''),
      isNot(matches(reads)),
    );
  });

  test('the code that presents is there to be read', () {
    expect(Directory('lib/features').existsSync(), isTrue,
        reason: 'run from the project folder');
    expect(File('lib/features/invoice/invoice_view.dart').existsSync(), isTrue);
    expect(File('lib/features/a4/a4_documents.dart').existsSync(), isTrue);
  });

  test('rule 1: a stored number is never made into text', () {
    final offenders = <String>[];
    for (final lines in scan().values) {
      for (final line in lines) {
        if (shown.hasMatch(line)) offenders.add(line);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'Show the SERIES number (seriesNo, invoiceSeriesNo, '
          'receiptSeriesNo, soldInvoiceSeriesNo, Shift.displayNo, '
          'seriesNumberOf): on the second device of a shop the stored '
          'number is 1000000001.\n${offenders.join('\n')}',
    );
  });

  test('rule 2: every other read of a stored number is a known one', () {
    final found = scan();
    final problems = <String>[];
    for (final MapEntry(key: path, value: lines) in found.entries) {
      final expected = allowed[path]?.$1 ?? 0;
      if (lines.length != expected) {
        problems.add(
          '$path reads a stored document number ${lines.length} time(s), '
          '$expected allowed'
          '${allowed[path] == null ? '' : ' (${allowed[path]!.$2})'}:\n  '
          '${lines.join('\n  ')}',
        );
      }
    }
    for (final path in allowed.keys) {
      if (!found.containsKey(path)) {
        problems.add('$path is on the list and reads none: take it off.');
      }
    }
    expect(
      problems,
      isEmpty,
      reason: 'What a person reads or types is the SERIES number '
          '(lib/core/format/series_number.dart). If the new read is an '
          'identity — a key, a lookup, a link between rows — add it to '
          '`allowed` with its reason.\n${problems.join('\n')}',
    );
  });
}
