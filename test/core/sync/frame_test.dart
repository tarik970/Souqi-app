import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/sync/frame.dart';
import 'package:souqi/core/sync/noise.dart';

Uint8List filled(int length, int seed) {
  final random = Random(seed);
  final out = Uint8List(length);
  for (var i = 0; i < length; i++) {
    out[i] = random.nextInt(256);
  }
  return out;
}

/// Text that deflates well, like a batch of rows.
Uint8List rows(int length) => Uint8List.fromList(List.generate(
    length, (i) => 'invoice_items|sugar|1000|5250|SYP|'.codeUnitAt(i % 34)));

NoiseCipherState cipher([int seed = 1]) =>
    NoiseCipherState()..initializeKey(filled(32, seed));

(FrameEncoder, FrameDecoder) codec({bool compress = true}) =>
    (FrameEncoder(cipher(), compress: compress), FrameDecoder(cipher()));

int lengthField(Uint8List wire) => ByteData.sublistView(wire).getUint32(0);

Uint8List bodyOf(Uint8List wire) => Uint8List.fromList(wire.sublist(4));

/// A frame the encoder would never build: any plaintext, properly sealed.
Uint8List sealed(NoiseCipherState cipher, List<int> plaintext) =>
    cipher.encryptWithAd(const [], plaintext);

