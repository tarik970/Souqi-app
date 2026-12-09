import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

/// THE SEAM BETWEEN THE SYNC ENGINE AND THE NETWORK (app 1.4.0).
///
/// The engine (lib/data/sync/) speaks [SyncMessage]s over a [SyncLink] and
/// knows nothing below it. A real link is a TCP socket on the shop's Wi-Fi
/// under a Noise handshake (noise.dart, frame.dart); the tests' link is a
/// pair of queues in memory ([MemoryLink]) — the same engine code runs over
/// both, which is what lets the multi-device simulator test the app and not
/// a model of it.
///
/// What a link promises: a message that arrives is exactly a message that
/// was sent, messages arrive in the order they were sent, and nothing
/// arrives twice. What it does NOT promise: that a message arrives at all.
/// A link can end at any moment, between any two messages; the engine's
/// cursors make every exchange safe to start again.
abstract class SyncLink {
  /// The peer's messages, in order. The stream closing — with or without
  /// an error — means the link has ended.
  Stream<SyncMessage> get messages;

  /// Sends [message]. Throws [SyncLinkClosed] once the link has ended.
  Future<void> send(SyncMessage message);

  /// Ends the link. Safe to call twice.
  Future<void> close();

  bool get isClosed;
}

/// The link has ended; nothing more can be sent.
class SyncLinkClosed implements Exception {
  const SyncLinkClosed([this.reason = '']);

  final String reason;

  @override
  String toString() => 'SyncLinkClosed($reason)';
}

/// The kinds of message. THE NUMBERS ARE THE WIRE FORMAT: never renumber
/// one, never reuse one.
abstract final class SyncMessageType {
  // ---- Pairing (only on a link opened with the QR's one-time secret) ----
  /// New device → Hub: who it is (JSON).
  static const int pairRequest = 1;

  /// Hub → new device: admitted (JSON: shop, device number, the Hub's
  /// static key…) or refused (JSON: reason).
  static const int pairAccept = 2;
  static const int pairRefuse = 3;

  /// New device → Hub: its static public key is stored; pairing is done.
  static const int pairDone = 4;

  // ---- Every session ----
  static const int hello = 10;
  static const int helloOk = 11;

  /// The peer will not talk (JSON: reason — see `SyncRefusal`).
  static const int refused = 12;
  static const int ping = 13;
  static const int pong = 14;
  static const int bye = 15;

  /// Client → Hub, on a session the Hub has greeted (app 1.4.3): "are you
  /// there?" (JSON: `id`). Unlike [ping] — the link's own keep-alive, which
  /// never reaches the engine — this one is answered by the Hub's session,
  /// so its answer says how long the Hub takes to answer and what its clock
  /// shows. The connection check asks it; nothing else does.
  static const int echo = 16;

  /// Hub → client: the answer (JSON: the same `id`, `time` = the Hub's
  /// clock in epoch ms).
  static const int echoBack = 17;

  // ---- Hub → client ----
  /// Client → Hub: "everything after hub sequence N".
  static const int pull = 20;

  /// Hub → client: a batch of rows and tombstones.
  static const int rows = 21;

  /// Hub → client: the Hub's log has grown.
  static const int notify = 22;

  // ---- The first copy of the shop ----
  static const int snapshotRequest = 30;
  static const int snapshotBegin = 31;

  /// Raw bytes of the snapshot file, not JSON.
  static const int snapshotChunk = 32;
  static const int snapshotEnd = 33;

  // ---- Client → Hub (app 1.4b and later; reserved) ----
  static const int push = 40;
  static const int pushAck = 41;

  // ---- Questions a client asks its Hub (app 1.4.2) ----
  /// Client → Hub: one question (JSON: `id`, `what`, and what it needs) —
  /// the secrets of the card codes it was handed, a number prefix, the
  /// right to correct a paper the Hub already has.
  static const int ask = 50;

  /// Hub → client: the answer to the question with that `id` (JSON: `ok`,
  /// and what was asked for or `why` not).
  static const int answer = 51;

  // ---- Checking everything against the main device (app 1.4.3) ----
  /// Client → Hub: one step of a RECONCILE (JSON: `op` and what it needs —
  /// see `reconcile.dart`): the two devices compare what they hold when the
  /// Hub's log is not the log the client's position refers to.
  static const int recon = 60;

  /// Hub → client: the answer to that step (JSON).
  static const int reconAnswer = 61;
}

/// One message of the protocol: a kind and its payload. The payload is
/// UTF-8 JSON for everything but [SyncMessageType.snapshotChunk].
class SyncMessage {
  const SyncMessage(this.type, this.payload);

  /// A message whose payload is the JSON form of [body].
  factory SyncMessage.json(int type, Map<String, Object?> body) =>
      SyncMessage(type, Uint8List.fromList(utf8.encode(jsonEncode(body))));

  /// A message without a payload.
  SyncMessage.empty(this.type) : payload = Uint8List(0);

  final int type;
  final Uint8List payload;

  /// The payload as a JSON object ({} when it is empty).
  Map<String, Object?> get json {
    if (payload.isEmpty) return const {};
    final decoded = jsonDecode(utf8.decode(payload));
    if (decoded is Map<String, Object?>) return decoded;
    throw const FormatException('a sync message must be a JSON object');
  }

  @override
  String toString() => 'SyncMessage($type, ${payload.length} bytes)';
}

/// A link inside one process: what [SyncLink.send] is given on one end
/// comes out of [SyncLink.messages] on the other. For tests and for the
/// simulator; [cut] ends both ends the way a dropped connection does.
class MemoryLink implements SyncLink {
  MemoryLink._();

  /// The two ends of one link.
  static (MemoryLink, MemoryLink) pair() {
    final a = MemoryLink._();
    final b = MemoryLink._();
    a._peer = b;
    b._peer = a;
    return (a, b);
  }

  late MemoryLink _peer;
  final StreamController<SyncMessage> _incoming =
      StreamController<SyncMessage>();
  bool _closed = false;

  /// How many messages this end has sent.
  int sent = 0;

  /// Called before each message is handed over; throwing [SyncLinkClosed]
  /// (after calling [cut]) is how a test drops the connection at an exact
  /// point of the exchange.
  void Function(SyncMessage message)? onSend;

  @override
  Stream<SyncMessage> get messages => _incoming.stream;

  @override
  bool get isClosed => _closed;

  @override
  Future<void> send(SyncMessage message) async {
    if (_closed) throw const SyncLinkClosed('closed');
    onSend?.call(message);
    if (_closed) throw const SyncLinkClosed('cut');
    sent++;
    // A copy: the two devices must not share one buffer.
    _peer._deliver(
      SyncMessage(message.type, Uint8List.fromList(message.payload)),
    );
    // Let the other side run, as a socket would.
    await Future<void>.delayed(Duration.zero);
  }

  void _deliver(SyncMessage message) {
    if (_closed) return;
    _incoming.add(message);
  }

  /// The connection drops: both ends see the link end.
  void cut() {
    _end();
    _peer._end();
  }

  void _end() {
    if (_closed) return;
    _closed = true;
    unawaited(_incoming.close());
  }

  @override
  Future<void> close() async => cut();
}
