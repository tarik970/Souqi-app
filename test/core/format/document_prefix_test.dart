import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/format/document_number.dart';
import 'package:souqi/data/repositories/archive_repository.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/domain/models/voucher.dart';

/// THE PREFIX A DOCUMENT NUMBER IS SHOWN WITH, and a number as it is typed
/// (app 1.4.1) — the two pure halves of "B-17, never a bare 17".
///
/// (Where a prefix is looked up for a number whose document is not at hand:
/// test/data/document_prefix_repository_test.dart. The screens:
/// test/features/document_prefix_screens_test.dart. That nothing shows a
/// number without one: document_prefix_guard_test.dart.)
void main() {
  const span = deviceNumberSpan;

  group('shownPrefixOf', () {
    test('what the device stamped is what is shown, on every device', () {
      for (final stored in [17, span + 17, 2 * span + 17, 37 * span + 1]) {
        expect(shownPrefixOf('B', stored), 'B');
        expect(shownPrefixOf('K2', stored), 'K2');
      }
    });

    test('the shop\'s first device without a prefix: none — the number is '
        'shown exactly as it always was', () {
      for (final stored in [1, 17, 152, span - 1]) {
        expect(shownPrefixOf(null, stored), isNull);
        expect(shownPrefixOf('', stored), isNull);
        expect(documentNumber('17', shownPrefixOf(null, stored)), '17');
        expect(documentFileNumber(17, shownPrefixOf('', stored)), '17');
      }
    });

    test('any other device without a prefix: its stand-in, never bare', () {
      expect(shownPrefixOf(null, span + 17), 'D1');
      expect(shownPrefixOf('', span + 17), 'D1');
      expect(shownPrefixOf(null, 2 * span + 1), 'D2');
      expect(shownPrefixOf(null, 37 * span + 999999999), 'D37');
      expect(fallbackPrefixOfDevice(2), 'D2');
      expect(
        documentFileNumber(17, shownPrefixOf(null, 2 * span + 17)),
        'D2-17',
      );
    });

    test('two devices\' "17" never look the same', () {
      // The main device with no prefix, B with its own, C with none.
      final shown = {
        for (final (stored, stamped) in [
          (17, null),
          (span + 17, 'B'),
          (2 * span + 17, null),
          (3 * span + 17, ''),
        ])
          documentFileNumber(
            seriesNumberOf(stored),
            shownPrefixOf(stamped, stored),
          ),
      };
      expect(shown, {'17', 'B-17', 'D2-17', 'D3-17'});
    });

    test('no number, no prefix', () {
      expect(shownPrefixOf(null, null), isNull);
      expect(shownPrefixOf('', null), isNull);
      // A stamp without a number still stands (a reversal's entry).
      expect(shownPrefixOf('B', null), 'B');
    });
  });

  group('the rows the lists are read from', () {
    Map<String, Object?> invoiceRow(int stored, String? prefix) => {
          'id': 1,
          'invoice_no': stored,
          'created_at': 0,
          'currency_code': 'SYP',
          'total_minor': 1000,
          'total_base_minor': 1000,
          'series_prefix': prefix,
        };

    test('the archive\'s row and a customer\'s purchase', () {
      expect(ArchiveEntry.fromRow(invoiceRow(17, null)).seriesPrefix, isNull);
      expect(ArchiveEntry.fromRow(invoiceRow(span + 17, 'B')).seriesPrefix, 'B');
      expect(
        ArchiveEntry.fromRow(invoiceRow(2 * span + 17, null)).seriesPrefix,
        'D2',
      );
      expect(
        CustomerInvoice.fromRow(invoiceRow(17, null)).seriesPrefix,
        isNull,
      );
      expect(
        CustomerInvoice.fromRow(invoiceRow(2 * span + 17, '')).seriesPrefix,
        'D2',
      );
    });

    test('a card code and an audit line carry the prefix they were read '
        'with', () {
      const code = VoucherCodeView(
        id: 1,
        productId: 1,
        productName: 'Card',
        batchId: 1,
        masked: '•••• 4444',
        unreadable: false,
        status: VoucherStatus.sold,
        soldInvoiceNo: span + 17,
        soldInvoicePrefix: 'B',
      );
      expect(code.soldInvoiceSeriesNo, 17);
      expect(
        documentFileNumber(code.soldInvoiceSeriesNo!, code.soldInvoicePrefix),
        'B-17',
      );

      final line = AuditEntry(
        id: 1,
        createdAt: DateTime.utc(2026, 12, 1),
        action: 'INVOICE_REPRINT',
        details: const {'invoice_no': span + 17, 'return_no': 3},
      ).withDocumentPrefixes(const {'invoice_no': 'B', 'return_no': ''});
      expect(line.documentPrefix('invoice_no'), 'B');
      expect(line.documentPrefix('return_no'), isNull, reason: 'none');
      expect(line.documentPrefix('receipt_no'), isNull, reason: 'not named');
      expect(line.details['invoice_no'], span + 17, reason: 'kept as it is');
    });
  });

  group('a number as it is typed', () {
    TypedDocumentNumber? typed(String text) => TypedDocumentNumber.parse(text);

    test('the number alone: every device\'s', () {
      expect(typed('17'), const TypedDocumentNumber(17));
      expect(typed('  17 '), const TypedDocumentNumber(17));
      expect(typed('2017')!.prefix, isNull, reason: 'invoice 2017, not 20-17');
      expect(typed('17')!.fallbackDevice, isNull);
    });

    test('with its prefix, the way it is shown or the way a hand types it',
        () {
      for (final text in ['B-17', 'b-17', 'B17', 'b17', 'B 17', ' b - 17 ']) {
        expect(typed(text), const TypedDocumentNumber(17, 'B'), reason: text);
      }
      expect(typed('K2-17'), const TypedDocumentNumber(17, 'K2'));
      expect(typed('k2 17'), const TypedDocumentNumber(17, 'K2'));
      expect(typed('AB12-5'), const TypedDocumentNumber(5, 'AB12'));
      // Without a dash the letters end where the digits begin.
      expect(typed('K217'), const TypedDocumentNumber(217, 'K'));
      expect('${typed('b17')}', 'B-17');
      expect('${typed('17')}', '17');
    });

    test('copied off a screen: the marks that keep it left to right are not '
        'part of it', () {
      final lri = String.fromCharCode(0x2066);
      final pdi = String.fromCharCode(0x2069);
      final lrm = String.fromCharCode(0x200E);
      expect(typed('${lri}B-17$pdi'), const TypedDocumentNumber(17, 'B'));
      expect(typed('$lrm 17'), const TypedDocumentNumber(17));
      expect(
        typed(documentNumber('17', 'B')),
        const TypedDocumentNumber(17, 'B'),
      );
    });

    test('the stand-in of a device without a prefix names the device', () {
      expect(typed('D2-17')!.fallbackDevice, 2);
      expect(typed('d37 5')!.fallbackDevice, 37);
      // A prefix somebody chose is nobody's stand-in.
      expect(typed('B-17')!.fallbackDevice, isNull);
      expect(typed('DA-17')!.fallbackDevice, isNull);
      // Device 0 has no stand-in: its bare numbers are bare.
      expect(typed('D0-17')!.fallbackDevice, isNull);
    });

    test('anything else is not a number: the caller searches by name', () {
      for (final text in [
        '',
        '   ',
        'sugar',
        'Ahmad 0944',
        '-5',
        '17-B',
        'ABCDE-1',
        'B-',
        'B--17',
        'B-17-2',
        '1.5',
      ]) {
        expect(typed(text), isNull, reason: '"$text"');
      }
    });
  });

  group('a shift', () {
    Shift shift(int stored, String? prefix) => Shift.fromMap({
          'id': 1,
          'shift_no': stored,
          'series_prefix': prefix,
          'opened_device_id': '${deviceNumberOf(stored)}',
          'opened_at': 0,
          'base_currency_code': 'SYP',
        });

    test('reads its number the same way', () {
      expect(shift(12, null).displayNo, '12');
      expect(shift(span + 12, 'B').displayNo, 'B-12');
      expect(shift(2 * span + 12, null).displayNo, 'D2-12');
    });
  });
}
