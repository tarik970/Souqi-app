// HOW A TYPED NUMBER IS READ, AND HOW A NUMBER IS WRITTEN (app 1.1.1).
//
// The rule lives in lib/core/money/number_input.dart; this file is its
// definition by example. Both directions are covered: text → number
// (typing) and number → text (screens, papers, the text put back into a
// field).
import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/core/money/money_format.dart';

void main() {
  tearDown(RegionFormats.reset);

  void turkishApp() =>
      RegionFormats.apply(const RegionFormat(), appLanguage: 'tr');
  void arabicApp() =>
      RegionFormats.apply(const RegionFormat(), appLanguage: 'ar');
  void englishApp() =>
      RegionFormats.apply(const RegionFormat(), appLanguage: 'en');

  group('typedNumberToPlain — the same answer in every app', () {
    // Every case here must not depend on the number format.
    const same = <String, String?>{
      // No separator.
      '1250': '1250',
      '0': '0',
      ' 1250 ': '1250',
      // Rule 2: both separators — the last one is the decimal separator.
      '1.250,50': '1250.50',
      '1,250.50': '1250.50',
      '1.250.000,5': '1250000.5',
      '1,250,000.5': '1250000.5',
      '12.345,678': '12345.678',
      // Rule 3: one kind, more than once — thousands.
      '1.250.000': '1250000',
      '1,250,000': '1250000',
      // Rule 4: one separator, once — the decimal separator.
      '1250.50': '1250.50',
      '1250,50': '1250.50',
      '0,5': '0.5',
      '0.5': '0.5',
      '.5': '.5',
      ',5': '.5',
      '12.5': '12.5',
      '12,5': '12.5',
      '1250.5': '1250.5',
      '1250.500': '1250.500', // four digits before: not a thousands group
      '0.250': '0.250', // a group never starts with 0
      '1,250': '1.250', // a single comma is ALWAYS the decimal separator
      // Rule 1: Arabic-Indic and Persian digits, the Arabic separators.
      '١٢٥٠': '1250',
      '١٢٥٠٫٥٠': '1250.50',
      '١٬٢٥٠٫٥٠': '1250.50',
      '١٬٢٥٠': '1250',
      '١٢٥٠.٥٠': '1250.50',
      '١٢٥٠,٥٠': '1250.50',
      '١.٢٥٠,٥٠': '1250.50',
      '۱۲۵۰٫۵': '1250.5',
      // Spaces a pasted number may carry (space, NBSP, narrow NBSP).
      '1 250,50': '1250.50',
      '1\u00A0250,50': '1250.50',
      '1\u202F250,50': '1250.50',
      // Not numbers.
      '': null,
      '   ': null,
      '1.25,0,3': null,
      '1.2.3': null, // "thousands" that are not groups of three
      '12,34.5': null,
      '1.25,0.5': null,
      '1,250,50': null,
      '١٫٢٫٣': null,
      '١٬٢٥': null, // a thousands separator with two digits after it
      '١٫٥.2': null, // Arabic and Latin separators mixed
    };

    for (final language in ['ar', 'en', 'tr']) {
      test('in a $language app', () {
        RegionFormats.apply(const RegionFormat(), appLanguage: language);
        same.forEach((typed, plain) {
          expect(typedNumberToPlain(typed), plain, reason: '"$typed"');
        });
      });
    }
  });

  group('typedNumberToPlain — rule 5, the only case the format decides', () {
    // A single dot, one to three digits before it, exactly three after.
    const cases = ['1.250', '12.500', '125.000', '1.000'];

    test('1.250,50 app (Turkish): the dot groups thousands', () {
      turkishApp();
      expect(typedNumberToPlain('1.250'), '1250');
      expect(typedNumberToPlain('12.500'), '12500');
      expect(typedNumberToPlain('125.000'), '125000');
      expect(typedNumberToPlain('1.000'), '1000');
      // Arabic-Indic digits typed into a Turkish app follow the same rule.
      expect(typedNumberToPlain('١.٢٥٠'), '1250');
    });

    test('1,250.50 app (Arabic, English): the dot is the decimal point', () {
      for (final app in [arabicApp, englishApp]) {
        app();
        for (final typed in cases) {
          expect(typedNumberToPlain(typed), typed, reason: typed);
        }
      }
    });

    test('a manual number format decides it, whatever the language', () {
      RegionFormats.apply(
        const RegionFormat(numberStyle: NumberStyle.dotComma),
        appLanguage: 'ar',
      );
      expect(typedNumberToPlain('1.250'), '1250');
      RegionFormats.apply(
        const RegionFormat(numberStyle: NumberStyle.commaDot),
        appLanguage: 'tr',
      );
      expect(typedNumberToPlain('1.250'), '1.250');
    });
  });

  group('parseAmountMinor', () {
    test('Turkish app: "1.250,50" and "1250.50" are the same amount', () {
      turkishApp();
      expect(parseAmountMinor('1.250,50', decimals: 2), 125050);
      expect(parseAmountMinor('1250.50', decimals: 2), 125050);
      expect(parseAmountMinor('1250,50', decimals: 2), 125050);
      expect(parseAmountMinor('1,250.50', decimals: 2), 125050);
      expect(parseAmountMinor('١٢٥٠٫٥٠', decimals: 2), 125050);
      expect(parseAmountMinor('١.٢٥٠,٥٠', decimals: 2), 125050);
      expect(parseAmountMinor('1.250', decimals: 2), 125000);
      expect(parseAmountMinor('1.250', decimals: 0), 1250);
      expect(parseAmountMinor('12,5', decimals: 2), 1250);
    });

    test('Arabic app: as before 1.1.1, plus the Turkish way of writing', () {
      arabicApp();
      expect(parseAmountMinor('1250.50', decimals: 2), 125050);
      expect(parseAmountMinor('1250,50', decimals: 2), 125050);
      expect(parseAmountMinor('1.250,50', decimals: 2), 125050);
      expect(parseAmountMinor('1,250.50', decimals: 2), 125050);
      expect(parseAmountMinor('٢٫٥', decimals: 2), 250);
      // A single dot stays a decimal point: three fraction digits are too
      // many for a two-decimal currency, so the text is refused — never
      // silently read as 1250.
      expect(parseAmountMinor('1.250', decimals: 2), isNull);
      expect(parseAmountMinor('1.250', decimals: 3), 1250);
    });

    test('more fraction digits than the currency has: refused', () {
      turkishApp();
      expect(parseAmountMinor('1,234', decimals: 2), isNull);
      expect(parseAmountMinor('1.250,505', decimals: 2), isNull);
      expect(parseAmountMinor('2,5', decimals: 0), isNull);
    });

    test('a keypad buffer is PLAIN: its dot is always the decimal point', () {
      turkishApp();
      expect(parsePlainAmountMinor('1.250', decimals: 3), 1250);
      expect(parsePlainAmountMinor('1.250', decimals: 2), isNull);
      expect(parsePlainAmountMinor('1250.5', decimals: 2), 125050);
      expect(parsePlainAmountMinor('1,5', decimals: 2), isNull);
      expect(parsePlainQuantityThousandths('1.250'), 1250);
    });
  });

  group('quantities and rates', () {
    test('Turkish app', () {
      turkishApp();
      expect(parseQuantityThousandths('1,5'), 1500);
      expect(parseQuantityThousandths('1.5'), 1500);
      expect(parseQuantityThousandths('0,250'), 250);
      expect(parseQuantityThousandths('1.250'), 1250000); // 1250 pieces
      expect(parseQuantityThousandths('1,250'), 1250); // 1.25
      final rate = parseRateFraction('32,5');
      expect(rate.numerator / rate.denominator, 32.5);
      final big = parseRateFraction('13.000');
      expect(big.numerator / big.denominator, 13000);
    });

    test('Arabic app', () {
      arabicApp();
      expect(parseQuantityThousandths('1.250'), 1250);
      expect(parseQuantityThousandths('1,5'), 1500);
      final rate = parseRateFraction('13000');
      expect(rate.numerator / rate.denominator, 13000);
      final small = parseRateFraction('0.0000769');
      expect(small.numerator / small.denominator, closeTo(0.0000769, 1e-12));
    });
  });

  group('writing a number', () {
    test('automatic: by the language of the text', () {
      expect(formatMinor(125050, decimals: 2, locale: 'tr'), '1.250,50');
      expect(formatMinor(125050, decimals: 2, locale: 'en'), '1,250.50');
      expect(
        formatMinor(125050, decimals: 2, locale: 'tr', symbol: '₺'),
        '1.250,50 ₺',
      );
      expect(formatMinor(1250000, decimals: 0, locale: 'tr'), '1.250.000');
      expect(formatMinor(-5, decimals: 2, locale: 'tr'), '-0,05');
      expect(formatQuantity(1500, locale: 'tr'), '1,5');
      expect(formatQuantity(1250000, locale: 'tr'), '1.250');
      expect(formatQuantity(1500, locale: 'en'), '1.5');
    });

    test('an Arabic app with Turkish invoices: each text its own way', () {
      arabicApp();
      // The screen (app language) and the paper (invoice language).
      expect(formatMinor(125050, decimals: 2, locale: 'en'), '1,250.50');
      expect(formatMinor(125050, decimals: 2, locale: 'tr'), '1.250,50');
    });

    test('manual 1.250,50: everywhere, digit shapes stay the language\'s', () {
      RegionFormats.apply(
        const RegionFormat(numberStyle: NumberStyle.dotComma),
        appLanguage: 'en',
      );
      expect(formatMinor(125050, decimals: 2, locale: 'en'), '1.250,50');
      expect(formatMinor(125050, decimals: 2, locale: 'tr'), '1.250,50');
      final arabicIndic = formatMinor(125050, decimals: 2, locale: 'ar_EG');
      expect(arabicIndic, '١.٢٥٠,٥٠');
    });

    test('manual 1,250.50: everywhere', () {
      RegionFormats.apply(
        const RegionFormat(numberStyle: NumberStyle.commaDot),
        appLanguage: 'tr',
      );
      expect(formatMinor(125050, decimals: 2, locale: 'tr'), '1,250.50');
      expect(formatQuantity(1500, locale: 'tr'), '1.5');
    });

    test('the keypad shows what is typed in the format of the screen', () {
      turkishApp();
      expect(formatTypedNumber('1250000', 'tr'), '1.250.000');
      expect(formatTypedNumber('20.', 'tr'), '20,');
      expect(formatTypedNumber('9999.90', 'tr'), '9.999,90');
      expect(decimalSeparator('tr'), ',');
      expect(decimalSeparator('en'), '.');
    });

    test('dates keep their dots when digits are localized', () {
      expect(localizeDigitShapes('31.12.2026', 'tr'), '31.12.2026');
      expect(localizeDigitShapes('31.12.2026', 'ar_EG'), '٣١.١٢.٢٠٢٦');
    });
  });

  group('round trip: what a field is prefilled with reads back the same', () {
    const amounts = [0, 5, 50, 250, 1250, 125000, 125050, 99999999];
    const quantities = [1, 250, 500, 1000, 1250, 1500, 1250000, 12345678];

    for (final language in ['ar', 'en', 'tr']) {
      for (final style in NumberStyle.values) {
        test('$language app, ${style.db}', () {
          RegionFormats.apply(
            RegionFormat(numberStyle: style),
            appLanguage: language,
          );
          for (final decimals in [0, 2, 3]) {
            for (final minor in amounts) {
              final text = minorToInputText(minor, decimals: decimals);
              expect(
                parseAmountMinor(text, decimals: decimals),
                minor,
                reason: '$minor with $decimals decimals as "$text"',
              );
            }
          }
          for (final qty in quantities) {
            final text = quantityToInputText(qty);
            expect(parseQuantityThousandths(text), qty, reason: '"$text"');
          }
        });
      }
    }

    test('a Turkish-format field never shows a lone dot', () {
      turkishApp();
      // 1.25 of a three-decimal currency: "1.250" would be read as 1250.
      expect(minorToInputText(1250, decimals: 3), '1,250');
      expect(quantityToInputText(1250), '1,25');
      arabicApp();
      expect(minorToInputText(1250, decimals: 3), '1.250');
    });
  });
}
