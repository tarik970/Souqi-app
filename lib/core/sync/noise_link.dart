/// A [SyncLink] THAT IS REAL: Noise over a [BytePipe]
/// (docs/sync-design.md §3.2, §3.3).
///
/// ```
///  initiator (the client)                      responder (the Hub)
///  ── hello: "SQ" ‖ version ‖ kind ‖ key id ──────────────────────►   u16-framed,
///  ── Noise message 1 ────────────────────────────────────────────►   in the clear
///  ◄──────────────────────────────────────────── Noise message 2 ──   (frame.dart)
///  ── first frame (a ping) ───────────────────────────────────────►   encrypted from
///  ◄═══════════════════════ frames, both ways ════════════════════►   here on
/// ```
///
///  - `kind` 1 = PAIRING: `Noise_NNpsk0`, the psk made from the one-time
///    secret of the Hub's QR. `kind` 2 = SESSION: `Noise_KK` between the
///    two devices' static keys; `key id` (8 bytes, [syncKeyFingerprint] of
///    the caller's static public key) tells the Hub WHICH paired device is
///    calling, so that it can pick that device's key — KK needs it before
///    the first message can be read. The id proves nothing: the handshake
///    does.
///  - The hello is in the clear but not open to change: it is part of the
///    Noise prologue, together with the prologue the caller gives (the shop
///    id and the protocol version, §3.2). Change one byte of either and the
///    handshake fails.
///  - The initiator knows the Hub is the Hub when message 2 authenticates.
///    The responder knows the caller is the caller — and is THERE, not a
///    recording of an old message 1 — only when the first encrypted frame
///    arrives; so the initiator sends one at once, and [respond] / [accept]
///    complete on it. Both futures completing means both sides are proven.
///
/// WHAT ENDS A LINK: the pipe ending, [close], 60 s of silence, and ANY
/// frame or handshake message that is not exactly the peer's next one. In
/// every case the pipe is closed, [messages] ends, and NOTHING is said on
/// the wire about why — a stranger learns only that the door closed.
/// [NoiseLink.endedBy] / [NoiseLink.endDetail] keep the reason for this
/// device's own log.
///
/// KEEP-ALIVE lives here, not in the engine: a `ping` when nothing was sent
/// for 20 s, a `pong` in answer, the peer dropped after 60 s without a
/// valid frame. Message types [SyncMessageType.ping] and
/// [SyncMessageType.pong] therefore never reach [messages].
///
/// Cryptography and deflate run synchronously inside [send] and inside the
/// pipe's data event (a 256 KB message is a few milliseconds on a PC, more
/// on a phone). Everything under this file is free of futures, so moving it
/// to a helper isolate later changes this file only.
library;

import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show SimpleKeyPair;

import 'byte_pipe.dart';
import 'frame.dart';
import 'link.dart';
import 'noise.dart';

/// The version byte of the hello. A responder closes on any other.
const int noiseLinkVersion = 1;

/// The first 8 bytes of the SHA-256 of a static public key: the "key id" of
/// the hello, and the fingerprint of the Hub's key in the pairing QR.
Uint8List syncKeyFingerprint(List<int> publicKey) =>
    Uint8List.fromList(Uint8List.sublistView(noiseHash(publicKey), 0, 8));

enum NoiseLinkKind {
  /// `Noise_NNpsk0`: a new device and the Hub that shows the QR.
  pairing(1),

  /// `Noise_KK`: two devices that hold each other's static public key.
  session(2);

  const NoiseLinkKind(this.wire);

  /// The byte in the hello. Never renumber.
  final int wire;
}

/// What one side brings to the handshake.
class NoiseCredentials {
  /// Pairing. [secret] is the one-time secret of the QR (16 bytes; at least
  /// 16 are required). Both sides must give the same [prologue].
  NoiseCredentials.pairing({
    required List<int> secret,
    List<int> prologue = const <int>[],
  })  : kind = NoiseLinkKind.pairing,
        localStatic = null,
        remoteStatic = null,
        _psk = _pairingPsk(secret),
        prologue = Uint8List.fromList(prologue);

  /// A session between paired devices: this device's static key pair, the
  /// peer's static PUBLIC key as stored at pairing, and the prologue both
  /// sides must agree on (the shop id and the protocol version).
  NoiseCredentials.session({
    required NoiseKeyPair this.localStatic,
    required List<int> remoteStatic,
    List<int> prologue = const <int>[],
  })  : kind = NoiseLinkKind.session,
        remoteStatic = Uint8List.fromList(remoteStatic),
        _psk = null,
        prologue = Uint8List.fromList(prologue) {
    if (remoteStatic.length != noiseDhLength) {
      throw ArgumentError.value(
        remoteStatic.length,
        'remoteStatic',
        'a static public key is 32 bytes',
      );
    }
  }

