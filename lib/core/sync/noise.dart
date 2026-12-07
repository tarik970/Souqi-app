/// THE NOISE PROTOCOL FRAMEWORK, revision 34 (noiseprotocol.org/noise.html),
/// for the two handshakes the sync uses (docs/sync-design.md §3.2):
///
///  - `Noise_NNpsk0_25519_ChaChaPoly_SHA256` — pairing. Nobody has a static
///    key yet; what authenticates both sides is the pre-shared key, the
///    one-time secret of the Hub's QR.
///  - `Noise_KK_25519_ChaChaPoly_SHA256` — every later session. Each side
///    knows the other's static public key from pairing and proves it holds
///    its own private key; fresh ephemeral keys give forward secrecy.
///
/// Written by the specification, section by section: [NoiseCipherState] (§5.1),
/// [NoiseSymmetricState] (§5.2), [NoiseHandshakeState] (§5.3, §9 for the psk). The
/// handshake is table-driven over the tokens `e, s, ee, es, se, ss, psk`, so
/// another pattern is another [NoisePattern] and no new code.
///
/// It is checked byte for byte against published test vectors
/// (test/core/sync/noise_vectors.json): handshake messages, the handshake
/// hash and transport messages in both directions.
///
/// Pure Dart and SYNCHRONOUS on purpose: no Flutter, no database, no socket,
/// no `await` (but for [NoiseKeyPair.fromSimpleKeyPair], which reads a key
/// out of `package:cryptography`'s own type). The same code runs in the app,
/// in the multi-device simulator and — being free of futures — can be moved
/// into a helper isolate as it is. The primitives are the pure-Dart ones of
/// `package:cryptography` (X25519, ChaCha20-Poly1305, SHA-256, HMAC).
///
/// What is NOT here, knowingly: `Rekey()` (a session is short and a counter
/// of 2^63 frames is never reached), pre-messages other than `s`, and the
/// 65535-byte limit of a Noise message for TRANSPORT messages — the sync's
/// frame is up to 1 MiB (frame.dart); handshake messages keep the limit.
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

/// DHLEN of 25519, HASHLEN of SHA-256, the key and the tag of ChaChaPoly.
const int noiseDhLength = 32;
const int noiseHashLength = 32;
const int noiseKeyLength = 32;
const int noiseTagLength = 16;

/// The longest Noise HANDSHAKE message (§3 of the specification).
const int noiseMaxMessageLength = 65535;

/// A handshake or a message that is not what it should be: a wrong key, a
/// wrong pre-shared key, a damaged or replayed message, a message out of
/// turn. The session must end; [reason] is for this device's own log and is
/// never sent to the peer.
class NoiseException implements Exception {
  const NoiseException(this.reason);

  final String reason;

  @override
  String toString() => 'NoiseException($reason)';
}

const DartSha256 _sha256 = DartSha256();
const DartHmac _hmac = DartHmac(_sha256);
const DartChacha20 _chachaPoly = DartChacha20.poly1305Aead();
const DartX25519 _x25519 = DartX25519();

final Uint8List _empty = Uint8List(0);

Uint8List _bytes(List<int> data) =>
    data is Uint8List ? data : Uint8List.fromList(data);

Uint8List _concat(List<int> a, List<int> b) {
  final out = Uint8List(a.length + b.length);
  out.setRange(0, a.length, a);
  out.setRange(a.length, out.length, b);
  return out;
}

/// HASH(data): SHA-256.
Uint8List noiseHash(List<int> data) =>
    Uint8List.fromList(_sha256.hashSync(data).bytes);

Uint8List _hmacSha256(List<int> key, List<int> data) => Uint8List.fromList(
      _hmac
          .calculateMacSync(
            data,
            secretKeyData: SecretKeyData(key),
            nonce: const <int>[],
          )
          .bytes,
    );

/// HKDF(chaining_key, input_key_material, num_outputs) of §4.3, over
/// HMAC-SHA256. [outputs] is 2 or 3.
List<Uint8List> noiseHkdf(
  List<int> chainingKey,
  List<int> inputKeyMaterial,
  int outputs,
) {
  assert(outputs == 2 || outputs == 3);
  final tempKey = _hmacSha256(chainingKey, inputKeyMaterial);
  final output1 = _hmacSha256(tempKey, const [0x01]);
  final output2 = _hmacSha256(tempKey, _concat(output1, const [0x02]));
  if (outputs == 2) return [output1, output2];
  final output3 = _hmacSha256(tempKey, _concat(output2, const [0x03]));
  return [output1, output2, output3];
}

