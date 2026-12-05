import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:souqi/app.dart';
import 'package:souqi/core/text/app_fonts.dart';
import 'package:souqi/features/debts/report/debt_report_pdf.dart';

import '../features/report_test_utils.dart';

/// EVERY TURKISH LETTER IS REALLY DRAWN (app 1.1.1) — on the screens, on
/// the printed raster (which is the same Flutter text, captured) and in the
/// PDFs the pdf package lays out itself.
///
/// Tajawal, the app's font, has no ğ, ş, İ, Ğ, Ş and no ₺. Barlow is
/// bundled for them: the font of Turkish text, and the fallback behind
/// Tajawal everywhere else.

/// The twelve letters Turkish adds to the basic Latin alphabet.
const turkishLetters = 'çğıİöşüÇĞÖŞÜ';

/// Each of them with the plain letter it must NOT be drawn as.
const baseLetters = {
  'ç': 'c',
  'ğ': 'g',
  'ı': 'i',
  'İ': 'I',
  'ö': 'o',
  'ş': 's',
  'ü': 'u',
  'Ç': 'C',
  'Ğ': 'G',
  'Ö': 'O',
  'Ş': 'S',
  'Ü': 'U',
};

/// Two pangrams — every letter of the Turkish alphabet between them, in
/// both cases — and a line a shop prints.
const pangram = 'Pijamalı hasta yağız şoföre çabucak güvendi.';
const pangramCaps = 'PİJAMALI HASTA YAĞIZ ŞOFÖRE ÇABUCAK GÜVENDİ.';
const shopLine = 'Fiş no 152 · İade · Toplam 1.250,50 ₺ · KDV %20';

ByteData _file(String path) =>
    ByteData.sublistView(File(path).readAsBytesSync());

/// The code points a font file has a glyph for.
Set<int> _coverage(String asset) =>
    TtfParser(_file(asset)).charToGlyphIndexMap.keys.toSet();