  /// [NoiseCredentials.session] from the key pair the device key store
  /// (sync_keys.dart) hands out.
  static Future<NoiseCredentials> sessionFor({
    required SimpleKeyPair deviceKeyPair,
    required List<int> remoteStatic,
    List<int> prologue = const <int>[],
  }) async =>
      NoiseCredentials.session(
        localStatic: await NoiseKeyPair.fromSimpleKeyPair(deviceKeyPair),
        remoteStatic: remoteStatic,
        prologue: prologue,
      );

  final NoiseLinkKind kind;
  final NoiseKeyPair? localStatic;
  final Uint8List? remoteStatic;
  final Uint8List? _psk;
  final Uint8List prologue;

  /// Noise wants a 32-byte psk; the QR's secret is 16 bytes. The psk is
  /// SHA-256 of a fixed label and the secret.
  static Uint8List _pairingPsk(List<int> secret) {
    if (secret.length < 16) {
      throw ArgumentError.value(
        secret.length,
        'secret',
        'a pairing secret is at least 16 bytes',
      );
    }
    return noiseHash([..._pskLabel, ...secret]);
  }

  static final List<int> _pskLabel = 'souqi-sync pairing psk v1'.codeUnits;
}

/// What a responder reads before it decides whom it is talking to.
class NoiseHello {
  NoiseHello._(this.kind, this.keyId);

  final NoiseLinkKind kind;

  /// For a session: [syncKeyFingerprint] of the static key the caller says
  /// is its own (8 bytes). Empty for a pairing.
  final Uint8List keyId;
}

/// The handshake did not finish: wrong secret, wrong key, a stranger, a
/// timeout, a closed connection. [reason] is local; the peer was told
/// nothing.
class NoiseLinkException implements Exception {
  const NoiseLinkException(this.reason);

  final String reason;

  @override
  String toString() => 'NoiseLinkException($reason)';
}

/// Why a link ended.
enum NoiseLinkEnd {
  /// [NoiseLink.close] was called here.
  closedHere,

  /// The pipe ended: the peer closed, or the connection dropped.
  closedByPeer,

  /// Something arrived that the peer's link could not have sent next —
  /// damage, a replay, a wrong key — or the handshake timed out.
  failed,

  /// No valid frame for the whole silence period.
  silent,
}

enum _Stage { hello, resolving, message, transport }

class NoiseLink implements SyncLink {
  NoiseLink._(
    this._pipe, {
    required this._initiator,
    required this._pingEvery,
    required this._dropAfterSilence,
    required this._compress,
    required this._random,
  }) {
    _messages = StreamController<SyncMessage>(
      onPause: _pauseInput,
      onResume: _resumeInput,
      onCancel: _resumeInput,
    );
  }

  static const Duration defaultHandshakeTimeout = Duration(seconds: 10);
  static const Duration defaultPingEvery = Duration(seconds: 20);
  static const Duration defaultDropAfterSilence = Duration(seconds: 60);

  /// Opens a link as the calling side (the client) over a pipe that has
  /// just been connected. Completes when the responder has proven itself;
  /// fails with [NoiseLinkException] — and closes [pipe] — otherwise.
  ///
  /// [pingEvery] / [dropAfterSilence]: the keep-alive periods; null turns
  /// one off. [random] is for tests only (the ephemeral key).
  static Future<NoiseLink> initiate(
    BytePipe pipe,
    NoiseCredentials credentials, {
    Duration handshakeTimeout = defaultHandshakeTimeout,
    Duration? pingEvery = defaultPingEvery,
    Duration? dropAfterSilence = defaultDropAfterSilence,
    bool compress = true,
    Random? random,
  }) {
    final link = NoiseLink._(
      pipe,
      initiator: true,
      pingEvery: pingEvery,
      dropAfterSilence: dropAfterSilence,
      compress: compress,
      random: random,
    );
    return link._start(handshakeTimeout, credentials: credentials);
  }