/// An X25519 key pair as plain bytes.
class NoiseKeyPair {
  NoiseKeyPair._(this.privateKey, this.publicKey);

  /// The pair of a 32-byte private key (a "seed": it is clamped as X25519
  /// asks before use, here and in every implementation).
  factory NoiseKeyPair.fromPrivateKey(List<int> privateKey) {
    if (privateKey.length != noiseDhLength) {
      throw ArgumentError.value(
        privateKey.length,
        'privateKey',
        'an X25519 private key is 32 bytes',
      );
    }
    final private = Uint8List.fromList(privateKey);
    // The public key is X25519(private, 9): the same function as a shared
    // secret, with the curve's base point as the other side.
    final base = Uint8List(noiseDhLength)..[0] = 9;
    return NoiseKeyPair._(private, _x25519Raw(private, base));
  }

  /// A new random pair. [random] must be a secure one outside tests.
  factory NoiseKeyPair.generate([Random? random]) {
    final source = random ?? Random.secure();
    final private = Uint8List(noiseDhLength);
    for (var i = 0; i < private.length; i++) {
      private[i] = source.nextInt(256);
    }
    return NoiseKeyPair.fromPrivateKey(private);
  }

  /// The pair behind a key pair of `package:cryptography` (what the device
  /// key store hands out).
  static Future<NoiseKeyPair> fromSimpleKeyPair(SimpleKeyPair pair) async {
    final data = await pair.extract();
    if (data.type != KeyPairType.x25519) {
      throw ArgumentError.value(data.type, 'pair', 'not an X25519 key pair');
    }
    return NoiseKeyPair._(
      Uint8List.fromList(data.bytes),
      Uint8List.fromList(data.publicKey.bytes),
    );
  }

  final Uint8List privateKey;
  final Uint8List publicKey;
}

Uint8List _x25519Raw(Uint8List privateKey, Uint8List publicKey) {
  final secret = _x25519.sharedSecretSync(
    keyPairData: SimpleKeyPairData(
      privateKey,
      // Not read by the calculation; the type wants one.
      publicKey: SimplePublicKey(_empty, type: KeyPairType.x25519),
      type: KeyPairType.x25519,
    ),
    remotePublicKey: SimplePublicKey(publicKey, type: KeyPairType.x25519),
  );
  return Uint8List.fromList((secret as SecretKeyData).bytes);
}

/// DH(key_pair, public_key). An all-zero result — what a public key of small
/// order produces — is refused, as §4.1 permits: such a key would let a
/// stranger fix the "shared" secret.
Uint8List _dh(NoiseKeyPair pair, Uint8List publicKey) {
  if (publicKey.length != noiseDhLength) {
    throw const NoiseException('a public key of the wrong length');
  }
  final out = _x25519Raw(pair.privateKey, publicKey);
  var any = 0;
  for (final byte in out) {
    any |= byte;
  }
  if (any == 0) throw const NoiseException('a public key of small order');
  return out;
}

/// §5.1 — a key and a counter. Each use of the key takes the next counter
/// value as its nonce, so a message that is dropped, repeated or out of
/// order does not decrypt.
class NoiseCipherState {
  SecretKeyData? _key;
  int _n = 0;

  /// InitializeKey(key): [key] is 32 bytes, or null for "empty".
  void initializeKey(List<int>? key) {
    if (key != null && key.length != noiseKeyLength) {
      throw ArgumentError.value(key.length, 'key', 'a cipher key is 32 bytes');
    }
    _key = key == null ? null : SecretKeyData(Uint8List.fromList(key));
    _n = 0;
  }

  /// HasKey().
  bool get hasKey => _key != null;

  /// The nonce the next message will use.
  int get nonce => _n;

  /// SetNonce(nonce).
  set nonce(int value) {
    if (value < 0) throw ArgumentError.value(value, 'nonce');
    _n = value;
  }

