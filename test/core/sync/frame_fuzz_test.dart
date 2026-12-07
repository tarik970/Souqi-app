// FUZZ: whatever bytes arrive, the frame reader and decoder end in one of
// three ways — a frame the sender really sent, "not complete yet", or a
// FrameException. Never another exception, never a wrong frame, never a
// buffer beyond the caps.
//
// Every run is seeded and the seed is printed on failure. To run one seed
// again, or more of them:
//
//   flutter test --concurrency=1 test/core/sync/frame_fuzz_test.dart \
//       --dart-define=SOUQI_FUZZ_SEED=12345 --dart-define=SOUQI_FUZZ_RUNS=1
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/sync/frame.dart';
import 'package:souqi/core/sync/noise.dart';

const int baseSeed =
    int.fromEnvironment('SOUQI_FUZZ_SEED', defaultValue: 20261206);
const int runsFactor = int.fromEnvironment('SOUQI_FUZZ_RUNS', defaultValue: 0);

/// [runs] seeded runs of [body]; a failure names its seed.
void fuzz(String name, int runs, void Function(Random random) body) {
  test(name, () {
    final count = runsFactor > 0 ? runsFactor : runs;
    for (var i = 0; i < count; i++) {
      final seed = baseSeed + i;
      try {
        body(Random(seed));
      } catch (e, stack) {
        fail('SEED $seed (run it again with '
            '--dart-define=SOUQI_FUZZ_SEED=$seed '
            '--dart-define=SOUQI_FUZZ_RUNS=1): $e\n$stack');
      }
    }
  });
}

Uint8List randomBytes(Random random, int length) {
  final out = Uint8List(length);
  for (var i = 0; i < length; i++) {
    out[i] = random.nextInt(256);
  }
  return out;
}

NoiseCipherState cipher(int seed) =>
    NoiseCipherState()..initializeKey(randomBytes(Random(seed), 32));

/// [stream] in pieces of random sizes: single bytes, small runs, big runs.
List<Uint8List> pieces(Random random, Uint8List stream) {
  final out = <Uint8List>[];
  var at = 0;
  while (at < stream.length) {
    final size = switch (random.nextInt(3)) {
      0 => 1,
      1 => 1 + random.nextInt(16),
      _ => 1 + random.nextInt(4096),
    };
    final end = min(stream.length, at + size);
    out.add(Uint8List.sublistView(stream, at, end));
    at = end;
  }
  return out;
}

class Sent {
  Sent(this.type, this.payload);
  final int type;
  final Uint8List payload;
}

/// Feeds [stream] to a reader + decoder and returns the frames that came
/// out before the stream ended or was refused. Anything but a
/// [FrameException] escapes — and fails the run.
List<Frame> readAll(Random random, Uint8List stream, NoiseCipherState key) {
  final reader = FrameReader();
  final decoder = FrameDecoder(key);
  final frames = <Frame>[];
  var fed = 0;
  var largest = 0;
  try {
    for (final piece in pieces(random, stream)) {
      reader.add(piece);
      fed += piece.length;
      largest = max(largest, piece.length);
      // Never more than twice what really arrived, and never more than a
      // frame and the piece that completed it.
      expect(reader.capacity, lessThanOrEqualTo(max(256, 2 * fed)));
      expect(reader.capacity,
          lessThanOrEqualTo(2 * (4 + frameMaxBody + largest)));
      for (var body = reader.nextFrame();
          body != null;
          body = reader.nextFrame()) {
        final frame = decoder.decode(body);
        expect(frame.payload.length, lessThanOrEqualTo(frameMaxInflated));
        frames.add(frame);
      }
    }
  } on FrameException {
    // The defined end. The reader holds nothing of a refused stream when
    // the refusal was its own.
    expect(reader.capacity, lessThanOrEqualTo(2 * (4 + frameMaxBody + largest)));
  }
  return frames;
}