  /// Opens a link as the answering side when it is known beforehand who
  /// may call: exactly a caller that fits [credentials]. Completes when the
  /// caller has proven itself with its first encrypted frame.
  static Future<NoiseLink> respond(
    BytePipe pipe,
    NoiseCredentials credentials, {
    Duration handshakeTimeout = defaultHandshakeTimeout,
    Duration? pingEvery = defaultPingEvery,
    Duration? dropAfterSilence = defaultDropAfterSilence,
    bool compress = true,
    Random? random,
  }) =>
      accept(
        pipe,
        (hello) => hello.kind == credentials.kind ? credentials : null,
        handshakeTimeout: handshakeTimeout,
        pingEvery: pingEvery,
        dropAfterSilence: dropAfterSilence,
        compress: compress,
        random: random,
      );

  /// The Hub's door: answers whoever connects. [credentialsFor] is asked
  /// with the caller's hello — a pairing (give the open QR's secret, or
  /// null when no pairing is open) or a session of the paired device with
  /// that key id (give its stored public key, or null when it is unknown or
  /// revoked). Null closes the connection without a word.
  static Future<NoiseLink> accept(
    BytePipe pipe,
    FutureOr<NoiseCredentials?> Function(NoiseHello hello) credentialsFor, {
    Duration handshakeTimeout = defaultHandshakeTimeout,
    Duration? pingEvery = defaultPingEvery,
    Duration? dropAfterSilence = defaultDropAfterSilence,
    bool compress = true,
    Random? random,
  }) {
    final link = NoiseLink._(
      pipe,
      initiator: false,
      pingEvery: pingEvery,
      dropAfterSilence: dropAfterSilence,
      compress: compress,
      random: random,
    );
    return link._start(handshakeTimeout, credentialsFor: credentialsFor);
  }

  final BytePipe _pipe;
  final bool _initiator;
  final Duration? _pingEvery;
  final Duration? _dropAfterSilence;
  final bool _compress;
  final Random? _random;

  late final StreamController<SyncMessage> _messages;
  final Completer<NoiseLink> _ready = Completer<NoiseLink>();
  final FrameReader _reader = FrameReader();
  StreamSubscription<Uint8List>? _subscription;
  FutureOr<NoiseCredentials?> Function(NoiseHello hello)? _credentialsFor;

  _Stage _stage = _Stage.hello;
  NoiseHandshakeState? _handshake;
  FrameEncoder? _encoder;
  FrameDecoder? _decoder;

  Timer? _handshakeTimer;
  Timer? _pingTimer;
  Timer? _silenceTimer;
  bool _inputPaused = false;
  bool _ended = false;
  Future<void>? _pipeClosed;

  NoiseLinkKind? _kind;
  Uint8List? _handshakeHash;
  Uint8List? _remoteStatic;

  /// Pairing or session.
  NoiseLinkKind get kind => _kind!;

  /// The Noise handshake hash: the same 32 bytes on both ends of THIS link
  /// and on no other link ever.
  Uint8List get handshakeHash => Uint8List.fromList(_handshakeHash!);

  /// The peer's static public key (a session), or null (a pairing).
  Uint8List? get remoteStatic =>
      _remoteStatic == null ? null : Uint8List.fromList(_remoteStatic!);

  /// Why the link ended; null while it is open.
  NoiseLinkEnd? endedBy;

  /// More about [endedBy], for this device's log only.
  String endDetail = '';

  @override
  Stream<SyncMessage> get messages => _messages.stream;

  @override
  bool get isClosed => _ended;

  // ---- The handshake ----

  Future<NoiseLink> _start(
    Duration timeout, {
    NoiseCredentials? credentials,
    FutureOr<NoiseCredentials?> Function(NoiseHello hello)? credentialsFor,
  }) {
    _credentialsFor = credentialsFor;
    _handshakeTimer = Timer(
      timeout,
      () => _end(NoiseLinkEnd.failed, 'the handshake timed out'),
    );
    _subscription = _pipe.input.listen(
      _onBytes,
      onError: (Object _) =>
          _end(NoiseLinkEnd.closedByPeer, 'the connection broke'),
      onDone: () => _end(NoiseLinkEnd.closedByPeer, 'the connection closed'),
    );
    if (credentials != null) {
      try {
        final hello = _helloOf(credentials);
        _prepare(credentials, hello);
        final first = _handshake!.writeMessage();
        _pipe.add(Uint8List.fromList([
          ...encodeHandshakeFrame(hello),
          ...encodeHandshakeFrame(first),
        ]));
        _flushQuietly();
        _stage = _Stage.message;
      } catch (e) {
        _end(NoiseLinkEnd.failed, 'could not start: $e');
      }
    }
    return _ready.future;
  }

