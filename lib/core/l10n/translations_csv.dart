/// THE TRANSLATION REVIEW ROUND-TRIP (app 1.1.1).
///
/// A reviewer who does not read source code gets ONE spreadsheet — a CSV of
/// `key, ar, en, tr` — from Settings → About → "Export translations" (debug
/// builds), corrects the Turkish column, and the corrected file is read
/// back into `lib/l10n/app_tr.arb` by `tool/import_translations.dart`.
///
/// Pure Dart on purpose: the app's export, the import tool and the tests
/// all use this one file.
library;

import 'dart:convert';

/// The columns of the review file, in order.
const List<String> translationCsvHeader = ['key', 'ar', 'en', 'tr'];

/// A UTF-8 byte-order mark: with it a spreadsheet program opens the file as
/// UTF-8 instead of guessing a legacy code page and mangling ş, ğ and ع.
///
/// Built from its number: an invisible literal in source code is a trap.
final String csvBom = String.fromCharCode(0xFEFF);

String _quoted(String field) => '"${field.replaceAll('"', '""')}"';

/// Rows as RFC 4180 text: every field quoted (a message may hold commas,
/// quotes and line breaks), CRLF between rows, a byte-order mark first.
String encodeCsv(Iterable<List<String>> rows) {
  final out = StringBuffer(csvBom);
  for (final row in rows) {
    out
      ..write(row.map(_quoted).join(','))
      ..write('\r\n');
  }
  return out.toString();
}

/// The review file for [table] — key → its Arabic, English and Turkish
/// messages — sorted as the table is.
String translationsCsv(Map<String, List<String>> table) => encodeCsv([
      translationCsvHeader,
      for (final MapEntry(:key, value: texts) in table.entries)
        [key, ...texts],
    ]);

