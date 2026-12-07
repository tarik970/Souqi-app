import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/sync/byte_pipe.dart';
import 'package:souqi/core/sync/frame.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/core/sync/noise.dart';
import 'package:souqi/core/sync/noise_link.dart';
import 'package:souqi/core/sync/sync_keys.dart';

final NoiseKeyPair hub = NoiseKeyPair.generate(Random(1));
final NoiseKeyPair phone = NoiseKeyPair.generate(Random(2));
final NoiseKeyPair thief = NoiseKeyPair.generate(Random(3));
final List<int> shop = utf8.encode('shop 0123456789abcdef, protocol 1');

NoiseCredentials phoneSession({NoiseKeyPair? keys, List<int>? hubKey, List<int>? prologue}) =>
    NoiseCredentials.session(
      localStatic: keys ?? phone,
      remoteStatic: hubKey ?? hub.publicKey,
      prologue: prologue ?? shop,
    );

NoiseCredentials hubSession({NoiseKeyPair? keys, List<int>? phoneKey, List<int>? prologue}) =>
    NoiseCredentials.session(
      localStatic: keys ?? hub,
      remoteStatic: phoneKey ?? phone.publicKey,
      prologue: prologue ?? shop,
    );

Uint8List bytesOf(int length, int seed) {
  final random = Random(seed);
  final out = Uint8List(length);
  for (var i = 0; i < length; i++) {
    out[i] = random.nextInt(256);
  }
  return out;
}

/// The handshake time limit of tests that EXPECT a refusal (which comes at
/// once; were the limit to strike first on a busy machine, the outcome is
/// the same exception).
const Duration quick = Duration(milliseconds: 400);

/// The limit where the handshake must succeed: far from any stall of a
/// machine that is running other things.
const Duration patient = Duration(seconds: 10);

/// The link, or what the handshake threw.
Future<Object> outcome(Future<NoiseLink> link) =>
    link.then<Object>((l) => l, onError: (Object e) => e);

/// A session over [a] / [b] with the keep-alive off unless asked for.
Future<(NoiseLink, NoiseLink)> session(
  MemoryPipe a,
  MemoryPipe b, {
  Duration? pingEvery,
  Duration? dropAfterSilence,
}) async {
  final client = NoiseLink.initiate(a, phoneSession(),
      handshakeTimeout: patient,
      pingEvery: pingEvery,
      dropAfterSilence: dropAfterSilence);
  final server = NoiseLink.respond(b, hubSession(),
      handshakeTimeout: patient,
      pingEvery: pingEvery,
      dropAfterSilence: dropAfterSilence);
  return (await client, await server);
}

/// What one end's `messages` delivered.
class Inbox {
  Inbox(NoiseLink link) {
    link.messages.listen(messages.add, onDone: () => done = true);
  }

  final List<SyncMessage> messages = [];
  bool done = false;
}

Future<bool> until(bool Function() condition,
    [Duration limit = const Duration(seconds: 3)]) async {
  final watch = Stopwatch()..start();
  while (!condition()) {
    if (watch.elapsed > limit) return false;
    await Future<void>.delayed(const Duration(milliseconds: 4));
  }
  return true;
}

Future<void> pause(int milliseconds) =>
    Future<void>.delayed(Duration(milliseconds: milliseconds));

void expectSame(SyncMessage got, SyncMessage sent, [String? reason]) {
  expect(got.type, sent.type, reason: reason);
  expect(got.payload, sent.payload, reason: reason);
}

void expectPrefix(List<SyncMessage> got, List<SyncMessage> sent, String why) {
  expect(got.length, lessThanOrEqualTo(sent.length), reason: why);
  for (var i = 0; i < got.length; i++) {
    expectSame(got[i], sent[i], '$why, message $i');
  }
}

/// client ⇄ relay ⇄ hub, with everything that crosses recorded.
class Relay {
  Relay() {
    final (client, left) = MemoryPipe.pair();
    final (right, hub) = MemoryPipe.pair();
    clientEnd = client;
    hubEnd = hub;
    left.input.listen((chunk) {
      toHub.add(chunk);
      right.add(chunk);
    }, onDone: right.close);
    right.input.listen((chunk) {
      toClient.add(chunk);
      left.add(chunk);
    }, onDone: left.close);
  }

  late final MemoryPipe clientEnd;
  late final MemoryPipe hubEnd;
  final BytesBuilder toHub = BytesBuilder();
  final BytesBuilder toClient = BytesBuilder();
}

bool containsRun(List<int> haystack, List<int> needle) {
  outer:
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) continue outer;
    }
    return true;
  }
  return false;
}

// ---- The seeded exchange behind the fault tests ----

class Run {
  final List<SyncMessage> sentA = [];
  final List<SyncMessage> sentB = [];
  final List<SyncMessage> gotA = [];
  final List<SyncMessage> gotB = [];
  bool doneA = false;
  bool doneB = false;
  NoiseLink? linkA;
  NoiseLink? linkB;
  Object? errorA;
  Object? errorB;
  late MemoryPipe pipeA;
  late MemoryPipe pipeB;

  bool get complete =>
      linkA != null &&
      linkB != null &&
      gotB.length == sentA.length &&
      gotA.length == sentB.length;
}

List<SyncMessage> plan(Random random, int count) => [
      for (var i = 0; i < count; i++)
        SyncMessage(
          // Never ping / pong: those belong to the link.
          20 + random.nextInt(30),
          switch (random.nextInt(6)) {
            0 => Uint8List(0),
            1 => bytesOf(random.nextInt(40), random.nextInt(1 << 30)),
            2 => bytesOf(600 + random.nextInt(3000), random.nextInt(1 << 30)),
            3 => Uint8List.fromList(
                List.generate(600 + random.nextInt(20000), (j) => 97 + j % 5)),
            4 => bytesOf(random.nextInt(60000), random.nextInt(1 << 30)),
            _ => Uint8List.fromList(utf8.encode('{"n":${random.nextInt(99)}}')),
          },
        ),
    ];

