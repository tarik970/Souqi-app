/// The languages Souqi speaks, in one place (app 1.1.1: Turkish joined
/// Arabic and English).
///
/// The app language and the invoice language are two settings, each one of
/// [supportedLanguages]. Arabic is right-to-left; English and Turkish are
/// left-to-right.
library;

/// Language codes, in the order the selectors show them.
const List<String> supportedLanguages = ['ar', 'en', 'tr'];

/// The language of a fresh install, and of a stored code nobody knows.
const String defaultLanguage = 'ar';

/// [code] when it is a language of the app, else Arabic — for a settings
/// row written by hand or by a newer version.
String normalizeLanguage(String? code) =>
    supportedLanguages.contains(code) ? code! : defaultLanguage;

/// Whether text in [languageCode] runs right to left.
bool isRtlLanguage(String languageCode) => languageCode.startsWith('ar');

/// The separator of a list written inside a sentence: "، " in Arabic.
String listSeparator(String languageCode) =>
    isRtlLanguage(languageCode) ? '، ' : ', ';

/// [text] with its first letter as a capital, the way [languageCode] writes
/// it. Turkish has two letters i: "i" becomes "İ" and "ı" becomes "I" —
/// `toUpperCase` alone would turn "iptal" into "Iptal".
String capitalizeFirst(String text, String languageCode) {
  if (text.isEmpty) return text;
  final first = text[0];
  final capital = languageCode.startsWith('tr') && first == 'i'
      ? 'İ'
      : first.toUpperCase();
  return capital + text.substring(1);
}

/// The Turkish names of what the app itself seeded — units, currencies and
/// price levels — by the English name they were seeded with.
///
/// The catalog tables hold an Arabic and an English name per row and no
/// Turkish one (no schema change for a language). A row the shop renamed or
/// added shows its "English" name in a Turkish app — which is where a
/// Turkish shop types its own names, the field being labelled "Name (Latin
/// letters)" there.
const Map<String, String> _turkishSeedNames = {
  // Units.
  'kg': 'kg',
  'g': 'g',
  'bag': 'Torba',
  'piece': 'Adet',
  'box': 'Kutu',
  'liter': 'Litre',
  'litre': 'Litre',
  'carton': 'Koli',
  'pack': 'Paket',
  // Currencies.
  'syrian pound': 'Suriye Lirası',
  'us dollar': 'ABD Doları',
  'turkish lira': 'Türk Lirası',
  'euro': 'Euro',
  // Price levels.
  'retail': 'Perakende',
  'wholesale': 'Toptan',
  'half wholesale': 'Yarı toptan',
  'semi-wholesale': 'Yarı toptan',
  'distributor': 'Distribütör',
  'special': 'Özel',
};

/// The name of a catalog row (unit, currency, price level) in
/// [languageCode], from its Arabic and English names.
///
/// Arabic → [ar]; English → [en]; Turkish → the Turkish name of a row the
/// app seeded (see [_turkishSeedNames]), else [en], else [ar].
String localizedName({
  required String ar,
  required String en,
  required String languageCode,
}) {
  if (languageCode == 'ar') return ar;
  if (languageCode == 'tr') {
    final seeded = _turkishSeedNames[en.trim().toLowerCase()];
    if (seeded != null) return seeded;
  }
  return en.trim().isEmpty ? ar : en;
}
