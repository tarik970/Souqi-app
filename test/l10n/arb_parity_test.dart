import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/l10n/languages.dart';
import 'package:souqi/core/l10n/translations_csv.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:souqi/l10n/translation_table.dart';

import '../../tool/gen_translation_table.dart';

/// THE THREE LANGUAGES SAY THE SAME THINGS (app 1.1.1): every message of
/// the English template exists in Arabic and in Turkish, with the same
/// placeholders — and the Turkish file follows the rules a Turkish shop
/// expects (the vocabulary, the plural forms, never "Fatura" by default).
Map<String, Object?> _arb(String language) =>
    (jsonDecode(File('lib/l10n/app_$language.arb').readAsStringSync()) as Map)
        .cast<String, Object?>();

Map<String, String> _messages(Map<String, Object?> arb) => {
      for (final MapEntry(:key, :value) in arb.entries)
        if (!key.startsWith('@')) key: value! as String,
    };

/// The selectors of every `{x, plural, …}` block of [message], each with
/// the forms it has: `[('n', {'=1', 'other'})]`.
List<(String, Set<String>)> _plurals(String message) {
  final found = <(String, Set<String>)>[];
  final head = RegExp(r'\{\s*(\w+)\s*,\s*plural\s*,');
  for (final match in head.allMatches(message)) {
    final forms = <String>{};
    var depth = 0;
    final form = StringBuffer();
    for (var i = match.end; i < message.length; i++) {
      final char = message[i];
      if (char == '{') {
        if (depth == 0) {
          forms.add(form.toString().trim());
          form.clear();
        }
        depth++;
      } else if (char == '}') {
        if (depth == 0) break;
        depth--;
      } else if (depth == 0) {
        form.write(char);
      }
    }
    found.add((match[1]!, forms));
  }
  return found;
}

/// The placeholders of a message that are COUNTS: declared a number in the
/// template's @metadata, or named like one (the int beside a formatted
/// count is called `n`, the formatted text `count`, `days`, `invoices`…).
Set<String> _countPlaceholders(Object? metadata) {
  final placeholders =
      metadata is Map && metadata['placeholders'] is Map
          ? (metadata['placeholders'] as Map)
          : const <Object?, Object?>{};
  return {
    for (final MapEntry(key: name as String, value: declared)
        in placeholders.entries)
      if (const {'int', 'num', 'double'}
              .contains(declared is Map ? declared['type'] : null) ||
          _countNames.contains(name) ||
          RegExp(r'^n[A-Z]').hasMatch(name))
        name,
  };
}

const _countNames = {
  'count', 'n', 'days', 'hours', 'minutes', 'seconds', 'items', 'invoices',
  'codes', 'cards', 'devices', 'records', 'products', 'customers', 'returns',
};

/// [message] without its `{x, plural, …}` blocks: what is said whatever the
/// number is.
String _outsidePlurals(String message) {
  final head = RegExp(r'\{\s*\w+\s*,\s*plural\s*,');
  final out = StringBuffer();
  var i = 0;
  while (i < message.length) {
    if (head.matchAsPrefix(message, i) != null) {
      var depth = 0;
      for (; i < message.length; i++) {
        if (message[i] == '{') depth++;
        if (message[i] == '}' && --depth == 0) break;
      }
      i++;
      continue;
    }
    out.write(message[i++]);
  }
  return out.toString();
}

