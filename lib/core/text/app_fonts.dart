/// The two bundled font families and which one leads in which language
/// (app 1.1.1).
///
/// TAJAWAL is the app's font: Arabic, with Latin letters and digits. Its
/// Latin has no ğ, ş, İ, Ğ, Ş (and no ₺), so Turkish text set in it alone
/// loses letters — as boxes on a screen without system fonts, as nothing at
/// all in a PDF.
///
/// BARLOW (SIL Open Font License, assets/fonts/Barlow-OFL.txt) is the Latin
/// companion: every Turkish letter and the lira sign, three weights like
/// Tajawal's, and the same natural line height (1.2 em), so a screen keeps
/// its rows whichever of the two a line is set in.
///
/// THE RULE, for the screens, the printed raster and the PDFs alike:
/// - Turkish text is set in Barlow, with Tajawal behind it for an Arabic
///   name on a Turkish paper — so a word is never half one font and half
///   the other;
/// - Arabic and English text is set in Tajawal, as it always was, with
///   Barlow behind it for a Turkish letter in a customer's name.
///
/// Both are assets of the app: nothing is ever downloaded.
library;

/// Arabic + basic Latin.
const String arabicFontFamily = 'Tajawal';

/// Latin with full Turkish coverage.
const String latinFontFamily = 'Barlow';

/// The family text in [languageCode] is set in.
String fontFamilyFor(String languageCode) =>
    languageCode.startsWith('tr') ? latinFontFamily : arabicFontFamily;

/// The family behind it, for what the first one has no glyph for.
List<String> fontFallbackFor(String languageCode) =>
    languageCode.startsWith('tr')
        ? const [arabicFontFamily]
        : const [latinFontFamily];

/// The font files, for what is not laid out by Flutter (the PDFs) and for
/// the tests that load the real fonts.
abstract final class FontAssets {
  static const String arabicRegular = 'assets/fonts/Tajawal-Regular.ttf';
  static const String arabicMedium = 'assets/fonts/Tajawal-Medium.ttf';
  static const String arabicBold = 'assets/fonts/Tajawal-Bold.ttf';
  static const String latinRegular = 'assets/fonts/Barlow-Regular.ttf';
  static const String latinMedium = 'assets/fonts/Barlow-Medium.ttf';
  static const String latinBold = 'assets/fonts/Barlow-Bold.ttf';
}