void expectPrefix(List<Frame> got, List<Sent> sent) {
  expect(got.length, lessThanOrEqualTo(sent.length));
  for (var i = 0; i < got.length; i++) {
    expect(got[i].type, sent[i].type, reason: 'frame $i');
    expect(got[i].payload, sent[i].payload, reason: 'frame $i');
  }
}

void main() {
  fuzz('garbage is refused or waited for, nothing else', 3000, (random) {
    final garbage = randomBytes(random, random.nextInt(3000));
    // Half of the time the first length looks plausible, so that the
    // decoder — not only the length check — sees garbage.
    if (garbage.length >= 4 && random.nextBool()) {
      ByteData.sublistView(garbage)
          .setUint32(0, frameMinBody + random.nextInt(600));
    }
    final frames = readAll(random, garbage, cipher(1));
    // Without the key not one frame can be made.
    expect(frames, isEmpty);
  });

  fuzz('garbage in the handshake phase', 3000, (random) {
    final garbage = randomBytes(random, random.nextInt(3000));
    final reader = FrameReader();
    var taken = 0;
    try {
      for (final piece in pieces(random, garbage)) {
        reader.add(piece);
        for (var message = reader.nextHandshake();
            message != null;
            message = reader.nextHandshake()) {
          expect(message.length, inInclusiveRange(1, handshakeFrameMax));
          taken += 2 + message.length;
        }
      }
    } on FrameException {
      expect(reader.capacity, 0);
    }
    expect(taken, lessThanOrEqualTo(garbage.length));
    expect(reader.capacity, lessThanOrEqualTo(max(256, 2 * garbage.length)));
  });

  fuzz('a damaged stream yields a prefix of what was sent', 1500, (random) {
    final encoder = FrameEncoder(cipher(2));
    final sent = <Sent>[];
    final out = BytesBuilder();
    final boundaries = <int>[0];
    for (var i = random.nextInt(8) + 1; i > 0; i--) {
      final length = switch (random.nextInt(5)) {
        0 => 0,
        1 => random.nextInt(32),
        2 => random.nextInt(600),
        3 => 513 + random.nextInt(4000),
        _ => random.nextInt(20000),
      };
      // Some random (stays as it is), some repetitive (gets deflated).
      final payload = random.nextBool()
          ? randomBytes(random, length)
          : Uint8List.fromList(List.generate(length, (j) => 65 + j % 7));
      final message = Sent(random.nextInt(256), payload);
      sent.add(message);
      out.add(encoder.encode(message.type, message.payload));
      boundaries.add(out.length);
    }
    final clean = out.takeBytes();

    Uint8List damaged;
    switch (random.nextInt(8)) {
      case 0: // one flipped bit
        damaged = Uint8List.fromList(clean);
        damaged[random.nextInt(damaged.length)] ^= 1 << random.nextInt(8);
      case 1: // cut short
        damaged = clean.sublist(0, random.nextInt(clean.length + 1));
      case 2: // bytes inserted
        final at = random.nextInt(clean.length + 1);
        damaged = Uint8List.fromList([
          ...clean.sublist(0, at),
          ...randomBytes(random, 1 + random.nextInt(40)),
          ...clean.sublist(at),
        ]);
      case 3: // bytes removed
        final from = random.nextInt(clean.length);
        final to = min(clean.length, from + 1 + random.nextInt(40));
        damaged =
            Uint8List.fromList([...clean.sublist(0, from), ...clean.sublist(to)]);
      case 4: // a whole frame twice
        final k = random.nextInt(sent.length);
        damaged = Uint8List.fromList([
          ...clean.sublist(0, boundaries[k + 1]),
          ...clean.sublist(boundaries[k], boundaries[k + 1]),
          ...clean.sublist(boundaries[k + 1]),
        ]);
      case 5: // a whole frame missing
        final k = random.nextInt(sent.length);
        damaged = Uint8List.fromList([
          ...clean.sublist(0, boundaries[k]),
          ...clean.sublist(boundaries[k + 1]),
        ]);
      case 6: // a length field replaced
        final k = random.nextInt(sent.length);
        damaged = Uint8List.fromList(clean);
        final value = switch (random.nextInt(4)) {
          0 => 0,
          1 => 0xFFFFFFFF,
          2 => frameMaxBody + 1 + random.nextInt(1000),
          _ => random.nextInt(frameMaxBody),
        };
        ByteData.sublistView(damaged).setUint32(boundaries[k], value);
      default: // a range overwritten with noise
        damaged = Uint8List.fromList(clean);
        final from = random.nextInt(damaged.length);
        final to = min(damaged.length, from + 1 + random.nextInt(64));
        damaged.setRange(from, to, randomBytes(random, to - from));
    }

    final frames = readAll(random, damaged, cipher(2));
    expectPrefix(frames, sent);
    // And the undamaged stream gives everything.
    if (_same(damaged, clean)) expect(frames.length, sent.length);
  });

  fuzz('an undamaged stream arrives whole, however it is cut', 300, (random) {
    final encoder = FrameEncoder(cipher(3));
    final sent = <Sent>[];
    final out = BytesBuilder();
    for (var i = random.nextInt(12) + 1; i > 0; i--) {
      final payload = random.nextBool()
          ? randomBytes(random, random.nextInt(5000))
          : Uint8List(random.nextInt(50000));
      sent.add(Sent(random.nextInt(256), payload));
      out.add(encoder.encode(sent.last.type, payload));
    }
    final frames = readAll(random, out.takeBytes(), cipher(3));
    expect(frames.length, sent.length);
    expectPrefix(frames, sent);
  });

  fuzz('a peer that holds the key and sends nonsense', 1500, (random) {
    // Properly sealed plaintexts the encoder would never produce: random
    // flags, "deflated" noise, deflate streams cut short or grown.
    final key = cipher(4);
    final List<int> plaintext;
    switch (random.nextInt(6)) {
      case 0:
        plaintext = randomBytes(random, 2 + random.nextInt(300));
      case 1:
        plaintext = [
          random.nextInt(256),
          frameFlagDeflated,
          ...randomBytes(random, random.nextInt(300)),
        ];
      case 2:
        final good = ZLibEncoder()
            .convert(Uint8List(random.nextInt(100000)));
        plaintext = [
          1,
          frameFlagDeflated,
          ...good.sublist(0, random.nextInt(good.length + 1)),
        ];
      case 3:
        final good = ZLibEncoder().convert(randomBytes(random, 2000));
        final bad = Uint8List.fromList(good);
        bad[random.nextInt(bad.length)] ^= 1 << random.nextInt(8);
        plaintext = [1, frameFlagDeflated, ...bad];
      case 4:
        final good = ZLibEncoder().convert(Uint8List(random.nextInt(3000)));
        plaintext = [
          1,
          frameFlagDeflated,
          ...good,
          ...randomBytes(random, random.nextInt(20)),
        ];
      default:
        plaintext = [
          random.nextInt(256),
          random.nextInt(256),
          ...Uint8List(random.nextInt(300)),
        ];
    }
    final body = key.encryptWithAd(const [], plaintext);
    try {
      final frame = FrameDecoder(cipher(4)).decode(body);
      expect(frame.payload.length, lessThanOrEqualTo(frameMaxInflated));
      expect(plaintext[1] & ~frameFlagDeflated, 0,
          reason: 'unknown flags must not pass');
    } on FrameException {
      // Defined.
    }
  });

  test('bombs of every size stop at the limit', () {
    for (final megabytes in [5, 16, 100]) {
      final bomb = ZLibEncoder().convert(Uint8List(megabytes * 1024 * 1024));
      expect(bomb.length, lessThan(frameMaxPayload));
      final body =
          cipher(5).encryptWithAd(const [], [32, frameFlagDeflated, ...bomb]);
      expect(() => FrameDecoder(cipher(5)).decode(body),
          throwsA(isA<FrameException>()),
          reason: '$megabytes MiB');
    }
  });
}

bool _same(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