  static Uint8List _helloOf(NoiseCredentials credentials) => Uint8List.fromList([
        0x53, 0x51, // "SQ"
        noiseLinkVersion,
        credentials.kind.wire,
        if (credentials.kind == NoiseLinkKind.session)
          ...syncKeyFingerprint(credentials.localStatic!.publicKey),
      ]);

  static NoiseHello _parseHello(Uint8List hello) {
    if (hello.length < 4 || hello[0] != 0x53 || hello[1] != 0x51) {
      throw const FrameException('not a Souqi link');
    }
    if (hello[2] != noiseLinkVersion) {
      throw FrameException('link version ${hello[2]}');
    }
    if (hello[3] == NoiseLinkKind.pairing.wire && hello.length == 4) {
      return NoiseHello._(NoiseLinkKind.pairing, Uint8List(0));
    }
    if (hello[3] == NoiseLinkKind.session.wire && hello.length == 12) {
      return NoiseHello._(
        NoiseLinkKind.session,
        Uint8List.fromList(Uint8List.sublistView(hello, 4)),
      );
    }
    throw const FrameException('a hello that is not one');
  }

  /// The Noise state of this side, bound to the hello as it went over the
  /// wire and to the caller's prologue.
  void _prepare(NoiseCredentials credentials, Uint8List hello) {
    _kind = credentials.kind;
    _handshake = NoiseHandshakeState(
      pattern: credentials.kind == NoiseLinkKind.pairing
          ? NoisePattern.nnPsk0
          : NoisePattern.kk,
      initiator: _initiator,
      prologue: [
        ...'souqi-sync-link'.codeUnits,
        hello.length,
        ...hello,
        ...credentials.prologue,
      ],
      staticKeys: credentials.localStatic,
      remoteStatic: credentials.remoteStatic,
      psk: credentials._psk,
      random: _random,
    );
  }

  void _onBytes(Uint8List chunk) {
    if (_ended) return;
    _reader.add(chunk);
    _drain();
  }

  /// Takes everything that is complete out of the reader. Every failure in
  /// here — whatever it is — ends the link the same quiet way.
  void _drain() {
    try {
      while (!_ended) {
        switch (_stage) {
          case _Stage.hello:
            final hello = _reader.nextHandshake();
            if (hello == null) return;
            _onHello(hello);
          case _Stage.resolving:
            // What arrives meanwhile waits in the reader.
            return;
          case _Stage.message:
            final message = _reader.nextHandshake();
            if (message == null) return;
            _onHandshakeMessage(message);
          case _Stage.transport:
            final body = _reader.nextFrame();
            if (body == null) return;
            _onFrame(_decoder!.decode(body));
        }
      }
    } on FrameException catch (e) {
      _end(NoiseLinkEnd.failed, e.reason);
    } on NoiseException catch (e) {
      _end(NoiseLinkEnd.failed, e.reason);
    } catch (e) {
      _end(NoiseLinkEnd.failed, 'unexpected: $e');
    }
  }

  void _onHello(Uint8List bytes) {
    final hello = _parseHello(bytes);
    _stage = _Stage.resolving;
    Future<NoiseCredentials?>.sync(() => _credentialsFor!(hello)).then(
      (credentials) {
        if (_ended) return;
        if (credentials == null) {
          _end(NoiseLinkEnd.failed, 'nobody to answer this caller');
          return;
        }
        try {
          if (credentials.kind != hello.kind) {
            throw const FrameException('credentials of the other kind');
          }
          if (hello.kind == NoiseLinkKind.session &&
              !_same(syncKeyFingerprint(credentials.remoteStatic!),
                  hello.keyId)) {
            throw const FrameException('credentials of another device');
          }
          _prepare(credentials, bytes);
        } catch (e) {
          _end(NoiseLinkEnd.failed, 'could not answer: $e');
          return;
        }
        _stage = _Stage.message;
        _drain();
      },
      onError: (Object e) {
        _end(NoiseLinkEnd.failed, 'could not look the caller up: $e');
      },
    );
  }

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  void _onHandshakeMessage(Uint8List message) {
    final handshake = _handshake!;
    handshake.readMessage(message);
    if (!_initiator) {
      _pipe.add(encodeHandshakeFrame(handshake.writeMessage()));
      _flushQuietly();
    }
    final session = handshake.session;
    _handshake = null;
    _encoder = FrameEncoder(session.send, compress: _compress);
    _decoder = FrameDecoder(session.receive);
    _handshakeHash = session.handshakeHash;
    _remoteStatic = session.remoteStatic;
    _stage = _Stage.transport;
    if (_initiator) {
      // The frame that proves this side to the responder.
      _write(SyncMessageType.ping, _noPayload);
      _flushQuietly();
      _becomeReady();
    }
  }