void main() {
  group('a frame', () {
    test('is length ‖ AEAD(type ‖ flags ‖ payload) ‖ tag', () {
      final (encoder, _) = codec();
      final payload = utf8.encode('{"hello":1}');
      final wire = encoder.encode(21, Uint8List.fromList(payload));
      expect(wire.length, 4 + 2 + payload.length + 16);
      expect(lengthField(wire), 2 + payload.length + 16);
      // The same bytes as Noise makes of the plaintext, by hand.
      expect(bodyOf(wire), sealed(cipher(), [21, 0, ...payload]));
    });

    test('round trips, each frame under the next counter value', () {
      final (encoder, decoder) = codec();
      for (var i = 0; i < 20; i++) {
        final payload = filled(i * 37, i);
        final frame = decoder.decode(bodyOf(encoder.encode(i, payload)));
        expect(frame.type, i);
        expect(frame.payload, payload);
      }
    });

    test('an empty payload is 22 bytes on the wire', () {
      final (encoder, decoder) = codec();
      final wire = encoder.encode(13, Uint8List(0));
      expect(wire.length, 22);
      expect(lengthField(wire), frameMinBody);
      final frame = decoder.decode(bodyOf(wire));
      expect(frame.type, 13);
      expect(frame.payload, isEmpty);
    });

    test('every type byte travels', () {
      final (encoder, decoder) = codec();
      for (final type in [0, 1, 127, 128, 255]) {
        expect(decoder.decode(bodyOf(encoder.encode(type, Uint8List(1)))).type,
            type);
      }
      expect(() => encoder.encode(256, Uint8List(0)), throwsArgumentError);
      expect(() => encoder.encode(-1, Uint8List(0)), throwsArgumentError);
    });
  });

  group('compression', () {
    test('a large payload that deflates is deflated', () {
      final (encoder, decoder) = codec();
      final payload = rows(100 * 1024);
      final wire = encoder.encode(21, payload);
      expect(wire.length, lessThan(payload.length ~/ 10));
      expect(decoder.decode(bodyOf(wire)).payload, payload);
      // Bit 0 of the flags says so.
      final text = cipher().decryptWithAd(const [], bodyOf(wire));
      expect(text[1], frameFlagDeflated);
    });

    test('512 bytes or fewer are sent as they are', () {
      final (encoder, decoder) = codec();
      final payload = rows(512);
      final wire = encoder.encode(21, payload);
      expect(wire.length, 4 + 2 + 512 + 16);
      expect(decoder.decode(bodyOf(wire)).payload, payload);

      final more = rows(513);
      expect(encoder.encode(21, more).length, lessThan(4 + 2 + 513 + 16));
    });

    test('a payload that does not get smaller is sent as it is', () {
      final (encoder, decoder) = codec();
      final payload = filled(4096, 9);
      final wire = encoder.encode(32, payload);
      expect(wire.length, 4 + 2 + 4096 + 16);
      expect(cipher().decryptWithAd(const [], bodyOf(wire))[1], 0);
      expect(decoder.decode(bodyOf(wire)).payload, payload);
    });

    test('compress: false never deflates, and both read both', () {
      final (plain, decoder) = codec(compress: false);
      final payload = rows(10000);
      final wire = plain.encode(21, payload);
      expect(wire.length, 4 + 2 + 10000 + 16);
      expect(decoder.decode(bodyOf(wire)).payload, payload);
    });
  });

  group('limits', () {
    test('the largest frame: 1 MiB of plaintext', () {
      final (encoder, decoder) = codec();
      final payload = filled(frameMaxPayload, 3);
      final wire = encoder.encode(32, payload);
      expect(lengthField(wire), frameMaxBody);
      expect(decoder.decode(bodyOf(wire)).payload, payload);
    });

    test('one byte more is refused, and the counter does not move', () {
      final (encoder, decoder) = codec();
      expect(() => encoder.encode(32, filled(frameMaxPayload + 1, 3)),
          throwsArgumentError);
      // The next frame is still frame number 0 for the decoder.
      final wire = encoder.encode(1, Uint8List.fromList([1, 2, 3]));
      expect(decoder.decode(bodyOf(wire)).payload, [1, 2, 3]);
    });

    test('up to 4 MiB fit when they deflate into a frame', () {
      final (encoder, decoder) = codec();
      final payload = Uint8List(frameMaxInflated);
      final wire = encoder.encode(32, payload);
      expect(wire.length, lessThan(64 * 1024));
      expect(decoder.decode(bodyOf(wire)).payload.length, frameMaxInflated);

      expect(() => encoder.encode(32, Uint8List(frameMaxInflated + 1)),
          throwsArgumentError);
    });

    test('a zip bomb ends in a FrameException at the 4 MiB limit', () {
      // 64 MiB of zeros deflate into about 64 KB: a valid frame from a
      // peer that holds the key and means harm.
      final bomb = ZLibEncoder().convert(Uint8List(64 * 1024 * 1024));
      expect(bomb.length, lessThan(frameMaxPayload));
      final body = sealed(cipher(), [32, frameFlagDeflated, ...bomb]);
      expect(
        () => FrameDecoder(cipher()).decode(body),
        throwsA(isA<FrameException>().having(
            (e) => e.reason, 'reason', contains('beyond the limit'))),
      );
    });

    test('one byte over the inflate limit is refused, the limit is not', () {
      final atLimit = ZLibEncoder().convert(Uint8List(frameMaxInflated));
      final over = ZLibEncoder().convert(Uint8List(frameMaxInflated + 1));
      expect(
        FrameDecoder(cipher())
            .decode(sealed(cipher(), [32, 1, ...atLimit]))
            .payload
            .length,
        frameMaxInflated,
      );
      expect(
        () => FrameDecoder(cipher()).decode(sealed(cipher(), [32, 1, ...over])),
        throwsA(isA<FrameException>()),
      );
    });
  });

  group('what is not a frame', () {
    test('deflate flag on data that is not zlib', () {
      final body = sealed(cipher(), [21, frameFlagDeflated, ...filled(300, 5)]);
      expect(() => FrameDecoder(cipher()).decode(body),
          throwsA(isA<FrameException>()));
    });

    test('deflate flag on an empty payload', () {
      final body = sealed(cipher(), [21, frameFlagDeflated]);
      expect(() => FrameDecoder(cipher()).decode(body),
          throwsA(isA<FrameException>()));
    });

    test('a deflated payload cut short', () {
      final whole = ZLibEncoder().convert(rows(5000));
      for (final keep in [1, 2, whole.length ~/ 2, whole.length - 1]) {
        final body = sealed(
            cipher(), [21, frameFlagDeflated, ...whole.sublist(0, keep)]);
        expect(() => FrameDecoder(cipher()).decode(body),
            throwsA(isA<FrameException>()),
            reason: 'kept $keep of ${whole.length}');
      }
    });

    test('unknown flag bits', () {
      for (final flags in [0x02, 0x03, 0x80, 0xFF]) {
        final body = sealed(cipher(), [21, flags, 1, 2, 3]);
        expect(() => FrameDecoder(cipher()).decode(body),
            throwsA(isA<FrameException>()),
            reason: 'flags $flags');
      }
    });

    test('a body shorter than type + flags + tag, or longer than a frame', () {
      final decoder = FrameDecoder(cipher());
      expect(() => decoder.decode(Uint8List(17)),
          throwsA(isA<FrameException>()));
      expect(() => decoder.decode(Uint8List(frameMaxBody + 1)),
          throwsA(isA<FrameException>()));
    });

    test('a frame under another key', () {
      final wire = FrameEncoder(cipher(1)).encode(1, Uint8List(5));
      expect(() => FrameDecoder(cipher(2)).decode(bodyOf(wire)),
          throwsA(isA<FrameException>()));
    });

    test('the same frame twice (a replay)', () {
      final (encoder, decoder) = codec();
      final wire = encoder.encode(1, Uint8List(5));
      decoder.decode(bodyOf(wire));
      expect(() => decoder.decode(bodyOf(wire)),
          throwsA(isA<FrameException>()));
    });

    test('two frames in the wrong order, or one missing', () {
      final (encoder, decoder) = codec();
      final first = encoder.encode(1, Uint8List(5));
      final second = encoder.encode(2, Uint8List(5));
      expect(() => decoder.decode(bodyOf(second)),
          throwsA(isA<FrameException>()));
      // In order they are fine (a failure does not move the counter).
      expect(decoder.decode(bodyOf(first)).type, 1);
      expect(decoder.decode(bodyOf(second)).type, 2);
    });

    test('any flipped bit', () {
      final wire = FrameEncoder(cipher()).encode(21, filled(40, 8));
      final body = bodyOf(wire);
      for (var bit = 0; bit < body.length * 8; bit++) {
        final damaged = Uint8List.fromList(body);
        damaged[bit ~/ 8] ^= 1 << (bit % 8);
        expect(() => FrameDecoder(cipher()).decode(damaged),
            throwsA(isA<FrameException>()),
            reason: 'bit $bit');
      }
    });
  });

  group('FrameReader', () {
    late FrameEncoder encoder;
    late List<Uint8List> payloads;
    late Uint8List stream;

    setUp(() {
      encoder = FrameEncoder(cipher());
      payloads = [
        Uint8List(0),
        filled(1, 1),
        filled(700, 2),
        rows(3000),
        filled(70000, 3),
        Uint8List(0),
        filled(5, 4),
      ];
      final out = BytesBuilder();
      for (var i = 0; i < payloads.length; i++) {
        out.add(encoder.encode(i, payloads[i]));
      }
      stream = out.takeBytes();
    });

    void expectAll(Iterable<List<int>> chunks) {
      final reader = FrameReader();
      final decoder = FrameDecoder(cipher());
      var next = 0;
      for (final chunk in chunks) {
        reader.add(chunk);
        for (var body = reader.nextFrame();
            body != null;
            body = reader.nextFrame()) {
          final frame = decoder.decode(body);
          expect(frame.type, next);
          expect(frame.payload, payloads[next]);
          next++;
        }
      }
      expect(next, payloads.length);
      expect(reader.buffered, 0);
    }

    test('many frames in one chunk', () => expectAll([stream]));

    test('one byte at a time', () {
      expectAll([
        for (var i = 0; i < stream.length; i++)
          Uint8List.sublistView(stream, i, i + 1),
      ]);
    });

    test('split in two at every position of the first frames', () {
      for (var at = 0; at <= 800; at++) {
        expectAll([stream.sublist(0, at), stream.sublist(at)]);
      }
    });

    test('random chunk sizes', () {
      for (var seed = 0; seed < 50; seed++) {
        final random = Random(seed);
        final chunks = <Uint8List>[];
        var at = 0;
        while (at < stream.length) {
          final size = min(stream.length - at,
              random.nextBool() ? random.nextInt(8) : random.nextInt(20000));
          chunks.add(Uint8List.sublistView(stream, at, at + size));
          at += size;
        }
        expectAll(chunks);
      }
    });

    test('an incomplete frame is "not yet", not an error', () {
      final reader = FrameReader();
      expect(reader.nextFrame(), isNull);
      reader.add(stream.sublist(0, 3));
      expect(reader.nextFrame(), isNull);
      reader.add(stream.sublist(3, 21));
      expect(reader.nextFrame(), isNull);
      reader.add(stream.sublist(21, 22));
      expect(reader.nextFrame(), isNotNull);
      expect(reader.nextFrame(), isNull);
    });

    test('a length of 0, below the minimum or above the maximum', () {
      for (final length in [0, 1, 17, frameMaxBody + 1, 0x7FFFFFFF, 0xFFFFFFFF]) {
        final reader = FrameReader();
        final header = Uint8List(4);
        ByteData.sublistView(header).setUint32(0, length);
        reader.add(header);
        expect(reader.nextFrame, throwsA(isA<FrameException>()),
            reason: 'length $length');
        // Dead for good: more bytes change nothing and are not kept.
        reader.add(Uint8List(100));
        expect(reader.nextFrame, throwsA(isA<FrameException>()));
        expect(reader.buffered, 0);
        expect(reader.capacity, 0);
      }
    });

    test('the limits themselves are accepted', () {
      for (final length in [frameMinBody, frameMaxBody]) {
        final reader = FrameReader();
        final header = Uint8List(4);
        ByteData.sublistView(header).setUint32(0, length);
        reader.add(header);
        expect(reader.nextFrame(), isNull);
      }
    });

    test('a length field alone reserves no memory', () {
      final reader = FrameReader();
      final header = Uint8List(4);
      ByteData.sublistView(header).setUint32(0, frameMaxBody);
      reader.add(header);
      reader.add(Uint8List(10));
      expect(reader.nextFrame(), isNull);
      expect(reader.capacity, lessThanOrEqualTo(256));
    });

    test('the buffer of a big frame is given back', () {
      final reader = FrameReader();
      reader.add(FrameEncoder(cipher()).encode(1, filled(300000, 1)));
      expect(reader.capacity, greaterThan(300000));
      expect(reader.nextFrame(), isNotNull);
      expect(reader.capacity, 0);
    });

    test('handshake messages: a u16 length, 1..1024', () {
      final reader = FrameReader();
      final message = filled(48, 6);
      final framed = encodeHandshakeFrame(message);
      expect(framed.sublist(0, 2), [0, 48]);
      reader.add(framed.sublist(0, 10));
      expect(reader.nextHandshake(), isNull);
      reader.add(framed.sublist(10));
      expect(reader.nextHandshake(), message);
      expect(reader.nextHandshake(), isNull);

      final largest = filled(handshakeFrameMax, 7);
      reader.add(encodeHandshakeFrame(largest));
      expect(reader.nextHandshake(), largest);

      expect(() => encodeHandshakeFrame(const []), throwsArgumentError);
      expect(() => encodeHandshakeFrame(Uint8List(handshakeFrameMax + 1)),
          throwsArgumentError);
    });

    test('a handshake length of 0 or above 1024', () {
      for (final header in [
        [0, 0],
        [4, 1],
        [0xFF, 0xFF],
      ]) {
        final reader = FrameReader()..add(header);
        expect(reader.nextHandshake, throwsA(isA<FrameException>()));
      }
    });

    test('handshake messages, then frames, from one chunk', () {
      final reader = FrameReader();
      reader.add([
        ...encodeHandshakeFrame([1, 2, 3]),
        ...encodeHandshakeFrame([4]),
        ...stream,
      ]);
      expect(reader.nextHandshake(), [1, 2, 3]);
      expect(reader.nextHandshake(), [4]);
      final decoder = FrameDecoder(cipher());
      expect(decoder.decode(reader.nextFrame()!).type, 0);
      expect(decoder.decode(reader.nextFrame()!).type, 1);
    });
  });
}
