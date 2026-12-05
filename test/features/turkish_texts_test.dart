import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/l10n/languages.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/features/customers/reminder_text.dart';
import 'package:souqi/features/debts/debt_text.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';

/// THE TEXTS A TURKISH SHOP SENDS (app 1.1.1): the WhatsApp reminders, the
/// captions that travel with a shared paper, the payment-code caption and
/// the activation request.
void main() {
  tearDown(RegionFormats.reset);

  final tr = lookupAppLocalizations(const Locale('tr'));

  group('the debt reminder', () {
    test('the built-in text, filled in', () {
      final text = buildDebtReminderText(
        template: '',
        name: 'Şükrü Bey',
        balance: '1.250,50 ₺',
        language: 'tr',
        shopName: 'Işık Toptan Gıda',
        lastPaymentAt: DateTime(2026, 11, 5),
      );
      expect(
        text,
        'Merhaba Şükrü Bey, Işık Toptan Gıda olarak hatırlatıyoruz: borç '
        'bakiyeniz 1.250,50 ₺. Son ödeme: 05.11.2026. Teşekkür ederiz.',
      );
    });

    test('a customer who never paid, a shop without a name: no dangling '
        'words', () {
      final text = buildDebtReminderText(
        template: '',
        name: 'Şükrü Bey',
        balance: '1.250,50 ₺',
        language: 'tr',
      );
      expect(
        text,
        'Merhaba Şükrü Bey, hatırlatıyoruz: borç bakiyeniz 1.250,50 ₺. '
        'Teşekkür ederiz.',
      );
    });

    test('the shop\'s own text keeps its words; the date is Turkish', () {
      final text = buildDebtReminderText(
        template: '{name}: {balance} ({last_payment_date}) — {shop}',
        name: 'İnci',
        balance: '99,90 ₺',
        language: 'tr',
        shopName: 'Çınar Bakkal',
        lastPaymentAt: DateTime(2026, 1, 9),
      );
      expect(text, 'İnci: 99,90 ₺ (09.01.2026) — Çınar Bakkal');
    });

    test('the default has every placeholder the settings offer', () {
      final text = defaultDebtReminderTemplate('tr');
      for (final placeholder in debtReminderPlaceholders) {
        expect(text, contains(placeholder));
      }
    });
  });

  group('the renewal reminder', () {
    final hit = CustomerHit(
      customer: const Customer(id: 1, name: 'Gülşen Çelik', phone: '0532 1'),
      account: CustomerAccount(
        id: 2,
        customerId: 1,
        accountNumber: '0011-2233',
        provider: 'Türk Telekom',
        nextDueAt: DateTime(2026, 12, 1),
      ),
      packageName: 'Fiber 100',
    );

    test('the built-in text, filled in', () {
      expect(
        buildReminderText(template: '', hit: hit, language: 'tr'),
        'Merhaba Gülşen Çelik, aboneliğinizin (0011-2233) yenileme tarihi '
        '01.12.2026; hatırlatmak istedik.',
      );
    });

    test('every placeholder, in the shop\'s own text', () {
      expect(
        buildReminderText(
          template: '[name] / [account] / [provider] / [package] / [date] / '
              '[shop]',
          hit: hit,
          language: 'tr',
          shopName: 'Işık İletişim',
        ),
        'Gülşen Çelik / 0011-2233 / Türk Telekom / Fiber 100 / 01.12.2026 / '
        'Işık İletişim',
      );
    });

    test('the date follows the format the shop chose', () {
      RegionFormats.apply(
        const RegionFormat(dateStyle: DateStyle.dmySlash),
        appLanguage: 'tr',
      );
      expect(
        formatReminderDate(DateTime(2026, 12, 1), language: 'tr'),
        '01/12/2026',
      );
    });
  });

  group('captions and requests', () {
    test('the payment code: "Ödemek için tarayın"', () {
      expect(tr.paymentQrDefaultCaption, 'Ödemek için tarayın');
    });

    test('the activation request sent to the developer', () {
      expect(
        tr.licenseRequestMessage('ABCD-EFGH-JKLM-NPQR'),
        'Souqi — etkinleştirme isteği\nİstek kodu: ABCD-EFGH-JKLM-NPQR',
      );
    });

    test('what a paper is called when it is shared', () {
      expect(tr.receiptTitle, 'Tahsilat makbuzu');
      expect(tr.accountStatement, 'Hesap ekstresi');
      expect(tr.invoiceCopyMark, 'KOPYA');
      expect(tr.invoiceVoidMark, 'İPTAL');
    });
  });

  group('a first letter made capital', () {
    test('Turkish: i becomes İ, ı becomes I', () {
      expect(capitalizeFirst('işlem tamam', 'tr'), 'İşlem tamam');
      expect(capitalizeFirst('ılık süt', 'tr'), 'Ilık süt');
      expect(capitalizeFirst('dosya yazılamadı', 'tr'), 'Dosya yazılamadı');
      expect(capitalizeFirst('çay', 'tr'), 'Çay');
      expect(capitalizeFirst('şeker', 'tr'), 'Şeker');
    });

    test('English and Arabic as before', () {
      expect(capitalizeFirst('invoice saved', 'en'), 'Invoice saved');
      expect(capitalizeFirst('تعذّر الحفظ', 'ar'), 'تعذّر الحفظ');
      expect(capitalizeFirst('', 'tr'), '');
    });
  });
}