  void _becomeReady() {
    _handshakeTimer?.cancel();
    _handshakeTimer = null;
    _ready.complete(this);
    _restartPing();
    _restartSilence();
  }

  // ---- After the handshake ----

  static final Uint8List _noPayload = Uint8List(0);

  void _onFrame(Frame frame) {
    // The responder's proof that the caller is live (see the header).
    if (!_ready.isCompleted) _becomeReady();
    _restartSilence();
    switch (frame.type) {
      case SyncMessageType.ping:
        _write(SyncMessageType.pong, _noPayload);
        _flushQuietly();
      case SyncMessageType.pong:
        break;
      default:
        _messages.add(SyncMessage(frame.type, frame.payload));
    }
  }

  void _write(int type, Uint8List payload) {
    _pipe.add(_encoder!.encode(type, payload));
    _restartPing();
  }

  void _flushQuietly() {
    unawaited(_pipe.flush().then<void>(
      (_) {},
      onError: (Object _) =>
          _end(NoiseLinkEnd.closedByPeer, 'a write failed'),
    ));
  }

  /// Sends [message]. The future completes when it has left this process.
  ///
  /// Throws [ArgumentError] for a payload that does not fit one frame (more
  /// than [frameMaxInflated] bytes, or more than [frameMaxPayload] once
  /// deflated) — nothing is sent and the link stays usable. Throws
  /// [SyncLinkClosed] once the link has ended; a message whose [send] threw
  /// may or may not have arrived.
  @override
  Future<void> send(SyncMessage message) async {
    if (_ended) throw SyncLinkClosed(endDetail);
    _write(message.type, message.payload);
    try {
      await _pipe.flush();
    } catch (_) {
      _end(NoiseLinkEnd.closedByPeer, 'a write failed');
    }
    if (_ended) throw SyncLinkClosed(endDetail);
  }

  void _restartPing() {
    _pingTimer?.cancel();
    _pingTimer = null;
    final every = _pingEvery;
    if (every == null || _ended || !_ready.isCompleted) return;
    _pingTimer = Timer(every, () {
      if (_ended) return;
      try {
        _write(SyncMessageType.ping, _noPayload);
        _flushQuietly();
      } catch (e) {
        _end(NoiseLinkEnd.failed, 'unexpected: $e');
      }
    });
  }

  void _restartSilence() {
    _silenceTimer?.cancel();
    _silenceTimer = null;
    final after = _dropAfterSilence;
    if (after == null || _ended || _inputPaused || !_ready.isCompleted) return;
    _silenceTimer = Timer(
      after,
      () => _end(NoiseLinkEnd.silent, 'the peer went silent'),
    );
  }

  /// The reader of [messages] is not keeping up: stop reading the pipe, so
  /// that the sender is slowed down instead of this device's memory filling
  /// up. Its silence is then no fault of the peer's.
  void _pauseInput() {
    if (_inputPaused || _ended) return;
    _inputPaused = true;
    _subscription?.pause();
    _silenceTimer?.cancel();
    _silenceTimer = null;
  }

  void _resumeInput() {
    if (!_inputPaused) return;
    _inputPaused = false;
    if (_ended) return;
    _subscription?.resume();
    _restartSilence();
  }

  void _end(NoiseLinkEnd how, String detail) {
    if (_ended) return;
    _ended = true;
    endedBy = how;
    endDetail = detail;
    _handshakeTimer?.cancel();
    _pingTimer?.cancel();
    _silenceTimer?.cancel();
    _handshake = null;
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) {
      unawaited(subscription.cancel().then<void>((_) {}, onError: (_) {}));
    }
    _pipeClosed = _pipe.close().then<void>((_) {}, onError: (_) {});
    if (!_ready.isCompleted) {
      _ready.completeError(NoiseLinkException(detail));
    }
    unawaited(_messages.close());
  }

  /// Ends the link. Safe to call twice.
  @override
  Future<void> close() async {
    _end(NoiseLinkEnd.closedHere, 'closed here');
    await _pipeClosed;
  }
}
