import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/l10n/languages.dart';
import 'package:souqi/core/l10n/translations_csv.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:souqi/l10n/translation_table.dart';

import '../../tool/gen_translation_table.dart';

/// THE THREE LANGUAGES SAY THE SAME THINGS (app 1.1.1): every message of
/// the English template exists in Arabic and in Turkish, with the same
/// placeholders — and the Turkish file follows the rules a Turkish shop
/// expects (the vocabulary, the plural forms, never "Fatura" by default).
Map<String, Object?> _arb(String language) =>
    (jsonDecode(File('lib/l10n/app_$language.arb').readAsStringSync()) as Map)
        .cast<String, Object?>();

Map<String, String> _messages(Map<String, Object?> arb) => {
      for (final MapEntry(:key, :value) in arb.entries)
        if (!key.startsWith('@')) key: value! as String,
    };

/// The selectors of every `{x, plural, …}` block of [message], each with
/// the forms it has: `[('n', {'=1', 'other'})]`.
List<(String, Set<String>)> _plurals(String message) {
  final found = <(String, Set<String>)>[];
  final head = RegExp(r'\{\s*(\w+)\s*,\s*plural\s*,');
  for (final match in head.allMatches(message)) {
    final forms = <String>{};
    var depth = 0;
    final form = StringBuffer();
    for (var i = match.end; i < message.length; i++) {
      final char = message[i];
      if (char == '{') {
        if (depth == 0) {
          forms.add(form.toString().trim());
          form.clear();
        }
        depth++;
      } else if (char == '}') {
        if (depth == 0) break;
        depth--;
      } else if (depth == 0) {
        form.write(char);
      }
    }
    found.add((match[1]!, forms));
  }
  return found;
}

