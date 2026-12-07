/// FRAMING: how messages are cut out of a TCP byte stream
/// (docs/sync-design.md §3.3).
///
/// AFTER the handshake every message is one frame:
///
/// ```
///  ┌────────────┬──────────────────────────────────────────────┐
///  │ length u32 │ AEAD( type u8 ‖ flags u8 ‖ payload ) ‖ tag16 │
///  └────────────┴──────────────────────────────────────────────┘
///    flags bit0 = payload is zlib-deflated      nonce = the Noise counter
/// ```
///
///  - `length` is big-endian and counts what follows it (ciphertext + tag):
///    18 at least, [frameMaxBody] at most. Anything else ends the session
///    BEFORE a byte is allocated for it.
///  - The plaintext (type + flags + payload as sent) is at most 1 MiB
///    ([frameMaxPlaintext]).
///  - The AEAD is ChaCha20-Poly1305 under the sending direction's Noise
///    transport key, with an empty associated data; its nonce is that
///    direction's counter, so a frame that is dropped, repeated, swapped or
///    changed by one bit fails authentication. The length itself needs no
///    protection: a changed length makes the reader cut the stream at the
///    wrong place, and that fails authentication as well.
///  - The sender deflates (zlib, RFC 1950) a payload longer than
///    [frameCompressAbove] bytes when that makes it smaller, and sets bit 0
///    of `flags`. The other seven bits must be zero.
///  - The receiver inflates into at most [frameMaxInflated] bytes (4 MiB);
///    more than that — a "zip bomb" — ends the session.
///
/// BEFORE the handshake has made a cipher, handshake messages (and the
/// link's opening line, see noise_link.dart) travel as
///
/// ```
///  ┌────────────┬─────────┐
///  │ length u16 │ message │      1 ≤ length ≤ 1024, big-endian
///  └────────────┴─────────┘
/// ```
///
/// A Noise handshake message of the two patterns used is 48 bytes; 1024 is
/// room for a later payload and still nothing a stranger can make the
/// device allocate much for.
///
/// EVERY failure here is a [FrameException] and nothing else: the fuzz test
/// (test/core/sync/frame_fuzz_test.dart) feeds garbage, truncations, flipped
/// bits and oversized lengths and accepts no other outcome.
///
/// Pure Dart (dart:io only for zlib) and synchronous, like noise.dart.
library;

import 'dart:io' show ZLibDecoder, ZLibEncoder;
import 'dart:typed_data';

import 'noise.dart';

/// The largest plaintext of a frame: type + flags + payload as sent.
const int frameMaxPlaintext = 1024 * 1024;

/// The largest payload as sent (after deflating, when it was deflated).
const int frameMaxPayload = frameMaxPlaintext - 2;

/// The largest payload a frame can carry once inflated — and so the largest
/// payload a sender may hand over at all.
const int frameMaxInflated = 4 * 1024 * 1024;

/// Payloads longer than this are deflated when that makes them smaller.
const int frameCompressAbove = 512;

/// The smallest and the largest value of a frame's length field.
const int frameMinBody = 2 + noiseTagLength;
const int frameMaxBody = frameMaxPlaintext + noiseTagLength;

/// The largest handshake-phase message.
const int handshakeFrameMax = 1024;

/// `flags` bit 0.
const int frameFlagDeflated = 0x01;

/// The stream is not a stream of frames: a length out of range, a frame
/// that does not authenticate, unknown flags, a payload that does not
/// inflate or inflates beyond the limit. The session must end. [reason] is
/// for this device's log; nothing is told to the peer.
class FrameException implements Exception {
  const FrameException(this.reason);

  final String reason;

  @override
  String toString() => 'FrameException($reason)';
}

/// One decoded frame.
class Frame {
  const Frame(this.type, this.payload);

  final int type;

  /// The payload as the sender handed it over (already inflated).
  final Uint8List payload;
}

/// A handshake-phase message with its length in front.
Uint8List encodeHandshakeFrame(List<int> message) {
  if (message.isEmpty || message.length > handshakeFrameMax) {
    throw ArgumentError.value(
      message.length,
      'message',
      'a handshake frame is 1..$handshakeFrameMax bytes',
    );
  }
  final out = Uint8List(2 + message.length);
  out[0] = message.length >> 8;
  out[1] = message.length & 0xFF;
  out.setRange(2, out.length, message);
  return out;
}