  /// The 96-bit ChaChaPoly nonce of §12.3: 32 bits of zeros, then the
  /// counter as 64 bits little-endian.
  Uint8List _nonceBytes() {
    // 2^64-1 is reserved (§5.1); a Dart int ends at 2^63-1, which is never
    // reached either: refuse rather than wrap around and reuse a nonce.
    if (_n < 0 || _n == 0x7FFFFFFFFFFFFFFF) {
      throw const NoiseException('the nonce is used up');
    }
    final nonce = Uint8List(12);
    ByteData.sublistView(nonce).setUint64(4, _n, Endian.little);
    return nonce;
  }

  /// EncryptWithAd(ad, plaintext): ciphertext ‖ 16-byte tag — or the
  /// plaintext itself while there is no key.
  Uint8List encryptWithAd(List<int> ad, List<int> plaintext) {
    if (_key == null) return Uint8List.fromList(plaintext);
    final out = Uint8List(plaintext.length + noiseTagLength);
    out.setRange(0, plaintext.length, plaintext);
    sealInPlace(out, 0, plaintext.length, ad: ad);
    return out;
  }

  /// DecryptWithAd(ad, ciphertext). Throws [NoiseException] when the tag
  /// does not match; the counter then stays where it was (§5.1).
  Uint8List decryptWithAd(List<int> ad, List<int> ciphertext) {
    if (_key == null) return Uint8List.fromList(ciphertext);
    final work = Uint8List.fromList(ciphertext);
    return openInPlace(work, 0, work.length, ad: ad);
  }

  /// [encryptWithAd] without a copy: encrypts `buffer[offset, offset +
  /// length)` where it lies and writes the tag into the 16 bytes after it.
  /// A key is required.
  void sealInPlace(
    Uint8List buffer,
    int offset,
    int length, {
    List<int> ad = const <int>[],
  }) {
    final key = _key;
    if (key == null) throw StateError('no key');
    RangeError.checkValidRange(
      offset,
      offset + length + noiseTagLength,
      buffer.length,
    );
    final nonce = _nonceBytes();
    final text = Uint8List.sublistView(buffer, offset, offset + length);
    final box = _chachaPoly.encryptSync(
      text,
      secretKey: key,
      nonce: nonce,
      aad: ad,
      possibleBuffer: text,
    );
    final cipherText = box.cipherText;
    if (!identical(cipherText, text)) {
      // An empty text, or an implementation that did not use the buffer.
      buffer.setRange(offset, offset + length, cipherText);
    }
    buffer.setRange(
      offset + length,
      offset + length + noiseTagLength,
      box.mac.bytes,
    );
    _n++;
  }

  /// [decryptWithAd] without a copy: `buffer[offset, offset + length)` is
  /// ciphertext ‖ tag; the returned view of the same buffer is the
  /// plaintext. After a failure the buffer's content is undefined.
  Uint8List openInPlace(
    Uint8List buffer,
    int offset,
    int length, {
    List<int> ad = const <int>[],
  }) {
    final key = _key;
    if (key == null) throw StateError('no key');
    RangeError.checkValidRange(offset, offset + length, buffer.length);
    if (length < noiseTagLength) {
      throw const NoiseException('shorter than its tag');
    }
    final nonce = _nonceBytes();
    final textLength = length - noiseTagLength;
    final text = Uint8List.sublistView(buffer, offset, offset + textLength);
    final tag = Uint8List.fromList(
      Uint8List.sublistView(buffer, offset + textLength, offset + length),
    );
    final List<int> clear;
    try {
      clear = _chachaPoly.decryptSync(
        SecretBox(text, nonce: nonce, mac: Mac(tag)),
        secretKey: key,
        aad: ad,
        possibleBuffer: text,
      );
    } on SecretBoxAuthenticationError {
      throw const NoiseException('authentication failed');
    }
    if (!identical(clear, text)) {
      buffer.setRange(offset, offset + textLength, clear);
    }
    _n++;
    return text;
  }
}

/// §5.2 — the chaining key `ck` and the handshake hash `h`, with the
/// [NoiseCipherState] of the handshake.
class NoiseSymmetricState {
  /// InitializeSymmetric(protocol_name).
  NoiseSymmetricState(String protocolName) {
    final name = Uint8List.fromList(protocolName.codeUnits);
    if (name.length <= noiseHashLength) {
      _h = Uint8List(noiseHashLength)..setRange(0, name.length, name);
    } else {
      _h = noiseHash(name);
    }
    _ck = Uint8List.fromList(_h);
    cipher.initializeKey(null);
  }

