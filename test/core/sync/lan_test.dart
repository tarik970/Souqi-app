import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/sync/byte_pipe.dart';
import 'package:souqi/core/sync/lan.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/core/sync/noise.dart';
import 'package:souqi/core/sync/noise_link.dart';

InternetAddress ip(String text) => InternetAddress(text);

/// Counts every attempt to open or bind a socket made inside [body], and
/// lets none through.
Future<({int connects, int binds})> countingSockets(
  Future<void> Function() body,
) async {
  var connects = 0;
  var binds = 0;
  await IOOverrides.runZoned(
    body,
    socketConnect: (host, port, {sourceAddress, sourcePort = 0, timeout}) {
      connects++;
      throw const SocketException('no sockets in this test');
    },
    socketStartConnect: (host, port, {sourceAddress, sourcePort = 0}) {
      connects++;
      throw const SocketException('no sockets in this test');
    },
    serverSocketBind: (address, port,
        {backlog = 0, v6Only = false, shared = false}) {
      binds++;
      throw const SocketException('no sockets in this test');
    },
  );
  return (connects: connects, binds: binds);
}

Future<List<InternetAddress>> loopbackOnly() async =>
    [InternetAddress.loopbackIPv4];

void main() {
  tearDown(() => LanSockets.allowLoopbackForTests = false);

  group('LanAddress.isPrivate', () {
    test('the private ranges', () {
      for (final address in [
        '10.0.0.0',
        '10.0.0.1',
        '10.255.255.255',
        '172.16.0.0',
        '172.16.0.1',
        '172.20.10.1', // an iPhone hotspot
        '172.31.255.255',
        '192.168.0.1',
        '192.168.43.1', // an Android hotspot
        '192.168.255.255',
        '169.254.0.1',
        '169.254.255.255',
      ]) {
        expect(LanAddress.isPrivate(ip(address)), isTrue, reason: address);
      }
    });

    test('just outside them', () {
      for (final address in [
        '9.255.255.255',
        '11.0.0.0',
        '11.1.2.3',
        '172.15.255.255',
        '172.15.0.1',
        '172.32.0.0',
        '172.32.0.1',
        '192.167.255.255',
        '192.169.0.1',
        '192.169.1.1',
        '169.253.255.255',
        '169.255.0.0',
      ]) {
        expect(LanAddress.isPrivate(ip(address)), isFalse, reason: address);
      }
    });

    test('everything else', () {
      for (final address in [
        '8.8.8.8',
        '1.1.1.1',
        '100.64.0.1', // carrier-grade NAT: the mobile network, not the shop
        '100.127.255.255',
        '0.0.0.0',
        '255.255.255.255',
        '224.0.0.251', // multicast
        '239.255.255.250',
        '198.18.0.1',
        '192.0.2.1',
        '127.0.0.1', // loopback: only under the test switch
        '127.255.255.255',
        '::1',
        '::',
        'fe80::1',
        'fd00::1', // IPv6 "private": not here
        '2001:4860:4860::8888',
        '::ffff:192.168.1.1', // IPv4-mapped IPv6
        '::ffff:10.0.0.1',
      ]) {
        expect(LanAddress.isPrivate(ip(address)), isFalse, reason: address);
      }
    });

    test('loopback only while the test switch is on', () {
      expect(LanAddress.isPrivate(ip('127.0.0.1')), isFalse);
      LanSockets.allowLoopbackForTests = true;
      expect(LanAddress.isPrivate(ip('127.0.0.1')), isTrue);
      expect(LanAddress.isPrivate(ip('127.1.2.3')), isTrue);
      // The switch opens loopback and nothing else.
      expect(LanAddress.isPrivate(ip('8.8.8.8')), isFalse);
      expect(LanAddress.isPrivate(ip('::1')), isFalse);
      expect(LanAddress.isPrivate(ip('0.0.0.0')), isFalse);
    });
  });

  group('LanAddress.parseIpv4', () {
    test('four numbers and three dots', () {
      expect(LanAddress.parseIpv4('192.168.1.20')!.address, '192.168.1.20');
      expect(LanAddress.parseIpv4('0.0.0.0')!.address, '0.0.0.0');
      expect(LanAddress.parseIpv4('255.255.255.255')!.rawAddress,
          [255, 255, 255, 255]);
      expect(LanAddress.parseIpv4('10.0.0.1')!.type, InternetAddressType.IPv4);
    });

    test('nothing else', () {
      for (final text in [
        '',
        'example.com',
        'localhost',
        'hub.local',
        '192.168.1',
        '192.168.1.1.1',
        '192.168.1.256',
        '192.168.1.-1',
        '192.168.1.1 ',
        ' 192.168.1.1',
        '192.168.1.1\n',
        '192.168.01.1', // octal to some resolvers
        '0300.0250.01.01',
        '0xC0.0xA8.1.1',
        '3232235777', // 192.168.1.1 as one number
        '192.168.1.1:48621',
        '192.168.1.1/24',
        '１９２.168.1.1', // full-width digits
        '١٩٢.168.1.1', // Arabic-Indic digits
        '::1',
        '::ffff:192.168.1.1',
        '[::1]',
        '1e1.1.1.1',
        '192.168..1',
        '....',
      ]) {
        expect(LanAddress.parseIpv4(text), isNull, reason: '"$text"');
      }
    });

    test('parsePrivate is both checks', () {
      expect(LanAddress.parsePrivate('192.168.1.20'), isNotNull);
      expect(LanAddress.parsePrivate('8.8.8.8'), isNull);
      expect(LanAddress.parsePrivate('example.com'), isNull);
      expect(LanAddress.parsePrivate('127.0.0.1'), isNull);
    });
  });

  group('LanSockets.connect refuses before any socket call', () {
    test('a public address, a host name, IPv6 — zero socket calls', () async {
      final calls = await countingSockets(() async {
        for (final target in [
          '8.8.8.8',
          'example.com',
          '::1',
          '127.0.0.1',
          'localhost',
          '100.64.0.1',
          '0.0.0.0',
          '192.168.1.1.evil.example',
          '::ffff:192.168.1.1',
          '',
        ]) {
          await expectLater(
            LanSockets.connect(target, defaultSyncPort),
            throwsA(isA<NotLanAddressException>()),
            reason: '"$target"',
          );
        }
      });
      expect(calls.connects, 0);
      expect(calls.binds, 0);
    });

    test('a private address does reach the socket call (the counter works)',
        () async {
      final calls = await countingSockets(() async {
        await expectLater(
          LanSockets.connect('192.168.1.50', defaultSyncPort),
          throwsA(isA<SocketException>()),
        );
      });
      expect(calls.connects, 1);
    });

    test('a source address that is not private — zero socket calls',
        () async {
      final calls = await countingSockets(() async {
        await expectLater(
          LanSockets.connect('192.168.1.50', defaultSyncPort,
              sourceAddress: ip('8.8.4.4')),
          throwsA(isA<NotLanAddressException>()),
        );
        await expectLater(
          LanSockets.connect('192.168.1.50', defaultSyncPort,
              sourceAddress: InternetAddress.anyIPv4),
          throwsA(isA<NotLanAddressException>()),
        );
        await expectLater(
          LanSockets.connect('192.168.1.50', defaultSyncPort,
              sourceAddress: ip('fe80::1')),
          throwsA(isA<NotLanAddressException>()),
        );
      });
      expect(calls.connects, 0);
    });

    test('a port that is not one — zero socket calls', () async {
      final calls = await countingSockets(() async {
        for (final port in [0, -1, 65536]) {
          await expectLater(LanSockets.connect('192.168.1.50', port),
              throwsArgumentError);
        }
      });
      expect(calls.connects, 0);
    });

    test('the exception names the address and nothing was resolved', () async {
      try {
        await LanSockets.connect('example.com', 80);
        fail('connected');
      } on NotLanAddressException catch (e) {
        expect(e.address, 'example.com');
        expect('$e', contains('example.com'));
      }
    });
  });

  group('LanSockets.privateAddresses', () {
    test('lists only private IPv4 addresses of this machine', () async {
      final addresses = await LanSockets.privateAddresses();
      for (final address in addresses) {
        expect(LanAddress.isPrivate(address), isTrue,
            reason: address.address);
        expect(address.address.startsWith('127.'), isFalse);
      }
    });

    test('with the test switch, loopback is listed too — last', () async {
      LanSockets.allowLoopbackForTests = true;
      final addresses = await LanSockets.privateAddresses();
      expect(addresses.map((a) => a.address), contains('127.0.0.1'));
      final firstLoopback =
          addresses.indexWhere((a) => a.rawAddress[0] == 127);
      expect(
        addresses.skip(firstLoopback).every((a) => a.rawAddress[0] == 127),
        isTrue,
      );
    });
  });

  group('LanServer', () {
    test('never binds an address that is not private', () async {
      final calls = await countingSockets(() async {
        final server = await LanServer.start(
          addresses: () async => [
            InternetAddress.anyIPv4,
            ip('8.8.8.8'),
            InternetAddress.loopbackIPv4, // the test switch is off
            InternetAddress.anyIPv6,
            ip('::1'),
          ],
        );
        expect(server.addresses, isEmpty);
        expect(server.port, defaultSyncPort);
        await server.close();
      });
      expect(calls.binds, 0);
    });

    test('binds each private address it is given, on one port', () async {
      final bound = <String>[];
      await IOOverrides.runZoned(
        () async {
          final server = await LanServer.start(
            addresses: () async => [ip('192.168.1.5'), ip('10.0.0.7')],
          );
          expect(server.failedAddresses, ['192.168.1.5', '10.0.0.7']);
          await server.close();
        },
        serverSocketBind: (address, port,
            {backlog = 0, v6Only = false, shared = false}) {
          bound.add('${(address as InternetAddress).address}:$port');
          throw const SocketException('not on this machine');
        },
      );
      // The wanted port, then "any free one", on the first address; no
      // wildcard anywhere.
      expect(bound, [
        '192.168.1.5:$defaultSyncPort',
        '192.168.1.5:0',
        '10.0.0.7:$defaultSyncPort',
        '10.0.0.7:0',
      ]);
    });

    test('a real round trip on loopback, under the test switch', () async {
      LanSockets.allowLoopbackForTests = true;
      final server = await LanServer.start(port: 0, addresses: loopbackOnly);
      expect(server.addresses.single.address, '127.0.0.1');
      expect(server.port, greaterThan(0));
      final accepted = server.connections.first;
      final client = await LanSockets.connect('127.0.0.1', server.port,
          sourceAddress: InternetAddress.loopbackIPv4);
      final serverSide = await accepted;
      expect(serverSide.remoteAddress.address, '127.0.0.1');
      expect(client.address.address, '127.0.0.1');

      client.add(utf8.encode('ping'));
      await client.flush();
      expect(utf8.decode(await serverSide.first), 'ping');
      client.destroy();
      serverSide.destroy();
      await server.close();
      expect(server.isClosed, isTrue);
    });

    test('a taken port: a free one is used, and said', () async {
      LanSockets.allowLoopbackForTests = true;
      final squatter =
          await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final server =
          await LanServer.start(port: squatter.port, addresses: loopbackOnly);
      expect(server.port, isNot(squatter.port));
      expect(server.port, greaterThan(0));
      expect(server.addresses, hasLength(1));
      final accepted = server.connections.first;
      final client = await LanSockets.connect('127.0.0.1', server.port);
      (await accepted).destroy();
      client.destroy();
      await server.close();
      await squatter.close();
    });

    test('refresh opens and closes listeners as the addresses change',
        () async {
      LanSockets.allowLoopbackForTests = true;
      var addresses = <InternetAddress>[];
      final server =
          await LanServer.start(port: 0, addresses: () async => addresses);
      expect(server.addresses, isEmpty);

      // The hotspot comes on.
      addresses = [InternetAddress.loopbackIPv4];
      await server.refresh();
      expect(server.addresses.single.address, '127.0.0.1');
      final port = server.port;
      final sockets = <Socket>[];
      final subscription = server.connections.listen(sockets.add);
      final client = await LanSockets.connect('127.0.0.1', port);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(sockets, hasLength(1));

      // Refreshing with nothing changed keeps the listener and the port.
      await server.refresh();
      expect(server.port, port);
      expect(server.addresses, hasLength(1));

      // The hotspot goes off: nobody listens there any more. The accepted
      // connection is not the server's to close.
      addresses = [];
      await server.refresh();
      expect(server.addresses, isEmpty);
      await expectLater(
        LanSockets.connect('127.0.0.1', port,
            timeout: const Duration(seconds: 2)),
        throwsA(isA<SocketException>()),
      );
      client.destroy();
      sockets.single.destroy();
      await subscription.cancel();
      await server.close();
    });

    test('a caller from outside the private ranges is destroyed at once',
        () async {
      LanSockets.allowLoopbackForTests = true;
      final server = await LanServer.start(port: 0, addresses: loopbackOnly);
      final sockets = <Socket>[];
      server.connections.listen(sockets.add);
      // From here on 127.0.0.1 stands in for "not a device of the shop".
      LanSockets.allowLoopbackForTests = false;
      final stranger =
          await Socket.connect(InternetAddress.loopbackIPv4, server.port);
      final ended = Completer<void>();
      stranger.listen((_) {},
          onDone: ended.complete, onError: (Object _) => ended.complete());
      await ended.future.timeout(const Duration(seconds: 5));
      expect(sockets, isEmpty);
      expect(server.rejected, 1);
      stranger.destroy();
      await server.close();
    });

    test('closing twice, and refreshing after the close, are nothing',
        () async {
      LanSockets.allowLoopbackForTests = true;
      final server = await LanServer.start(port: 0, addresses: loopbackOnly);
      await server.close();
      await server.close();
      await server.refresh();
      expect(server.addresses, isEmpty);
    });
  });

  group('a NoiseLink over real sockets', () {
    final hub = NoiseKeyPair.generate(Random(1));
    final phone = NoiseKeyPair.generate(Random(2));
    final prologue = utf8.encode('shop, protocol 1');

    test('a session over loopback: large messages both ways at once',
        () async {
      LanSockets.allowLoopbackForTests = true;
      final server = await LanServer.start(port: 0, addresses: loopbackOnly);
      final accepted = server.connections.first;
      final socket = await LanSockets.connect('127.0.0.1', server.port);
      final clientPipe = SocketPipe(socket);
      final serverPipe = SocketPipe(await accepted);
      expect(serverPipe.remoteAddress.address, '127.0.0.1');

      final client = NoiseLink.initiate(
        clientPipe,
        NoiseCredentials.session(
            localStatic: phone, remoteStatic: hub.publicKey, prologue: prologue),
        pingEvery: const Duration(milliseconds: 20),
      );
      final hubSide = NoiseLink.respond(
        serverPipe,
        NoiseCredentials.session(
            localStatic: hub, remoteStatic: phone.publicKey, prologue: prologue),
        pingEvery: const Duration(milliseconds: 20),
      );
      final phoneLink = await client;
      final hubLink = await hubSide;

      final atHub = <SyncMessage>[];
      final atPhone = <SyncMessage>[];
      var hubDone = false;
      hubLink.messages.listen(atHub.add, onDone: () => hubDone = true);
      phoneLink.messages.listen(atPhone.add);

      Uint8List chunk(int seed) {
        final random = Random(seed);
        return Uint8List.fromList(
            List.generate(256 * 1024, (_) => random.nextInt(256)));
      }

      // 2 MB each way, not awaited one by one: writes, pings and pongs all
      // meet on the two sockets.
      final up = [for (var i = 0; i < 8; i++) chunk(i)];
      final down = [for (var i = 0; i < 8; i++) chunk(100 + i)];
      await Future.wait([
        for (final c in up)
          phoneLink.send(SyncMessage(SyncMessageType.snapshotChunk, c)),
        for (final c in down)
          hubLink.send(SyncMessage(SyncMessageType.snapshotChunk, c)),
      ]);
      final watch = Stopwatch()..start();
      while ((atHub.length < 8 || atPhone.length < 8) &&
          watch.elapsed < const Duration(seconds: 20)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(atHub.length, 8);
      expect(atPhone.length, 8);
      for (var i = 0; i < 8; i++) {
        expect(atHub[i].payload, up[i]);
        expect(atPhone[i].payload, down[i]);
      }

      await phoneLink.send(SyncMessage.empty(SyncMessageType.bye));
      await phoneLink.close();
      while (!hubDone && watch.elapsed < const Duration(seconds: 25)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(hubDone, isTrue);
      expect(atHub.last.type, SyncMessageType.bye);
      expect(hubLink.isClosed, isTrue);
      await server.close();
    });

    test('a stranger who is not Noise is closed without an answer',
        () async {
      LanSockets.allowLoopbackForTests = true;
      final server = await LanServer.start(port: 0, addresses: loopbackOnly);
      final accepted = server.connections.first;
      final stranger = await LanSockets.connect('127.0.0.1', server.port);
      final answer = BytesBuilder();
      final ended = Completer<void>();
      stranger.listen(answer.add,
          onDone: ended.complete, onError: (Object _) => ended.complete());
      // The outcome is taken at once: the refusal comes while this test is
      // still busy writing.
      final hubSide = NoiseLink.respond(
        SocketPipe(await accepted),
        NoiseCredentials.session(
            localStatic: hub, remoteStatic: phone.publicKey, prologue: prologue),
        handshakeTimeout: const Duration(seconds: 2),
      ).then<Object>((link) => link, onError: (Object e) => e);
      stranger.add(utf8.encode('GET / HTTP/1.1\r\nHost: 192.168.1.1\r\n\r\n'));
      await stranger.flush();
      expect(await hubSide, isA<NoiseLinkException>());
      await ended.future.timeout(const Duration(seconds: 5));
      expect(answer.length, 0);
      stranger.destroy();
      await server.close();
    });
  });
}
