/// LEGAL & TAX settings of the shop's papers (app 1.1.1,
/// Settings → Invoice → Legal & tax). Everything here is the owner's choice
/// with a safe default; nothing is hard-coded into a paper.
///
/// Souqi documents are NOT official fiscal documents in any country: these
/// settings let a shop say so on its papers (the legal footer), name the
/// document in its own words, print its tax identity, and — if it wants —
/// show the tax inside its prices.
///
/// TEXTS PER INVOICE LANGUAGE. A paper is printed in the invoice language,
/// and the owner may switch that language, so each editable text is stored
/// once per language, in a row named `<key>_<language>`
/// ("doc_title_thermal_tr"). A row that does not exist means "the built-in
/// text of that language" (the l10n default — see
/// lib/features/invoice/legal_text.dart); an EMPTY row means "print
/// nothing".
library;

import '../../core/constants/settings_keys.dart';
import '../../core/l10n/languages.dart';
import 'tax.dart';

/// The texts of a paper the owner can rewrite, each per invoice language.
enum LegalText {
  /// The title of a thermal invoice ("Bilgi Fişi").
  titleThermal(SettingsKeys.docTitleThermal),

  /// The title of an A4 invoice ("Satış Belgesi").
  titleA4(SettingsKeys.docTitleA4),

  /// The legal footer line ("Bilgi Fişi — Mali değeri yoktur").
  footer(SettingsKeys.legalFooterText),

  /// What the tax is called on a paper ("KDV", "VAT").
  taxName(SettingsKeys.taxName);

  const LegalText(this.key);

  /// The settings key WITHOUT the language suffix.
  final String key;

  /// The settings row of this text in [languageCode].
  String rowFor(String languageCode) => '${key}_$languageCode';
}

class LegalSettings {
  const LegalSettings({
    this.texts = const {},
    this.footerEnabled,
    this.taxNumber = '',
    this.taxOffice = '',
    this.mersisNo = '',
    this.tradeRegistryNo = '',
    this.address = '',
    this.tax = TaxConfig.off,
  });

  /// The texts the owner wrote, by settings row ([LegalText.rowFor]). A
  /// text that is not in here is the built-in one of its language.
  final Map<String, String> texts;

  /// The legal footer switch. Null = never touched: ON for a Turkish
  /// invoice, off otherwise ([footerOn]).
  final bool? footerEnabled;

  // Business identity — all optional, printed in the header when filled.

  /// Tax number (VKN / TCKN in Turkey).
  final String taxNumber;

  /// Tax office ("Vergi Dairesi").
  final String taxOffice;
  final String mersisNo;
  final String tradeRegistryNo;
  final String address;

  /// The tax display (off by default).
  final TaxConfig tax;

  /// The owner's own [text] in [languageCode]; null = the built-in one.
  String? custom(LegalText text, String languageCode) =>
      texts[text.rowFor(languageCode)];

  /// Whether the legal footer line is printed on a paper in
  /// [languageCode].
  bool footerOn(String languageCode) => footerEnabled ?? languageCode == 'tr';

  bool get hasIdentity =>
      taxNumber.trim().isNotEmpty ||
      taxOffice.trim().isNotEmpty ||
      mersisNo.trim().isNotEmpty ||
      tradeRegistryNo.trim().isNotEmpty ||
      address.trim().isNotEmpty;

  factory LegalSettings.fromMap(Map<String, String> stored) {
    String value(String key) => stored[key] ?? SettingsKeys.defaults[key] ?? '';
    final footer = stored[SettingsKeys.legalFooterEnabled];
    return LegalSettings(
      texts: {
        for (final text in LegalText.values)
          for (final language in supportedLanguages)
            if (stored[text.rowFor(language)] != null)
              text.rowFor(language): stored[text.rowFor(language)]!,
      },
      footerEnabled: footer == null ? null : footer == '1',
      taxNumber: value(SettingsKeys.bizTaxNumber),
      taxOffice: value(SettingsKeys.bizTaxOffice),
      mersisNo: value(SettingsKeys.bizMersisNo),
      tradeRegistryNo: value(SettingsKeys.bizTradeRegistryNo),
      address: value(SettingsKeys.bizAddress),
      tax: TaxConfig.fromMap(stored),
    );
  }

  /// Rows for the `settings` table. A text never written and a footer
  /// switch never touched have no row: they stay "automatic".
  Map<String, String> toMap() => {
        ...texts,
        SettingsKeys.legalFooterEnabled: ?_flag(footerEnabled),
        SettingsKeys.bizTaxNumber: taxNumber,
        SettingsKeys.bizTaxOffice: taxOffice,
        SettingsKeys.bizMersisNo: mersisNo,
        SettingsKeys.bizTradeRegistryNo: tradeRegistryNo,
        SettingsKeys.bizAddress: address,
        ...tax.toMap(),
      };

  static String? _flag(bool? value) => value == null ? null : (value ? '1' : '0');

  /// These settings with [text] in [languageCode] rewritten to [value]
  /// ('' = print nothing).
  LegalSettings withText(LegalText text, String languageCode, String value) =>
      copyWith(texts: {...texts, text.rowFor(languageCode): value});

  LegalSettings copyWith({
    Map<String, String>? texts,
    bool? footerEnabled,
    String? taxNumber,
    String? taxOffice,
    String? mersisNo,
    String? tradeRegistryNo,
    String? address,
    TaxConfig? tax,
  }) =>
      LegalSettings(
        texts: texts ?? this.texts,
        footerEnabled: footerEnabled ?? this.footerEnabled,
        taxNumber: taxNumber ?? this.taxNumber,
        taxOffice: taxOffice ?? this.taxOffice,
        mersisNo: mersisNo ?? this.mersisNo,
        tradeRegistryNo: tradeRegistryNo ?? this.tradeRegistryNo,
        address: address ?? this.address,
        tax: tax ?? this.tax,
      );
}