  final NoiseCipherState cipher = NoiseCipherState();
  late Uint8List _ck;
  late Uint8List _h;

  /// GetHandshakeHash().
  Uint8List get handshakeHash => Uint8List.fromList(_h);

  /// MixKey(input_key_material).
  void mixKey(List<int> inputKeyMaterial) {
    final out = noiseHkdf(_ck, inputKeyMaterial, 2);
    _ck = out[0];
    cipher.initializeKey(out[1]);
  }

  /// MixHash(data).
  void mixHash(List<int> data) {
    _h = noiseHash(_concat(_h, data));
  }

  /// MixKeyAndHash(input_key_material) — how a pre-shared key enters.
  void mixKeyAndHash(List<int> inputKeyMaterial) {
    final out = noiseHkdf(_ck, inputKeyMaterial, 3);
    _ck = out[0];
    mixHash(out[1]);
    cipher.initializeKey(out[2]);
  }

  /// EncryptAndHash(plaintext).
  Uint8List encryptAndHash(List<int> plaintext) {
    final ciphertext = cipher.encryptWithAd(_h, plaintext);
    mixHash(ciphertext);
    return ciphertext;
  }

  /// DecryptAndHash(ciphertext).
  Uint8List decryptAndHash(List<int> ciphertext) {
    final plaintext = cipher.decryptWithAd(_h, ciphertext);
    mixHash(ciphertext);
    return plaintext;
  }

  /// Split(): the two transport ciphers — the first for what the INITIATOR
  /// sends, the second for what the responder sends.
  (NoiseCipherState, NoiseCipherState) split() {
    final out = noiseHkdf(_ck, _empty, 2);
    return (
      NoiseCipherState()..initializeKey(out[0]),
      NoiseCipherState()..initializeKey(out[1]),
    );
  }
}

/// The tokens of a message pattern (§7.1, and `psk` of §9).
enum NoiseToken { e, s, ee, es, se, ss, psk }

/// A handshake pattern: who knows which static key beforehand, and the
/// tokens of each message. THE TABLE: a pattern added later is one more
/// constant here.
class NoisePattern {
  const NoisePattern(
    this.name, {
    this.initiatorPreMessage = const [],
    this.responderPreMessage = const [],
    required this.messages,
  });

  /// "NNpsk0", "KK": the name as it stands in the protocol name.
  final String name;

  /// Public keys known before the handshake (only `s` is supported).
  final List<NoiseToken> initiatorPreMessage;
  final List<NoiseToken> responderPreMessage;

  /// The messages in order; the initiator writes the first, then they
  /// alternate.
  final List<List<NoiseToken>> messages;

  String get protocolName => 'Noise_${name}_25519_ChaChaPoly_SHA256';

  bool get usesPsk =>
      messages.any((message) => message.contains(NoiseToken.psk));

  bool _sends(bool initiator, NoiseToken token) {
    for (var i = initiator ? 0 : 1; i < messages.length; i += 2) {
      if (messages[i].contains(token)) return true;
    }
    return false;
  }

  /// Whether the side [initiator] must hold a static key pair.
  bool needsLocalStatic(bool initiator) =>
      (initiator ? initiatorPreMessage : responderPreMessage)
          .contains(NoiseToken.s) ||
      _sends(initiator, NoiseToken.s);

  /// Whether the side [initiator] must know the peer's static key before
  /// the first message.
  bool needsRemoteStatic(bool initiator) =>
      (initiator ? responderPreMessage : initiatorPreMessage)
          .contains(NoiseToken.s);

  /// ```
  /// NNpsk0:
  ///   -> psk, e
  ///   <- e, ee
  /// ```
  static const NoisePattern nnPsk0 = NoisePattern(
    'NNpsk0',
    messages: [
      [NoiseToken.psk, NoiseToken.e],
      [NoiseToken.e, NoiseToken.ee],
    ],
  );

