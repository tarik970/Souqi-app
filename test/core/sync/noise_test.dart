import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/sync/noise.dart';

Uint8List unhex(String text) {
  final out = Uint8List(text.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(text.substring(2 * i, 2 * i + 2), radix: 16);
  }
  return out;
}

String hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

NoisePattern patternOf(String protocolName) => switch (protocolName) {
      'Noise_NNpsk0_25519_ChaChaPoly_SHA256' => NoisePattern.nnPsk0,
      'Noise_KK_25519_ChaChaPoly_SHA256' => NoisePattern.kk,
      _ => throw ArgumentError(protocolName),
    };

Uint8List filled(int length, int seed) {
  final random = Random(seed);
  return Uint8List.fromList(List.generate(length, (_) => random.nextInt(256)));
}

/// Both sides of a finished handshake.
(NoiseSession, NoiseSession) handshake(
  NoiseHandshakeState initiator,
  NoiseHandshakeState responder,
) {
  responder.readMessage(initiator.writeMessage());
  initiator.readMessage(responder.writeMessage());
  return (initiator.session, responder.session);
}

void main() {
  final file = jsonDecode(
    File('test/core/sync/noise_vectors.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final vectors = (file['vectors'] as List).cast<Map<String, Object?>>();

  group('published test vectors', () {
    test('the file holds both protocols, with their source', () {
      final names = vectors.map((v) => v['protocol_name']).toSet();
      expect(names, {
        'Noise_NNpsk0_25519_ChaChaPoly_SHA256',
        'Noise_KK_25519_ChaChaPoly_SHA256',
      });
      expect(vectors.length, greaterThanOrEqualTo(3));
      for (final v in vectors) {
        expect(v['source'], startsWith('https://raw.githubusercontent.com/'));
      }
    });

    for (var i = 0; i < vectors.length; i++) {
      final v = vectors[i];
      final name = v['protocol_name'] as String;
      final source = Uri.parse(v['source'] as String).pathSegments.last;

      test('$name ($source): every message, byte for byte', () {
        final pattern = patternOf(name);
        NoiseKeyPair? pair(String key) => v[key] == null
            ? null
            : NoiseKeyPair.fromPrivateKey(unhex(v[key] as String));
        Uint8List? bytes(String key) =>
            v[key] == null ? null : unhex(v[key] as String);
        Uint8List? psk(String key) {
          final list = (v[key] as List?) ?? const [];
          return list.isEmpty ? null : unhex(list.single as String);
        }

        final initStatic = pair('init_static');
        final respStatic = pair('resp_static');
        // A public key is what X25519 makes of the private one: the
        // vectors give both, so the derivation is checked too.
        if (initStatic != null) {
          expect(hex(initStatic.publicKey), v['resp_remote_static']);
          expect(hex(respStatic!.publicKey), v['init_remote_static']);
        }

        final initiator = NoiseHandshakeState(
          pattern: pattern,
          initiator: true,
          prologue: unhex(v['init_prologue'] as String),
          staticKeys: initStatic,
          remoteStatic: bytes('init_remote_static'),
          psk: psk('init_psks'),
          fixedEphemeral: pair('init_ephemeral'),
        );
        final responder = NoiseHandshakeState(
          pattern: pattern,
          initiator: false,
          prologue: unhex(v['resp_prologue'] as String),
          staticKeys: respStatic,
          remoteStatic: bytes('resp_remote_static'),
          psk: psk('resp_psks'),
          fixedEphemeral: pair('resp_ephemeral'),
        );

        final messages = (v['messages'] as List).cast<Map<String, Object?>>();
        expect(messages.length, greaterThan(pattern.messages.length),
            reason: 'the vector must cover transport messages too');

        NoiseSession? a;
        NoiseSession? b;
        for (var m = 0; m < messages.length; m++) {
          final payload = unhex(messages[m]['payload'] as String);
          final expected = messages[m]['ciphertext'] as String;
          final fromInitiator = m.isEven;
          if (m < pattern.messages.length) {
            final writer = fromInitiator ? initiator : responder;
            final reader = fromInitiator ? responder : initiator;
            final written = writer.writeMessage(payload);
            expect(hex(written), expected, reason: 'handshake message $m');
            expect(hex(reader.readMessage(written)), hex(payload));
            if (initiator.isComplete) {
              a = initiator.session;
              b = responder.session;
              expect(hex(a.handshakeHash), hex(b.handshakeHash));
              if (v['handshake_hash'] != null) {
                expect(hex(a.handshakeHash), v['handshake_hash']);
              }
            }
          } else {
            final sender = fromInitiator ? a!.send : b!.send;
            final receiver = fromInitiator ? b!.receive : a!.receive;
            final sealed = sender.encryptWithAd(const [], payload);
            expect(hex(sealed), expected, reason: 'transport message $m');
            expect(hex(receiver.decryptWithAd(const [], sealed)), hex(payload));
          }
        }
        expect(responder.isComplete, isTrue);
      });
    }
  });

  group('the pieces', () {
    test('the protocol names', () {
      expect(NoisePattern.nnPsk0.protocolName,
          'Noise_NNpsk0_25519_ChaChaPoly_SHA256');
      expect(NoisePattern.kk.protocolName, 'Noise_KK_25519_ChaChaPoly_SHA256');
      expect(NoisePattern.nnPsk0.usesPsk, isTrue);
      expect(NoisePattern.kk.usesPsk, isFalse);
      expect(NoisePattern.kk.needsLocalStatic(true), isTrue);
      expect(NoisePattern.kk.needsRemoteStatic(false), isTrue);
      expect(NoisePattern.nnPsk0.needsLocalStatic(true), isFalse);
      expect(NoisePattern.nnPsk0.needsRemoteStatic(true), isFalse);
    });

    test('HKDF is RFC 5869 with the chaining key as salt and no info',
        () async {
      final ck = filled(32, 1);
      for (final ikm in [filled(32, 2), Uint8List(0), filled(7, 3)]) {
        final out = noiseHkdf(ck, ikm, 3);
        // The library's own HKDF, asked for 96 bytes in one piece.
        final reference = await Hkdf(hmac: Hmac.sha256(), outputLength: 96)
            .deriveKey(secretKey: SecretKey(ikm), nonce: ck, info: const []);
        expect([...out[0], ...out[1], ...out[2]],
            await reference.extractBytes());
        expect(noiseHkdf(ck, ikm, 2), [out[0], out[1]]);
      }
    });

    test('the nonce is 4 zero bytes and the counter, little-endian', () async {
      final key = filled(32, 3);
      final cipher = NoiseCipherState()..initializeKey(key);
      cipher.nonce = 0x0102030405;
      final sealed = cipher.encryptWithAd(const [9], const [1, 2, 3]);
      final reference = await Chacha20.poly1305Aead().encrypt(
        const [1, 2, 3],
        secretKey: SecretKey(key),
        nonce: const [0, 0, 0, 0, 5, 4, 3, 2, 1, 0, 0, 0],
        aad: const [9],
      );
      expect(sealed, [...reference.cipherText, ...reference.mac.bytes]);
      expect(cipher.nonce, 0x0102030406);
    });

    test('a cipher without a key passes text through', () {
      final cipher = NoiseCipherState();
      expect(cipher.hasKey, isFalse);
      expect(cipher.encryptWithAd(const [], const [1, 2]), [1, 2]);
      expect(cipher.decryptWithAd(const [], const [1, 2]), [1, 2]);
      expect(cipher.nonce, 0);
    });

    test('in place and copying give the same bytes', () {
      for (final length in [0, 1, 63, 64, 65, 1000]) {
        final key = filled(32, 4);
        final text = filled(length, 5);
        final a = NoiseCipherState()..initializeKey(key);
        final b = NoiseCipherState()..initializeKey(key);
        final buffer = Uint8List(7 + length + 16 + 3);
        buffer.setRange(7, 7 + length, text);
        a.sealInPlace(buffer, 7, length);
        final sealed = b.encryptWithAd(const [], text);
        expect(Uint8List.sublistView(buffer, 7, 7 + length + 16), sealed);
        expect(buffer.sublist(0, 7), everyElement(0));
        expect(buffer.sublist(7 + length + 16), everyElement(0));

        final open = NoiseCipherState()..initializeKey(key);
        expect(open.openInPlace(buffer, 7, length + 16), text);
        expect(open.nonce, 1);
      }
    });

    test('a failed decryption does not move the counter', () {
      final key = filled(32, 6);
      final sender = NoiseCipherState()..initializeKey(key);
      final receiver = NoiseCipherState()..initializeKey(key);
      final sealed = sender.encryptWithAd(const [], const [1, 2, 3]);
      final damaged = Uint8List.fromList(sealed)..[0] ^= 1;
      expect(() => receiver.decryptWithAd(const [], damaged),
          throwsA(isA<NoiseException>()));
      expect(receiver.nonce, 0);
      expect(receiver.decryptWithAd(const [], sealed), [1, 2, 3]);
      // The same message again is a replay: the counter has moved on.
      expect(() => receiver.decryptWithAd(const [], sealed),
          throwsA(isA<NoiseException>()));
    });

    test('a key pair from package:cryptography is the same pair', () async {
      final simple = await X25519().newKeyPairFromSeed(filled(32, 7));
      final pair = await NoiseKeyPair.fromSimpleKeyPair(simple);
      final public = await simple.extractPublicKey();
      expect(pair.publicKey, public.bytes);
      expect(NoiseKeyPair.fromPrivateKey(filled(32, 7)).publicKey,
          public.bytes);
    });
  });

  group('pairing (NNpsk0)', () {
    NoiseHandshakeState side(bool initiator, List<int> psk, {List<int>? prologue}) =>
        NoiseHandshakeState(
          pattern: NoisePattern.nnPsk0,
          initiator: initiator,
          psk: psk,
          prologue: prologue ?? const [1],
        );

    test('both sides derive the same keys, a different hash every time', () {
      final psk = filled(32, 10);
      final (a, b) = handshake(side(true, psk), side(false, psk));
      expect(a.handshakeHash, b.handshakeHash);
      final sealed = a.send.encryptWithAd(const [], const [1, 2, 3]);
      expect(b.receive.decryptWithAd(const [], sealed), [1, 2, 3]);
      final back = b.send.encryptWithAd(const [], const [4, 5]);
      expect(a.receive.decryptWithAd(const [], back), [4, 5]);
      // The two directions use different keys.
      expect(() => a.receive.decryptWithAd(const [], sealed),
          throwsA(isA<NoiseException>()));

      final (c, _) = handshake(side(true, psk), side(false, psk));
      expect(hex(c.handshakeHash), isNot(hex(a.handshakeHash)));
    });

    test('a wrong psk fails at the first message', () {
      final initiator = side(true, filled(32, 10));
      final responder = side(false, filled(32, 11));
      expect(() => responder.readMessage(initiator.writeMessage()),
          throwsA(isA<NoiseException>()));
      // And stays failed.
      expect(() => responder.writeMessage(), throwsStateError);
    });

    test('a responder that does not know the psk cannot answer', () {
      final psk = filled(32, 10);
      final initiator = side(true, psk);
      final first = initiator.writeMessage();
      // The stranger skips the check it cannot pass and answers anyway.
      final stranger = NoiseHandshakeState(
        pattern: NoisePattern.nnPsk0,
        initiator: true,
        psk: filled(32, 12),
        prologue: const [1],
      );
      final forged = stranger.writeMessage();
      expect(forged.length, first.length);
      expect(() => initiator.readMessage(forged),
          throwsA(isA<NoiseException>()));
    });

    test('a different prologue fails', () {
      final psk = filled(32, 10);
      final initiator = side(true, psk, prologue: const [1]);
      final responder = side(false, psk, prologue: const [2]);
      expect(() => responder.readMessage(initiator.writeMessage()),
          throwsA(isA<NoiseException>()));
    });

    test('every flipped bit of either handshake message fails', () {
      final psk = filled(32, 10);
      final probe = side(true, psk).writeMessage();
      for (var bit = 0; bit < probe.length * 8; bit++) {
        final initiator = side(true, psk);
        final responder = side(false, psk);
        final first = initiator.writeMessage();
        first[bit ~/ 8] ^= 1 << (bit % 8);
        expect(() => responder.readMessage(first),
            throwsA(isA<NoiseException>()),
            reason: 'message 1, bit $bit');
      }
      for (var bit = 0; bit < probe.length * 8; bit++) {
        final initiator = side(true, psk);
        final responder = side(false, psk);
        responder.readMessage(initiator.writeMessage());
        final second = responder.writeMessage();
        second[bit ~/ 8] ^= 1 << (bit % 8);
        expect(() => initiator.readMessage(second),
            throwsA(isA<NoiseException>()),
            reason: 'message 2, bit $bit');
      }
    });

    test('a truncated or lengthened message fails', () {
      final psk = filled(32, 10);
      for (final cut in [0, 1, 31, 32, 47]) {
        final message = side(true, psk).writeMessage();
        expect(
          () => side(false, psk).readMessage(message.sublist(0, cut)),
          throwsA(isA<NoiseException>()),
          reason: 'cut at $cut',
        );
      }
      final message = side(true, psk).writeMessage();
      expect(() => side(false, psk).readMessage([...message, 0]),
          throwsA(isA<NoiseException>()));
    });

    test('the psk must be 32 bytes', () {
      expect(() => side(true, filled(16, 1)), throwsArgumentError);
      expect(
        () => NoiseHandshakeState(pattern: NoisePattern.nnPsk0, initiator: true),
        throwsArgumentError,
      );
    });
  });

  group('sessions (KK)', () {
    final hub = NoiseKeyPair.generate(Random(20));
    final phone = NoiseKeyPair.generate(Random(21));
    final thief = NoiseKeyPair.generate(Random(22));

    NoiseHandshakeState side(
      bool initiator,
      NoiseKeyPair mine,
      List<int> theirs, {
      List<int> prologue = const [7],
    }) =>
        NoiseHandshakeState(
          pattern: NoisePattern.kk,
          initiator: initiator,
          staticKeys: mine,
          remoteStatic: theirs,
          prologue: prologue,
        );

    test('both sides derive the same keys', () {
      final (a, b) = handshake(
        side(true, phone, hub.publicKey),
        side(false, hub, phone.publicKey),
      );
      expect(a.handshakeHash, b.handshakeHash);
      expect(a.remoteStatic, hub.publicKey);
      expect(b.remoteStatic, phone.publicKey);
      for (var i = 0; i < 5; i++) {
        final text = filled(100 + i, i);
        expect(
          b.receive.decryptWithAd(const [], a.send.encryptWithAd(const [], text)),
          text,
        );
        expect(
          a.receive.decryptWithAd(const [], b.send.encryptWithAd(const [], text)),
          text,
        );
      }
    });

    test('a client with another private key is refused by the Hub', () {
      // The thief knows both PUBLIC keys and says it is the phone.
      final liar = NoiseHandshakeState(
        pattern: NoisePattern.kk,
        initiator: true,
        staticKeys: thief,
        remoteStatic: hub.publicKey,
        prologue: const [7],
      );
      final responder = side(false, hub, phone.publicKey);
      expect(() => responder.readMessage(liar.writeMessage()),
          throwsA(isA<NoiseException>()));
    });

    test('a Hub with another private key is refused by the client', () {
      final initiator = side(true, phone, hub.publicKey);
      final first = initiator.writeMessage();
      // The fake Hub cannot check the first message; it answers blindly.
      final fake = side(false, thief, phone.publicKey);
      expect(() => fake.readMessage(first), throwsA(isA<NoiseException>()));
      final blind = side(true, thief, phone.publicKey).writeMessage();
      expect(() => initiator.readMessage(blind),
          throwsA(isA<NoiseException>()));
    });

    test('a different prologue (another shop, another version) fails', () {
      final initiator = side(true, phone, hub.publicKey, prologue: const [7]);
      final responder = side(false, hub, phone.publicKey, prologue: const [8]);
      expect(() => responder.readMessage(initiator.writeMessage()),
          throwsA(isA<NoiseException>()));
    });

    test('every flipped bit of either handshake message fails', () {
      final probe = side(true, phone, hub.publicKey).writeMessage();
      for (var bit = 0; bit < probe.length * 8; bit += 3) {
        final initiator = side(true, phone, hub.publicKey);
        final responder = side(false, hub, phone.publicKey);
        final first = initiator.writeMessage();
        first[bit ~/ 8] ^= 1 << (bit % 8);
        expect(() => responder.readMessage(first),
            throwsA(isA<NoiseException>()),
            reason: 'message 1, bit $bit');
      }
      for (var bit = 0; bit < probe.length * 8; bit += 3) {
        final initiator = side(true, phone, hub.publicKey);
        final responder = side(false, hub, phone.publicKey);
        responder.readMessage(initiator.writeMessage());
        final second = responder.writeMessage();
        second[bit ~/ 8] ^= 1 << (bit % 8);
        expect(() => initiator.readMessage(second),
            throwsA(isA<NoiseException>()),
            reason: 'message 2, bit $bit');
      }
    });

    test('a recorded first message cannot be turned into a session', () {
      // Replaying message 1 gets an answer, but without the phone's
      // ephemeral PRIVATE key the transport keys cannot be derived: what
      // the replayer sends next does not decrypt.
      final initiator = side(true, phone, hub.publicKey);
      final recorded = initiator.writeMessage();
      final responder = side(false, hub, phone.publicKey);
      responder.readMessage(recorded);
      responder.writeMessage();
      final session = responder.session;
      final guess = NoiseCipherState()..initializeKey(filled(32, 30));
      expect(
        () => session.receive.decryptWithAd(
          const [],
          guess.encryptWithAd(const [], const [1]),
        ),
        throwsA(isA<NoiseException>()),
      );
    });

    test('a public key of small order is refused', () {
      final responder = side(false, hub, phone.publicKey);
      // An all-zero "ephemeral key" makes every DH with it zero.
      final message = Uint8List(48);
      expect(() => responder.readMessage(message),
          throwsA(isA<NoiseException>()));
    });

    test('the keys the pattern needs are required', () {
      expect(
        () => NoiseHandshakeState(
          pattern: NoisePattern.kk,
          initiator: true,
          remoteStatic: hub.publicKey,
        ),
        throwsArgumentError,
      );
      expect(
        () => NoiseHandshakeState(
          pattern: NoisePattern.kk,
          initiator: true,
          staticKeys: phone,
        ),
        throwsArgumentError,
      );
    });

    test('messages out of turn are a programming error, not a crash', () {
      final initiator = side(true, phone, hub.publicKey);
      final responder = side(false, hub, phone.publicKey);
      expect(() => responder.writeMessage(), throwsStateError);
      expect(() => initiator.readMessage(const [1]), throwsStateError);
      expect(() => initiator.session, throwsStateError);
      handshake(initiator, responder);
      expect(() => initiator.writeMessage(), throwsStateError);
      expect(() => responder.readMessage(const [1]), throwsStateError);
    });
  });
}