/// Cuts frames out of a byte stream that arrives in pieces of any size: one
/// byte at a time, many frames in one piece, a frame split anywhere.
///
/// Feed it with [add], then take with [nextFrame] / [nextHandshake] until
/// null ("not complete yet"). TAKE EVERYTHING AFTER EVERY [add]: what the
/// reader holds is then never more than one unfinished frame, and its
/// buffer grows only with bytes that really arrived — a length field alone
/// reserves nothing.
class FrameReader {
  Uint8List _buffer = Uint8List(0);
  int _start = 0;
  int _end = 0;
  FrameException? _broken;

  /// Bytes waiting to be taken.
  int get buffered => _end - _start;

  /// The size of the buffer behind the reader (for the tests that watch
  /// what a hostile stream can make it allocate).
  int get capacity => _buffer.length;

  void add(List<int> chunk) {
    if (_broken != null || chunk.isEmpty) return;
    final live = _end - _start;
    if (_end + chunk.length > _buffer.length) {
      final needed = live + chunk.length;
      if (needed <= _buffer.length) {
        _buffer.setRange(0, live, _buffer, _start);
      } else {
        var size = _buffer.length < 128 ? 256 : _buffer.length * 2;
        while (size < needed) {
          size *= 2;
        }
        final grown = Uint8List(size);
        grown.setRange(0, live, _buffer, _start);
        _buffer = grown;
      }
      _start = 0;
      _end = live;
    }
    _buffer.setRange(_end, _end + chunk.length, chunk);
    _end += chunk.length;
  }

  /// The next handshake-phase message, or null while it is incomplete.
  /// Throws [FrameException] for a length of 0 or above the limit.
  Uint8List? nextHandshake() => _next(2, 1, handshakeFrameMax);

  /// The body of the next frame (ciphertext ‖ tag, for [FrameDecoder]), or
  /// null while it is incomplete. Throws [FrameException] for a length out
  /// of range.
  Uint8List? nextFrame() => _next(4, frameMinBody, frameMaxBody);

  Uint8List? _next(int header, int min, int max) {
    final broken = _broken;
    if (broken != null) throw broken;
    if (_end - _start < header) return null;
    var length = 0;
    for (var i = 0; i < header; i++) {
      length = (length << 8) | _buffer[_start + i];
    }
    if (length < min || length > max) {
      final error = FrameException('a length of $length');
      _broken = error;
      // Nothing of this stream will be read again.
      _buffer = Uint8List(0);
      _start = 0;
      _end = 0;
      throw error;
    }
    if (_end - _start < header + length) return null;
    final from = _start + header;
    // A copy: the buffer is written over by the next piece.
    final body = Uint8List.fromList(
      Uint8List.sublistView(_buffer, from, from + length),
    );
    _start = from + length;
    if (_start == _end) {
      _start = 0;
      _end = 0;
      // A big frame has passed: give its memory back.
      if (_buffer.length > 64 * 1024) _buffer = Uint8List(0);
    }
    return body;
  }
}

/// Builds the frames one side sends. One encoder per direction per session:
/// it owns that direction's Noise counter.
class FrameEncoder {
  FrameEncoder(this._cipher, {this.compress = true});

  final NoiseCipherState _cipher;

  /// False sends every payload as it is (for measuring; the receiver reads
  /// both).
  final bool compress;

  static final ZLibEncoder _deflate = ZLibEncoder(level: 6);

