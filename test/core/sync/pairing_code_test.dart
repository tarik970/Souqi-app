import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/licensing/base32.dart';
import 'package:souqi/core/sync/lan.dart' show LanSockets;
import 'package:souqi/core/sync/pairing_code.dart';

Uint8List bytesOf(int length, int seed) {
  final random = Random(seed);
  return Uint8List.fromList(List.generate(length, (_) => random.nextInt(256)));
}

PairingOffer offer({
  List<String> addresses = const ['192.168.43.1', '10.0.0.5'],
  int port = defaultSyncPort,
}) =>
    PairingOffer(
      addresses: addresses,
      port: port,
      secret: bytesOf(16, 1),
      hubKeyFingerprint: bytesOf(8, 2),
      shopIdPrefix: bytesOf(8, 3),
    );

/// The QR text of [offer] with one field replaced (or removed with null).
String withField(String key, String? value) {
  final text = offer().toQrText();
  final query = text.substring('souqi://pair?'.length).split('&');
  final out = <String>[];
  for (final part in query) {
    if (part.startsWith('$key=')) {
      if (value != null) out.add('$key=$value');
    } else {
      out.add(part);
    }
  }
  return 'souqi://pair?${out.join('&')}';
}

void main() {
  test('the port of the sync', () {
    expect(defaultSyncPort, 48621);
  });

  group('the QR text', () {
    test('is the documented one', () {
      final text = offer().toQrText();
      expect(
        text,
        'souqi://pair?v=1&a=192.168.43.1,10.0.0.5&p=48621'
        '&s=${base32Encode(bytesOf(16, 1))}'
        '&k=${base32Encode(bytesOf(8, 2))}'
        '&h=${base32Encode(bytesOf(8, 3))}',
      );
      // 16 bytes are 26 characters, 8 bytes are 13.
      expect(base32Encode(bytesOf(16, 1)), hasLength(26));
      expect(base32Encode(bytesOf(8, 2)), hasLength(13));
      // Short enough for a QR code a cheap phone camera reads at once.
      expect(text.length, lessThan(140));
    });

    test('round trips', () {
      for (var seed = 0; seed < 200; seed++) {
        final random = Random(seed);
        final original = PairingOffer(
          addresses: [
            for (var i = random.nextInt(3) + 1; i > 0; i--)
              switch (random.nextInt(4)) {
                0 => '10.${random.nextInt(256)}.${random.nextInt(256)}.${random.nextInt(256)}',
                1 => '172.${16 + random.nextInt(16)}.${random.nextInt(256)}.${random.nextInt(256)}',
                2 => '192.168.${random.nextInt(256)}.${random.nextInt(256)}',
                _ => '169.254.${random.nextInt(256)}.${random.nextInt(256)}',
              },
          ],
          port: 1 + random.nextInt(65535),
          secret: bytesOf(16, seed),
          hubKeyFingerprint: bytesOf(8, seed + 1),
          shopIdPrefix: bytesOf(8, seed + 2),
        );
        final parsed = PairingOffer.parse(original.toQrText());
        expect(parsed, isNotNull, reason: 'seed $seed');
        expect(parsed!.version, 1);
        expect(parsed.addresses, original.addresses);
        expect(parsed.port, original.port);
        expect(parsed.secret, original.secret);
        expect(parsed.hubKeyFingerprint, original.hubKeyFingerprint);
        expect(parsed.shopIdPrefix, original.shopIdPrefix);
        expect(parsed.toQrText(), original.toQrText());
      }
    });

    test('surrounding white space from a scanner is nothing', () {
      expect(PairingOffer.parse('  ${offer().toQrText()}\n'), isNotNull);
    });

    test('a new secret is 16 bytes and different every time', () {
      final a = PairingOffer.newSecret();
      final b = PairingOffer.newSecret();
      expect(a, hasLength(16));
      expect(a, isNot(b));
      expect(PairingOffer.newSecret(Random(1)), PairingOffer.newSecret(Random(1)));
    });
  });

  group('what is not an offer', () {
    test('other QR codes', () {
      for (final text in [
        '',
        'hello',
        'https://example.com/pair?v=1',
        'souqi://pay?v=1',
        'SOUQI://PAIR?v=1',
        'souqi://pair',
        'souqi://pair?',
        'WIFI:S:shop;T:WPA;P:secret;;',
        '6281000000123',
      ]) {
        expect(PairingOffer.parse(text), isNull, reason: '"$text"');
      }
    });

    test('a field missing', () {
      for (final key in ['v', 'a', 'p', 's', 'k', 'h']) {
        expect(PairingOffer.parse(withField(key, null)), isNull,
            reason: 'without $key');
      }
    });

    test('a field twice, unknown, or without a value', () {
      final text = offer().toQrText();
      expect(PairingOffer.parse('$text&p=48621'), isNull);
      expect(PairingOffer.parse('$text&x=1'), isNull);
      expect(PairingOffer.parse('$text&'), isNull);
      expect(PairingOffer.parse('$text&=1'), isNull);
      expect(PairingOffer.parse(text.replaceFirst('&p=48621', '&p')), isNull);
    });

    test('another version', () {
      for (final v in ['0', '2', '01', '1.0', '', 'one']) {
        expect(PairingOffer.parse(withField('v', v)), isNull, reason: v);
      }
    });

    test('addresses that are not private IPv4 literals', () {
      for (final a in [
        '',
        '8.8.8.8',
        'example.com',
        'hub.local',
        '192.168.1.1,8.8.8.8',
        '192.168.1.1,',
        ',192.168.1.1',
        '192.168.1.1;10.0.0.1',
        '192.168.1.1 ',
        '192.168.01.1',
        '192.168.1',
        '192.168.1.300',
        '127.0.0.1',
        '0.0.0.0',
        '100.64.0.1',
        '::1',
        'fe80::1',
        '192.168.1.1:80',
        // Nine addresses.
        List.generate(9, (i) => '10.0.0.$i').join(','),
      ]) {
        expect(PairingOffer.parse(withField('a', a)), isNull, reason: '"$a"');
      }
      expect(
        PairingOffer.parse(withField(
            'a', List.generate(8, (i) => '10.0.0.$i').join(','))),
        isNotNull,
      );
    });

    test('loopback is an address only under the test switch', () {
      addTearDown(() => LanSockets.allowLoopbackForTests = false);
      expect(PairingOffer.parse(withField('a', '127.0.0.1')), isNull);
      LanSockets.allowLoopbackForTests = true;
      expect(PairingOffer.parse(withField('a', '127.0.0.1')), isNotNull);
    });

    test('ports', () {
      for (final p in ['0', '65536', '-1', '', '080', '1e3', '48621 ', 'http', '123456']) {
        expect(PairingOffer.parse(withField('p', p)), isNull, reason: '"$p"');
      }
      expect(PairingOffer.parse(withField('p', '1'))!.port, 1);
      expect(PairingOffer.parse(withField('p', '65535'))!.port, 65535);
    });

    test('binary fields of the wrong length or alphabet', () {
      final secret = base32Encode(bytesOf(16, 1));
      final eight = base32Encode(bytesOf(8, 2));
      for (final s in [
        '',
        secret.substring(1),
        '${secret}0',
        secret.toLowerCase(),
        secret.replaceRange(3, 4, 'U'), // not in the alphabet
        secret.replaceRange(3, 4, '-'),
        base32Encode(bytesOf(15, 1)),
        base32Encode(bytesOf(17, 1)),
        // 26 characters whose padding bits are not zero.
        '${secret.substring(0, 25)}Z',
      ]) {
        expect(PairingOffer.parse(withField('s', s)), isNull, reason: 's="$s"');
      }
      for (final key in ['k', 'h']) {
        for (final value in [
          '',
          eight.substring(1),
          '${eight}0',
          base32Encode(bytesOf(7, 1)),
          base32Encode(bytesOf(9, 1)),
          base32Encode(bytesOf(16, 1)),
          eight.toLowerCase(),
        ]) {
          expect(PairingOffer.parse(withField(key, value)), isNull,
              reason: '$key="$value"');
        }
      }
    });

    test('the constructor refuses what parse refuses', () {
      expect(() => offer(addresses: const []), throwsArgumentError);
      expect(() => offer(addresses: const ['8.8.8.8']), throwsArgumentError);
      expect(() => offer(addresses: const ['example.com']), throwsArgumentError);
      expect(() => offer(port: 0), throwsArgumentError);
      expect(() => offer(port: 70000), throwsArgumentError);
      expect(
        () => PairingOffer(addresses: const ['10.0.0.1'], secret: bytesOf(15, 1)),
        throwsArgumentError,
      );
      expect(
        () => PairingOffer(
            addresses: const ['10.0.0.1'],
            secret: bytesOf(16, 1),
            hubKeyFingerprint: bytesOf(7, 1)),
        throwsArgumentError,
      );
      expect(
        () => PairingOffer(
            addresses: const ['10.0.0.1'],
            secret: bytesOf(16, 1),
            shopIdPrefix: bytesOf(9, 1)),
        throwsArgumentError,
      );
      expect(
        () => PairingOffer(
            version: 2, addresses: const ['10.0.0.1'], secret: bytesOf(16, 1)),
        throwsArgumentError,
      );
    });
  });

  group('the typed form', () {
    test('26 characters in groups of four', () {
      final code = offer().typedCode;
      expect(code, matches(RegExp(r'^([0-9A-Z]{4}-){6}[0-9A-Z]{2}$')));
      expect(code.replaceAll('-', ''), base32Encode(bytesOf(16, 1)));
    });

    test('round trips; the fingerprint and the shop are unknown', () {
      for (var seed = 0; seed < 100; seed++) {
        final secret = bytesOf(16, seed);
        final shown =
            PairingOffer(addresses: const ['192.168.43.1'], secret: secret);
        final typed = PairingOffer.fromTyped(
            address: '192.168.43.1', code: shown.typedCode);
        expect(typed, isNotNull);
        expect(typed!.secret, secret);
        expect(typed.addresses, ['192.168.43.1']);
        expect(typed.port, defaultSyncPort);
        expect(typed.hubKeyFingerprint, isNull);
        expect(typed.shopIdPrefix, isNull);
        expect(typed.toQrText, throwsStateError);
      }
    });

    test('forgiving: spaces, dashes, lower case, O/0, I/L/1, Arabic digits',
        () {
      // A secret whose code has a 0 and a 1 in it.
      late Uint8List secret;
      late String code;
      for (var seed = 0;; seed++) {
        secret = bytesOf(16, seed);
        code = base32Encode(secret);
        if (code.contains('0') && code.contains('1')) break;
      }
      final spellings = [
        code,
        code.toLowerCase(),
        groupCodeText(code),
        groupCodeText(code, separator: ' '),
        '  ${groupCodeText(code).toLowerCase()}  ',
        code.replaceAll('0', 'O'),
        code.replaceAll('0', 'o'),
        code.replaceAll('1', 'I'),
        code.replaceAll('1', 'l'),
        code.replaceAll('1', 'L'),
        code.split('').join(' '),
        code.replaceAll('0', '٠').replaceAll('1', '١'),
        '‏${groupCodeText(code)}‎',
      ];
      for (final spelling in spellings) {
        final typed =
            PairingOffer.fromTyped(address: '10.0.0.1', code: spelling);
        expect(typed, isNotNull, reason: '"$spelling"');
        expect(typed!.secret, secret, reason: '"$spelling"');
      }
    });

    test('the address is typed separately, with its own forgiveness', () {
      final code = offer().typedCode;
      for (final address in [
        '192.168.43.1',
        ' 192.168.43.1 ',
        '192.168.43.1‏',
        '١٩٢.١٦٨.٤٣.١',
        '۱۹۲.۱۶۸.۴۳.۱',
        '192. 168. 43. 1',
      ]) {
        final typed = PairingOffer.fromTyped(address: address, code: code);
        expect(typed, isNotNull, reason: '"$address"');
        expect(typed!.addresses, ['192.168.43.1']);
      }
      final other =
          PairingOffer.fromTyped(address: '10.0.0.9', port: 50000, code: code);
      expect(other!.port, 50000);
    });

    test('what is not an address and a code', () {
      final code = offer().typedCode;
      for (final address in [
        '',
        '8.8.8.8',
        'example.com',
        '192.168.43',
        '192,168,43,1',
        '192.168.43.1:48621',
        '127.0.0.1',
      ]) {
        expect(PairingOffer.fromTyped(address: address, code: code), isNull,
            reason: '"$address"');
      }
      for (final bad in [
        '',
        code.substring(0, code.length - 1),
        '${code}0',
        code.replaceRange(0, 1, 'U'),
        code.replaceRange(0, 1, '!'),
        'not a code',
      ]) {
        expect(PairingOffer.fromTyped(address: '10.0.0.1', code: bad), isNull,
            reason: '"$bad"');
      }
      expect(PairingOffer.fromTyped(address: '10.0.0.1', port: 0, code: code),
          isNull);
      expect(
          PairingOffer.fromTyped(address: '10.0.0.1', port: 65536, code: code),
          isNull);
    });
  });
}
