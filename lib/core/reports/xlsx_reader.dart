/// Reads the FIRST SHEET of an Excel workbook (.xlsx) as a table of texts —
/// the other half of `xlsx_writer.dart`, for the import of products (app
/// 2.0.6). Pure Dart, no Flutter, made to run in a background isolate.
///
/// Only what a price list needs: shared and inline strings, numbers, the
/// results of formulas, rows and cells that are left out. Formats, dates and
/// pictures are not looked at.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

enum XlsxProblem {
  /// The file of Excel 97–2003 (.xls), or a workbook with a password: both
  /// are the same kind of container.
  oldOrLocked,

  /// No Excel workbook at all, or a damaged one.
  notAWorkbook,

  tooLarge,
}

class XlsxReadException implements Exception {
  const XlsxReadException(this.problem);

  final XlsxProblem problem;

  @override
  String toString() => 'XlsxReadException(${problem.name})';
}

class XlsxValue {
  const XlsxValue(this.text, {this.isNumber = false});

  /// What the cell says. Of a number the PLAIN decimal ("19.99"), with a dot,
  /// whatever the file's language: see [plainNumber].
  final String text;

  final bool isNumber;

  @override
  bool operator ==(Object other) =>
      other is XlsxValue && other.text == text && other.isNumber == isNumber;

  @override
  int get hashCode => Object.hash(text, isNumber);

  @override
  String toString() => isNumber ? '#$text' : '"$text"';
}

class XlsxRow {
  const XlsxRow(this.number, this.cells);

  /// The row's number as Excel shows it.
  final int number;

  /// Column (0 = A) → value; empty cells are left out.
  final Map<int, XlsxValue> cells;
}

/// A file bigger than this is refused before it is unpacked.
const int xlsxMaxBytes = 20 * 1024 * 1024;

/// … and one whose parts would unpack to more than this.
const int xlsxMaxUnpacked = 160 * 1024 * 1024;

/// The rows of the first sheet of the workbook [bytes] that have anything in
/// them. Throws [XlsxReadException].
List<XlsxRow> readXlsx(Uint8List bytes) {
  if (bytes.length > xlsxMaxBytes) {
    throw const XlsxReadException(XlsxProblem.tooLarge);
  }
  if (bytes.length > 4 &&
      bytes[0] == 0xD0 &&
      bytes[1] == 0xCF &&
      bytes[2] == 0x11 &&
      bytes[3] == 0xE0) {
    throw const XlsxReadException(XlsxProblem.oldOrLocked);
  }
  if (bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4B) {
    throw const XlsxReadException(XlsxProblem.notAWorkbook);
  }
  try {
    final parts = <String, ArchiveFile>{};
    var unpacked = 0;
    for (final file in ZipDecoder().decodeBytes(bytes)) {
      if (!file.isFile) continue;
      unpacked += file.size;
      parts[_partName(file.name)] = file;
    }
    if (unpacked > xlsxMaxUnpacked) {
      throw const XlsxReadException(XlsxProblem.tooLarge);
    }
    String? read(String name) {
      final data = parts[_partName(name)]?.readBytes();
      return data == null ? null : utf8.decode(data, allowMalformed: true);
    }

    final sheet = read(_firstSheet(read));
    if (sheet == null) {
      throw const XlsxReadException(XlsxProblem.notAWorkbook);
    }
    final shared = read('xl/sharedStrings.xml');
    return _rows(sheet, shared == null ? const [] : _sharedStrings(shared));
  } on XlsxReadException {
    rethrow;
  } on Object {
    // Whatever a damaged file makes the unpacking or the reading trip over.
    throw const XlsxReadException(XlsxProblem.notAWorkbook);
  }
}