  /// ```
  /// KK:
  ///   -> s
  ///   <- s
  ///   ...
  ///   -> e, es, ss
  ///   <- e, ee, se
  /// ```
  static const NoisePattern kk = NoisePattern(
    'KK',
    initiatorPreMessage: [NoiseToken.s],
    responderPreMessage: [NoiseToken.s],
    messages: [
      [NoiseToken.e, NoiseToken.es, NoiseToken.ss],
      [NoiseToken.e, NoiseToken.ee, NoiseToken.se],
    ],
  );
}

/// What a finished handshake leaves: the two transport ciphers, already the
/// right way round for this side.
class NoiseSession {
  NoiseSession._(
    this.send,
    this.receive,
    this.handshakeHash,
    this.remoteStatic,
  );

  /// Encrypts what this side sends.
  final NoiseCipherState send;

  /// Decrypts what the peer sends.
  final NoiseCipherState receive;

  /// The handshake hash `h`: the same 32 bytes on both sides, different for
  /// every session — a name for the session that nobody else can produce.
  final Uint8List handshakeHash;

  /// The peer's static public key, when the pattern has one.
  final Uint8List? remoteStatic;
}

/// §5.3 — one side of one handshake.
class NoiseHandshakeState {
  /// Initialize(handshake_pattern, initiator, prologue, s, e, rs, re).
  ///
  /// [staticKeys] and [remoteStatic] are required exactly when [pattern]
  /// uses them; [psk] (32 bytes) exactly when it has a `psk` token.
  ///
  /// [fixedEphemeral] is FOR TESTS ONLY — the published vectors fix the
  /// ephemeral keys. In the app the ephemeral key is made here, from a
  /// secure random source, and used for this one handshake.
  NoiseHandshakeState({
    required this.pattern,
    required this.initiator,
    List<int> prologue = const <int>[],
    NoiseKeyPair? staticKeys,
    List<int>? remoteStatic,
    List<int>? psk,
    this._fixedEphemeral,
    this._random,
  })  : _s = staticKeys,
        _rs = remoteStatic == null ? null : Uint8List.fromList(remoteStatic),
        _psk = psk == null ? null : Uint8List.fromList(psk),
        _symmetric = NoiseSymmetricState(pattern.protocolName) {
    if (pattern.needsLocalStatic(initiator) && _s == null) {
      throw ArgumentError('${pattern.name} needs this side\'s static keys');
    }
    if (pattern.needsRemoteStatic(initiator)) {
      if (_rs == null || _rs!.length != noiseDhLength) {
        throw ArgumentError('${pattern.name} needs the peer\'s static key');
      }
    }
    if (pattern.usesPsk) {
      if (_psk == null || _psk.length != noiseKeyLength) {
        throw ArgumentError('${pattern.name} needs a 32-byte psk');
      }
    }
    _symmetric.mixHash(prologue);
    // The pre-messages: the initiator's public keys first, then the
    // responder's (§5.3).
    for (final token in pattern.initiatorPreMessage) {
      _mixPreMessage(token, initiator ? _s!.publicKey : _rs!);
    }
    for (final token in pattern.responderPreMessage) {
      _mixPreMessage(token, initiator ? _rs! : _s!.publicKey);
    }
  }

  final NoisePattern pattern;
  final bool initiator;

  final NoiseKeyPair? _s;
  NoiseKeyPair? _e;
  Uint8List? _rs;
  Uint8List? _re;
  final Uint8List? _psk;
  final NoiseKeyPair? _fixedEphemeral;
  final Random? _random;
  final NoiseSymmetricState _symmetric;

  int _index = 0;
  bool _failed = false;
  NoiseSession? _session;

  void _mixPreMessage(NoiseToken token, Uint8List publicKey) {
    if (token != NoiseToken.s) {
      throw UnsupportedError('pre-message token ${token.name}');
    }
    _symmetric.mixHash(publicKey);
  }

  /// Every message has been written or read.
  bool get isComplete => _index >= pattern.messages.length;

  /// It is this side's turn to write.
  bool get isMyTurn => !isComplete && (_index.isEven == initiator);

  /// The handshake hash so far.
  Uint8List get handshakeHash => _symmetric.handshakeHash;

  /// The result, once [isComplete].
  NoiseSession get session {
    final session = _session;
    if (session == null) throw StateError('the handshake is not finished');
    return session;
  }

