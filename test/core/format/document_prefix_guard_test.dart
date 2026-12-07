import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

/// NO SCREEN, PAPER OR EXPORT SHOWS A DOCUMENT NUMBER WITHOUT ITS PREFIX
/// (app 1.4.1).
///
/// In a shop with several devices two of them both have an invoice 17. What
/// a person reads is "B-17": the number in the device's own series WITH the
/// prefix of the device that gave it (`documentNumber` /
/// `documentFileNumber`, lib/core/format/document_number.dart). The 1.4.0
/// review found three places that said the bare 17 — the card-code lists,
/// the code lookup, the audit log: each read a series number and made text
/// of it, and nothing asked where the prefix was.
///
/// This test reads the SOURCE of everything that presents (the same files
/// as series_number_guard_test.dart, which keeps the STORED number off the
/// screens) and holds every read of a series number to one rule:
///
///   it stands inside a call of `documentNumber(…)` / `documentFileNumber(…)`
///   or inside a call whose own arguments name the prefix that goes with it
///   (`number(document.seriesNo, document.seriesPrefix)`,
///   `of(type, invoiceNo: entry.invoiceSeriesNo, prefix: entry.seriesPrefix)`).
///
/// A test for "is there one" (`x.seriesNo != null`) is not a read. Anything
/// else is on [allowed], file by file with its count and its reason — a new
/// one fails here until somebody decides how its prefix reaches the reader.
void main() {
  /// The getters that hold a number AS A PERSON READS IT, and the two
  /// functions that make one out of a stored number.
  const series = 'seriesNo|invoiceSeriesNo|returnSeriesNo|receiptSeriesNo|'
      'soldInvoiceSeriesNo|reversedInvoiceSeriesNo|reversedReceiptSeriesNo';
  final reads = RegExp(
    '\\.($series)\\b|\\b(seriesNumberOf|seriesNumberOrNull)\\(',
  );

  /// "Is there one?" — right after the read.
  final nullTest = RegExp(r'^!?\s*[!=]=\s*null\b');

  /// The calls that put the prefix in front themselves.
  const helpers = {'documentNumber', 'documentFileNumber'};

  /// The word a prefix is always called by.
  final prefix = RegExp('[pP]refix');

  /// WHERE A SERIES NUMBER IS READ WITHOUT ITS PREFIX BESIDE IT, and how
  /// often. Each line says how the prefix reaches the reader all the same.
  const allowed = <String, (int, String)>{
    'lib/features/a4/a4_documents.dart': (
      1,
      'a local (receiptNo); shown through documentNumber(…, '
          'payment.seriesPrefix) below it',
    ),
    'lib/features/debts/debt_actions.dart': (
      1,
      'a local (invoiceNo); shown through documentNumber(…, '
          'entry.seriesPrefix) below it',
    ),
  };

  const roots = ['lib/features', 'lib/core', 'lib/config'];
  bool skipped(String path) =>
      // The trial counts invoices; it shows no document.
      path.startsWith('lib/core/licensing/') ||
      // Between devices a number travels as it is stored.
      path.startsWith('lib/core/sync/') ||
      path.startsWith('lib/features/sync/') ||
      // The helpers themselves.
      path.startsWith('lib/core/format/');

  /// [source] with every comment blanked out — the same length, so a
  /// position still names its line.
  String withoutComments(String source) => source.split('\n').map((line) {
        final trimmed = line.trimLeft();
        if (trimmed.startsWith('//')) return ' ' * line.length;
        final at = line.indexOf(' // ');
        return at < 0 ? line : line.substring(0, at).padRight(line.length);
      }).join('\n');

  /// The "(" of every call the position [at] of [text] stands in, the
  /// nearest first — up to the start of its statement.
  List<int> enclosing(String text, int at) {
    final found = <int>[];
    var parens = 0;
    var braces = 0;
    for (var i = at - 1; i >= 0; i--) {
      final c = text[i];
      if (c == ')') {
        parens++;
      } else if (c == '(') {
        if (parens > 0) {
          parens--;
        } else {
          found.add(i);
        }
      } else if (c == '}') {
        braces++;
      } else if (c == '{') {
        if (braces > 0) {
          braces--;
        } else if (i > 0 && text[i - 1] == r'$') {
          // '${…}' inside a string: the read is still inside what the
          // string is handed to.
        } else {
          break;
        }
      } else if (c == ';' && parens == 0 && braces == 0) {
        break;
      }
    }
    return found;
  }

  /// The ")" that closes the "(" at [open].
  int closing(String text, int open) {
    var depth = 0;
    for (var i = open; i < text.length; i++) {
      if (text[i] == '(') depth++;
      if (text[i] == ')' && --depth == 0) return i;
    }
    return text.length;
  }

  /// What stands between the "(" at [open] and its ")" — without what the
  /// calls inside it are handed.
  String ownArguments(String text, int open) {
    final close = closing(text, open);
    final out = StringBuffer();
    var depth = 0;
    for (var i = open + 1; i < close; i++) {
      final c = text[i];
      if (c == '(') {
        depth++;
      } else if (c == ')') {
        depth--;
      } else if (depth == 0) {
        out.write(c);
      }
    }
    return out.toString();
  }

  /// The name in front of the "(" at [open] ('' = none: a bare bracket).
  String callee(String text, int open) {
    final before = text.substring(math.max(0, open - 80), open).trimRight();
    return RegExp(r'([A-Za-z_][A-Za-z0-9_]*)$').firstMatch(before)?.group(1) ??
        '';
  }

  /// The lines (1-based, with their text) of [source] that read a series
  /// number and hand it on without a prefix.
  List<String> bareReads(String source, {String path = ''}) {
    final text = withoutComments(source);
    final lines = source.split('\n');
    final found = <String>[];
    for (final match in reads.allMatches(text)) {
      if (nullTest.hasMatch(text.substring(match.end))) continue;
      final calls = enclosing(text, match.start);
      final carried = calls.any(
        (open) =>
            helpers.contains(callee(text, open)) ||
            prefix.hasMatch(ownArguments(text, open)),
      );
      if (carried) continue;
      final line = '\n'.allMatches(text.substring(0, match.start)).length;
      found.add('$path:${line + 1}: ${lines[line].trim()}');
    }
    return found;
  }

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
      final lines = bareReads(
        file.readAsStringSync().replaceAll('\r\n', '\n'),
        path: path,
      );
      if (lines.isNotEmpty) found[path] = lines;
    }
    return found;
  }

  test('the scanner sees what it is meant to see', () {
    // The three of the review, as they were written.
    for (final bare in [
      // The card-code list.
      'l10n.invoiceNoLabel(\n'
          '  formatMinor(code.soldInvoiceSeriesNo!, decimals: 0, locale: l),\n'
          '),',
      // The code lookup.
      'line(Icons.receipt_long, l10n.invoiceNoLabel(formatMinor(\n'
          '  result.soldInvoiceSeriesNo!, decimals: 0, locale: locale)));',
      // The audit log.
      'String documentNo(Object? value) =>\n'
          '    number(seriesNumberOf(value as int));',
      "l10n.auditUserShiftNo(number(seriesNumberOf(details['shift_no'] "
          'as int))),',
      // And their cousins.
      r"Text(l10n.invoiceNoLabel('${invoice.seriesNo}')),",
      'XlsxInt(e.receiptSeriesNo!),',
      'final shown = entry.invoiceSeriesNo;',
      // A prefix somewhere else in the tree is not this number's prefix.
      'Column(children: [\n'
          r"  Text('${a.seriesNo}'),"
          '\n'
          '  Text(documentNumber(b.text, b.seriesPrefix)),\n'
          ']);',
    ]) {
      expect(bareReads(bare), hasLength(1), reason: bare);
    }
    for (final carried in [
      'documentNumber(\n'
          '  formatMinor(entry.seriesNo, decimals: 0, locale: locale),\n'
          '  entry.seriesPrefix,\n'
          '),',
      r"documentNumber(localizeDigits('${invoice.seriesNo}', s.language), "
          'invoice.seriesPrefix)',
      r"'${documentFileNumber(payment.receiptSeriesNo ?? payment.id, "
          r"payment.seriesPrefix)}'",
      'number(document.invoiceSeriesNo, document.invoiceSeriesPrefix),',
      'of(reversed, invoiceNo: entry.reversedInvoiceSeriesNo, '
          'prefix: entry.seriesPrefix)',
      '_numberCell(e.invoiceSeriesNo, e.invoicePrefix),',
      'documentNumber(number(seriesNumberOf(details[key] as int)), '
          'entry.documentPrefix(key))',
      // "Is there one?" reads nothing.
      'if (payment.receiptSeriesNo != null) show();',
      'final has = code.soldInvoiceSeriesNo == null;',
      // A comment is not code.
      '// invoice.seriesNo is what a person reads',
    ]) {
      expect(bareReads(carried), isEmpty, reason: carried);
    }
  });

  test('the code that presents is there to be read', () {
    expect(Directory('lib/features').existsSync(), isTrue,
        reason: 'run from the project folder');
    for (final path in const [
      'lib/features/vouchers/code_widgets.dart',
      'lib/features/vouchers/code_lookup_screen.dart',
      'lib/features/security/audit_log_screen.dart',
      'lib/features/security/audit_user_facts.dart',
    ]) {
      final source = File(path).readAsStringSync();
      expect(reads.hasMatch(source), isTrue, reason: '$path shows a number');
      expect(source, contains('documentNumber('), reason: path);
    }
  });

  test('a series number is never shown without its prefix', () {
    final found = scan();
    final problems = <String>[];
    for (final MapEntry(key: path, value: lines) in found.entries) {
      final expected = allowed[path]?.$1 ?? 0;
      if (lines.length != expected) {
        problems.add(
          '$path reads a series number without its prefix '
          '${lines.length} time(s), $expected allowed'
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
      reason: 'A document number is shown as documentNumber(number, prefix) '
          '— "B-17", the paper of ONE device (lib/core/format/'
          'document_number.dart). The prefix is the document\'s own '
          '(seriesPrefix, invoiceSeriesPrefix, soldInvoicePrefix, '
          'AuditEntry.documentPrefix, DocumentPrefixRepository for a number '
          'whose document is not at hand). If the read shows nothing, add '
          'it to `allowed` with its reason.\n${problems.join('\n')}',
    );
  });
}