  /// The bytes to write for one message: length ‖ ciphertext ‖ tag.
  ///
  /// Throws [ArgumentError] — and sends nothing, the counter does not move
  /// — when [type] is not a byte or [payload] does not fit one frame: more
  /// than [frameMaxInflated] bytes, or more than [frameMaxPayload] after
  /// deflating.
  Uint8List encode(int type, Uint8List payload) {
    if (type < 0 || type > 0xFF) {
      throw ArgumentError.value(type, 'type', 'a message type is one byte');
    }
    if (payload.length > frameMaxInflated) {
      throw ArgumentError.value(
        payload.length,
        'payload',
        'at most $frameMaxInflated bytes fit one frame',
      );
    }
    List<int> body = payload;
    var flags = 0;
    if (compress && payload.length > frameCompressAbove) {
      final deflated = _deflate.convert(payload);
      if (deflated.length < payload.length) {
        body = deflated;
        flags = frameFlagDeflated;
      }
    }
    if (body.length > frameMaxPayload) {
      throw ArgumentError.value(
        payload.length,
        'payload',
        'does not fit one frame of $frameMaxPlaintext bytes',
      );
    }
    final textLength = 2 + body.length;
    final out = Uint8List(4 + textLength + noiseTagLength);
    ByteData.sublistView(out).setUint32(0, textLength + noiseTagLength);
    out[4] = type;
    out[5] = flags;
    out.setRange(6, 6 + body.length, body);
    _cipher.sealInPlace(out, 4, textLength);
    return out;
  }
}

/// Opens the frames one side receives. One decoder per direction per
/// session.
class FrameDecoder {
  FrameDecoder(this._cipher);

  final NoiseCipherState _cipher;

  /// The frame behind [body] (what [FrameReader.nextFrame] returned; it is
  /// decrypted where it lies). Throws [FrameException] for anything the
  /// peer's [FrameEncoder] could not have produced as its NEXT frame.
  Frame decode(Uint8List body) {
    if (body.length < frameMinBody || body.length > frameMaxBody) {
      throw FrameException('a body of ${body.length} bytes');
    }
    final Uint8List text;
    try {
      text = _cipher.openInPlace(body, 0, body.length);
    } on NoiseException catch (e) {
      throw FrameException(e.reason);
    }
    final type = text[0];
    final flags = text[1];
    if (flags & ~frameFlagDeflated != 0) {
      throw FrameException('unknown flags $flags');
    }
    final sent = Uint8List.sublistView(text, 2);
    if (flags & frameFlagDeflated == 0) return Frame(type, sent);
    return Frame(type, _inflate(sent));
  }

  static Uint8List _inflate(Uint8List deflated) {
    final sink = _CappedSink(frameMaxInflated);
    try {
      final input = ZLibDecoder().startChunkedConversion(sink);
      // In slices, so that the output is handed over — and counted — in
      // pieces and a bomb is stopped at the limit, not after it went off.
      const slice = 16 * 1024;
      for (var at = 0; at < deflated.length; at += slice) {
        final end =
            at + slice < deflated.length ? at + slice : deflated.length;
        input.addSlice(deflated, at, end, false);
      }
      input.close();
    } on FrameException {
      rethrow;
    } catch (_) {
      // FormatException from zlib; whatever else the filter may throw.
      throw const FrameException('a payload that does not inflate');
    }
    final inflated = sink.take();
    // dart:io's inflater does not complain when the stream simply stops
    // early: it hands over what it has. A zlib stream ends with the
    // Adler-32 of the inflated bytes (RFC 1950), so a stream that is not
    // whole — or has something after its end — is caught by comparing.
    final n = deflated.length;
    final stated = n < 8
        ? -1
        : (deflated[n - 4] << 24) |
            (deflated[n - 3] << 16) |
            (deflated[n - 2] << 8) |
            deflated[n - 1];
    if (!sink.closed || stated != _adler32(inflated)) {
      throw const FrameException('a payload that does not inflate');
    }
    return inflated;
  }

  static int _adler32(Uint8List data) {
    const modulus = 65521;
    var a = 1;
    var b = 0;
    var at = 0;
    while (at < data.length) {
      // 5552 bytes is the longest run before the sums can pass 32 bits.
      final end = at + 5552 < data.length ? at + 5552 : data.length;
      for (; at < end; at++) {
        a += data[at];
        b += a;
      }
      a %= modulus;
      b %= modulus;
    }
    return (b << 16) | a;
  }
}

class _CappedSink implements Sink<List<int>> {
  _CappedSink(this.limit);

  final int limit;
  final BytesBuilder _out = BytesBuilder(copy: true);
  bool closed = false;

  @override
  void add(List<int> chunk) {
    if (_out.length + chunk.length > limit) {
      throw const FrameException('a payload that inflates beyond the limit');
    }
    _out.add(chunk);
  }

  @override
  void close() => closed = true;

  Uint8List take() => _out.takeBytes();
}