void main() {
  group('the font files', () {
    const barlow = [
      FontAssets.latinRegular,
      FontAssets.latinMedium,
      FontAssets.latinBold,
    ];
    const tajawal = [
      FontAssets.arabicRegular,
      FontAssets.arabicMedium,
      FontAssets.arabicBold,
    ];

    test('Barlow has every Turkish letter and the lira sign, in every '
        'weight', () {
      for (final asset in barlow) {
        final has = _coverage(asset);
        for (final rune in '$turkishLetters₺'.runes) {
          expect(has, contains(rune),
              reason: '$asset: ${String.fromCharCode(rune)}');
        }
        // And everything else a Turkish paper is written with.
        for (final rune
            in '$pangram$pangramCaps$shopLine 0123456789 %.,:;-–—/()«»"\''
                .runes) {
          if (rune == 0x20) continue;
          expect(has, contains(rune),
              reason: '$asset: ${String.fromCharCode(rune)}');
        }
      }
    });

    test('which is why it is bundled: Tajawal alone would lose letters', () {
      // If a newer Tajawal ever covers them this fails — good news, and the
      // moment to decide whether Barlow is still needed.
      for (final asset in tajawal) {
        final has = _coverage(asset);
        final missing = [
          for (final rune in turkishLetters.runes)
            if (!has.contains(rune)) String.fromCharCode(rune),
        ];
        expect(missing, containsAll(['ğ', 'ş', 'İ', 'Ğ', 'Ş']), reason: asset);
      }
    });

    test('between the two families nothing of either language is missing',
        () {
      for (var i = 0; i < 3; i++) {
        final both = _coverage(barlow[i]).union(_coverage(tajawal[i]));
        for (final rune
            in '$turkishLetters₺ السكر الناعم ٠١٢٣٤٥٦٧٨٩ Sugar 123'.runes) {
          if (rune == 0x20) continue;
          expect(both, contains(rune), reason: String.fromCharCode(rune));
        }
      }
    });

    test('both families are assets of the app, with the license', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      for (final asset in [...barlow, ...tajawal]) {
        expect(File(asset).existsSync(), isTrue, reason: asset);
        expect(pubspec, contains('- asset: $asset'), reason: asset);
      }
      expect(pubspec, contains('- family: $latinFontFamily'));
      expect(pubspec, contains('- family: $arabicFontFamily'));
      expect(File('assets/fonts/Barlow-OFL.txt').readAsStringSync(),
          contains('SIL Open Font License'));
    });

    test('the rule: Turkish leads with Barlow, the others with Tajawal', () {
      expect(fontFamilyFor('tr'), 'Barlow');
      expect(fontFallbackFor('tr'), ['Tajawal']);
      for (final language in ['ar', 'en']) {
        expect(fontFamilyFor(language), 'Tajawal');
        expect(fontFallbackFor(language), ['Barlow']);
      }
    });
  });

  group('the PDF fonts', () {
    late ReportFonts fonts;
    setUpAll(() async => fonts = await testReportFonts());

    /// Lays [text] out with the page theme of a document in [language];
    /// gives the drawn words, the fonts they were drawn with and the "Unable
    /// to find a font" warnings.
    ({List<String> words, Set<String> fontNames, List<String> warnings}) layOut(
      String text, {
      required String language,
      bool bold = false,
    }) {
      final document = PdfDocument();
      final page = PdfPage(document);
      final recorder = _Recorder(page);
      final context =
          pw.Context(document: document, page: page, canvas: recorder);
      final widget = pw.Theme(
        data: fonts.themeFor(language),
        child: pw.Directionality(
          textDirection: language == 'ar'
              ? pw.TextDirection.rtl
              : pw.TextDirection.ltr,
          child: pw.Text(
            text,
            style: bold ? pw.TextStyle(fontWeight: pw.FontWeight.bold) : null,
          ),
        ),
      );
      final warnings = <String>[];
      runZoned(
        () {
          widget.layout(context, const pw.BoxConstraints(maxWidth: 500));
          widget.paint(context);
        },
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) => line.contains('Unable to find')
              ? warnings.add(line)
              : parent.print(zone, line),
        ),
      );
      return (
        words: [for (final run in recorder.runs) run.text],
        fontNames: {for (final run in recorder.runs) run.font},
        warnings: warnings,
      );
    }

    test('a Turkish document: the pangram, no missing glyph, one font', () {
      for (final bold in [false, true]) {
        for (final text in [pangram, pangramCaps, shopLine]) {
          final line = layOut(text, language: 'tr', bold: bold);
          expect(line.warnings, isEmpty, reason: text);
          expect(line.words.join(' '), text);
          expect(line.fontNames, hasLength(1),
              reason: 'no word is half one font and half the other');
          expect(line.fontNames.single, contains('Barlow'));
        }
      }
    });

    test('every Turkish letter on its own, regular and bold', () {
      for (final bold in [false, true]) {
        for (final letter in '$turkishLetters₺'.split('')) {
          final line = layOut(letter, language: 'tr', bold: bold);
          expect(line.warnings, isEmpty, reason: letter);
          expect(line.words, [letter]);
        }
      }
    });

    test('an Arabic or English document with a Turkish name in it: the '
        'fallback draws the letters Tajawal lacks', () {
      for (final language in ['ar', 'en']) {
        for (final bold in [false, true]) {
          final line = layOut('Işık Çağrı Şükrü', language: language, bold: bold);
          expect(line.warnings, isEmpty, reason: language);
          expect(line.words.join(), contains('ş'));
          expect(line.words.join(), contains('ğ'));
        }
      }
    });

    test('a Turkish document with an Arabic name in it', () {
      final line = layOut('Müşteri: أحمد', language: 'tr');
      expect(line.warnings, isEmpty);
      expect(line.fontNames, hasLength(2), reason: 'Barlow, then Tajawal');
    });

    test('without the Latin pair the same text DOES warn (the capture '
        'works)', () {
      final only = ReportFonts(regular: fonts.regular, bold: fonts.bold);
      final warnings = <String>[];
      final document = PdfDocument();
      final page = PdfPage(document);
      final context = pw.Context(
        document: document,
        page: page,
        canvas: _Recorder(page),
      );
      final widget = pw.Theme(
        data: only.themeFor('tr'),
        child: pw.Text(pangram),
      );
      runZoned(
        () {
          widget.layout(context, const pw.BoxConstraints(maxWidth: 500));
          widget.paint(context);
        },
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) => line.contains('Unable to find')
              ? warnings.add(line)
              : parent.print(zone, line),
        ),
      );
      expect(warnings, isNotEmpty);
    });
  });

  group('the screens and the printed raster', () {
    setUpAll(() async {
      for (final (family, assets) in [
        (
          arabicFontFamily,
          [
            FontAssets.arabicRegular,
            FontAssets.arabicMedium,
            FontAssets.arabicBold,
          ]
        ),
        (
          latinFontFamily,
          [
            FontAssets.latinRegular,
            FontAssets.latinMedium,
            FontAssets.latinBold,
          ]
        ),
      ]) {
        final loader = FontLoader(family);
        for (final asset in assets) {
          loader.addFont(Future.value(_file(asset)));
        }
        await loader.load();
      }
    });

    /// The style every text of a screen or a paper in [language] starts
    /// from.
    TextStyle styleFor(String language, FontWeight weight) => TextStyle(
          fontFamily: fontFamilyFor(language),
          fontFamilyFallback: fontFallbackFor(language),
          fontSize: 40,
          fontWeight: weight,
          color: const Color(0xFF000000),
        );

    TextPainter laidOut(String text, TextStyle style) => TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: TextDirection.ltr,
        )..layout();

    /// The picture of [text]: black on white, 96 × 96.
    Future<Uint8List> picture(
      WidgetTester tester,
      String text,
      TextStyle style,
    ) async {
      final pixels = await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder)
          ..drawRect(
            const Rect.fromLTWH(0, 0, 96, 96),
            Paint()..color = const Color(0xFFFFFFFF),
          );
        laidOut(text, style).paint(canvas, const Offset(24, 16));
        final image = await recorder.endRecording().toImage(96, 96);
        final data = await image.toByteData();
        image.dispose();
        return data!.buffer.asUint8List();
      });
      return pixels!;
    }

    int ink(Uint8List rgba) {
      var dark = 0;
      for (var i = 0; i < rgba.length; i += 4) {
        if (rgba[i] < 128) dark++;
      }
      return dark;
    }

    bool same(Uint8List a, Uint8List b) {
      for (var i = 0; i < a.length; i++) {
        if (a[i] != b[i]) return false;
      }
      return true;
    }

    for (final language in ['tr', 'ar', 'en']) {
      testWidgets('[$language] each Turkish letter is drawn as itself, in '
          'the three weights', (tester) async {
        for (final weight in [
          FontWeight.w400,
          FontWeight.w500,
          FontWeight.w700,
        ]) {
          final style = styleFor(language, weight);
          // What a letter NO font has looks like here (a private-use code
          // point): the picture a missing glyph would give.
          final missing =
              await picture(tester, String.fromCharCode(0xE000), style);
          for (final MapEntry(key: letter, value: base)
              in baseLetters.entries) {
            final drawn = await picture(tester, letter, style);
            final reason = '$letter at $weight';
            expect(ink(drawn), greaterThan(20), reason: reason);
            expect(same(drawn, missing), isFalse,
                reason: '$reason is a missing-glyph box');
            expect(same(drawn, await picture(tester, base, style)), isFalse,
                reason: '$reason is drawn as "$base"');
          }
          // The lira sign too.
          final lira = await picture(tester, '₺', style);
          expect(same(lira, missing), isFalse, reason: '₺ at $weight');
          expect(ink(lira), greaterThan(20));
        }
      });
    }

    testWidgets('a word is never half one font and half another: Turkish '
        'text is all Barlow; elsewhere only the letters Tajawal lacks are',
        (tester) async {
      // The letters Tajawal has no glyph for.
      const lacking = 'ğİşĞŞ';
      for (final weight in [FontWeight.w400, FontWeight.w500, FontWeight.w700]) {
        TextStyle only(String family) => TextStyle(
              fontFamily: family,
              fontSize: 40,
              fontWeight: weight,
              color: const Color(0xFF000000),
            );
        for (final letter in turkishLetters.split('')) {
          final reason = '$letter at $weight';
          final barlow = await picture(tester, letter, only(latinFontFamily));
          // Turkish text: every one of them is Barlow's, also those Tajawal
          // has a glyph of its own for.
          expect(
            same(await picture(tester, letter, styleFor('tr', weight)), barlow),
            isTrue,
            reason: '[tr] $reason',
          );
          for (final language in ['ar', 'en']) {
            final drawn =
                await picture(tester, letter, styleFor(language, weight));
            if (lacking.contains(letter)) {
              // Borrowed from the bundled Barlow, not from whatever font
              // the phone has.
              expect(same(drawn, barlow), isTrue,
                  reason: '[$language] $reason');
            } else {
              expect(
                same(drawn, await picture(tester, letter, only(arabicFontFamily))),
                isTrue,
                reason: '[$language] $reason',
              );
            }
          }
        }
        // A whole Turkish sentence is as wide in the Turkish style as in
        // Barlow alone: no glyph of it came from elsewhere.
        expect(
          laidOut(pangram + pangramCaps, styleFor('tr', weight)).width,
          laidOut(pangram + pangramCaps, only(latinFontFamily)).width,
        );
      }
    });

    testWidgets('the app theme sets Turkish text in Barlow over Tajawal',
        (tester) async {
      late TextStyle turkish;
      late TextStyle arabic;
      for (final language in ['tr', 'ar']) {
        await tester.pumpWidget(MaterialApp(
          // A new app per language: a theme change is animated.
          key: ValueKey(language),
          theme: buildTheme(language),
          home: Builder(builder: (context) {
            final style = Theme.of(context).textTheme.bodyMedium!;
            if (language == 'tr') {
              turkish = style;
            } else {
              arabic = style;
            }
            return Scaffold(body: Text(pangram));
          }),
        ));
        expect(tester.takeException(), isNull);
      }
      expect(turkish.fontFamily, 'Barlow');
      expect(turkish.fontFamilyFallback, ['Tajawal']);
      expect(arabic.fontFamily, 'Tajawal');
      expect(arabic.fontFamilyFallback, ['Barlow']);
      // Every text style of the Turkish theme, not only the default one.
      final theme = buildTheme('tr').textTheme;
      for (final style in [
        theme.bodyLarge,
        theme.bodyMedium,
        theme.titleLarge,
        theme.labelLarge,
        theme.headlineSmall,
      ]) {
        expect(style!.fontFamily, 'Barlow');
        expect(style.fontFamilyFallback, ['Tajawal']);
      }
    });

    testWidgets('a Turkish row is never taller than the Arabic / English one',
        (tester) async {
      // Every screen was fitted with Tajawal's line height: Barlow's must
      // not need more.
      for (final weight in [FontWeight.w400, FontWeight.w700]) {
        final turkish = laidOut('Satış 123', styleFor('tr', weight)).height;
        final english = laidOut('Sale 123', styleFor('en', weight)).height;
        expect(turkish, lessThanOrEqualTo(english));
      }
    });
  });
}

/// Records what a pdf widget draws instead of writing it out.
class _Recorder extends PdfGraphics {
  _Recorder(PdfPage page) : super(page, PdfStream());

  final runs = <({String text, String font})>[];

  @override
  void drawString(
    PdfFont font,
    double size,
    String s,
    double x,
    double y, {
    double? charSpace,
    double? wordSpace,
    double? scale,
    PdfTextRenderingMode mode = PdfTextRenderingMode.fill,
    double? rise,
  }) =>
      runs.add((text: s, font: font.fontName));
}
