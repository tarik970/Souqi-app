/// THE BYTES UNDER A LINK: what noise_link.dart reads from and writes to.
///
/// Two of them:
///
///  - [SocketPipe] — a TCP socket on the shop's network. It is handed a
///    socket that lan.dart opened or accepted; it opens nothing itself.
///  - [MemoryPipe] — both ends inside one process, for the tests and the
///    multi-device simulator, with the faults of a real network switched on
///    from a SEEDED random source ([PipeFaults]): the same seed breaks the
///    same byte every time, so a failing run can be run again.
///
/// A pipe is TCP-like: bytes, in order, cut anywhere into pieces; it may end
/// at any moment. It makes no promise about the pieces — framing and
/// authenticity are the link's business.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:io' show InternetAddress, Socket, SocketOption;
import 'dart:math';
import 'dart:typed_data';

abstract class BytePipe {
  /// What the other side wrote, in pieces of any size. One listener. The
  /// stream ending means the pipe has ended (errors are turned into the
  /// end: a broken connection is not a different thing from a closed one).
  Stream<Uint8List> get input;

  /// Queues [bytes] for the other side. On a pipe that has ended the bytes
  /// are dropped silently, as a write to a dead connection is.
  void add(Uint8List bytes);

  /// Completes when everything added so far has left this process (or the
  /// pipe has ended). May complete with an error when the write failed.
  Future<void> flush();

  /// Ends the pipe for both sides. Safe to call twice.
  Future<void> close();
}

