import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/utils/barcode.dart';

/// The one barcode normalizer, and the filter that only lets a camera read
/// through once it is confirmed.
void main() {
  group('cleanBarcode', () {
    test('drops spaces, dashes, control and invisible characters', () {
      expect(cleanBarcode(' 622 1234-567890\n'), '6221234567890');
      expect(cleanBarcode('\u200E6221234567890\u200F'), '6221234567890');
      expect(cleanBarcode('\u001D01\u0000234\r'), '01234');
      expect(cleanBarcode('\uFEFF\u2066ab-c\u2069'), 'ABC');
    });

    test('Arabic-Indic and Persian digits become 0-9', () {
      expect(cleanBarcode('٦٢٢١٢٣٤٥٦٧٨٩٠'), '6221234567890');
      expect(cleanBarcode('۴۰۰۶۳۸۱۳۳۳۹۳۱'), '4006381333931');
    });
  });

  group('check digits', () {
    test('GS1 mod 10', () {
      expect(hasValidGtinCheckDigit('4006381333931'), isTrue); // EAN-13
      expect(hasValidGtinCheckDigit('4006381333932'), isFalse);
      expect(hasValidGtinCheckDigit('036000291452'), isTrue); // UPC-A
      expect(hasValidGtinCheckDigit('96385074'), isTrue); // EAN-8
      expect(hasValidGtinCheckDigit('00036000291452'), isTrue); // GTIN-14
      expect(hasValidGtinCheckDigit('12A4'), isFalse);
      expect(hasValidGtinCheckDigit(''), isFalse);
    });

    test('UPC-E expands to its UPC-A and back', () {
      expect(expandUpcE('04252614'), '042100005264');
      expect(compressUpcA('042100005264'), '04252614');
      // Every UPC-E pattern (last data digit 0-9) survives the round trip.
      for (final six in [
        '123450', '123451', '123452', '123453', '123454',
        '123455', '123456', '123457', '123458', '123459',
      ]) {
        for (final system in ['0', '1']) {
          final body = '$system$six';
          // Find the check digit that makes it a UPC-E.
          final upcE = [
            for (var c = 0; c < 10; c++) '$body$c',
          ].firstWhere((candidate) => expandUpcE(candidate) != null);
          final upcA = expandUpcE(upcE)!;
          expect(hasValidGtinCheckDigit(upcA), isTrue, reason: upcE);
          expect(compressUpcA(upcA), upcE, reason: upcE);
        }
      }
      expect(expandUpcE('24252614'), isNull, reason: 'number system 2');
      expect(expandUpcE('04252615'), isNull, reason: 'wrong check digit');
      expect(compressUpcA('036000291452'), isNull, reason: 'no short form');
    });
  });

  group('normalizeBarcode', () {
    test('UPC-A and its EAN-13 form are one code', () {
      expect(normalizeBarcode('036000291452'), '0036000291452');
      expect(normalizeBarcode('0036000291452'), '0036000291452');
      expect(normalizeBarcode('00036000291452'), '0036000291452',
          reason: 'GTIN-14 with a leading 0');
    });

    test('a UPC-E is expanded to the same code as its UPC-A', () {
      expect(normalizeBarcode('04252614'), '0042100005264');
      expect(normalizeBarcode('042100005264'), '0042100005264');
    });

    test('an 8-digit code that is a valid EAN-8 stays an EAN-8', () {
      expect(normalizeBarcode('96385074'), '96385074');
      // Valid as EAN-8 AND as UPC-E: kept as read, found both ways.
      const both = '01234565';
      expect(hasValidGtinCheckDigit(both), isTrue);
      expect(expandUpcE(both), isNotNull);
      expect(normalizeBarcode(both), both);
      expect(barcodeLookupKeys(both), [both, '0${expandUpcE(both)}']);
      expect(barcodeLookupKeys('0${expandUpcE(both)}'),
          ['0${expandUpcE(both)}', both]);
    });

    test('everything else stays as cleaned', () {
      expect(normalizeBarcode('4006381333931'), '4006381333931');
      expect(normalizeBarcode('6221234567890'), '6221234567890',
          reason: 'a wrong check digit is a shop label, not a UPC');
      expect(normalizeBarcode('123456789013'), '123456789013',
          reason: '12 digits with a wrong check digit are not a UPC-A');
      expect(normalizeBarcode('abc-123'), 'ABC123');
      expect(normalizeBarcode('   '), '');
      expect(normalizeBarcodeOrNull(' \n'), isNull);
      expect(normalizeBarcodeOrNull(null), isNull);
    });

    test('is idempotent, so a stored code normalizes to itself', () {
      for (final raw in [
        '036000291452', '04252614', '01234565', '96385074',
        '00036000291452', '٤٠٠٦٣٨١٣٣٣٩٣١', 'abc-123', '6221234567890',
      ]) {
        final once = normalizeBarcode(raw);
        expect(normalizeBarcode(once), once, reason: raw);
      }
    });
  });

  group('isPlausibleScan', () {
    test('EAN and UPC reads with a wrong check digit are misreads', () {
      expect(isPlausibleScan('4006381333931', BarcodeSymbology.ean13), isTrue);
      expect(isPlausibleScan('4006381333937', BarcodeSymbology.ean13), isFalse);
      expect(isPlausibleScan('400638133393', BarcodeSymbology.ean13), isFalse,
          reason: 'a digit lost');
      expect(isPlausibleScan('96385074', BarcodeSymbology.ean8), isTrue);
      expect(isPlausibleScan('96385075', BarcodeSymbology.ean8), isFalse);
      expect(isPlausibleScan('036000291452', BarcodeSymbology.upcA), isTrue);
      expect(isPlausibleScan('0036000291452', BarcodeSymbology.upcA), isTrue);
      expect(isPlausibleScan('036000291453', BarcodeSymbology.upcA), isFalse);
      expect(isPlausibleScan('04252614', BarcodeSymbology.upcE), isTrue);
      expect(isPlausibleScan('04252615', BarcodeSymbology.upcE), isFalse);
    });

    test('other symbologies only need a value', () {
      expect(isPlausibleScan('ABC-123', BarcodeSymbology.code39), isTrue);
      expect(isPlausibleScan('x', BarcodeSymbology.code128), isTrue);
      expect(isPlausibleScan(' ', BarcodeSymbology.qr), isFalse);
      expect(isPlausibleScan('12345678901231', BarcodeSymbology.itf), isTrue);
      expect(isPlausibleScan('12345', BarcodeSymbology.itf), isFalse);
    });
  });

  group('ScanConfirmer', () {
    Duration ms(int value) => Duration(milliseconds: value);

    test('a value is taken only when read twice in a row within 400 ms', () {
      final confirmer = ScanConfirmer();
      expect(confirmer.offer('A', ms(0)), isNull);
      expect(confirmer.offer('A', ms(150)), 'A');
    });

    test('a different read in between starts over', () {
      final confirmer = ScanConfirmer();
      expect(confirmer.offer('A', ms(0)), isNull);
      expect(confirmer.offer('B', ms(100)), isNull, reason: 'a misread');
      expect(confirmer.offer('A', ms(200)), isNull);
      expect(confirmer.offer('A', ms(300)), 'A');
    });

    test('two reads too far apart are not "in a row"', () {
      final confirmer = ScanConfirmer();
      expect(confirmer.offer('A', ms(0)), isNull);
      expect(confirmer.offer('A', ms(900)), isNull);
      expect(confirmer.offer('A', ms(1200)), 'A');
    });

    test('after a confirmation it starts from scratch', () {
      final confirmer = ScanConfirmer();
      confirmer.offer('A', ms(0));
      expect(confirmer.offer('A', ms(100)), 'A');
      expect(confirmer.offer('A', ms(200)), isNull);
    });
  });

  group('BarcodeScanFilter', () {
    Duration ms(int value) => Duration(milliseconds: value);

    test('a misread with a wrong check digit never counts', () {
      final filter = BarcodeScanFilter();
      expect(
        filter.offerFrame([('4006381333937', BarcodeSymbology.ean13)], ms(0)),
        isNull,
      );
      expect(
        filter.offerFrame([('4006381333937', BarcodeSymbology.ean13)], ms(100)),
        isNull,
      );
    });

    test('UPC-A and EAN-13 reads of one packet agree with each other', () {
      final filter = BarcodeScanFilter();
      expect(
        filter.offerFrame([('036000291452', BarcodeSymbology.upcA)], ms(0)),
        isNull,
      );
      expect(
        filter.offerFrame([('0036000291452', BarcodeSymbology.ean13)], ms(120)),
        '0036000291452',
      );
    });

    test('two different codes in one frame confirm nothing', () {
      final filter = BarcodeScanFilter();
      final frame = [
        ('4006381333931', BarcodeSymbology.ean13),
        ('96385074', BarcodeSymbology.ean8),
      ];
      expect(filter.offerFrame(frame, ms(0)), isNull);
      expect(filter.offerFrame(frame, ms(100)), isNull);
    });

    test('formats that are not read for products are ignored', () {
      final filter = BarcodeScanFilter();
      expect(filter.offerFrame([('123', null)], ms(0)), isNull);
      expect(filter.offerFrame([('123', null)], ms(100)), isNull);
    });
  });
}
