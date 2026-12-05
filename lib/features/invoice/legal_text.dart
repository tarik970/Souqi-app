/// What the LEGAL & TAX settings print (app 1.1.1) — the texts every paper
/// shares, resolved in the INVOICE language: the owner's own wording when
/// there is one, the built-in text of that language otherwise.
///
/// Pure functions of the settings and the localizations: the thermal
/// widgets, the A4 documents and the settings screen all ask here, so a
/// title or a tax line reads the same on every paper.
library;

import '../../domain/models/invoice_settings.dart';
import '../../domain/models/legal_settings.dart';
import '../../domain/models/tax.dart';
import '../../l10n/generated/app_localizations.dart';
import 'invoice_text.dart';

/// The built-in [text] of the language [l10n] speaks.
///
/// THE TWO TITLES have one only in Turkish ("Bilgi Fişi" on the thermal
/// receipt, "Satış Belgesi" on the A4 document): an Arabic or English
/// paper never had a title line — its heading is "Invoice no. 152" — and
/// gets none until the owner writes one.
String defaultLegalText(LegalText text, AppLocalizations l10n) =>
    switch (text) {
      LegalText.titleThermal =>
        l10n.localeName == 'tr' ? l10n.docTitleThermalDefault : '',
      LegalText.titleA4 =>
        l10n.localeName == 'tr' ? l10n.docTitleA4Default : '',
      LegalText.footer => l10n.legalFooterDefault,
      LegalText.taxName => l10n.taxNameDefault,
    };

/// [text] as a paper in the settings' invoice language prints it, trimmed;
/// '' = nothing is printed.
String legalText(
  InvoiceSettings settings,
  LegalText text,
  AppLocalizations l10n,
) =>
    (settings.legal.custom(text, settings.language) ??
            defaultLegalText(text, l10n))
        .trim();

/// The legal footer line of a paper, or '' when it is switched off (or
/// written empty).
String legalFooterLine(InvoiceSettings settings, AppLocalizations l10n) =>
    settings.legal.footerOn(settings.language)
        ? legalText(settings, LegalText.footer, l10n)
        : '';

/// The shop's tax identity as header lines: (label, value) for the filled
/// fields, in the order they are printed. The address has no label — it is
/// printed as it is.
List<(String label, String value)> legalIdentityLines(
  InvoiceSettings settings,
  AppLocalizations l10n,
) {
  final legal = settings.legal;
  return [
    if (legal.address.trim().isNotEmpty) ('', legal.address.trim()),
    if (legal.taxOffice.trim().isNotEmpty)
      (l10n.legalTaxOfficeLabel, legal.taxOffice.trim()),
    if (legal.taxNumber.trim().isNotEmpty)
      (l10n.legalTaxNumberLabel, legal.taxNumber.trim()),
    if (legal.mersisNo.trim().isNotEmpty)
      (l10n.legalMersisLabel, legal.mersisNo.trim()),
    if (legal.tradeRegistryNo.trim().isNotEmpty)
      (l10n.legalTradeRegistryLabel, legal.tradeRegistryNo.trim()),
  ];
}

/// A rate as a paper writes it: "%20" in Turkish, "20%" elsewhere, "%8,5".
String taxRateText(int rateBp, AppLocalizations l10n) => l10n.percentValue(
      formatBasisPoints(rateBp, locale: l10n.localeName),
    );

/// One printed line of a tax breakdown.
class TaxLine {
  const TaxLine(this.label, this.minor, {this.isTotal = false});

  final String label;
  final int minor;

  /// The "total tax" line of an invoice with more than one rate.
  final bool isTotal;
}

/// The tax of an invoice as the lines a paper prints between the discount
/// and the total: per rate the base ("Matrah %20") and the tax
/// ("KDV %20"), then the total tax when there is more than one rate.
List<TaxLine> taxLines(
  TaxBreakdown tax,
  InvoiceSettings settings,
  AppLocalizations l10n,
) {
  final name = legalText(settings, LegalText.taxName, l10n);
  return [
    for (final group in tax.groups) ...[
      TaxLine(
        l10n.taxBaseLine(taxRateText(group.rateBp, l10n)),
        group.baseMinor,
      ),
      TaxLine(
        l10n.taxAmountLine(name, taxRateText(group.rateBp, l10n)),
        group.taxMinor,
      ),
    ],
    if (tax.groups.length > 1)
      TaxLine(l10n.taxTotalLine(name), tax.taxMinor, isTotal: true),
  ];
}
