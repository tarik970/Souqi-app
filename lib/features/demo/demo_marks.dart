import 'dart:ui' show Locale;

import '../../core/l10n/languages.dart';
import '../../l10n/generated/app_localizations.dart';

/// DEMO MODE: the first line of every TEXT the app sends out of a demo (a
/// WhatsApp message, a shared summary, the caption of a shared file), in
/// the language of the papers:
///
///     [DEMO] Demo mode — not a real document
///
/// The word DEMO itself is the same in every language, so whoever receives
/// it reads it. The papers themselves carry the mark in their own layout
/// (`InvoiceSettings.demoNotice`).
String demoTextMark(String languageCode) {
  final l10n = lookupAppLocalizations(Locale(normalizeLanguage(languageCode)));
  return '[DEMO] ${l10n.demoPaperLine}';
}