/// Reads CSV text back into rows. Takes what a spreadsheet program writes
/// when the reviewed file is saved again: a byte-order mark or none, CRLF
/// or LF, quoted or bare fields, and a comma, a semicolon (Excel in a
/// Turkish or Arabic Windows) or a tab between fields — whichever the
/// first line uses.
///
/// Throws [FormatException] for a quote that is never closed.
List<List<String>> decodeCsv(String text) {
  var s = text.startsWith(csvBom) ? text.substring(1) : text;
  s = s.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final firstLine = s.split('\n').first;
  var delimiter = ',';
  for (final candidate in const [',', ';', '\t']) {
    if (candidate.allMatches(firstLine).length >=
        translationCsvHeader.length - 1) {
      delimiter = candidate;
      break;
    }
  }

  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  var wasQuoted = false;
  void endField() {
    row.add(field.toString());
    field.clear();
    wasQuoted = false;
  }

  void endRow() {
    endField();
    // A blank line is no row.
    if (row.length > 1 || row.first.isNotEmpty) rows.add(row);
    row = <String>[];
  }

  for (var i = 0; i < s.length; i++) {
    final char = s[i];
    if (quoted) {
      if (char == '"') {
        if (i + 1 < s.length && s[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        field.write(char);
      }
    } else if (char == '"' && field.isEmpty && !wasQuoted) {
      quoted = true;
      wasQuoted = true;
    } else if (char == delimiter) {
      endField();
    } else if (char == '\n') {
      endRow();
    } else {
      field.write(char);
    }
  }
  if (quoted) throw const FormatException('unterminated quoted field');
  if (field.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}

/// The names a message takes — `{name}` placeholders and the selectors of
/// its plural / select blocks ("{count, plural, …}" → count) — whatever
/// their order and however deep. Two translations of one message must have
/// the same set.
///
/// Throws [FormatException] for unbalanced braces.
Set<String> icuPlaceholders(String message) {
  final names = <String>{};
  final end = _IcuReader(message, names).message(0, nested: false);
  if (end != message.length) {
    throw FormatException('unbalanced braces', message, end);
  }
  return names;
}

final _identifier = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');

class _IcuReader {
  _IcuReader(this.s, this.names);

  final String s;
  final Set<String> names;

  /// Reads message text from [i]; returns the index of the '}' that closes
  /// a [nested] message, or the end of the string.
  int message(int i, {required bool nested}) {
    while (i < s.length) {
      final char = s[i];
      if (char == '}') {
        if (nested) return i;
        throw FormatException('unexpected }', s, i);
      }
      if (char == '{') {
        i = _argument(i + 1);
      } else {
        i++;
      }
    }
    if (nested) throw FormatException('missing }', s, i);
    return i;
  }

  /// Reads an argument whose '{' was just consumed; returns the index after
  /// its closing '}'.
  int _argument(int i) {
    final start = i;
    while (i < s.length && s[i] != ',' && s[i] != '}') {
      if (s[i] == '{') throw FormatException('unexpected {', s, i);
      i++;
    }
    if (i >= s.length) throw FormatException('missing }', s, start);
    final name = s.substring(start, i).trim();
    if (!_identifier.hasMatch(name)) {
      throw FormatException('not a placeholder name: "$name"', s, start);
    }
    names.add(name);
    if (s[i] == '}') return i + 1;

    // "{name, type, …}".
    final typeStart = ++i;
    while (i < s.length && s[i] != ',' && s[i] != '}') {
      i++;
    }
    if (i >= s.length) throw FormatException('missing }', s, start);
    final type = s.substring(typeStart, i).trim();
    if (s[i] == '}') return i + 1;
    i++;
    if (type != 'plural' && type != 'select' && type != 'selectordinal') {
      // A number or date format: nothing to read inside.
      while (i < s.length && s[i] != '}') {
        i++;
      }
      if (i >= s.length) throw FormatException('missing }', s, start);
      return i + 1;
    }
    // The branches: "selector{message}" until the closing '}'.
    while (true) {
      while (i < s.length && s[i] != '{' && s[i] != '}') {
        i++;
      }
      if (i >= s.length) throw FormatException('missing }', s, start);
      if (s[i] == '}') return i + 1;
      i = message(i + 1, nested: true) + 1;
    }
  }
}

/// What reading a reviewed file did.
class TranslationImport {
  const TranslationImport({
    required this.arb,
    required this.changed,
    required this.rejected,
    required this.unknownKeys,
  });

  /// The new content of `app_tr.arb`.
  final String arb;

  /// Keys whose Turkish text was replaced.
  final List<String> changed;

  /// Key → why its corrected text was NOT taken (the old text stays).
  final Map<String, String> rejected;

  /// Keys in the file that the app does not have.
  final List<String> unknownKeys;
}

/// Puts the Turkish column of a reviewed [csv] into [trArb] (the text of
/// `app_tr.arb`), checked against [enArb] (the template):
///
/// - a key the app does not have is reported and left out;
/// - an empty Turkish cell changes nothing (the reviewer left it alone);
/// - a correction whose placeholders are not exactly the English message's
///   — a lost `{count}`, a translated `{name}`, an unbalanced brace — is
///   REJECTED and the old text stays, because it would not compile or
///   would print a hole.
///
/// The order and the layout of the ARB file are kept: only the line of a
/// changed message is rewritten, so the diff of an import shows exactly the
/// reviewer's corrections.
TranslationImport importTranslationsCsv({
  required String csv,
  required String enArb,
  required String trArb,
}) {
  final rows = decodeCsv(csv);
  if (rows.isEmpty) throw const FormatException('the file is empty');
  final header = [for (final cell in rows.first) cell.trim().toLowerCase()];
  final keyColumn = header.indexOf('key');
  final trColumn = header.indexOf('tr');
  if (keyColumn < 0 || trColumn < 0) {
    throw const FormatException('the first row must name the columns '
        '"key" and "tr"');
  }
  final en = (jsonDecode(enArb) as Map).cast<String, Object?>();
  final tr = (jsonDecode(trArb) as Map).cast<String, Object?>();

  var arb = trArb;
  var inPlace = true;
  final changed = <String>[];
  final rejected = <String, String>{};
  final unknown = <String>[];
  for (final row in rows.skip(1)) {
    if (row.length <= keyColumn) continue;
    final key = row[keyColumn].trim();
    if (key.isEmpty) continue;
    final template = en[key];
    if (key.startsWith('@') || template is! String) {
      unknown.add(key);
      continue;
    }
    final text = row.length > trColumn ? row[trColumn] : '';
    if (text.trim().isEmpty || text == tr[key]) continue;
    try {
      final wanted = icuPlaceholders(template);
      final got = icuPlaceholders(text);
      if (wanted.length != got.length || !wanted.containsAll(got)) {
        rejected[key] = 'placeholders ${_set(got)} instead of ${_set(wanted)}';
        continue;
      }
    } on FormatException catch (error) {
      rejected[key] = error.message;
      continue;
    }
    tr[key] = text;
    changed.add(key);
    if (inPlace) {
      final replaced = _replaceEntry(arb, key, text);
      if (replaced == null) {
        inPlace = false;
      } else {
        arb = replaced;
      }
    }
  }
  // A file whose layout is not "one message per line" (edited by hand in
  // some other way) is written out afresh instead — the content is what
  // matters, the layout is a courtesy.
  if (!inPlace || !_sameArb(arb, tr)) {
    arb = '${const JsonEncoder.withIndent('  ').convert(tr)}\n';
  }
  return TranslationImport(
    arb: arb,
    changed: changed,
    rejected: rejected,
    unknownKeys: unknown,
  );
}

/// [arb] with the one-line entry of [key] holding [text] instead; null when
/// the file has no such line.
String? _replaceEntry(String arb, String key, String text) {
  final prefix = '  ${jsonEncode(key)}: ';
  final lines = arb.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (!line.startsWith(prefix)) continue;
    final cr = line.endsWith('\r') ? '\r' : '';
    final body = line.substring(0, line.length - cr.length).trimRight();
    final comma = body.endsWith(',') ? ',' : '';
    final value = body.substring(prefix.length, body.length - comma.length);
    try {
      if (jsonDecode(value) is! String) return null;
    } on FormatException {
      return null; // a value that runs over several lines
    }
    lines[i] = '$prefix${jsonEncode(text)}$comma$cr';
    return lines.join('\n');
  }
  return null;
}

/// Whether the ARB text [arb] holds exactly [expected].
bool _sameArb(String arb, Map<String, Object?> expected) {
  try {
    final got = (jsonDecode(arb) as Map).cast<String, Object?>();
    if (got.length != expected.length) return false;
    for (final MapEntry(:key, :value) in expected.entries) {
      if (value is String && got[key] != value) return false;
      if (!got.containsKey(key)) return false;
    }
    return true;
  } on Object {
    return false;
  }
}

String _set(Set<String> names) => '{${(names.toList()..sort()).join(', ')}}';