void main() {
  final en = _messages(_arb('en'));
  final ar = _messages(_arb('ar'));
  final tr = _messages(_arb('tr'));

  group('key parity', () {
    test('Arabic, English and Turkish have exactly the same keys', () {
      expect(en, isNotEmpty);
      expect(ar.keys.toSet().difference(en.keys.toSet()), isEmpty,
          reason: 'only in Arabic');
      expect(tr.keys.toSet().difference(en.keys.toSet()), isEmpty,
          reason: 'only in Turkish');
      expect(en.keys.toSet().difference(ar.keys.toSet()), isEmpty,
          reason: 'missing in Arabic');
      expect(en.keys.toSet().difference(tr.keys.toSet()), isEmpty,
          reason: 'missing in Turkish');
    });

    test('in the same order, so the three files read side by side', () {
      expect(ar.keys.toList(), en.keys.toList());
      expect(tr.keys.toList(), en.keys.toList());
    });

    test('no message is empty', () {
      for (final MapEntry(key: language, value: messages)
          in {'en': en, 'ar': ar, 'tr': tr}.entries) {
        for (final MapEntry(:key, value: text) in messages.entries) {
          expect(text.trim(), isNotEmpty, reason: '$language $key');
        }
      }
    });

    test('the English template carries the @metadata', () {
      // The Turkish file has none; the two entries the Arabic file has had
      // since 1.1.0 say what the template says.
      final template = _arb('en');
      expect(_arb('tr').keys.where((k) => k.startsWith('@') && k != '@@locale'),
          isEmpty);
      for (final MapEntry(:key, :value) in _arb('ar').entries) {
        if (!key.startsWith('@') || key == '@@locale') continue;
        expect(value, template[key], reason: key);
      }
      expect(_arb('tr')['@@locale'], 'tr');
      expect(_arb('ar')['@@locale'], 'ar');
    });

    test('the app is built for exactly these three languages', () {
      expect(supportedLanguages, ['ar', 'en', 'tr']);
      expect(
        {for (final l in AppLocalizations.supportedLocales) l.languageCode},
        {'ar', 'en', 'tr'},
      );
    });
  });

  group('placeholders', () {
    test('every message takes the same placeholders in all three', () {
      final problems = <String>[];
      for (final MapEntry(:key, value: template) in en.entries) {
        final wanted = icuPlaceholders(template);
        for (final MapEntry(key: language, value: messages)
            in {'ar': ar, 'tr': tr}.entries) {
          final Set<String> got;
          try {
            got = icuPlaceholders(messages[key]!);
          } on FormatException catch (error) {
            problems.add('$language $key: ${error.message}');
            continue;
          }
          if (got.length != wanted.length || !got.containsAll(wanted)) {
            problems.add('$language $key: $got instead of $wanted');
          }
        }
      }
      expect(problems, isEmpty, reason: problems.join('\n'));
    });

    test('every placeholder of the template is declared in its @metadata',
        () {
      final arb = _arb('en');
      final problems = <String>[];
      for (final MapEntry(:key, value: template) in en.entries) {
        final names = icuPlaceholders(template);
        if (names.isEmpty) continue;
        final meta = arb['@$key'];
        final declared = meta is Map && meta['placeholders'] is Map
            ? (meta['placeholders'] as Map).keys.toSet()
            : const <Object?>{};
        if (!declared.containsAll(names)) {
          problems.add('$key: $names declared as $declared');
        }
      }
      expect(problems, isEmpty, reason: problems.join('\n'));
    });
  });

  group('plurals', () {
    test('the same messages are plural in all three, on the same selector',
        () {
      for (final MapEntry(:key, value: template) in en.entries) {
        // A translation may say the two counts of a message in another
        // order.
        final wanted = [for (final (name, _) in _plurals(template)) name]
          ..sort();
        for (final messages in [ar, tr]) {
          expect(
            [for (final (name, _) in _plurals(messages[key]!)) name]..sort(),
            wanted,
            reason: key,
          );
        }
      }
    });

    test('every plural has an "other" form', () {
      for (final messages in [en, ar, tr]) {
        for (final MapEntry(:key, value: text) in messages.entries) {
          for (final (_, forms) in _plurals(text)) {
            expect(forms, contains('other'), reason: key);
          }
        }
      }
    });

    test('Arabic: one, two, a few (3–10), many (11–99) and the rest', () {
      var count = 0;
      for (final MapEntry(:key, value: text) in ar.entries) {
        for (final (_, forms) in _plurals(text)) {
          count++;
          expect(forms, containsAll(['=1', '=2', 'few', 'many', 'other']),
              reason: key);
        }
      }
      expect(count, greaterThan(40));
    });

    test('Turkish: the noun stays singular after a number', () {
      // "1 gün", "7 gün": Turkish needs no more than "other" (and a form
      // for exactly one where the sentence reads better with it).
      for (final MapEntry(:key, value: text) in tr.entries) {
        for (final (_, forms) in _plurals(text)) {
          expect(forms.difference({'=0', '=1', 'one', 'other'}), isEmpty,
              reason: key);
        }
      }
    });

    test('what the app says: "7 أيام", not "7 يوم"', () {
      final arabic = lookupAppLocalizations(const Locale('ar'));
      expect(arabic.retentionDays(1, '1'), 'بعد يوم واحد');
      expect(arabic.retentionDays(2, '2'), 'بعد يومين');
      expect(arabic.retentionDays(3, '3'), 'بعد 3 أيام');
      expect(arabic.retentionDays(7, '7'), 'بعد 7 أيام');
      expect(arabic.retentionDays(10, '10'), 'بعد 10 أيام');
      expect(arabic.retentionDays(11, '11'), 'بعد 11 يوماً');
      expect(arabic.retentionDays(30, '30'), 'بعد 30 يوماً');
      expect(arabic.retentionDays(99, '99'), 'بعد 99 يوماً');
      expect(arabic.retentionDays(100, '100'), 'بعد 100 يوم');
      expect(arabic.retentionDays(103, '103'), 'بعد 103 أيام');
      expect(arabic.unitInUse(1), contains('منتج واحد'));
      expect(arabic.unitInUse(2), contains('منتجين'));
      expect(arabic.unitInUse(5), contains('5 منتجات'));
      expect(arabic.unitInUse(25), contains('25 منتجاً'));

      final turkish = lookupAppLocalizations(const Locale('tr'));
      expect(turkish.retentionDays(1, '1'), '1 gün sonra');
      expect(turkish.retentionDays(7, '7'), '7 gün sonra');
      expect(turkish.unitInUse(3), contains('3 ürün'));

      final english = lookupAppLocalizations(const Locale('en'));
      expect(english.retentionDays(1, '1'), contains('1 day'));
      expect(english.retentionDays(7, '7'), contains('7 days'));
    });
  });

  group('Turkish wording', () {
    test('the words a Turkish shop uses', () {
      expect(tr['navSale'], 'Satış');
      expect(tr['debtsTitle'], 'Veresiye');
      expect(tr['receiptTitle'], 'Tahsilat makbuzu');
      expect(tr['accountStatement'], 'Hesap ekstresi');
      expect(tr['invoiceCopyMark'], 'KOPYA');
      expect(tr['invoiceVoidMark'], 'İPTAL');
      expect(tr['receiptReversedMark'], 'İPTAL');
      expect(tr['shopTypeWholesale'], 'Toptan');
      expect(tr['languageTurkish'], 'Türkçe');
      final all = tr.values.join('\n');
      for (final word in ['Fiş', 'İade', 'İptal', 'Perakende', 'Koli']) {
        expect(all, contains(word), reason: word);
      }
    });

    test('the built-in titles and the legal line', () {
      expect(tr['docTitleThermalDefault'], 'Bilgi Fişi');
      expect(tr['docTitleA4Default'], 'Satış Belgesi');
      expect(tr['legalFooterDefault'], 'Bilgi Fişi — Mali değeri yoktur');
      expect(tr['taxNameDefault'], 'KDV');
      expect(
        tr['legalNotOfficialNote'],
        'Souqi belgeleri resmî mali belge değildir; mali müşavirinize '
        'danışın.',
      );
      expect(
        en['legalNotOfficialNote'],
        'Souqi documents are not official fiscal documents; check with your '
        'accountant.',
      );
    });

    test('nothing calls a paper "Fatura" or "e-Arşiv" — only the warnings '
        'about those words do', () {
      const warnings = {'faturaWarningTitle', 'faturaWarningMessage',
          'legalTitlesHint'};
      final pattern = RegExp('fatura|e-ar[sş]iv', caseSensitive: false);
      final offenders = [
        for (final MapEntry(:key, value: text) in tr.entries)
          if (!warnings.contains(key) && pattern.hasMatch(text)) key,
      ];
      expect(offenders, isEmpty);
      // The warnings themselves name both.
      expect(tr['faturaWarningMessage'], contains('e-Fatura'));
      expect(tr['faturaWarningMessage'], contains('e-Arşiv'));
    });

    test('Turkish text is written with Turkish letters', () {
      // Two texts SHOW Arabic on purpose: the name of the Arabic language
      // and the letters the duplicate search treats as equal.
      const showsArabic = {'languageArabic', 'mergeDuplicatesHint'};
      final all = [
        for (final MapEntry(:key, :value) in tr.entries)
          if (!showsArabic.contains(key)) value,
      ].join(' ');
      // (No Turkish word starts with ğ, so no text has a capital one.)
      for (final letter in 'çğıİöşüÇÖŞÜ'.split('')) {
        expect(all, contains(letter), reason: letter);
      }
      // No Arabic letter slipped into the Turkish file.
      expect(all.runes.any((r) => r >= 0x0600 && r <= 0x06FF), isFalse);
    });
  });

  group('the review table', () {
    test('lib/l10n/translation_table.dart is up to date with the ARB files',
        () {
      final committed = File('lib/l10n/translation_table.dart')
          .readAsStringSync()
          .replaceAll('\r\n', '\n');
      expect(
        committed,
        buildTranslationTable(),
        reason: 'run: dart run tool/gen_translation_table.dart',
      );
    });

    test('it holds every message in its three languages', () {
      expect(translationTable.keys.toList(), en.keys.toList());
      for (final MapEntry(:key, value: texts) in translationTable.entries) {
        expect(texts, [ar[key], en[key], tr[key]], reason: key);
      }
    });
  });
}