/// REVIEWED: messages that take a count outside a plural and are right in
/// every language all the same — the count is said as a label ("Invoices:
/// 7", "On this device: 3", "(12)") or with no noun that has to agree with
/// it ("7 added", "only 3 left"), or the placeholder is not a count at all
/// (a device's number, a percentage, a list of names). A new message
/// belongs here only when it is one of those; "{count} invoices" is not.
const _countsSaidAsLabels = {
  'actExportCut', 'actAlertsNone',
  'actFactVanBack', 'actFactVanDamaged', 'actFactVanMissing',
  'itemsCount', 'archiveItemsLabel', 'historyMoreItems', 'dueSectionOverdue',
  'dueSectionToday', 'dueSeeAll', 'auditDetailFound', 'stockCount',
  'stockLowWarning', 'importToAdd', 'importAdded', 'scanCount',
  'scannedCards', 'codeStockOnly', 'statsCardsProfitPartial',
  'customerDueDaysHint', 'homeDebtsOverdue', 'openingSessionTotal',
  'auditDetailSkipped', 'bulkChosen', 'backupInfoInvoices',
  'backupInfoCustomers', 'backupInfoProducts', 'backupInfoCodes',
  'backupInfoDebts', 'errorLogCount', 'statsReturnsCount',
  'specialPricesCount', 'bulkLevelApplied', 'packagesRemoveBody',
  'expenseDueCount', 'costBulkWithoutCost', 'costBulkApplied', 'costBulkLast',
  'costBulkUndone', 'archiveYearConfirmFacts', 'archiveYearDoneText',
  'archiveYearRunFacts', 'archiveFileInfoCounts', 'shiftReportWithCount',
  'userReportReturns', 'userReportDiscounts', 'userReportVoids', 'syncSeats',
  // A device's number, a percentage: not counts of anything.
  'syncDeviceNo', 'syncJoinStepCopyingPercent',
  'syncChipHub', 'syncUpWaitingToUpload', 'leaseHere', 'syncStopCodesText',
  'syncRemoveCodesText', 'leaseFrozenText', 'leaseFrozenCount',
  'leaseSizeLabel', 'prodHandHas', 'prodHandTooMany', 'prodAuditAsked',
  'prodAuditLines', 'archWaitsCorrection', 'archAuditAwaited',
  'reconCheckDone', 'hubmAuditCards',
  // App 1.4.5, shifts ("Other open shifts: 2", "More: 3").
  'shxOtherOpen', 'shxOtherOpenMore', 'shxZNotListed',
  // App 2.0.0, stock ("Low (3)", "Low stock: 3").
  'stkFilterLow', 'stkFilterNotCounted', 'stkFilterBelow', 'stkHomeLow',
  'stkValueUnknown', 'stkRestZeroText', 'stkRestZeroDone',
  // App 2.0.1, purchases ("Products: 12", "Prices missing (2)").
  'grpProducts', 'purFilterMissing',
  // App 2.0.6 ("New: 5", "Orders (2)"); {days} of the last two comes in as
  // a plural already ("Out of stock on 10 of 30 days").
  'impFactCreated', 'impFactUpdated', 'impFactCounted', 'impFactFailed',
  'impFactDeleted', 'impFactOff', 'impFactRestored', 'impFactKept',
  'ordOrdersOpen', 'ordSold', 'ordSoldInStock', 'ordOut', 'impCountNew', 'impCountUpdate',
  'impCountSame', 'impCountError', 'impAndMore', 'impErrRows',
  // Which row, which package: not counts of anything.
  'impRow', 'impColPackageUnit', 'impColPackageFactor',
  'impColPackageBarcode', 'impColPackagePrice',
  'impTooManyPackages',
  // Lists of names / of document numbers, not counts.
  'stkForbidden', 'stkPinReason',
  'archCardsWait', 'hubrDeleteKeptReturns',
};