/// Part names are compared without case and without a leading slash.
String _partName(String name) =>
    (name.startsWith('/') ? name.substring(1) : name)
        .replaceAll(r'\', '/')
        .toLowerCase();

/// The part of the first sheet that is shown.
String _firstSheet(String? Function(String name) read) {
  final workbook = read('xl/workbook.xml');
  if (workbook == null) {
    throw const XlsxReadException(XlsxProblem.notAWorkbook);
  }
  String? first;
  String? shown;
  for (final tag in _tags(workbook)) {
    if (tag.closes || tag.name != 'sheet') continue;
    final id = tag.attribute('id', prefixed: true);
    if (id == null) continue;
    first ??= id;
    final state = tag.attribute('state');
    if (state == null || state == 'visible') {
      shown = id;
      break;
    }
  }
  final wanted = shown ?? first;
  final rels = read('xl/_rels/workbook.xml.rels');
  if (wanted != null && rels != null) {
    for (final tag in _tags(rels)) {
      if (tag.closes || tag.name != 'Relationship') continue;
      if (tag.attribute('Id') != wanted) continue;
      final target = tag.attribute('Target');
      if (target == null) break;
      return target.startsWith('/') ? target : 'xl/$target';
    }
  }
  return 'xl/worksheets/sheet1.xml';
}

List<String> _sharedStrings(String xml) {
  final out = <String>[];
  StringBuffer? item;
  var phonetic = false;
  for (final tag in _tags(xml)) {
    switch (tag.name) {
      case 'si':
        if (!tag.closes) item = StringBuffer();
        if (tag.closes || tag.empty) {
          out.add('${item ?? ''}');
          item = null;
        }
      // The reading aid of Japanese text is no part of the text.
      case 'rPh':
        phonetic = !tag.closes && !tag.empty;
      case 't':
        if (!tag.closes && !tag.empty && !phonetic) item?.write(tag.textAfter());
    }
  }
  return out;
}

List<XlsxRow> _rows(String xml, List<String> shared) {
  final out = <XlsxRow>[];
  var rowNo = 0;
  var column = -1;
  var type = 'n';
  String? value;
  StringBuffer? inline;
  Map<int, XlsxValue> cells = {};

  void endCell() {
    final text = switch (type) {
      's' => switch (int.tryParse(value?.trim() ?? '')) {
          final int index when index >= 0 && index < shared.length =>
            shared[index],
          _ => null,
        },
      'inlineStr' => inline?.toString(),
      _ => value,
    };
    if (text == null || text.trim().isEmpty) return;
    if (type == 'n') {
      final plain = plainNumber(text);
      cells[column] = plain == null
          ? XlsxValue(text.trim())
          : XlsxValue(plain, isNumber: true);
    } else {
      cells[column] = XlsxValue(text.trim());
    }
  }

  void endRow() {
    if (cells.isNotEmpty) out.add(XlsxRow(rowNo, cells));
    cells = {};
  }

  for (final tag in _tags(xml)) {
    switch (tag.name) {
      case 'row':
        if (tag.closes) {
          endRow();
          continue;
        }
        rowNo = int.tryParse(tag.attribute('r') ?? '') ?? rowNo + 1;
        column = -1;
        if (tag.empty) endRow();
      case 'c':
        if (tag.closes) {
          endCell();
          continue;
        }
        column = _columnOf(tag.attribute('r')) ?? column + 1;
        type = tag.attribute('t') ?? 'n';
        value = null;
        inline = null;
      case 'v':
        if (!tag.closes && !tag.empty) value = tag.textAfter();
      case 't':
        if (!tag.closes && !tag.empty) {
          (inline ??= StringBuffer()).write(tag.textAfter());
        }
      case 'sheetData':
        if (tag.closes) return out;
    }
  }
  return out;
}

/// "AB12" → 27.
int? _columnOf(String? reference) {
  if (reference == null) return null;
  var column = 0;
  for (final c in reference.codeUnits) {
    if (c < 0x41 || c > 0x5A) break;
    column = column * 26 + (c - 0x40);
  }
  return column == 0 ? null : column - 1;
}

final _whole = RegExp(r'^-?[0-9]{1,15}$');
final _exponent = RegExp(r'^(-?)([0-9])(?:\.([0-9]+))?e([+-][0-9]+)$');

/// The number an .xlsx file writes as [raw], as a plain decimal. Excel keeps
/// numbers as doubles and writes them out to the last bit ("19.989999999999998"
/// for 19.99, "6.21E+12" for a barcode): it shows 15 digits, and so does this.
/// Null when [raw] is no number.
String? plainNumber(String raw) {
  final text = raw.trim();
  if (_whole.hasMatch(text)) return text;
  final value = double.tryParse(text);
  if (value == null || !value.isFinite) return null;
  if (value == 0) return '0';
  final match = _exponent.firstMatch(value.toStringAsExponential(14))!;
  final digits = '${match[2]}${match[3] ?? ''}'.replaceFirst(RegExp(r'0+$'), '');
  final point = int.parse(match[4]!) + 1; // digits before the decimal point
  // (Nothing a shop writes is that big or that small.)
  if (point > 30 || point < -30) return null;
  final String plain;
  if (point <= 0) {
    plain = '0.${'0' * -point}$digits';
  } else if (digits.length <= point) {
    plain = digits.padRight(point, '0');
  } else {
    plain = '${digits.substring(0, point)}.${digits.substring(point)}';
  }
  return '${match[1]}$plain';
}

// ---- Just enough XML ---------------------------------------------------------

class _Tag {
  _Tag(this._xml, this._from, this._to, this.name, this.closes, this.empty);

  final String _xml;

  /// The tag between its angle brackets.
  final int _from;
  final int _to;

  /// Without its namespace prefix: `<x:row>` is a row.
  final String name;

  /// `</row>`.
  final bool closes;

  /// `<row/>`.
  final bool empty;

  /// [prefixed]: written with a namespace prefix (`r:id`), whichever.
  String? attribute(String name, {bool prefixed = false}) {
    var at = _from;
    while (true) {
      at = _xml.indexOf(name, at);
      if (at < 0 || at >= _to) return null;
      final before = _xml.codeUnitAt(at - 1);
      var end = at + name.length;
      final starts = prefixed ? before == 0x3A : before <= 0x20;
      if (starts) {
        while (end < _to && _xml.codeUnitAt(end) <= 0x20) {
          end++;
        }
        if (end < _to && _xml.codeUnitAt(end) == 0x3D) {
          end++;
          while (end < _to && _xml.codeUnitAt(end) <= 0x20) {
            end++;
          }
          final quote = _xml[end];
          final close = _xml.indexOf(quote, end + 1);
          if (close < 0 || close > _to) return null;
          return _unescape(_xml.substring(end + 1, close));
        }
      }
      at = end;
    }
  }

  /// The text up to the next tag.
  String textAfter() {
    final out = StringBuffer();
    var at = _to + 1;
    while (true) {
      final next = _xml.indexOf('<', at);
      if (next < 0) break;
      out.write(_unescape(_xml.substring(at, next)));
      if (!_xml.startsWith('<![CDATA[', next)) break;
      final end = _xml.indexOf(']]>', next);
      if (end < 0) break;
      out.write(_xml.substring(next + 9, end));
      at = end + 3;
    }
    return '$out';
  }
}

/// Every tag of [xml], in order. Comments, declarations and CDATA are passed
/// over.
Iterable<_Tag> _tags(String xml) sync* {
  var at = 0;
  while (true) {
    at = xml.indexOf('<', at);
    if (at < 0 || at + 1 >= xml.length) return;
    final next = xml.codeUnitAt(at + 1);
    if (next == 0x21 || next == 0x3F) {
      final (skip, length) = xml.startsWith('<!--', at)
          ? ('-->', 3)
          : xml.startsWith('<![CDATA[', at)
              ? (']]>', 3)
              : ('>', 1);
      final end = xml.indexOf(skip, at);
      if (end < 0) return;
      at = end + length;
      continue;
    }
    final closes = next == 0x2F;
    // (A `>` inside an attribute is allowed by XML, and never written by a
    // spreadsheet in the tags that are read here.)
    final end = xml.indexOf('>', at);
    if (end < 0) return;
    final from = at + (closes ? 2 : 1);
    var stop = from;
    var name = from;
    while (stop < end) {
      final c = xml.codeUnitAt(stop);
      if (c <= 0x20 || c == 0x2F) break;
      if (c == 0x3A) name = stop + 1;
      stop++;
    }
    yield _Tag(
      xml,
      from,
      end,
      xml.substring(name, stop),
      closes,
      xml.codeUnitAt(end - 1) == 0x2F,
    );
    at = end + 1;
  }
}

final _entity = RegExp('&(#x[0-9a-fA-F]+|#[0-9]+|amp|lt|gt|quot|apos);');

/// `_x000D_` is how Excel writes a control character.
final _escaped = RegExp('_x([0-9A-Fa-f]{4})_');

String _unescape(String text) {
  var out = text;
  if (out.contains('&')) {
    out = out.replaceAllMapped(_entity, (match) {
      final name = match[1]!;
      if (name.startsWith('#')) {
        final code = name[1] == 'x'
            ? int.parse(name.substring(2), radix: 16)
            : int.parse(name.substring(1));
        return code > 0 && code <= 0x10FFFF ? String.fromCharCode(code) : '';
      }
      return const {
        'amp': '&',
        'lt': '<',
        'gt': '>',
        'quot': '"',
        'apos': "'",
      }[name]!;
    });
  }
  if (out.contains('_x')) {
    out = out.replaceAllMapped(
      _escaped,
      (match) => String.fromCharCode(int.parse(match[1]!, radix: 16)),
    );
  }
  return out;
}
