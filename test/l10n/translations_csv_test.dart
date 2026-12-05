import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/l10n/translations_csv.dart';
import 'package:souqi/l10n/translation_table.dart';

/// THE REVIEW ROUND-TRIP (app 1.1.1): "Export translations" writes one CSV
/// (key, Arabic, English, Turkish); a reviewer corrects the Turkish column;
/// tool/import_translations.dart reads it back into app_tr.arb. What comes
/// back must be exactly what the reviewer wrote — or be refused, loudly.
void main() {
  const enArb = '''
{
  "@@locale": "en",
  "save": "Save",

  "greeting": "Hello {name}",
  "@greeting": {"placeholders":{"name":{"type":"String"}}},
  "days": "{n, plural, =1{1 day} other{{count} days}}",
  "@days": {"placeholders":{"n":{"type":"int"},"count":{"type":"String"}}},
  "note": "Total, with \\"tax\\"",
  "last": "Last"
}
''';
  const trArb = '''
{
  "@@locale": "tr",
  "save": "Kaydet",

  "greeting": "Merhaba {name}",
  "days": "{n, plural, =1{1 gün} other{{count} gün}}",
  "note": "Toplam, \\"vergi\\" dahil",
  "last": "Son"
}
''';

  String csv(List<List<String>> rows) => encodeCsv([
        translationCsvHeader,
        ...rows,
      ]);

  Map<String, Object?> parsed(String arb) =>
      (jsonDecode(arb) as Map).cast<String, Object?>();

  group('the CSV text', () {
    test('every field is quoted; quotes, commas and line breaks survive',
        () {
      const rows = [
        ['key', 'ar', 'en', 'tr'],
        ['a', 'نص، مع فاصلة', 'Text, with a comma', 'Virgüllü, metin'],
        ['b', 'قال "نعم"', 'He said "yes"', '"Evet" dedi'],
        ['c', 'سطر\nثانٍ', 'Two\nlines', 'İki\nsatır'],
        ['d', '', ' padded ', ';semi;colons;'],
      ];
      final text = encodeCsv(rows);
      expect(text.codeUnitAt(0), 0xFEFF, reason: 'a byte-order mark first');
      expect(text, contains('"He said ""yes"""'));
      expect(text, endsWith('\r\n'));
      expect(decodeCsv(text), rows);
    });

    test('what a spreadsheet program saves is read too', () {
      // No byte-order mark, LF only, bare fields.
      expect(decodeCsv('key,ar,en,tr\nsave,حفظ,Save,Kaydet\n'), [
        ['key', 'ar', 'en', 'tr'],
        ['save', 'حفظ', 'Save', 'Kaydet'],
      ]);
      // Excel on a Turkish or Arabic Windows: semicolons.
      expect(
        decodeCsv('key;ar;en;tr\r\nsave;حفظ;Save;"Kaydet; sakla"\r\n'),
        [
          ['key', 'ar', 'en', 'tr'],
          ['save', 'حفظ', 'Save', 'Kaydet; sakla'],
        ],
      );
      // Tabs.
      expect(decodeCsv('key\tar\ten\ttr\nsave\tحفظ\tSave\tKaydet'), [
        ['key', 'ar', 'en', 'tr'],
        ['save', 'حفظ', 'Save', 'Kaydet'],
      ]);
      // Blank lines are no rows.
      expect(decodeCsv('key,ar,en,tr\n\n\nsave,a,b,c\n\n'), hasLength(2));
    });

    test('a quote that is never closed is an error, not a guess', () {
      expect(() => decodeCsv('key,ar,en,tr\nsave,"a,b,c\n'),
          throwsFormatException);
    });
  });

  group('the export', () {
    test('holds every message of the app, a row each, under the header',
        () {
      final rows = decodeCsv(translationsCsv(translationTable));
      expect(rows.first, ['key', 'ar', 'en', 'tr']);
      expect(rows, hasLength(translationTable.length + 1));
      for (final row in rows.skip(1)) {
        expect(row, hasLength(4), reason: row.first);
        expect([row[1], row[2], row[3]], translationTable[row.first],
            reason: row.first);
      }
    });

    test('exported and read back unchanged, the real file changes nothing',
        () {
      final tr = File('lib/l10n/app_tr.arb').readAsStringSync();
      final result = importTranslationsCsv(
        csv: translationsCsv(translationTable),
        enArb: File('lib/l10n/app_en.arb').readAsStringSync(),
        trArb: tr,
      );
      expect(result.changed, isEmpty);
      expect(result.rejected, isEmpty);
      expect(result.unknownKeys, isEmpty);
      expect(result.arb, tr, reason: 'not one byte of app_tr.arb moves');
    });
  });

  group('the import', () {
    test('a corrected text replaces the old one — and only its own line',
        () {
      final result = importTranslationsCsv(
        csv: csv([
          ['save', 'حفظ', 'Save', 'Sakla'],
          ['greeting', '', 'Hello {name}', 'Selam {name}!'],
          ['last', '', 'Last', 'Son'], // unchanged
        ]),
        enArb: enArb,
        trArb: trArb,
      );
      expect(result.changed, ['save', 'greeting']);
      expect(result.rejected, isEmpty);
      expect(result.unknownKeys, isEmpty);
      expect(
        result.arb,
        trArb
            .replaceFirst('"Kaydet"', '"Sakla"')
            .replaceFirst('"Merhaba {name}"', '"Selam {name}!"'),
        reason: 'the blank line and every other line are as they were',
      );
    });

    test('quotes and line breaks in a correction are stored as JSON', () {
      final result = importTranslationsCsv(
        csv: csv([
          ['note', '', '', 'Toplam: "KDV" dahil\nikinci satır'],
          ['last', '', '', 'Sonuncu'],
        ]),
        enArb: enArb,
        trArb: trArb,
      );
      final arb = parsed(result.arb);
      expect(arb['note'], 'Toplam: "KDV" dahil\nikinci satır');
      expect(arb['last'], 'Sonuncu');
      expect(arb['save'], 'Kaydet');
      expect(arb.keys.toList(), parsed(trArb).keys.toList());
      // The last entry of the file still has no comma after it.
      expect(result.arb.trimRight(), endsWith('"last": "Sonuncu"\n}'));
    });

    test('an empty cell changes nothing: the reviewer left it alone', () {
      final result = importTranslationsCsv(
        csv: csv([
          ['save', 'حفظ', 'Save', ''],
          ['greeting', '', '', '   '],
        ]),
        enArb: enArb,
        trArb: trArb,
      );
      expect(result.changed, isEmpty);
      expect(result.arb, trArb);
    });

    test('a correction that loses or renames a placeholder is REFUSED', () {
      final result = importTranslationsCsv(
        csv: csv([
          ['greeting', '', '', 'Merhaba'], // {name} lost
          ['days', '', '', '{n, plural, =1{1 gün} other{{sayı} gün}}'],
          ['save', '', '', 'Sakla {name}'], // one the message never had
          ['last', '', '', 'Sonuncu'],
        ]),
        enArb: enArb,
        trArb: trArb,
      );
      expect(result.rejected.keys, ['greeting', 'days', 'save']);
      expect(result.rejected['greeting'], contains('{name}'));
      expect(result.changed, ['last']);
      final arb = parsed(result.arb);
      expect(arb['greeting'], 'Merhaba {name}', reason: 'the old text stays');
      expect(arb['days'], contains('{count} gün'));
      expect(arb['save'], 'Kaydet');
    });

    test('unbalanced braces are refused', () {
      final result = importTranslationsCsv(
        csv: csv([
          ['greeting', '', '', 'Merhaba {name'],
          ['days', '', '', '{n, plural, =1{1 gün} other{{count} gün}'],
          ['save', '', '', 'Kaydet}'],
        ]),
        enArb: enArb,
        trArb: trArb,
      );
      expect(result.rejected.keys, ['greeting', 'days', 'save']);
      expect(result.changed, isEmpty);
      expect(result.arb, trArb);
    });

    test('a plural may be rewritten as long as it takes the same names', () {
      final result = importTranslationsCsv(
        csv: csv([
          ['days', '', '', '{n, plural, other{{count} gün}}'],
        ]),
        enArb: enArb,
        trArb: trArb,
      );
      expect(result.changed, ['days']);
      expect(parsed(result.arb)['days'], '{n, plural, other{{count} gün}}');
    });

    test('keys the app does not have are listed and left out', () {
      final result = importTranslationsCsv(
        csv: csv([
          ['noSuchKey', '', '', 'Bir şey'],
          ['@greeting', '', '', 'x'],
          ['save', '', '', 'Sakla'],
        ]),
        enArb: enArb,
        trArb: trArb,
      );
      expect(result.unknownKeys, ['noSuchKey', '@greeting']);
      expect(result.changed, ['save']);
      expect(parsed(result.arb).containsKey('noSuchKey'), isFalse);
    });

    test('only the "tr" column is read, wherever the reviewer moved it',
        () {
      final result = importTranslationsCsv(
        csv: encodeCsv([
          ['tr', 'notes', 'key', 'en'],
          ['Sakla', 'better word', 'save', 'CHANGED ENGLISH'],
        ]),
        enArb: enArb,
        trArb: trArb,
      );
      expect(result.changed, ['save']);
      expect(parsed(result.arb)['save'], 'Sakla');
    });

    test('a file without the "key" and "tr" columns is refused', () {
      expect(
        () => importTranslationsCsv(
          csv: 'name,text\nsave,Sakla\n',
          enArb: enArb,
          trArb: trArb,
        ),
        throwsFormatException,
      );
      expect(
        () => importTranslationsCsv(csv: '', enArb: enArb, trArb: trArb),
        throwsFormatException,
      );
    });

    test('a file saved with semicolons by Excel imports the same', () {
      final result = importTranslationsCsv(
        csv: 'key;ar;en;tr\r\nsave;حفظ;Save;Sakla\r\n'
            'greeting;;;"Selam; {name}"\r\n',
        enArb: enArb,
        trArb: trArb,
      );
      expect(result.changed, ['save', 'greeting']);
      expect(parsed(result.arb)['greeting'], 'Selam; {name}');
    });
  });

  group('icuPlaceholders', () {
    test('plain, repeated and nested names', () {
      expect(icuPlaceholders('no names'), isEmpty);
      expect(icuPlaceholders('{a} and {b} and {a}'), {'a', 'b'});
      expect(
        icuPlaceholders(
            '{n, plural, =1{one {x}} few{{count} of {y}} other{{count}}}'),
        {'n', 'x', 'count', 'y'},
      );
      expect(
        icuPlaceholders('{kind, select, a{A {p}} other{{q}}} {r}'),
        {'kind', 'p', 'q', 'r'},
      );
    });

    test('what is not a message', () {
      for (final bad in ['{', '}', '{a', 'a}', '{a b}', '{}', '{n, plural, x{']) {
        expect(() => icuPlaceholders(bad), throwsFormatException, reason: bad);
      }
    });
  });
}