/// One whole life of a link, the same for the same [seed]: a pairing (even
/// seeds) or a session (odd), a burst of messages each way, the end.
Future<Run> exchange(
  int seed, {
  PipeFaults? aToB,
  PipeFaults? bToA,
  bool keepAlive = false,
}) async {
  final random = Random(seed);
  final run = Run();
  final (a, b) = MemoryPipe.pair(aToB: aToB, bToA: bToA);
  run.pipeA = a;
  run.pipeB = b;
  final secret = bytesOf(16, seed);
  final pairing = seed.isEven;
  final ping = keepAlive ? const Duration(milliseconds: 25) : null;
  final silence = keepAlive ? const Duration(milliseconds: 150) : null;
  // A clean run must succeed however busy the machine is; a faulty run
  // may end early by any of its timers — every assertion on it holds
  // either way.
  final limit = keepAlive ? const Duration(milliseconds: 300) : patient;
  final futureA = outcome(NoiseLink.initiate(
    a,
    pairing
        ? NoiseCredentials.pairing(secret: secret, prologue: shop)
        : phoneSession(),
    handshakeTimeout: limit,
    pingEvery: ping,
    dropAfterSilence: silence,
    random: Random(2 * seed + 1),
  ));
  final futureB = outcome(NoiseLink.accept(
    b,
    (hello) => hello.kind == NoiseLinkKind.pairing
        ? NoiseCredentials.pairing(secret: secret, prologue: shop)
        : hubSession(),
    handshakeTimeout: limit,
    pingEvery: ping,
    dropAfterSilence: silence,
    random: Random(2 * seed + 2),
  ));
  final resultA = await futureA;
  final resultB = await futureB;
  if (resultA is NoiseLink) {
    run.linkA = resultA;
    resultA.messages.listen(run.gotA.add, onDone: () => run.doneA = true);
  } else {
    run.errorA = resultA;
    run.doneA = true;
  }
  if (resultB is NoiseLink) {
    run.linkB = resultB;
    resultB.messages.listen(run.gotB.add, onDone: () => run.doneB = true);
  } else {
    run.errorB = resultB;
    run.doneB = true;
  }

  final planA = plan(random, 1 + random.nextInt(6));
  final planB = plan(random, random.nextInt(4));
  Future<void> sendAll(
    NoiseLink? link,
    List<SyncMessage> messages,
    List<SyncMessage> sent,
  ) async {
    if (link == null) return;
    for (final message in messages) {
      sent.add(message);
      try {
        await link.send(message);
      } on SyncLinkClosed {
        return;
      }
    }
  }

  await Future.wait([
    sendAll(run.linkA, planA, run.sentA),
    sendAll(run.linkB, planB, run.sentB),
  ]);
  bool closed(NoiseLink? link) => link == null || link.isClosed;
  await until(() => run.complete || (closed(run.linkA) && closed(run.linkB)));
  // Whatever is still open is closed from the client's side (or the
  // Hub's, when the client never got a link).
  await (run.linkA ?? run.linkB)?.close();
  await until(() =>
      closed(run.linkA) && closed(run.linkB) && run.doneA && run.doneB);
  return run;
}

/// What must hold after ANY run, whatever the network did.
void expectCleanEnd(Run run, String why) {
  expectPrefix(run.gotB, run.sentA, '$why, client → hub');
  expectPrefix(run.gotA, run.sentB, '$why, hub → client');
  expect(run.linkA?.isClosed ?? true, isTrue, reason: '$why: A open');
  expect(run.linkB?.isClosed ?? true, isTrue, reason: '$why: B open');
  expect(run.doneA, isTrue, reason: '$why: A\'s messages never ended');
  expect(run.doneB, isTrue, reason: '$why: B\'s messages never ended');
  expect(run.pipeA.isClosed, isTrue, reason: '$why: A\'s pipe open');
  expect(run.pipeB.isClosed, isTrue, reason: '$why: B\'s pipe open');
  for (final error in [run.errorA, run.errorB]) {
    if (error != null) {
      expect(error, isA<NoiseLinkException>(), reason: why);
    }
  }
}

/// [runs] seeded runs with a fault placed by [faults] somewhere in the
/// traffic a clean run of the same seed produces. Returns how many runs
/// did NOT deliver everything.
Future<int> faultRuns(
  String kind,
  int runs,
  (PipeFaults?, PipeFaults?) Function(Random random, Run clean) faults,
) async {
  var bitten = 0;
  for (var seed = 1000; seed < 1000 + runs; seed++) {
    final why = '$kind, SEED $seed';
    final clean = await exchange(seed);
    expect(clean.complete, isTrue, reason: '$why: the clean run');
    final (aToB, bToA) = faults(Random(seed ^ 0x5EED), clean);
    final run = await exchange(seed, aToB: aToB, bToA: bToA, keepAlive: true);
    expectCleanEnd(run, why);
    if (!run.complete) bitten++;
  }
  return bitten;
}

