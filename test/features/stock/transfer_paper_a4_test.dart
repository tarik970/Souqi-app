import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/config/wholesale.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/features/a4/a4_layout.dart';
import 'package:souqi/features/a4/a4_output.dart';
import 'package:souqi/features/stock/transfer_paper.dart';

import '../a4_test_kit.dart';
import '../invoice_test_utils.dart';

/// THE PAPER OF A TRANSFER ON A4 (app 2.0.5): the strip's words on a big
/// page, in the app's language, without a price, always with the two lines
/// to sign — and only where this device was told to.
void main() {
  TransferPaper paper({
    String language = 'en',
    int lines = 3,
    bool cancelled = false,
  }) =>
      TransferPaper(
        no: 12,
        prefix: 'B',
        at: DateTime(2026, 12, 23, 9, 30),
        from: language == 'ar' ? 'المستودع' : 'Store',
        to: language == 'ar' ? 'السيارة' : 'Van',
        language: language,
        userName: language == 'ar' ? 'سمير' : 'Samir',
        note: language == 'ar' ? 'صباح الخميس' : 'Thursday morning',
        cancelled: cancelled,
        lines: [
          for (var i = 1; i <= lines; i++)
            TransferPaperLine(
              name: language == 'ar' ? 'أرز بسمتي $i' : 'Rice $i',
              qtyThousandths: i * 1500,
              unitName: language == 'ar' ? 'قطعة' : 'piece',
            ),
        ],
      );

  Future<A4Capture> onA4(
    TransferPaper paper, {
    InvoiceSettings settings = const InvoiceSettings(
      language: 'en',
      shopName: 'Al-Baraka',
    ),
    bool copy = false,
  }) =>
      A4Capture.of(
        (fonts) => transferPaper(paper).a4!(
          A4Context(
            settings: settings,
            currencies: testCurrencies,
            fonts: fonts,
          ),
          copy: copy,
        ),
      );

  for (final language in ['en', 'ar', 'tr']) {
    test('one page in $language, no letter missing, whatever the invoices '
        'speak', () async {
      final capture = await onA4(paper(language: language));
      expect(capture.warnings, isEmpty);
      expect(capture.pageCount, 1);
      expect(
        capture.words.any((w) => w.runes.any(isUnshapedArabicLetter)),
        isFalse,
      );
    });
  }

  test('says the two places, every product, who signs — signed even where '
      'invoices are not', () async {
    final capture = await onA4(
      paper(),
      settings: const InvoiceSettings(
        language: 'en',
        shopName: 'Al-Baraka',
        a4SignatureLines: false,
      ),
    );
    final text = capture.words.join(' ');
    for (final said in [
      'Store',
      'Van',
      'Rice',
      '4.5',
      'Thursday',
      'Handed',
      'Received',
    ]) {
      expect(text, contains(said));
    }
    expect(text, isNot(contains('Seller')));
    expect(text, isNot(contains('COPY')));
  });

  test('two hundred products run over several pages; a cancelled one says '
      'so', () async {
    final capture = await onA4(paper(lines: 200, cancelled: true), copy: true);
    expect(capture.warnings, isEmpty);
    expect(capture.pageCount, greaterThan(2));
    final text = capture.words.join(' ');
    expect(text, contains('CANCELLED'));
    expect(text, contains('COPY'));
  });

  test('its own choice of this device: a strip until somebody says A4', () {
    addTearDown(FeatureGate.reset);
    FeatureGate.switchOn([Feature.a4]);
    const settings = InvoiceSettings();
    expect(usesA4(settings, DocumentKind.transfer), isFalse);
    final chosen = settings.withFormat(DocumentKind.transfer, DocumentFormat.a4);
    expect(usesA4(chosen, DocumentKind.transfer), isTrue);
    expect(usesA4(chosen, DocumentKind.purchase), isFalse);
    expect(chosen.toMap()[SettingsKeys.docFormatTransfer], 'A4');
    expect(
      InvoiceSettings.fromMap({SettingsKeys.docFormatTransfer: 'A4'})
          .transferFormat,
      DocumentFormat.a4,
    );
    expect(
      SettingsKeys.scopeOf(SettingsKeys.docFormatTransfer),
      SettingScope.device,
    );
    FeatureGate.reset();
    expect(usesA4(chosen, DocumentKind.transfer), isFalse);
  });
}
