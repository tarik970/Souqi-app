import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/utils/normalize.dart';

void main() {
  group('normalizeDigits', () {
    test('converts Arabic-Indic digits', () {
      expect(normalizeDigits('٠١٢٣٤٥٦٧٨٩'), '0123456789');
    });

    test('converts Extended Arabic-Indic digits', () {
      expect(normalizeDigits('۰۱۲۳۴۵۶۷۸۹'), '0123456789');
    });

    test('leaves other characters untouched', () {
      expect(normalizeDigits('abc ع ١٢-34'), 'abc ع 12-34');
    });

    test('returns the same string when nothing changes', () {
      expect(normalizeDigits('hello 123'), 'hello 123');
    });
  });

  group('normalizePhone', () {
    test('keeps digits only', () {
      expect(normalizePhone('+963 (94) 123-456'), '96394123456');
    });

    test('converts Arabic-Indic digits first', () {
      expect(normalizePhone('٠٩٤١ ٢٣٤ ٥٦٧'), '0941234567');
    });

    test('strips letters from phones', () {
      expect(normalizePhone('ext. 12 phone 34'), '1234');
    });
  });

  group('normalizeCode (account numbers, voucher codes)', () {
    test('trims, removes spaces and dashes, uppercases', () {
      expect(normalizeCode('  ab-12 34 cd  '), 'AB1234CD');
    });

    test('never strips letters', () {
      expect(normalizeCode('SY-abc-001'), 'SYABC001');
    });

    test('keeps leading zeros', () {
      expect(normalizeCode('000-123'), '000123');
    });

    test('converts Arabic-Indic digits', () {
      expect(normalizeCode('كرت-١٢٣'), 'كرت123');
    });

    test('removes unicode dashes and NBSP', () {
      expect(normalizeCode('12–34 56'), '123456');
    });
  });

  group('normalizeName', () {
    test('trims, collapses whitespace, lowercases', () {
      expect(normalizeName('  Sugar   Fine '), 'sugar fine');
    });

    test('converts Arabic-Indic digits', () {
      expect(normalizeName('انترنت ١٠٠ غيغا'), 'انترنت 100 غيغا');
      expect(normalizeName('Sugar 5 KG'), 'sugar 5 kg');
      expect(normalizeName('Coca-Cola 330ml'), 'coca-cola 330ml');
      expect(normalizeName('أحمد إبراهيم'), 'احمد ابراهيم');
      expect(normalizeName('مَدْرَسَة'), 'مدرسه');
      expect(normalizeName('شاي أخضر'), 'شاي اخضر');
    });

    test('Latin letters are case-insensitive', () {
      expect(normalizeName('PEPSI Max'), normalizeName('pepsi max'));
    });

    test('unifies the alef variants أ / إ / آ', () {
      expect(normalizeName('أرز'), 'ارز');
      expect(normalizeName('إبرة'), normalizeName('ابره'));
      expect(normalizeName('آيس كريم'), normalizeName('ايس كريم'));
    });

    test('ة reads as ه and ى as ي', () {
      expect(normalizeName('قهوة'), 'قهوه');
      expect(normalizeName('قهوة'), normalizeName('قهوه'));
      expect(normalizeName('حلوى'), normalizeName('حلوي'));
    });

    test('removes tatweel and diacritics', () {
      expect(normalizeName('ســـكر'), 'سكر');
      expect(normalizeName('سُكَّر'), 'سكر');
    });

    test('removes invisible direction and joiner marks', () {
      final rlm = String.fromCharCode(0x200F);
      final zwnj = String.fromCharCode(0x200C);
      expect(normalizeName('$rlmسكر$zwnj'), 'سكر');
    });

    test('drops a leading "ال" from every word', () {
      expect(normalizeName('السكر'), 'سكر');
      expect(normalizeName('السكر الناعم'), 'سكر ناعم');
      expect(normalizeName('سكر الناعم'), 'سكر ناعم');
      // After the alef is unified: "الأرز" is "أرز".
      expect(normalizeName('الأرز'), normalizeName('أرز'));
    });

    test('keeps short words that merely start with "ال"', () {
      expect(normalizeName('ال'), 'ال');
      expect(normalizeName('ألف ليلة'), 'الف ليله');
    });

    test('every variant of one name normalizes to the same text', () {
      const variants = [
        'سكر ناعم',
        'السكر الناعم',
        '  سكر   ناعم ',
        'سُكَّر ناعِم',
        'ســكر نــاعم',
      ];
      expect(variants.map(normalizeName).toSet(), {'سكر ناعم'});
    });

    test('text made only of marks normalizes to nothing', () {
      expect(normalizeName(' ـــ '), '');
    });
  });

  // App 1.1.1. Turkish has four letters where English has two: İ/i (dotted)
  // and I/ı (dotless). Search does not know which language a name is in, so
  // the four are read as one letter.
  group('normalizeName — Turkish casing', () {
    test('İSTANBUL and istanbul are one name', () {
      expect(normalizeName('İSTANBUL'), 'istanbul');
      expect(normalizeName('istanbul'), 'istanbul');
      expect(normalizeName('İstanbul'), 'istanbul');
      // Typed on a keyboard without İ.
      expect(normalizeName('ISTANBUL'), 'istanbul');
    });

    test('IŞIK and ışık are one name', () {
      expect(normalizeName('IŞIK'), normalizeName('ışık'));
      expect(normalizeName('Işık'), normalizeName('ışık'));
      expect(normalizeName('IŞIK'), 'isik');
    });

    test('a capital İ leaves no stray combining dot behind', () {
      // Dart lowercases "İ" to "i" + U+0307; the name must hold neither.
      final normalized = normalizeName('İİİ');
      expect(normalized, 'iii');
      expect(normalized.codeUnits, everyElement(0x69));
      // "i" + a combining dot above typed by hand is the same letter.
      expect(normalizeName('i${String.fromCharCode(0x0307)}nci'), 'inci');
    });

    // A seller in a hurry, or on a keyboard without Turkish letters, types
    // "sut" for "süt": for SEARCH the marked letters are their plain ones,
    // the way أ is ا.
    test('ş ç ğ ö ü are s c g o u, in both cases', () {
      expect(normalizeName('çğöşü'), 'cgosu');
      expect(normalizeName('ÇĞÖŞÜ'), 'cgosu');
      expect(normalizeName('Çay Şeker Öğle Ürün'), 'cay seker ogle urun');
      expect(normalizeName('şeker'), normalizeName('seker'));
    });

    test('typed without the Turkish letters, the name is the same name', () {
      const pairs = {
        'sut': 'süt',
        'cay': 'çay',
        'isik': 'ışık',
        'sogan': 'soğan',
        'SÜT': 'süt',
        'SUT': 'Süt',
        'ISIK': 'Işık',
        'CAY': 'ÇAY',
        'SOGAN': 'SOĞAN',
        'gozluk': 'GÖZLÜK',
        'kagit': 'Kâğıt',
        'dukkan': 'dükkân',
      };
      pairs.forEach((typed, name) {
        expect(normalizeName(typed), normalizeName(name),
            reason: '$typed / $name');
      });
      expect(normalizeName('süt'), 'sut');
      expect(normalizeName('çay'), 'cay');
      expect(normalizeName('ışık'), 'isik');
      expect(normalizeName('soğan'), 'sogan');
      expect(normalizeName('SÜT'), 'sut');
    });

    test('the same letters written as a letter and a combining mark', () {
      String mark(int code) => String.fromCharCode(code);
      // s + cedilla, c + cedilla, g + breve, o / u + diaeresis.
      expect(normalizeName('s${mark(0x0327)}eker'), 'seker');
      expect(normalizeName('C${mark(0x0327)}ay'), 'cay');
      expect(normalizeName('sog${mark(0x0306)}an'), 'sogan');
      expect(normalizeName('So${mark(0x0308)}zlu${mark(0x0308)}k'), 'sozluk');
      expect(normalizeName('ka${mark(0x0302)}r'), 'kar');
      // A mark after a letter it makes no Turkish letter with is not ours
      // to drop.
      expect(normalizeName('e${mark(0x0308)}'), 'e${mark(0x0308)}');
    });

    test('other marked letters are not folded: only the Turkish ones', () {
      expect(normalizeName('Café'), 'café');
      expect(normalizeName('Señor'), 'señor');
      expect(normalizeName('Straße'), 'straße');
    });

    test('a search text finds the name whatever the casing', () {
      const stored = ['İSTANBUL TOPTAN', 'Işık Market', 'KİRAZ', 'Ilık süt'];
      const typed = [
        'istanbul', 'ışık', 'IŞIK', 'kiraz', 'KIRAZ', 'ılık', //
        'isik', 'ISIK', 'ilik sut', 'SÜT', 'sut',
      ];
      const finds = [0, 1, 1, 2, 2, 3, 1, 1, 3, 3, 3];
      for (var i = 0; i < typed.length; i++) {
        final hit = stored.indexWhere(
          (name) => normalizeName(name).contains(normalizeName(typed[i])),
        );
        expect(hit, finds[i], reason: typed[i]);
      }
    });

    test('English and Arabic names normalize exactly as before', () {
      expect(normalizeName('IRON Pipe'), 'iron pipe');
      expect(normalizeName('Indomie'), 'indomie');
      expect(normalizeName('PEPSI Max'), 'pepsi max');
      expect(normalizeName('السكر الناعم'), 'سكر ناعم');
      expect(normalizeName('قهوة'), 'قهوه');
      expect(normalizeName('انترنت ١٠٠ غيغا'), 'انترنت 100 غيغا');
      expect(normalizeName('Sugar 5 KG'), 'sugar 5 kg');
      expect(normalizeName('Coca-Cola 330ml'), 'coca-cola 330ml');
      expect(normalizeName('أحمد إبراهيم'), 'احمد ابراهيم');
      expect(normalizeName('مَدْرَسَة'), 'مدرسه');
      expect(normalizeName('شاي أخضر'), 'شاي اخضر');
    });

    test('hasFoldedLatinLetter marks every name 1.1.1 reads differently', () {
      expect(hasFoldedLatinLetter('İstanbul'), isTrue);
      expect(hasFoldedLatinLetter('ışık'), isTrue);
      expect(hasFoldedLatinLetter('i${String.fromCharCode(0x0307)}'), isTrue);
      for (final letter in 'şŞçÇğĞöÖüÜâÂîÎûÛ'.split('')) {
        expect(hasFoldedLatinLetter('a${letter}b'), isTrue, reason: letter);
      }
      // An ASCII "I" always lowercased to "i": nothing changed for it.
      expect(hasFoldedLatinLetter('ISTANBUL'), isFalse);
      expect(hasFoldedLatinLetter('Sugar 5 kg'), isFalse);
      expect(hasFoldedLatinLetter('سكر ناعم'), isFalse);
      expect(hasFoldedLatinLetter('أحمد ١٢٣'), isFalse);
    });

    test('a name without one of those letters is what 1.1.0 made of it', () {
      // What 1.1.0 did, for names without Arabic letters to fold.
      for (final name in ['Sugar 5 KG', 'IRON Pipe', 'Café Señor']) {
        expect(hasFoldedLatinLetter(name), isFalse, reason: name);
        expect(normalizeName(name), name.toLowerCase(), reason: name);
      }
      // …and every name the fold changes is marked.
      for (final name in ['süt', 'ÇAY', 'ışık', 'SOĞAN', 'Kâğıt']) {
        expect(hasFoldedLatinLetter(name), isTrue, reason: name);
        expect(normalizeName(name), isNot(name.toLowerCase()), reason: name);
      }
    });

    test('codes are not names: they keep their own rule', () {
      expect(normalizeCode('tr-ı1'), 'TRI1');
      expect(normalizeCode('ab-12'), 'AB12');
    });
  });
}