void main() {
  group('a pairing link (NNpsk0)', () {
    test('a full exchange, both ways, in order', () async {
      final (a, b) = MemoryPipe.pair();
      final secret = bytesOf(16, 5);
      final client = NoiseLink.initiate(
          a, NoiseCredentials.pairing(secret: secret, prologue: shop),
          pingEvery: null, dropAfterSilence: null);
      final server = NoiseLink.respond(
          b, NoiseCredentials.pairing(secret: secret, prologue: shop),
          pingEvery: null, dropAfterSilence: null);
      final phoneLink = await client;
      final hubLink = await server;
      expect(phoneLink.kind, NoiseLinkKind.pairing);
      expect(hubLink.kind, NoiseLinkKind.pairing);
      expect(phoneLink.remoteStatic, isNull);
      expect(phoneLink.handshakeHash, hubLink.handshakeHash);
      expect(phoneLink.handshakeHash, hasLength(32));

      final atHub = Inbox(hubLink);
      final atPhone = Inbox(phoneLink);
      await phoneLink.send(SyncMessage.json(
          SyncMessageType.pairRequest, {'name': 'Counter 2', 'schema': 14}));
      await hubLink.send(SyncMessage.json(
          SyncMessageType.pairAccept, {'device_no': 2}));
      await phoneLink.send(SyncMessage.empty(SyncMessageType.pairDone));
      await until(() => atHub.messages.length == 2 && atPhone.messages.length == 1);
      expect(atHub.messages[0].type, SyncMessageType.pairRequest);
      expect(atHub.messages[0].json, {'name': 'Counter 2', 'schema': 14});
      expect(atHub.messages[1].type, SyncMessageType.pairDone);
      expect(atHub.messages[1].payload, isEmpty);
      expect(atPhone.messages[0].json, {'device_no': 2});

      await phoneLink.close();
      await until(() => atHub.done && atPhone.done);
      expect(atHub.done, isTrue);
      expect(atPhone.done, isTrue);
      expect(phoneLink.endedBy, NoiseLinkEnd.closedHere);
      expect(hubLink.endedBy, NoiseLinkEnd.closedByPeer);
    });

    test('a wrong secret: both sides fail, and the Hub says nothing',
        () async {
      final (a, b) = MemoryPipe.pair();
      final client = outcome(NoiseLink.initiate(
          a, NoiseCredentials.pairing(secret: bytesOf(16, 5)),
          handshakeTimeout: quick));
      final server = outcome(NoiseLink.respond(
          b, NoiseCredentials.pairing(secret: bytesOf(16, 6)),
          handshakeTimeout: quick));
      expect(await server, isA<NoiseLinkException>());
      expect(await client, isA<NoiseLinkException>());
      // Not one byte went back: no reason, no error code, no hint.
      expect(b.bytesWritten, 0);
      expect(a.isClosed, isTrue);
      expect(b.isClosed, isTrue);
    });

    test('a Hub that does not know the secret cannot fool the client',
        () async {
      // The stranger answers with a well-formed message 2 of its own.
      final (a, b) = MemoryPipe.pair();
      final client = outcome(NoiseLink.initiate(
          a, NoiseCredentials.pairing(secret: bytesOf(16, 5)),
          handshakeTimeout: quick));
      b.input.listen((_) {});
      final blind = NoiseHandshakeState(
        pattern: NoisePattern.nnPsk0,
        initiator: true,
        psk: bytesOf(32, 9),
      );
      b.add(encodeHandshakeFrame(blind.writeMessage()));
      expect(await client, isA<NoiseLinkException>());
      expect(a.isClosed, isTrue);
    });

    test('a different prologue (another shop) fails', () async {
      final (a, b) = MemoryPipe.pair();
      final secret = bytesOf(16, 5);
      final client = outcome(NoiseLink.initiate(
          a, NoiseCredentials.pairing(secret: secret, prologue: const [1]),
          handshakeTimeout: quick));
      final server = outcome(NoiseLink.respond(
          b, NoiseCredentials.pairing(secret: secret, prologue: const [2]),
          handshakeTimeout: quick));
      expect(await server, isA<NoiseLinkException>());
      expect(await client, isA<NoiseLinkException>());
    });

    test('a secret shorter than 16 bytes is not a secret', () {
      expect(() => NoiseCredentials.pairing(secret: bytesOf(15, 1)),
          throwsArgumentError);
    });
  });

  group('a session link (KK)', () {
    test('a full exchange, both ways, in order', () async {
      final (a, b) = MemoryPipe.pair();
      final (phoneLink, hubLink) = await session(a, b);
      expect(phoneLink.kind, NoiseLinkKind.session);
      expect(phoneLink.remoteStatic, hub.publicKey);
      expect(hubLink.remoteStatic, phone.publicKey);
      expect(phoneLink.handshakeHash, hubLink.handshakeHash);

      final atHub = Inbox(hubLink);
      final atPhone = Inbox(phoneLink);
      final toHub = [
        SyncMessage.json(SyncMessageType.hello, {'device': 2}),
        SyncMessage.json(SyncMessageType.pull, {'after': 41}),
      ];
      final toPhone = [
        SyncMessage.json(SyncMessageType.helloOk, {'epoch': 1}),
        for (var i = 0; i < 5; i++)
          SyncMessage(SyncMessageType.rows, bytesOf(2000 + i, i)),
        SyncMessage.empty(SyncMessageType.bye),
      ];
      // Without awaiting each one: order must hold all the same.
      final sends = [
        for (final m in toHub) phoneLink.send(m),
        for (final m in toPhone) hubLink.send(m),
      ];
      await Future.wait(sends);
      await until(() =>
          atHub.messages.length == toHub.length &&
          atPhone.messages.length == toPhone.length);
      expect(atHub.messages.length, toHub.length);
      expect(atPhone.messages.length, toPhone.length);
      for (var i = 0; i < toHub.length; i++) {
        expectSame(atHub.messages[i], toHub[i]);
      }
      for (var i = 0; i < toPhone.length; i++) {
        expectSame(atPhone.messages[i], toPhone[i]);
      }
      await hubLink.close();
      await until(() => atPhone.done);
      expect(phoneLink.isClosed, isTrue);
    });

    test('two sessions between the same devices share nothing', () async {
      final (a1, b1) = MemoryPipe.pair();
      final (a2, b2) = MemoryPipe.pair();
      final (first, _) = await session(a1, b1);
      final (second, _) = await session(a2, b2);
      expect(first.handshakeHash, isNot(second.handshakeHash));
    });

    test('the keys of the device key store open a session', () async {
      final phoneStore = MemorySyncKeyStore(random: Random(11));
      final hubStore = MemorySyncKeyStore(random: Random(12));
      final (a, b) = MemoryPipe.pair();
      final client = NoiseLink.initiate(
        a,
        await NoiseCredentials.sessionFor(
          deviceKeyPair: await phoneStore.deviceKeyPair(),
          remoteStatic: await hubStore.devicePublicKey(),
          prologue: shop,
        ),
        pingEvery: null,
        dropAfterSilence: null,
      );
      final phoneKey = await phoneStore.devicePublicKey();
      final hubKeys = await hubStore.deviceKeyPair();
      NoiseHello? seen;
      final server = NoiseLink.accept(
        b,
        (hello) async {
          seen = hello;
          // The Hub's lookup: which paired device has this key id?
          if (hello.kind != NoiseLinkKind.session) return null;
          if (!listEquals(hello.keyId, syncKeyFingerprint(phoneKey))) {
            return null;
          }
          return NoiseCredentials.sessionFor(
            deviceKeyPair: hubKeys,
            remoteStatic: phoneKey,
            prologue: shop,
          );
        },
        pingEvery: null,
        dropAfterSilence: null,
      );
      final phoneLink = await client;
      final hubLink = await server;
      expect(seen!.kind, NoiseLinkKind.session);
      expect(seen!.keyId, syncKeyFingerprint(phoneKey));
      expect(hubLink.remoteStatic, phoneKey);
      await phoneLink.close();
    });

    test('a device the Hub does not know: closed, nothing said', () async {
      final (a, b) = MemoryPipe.pair();
      final client = outcome(NoiseLink.initiate(
          a, phoneSession(keys: thief),
          handshakeTimeout: quick));
      final server =
          outcome(NoiseLink.accept(b, (hello) => null, handshakeTimeout: quick));
      expect(await server, isA<NoiseLinkException>());
      expect(await client, isA<NoiseLinkException>());
      expect(b.bytesWritten, 0);
    });

    test('a thief who says it is the phone, without the phone\'s key',
        () async {
      // Hand-made: the phone's key id in the hello, the thief's key in the
      // handshake.
      final (a, b) = MemoryPipe.pair();
      final hello = [0x53, 0x51, 1, 2, ...syncKeyFingerprint(phone.publicKey)];
      final liar = NoiseHandshakeState(
        pattern: NoisePattern.kk,
        initiator: true,
        prologue: [
          ...'souqi-sync-link'.codeUnits,
          hello.length,
          ...hello,
          ...shop,
        ],
        staticKeys: thief,
        remoteStatic: hub.publicKey,
      );
      final answers = <Uint8List>[];
      var closed = false;
      a.input.listen(answers.add, onDone: () => closed = true);
      a.add(encodeHandshakeFrame(hello));
      a.add(encodeHandshakeFrame(liar.writeMessage()));
      final server = await outcome(
          NoiseLink.accept(b, (hello) => hubSession(), handshakeTimeout: quick));
      expect(server, isA<NoiseLinkException>());
      await until(() => closed);
      expect(closed, isTrue);
      expect(answers, isEmpty);
    });

    test('the wire format, against a client built by hand', () async {
      // The same hand-made client with the RIGHT key is let in: this pins
      // the hello, the prologue and the framing independently of
      // NoiseLink.initiate.
      final (a, b) = MemoryPipe.pair();
      final hello = [0x53, 0x51, 1, 2, ...syncKeyFingerprint(phone.publicKey)];
      final client = NoiseHandshakeState(
        pattern: NoisePattern.kk,
        initiator: true,
        prologue: [
          ...'souqi-sync-link'.codeUnits,
          hello.length,
          ...hello,
          ...shop,
        ],
        staticKeys: phone,
        remoteStatic: hub.publicKey,
      );
      final reader = FrameReader();
      a.input.listen(reader.add);
      a.add(encodeHandshakeFrame(hello));
      a.add(encodeHandshakeFrame(client.writeMessage()));
      final server = NoiseLink.accept(b, (hello) => hubSession(),
          handshakeTimeout: patient, pingEvery: null, dropAfterSilence: null);
      Uint8List? second;
      await until(() => (second ??= reader.nextHandshake()) != null);
      expect(second, hasLength(48));
      client.readMessage(second!);
      final keys = client.session;
      final encoder = FrameEncoder(keys.send);
      final decoder = FrameDecoder(keys.receive);

      // The Hub waits for the first encrypted frame before it believes.
      var ready = false;
      unawaited(server.then((_) => ready = true));
      await pause(30);
      expect(ready, isFalse);
      a.add(encoder.encode(SyncMessageType.hello, Uint8List.fromList([7])));
      final hubLink = await server;
      final atHub = Inbox(hubLink);
      await until(() => atHub.messages.isNotEmpty);
      expect(atHub.messages.single.type, SyncMessageType.hello);
      expect(atHub.messages.single.payload, [7]);

      await hubLink.send(SyncMessage(SyncMessageType.helloOk, bytesOf(900, 1)));
      Uint8List? body;
      await until(() => (body ??= reader.nextFrame()) != null);
      final frame = decoder.decode(body!);
      expect(frame.type, SyncMessageType.helloOk);
      expect(frame.payload, bytesOf(900, 1));
      await hubLink.close();
    });

    test('a fake Hub (another private key) gets nowhere', () async {
      final (a, b) = MemoryPipe.pair();
      final client =
          outcome(NoiseLink.initiate(a, phoneSession(), handshakeTimeout: quick));
      final server = outcome(NoiseLink.respond(
          b, hubSession(keys: thief),
          handshakeTimeout: quick));
      expect(await server, isA<NoiseLinkException>());
      expect(await client, isA<NoiseLinkException>());
      expect(b.bytesWritten, 0);
    });

    test('the Hub holding another key for this device refuses', () async {
      final (a, b) = MemoryPipe.pair();
      final client =
          outcome(NoiseLink.initiate(a, phoneSession(), handshakeTimeout: quick));
      final server = outcome(NoiseLink.respond(
          b, hubSession(phoneKey: thief.publicKey),
          handshakeTimeout: quick));
      expect(await server, isA<NoiseLinkException>());
      expect(await client, isA<NoiseLinkException>());
      expect(b.bytesWritten, 0);
    });

    test('another shop or another protocol version (the prologue) fails',
        () async {
      final (a, b) = MemoryPipe.pair();
      final client = outcome(NoiseLink.initiate(
          a, phoneSession(prologue: utf8.encode('shop A, protocol 1')),
          handshakeTimeout: quick));
      final server = outcome(NoiseLink.respond(
          b, hubSession(prologue: utf8.encode('shop A, protocol 2')),
          handshakeTimeout: quick));
      expect(await server, isA<NoiseLinkException>());
      expect(await client, isA<NoiseLinkException>());
    });

    test('a pairing caller at a door that only takes sessions, and back',
        () async {
      final (a, b) = MemoryPipe.pair();
      final client = outcome(NoiseLink.initiate(
          a, NoiseCredentials.pairing(secret: bytesOf(16, 1)),
          handshakeTimeout: quick));
      final server =
          outcome(NoiseLink.respond(b, hubSession(), handshakeTimeout: quick));
      expect(await server, isA<NoiseLinkException>());
      expect(await client, isA<NoiseLinkException>());
      expect(b.bytesWritten, 0);
    });
  });

  group('what crosses the wire', () {
    test('the hello, two 48-byte handshake messages, then only ciphertext',
        () async {
      final relay = Relay();
      final (phoneLink, hubLink) =
          await session(relay.clientEnd, relay.hubEnd);
      final atHub = Inbox(hubLink);
      final marker = utf8.encode('SECRET-PRICE-LIST-4455667788');
      await phoneLink.send(SyncMessage(SyncMessageType.rows,
          Uint8List.fromList([...marker, ...marker])));
      await hubLink.send(SyncMessage(
          SyncMessageType.rows, Uint8List.fromList([...marker, 1, 2, 3])));
      await until(() => atHub.messages.isNotEmpty);
      await pause(20);

      final toHub = relay.toHub.toBytes();
      final toClient = relay.toClient.toBytes();
      expect(toHub.sublist(0, 6), [0, 12, 0x53, 0x51, 1, 2]);
      expect(toHub.sublist(6, 14), syncKeyFingerprint(phone.publicKey));
      expect(toHub.sublist(14, 16), [0, 48]);
      expect(toClient.sublist(0, 2), [0, 48]);
      // The first frame after the handshake: the client's proof, a ping —
      // 22 bytes, of which only the length is readable.
      expect(toHub.sublist(64, 68), [0, 0, 0, 18]);
      expect(containsRun(toHub, marker), isFalse);
      expect(containsRun(toClient, marker), isFalse);
      // Neither static public key is ever sent (KK): not even in the clear
      // parts.
      expect(containsRun(toHub, phone.publicKey), isFalse);
      expect(containsRun(toClient, hub.publicKey), isFalse);
      await phoneLink.close();
    });

    test('a pairing hello carries no key id', () async {
      final relay = Relay();
      final secret = bytesOf(16, 2);
      final client = NoiseLink.initiate(
          relay.clientEnd, NoiseCredentials.pairing(secret: secret),
          pingEvery: null, dropAfterSilence: null);
      final server = NoiseLink.respond(
          relay.hubEnd, NoiseCredentials.pairing(secret: secret),
          pingEvery: null, dropAfterSilence: null);
      final phoneLink = await client;
      await server;
      final toHub = relay.toHub.toBytes();
      expect(toHub.sublist(0, 6), [0, 4, 0x53, 0x51, 1, 1]);
      expect(toHub.sublist(6, 8), [0, 48]);
      expect(containsRun(toHub, secret), isFalse);
      await phoneLink.close();
    });

    test('a hello that is not one closes the door without an answer',
        () async {
      for (final hello in [
        [0x53, 0x51, 1, 3], // unknown kind
        [0x53, 0x51, 2, 1], // another link version
        [0x47, 0x45, 0x54, 0x20], // "GET "
        [0x53, 0x51, 1, 1, 0], // a pairing hello with a tail
        [0x53, 0x51, 1, 2, 1, 2, 3], // a session hello with a short key id
      ]) {
        final (a, b) = MemoryPipe.pair();
        var closed = false;
        final answers = <Uint8List>[];
        a.input.listen(answers.add, onDone: () => closed = true);
        final server = outcome(NoiseLink.accept(b, (hello) => hubSession(),
            handshakeTimeout: quick));
        a.add(encodeHandshakeFrame(hello));
        expect(await server, isA<NoiseLinkException>(), reason: '$hello');
        await until(() => closed);
        expect(closed, isTrue);
        expect(answers, isEmpty);
      }
    });
  });

  group('payloads', () {
    test('empty, one byte, large, and the largest', () async {
      final (a, b) = MemoryPipe.pair();
      final (phoneLink, hubLink) = await session(a, b);
      final atHub = Inbox(hubLink);
      final messages = [
        SyncMessage.empty(SyncMessageType.bye),
        SyncMessage(SyncMessageType.rows, Uint8List.fromList([0])),
        SyncMessage(SyncMessageType.snapshotChunk, bytesOf(256 * 1024, 1)),
        // Does not deflate: exactly one full frame.
        SyncMessage(SyncMessageType.snapshotChunk, bytesOf(frameMaxPayload, 2)),
        // Deflates: 4 MiB in a frame of a few KB.
        SyncMessage(SyncMessageType.snapshotChunk, Uint8List(frameMaxInflated)),
        SyncMessage(255, bytesOf(513, 3)),
        SyncMessage(0, bytesOf(512, 4)),
      ];
      for (final message in messages) {
        await phoneLink.send(message);
      }
      await until(() => atHub.messages.length == messages.length);
      expect(atHub.messages.length, messages.length);
      for (var i = 0; i < messages.length; i++) {
        expectSame(atHub.messages[i], messages[i], 'message $i');
      }
      await phoneLink.close();
    });

    test('what does not fit one frame is refused and the link lives on',
        () async {
      final (a, b) = MemoryPipe.pair();
      final (phoneLink, hubLink) = await session(a, b);
      final atHub = Inbox(hubLink);
      final written = a.bytesWritten;
      await expectLater(
        phoneLink.send(SyncMessage(
            SyncMessageType.snapshotChunk, bytesOf(frameMaxPayload + 1, 1))),
        throwsArgumentError,
      );
      await expectLater(
        phoneLink.send(SyncMessage(
            SyncMessageType.snapshotChunk, Uint8List(frameMaxInflated + 1))),
        throwsArgumentError,
      );
      await expectLater(
          phoneLink.send(SyncMessage(256, Uint8List(0))), throwsArgumentError);
      expect(a.bytesWritten, written, reason: 'nothing was sent');
      expect(phoneLink.isClosed, isFalse);
      await phoneLink.send(SyncMessage.json(SyncMessageType.pull, {'after': 1}));
      await until(() => atHub.messages.isNotEmpty);
      expect(atHub.messages.single.json, {'after': 1});
      await phoneLink.close();
    });

    test('compression: rows shrink on the wire and come back whole',
        () async {
      final (a, b) = MemoryPipe.pair();
      final (phoneLink, hubLink) = await session(a, b);
      final atHub = Inbox(hubLink);
      final rows = Uint8List.fromList(utf8.encode(jsonEncode([
        for (var i = 0; i < 2000; i++)
          {'t': 'products', 'id': i, 'name': 'سكر أبيض $i', 'price': 5250},
      ])));
      final before = a.bytesWritten;
      await phoneLink.send(SyncMessage(SyncMessageType.rows, rows));
      final onWire = a.bytesWritten - before;
      expect(onWire, lessThan(rows.length ~/ 4));
      await until(() => atHub.messages.isNotEmpty);
      expect(atHub.messages.single.payload, rows);

      // What cannot shrink is not made bigger than payload + 22.
      final noise = bytesOf(5000, 1);
      final mark = a.bytesWritten;
      await phoneLink.send(SyncMessage(SyncMessageType.snapshotChunk, noise));
      expect(a.bytesWritten - mark, 5000 + 22);
      await phoneLink.close();
    });

    test('compress: false on one side is read by the other', () async {
      final (a, b) = MemoryPipe.pair();
      final client = NoiseLink.initiate(a, phoneSession(),
          compress: false, pingEvery: null, dropAfterSilence: null);
      final server = NoiseLink.respond(b, hubSession(),
          pingEvery: null, dropAfterSilence: null);
      final phoneLink = await client;
      final hubLink = await server;
      final atHub = Inbox(hubLink);
      final atPhone = Inbox(phoneLink);
      final zeros = Uint8List(10000);
      final mark = a.bytesWritten;
      await phoneLink.send(SyncMessage(1, zeros));
      expect(a.bytesWritten - mark, 10000 + 22);
      await hubLink.send(SyncMessage(2, zeros));
      await until(() => atHub.messages.isNotEmpty && atPhone.messages.isNotEmpty);
      expect(atHub.messages.single.payload, zeros);
      expect(atPhone.messages.single.payload, zeros);
      await phoneLink.close();
    });
  });

  group('the end of a link', () {
    test('close: both ends, twice is fine, send then throws', () async {
      final (a, b) = MemoryPipe.pair();
      final (phoneLink, hubLink) = await session(a, b);
      final atHub = Inbox(hubLink);
      final atPhone = Inbox(phoneLink);
      await phoneLink.send(SyncMessage.empty(SyncMessageType.bye));
      await phoneLink.close();
      await phoneLink.close();
      await until(() => atHub.done && atPhone.done);
      // What was sent before the close still arrived.
      expect(atHub.messages.single.type, SyncMessageType.bye);
      expect(phoneLink.isClosed, isTrue);
      expect(hubLink.isClosed, isTrue);
      expect(a.isClosed, isTrue);
      expect(b.isClosed, isTrue);
      await expectLater(phoneLink.send(SyncMessage.empty(1)),
          throwsA(isA<SyncLinkClosed>()));
      await expectLater(hubLink.send(SyncMessage.empty(1)),
          throwsA(isA<SyncLinkClosed>()));
      await hubLink.close();
    });

    test('the connection dropping ends both', () async {
      final (a, b) = MemoryPipe.pair();
      final (phoneLink, hubLink) = await session(a, b);
      final atHub = Inbox(hubLink);
      final atPhone = Inbox(phoneLink);
      a.cut();
      await until(() => atHub.done && atPhone.done);
      expect(phoneLink.endedBy, NoiseLinkEnd.closedByPeer);
      expect(hubLink.endedBy, NoiseLinkEnd.closedByPeer);
    });

    test('garbage after the handshake: closed, no answer, no message',
        () async {
      final relay = Relay();
      final (phoneLink, hubLink) =
          await session(relay.clientEnd, relay.hubEnd);
      final atHub = Inbox(hubLink);
      final atPhone = Inbox(phoneLink);
      await pause(20);
      final before = relay.toClient.length;
      // Straight into the Hub's pipe, past the client's link: a valid
      // length and 30 bytes of noise.
      relay.clientEnd.add(Uint8List.fromList([0, 0, 0, 30, ...bytesOf(30, 1)]));
      await until(() => atHub.done && atPhone.done);
      expect(hubLink.endedBy, NoiseLinkEnd.failed);
      expect(atHub.messages, isEmpty);
      expect(relay.toClient.length, before, reason: 'the Hub said nothing');
      expect(phoneLink.endedBy, NoiseLinkEnd.closedByPeer);
    });

    test('an oversized length ends the link at once', () async {
      final (a, b) = MemoryPipe.pair();
      final (phoneLink, hubLink) = await session(a, b);
      final atHub = Inbox(hubLink);
      await pause(20);
      a.add(Uint8List.fromList([0x7F, 0xFF, 0xFF, 0xFF]));
      await until(() => atHub.done);
      expect(hubLink.endedBy, NoiseLinkEnd.failed);
      expect(phoneLink.isClosed, isTrue);
    });
  });

  group('the handshake has a time limit', () {
    const limit = Duration(milliseconds: 120);

    test('nobody answers the caller', () async {
      final (a, b) = MemoryPipe.pair();
      b.input.listen((_) {});
      final watch = Stopwatch()..start();
      final client = await outcome(
          NoiseLink.initiate(a, phoneSession(), handshakeTimeout: limit));
      expect(client, isA<NoiseLinkException>());
      expect(watch.elapsedMilliseconds, inInclusiveRange(100, 1500));
      expect(a.isClosed, isTrue);
    });

    test('a caller that connects and says nothing', () async {
      final (a, b) = MemoryPipe.pair();
      a.input.listen((_) {});
      final server = await outcome(
          NoiseLink.respond(b, hubSession(), handshakeTimeout: limit));
      expect(server, isA<NoiseLinkException>());
      expect(b.isClosed, isTrue);
      expect(b.bytesWritten, 0);
    });

    test('a caller that sends half a hello, or a hello and no more',
        () async {
      for (final bytes in [
        [0, 12, 0x53],
        [...encodeHandshakeFrame([0x53, 0x51, 1, 1])],
      ]) {
        final (a, b) = MemoryPipe.pair();
        a.input.listen((_) {});
        final server = outcome(NoiseLink.respond(
            b, NoiseCredentials.pairing(secret: bytesOf(16, 1)),
            handshakeTimeout: limit));
        a.add(Uint8List.fromList(bytes));
        expect(await server, isA<NoiseLinkException>());
        expect(b.isClosed, isTrue);
      }
    });

    test('a lookup of the caller that never comes back', () async {
      final (a, b) = MemoryPipe.pair();
      final client =
          outcome(NoiseLink.initiate(a, phoneSession(), handshakeTimeout: limit));
      final server = outcome(NoiseLink.accept(
          b, (hello) => Completer<NoiseCredentials?>().future,
          handshakeTimeout: limit));
      expect(await server, isA<NoiseLinkException>());
      expect(await client, isA<NoiseLinkException>());
    });

    test('a lookup that throws', () async {
      final (a, b) = MemoryPipe.pair();
      final client =
          outcome(NoiseLink.initiate(a, phoneSession(), handshakeTimeout: limit));
      final server = outcome(NoiseLink.accept(
          b, (hello) => throw StateError('database closed'),
          handshakeTimeout: limit));
      expect(await server, isA<NoiseLinkException>());
      expect(await client, isA<NoiseLinkException>());
      expect(b.bytesWritten, 0);
    });

    test('a recorded handshake replayed at the Hub is not a session',
        () async {
      // Record a real client's hello + message 1 …
      final relay = Relay();
      final (first, _) = await session(relay.clientEnd, relay.hubEnd);
      final recorded = relay.toHub.toBytes().sublist(0, 64);
      await first.close();
      // … and play it to the Hub again. The Hub answers message 2 (it
      // cannot know yet), but the replayer cannot produce the first frame:
      // the Hub never reports a link.
      final (a, b) = MemoryPipe.pair();
      a.input.listen((_) {});
      final server = outcome(
          NoiseLink.accept(b, (hello) => hubSession(), handshakeTimeout: limit));
      a.add(recorded);
      a.add(Uint8List.fromList([0, 0, 0, 18, ...bytesOf(18, 1)]));
      expect(await server, isA<NoiseLinkException>());
      expect(b.isClosed, isTrue);
    });
  });

  group('keep-alive', () {
    test('an idle link stays up on pings, and they never reach messages',
        () async {
      final (a, b) = MemoryPipe.pair();
      final (phoneLink, hubLink) = await session(a, b,
          pingEvery: const Duration(milliseconds: 50),
          dropAfterSilence: const Duration(milliseconds: 1000));
      final atHub = Inbox(hubLink);
      final atPhone = Inbox(phoneLink);
      final before = a.bytesWritten;
      // Two and a half silence periods without one message.
      await pause(2500);
      expect(phoneLink.isClosed, isFalse);
      expect(hubLink.isClosed, isFalse);
      expect(a.bytesWritten, greaterThan(before + 5 * 22));
      expect(atHub.messages, isEmpty);
      expect(atPhone.messages, isEmpty);
      // Still a working link.
      await phoneLink.send(SyncMessage.empty(SyncMessageType.pull));
      await until(() => atHub.messages.isNotEmpty);
      expect(atHub.messages.single.type, SyncMessageType.pull);
      await phoneLink.close();
    });

    test('a ping gets a pong', () async {
      final relay = Relay();
      final (phoneLink, hubLink) = await session(relay.clientEnd, relay.hubEnd);
      Inbox(hubLink);
      final atPhone = Inbox(phoneLink);
      await pause(30);
      final before = relay.toClient.length;
      // The engine may send one too; the peer's link answers it.
      await phoneLink.send(SyncMessage.empty(SyncMessageType.ping));
      await until(() => relay.toClient.length > before);
      expect(relay.toClient.length - before, 22);
      expect(atPhone.messages, isEmpty);
      await phoneLink.close();
    });

    test('a peer that goes silent is dropped, and the timers stop',
        () async {
      final (a, b) = MemoryPipe.pair();
      final (phoneLink, hubLink) = await session(a, b,
          pingEvery: const Duration(milliseconds: 30),
          dropAfterSilence: const Duration(milliseconds: 500));
      final atHub = Inbox(hubLink);
      final atPhone = Inbox(phoneLink);
      await pause(100);
      expect(hubLink.isClosed, isFalse);
      // The air goes dead in both directions; nothing is closed.
      a.faults.dropAfterBytes = a.bytesWritten;
      b.faults.dropAfterBytes = b.bytesWritten;
      final watch = Stopwatch()..start();
      await until(() => atHub.done && atPhone.done);
      expect(watch.elapsedMilliseconds, inInclusiveRange(400, 2900));
      expect([phoneLink.endedBy, hubLink.endedBy], contains(NoiseLinkEnd.silent));
      expect(phoneLink.isClosed, isTrue);
      expect(hubLink.isClosed, isTrue);
      // No timer is left writing pings.
      final wroteA = a.chunksWritten;
      final wroteB = b.chunksWritten;
      await pause(150);
      expect(a.chunksWritten, wroteA);
      expect(b.chunksWritten, wroteB);
    });

    test('silence in one direction only is noticed by the side that hears nothing',
        () async {
      final (a, b) = MemoryPipe.pair();
      final (phoneLink, hubLink) = await session(a, b,
          pingEvery: const Duration(milliseconds: 30),
          dropAfterSilence: const Duration(milliseconds: 600));
      final atHub = Inbox(hubLink);
      final atPhone = Inbox(phoneLink);
      a.faults.dropAfterBytes = a.bytesWritten;
      await until(() => atHub.done && atPhone.done);
      expect(hubLink.endedBy, NoiseLinkEnd.silent);
      expect(phoneLink.endedBy, NoiseLinkEnd.closedByPeer);
    });

    test('with the keep-alive off nothing is written while idle', () async {
      final (a, b) = MemoryPipe.pair();
      final (phoneLink, hubLink) = await session(a, b);
      await pause(30);
      final wroteA = a.chunksWritten;
      final wroteB = b.chunksWritten;
      await pause(200);
      expect(a.chunksWritten, wroteA);
      expect(b.chunksWritten, wroteB);
      expect(hubLink.isClosed, isFalse);
      await phoneLink.close();
    });

    test('a reader that pauses is not a silent peer', () async {
      final (a, b) = MemoryPipe.pair();
      final (phoneLink, hubLink) = await session(a, b,
          pingEvery: const Duration(milliseconds: 40),
          dropAfterSilence: const Duration(milliseconds: 500));
      final got = <SyncMessage>[];
      final subscription = hubLink.messages.listen(got.add);
      Inbox(phoneLink);
      subscription.pause();
      for (var i = 0; i < 3; i++) {
        await phoneLink.send(SyncMessage(SyncMessageType.rows, bytesOf(100, i)));
      }
      // Three silence periods without the Hub reading one byte.
      await pause(1500);
      expect(got, isEmpty);
      expect(hubLink.isClosed, isFalse);
      expect(phoneLink.isClosed, isFalse);
      subscription.resume();
      await until(() => got.length == 3);
      expect(got.length, 3);
      await pause(800);
      expect(hubLink.isClosed, isFalse, reason: 'it hears again after resume');
      await phoneLink.close();
    });
  });

  group('a faulty network (seeded)', () {
    test('split and delayed: everything arrives, whole and in order',
        () async {
      for (var seed = 1000; seed < 1040; seed++) {
        final run = await exchange(
          seed,
          aToB: PipeFaults(
            seed: seed,
            split: true,
            maxDelay: Duration(microseconds: seed.isEven ? 0 : 300),
          ),
          bToA: PipeFaults(seed: seed + 1, split: true),
        );
        expectCleanEnd(run, 'split, SEED $seed');
        expect(run.complete, isTrue, reason: 'split, SEED $seed');
        expect(run.errorA, isNull);
        expect(run.errorB, isNull);
      }
    });

    test('cut in the middle of a frame', () async {
      final bitten = await faultRuns('cut', 30, (random, clean) {
        final toHub = random.nextBool();
        final length =
            toHub ? clean.pipeA.bytesWritten : clean.pipeB.bytesWritten;
        final faults = PipeFaults(cutAfterBytes: random.nextInt(length));
        return toHub ? (faults, null) : (null, faults);
      });
      expect(bitten, greaterThan(15));
    });

    test('everything dropped after N bytes', () async {
      final bitten = await faultRuns('drop', 24, (random, clean) {
        final toHub = random.nextBool();
        final length =
            toHub ? clean.pipeA.bytesWritten : clean.pipeB.bytesWritten;
        final faults = PipeFaults(dropAfterBytes: random.nextInt(length));
        return toHub ? (faults, null) : (null, faults);
      });
      expect(bitten, greaterThan(8));
    });

    test('one flipped bit', () async {
      final bitten = await faultRuns('flip', 40, (random, clean) {
        final toHub = random.nextBool();
        final length =
            toHub ? clean.pipeA.bytesWritten : clean.pipeB.bytesWritten;
        final faults = PipeFaults(
          seed: random.nextInt(1 << 30),
          flipBitAtByte: random.nextInt(length),
          split: random.nextBool(),
        );
        return toHub ? (faults, null) : (null, faults);
      });
      expect(bitten, greaterThan(15));
    });

    test('a chunk delivered twice', () async {
      final bitten = await faultRuns('duplicate', 30, (random, clean) {
        final toHub = random.nextBool();
        final chunks =
            toHub ? clean.pipeA.chunksWritten : clean.pipeB.chunksWritten;
        final faults = PipeFaults(duplicateChunk: random.nextInt(chunks));
        return toHub ? (faults, null) : (null, faults);
      });
      expect(bitten, greaterThan(5));
    });

    test('two chunks swapped', () async {
      final bitten = await faultRuns('swap', 30, (random, clean) {
        final toHub = random.nextBool();
        final chunks =
            toHub ? clean.pipeA.chunksWritten : clean.pipeB.chunksWritten;
        final faults = PipeFaults(swapChunk: random.nextInt(chunks));
        return toHub ? (faults, null) : (null, faults);
      });
      expect(bitten, greaterThan(5));
    });

    test('garbage instead of a client, whatever its bytes', () async {
      for (var seed = 2000; seed < 2060; seed++) {
        final random = Random(seed);
        final (a, b) = MemoryPipe.pair(
            aToB: PipeFaults(seed: seed, split: random.nextBool()));
        var closed = false;
        final answers = <Uint8List>[];
        a.input.listen(answers.add, onDone: () => closed = true);
        final server = outcome(NoiseLink.accept(
          b,
          (hello) => hello.kind == NoiseLinkKind.pairing
              ? NoiseCredentials.pairing(secret: bytesOf(16, 1))
              : hubSession(),
          handshakeTimeout: const Duration(milliseconds: 120),
        ));
        final garbage = bytesOf(1 + random.nextInt(400), seed);
        // Often a well-formed start, so that more than the first check
        // is reached.
        switch (random.nextInt(4)) {
          case 0:
            garbage.setRange(0, min(6, garbage.length),
                [0, 4, 0x53, 0x51, 1, 1].take(garbage.length));
          case 1:
            garbage.setRange(0, min(6, garbage.length),
                [0, 12, 0x53, 0x51, 1, 2].take(garbage.length));
          case 2:
            garbage[0] = 0;
          default:
            break;
        }
        a.add(garbage);
        final result = await server;
        expect(result, isA<NoiseLinkException>(), reason: 'SEED $seed');
        await until(() => closed);
        expect(closed, isTrue, reason: 'SEED $seed');
        expect(b.isClosed, isTrue, reason: 'SEED $seed');
        // The only thing a stranger can ever get back is a handshake
        // message 2 (50 bytes) for a hello + message 1 that parsed — and
        // random bytes do not make a message 1 that authenticates.
        expect(answers, isEmpty, reason: 'SEED $seed');
      }
    });
  });
}

bool listEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