/// A connected TCP socket as a [BytePipe].
class SocketPipe implements BytePipe {
  SocketPipe(this._socket) {
    try {
      // Small frames (a ping, an acknowledgement) must not wait for more.
      _socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {
      // Not worth failing a connection over.
    }
    // A write error surfaces here too; without a listener it would be an
    // uncaught error of the zone.
    unawaited(_socket.done.then<void>((_) {}, onError: (_) {}));
    _input = StreamController<Uint8List>(
      onListen: () {
        _subscription = _socket.listen(
          _input.add,
          onError: (Object _) => _finish(),
          onDone: _finish,
          cancelOnError: true,
        );
      },
      onPause: () => _subscription?.pause(),
      onResume: () => _subscription?.resume(),
      onCancel: () => _subscription?.cancel(),
    );
  }

  final Socket _socket;
  late final StreamController<Uint8List> _input;
  StreamSubscription<Uint8List>? _subscription;
  bool _closed = false;

  /// Who is at the other end.
  InternetAddress get remoteAddress => _socket.remoteAddress;
  int get remotePort => _socket.remotePort;

  @override
  Stream<Uint8List> get input => _input.stream;

  void _finish() {
    if (!_input.isClosed) unawaited(_input.close());
  }

  // A dart:io socket refuses `add` while a `flush` is running ("StreamSink
  // is bound to a stream"). A link writes whenever it has something — a
  // pong in the middle of a large send — so what is added during a flush
  // waits here and goes out as soon as that flush is done.
  final List<Uint8List> _waiting = [];
  Future<void>? _flushing;
  bool _flushRunning = false;

  @override
  void add(Uint8List bytes) {
    if (_closed) return;
    if (_flushRunning) {
      _waiting.add(bytes);
      return;
    }
    _write(bytes);
  }

  void _write(Uint8List bytes) {
    try {
      _socket.add(bytes);
    } catch (_) {
      // Already broken; the reader will see the end.
    }
  }

  @override
  Future<void> flush() {
    if (_closed) return Future<void>.value();
    final running = _flushing;
    if (running != null) return running;
    final started = _flushAll();
    // Not when it has already failed before its first wait.
    if (_flushRunning) _flushing = started;
    return started;
  }

  Future<void> _flushAll() async {
    _flushRunning = true;
    try {
      while (true) {
        await _socket.flush();
        if (_waiting.isEmpty || _closed) break;
        final waiting = List<Uint8List>.of(_waiting);
        _waiting.clear();
        waiting.forEach(_write);
      }
    } finally {
      _flushRunning = false;
      _flushing = null;
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    try {
      // What was written is given a moment to leave; a peer that stopped
      // reading must not hold the close up.
      await flush().timeout(const Duration(seconds: 2));
    } catch (_) {
      // Broken or stuck: destroyed all the same.
    }
    if (_closed) return;
    _closed = true;
    _socket.destroy();
    _finish();
  }
}

/// The faults of ONE direction of a [MemoryPipe]: what happens to the bytes
/// one end writes on their way to the other.
///
/// Every field can be changed while the pipe is in use. Positions are
/// counted on what was WRITTEN: byte offsets from the first byte this end
/// ever wrote ([MemoryPipe.bytesWritten] is the offset of the next one),
/// chunk numbers from 0 for the first call of [MemoryPipe.add]
/// ([MemoryPipe.chunksWritten] is the number of the next one).
class PipeFaults {
  PipeFaults({
    int seed = 0,
    this.split = false,
    this.maxDelay = Duration.zero,
    this.dropAfterBytes,
    this.cutAfterBytes,
    this.flipBitAtByte,
    this.duplicateChunk,
    this.swapChunk,
  }) : random = Random(seed);

  /// The one source of every random choice below.
  final Random random;

  /// Every written chunk arrives cut into pieces at random points (down to
  /// single bytes), the way TCP is free to deliver it.
  bool split;

  /// Every piece waits a random time up to this before it arrives. The
  /// order of the bytes is kept.
  Duration maxDelay;

  /// Bytes from this offset on vanish, and the pipe stays open: a Wi-Fi
  /// that went quiet without closing anything.
  int? dropAfterBytes;

  /// When the byte at this offset would be delivered, the connection ends
  /// for both sides instead — in the middle of a frame, if that is where
  /// the offset falls.
  int? cutAfterBytes;

  /// One random bit of the byte at this offset is flipped.
  int? flipBitAtByte;

  /// The chunk with this number arrives twice.
  int? duplicateChunk;

  /// The chunk with this number arrives AFTER the one written next. (If
  /// nothing is written next it arrives when the pipe is closed.)
  int? swapChunk;
}

class _Piece {
  _Piece(this.bytes, this.delay, {this.thenCut = false, this.thenEnd = false});

  final Uint8List bytes;
  final Duration delay;

  /// After these bytes the connection is cut for both sides.
  final bool thenCut;

  /// After these bytes the reader sees the end (the writer closed).
  final bool thenEnd;
}

/// One end of a pipe inside this process. See [PipeFaults] for what can
/// happen to the bytes on the way.
class MemoryPipe implements BytePipe {
  MemoryPipe._(this.faults);

  /// The two ends of one pipe. [aToB] are the faults of what the first end
  /// writes, [bToA] of what the second writes; without them the pipe is
  /// perfect.
  static (MemoryPipe, MemoryPipe) pair({PipeFaults? aToB, PipeFaults? bToA}) {
    final a = MemoryPipe._(aToB ?? PipeFaults());
    final b = MemoryPipe._(bToA ?? PipeFaults());
    a._peer = b;
    b._peer = a;
    return (a, b);
  }

  /// The faults of what THIS end writes.
  final PipeFaults faults;

  late MemoryPipe _peer;
  final StreamController<Uint8List> _input = StreamController<Uint8List>();
  final Queue<_Piece> _queue = Queue<_Piece>();
  final List<Completer<void>> _flushWaiters = [];
  Uint8List? _held;
  bool _pumping = false;
  bool _closed = false;

  /// Bytes this end has written so far (dropped and cut ones included).
  int bytesWritten = 0;

  /// Calls of [add] so far.
  int chunksWritten = 0;

  /// Bytes that have reached the other end's [input] (a duplicate counts
  /// twice).
  int bytesDelivered = 0;

  bool get isClosed => _closed;

  @override
  Stream<Uint8List> get input => _input.stream;

  @override
  void add(Uint8List bytes) {
    if (_closed) return;
    final number = chunksWritten++;
    final offset = bytesWritten;
    bytesWritten += bytes.length;
    if (bytes.isEmpty) return;

    // A copy: the two devices must not share one buffer, and a flipped bit
    // must not flip in the sender's own memory.
    var chunk = Uint8List.fromList(bytes);

    final flip = faults.flipBitAtByte;
    if (flip != null && flip >= offset && flip < offset + chunk.length) {
      chunk[flip - offset] ^= 1 << faults.random.nextInt(8);
    }

    final drop = faults.dropAfterBytes;
    if (drop != null && offset + chunk.length > drop) {
      final keep = drop - offset;
      if (keep <= 0) return;
      chunk = Uint8List.sublistView(chunk, 0, keep);
    }

    var cut = false;
    final cutAt = faults.cutAfterBytes;
    if (cutAt != null && offset + chunk.length > cutAt) {
      final keep = cutAt - offset < 0 ? 0 : cutAt - offset;
      chunk = Uint8List.sublistView(chunk, 0, keep);
      cut = true;
    }

    if (!cut && number == faults.swapChunk && _held == null) {
      _held = chunk;
      return;
    }
    _enqueue(chunk, thenCut: cut && _held == null);
    final held = _held;
    if (held != null) {
      _held = null;
      _enqueue(held, thenCut: cut);
    }
    if (!cut && number == faults.duplicateChunk) _enqueue(chunk);
    unawaited(_pump());
  }

  Duration _delay() {
    final max = faults.maxDelay.inMicroseconds;
    return max <= 0
        ? Duration.zero
        : Duration(microseconds: faults.random.nextInt(max + 1));
  }

  void _enqueue(Uint8List chunk, {bool thenCut = false}) {
    if (!faults.split || chunk.length < 2) {
      _queue.add(_Piece(chunk, _delay(), thenCut: thenCut));
      return;
    }
    // Up to four cut points, anywhere.
    final random = faults.random;
    final points = <int>{
      for (var i = random.nextInt(4) + 1; i > 0; i--)
        1 + random.nextInt(chunk.length - 1),
    }.toList()
      ..sort();
    var from = 0;
    for (final to in [...points, chunk.length]) {
      _queue.add(_Piece(
        Uint8List.sublistView(chunk, from, to),
        _delay(),
        thenCut: thenCut && to == chunk.length,
      ));
      from = to;
    }
  }

  /// Hands the queue over, piece by piece, each in its own turn of the
  /// event loop — the other side runs in between, as with a socket.
  Future<void> _pump() async {
    if (_pumping) return;
    _pumping = true;
    while (_queue.isNotEmpty) {
      final piece = _queue.removeFirst();
      await Future<void>.delayed(piece.delay);
      // Cut while this piece was on its way.
      if (_peer._input.isClosed) break;
      if (piece.bytes.isNotEmpty) {
        bytesDelivered += piece.bytes.length;
        _peer._input.add(piece.bytes);
      }
      if (piece.thenCut) {
        cut();
        break;
      }
      if (piece.thenEnd) {
        _peer._end();
        break;
      }
    }
    _queue.clear();
    _pumping = false;
    for (final waiter in _flushWaiters) {
      waiter.complete();
    }
    _flushWaiters.clear();
  }

  @override
  Future<void> flush() {
    if (!_pumping && _queue.isEmpty) return Future<void>.value();
    final waiter = Completer<void>();
    _flushWaiters.add(waiter);
    return waiter.future;
  }

  /// The connection drops NOW: both ends see the end, and what was on its
  /// way is lost.
  void cut() {
    _queue.clear();
    _peer._queue.clear();
    _held = null;
    _peer._held = null;
    _end();
    _peer._end();
  }

  void _end() {
    _closed = true;
    if (!_input.isClosed) unawaited(_input.close());
  }

  /// This end closes: it reads nothing more at once; the other end still
  /// receives what was already written, then sees the end.
  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final held = _held;
    _held = null;
    if (held != null) _enqueue(held);
    _queue.add(_Piece(Uint8List(0), Duration.zero, thenEnd: true));
    if (!_input.isClosed) unawaited(_input.close());
    unawaited(_pump());
    await flush();
  }
}
