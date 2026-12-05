import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/domain/models/legal_settings.dart';
import 'package:souqi/domain/models/tax.dart';
import 'package:souqi/features/invoice/legal_settings_screen.dart';
import 'package:souqi/features/invoice/legal_text.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';

/// LEGAL & TAX SETTINGS (app 1.1.1): what a paper prints by default, what
/// the owner can rewrite, and that nothing is hard-coded — every text is a
/// setting per invoice language with a safe built-in default.
void main() {
  tearDown(RegionFormats.reset);

  AppLocalizations l10n(String language) =>
      lookupAppLocalizations(Locale(language));

  InvoiceSettings settings(
    String language, [
    LegalSettings legal = const LegalSettings(),
  ]) =>
      InvoiceSettings(language: language, legal: legal);

  String text(InvoiceSettings s, LegalText which) =>
      legalText(s, which, l10n(s.language));

  group('the document title', () {
    test('Turkish papers: "Bilgi Fişi" on thermal, "Satış Belgesi" on A4',
        () {
      final s = settings('tr');
      expect(text(s, LegalText.titleThermal), 'Bilgi Fişi');
      expect(text(s, LegalText.titleA4), 'Satış Belgesi');
    });

    test('never "Fatura" or "e-Arşiv" by default, in any language', () {
      final pattern = RegExp('fatura|e-ar[sş]iv', caseSensitive: false);
      for (final language in ['ar', 'en', 'tr']) {
        for (final which in [LegalText.titleThermal, LegalText.titleA4]) {
          expect(pattern.hasMatch(text(settings(language), which)), isFalse,
              reason: '$language $which');
        }
      }
    });

    test('Arabic and English papers have no title line, as before 1.1.1',
        () {
      for (final language in ['ar', 'en']) {
        final s = settings(language);
        expect(text(s, LegalText.titleThermal), '');
        expect(text(s, LegalText.titleA4), '');
      }
    });

    test('the owner\'s own title is used, per document type and language',
        () {
      final legal = const LegalSettings()
          .withText(LegalText.titleThermal, 'tr', '  Satış Fişi ')
          .withText(LegalText.titleA4, 'tr', 'Teslim Belgesi')
          .withText(LegalText.titleA4, 'en', 'Sales note');
      expect(text(settings('tr', legal), LegalText.titleThermal),
          'Satış Fişi');
      expect(text(settings('tr', legal), LegalText.titleA4), 'Teslim Belgesi');
      expect(text(settings('en', legal), LegalText.titleA4), 'Sales note');
      // The other language and the other document are untouched.
      expect(text(settings('en', legal), LegalText.titleThermal), '');
      expect(text(settings('ar', legal), LegalText.titleA4), '');
    });

    test('an empty title prints nothing, even in Turkish', () {
      final legal =
          const LegalSettings().withText(LegalText.titleThermal, 'tr', '');
      expect(text(settings('tr', legal), LegalText.titleThermal), '');
      expect(text(settings('tr', legal), LegalText.titleA4), 'Satış Belgesi');
    });
  });

  group('the "Fatura" warning', () {
    test('a title that says Fatura is recognised, however it is typed', () {
      for (final title in [
        'Fatura',
        'FATURA',
        'fatura',
        'Satış Faturası',
        'SATIŞ FATURASI',
        'e-Fatura',
        'Proforma fatura',
        ' fatura ',
      ]) {
        expect(mentionsFatura(title), isTrue, reason: title);
      }
    });

    test('other titles are not', () {
      for (final title in [
        '',
        'Bilgi Fişi',
        'Satış Belgesi',
        'Teslim Fişi',
        'Invoice',
        'فاتورة',
      ]) {
        expect(mentionsFatura(title), isFalse, reason: title);
      }
    });
  });

  group('the legal footer line', () {
    test('ON by default for a Turkish paper, with the built-in line', () {
      final s = settings('tr');
      expect(s.legal.footerOn('tr'), isTrue);
      expect(legalFooterLine(s, l10n('tr')),
          'Bilgi Fişi — Mali değeri yoktur');
    });

    test('off by default for Arabic and English papers', () {
      for (final language in ['ar', 'en']) {
        expect(legalFooterLine(settings(language), l10n(language)), '');
      }
    });

    test('switched on for another language: that language\'s own line', () {
      const legal = LegalSettings(footerEnabled: true);
      expect(
        legalFooterLine(settings('en', legal), l10n('en')),
        'Information receipt — not a fiscal document',
      );
      expect(legalFooterLine(settings('ar', legal), l10n('ar')), isNotEmpty);
    });

    test('switched off: nothing, in Turkish too', () {
      const legal = LegalSettings(footerEnabled: false);
      expect(legalFooterLine(settings('tr', legal), l10n('tr')), '');
    });

    test('the owner\'s own line replaces the built-in one', () {
      final legal = const LegalSettings()
          .withText(LegalText.footer, 'tr', 'Mali değeri yoktur.');
      expect(legalFooterLine(settings('tr', legal), l10n('tr')),
          'Mali değeri yoktur.');
      // Written empty: the switch is on and nothing is printed.
      final empty = const LegalSettings().withText(LegalText.footer, 'tr', '');
      expect(legalFooterLine(settings('tr', empty), l10n('tr')), '');
    });
  });

  group('the business identity', () {
    test('nothing filled in: no line at all', () {
      expect(const LegalSettings().hasIdentity, isFalse);
      for (final language in ['ar', 'en', 'tr']) {
        expect(legalIdentityLines(settings(language), l10n(language)), isEmpty);
      }
    });

    test('only the filled fields, the address first and without a label',
        () {
      const legal = LegalSettings(
        taxNumber: ' 1234567890 ',
        taxOffice: 'Kadıköy',
        address: 'Çarşı Cad. No: 5',
      );
      expect(legal.hasIdentity, isTrue);
      expect(legalIdentityLines(settings('tr', legal), l10n('tr')), [
        ('', 'Çarşı Cad. No: 5'),
        ('Vergi Dairesi', 'Kadıköy'),
        ('VKN/TCKN', '1234567890'),
      ]);
    });

    test('all five, with the labels of the invoice language', () {
      const legal = LegalSettings(
        taxNumber: '1234567890',
        taxOffice: 'Kadıköy',
        mersisNo: '0123456789012345',
        tradeRegistryNo: '98765',
        address: 'Çarşı Cad. No: 5',
      );
      expect(
        [for (final line in legalIdentityLines(settings('tr', legal), l10n('tr'))) line.$1],
        ['', 'Vergi Dairesi', 'VKN/TCKN', 'MERSİS No', 'Ticaret Sicil No'],
      );
      expect(
        [for (final line in legalIdentityLines(settings('en', legal), l10n('en'))) line.$1],
        ['', 'Tax office', 'Tax no.', 'MERSIS no.', 'Trade registry no.'],
      );
    });
  });

  group('the tax lines of a paper', () {
    const twoRates = TaxBreakdown(
      mode: TaxMode.included,
      groups: [
        TaxGroup(rateBp: 1000, baseMinor: 4000, taxMinor: 400),
        TaxGroup(rateBp: 2000, baseMinor: 15000, taxMinor: 3000),
      ],
    );

    test('Turkish: "Matrah %20", "KDV %20", "Toplam KDV"', () {
      final lines = taxLines(twoRates, settings('tr'), l10n('tr'));
      expect([for (final line in lines) (line.label, line.minor)], [
        ('Matrah %10', 4000),
        ('KDV %10', 400),
        ('Matrah %20', 15000),
        ('KDV %20', 3000),
        ('Toplam KDV', 3400),
      ]);
      expect(lines.last.isTotal, isTrue);
    });

    test('English: "Taxable 20%", "VAT 20%", "Total VAT"', () {
      final lines = taxLines(twoRates, settings('en'), l10n('en'));
      expect([for (final line in lines) line.label], [
        'Taxable 10%',
        'VAT 10%',
        'Taxable 20%',
        'VAT 20%',
        'Total VAT',
      ]);
    });

    test('one rate: its two lines, no total line', () {
      final lines = taxLines(
        const TaxBreakdown(mode: TaxMode.excluded, groups: [
          TaxGroup(rateBp: 2000, baseMinor: 10000, taxMinor: 2000),
        ]),
        settings('tr'),
        l10n('tr'),
      );
      expect([for (final line in lines) line.label], ['Matrah %20', 'KDV %20']);
    });

    test('the owner\'s own name of the tax, per language', () {
      final legal = const LegalSettings()
          .withText(LegalText.taxName, 'en', 'GST')
          .withText(LegalText.taxName, 'ar', 'ض.ق.م');
      expect(
        taxLines(twoRates, settings('en', legal), l10n('en')).last.label,
        'Total GST',
      );
      expect(
        taxLines(twoRates, settings('ar', legal), l10n('ar'))[1].label,
        contains('ض.ق.م'),
      );
      // Turkish keeps its own.
      expect(
        taxLines(twoRates, settings('tr', legal), l10n('tr')).last.label,
        'Toplam KDV',
      );
    });

    test('a rate with a fraction is written in the format of the language',
        () {
      expect(taxRateText(850, l10n('tr')), '%8,5');
      expect(taxRateText(850, l10n('en')), '8.5%');
      expect(taxRateText(0, l10n('tr')), '%0');
      expect(taxRateText(100, l10n('tr')), '%1');
      expect(taxRateText(2000, l10n('ar')), '20%');
    });
  });

  group('stored settings', () {
    test('a shop that never opened the page: nothing stored, safe defaults',
        () {
      final legal = LegalSettings.fromMap(const {});
      expect(legal.texts, isEmpty);
      expect(legal.footerEnabled, isNull);
      expect(legal.hasIdentity, isFalse);
      expect(legal.tax, TaxConfig.off);
      // And writing the defaults back stores no text and no footer switch:
      // "automatic" stays automatic.
      final rows = legal.toMap();
      expect(rows.containsKey(SettingsKeys.legalFooterEnabled), isFalse);
      for (final which in LegalText.values) {
        for (final language in ['ar', 'en', 'tr']) {
          expect(rows.containsKey(which.rowFor(language)), isFalse);
        }
      }
      expect(rows[SettingsKeys.taxEnabled], '0');
    });

    test('toMap / fromMap round trip', () {
      final legal = const LegalSettings(
        footerEnabled: false,
        taxNumber: '1234567890',
        taxOffice: 'Kadıköy',
        mersisNo: '0123456789012345',
        tradeRegistryNo: '98765',
        address: 'Çarşı Cad. No: 5',
        tax: TaxConfig(
          enabled: true,
          pricesIncludeTax: false,
          defaultRateBp: 1000,
          ratesBp: [0, 1000, 2000],
        ),
      )
          .withText(LegalText.titleThermal, 'tr', 'Satış Fişi')
          .withText(LegalText.footer, 'en', '')
          .withText(LegalText.taxName, 'ar', 'ض.ق.م');
      final again = LegalSettings.fromMap(legal.toMap());
      expect(again.texts, legal.texts);
      expect(again.footerEnabled, isFalse);
      expect(again.taxNumber, '1234567890');
      expect(again.taxOffice, 'Kadıköy');
      expect(again.mersisNo, '0123456789012345');
      expect(again.tradeRegistryNo, '98765');
      expect(again.address, 'Çarşı Cad. No: 5');
      expect(again.tax, legal.tax);
      // An empty text is kept as "print nothing", not lost as "default".
      expect(again.custom(LegalText.footer, 'en'), '');
      expect(again.custom(LegalText.footer, 'tr'), isNull);
    });

    test('they travel inside the invoice settings', () {
      const legal = LegalSettings(taxOffice: 'Kadıköy', footerEnabled: true);
      final s = const InvoiceSettings(language: 'tr').copyWith(legal: legal);
      final again = InvoiceSettings.fromMap(s.toMap());
      expect(again.legal.taxOffice, 'Kadıköy');
      expect(again.legal.footerEnabled, isTrue);
      expect(again.language, 'tr');
    });

    test('each text has its own row per language', () {
      expect(LegalText.titleThermal.rowFor('tr'), 'doc_title_thermal_tr');
      final rows = {
        for (final which in LegalText.values)
          for (final language in ['ar', 'en', 'tr']) which.rowFor(language),
      };
      expect(rows, hasLength(12));
    });
  });
}