void main() {
  final en = _messages(_arb('en'));
  final ar = _messages(_arb('ar'));
  final tr = _messages(_arb('tr'));

  group('key parity', () {
    test('Arabic, English and Turkish have exactly the same keys', () {
      expect(en, isNotEmpty);
      expect(ar.keys.toSet().difference(en.keys.toSet()), isEmpty,
          reason: 'only in Arabic');
      expect(tr.keys.toSet().difference(en.keys.toSet()), isEmpty,
          reason: 'only in Turkish');
      expect(en.keys.toSet().difference(ar.keys.toSet()), isEmpty,
          reason: 'missing in Arabic');
      expect(en.keys.toSet().difference(tr.keys.toSet()), isEmpty,
          reason: 'missing in Turkish');
    });

    test('in the same order, so the three files read side by side', () {
      expect(ar.keys.toList(), en.keys.toList());
      expect(tr.keys.toList(), en.keys.toList());
    });

    test('no message is empty', () {
      for (final MapEntry(key: language, value: messages)
          in {'en': en, 'ar': ar, 'tr': tr}.entries) {
        for (final MapEntry(:key, value: text) in messages.entries) {
          expect(text.trim(), isNotEmpty, reason: '$language $key');
        }
      }
    });

    test('the English template carries the @metadata', () {
      // The Turkish file has none; the two entries the Arabic file has had
      // since 1.1.0 say what the template says.
      final template = _arb('en');
      expect(_arb('tr').keys.where((k) => k.startsWith('@') && k != '@@locale'),
          isEmpty);
      for (final MapEntry(:key, :value) in _arb('ar').entries) {
        if (!key.startsWith('@') || key == '@@locale') continue;
        expect(value, template[key], reason: key);
      }
      expect(_arb('tr')['@@locale'], 'tr');
      expect(_arb('ar')['@@locale'], 'ar');
    });

    test('the app is built for exactly these three languages', () {
      expect(supportedLanguages, ['ar', 'en', 'tr']);
      expect(
        {for (final l in AppLocalizations.supportedLocales) l.languageCode},
        {'ar', 'en', 'tr'},
      );
    });
  });

  group('placeholders', () {
    test('every message takes the same placeholders in all three', () {
      final problems = <String>[];
      for (final MapEntry(:key, value: template) in en.entries) {
        final wanted = icuPlaceholders(template);
        for (final MapEntry(key: language, value: messages)
            in {'ar': ar, 'tr': tr}.entries) {
          final Set<String> got;
          try {
            got = icuPlaceholders(messages[key]!);
          } on FormatException catch (error) {
            problems.add('$language $key: ${error.message}');
            continue;
          }
          if (got.length != wanted.length || !got.containsAll(wanted)) {
            problems.add('$language $key: $got instead of $wanted');
          }
        }
      }
      expect(problems, isEmpty, reason: problems.join('\n'));
    });

    test('every placeholder of the template is declared in its @metadata',
        () {
      final arb = _arb('en');
      final problems = <String>[];
      for (final MapEntry(:key, value: template) in en.entries) {
        final names = icuPlaceholders(template);
        if (names.isEmpty) continue;
        final meta = arb['@$key'];
        final declared = meta is Map && meta['placeholders'] is Map
            ? (meta['placeholders'] as Map).keys.toSet()
            : const <Object?>{};
        if (!declared.containsAll(names)) {
          problems.add('$key: $names declared as $declared');
        }
      }
      expect(problems, isEmpty, reason: problems.join('\n'));
    });
  });

  group('plurals', () {
    test('the same messages are plural in all three, on the same selector',
        () {
      for (final MapEntry(:key, value: template) in en.entries) {
        // A translation may say the two counts of a message in another
        // order.
        final wanted = [for (final (name, _) in _plurals(template)) name]
          ..sort();
        for (final messages in [ar, tr]) {
          expect(
            [for (final (name, _) in _plurals(messages[key]!)) name]..sort(),
            wanted,
            reason: key,
          );
        }
      }
    });

    test('every plural has an "other" form', () {
      for (final messages in [en, ar, tr]) {
        for (final MapEntry(:key, value: text) in messages.entries) {
          for (final (_, forms) in _plurals(text)) {
            expect(forms, contains('other'), reason: key);
          }
        }
      }
    });

    test('Arabic: one, two, a few (3–10), many (11–99) and the rest', () {
      var count = 0;
      for (final MapEntry(:key, value: text) in ar.entries) {
        for (final (_, forms) in _plurals(text)) {
          count++;
          expect(forms, containsAll(['=1', '=2', 'few', 'many', 'other']),
              reason: key);
        }
      }
      expect(count, greaterThan(40));
    });

    test('Turkish: the noun stays singular after a number', () {
      // "1 gün", "7 gün": Turkish needs no more than "other" (and a form
      // for exactly one where the sentence reads better with it).
      for (final MapEntry(:key, value: text) in tr.entries) {
        for (final (_, forms) in _plurals(text)) {
          expect(forms.difference({'=0', '=1', 'one', 'other'}), isEmpty,
              reason: key);
        }
      }
    });

    // A COUNT IS NEVER GLUED TO A NOUN (app 1.4.5). "7 يوم" is wrong and
    // so is "1 invoices": a message that takes a count says it through an
    // ICU plural — or as a label ("Invoices: 7"), where no word has to
    // agree with the number. A NEW message with a count outside a plural
    // fails here until it is one or the other.
    test('a count outside a plural is on the list of reviewed labels', () {
      final template = _arb('en');
      final offenders = <String>[];
      final labelled = <String>{};
      for (final MapEntry(:key, value: text) in en.entries) {
        final counts = _countPlaceholders(template['@$key']);
        if (counts.isEmpty) continue;
        // English and Arabic: both make the noun agree with the number.
        // (Turkish keeps it singular, so a bare count reads right there.)
        for (final MapEntry(key: language, value: messages)
            in {'en': en, 'ar': ar}.entries) {
          final bare = _outsidePlurals(messages[key] ?? text);
          for (final name in counts) {
            if (!RegExp('\\{\\s*$name\\s*\\}').hasMatch(bare)) continue;
            labelled.add(key);
            if (!_countsSaidAsLabels.contains(key)) {
              offenders.add('$language $key: {$name} is outside a plural');
            }
          }
        }
      }
      expect(
        offenders,
        isEmpty,
        reason: '${offenders.join('\n')}\n'
            'Say the count through an ICU plural (Arabic needs =1, =2, few, '
            'many and other; pass the int beside the formatted text, as '
            'retentionNotice does) — or, when it is said as a label with no '
            'noun to agree ("Invoices: {count}"), add the key to '
            '_countsSaidAsLabels in this file.',
      );
      // The list holds only what is really said that way today.
      expect(_countsSaidAsLabels.difference(labelled), isEmpty,
          reason: 'no longer a count outside a plural: remove from the list');
    });

    test('the rule catches a count glued to a noun, and lets a label and a '
        'plural through', () {
      const numeric = {
        'placeholders': {
          'count': {'type': 'String'},
          'n': {'type': 'int'},
          'name': {'type': 'String'},
        },
      };
      expect(_countPlaceholders(numeric), {'count', 'n'});
      expect(_outsidePlurals('{count} codes of {name}'), contains('{count}'));
      expect(
        _outsidePlurals('{n, plural, =1{1 code} other{{count} codes}} of '
            '{name}'),
        ' of {name}',
      );
      expect(
        _outsidePlurals('حُذف {n, plural, =1{رمز واحد} =2{رمزان} '
            'few{{count} رموز} many{{count} رمزاً} other{{count} رمز}}'),
        isNot(contains('{count}')),
      );
      // A declared number is a count whatever it is called.
      expect(
        _countPlaceholders(const {
          'placeholders': {
            'left': {'type': 'int'},
            'label': {'type': 'String'},
          },
        }),
        {'left'},
      );
    });

    test('what the app says: "7 أيام", not "7 يوم"', () {
      final arabic = lookupAppLocalizations(const Locale('ar'));
      expect(arabic.retentionDays(1, '1'), 'بعد يوم واحد');
      expect(arabic.retentionDays(2, '2'), 'بعد يومين');
      expect(arabic.retentionDays(3, '3'), 'بعد 3 أيام');
      expect(arabic.retentionDays(7, '7'), 'بعد 7 أيام');
      expect(arabic.retentionDays(10, '10'), 'بعد 10 أيام');
      expect(arabic.retentionDays(11, '11'), 'بعد 11 يوماً');
      expect(arabic.retentionDays(30, '30'), 'بعد 30 يوماً');
      expect(arabic.retentionDays(99, '99'), 'بعد 99 يوماً');
      expect(arabic.retentionDays(100, '100'), 'بعد 100 يوم');
      expect(arabic.retentionDays(103, '103'), 'بعد 103 أيام');
      expect(arabic.unitInUse(1), contains('منتج واحد'));
      expect(arabic.unitInUse(2), contains('منتجين'));
      expect(arabic.unitInUse(5), contains('5 منتجات'));
      expect(arabic.unitInUse(25), contains('25 منتجاً'));

      final turkish = lookupAppLocalizations(const Locale('tr'));
      expect(turkish.retentionDays(1, '1'), '1 gün sonra');
      expect(turkish.retentionDays(7, '7'), '7 gün sonra');
      expect(turkish.unitInUse(3), contains('3 ürün'));

      final english = lookupAppLocalizations(const Locale('en'));
      expect(english.retentionDays(1, '1'), contains('1 day'));
      expect(english.retentionDays(7, '7'), contains('7 days'));
    });

    test('the counts that were glued to a noun until 1.4.5', () {
      final arabic = lookupAppLocalizations(const Locale('ar'));
      final turkish = lookupAppLocalizations(const Locale('tr'));
      final english = lookupAppLocalizations(const Locale('en'));

      // The backup password: "6 أحرف", "12 حرفاً".
      expect(arabic.backupPasswordMin(1), 'حرف واحد على الأقل');
      expect(arabic.backupPasswordMin(2), 'حرفان على الأقل');
      expect(arabic.backupPasswordMin(6), '6 أحرف على الأقل');
      expect(arabic.backupPasswordMin(12), '12 حرفاً على الأقل');
      expect(arabic.backupPasswordMin(100), '100 حرف على الأقل');
      expect(arabic.backupPasswordTooShort(6),
          'يجب أن تكون كلمة السر 6 أحرف على الأقل');
      expect(arabic.backupPasswordTooShort(12),
          'يجب أن تكون كلمة السر 12 حرفاً على الأقل');
      expect(turkish.backupPasswordMin(6), 'En az 6 karakter');
      expect(turkish.backupPasswordTooShort(1),
          'Parola en az 1 karakter olmalı');
      expect(english.backupPasswordMin(1), 'At least 1 character');
      expect(english.backupPasswordMin(6), 'At least 6 characters');
      expect(english.backupPasswordTooShort(6),
          'The password needs at least 6 characters');

      // A role: "5 of 1 permission" is one permission, 46 are "صلاحية".
      expect(arabic.roleEditSummary(1, 1), '1 من صلاحية واحدة');
      expect(arabic.roleEditSummary(2, 2), '2 من صلاحيتين');
      expect(arabic.roleEditSummary(3, 8), '3 من 8 صلاحيات');
      expect(arabic.roleEditSummary(5, 46), '5 من 46 صلاحية');
      expect(turkish.roleEditSummary(5, 46), '46 yetkiden 5');
      expect(english.roleEditSummary(1, 1), '1 of 1 permission');
      expect(english.roleEditSummary(5, 46), '5 of 46 permissions');

      // Card codes of a batch about to be deleted.
      expect(arabic.batchDeleteMessage(1, '1'),
          'سيُحذف رمزها الوحيد غير المباع نهائياً.');
      expect(arabic.batchDeleteMessage(2, '2'),
          'سيُحذف رمزاها غير المباعين نهائياً.');
      expect(arabic.batchDeleteMessage(1200, '1,200'),
          'ستُحذف رموزها غير المباعة (1,200) نهائياً.');
      expect(turkish.batchDeleteMessage(1, '1'),
          'Satılmamış 1 kodu kalıcı olarak silinecek.');
      expect(english.batchDeleteMessage(1, '1'),
          'Its 1 unsold code will be deleted for good.');
      expect(english.batchDeleteMessage(2, '2'),
          'Its 2 unsold codes will be deleted for good.');

      // Invoices that carry a debt.
      expect(arabic.deleteCarriesDebt(1, '1'), startsWith('فاتورة واحدة من'));
      expect(arabic.deleteCarriesDebt(2, '2'), startsWith('فاتورتان من'));
      expect(arabic.deleteCarriesDebt(7, '7'), startsWith('7 من هذه الفواتير'));
      expect(english.deleteCarriesDebt(1, '1'),
          startsWith('1 of these invoices carries a debt.'));
      expect(english.deleteCarriesDebt(3, '3'),
          startsWith('3 of these invoices carry debts.'));
      expect(turkish.deleteCarriesDebt(3, '3'),
          startsWith('Bu fişlerin 3 tanesinde borç var.'));

      // Packages of a product.
      expect(arabic.packageLimitReached(1, '1'), 'للمنتج عبوة واحدة على الأكثر');
      expect(arabic.packageLimitReached(2, '2'), 'للمنتج عبوتان على الأكثر');
      expect(arabic.packageLimitReached(4, '4'), 'للمنتج 4 عبوات على الأكثر');
      expect(arabic.packageLimitReached(12, '12'), 'للمنتج 12 عبوة على الأكثر');
      expect(english.packageLimitReached(4, '4'),
          'A product can have up to 4 packages');
      expect(english.packageLimitReached(1, '1'),
          'A product can have 1 package at most');
      expect(turkish.packageLimitReached(4, '4'),
          'Bir ürünün en fazla 4 kolisi olabilir');

      // The texts of the translation review file.
      expect(arabic.debugExportTranslationsHint(1, '1'), startsWith('نص واحد'));
      expect(arabic.debugExportTranslationsHint(2, '2'), startsWith('نصّان'));
      expect(arabic.debugExportTranslationsHint(5, '5'), startsWith('5 نصوص'));
      expect(
          arabic.debugExportTranslationsHint(25, '25'), startsWith('25 نصاً'));
      expect(arabic.debugExportTranslationsHint(4300, '4300'),
          startsWith('4300 نص '));
      expect(english.debugExportTranslationsHint(1, '1'), startsWith('1 text '));
      expect(turkish.debugExportTranslationsHint(4300, '4300'),
          startsWith('4300 metin'));

      // A year to archive and what is left of one.
      expect(arabic.archiveYearRowFacts(1, '1', '500'), 'فاتورة واحدة · 500');
      expect(arabic.archiveYearRowFacts(2, '2', '500'), 'فاتورتان · 500');
      expect(arabic.archiveYearRowFacts(3, '3', '500'), '3 فواتير · 500');
      expect(arabic.archiveYearRowFacts(40, '40', '500'), '40 فاتورة · 500');
      expect(english.archiveYearRowFacts(1, '1', '500'), '1 invoice · 500');
      expect(english.archiveYearRowFacts(3, '3', '500'), '3 invoices · 500');
      expect(turkish.archiveYearRowFacts(3, '3', '500'), '3 fiş · 500');
      expect(arabic.archiveYearPendingText(1, '2024', '1'),
          contains('وما زالت فاتورة واحدة من فواتيره'));
      expect(arabic.archiveYearPendingText(2, '2024', '2'),
          contains('وما زالت فاتورتان من فواتيره'));
      expect(arabic.archiveYearPendingText(30, '2024', '30'),
          contains('وما زال 30 من فواتيره'));
      expect(english.archiveYearPendingText(1, '2024', '1'),
          contains('1 of its invoices is still'));
      expect(english.archiveYearPendingText(30, '2024', '30'),
          contains('30 of its invoices are still'));
      expect(turkish.archiveYearPendingText(30, '2024', '30'),
          contains('fişlerinden 30 tanesi'));

      // Said as labels now: nothing has to agree with the number.
      expect(english.bulkPreviewCount('1', '1'), 'Prices that change: 1 of 1');
      expect(english.costBulkPreviewCount('1', '1'), 'Costs that change: 1 of 1');
      expect(english.bulkUndoneSkipped(1, '1', '1'),
          'The old prices are back for 1 product. Changed again since and '
          'left as they are: 1');
      expect(arabic.bulkUndoneSkipped(3, '3', '1'),
          'عادت الأسعار القديمة لـ 3 منتجات. تغيّرت بعد ذلك فتُركت كما هي: 1');
    });
  });

  group('Turkish wording', () {
    test('the words a Turkish shop uses', () {
      expect(tr['navSale'], 'Satış');
      expect(tr['debtsTitle'], 'Veresiye');
      expect(tr['receiptTitle'], 'Tahsilat makbuzu');
      expect(tr['accountStatement'], 'Hesap ekstresi');
      expect(tr['invoiceCopyMark'], 'KOPYA');
      expect(tr['invoiceVoidMark'], 'İPTAL');
      expect(tr['receiptReversedMark'], 'İPTAL');
      expect(tr['shopTypeWholesale'], 'Toptan');
      expect(tr['languageTurkish'], 'Türkçe');
      final all = tr.values.join('\n');
      for (final word in ['Fiş', 'İade', 'İptal', 'Perakende', 'Koli']) {
        expect(all, contains(word), reason: word);
      }
    });

    test('the built-in titles and the legal line', () {
      expect(tr['docTitleThermalDefault'], 'Bilgi Fişi');
      expect(tr['docTitleA4Default'], 'Satış Belgesi');
      expect(tr['legalFooterDefault'], 'Bilgi Fişi — Mali değeri yoktur');
      expect(tr['taxNameDefault'], 'KDV');
      expect(
        tr['legalNotOfficialNote'],
        'Souqi belgeleri resmî mali belge değildir; mali müşavirinize '
        'danışın.',
      );
      expect(
        en['legalNotOfficialNote'],
        'Souqi documents are not official fiscal documents; check with your '
        'accountant.',
      );
    });

    test('nothing calls a paper "Fatura" or "e-Arşiv" — only the warnings '
        'about those words do', () {
      const warnings = {'faturaWarningTitle', 'faturaWarningMessage',
          'legalTitlesHint'};
      // What THE SUPPLIER wrote is a "fatura" — the number and the day on
      // their paper (app 2.0.1). Nothing of these names a paper of Souqi.
      const suppliersPaper = {
        'purDocNo', 'purDocDay', 'purMoreCosts', 'purMorePlain',
      };
      final pattern = RegExp('fatura|e-ar[sş]iv', caseSensitive: false);
      final offenders = [
        for (final MapEntry(:key, value: text) in tr.entries)
          if (!warnings.contains(key) &&
              !suppliersPaper.contains(key) &&
              pattern.hasMatch(text))
            key,
      ];
      expect(offenders, isEmpty);
      // The warnings themselves name both.
      expect(tr['faturaWarningMessage'], contains('e-Fatura'));
      expect(tr['faturaWarningMessage'], contains('e-Arşiv'));
    });

    test('Turkish text is written with Turkish letters', () {
      // Two texts SHOW Arabic on purpose: the name of the Arabic language
      // and the letters the duplicate search treats as equal.
      const showsArabic = {'languageArabic', 'mergeDuplicatesHint'};
      final all = [
        for (final MapEntry(:key, :value) in tr.entries)
          if (!showsArabic.contains(key)) value,
      ].join(' ');
      // (No Turkish word starts with ğ, so no text has a capital one.)
      for (final letter in 'çğıİöşüÇÖŞÜ'.split('')) {
        expect(all, contains(letter), reason: letter);
      }
      // No Arabic letter slipped into the Turkish file.
      expect(all.runes.any((r) => r >= 0x0600 && r <= 0x06FF), isFalse);
    });
  });

  group('the review table', () {
    test('lib/l10n/translation_table.dart is up to date with the ARB files',
        () {
      final committed = File('lib/l10n/translation_table.dart')
          .readAsStringSync()
          .replaceAll('\r\n', '\n');
      expect(
        committed,
        buildTranslationTable(),
        reason: 'run: dart run tool/gen_translation_table.dart',
      );
    });

    test('it holds every message in its three languages', () {
      expect(translationTable.keys.toList(), en.keys.toList());
      for (final MapEntry(:key, value: texts) in translationTable.entries) {
        expect(texts, [ar[key], en[key], tr[key]], reason: key);
      }
    });
  });
}
