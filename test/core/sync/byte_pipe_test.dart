import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/sync/byte_pipe.dart';

/// Everything one end receives.
class Tap {
  Tap(BytePipe pipe) {
    pipe.input.listen(chunks.add, onDone: () => done = true);
  }

  final List<Uint8List> chunks = [];
  bool done = false;

  List<int> get bytes => [for (final chunk in chunks) ...chunk];
}

Uint8List range(int from, int length) =>
    Uint8List.fromList(List.generate(length, (i) => (from + i) & 0xFF));

Future<void> settle([int milliseconds = 20]) =>
    Future<void>.delayed(Duration(milliseconds: milliseconds));

void main() {
  group('a perfect pipe', () {
    test('carries bytes both ways, in order, chunk by chunk', () async {
      final (a, b) = MemoryPipe.pair();
      final atA = Tap(a);
      final atB = Tap(b);
      a.add(range(0, 10));
      a.add(range(10, 5));
      b.add(range(100, 3));
      await a.flush();
      await b.flush();
      await settle();
      expect(atB.chunks, [range(0, 10), range(10, 5)]);
      expect(atA.chunks, [range(100, 3)]);
      expect(a.bytesWritten, 15);
      expect(a.chunksWritten, 2);
      expect(a.bytesDelivered, 15);
      expect(atA.done, isFalse);
      expect(atB.done, isFalse);
    });

    test('the receiver gets a copy', () async {
      final (a, b) = MemoryPipe.pair();
      final atB = Tap(b);
      final buffer = range(0, 4);
      a.add(buffer);
      buffer[0] = 99;
      await a.flush();
      await settle();
      expect(atB.bytes, [0, 1, 2, 3]);
    });

    test('nothing is delivered inside add: the other side runs later',
        () async {
      final (a, b) = MemoryPipe.pair();
      final atB = Tap(b);
      a.add(range(0, 4));
      expect(atB.chunks, isEmpty);
      await a.flush();
      await settle();
      expect(atB.chunks, hasLength(1));
    });

    test('close: the other side gets what was written, then the end',
        () async {
      final (a, b) = MemoryPipe.pair();
      final atA = Tap(a);
      final atB = Tap(b);
      a.add(range(0, 4));
      a.add(range(4, 4));
      await a.close();
      await settle();
      expect(atB.bytes, range(0, 8));
      expect(atB.done, isTrue);
      expect(atA.done, isTrue);
      expect(a.isClosed, isTrue);
      expect(b.isClosed, isTrue);
      // Writing to a closed pipe is dropped, on both ends; closing again
      // is nothing.
      a.add(range(0, 1));
      b.add(range(0, 1));
      await a.close();
      await b.close();
      await settle();
      expect(atB.bytes, range(0, 8));
      expect(atA.bytes, isEmpty);
    });

    test('cut: both ends end at once and what was on its way is lost',
        () async {
      final (a, b) = MemoryPipe.pair();
      final atA = Tap(a);
      final atB = Tap(b);
      a.add(range(0, 4));
      a.cut();
      await settle();
      expect(atB.bytes, isEmpty);
      expect(atA.done, isTrue);
      expect(atB.done, isTrue);
      await a.flush(); // does not hang
    });
  });

  group('faults', () {
    test('split: the same bytes in more pieces, the same way per seed',
        () async {
      Future<List<int>> sizes(int seed) async {
        final (a, b) =
            MemoryPipe.pair(aToB: PipeFaults(seed: seed, split: true));
        final atB = Tap(b);
        for (var i = 0; i < 20; i++) {
          a.add(range(i * 50, 50));
        }
        await a.flush();
        await settle();
        expect(atB.bytes, range(0, 1000));
        expect(atB.chunks.length, greaterThan(20));
        return [for (final chunk in atB.chunks) chunk.length];
      }

      final first = await sizes(7);
      expect(await sizes(7), first);
      expect(await sizes(8), isNot(first));
    });

    test('split never loses a one-byte chunk', () async {
      final (a, b) = MemoryPipe.pair(aToB: PipeFaults(seed: 1, split: true));
      final atB = Tap(b);
      a.add(range(5, 1));
      a.add(range(6, 2));
      await a.flush();
      await settle();
      expect(atB.bytes, [5, 6, 7]);
    });

    test('delay: late, but in order', () async {
      final (a, b) = MemoryPipe.pair(
        aToB: PipeFaults(
          seed: 3,
          split: true,
          maxDelay: const Duration(milliseconds: 5),
        ),
      );
      final atB = Tap(b);
      for (var i = 0; i < 10; i++) {
        a.add(range(i * 20, 20));
      }
      await a.flush();
      await settle();
      expect(atB.bytes, range(0, 200));
    });

    test('dropAfterBytes: the rest vanishes and the pipe stays open',
        () async {
      final (a, b) = MemoryPipe.pair(aToB: PipeFaults(dropAfterBytes: 25));
      final atA = Tap(a);
      final atB = Tap(b);
      for (var i = 0; i < 5; i++) {
        a.add(range(i * 10, 10));
      }
      await a.flush();
      b.add(range(200, 3));
      await b.flush();
      await settle();
      expect(atB.bytes, range(0, 25));
      expect(atB.done, isFalse);
      expect(atA.done, isFalse);
      // The other direction is not touched.
      expect(atA.bytes, range(200, 3));
    });

    test('cutAfterBytes: the connection ends in the middle of a chunk',
        () async {
      final (a, b) = MemoryPipe.pair(aToB: PipeFaults(cutAfterBytes: 25));
      final atA = Tap(a);
      final atB = Tap(b);
      for (var i = 0; i < 5; i++) {
        a.add(range(i * 10, 10));
      }
      await a.flush();
      await settle();
      expect(atB.bytes, range(0, 25));
      expect(atB.done, isTrue);
      expect(atA.done, isTrue);
      expect(a.isClosed, isTrue);
    });

    test('cutAfterBytes at 0 delivers nothing', () async {
      final (a, b) = MemoryPipe.pair(aToB: PipeFaults(cutAfterBytes: 0));
      final atB = Tap(b);
      a.add(range(0, 10));
      await settle();
      expect(atB.bytes, isEmpty);
      expect(atB.done, isTrue);
    });

    test('flipBitAtByte: exactly one bit, at that byte', () async {
      for (var seed = 0; seed < 8; seed++) {
        final (a, b) =
            MemoryPipe.pair(aToB: PipeFaults(seed: seed, flipBitAtByte: 17));
        final atB = Tap(b);
        final sent = range(0, 30);
        a.add(sent.sublist(0, 12));
        a.add(sent.sublist(12));
        await a.flush();
        await settle();
        final got = atB.bytes;
        var bits = 0;
        for (var i = 0; i < 30; i++) {
          var diff = got[i] ^ sent[i];
          if (i != 17) expect(diff, 0);
          while (diff != 0) {
            bits += diff & 1;
            diff >>= 1;
          }
        }
        expect(bits, 1);
      }
    });

    test('duplicateChunk: that chunk arrives twice', () async {
      final (a, b) = MemoryPipe.pair(aToB: PipeFaults(duplicateChunk: 1));
      final atB = Tap(b);
      for (var i = 0; i < 3; i++) {
        a.add(range(i * 10, 10));
      }
      await a.flush();
      await settle();
      expect(atB.chunks,
          [range(0, 10), range(10, 10), range(10, 10), range(20, 10)]);
      expect(a.bytesWritten, 30);
      expect(a.bytesDelivered, 40);
    });

    test('swapChunk: that chunk arrives after the next', () async {
      final (a, b) = MemoryPipe.pair(aToB: PipeFaults(swapChunk: 1));
      final atB = Tap(b);
      for (var i = 0; i < 4; i++) {
        a.add(range(i * 10, 10));
      }
      await a.flush();
      await settle();
      expect(atB.chunks,
          [range(0, 10), range(20, 10), range(10, 10), range(30, 10)]);
    });

    test('a swapped last chunk arrives when the pipe is closed', () async {
      final (a, b) = MemoryPipe.pair(aToB: PipeFaults(swapChunk: 1));
      final atB = Tap(b);
      a.add(range(0, 10));
      a.add(range(10, 10));
      await a.flush();
      await settle();
      expect(atB.chunks, [range(0, 10)]);
      await a.close();
      await settle();
      expect(atB.chunks, [range(0, 10), range(10, 10)]);
      expect(atB.done, isTrue);
    });

    test('faults can be switched on while the pipe is in use', () async {
      final (a, b) = MemoryPipe.pair();
      final atB = Tap(b);
      a.add(range(0, 10));
      await a.flush();
      a.faults.cutAfterBytes = a.bytesWritten + 4;
      a.add(range(10, 10));
      await settle();
      expect(atB.bytes, range(0, 14));
      expect(atB.done, isTrue);
    });
  });
}