  void _check(bool writing) {
    if (_failed) throw StateError('the handshake has failed');
    if (isComplete) throw StateError('the handshake is finished');
    if (isMyTurn != writing) {
      throw StateError(writing ? 'not this side\'s turn' : 'this side writes');
    }
  }

  /// WriteMessage(payload): the next handshake message.
  Uint8List writeMessage([List<int> payload = const <int>[]]) {
    _check(true);
    final out = BytesBuilder(copy: false);
    for (final token in pattern.messages[_index]) {
      switch (token) {
        case NoiseToken.e:
          final e = _fixedEphemeral ?? NoiseKeyPair.generate(_random);
          _e = e;
          out.add(e.publicKey);
          _symmetric.mixHash(e.publicKey);
          // §9.2: with a psk the ephemeral key is also mixed into the key.
          if (pattern.usesPsk) _symmetric.mixKey(e.publicKey);
        case NoiseToken.s:
          out.add(_symmetric.encryptAndHash(_s!.publicKey));
        case NoiseToken.ee:
        case NoiseToken.es:
        case NoiseToken.se:
        case NoiseToken.ss:
          _mixDh(token);
        case NoiseToken.psk:
          _symmetric.mixKeyAndHash(_psk!);
      }
    }
    out.add(_symmetric.encryptAndHash(payload));
    final message = out.takeBytes();
    if (message.length > noiseMaxMessageLength) {
      _failed = true;
      throw ArgumentError('a handshake message is at most 65535 bytes');
    }
    _advance();
    return message;
  }

  /// ReadMessage(message): the peer's payload. Throws [NoiseException] for
  /// a message that is not the peer's next one; the handshake is then over.
  Uint8List readMessage(List<int> message) {
    _check(false);
    try {
      if (message.length > noiseMaxMessageLength) {
        throw const NoiseException('a handshake message too long');
      }
      final bytes = _bytes(message);
      var at = 0;
      Uint8List take(int length) {
        if (bytes.length - at < length) {
          throw const NoiseException('a handshake message cut short');
        }
        final part = Uint8List.sublistView(bytes, at, at + length);
        at += length;
        return part;
      }

      for (final token in pattern.messages[_index]) {
        switch (token) {
          case NoiseToken.e:
            final re = Uint8List.fromList(take(noiseDhLength));
            _re = re;
            _symmetric.mixHash(re);
            if (pattern.usesPsk) _symmetric.mixKey(re);
          case NoiseToken.s:
            final length = _symmetric.cipher.hasKey
                ? noiseDhLength + noiseTagLength
                : noiseDhLength;
            _rs = _symmetric.decryptAndHash(take(length));
          case NoiseToken.ee:
          case NoiseToken.es:
          case NoiseToken.se:
          case NoiseToken.ss:
            _mixDh(token);
          case NoiseToken.psk:
            _symmetric.mixKeyAndHash(_psk!);
        }
      }
      final payload = _symmetric.decryptAndHash(take(bytes.length - at));
      _advance();
      return payload;
    } on NoiseException {
      _failed = true;
      rethrow;
    }
  }

  /// The DH of one token: "es" is the INITIATOR's ephemeral with the
  /// RESPONDER's static whoever computes it, and so on (§7.1).
  void _mixDh(NoiseToken token) {
    final NoiseKeyPair? mine;
    final Uint8List? theirs;
    switch (token) {
      case NoiseToken.ee:
        mine = _e;
        theirs = _re;
      case NoiseToken.es:
        mine = initiator ? _e : _s;
        theirs = initiator ? _rs : _re;
      case NoiseToken.se:
        mine = initiator ? _s : _e;
        theirs = initiator ? _re : _rs;
      case NoiseToken.ss:
        mine = _s;
        theirs = _rs;
      case NoiseToken.e:
      case NoiseToken.s:
      case NoiseToken.psk:
        throw StateError('not a DH token');
    }
    if (mine == null || theirs == null) {
      throw StateError('${pattern.name}: a key of ${token.name} is missing');
    }
    _symmetric.mixKey(_dh(mine, theirs));
  }

  void _advance() {
    _index++;
    if (!isComplete) return;
    final (first, second) = _symmetric.split();
    _session = NoiseSession._(
      initiator ? first : second,
      initiator ? second : first,
      _symmetric.handshakeHash,
      _rs == null ? null : Uint8List.fromList(_rs!),
    );
  }
}
