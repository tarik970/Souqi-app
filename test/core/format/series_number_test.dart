import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/format/document_number.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/archive_repository.dart';
import 'package:souqi/data/repositories/profit_repository.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/domain/models/voucher.dart';

import '../../features/invoice_test_utils.dart';

/// A STORED DOCUMENT NUMBER AND THE NUMBER A PERSON SEES (app 1.4.0).
///
/// stored = device number x 1,000,000,000 + the number in the device's own
/// series. Every model that carries a stored number says the series number
/// itself (`seriesNo` and its cousins), so no screen does the arithmetic.
void main() {
  const span = deviceNumberSpan;

  group('the arithmetic', () {
    test('the span is the one the database stamps `series_no` with', () {
      expect(deviceNumberSpan, 1000000000);
      expect(SyncSchema.numberSpan, deviceNumberSpan);
    });

    test('device 0 — every shop that never paired: the number is itself',
        () {
      for (final n in [0, 1, 7, 152, 50000, 999999999]) {
        expect(seriesNumberOf(n), n);
        expect(deviceNumberOf(n), 0);
      }
    });

    test('device 1: its first document is stored as 1000000001, shown as 1',
        () {
      expect(seriesNumberOf(1000000001), 1);
      expect(deviceNumberOf(1000000001), 1);
      expect(seriesNumberOf(span + 152), 152);
      // The last number of a device's block.
      expect(seriesNumberOf(2 * span - 1), 999999999);
      expect(deviceNumberOf(2 * span - 1), 1);
    });

    test('any device: stored = device x span + series, both ways', () {
      for (final device in [0, 1, 2, 9, 37, 4000]) {
        for (final series in [1, 2, 99, 123456, 999999999]) {
          final stored = device * span + series;
          expect(seriesNumberOf(stored), series);
          expect(deviceNumberOf(stored), device);
        }
      }
    });

    test('taking the series number twice changes nothing', () {
      for (final stored in [5, span + 5, 7 * span + 123]) {
        expect(
          seriesNumberOf(seriesNumberOf(stored)),
          seriesNumberOf(stored),
        );
      }
    });

    test('a number that is not there stays not there', () {
      expect(seriesNumberOrNull(null), isNull);
      expect(seriesNumberOrNull(span + 9), 9);
      expect(seriesNumberOrNull(9), 9);
    });

    test('shown with the prefix: "B-1", and "invoice-B-1" in a file name',
        () {
      final shown = seriesNumberOf(span + 1);
      expect(documentNumber('$shown', null), '1');
      expect(documentFileNumber(shown, null), '1');
      expect(documentFileNumber(shown, 'B'), 'B-1');
      expect(documentNumber('$shown', 'B'), contains('B-1'));
    });
  });

  group('the models say the number a person sees', () {
    test('an invoice — also one built in memory, before it is saved', () {
      expect(sypInvoice(invoiceNo: 7).seriesNo, 7);
      final onDeviceOne = sypInvoice(invoiceNo: span + 1);
      expect(onDeviceOne.invoiceNo, 1000000001, reason: 'the identity');
      expect(onDeviceOne.seriesNo, 1);
      // A draft has no number yet.
      expect(sypInvoice().copyWith(invoiceNo: 0).seriesNo, 0);
      // The one read back from a row.
      final map = {
        ...onDeviceOne.toRow(invoiceNo: 3 * span + 41),
        'id': 9,
      };
      final read = Invoice.fromMap(map, items: const []);
      expect(read.invoiceNo, 3 * span + 41);
      expect(read.seriesNo, 41);
    });

    test('an archive row, a customer\'s history line, a below-cost line', () {
      final at = DateTime.utc(2026, 11, 25);
      final entry = ArchiveEntry(
        id: 1,
        invoiceNo: span + 12,
        createdAt: at,
        currencyCode: 'SYP',
        totalMinor: 1000,
        totalBaseMinor: 1000,
        itemCount: 1,
      );
      expect(entry.seriesNo, 12);
      final history = CustomerInvoice(
        id: 1,
        invoiceNo: 2 * span + 3,
        createdAt: at,
        currencyCode: 'SYP',
        totalMinor: 1000,
        itemCount: 1,
      );
      expect(history.seriesNo, 3);
      final line = BelowCostLine(
        invoiceId: 1,
        invoiceNo: span + 77,
        soldAt: at,
        productName: 'Sugar',
        qtyThousandths: 1000,
        netBaseMinor: 900,
        costBaseMinor: 1000,
      );
      expect(line.seriesNo, 77);
    });

    test('a return: its own number and its invoice\'s', () {
      final back = InvoiceReturn(
        id: 5,
        returnNo: span + 2,
        invoiceId: 3,
        // Returned on device 1 from an invoice of device 2.
        invoiceNo: 2 * span + 152,
        createdAt: DateTime(2026, 11, 27),
        currencyCode: 'SYP',
        baseCurrencyCode: 'SYP',
        rate: RateFraction.one,
        refundMinor: 100,
        refundBaseMinor: 100,
        method: RefundMethod.cash,
      );
      expect(back.seriesNo, 2);
      expect(back.invoiceSeriesNo, 152);
      expect(back.asArchived().seriesNo, 2);
      expect(back.asArchived().invoiceSeriesNo, 152);
    });

    test('a ledger entry: receipt, invoice, return and what a reversal '
        'cancels — each absent when the entry has none', () {
      DebtEntry entry({
        int? receiptNo,
        int? invoiceNo,
        int? returnNo,
        int? reversedReceiptNo,
        int? reversedInvoiceNo,
      }) =>
          DebtEntry(
            id: 1,
            customerId: 1,
            type: DebtEntryType.payment,
            direction: -1,
            amountBaseMinor: 100,
            receiptNo: receiptNo,
            invoiceNo: invoiceNo,
            returnNo: returnNo,
            reversedReceiptNo: reversedReceiptNo,
            reversedInvoiceNo: reversedInvoiceNo,
            createdAt: DateTime(2026, 11, 5),
            recordedAt: DateTime(2026, 11, 5),
          );
      final full = entry(
        receiptNo: span + 37,
        invoiceNo: span + 152,
        returnNo: span + 12,
        reversedReceiptNo: 4 * span + 8,
        reversedInvoiceNo: 4 * span + 9,
      );
      expect(full.receiptSeriesNo, 37);
      expect(full.invoiceSeriesNo, 152);
      expect(full.returnSeriesNo, 12);
      expect(full.reversedReceiptSeriesNo, 8);
      expect(full.reversedInvoiceSeriesNo, 9);
      final none = entry();
      expect(none.receiptSeriesNo, isNull);
      expect(none.invoiceSeriesNo, isNull);
      expect(none.returnSeriesNo, isNull);
      expect(none.reversedReceiptSeriesNo, isNull);
      expect(none.reversedInvoiceSeriesNo, isNull);
    });

    test('a shift: "12", "B-12" — never the stored number', () {
      Shift shift(int shiftNo, {String? prefix}) => Shift(
            id: 1,
            shiftNo: shiftNo,
            seriesPrefix: prefix,
            openedDeviceId: 'device',
            openedAt: DateTime(2026, 11, 25, 8),
            baseCurrencyCode: 'SYP',
          );
      expect(shift(12).displayNo, '12');
      expect(shift(12, prefix: 'B').displayNo, 'B-12');
      expect(shift(span + 12).seriesNo, 12);
      expect(shift(span + 12).displayNo, '12');
      expect(shift(span + 12, prefix: '').displayNo, '12');
      expect(shift(span + 12, prefix: 'B').displayNo, 'B-12');
    });

    test('a card code: the invoice it was sold on', () {
      VoucherCodeView code(int? soldInvoiceNo) => VoucherCodeView(
            id: 1,
            productId: 1,
            productName: 'Card 5000',
            batchId: 1,
            masked: '••••1234',
            unreadable: false,
            status: VoucherStatus.sold,
            soldInvoiceNo: soldInvoiceNo,
          );
      expect(code(41).soldInvoiceSeriesNo, 41);
      expect(code(span + 41).soldInvoiceSeriesNo, 41);
      expect(code(null).soldInvoiceSeriesNo, isNull);
    });
  });
}
