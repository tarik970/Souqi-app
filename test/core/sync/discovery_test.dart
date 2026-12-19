import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/sync/discovery.dart';
import 'package:souqi/core/sync/sync_platform.dart';

import '../../fake_time.dart';
import 'fake_sync_platform.dart';

/// The shop's Wi-Fi as the probe sees it: which "ip:port" accept a
/// connection, and a record of everything that was asked.
class FakeLan {
  final answering = <String>{};
  final asked = <({String ip, int port, Duration timeout})>[];

  /// How long a connection attempt takes, answered or not.
  Duration takes = const Duration(milliseconds: 2);

  /// …and at these addresses ("ip"): a host that is slow to answer, or one
  /// that is not there and is waited for.
  final slow = <String, Duration>{};

  int inFlight = 0;
  int maxInFlight = 0;

  /// Thrown instead of an answer when set.
  Object? error;

  /// Called as each question is asked, before it is answered.
  void Function(String ip, int port)? onAsk;

  Future<bool> probe(String ip, int port, Duration timeout) async {
    asked.add((ip: ip, port: port, timeout: timeout));
    inFlight++;
    maxInFlight = math.max(maxInFlight, inFlight);
    try {
      onAsk?.call(ip, port);
      await Future<void>.delayed(slow[ip] ?? takes);
      final failure = error;
      if (failure != null) throw failure;
      return answering.contains('$ip:$port');
    } finally {
      inFlight--;
    }
  }

  List<String> get askedIps => [for (final ask in asked) ask.ip];
}

const _port = 48621;
const _shop = 'souqi-1a2b3c4d';

void main() {
  late FakeSyncPlatform platform;
  late FakeLan lan;

  HubDiscovery discovery({
    int maxParallel = 32,
    int port = _port,
    Duration lastKnownLead = const Duration(milliseconds: 250),
  }) =>
      HubDiscovery(
        platform: platform,
        probe: lan.probe,
        port: port,
        maxParallel: maxParallel,
        nsdWait: const Duration(milliseconds: 40),
        lastKnownLead: lastKnownLead,
      );

  setUp(() {
    platform = FakeSyncPlatform();
    lan = FakeLan();
    addTearDown(platform.dispose);
  });

  /// One log of both: what was asked of Android and of the network.
  void logProbes() =>
      lan.onAsk = (ip, port) => platform.calls.add('probe $ip:$port');

  group('the order of the steps', () {
    testInFakeTime('last known, mDNS, gateway, then the walk — when nothing answers',
        () async {
      platform.info = const LanNetworkInfo(
        wifi: true,
        addresses: ['192.168.1.23'],
        gateway: '192.168.1.1',
      );
      logProbes();

      final found = await discovery()
          .find(
            lastKnownAddress: '192.168.1.50',
            lastKnownPort: 50000,
            nsdName: _shop,
          )
          .toList();

      expect(found, isEmpty);
      expect(platform.calls.take(5), [
        'networkInfo',
        'probe 192.168.1.50:50000',
        'nsdDiscoverStart',
        'nsdDiscoverStop',
        'probe 192.168.1.1:$_port',
      ]);
      // The walk: 254 hosts, less this device and the gateway just asked.
      final walk = platform.calls.skip(5).toList();
      expect(walk, hasLength(252));
      expect(walk.first, 'probe 192.168.1.2:$_port');
      expect(walk.toSet(), hasLength(252));

      // An address there is a reason to believe in gets a second; the walk
      // gets 300 ms an address.
      expect(lan.asked[0].timeout, const Duration(seconds: 1));
      expect(lan.asked[1].timeout, const Duration(seconds: 1));
      expect(lan.asked[2].timeout, const Duration(milliseconds: 300));
    });

    testInFakeTime('the last known address answers: nothing else is tried', () async {
      platform.info = const LanNetworkInfo(
        wifi: true,
        addresses: ['192.168.1.23'],
        gateway: '192.168.1.1',
      );
      lan.answering.add('192.168.1.50:50000');

      final hub = await discovery().first(
        lastKnownAddress: '192.168.1.50',
        lastKnownPort: 50000,
        nsdName: _shop,
      );

      expect(
        hub,
        const HubCandidate(
          address: '192.168.1.50',
          port: 50000,
          how: HubFoundBy.lastKnown,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(lan.asked, hasLength(1));
      expect(platform.calls, isNot(contains('nsdDiscoverStart')));
      expect(platform.discoverStarts, 0);
    });

    testInFakeTime('the last known port defaults to the sync port', () async {
      lan.answering.add('10.0.0.9:$_port');
      final hub = await discovery().first(lastKnownAddress: '10.0.0.9');
      expect(hub?.port, _port);
      expect(hub?.how, HubFoundBy.lastKnown);
    });

    testInFakeTime('mDNS: the shop\'s own name, with its port and TXT', () async {
      platform.info = const LanNetworkInfo(
        wifi: true,
        addresses: ['192.168.1.23'],
        gateway: '192.168.1.1',
      );
      platform.announced.addAll(const [
        // Another shop on the same Wi-Fi.
        NsdService(name: 'souqi-99999999', host: '192.168.1.60', port: 48621),
        NsdService(
          name: _shop,
          host: '192.168.1.77',
          port: 51000,
          txt: {'v': '1', 'e': '3'},
        ),
      ]);
      lan.answering.addAll(['192.168.1.60:48621', '192.168.1.77:51000']);

      final hub = await discovery().first(
        lastKnownAddress: '192.168.1.50',
        nsdName: _shop,
      );

      expect(hub?.address, '192.168.1.77');
      expect(hub?.port, 51000);
      expect(hub?.how, HubFoundBy.nsd);
      expect(hub?.txt, {'v': '1', 'e': '3'});
      // The other shop's Hub was not even asked.
      expect(lan.askedIps, ['192.168.1.50', '192.168.1.77']);
      // And the search is over: the multicast lock is given back.
      expect(platform.discovering, isFalse);
      expect(platform.discoverStarts, 1);
      expect(platform.discoverStops, 1);
      expect(platform.nsdListeners, 0);
    });

    testInFakeTime('mDNS: an answer that comes a little later is still heard',
        () async {
      const service = NsdService(name: _shop, host: '192.168.1.77', port: _port);
      platform.onDiscoverStart = () => Timer(
            const Duration(milliseconds: 10),
            () => platform.announce(service),
          );
      lan.answering.add('192.168.1.77:$_port');

      final hub = await discovery().first(nsdName: _shop);

      expect(hub?.how, HubFoundBy.nsd);
      expect(hub?.address, '192.168.1.77');
    });

    testInFakeTime('mDNS: every address of the announcement is tried, in order',
        () async {
      platform.announced.add(
        const NsdService(
          name: '$_shop (2)',
          host: '192.168.1.77',
          hosts: ['192.168.1.77', '192.168.43.1'],
          port: _port,
        ),
      );
      lan.answering.add('192.168.43.1:$_port');

      final hub = await discovery().first(nsdName: _shop);

      expect(hub?.address, '192.168.43.1');
      expect(lan.askedIps, ['192.168.1.77', '192.168.43.1']);
    });

    testInFakeTime('the gateway at the sync port', () async {
      platform.info = const LanNetworkInfo(
        wifi: true,
        addresses: ['192.168.43.57'],
        gateway: '192.168.43.1',
      );
      lan.answering.add('192.168.43.1:$_port');

      final hub = await discovery().first(nsdName: _shop);

      expect(
        hub,
        const HubCandidate(
          address: '192.168.43.1',
          port: _port,
          how: HubFoundBy.gateway,
        ),
      );
      // Nothing of the walk was started.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(lan.askedIps, ['192.168.43.1']);
    });

    testInFakeTime('the walk finds a Hub that nothing else found', () async {
      platform.info = const LanNetworkInfo(
        wifi: true,
        addresses: ['192.168.43.57'],
      );
      lan.answering.add('192.168.43.101:$_port');

      final hub = await discovery().first();

      expect(
        hub,
        const HubCandidate(
          address: '192.168.43.101',
          port: _port,
          how: HubFoundBy.probe,
        ),
      );
    });

    testInFakeTime('a hit is handed out once, and not asked again', () async {
      platform.info = const LanNetworkInfo(
        wifi: true,
        addresses: ['192.168.1.23'],
        gateway: '192.168.1.1',
      );
      platform.announced.add(
        const NsdService(name: _shop, host: '192.168.1.1', port: _port),
      );
      lan.answering.add('192.168.1.1:$_port');

      // A listener that never pauses and never leaves gets every step.
      final found = await discovery()
          .find(lastKnownAddress: '192.168.1.1', nsdName: _shop)
          .toList();

      expect(found, [
        const HubCandidate(
          address: '192.168.1.1',
          port: _port,
          how: HubFoundBy.lastKnown,
        ),
      ]);
      expect(lan.askedIps.where((ip) => ip == '192.168.1.1'), hasLength(1));
    });
  });

  // App 1.4.5. Until then every step waited for the one before it: a last
  // known address that was dead (the router gave the Hub another one) cost
  // its whole second before mDNS was even asked.
  group('the last known address is not waited for', () {
    setUp(() {
      platform.info = const LanNetworkInfo(
        wifi: true,
        addresses: ['192.168.1.23'],
        gateway: '192.168.1.1',
      );
    });

    testInFakeTime('one that does not answer has the search to itself for its lead '
        'only: mDNS is asked while its question is still out, and the Hub '
        'found there is handed out before the old address has timed out',
        () async {
      // Nobody is at the old address: the question waits out its time.
      lan.slow['192.168.1.50'] = const Duration(milliseconds: 600);
      platform.announced.add(
        const NsdService(name: _shop, host: '192.168.1.77', port: _port),
      );
      lan.answering.add('192.168.1.77:$_port');
      logProbes();

      final hub = await discovery(
        lastKnownLead: const Duration(milliseconds: 30),
      ).first(lastKnownAddress: '192.168.1.50', nsdName: _shop);

      expect(hub?.how, HubFoundBy.nsd);
      expect(hub?.address, '192.168.1.77');
      // The old address was asked first, and is still being waited for.
      expect(platform.calls.take(4), [
        'networkInfo',
        'probe 192.168.1.50:$_port',
        'nsdDiscoverStart',
        'probe 192.168.1.77:$_port',
      ]);
      expect(lan.inFlight, 1, reason: 'the old address has not timed out yet');
      // Found: the search is over, and nothing more is asked.
      await Future<void>.delayed(const Duration(milliseconds: 650));
      expect(lan.askedIps, ['192.168.1.50', '192.168.1.77']);
      expect(platform.discovering, isFalse);
    });

    testInFakeTime('one that answers within its lead is all that is asked (the Hub '
        'did not move: nothing is searched)', () async {
      lan
        ..slow['192.168.1.50'] = const Duration(milliseconds: 20)
        ..answering.add('192.168.1.50:$_port');
      platform.announced.add(
        const NsdService(name: _shop, host: '192.168.1.77', port: _port),
      );
      lan.answering.add('192.168.1.77:$_port');

      final hub = await discovery(
        lastKnownLead: const Duration(milliseconds: 200),
      ).first(lastKnownAddress: '192.168.1.50', nsdName: _shop);

      expect(hub?.how, HubFoundBy.lastKnown);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(lan.askedIps, ['192.168.1.50']);
      expect(platform.discoverStarts, 0);
    });

    testInFakeTime('one that answers late is still a candidate — and is asked once, '
        'also when it is the gateway and the one mDNS announces', () async {
      // The Hub runs the hotspot: its address is the gateway's, and it
      // announces itself there. It is slow to answer (its Wi-Fi sleeps).
      lan
        ..slow['192.168.1.1'] = const Duration(milliseconds: 120)
        ..answering.add('192.168.1.1:$_port');
      platform.announced.add(
        const NsdService(name: _shop, host: '192.168.1.1', port: _port),
      );

      final found = await discovery(
        lastKnownLead: const Duration(milliseconds: 20),
      ).find(lastKnownAddress: '192.168.1.1', nsdName: _shop).toList();

      expect(found, [
        const HubCandidate(
          address: '192.168.1.1',
          port: _port,
          how: HubFoundBy.lastKnown,
        ),
      ]);
      // One question to one address at a time: three in a row from one
      // phone is what a main device shuts a caller out for.
      expect(lan.askedIps.where((ip) => ip == '192.168.1.1'), hasLength(1));
    });

    testInFakeTime('nothing is asked while the listener checks what mDNS found — and '
        'the old address, answering meanwhile, is the next candidate',
        () async {
      lan
        ..slow['192.168.1.50'] = const Duration(milliseconds: 80)
        ..answering.addAll(['192.168.1.50:$_port', '192.168.1.77:$_port']);
      platform.announced.add(
        const NsdService(name: _shop, host: '192.168.1.77', port: _port),
      );

      final seen = <HubFoundBy>[];
      await for (final candidate in discovery(
        lastKnownLead: const Duration(milliseconds: 10),
      ).find(lastKnownAddress: '192.168.1.50', nsdName: _shop)) {
        seen.add(candidate.how);
        final before = lan.asked.length;
        // The handshake — it fails at the announced address.
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(lan.asked.length, before, reason: '${candidate.how}');
        if (candidate.how == HubFoundBy.lastKnown) break;
      }

      expect(seen, [HubFoundBy.nsd, HubFoundBy.lastKnown]);
      expect(lan.askedIps, ['192.168.1.50', '192.168.1.77']);
    });

    testInFakeTime('cancelling while its question is out: nothing more is asked',
        () async {
      lan.slow['192.168.1.50'] = const Duration(milliseconds: 100);
      final subscription = discovery(
        lastKnownLead: const Duration(milliseconds: 300),
      ).find(lastKnownAddress: '192.168.1.50', nsdName: _shop).listen((_) {});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(lan.asked, hasLength(1));

      await subscription.cancel();

      await Future<void>.delayed(const Duration(milliseconds: 450));
      expect(lan.asked, hasLength(1));
      expect(platform.discoverStarts, 0);
      expect(lan.inFlight, 0);
    });
  });

  group('a step that has nothing is skipped', () {
    testInFakeTime('no last known address, no name, no gateway, no address: nothing',
        () async {
      logProbes();
      final found = await discovery().find().toList();
      expect(found, isEmpty);
      expect(platform.calls, ['networkInfo']);
      expect(lan.asked, isEmpty);
    });

    testInFakeTime('no mDNS on this platform: on to the gateway', () async {
      platform
        ..nsdAvailable = false
        ..info = const LanNetworkInfo(
          wifi: true,
          addresses: ['192.168.1.23'],
          gateway: '192.168.1.1',
        );
      lan.answering.add('192.168.1.1:$_port');

      final hub = await discovery().first(nsdName: _shop);

      expect(hub?.how, HubFoundBy.gateway);
      expect(platform.discoverStarts, 0);
      expect(platform.nsdListeners, 0);
    });

    testInFakeTime('mDNS fails on this phone: on to the gateway', () async {
      platform
        ..nsdError = const SyncPlatformException('NSD_DISCOVERY_FAILED')
        ..info = const LanNetworkInfo(
          wifi: true,
          addresses: ['192.168.1.23'],
          gateway: '192.168.1.1',
        );
      lan.answering.add('192.168.1.1:$_port');

      final hub = await discovery().first(nsdName: _shop);

      expect(hub?.how, HubFoundBy.gateway);
      expect(platform.nsdListeners, 0);
    });

    testInFakeTime('the network cannot be read: the last known address still is',
        () async {
      platform.networkInfoError = const SyncPlatformException('FAILED');
      lan.answering.add('192.168.1.50:$_port');

      final found =
          await discovery().find(lastKnownAddress: '192.168.1.50').toList();

      expect(found.single.how, HubFoundBy.lastKnown);
      expect(lan.asked, hasLength(1));
    });

    testInFakeTime('a probe that throws is an address that did not answer', () async {
      platform.info = const LanNetworkInfo(
        wifi: true,
        addresses: ['192.168.1.23'],
        gateway: '192.168.1.1',
      );
      lan.error = StateError('no route');

      final found = await discovery()
          .find(lastKnownAddress: '192.168.1.50', nsdName: _shop)
          .toList();

      expect(found, isEmpty);
      // It went through every step all the same.
      expect(lan.asked.length, greaterThan(250));
    });

    testInFakeTime('mDNS: a service without an address is not a candidate', () async {
      platform.announced.add(const NsdService(name: _shop, port: _port));
      final found = await discovery().find(nsdName: _shop).toList();
      expect(found, isEmpty);
      expect(lan.asked, isEmpty);
    });
  });

  group('the walk', () {
    testInFakeTime('254 hosts of the own /24, never the device itself', () async {
      platform.info = const LanNetworkInfo(
        wifi: true,
        addresses: ['192.168.43.57'],
      );

      await discovery().find().toList();

      expect(lan.asked, hasLength(253));
      expect(lan.askedIps.toSet(), hasLength(253));
      expect(lan.askedIps, isNot(contains('192.168.43.57')));
      for (final ask in lan.asked) {
        final parts = ask.ip.split('.');
        expect(parts.take(3).join('.'), '192.168.43');
        expect(int.parse(parts[3]), inInclusiveRange(1, 254));
        expect(ask.port, _port);
      }
    });

    testInFakeTime('at most 32 at a time', () async {
      platform.info = const LanNetworkInfo(
        wifi: true,
        addresses: ['192.168.43.57'],
      );
      await discovery().find().toList();
      expect(lan.maxInFlight, 32);
    });

    testInFakeTime('the bound is the caller\'s to lower', () async {
      platform.info = const LanNetworkInfo(
        wifi: true,
        addresses: ['192.168.43.57'],
      );
      lan.takes = const Duration(milliseconds: 1);
      await discovery(maxParallel: 4).find().toList();
      expect(lan.maxInFlight, 4);
      expect(lan.asked, hasLength(253));
    });

    testInFakeTime('each /24 the device is in, once', () async {
      platform.info = const LanNetworkInfo(
        wifi: true,
        hotspot: true,
        addresses: ['192.168.1.23', '10.0.0.5', '192.168.1.24'],
      );

      await discovery().find().toList();

      // 254 + 254, less the three addresses of the device itself.
      expect(lan.asked, hasLength(505));
      expect(lan.askedIps.toSet(), hasLength(505));
      expect(
        lan.askedIps.every(
          (ip) => ip.startsWith('192.168.1.') || ip.startsWith('10.0.0.'),
        ),
        isTrue,
      );
      expect(lan.askedIps, isNot(contains('192.168.1.23')));
      expect(lan.askedIps, isNot(contains('192.168.1.24')));
      expect(lan.askedIps, isNot(contains('10.0.0.5')));
    });

    testInFakeTime('uses the port it was given', () async {
      platform.info = const LanNetworkInfo(
        wifi: true,
        addresses: ['192.168.43.57'],
      );
      lan.answering.add('192.168.43.9:50123');
      final hub = await discovery(port: 50123).first();
      expect(hub?.port, 50123);
      expect(lan.asked.every((ask) => ask.port == 50123), isTrue);
    });
  });

  group('only private addresses are ever asked', () {
    testInFakeTime('a public last known address, gateway or announcement is not',
        () async {
      platform
        ..info = const LanNetworkInfo(
          wifi: true,
          // An operator's address (100.64/10) and a public one: not ours.
          addresses: ['100.64.3.2', '8.8.4.4'],
          gateway: '100.64.0.1',
        )
        ..announced.addAll(const [
          NsdService(name: _shop, host: '8.8.8.8', port: _port),
          NsdService(name: _shop, host: '172.32.0.1', port: _port),
          NsdService(name: _shop, host: 'fe80::1', port: _port),
          NsdService(name: _shop, host: 'hub.example.com', port: _port),
        ]);

      final found = await discovery()
          .find(lastKnownAddress: '1.2.3.4', nsdName: _shop)
          .toList();

      expect(found, isEmpty);
      expect(lan.asked, isEmpty);
    });

    testInFakeTime('the four private ranges are', () async {
      for (final ip in [
        '10.1.2.3',
        '172.16.0.9',
        '172.31.255.9',
        '192.168.0.9',
        '169.254.7.7',
      ]) {
        lan.asked.clear();
        await discovery().find(lastKnownAddress: ip).toList();
        expect(lan.askedIps, [ip], reason: ip);
      }
      for (final ip in [
        '11.1.2.3',
        '172.15.0.9',
        '172.32.0.9',
        '192.169.0.9',
        '169.253.7.7',
        '127.0.0.1',
        '0.0.0.0',
        '255.255.255.255',
        '192.168.1',
        '192.168.1.256',
        '192.168.1.1.1',
        '192.168.1.-1',
        '192.168.1.1:80',
        '',
      ]) {
        lan.asked.clear();
        await discovery().find(lastKnownAddress: ip).toList();
        expect(lan.asked, isEmpty, reason: ip);
      }
    });

    testInFakeTime('this device\'s own address is never a candidate', () async {
      platform.info = const LanNetworkInfo(
        wifi: true,
        hotspot: true,
        addresses: ['192.168.43.1'],
        gateway: '192.168.43.1',
      );
      platform.announced.add(
        const NsdService(name: _shop, host: '192.168.43.1', port: _port),
      );
      lan.answering.add('192.168.43.1:$_port');

      final found = await discovery()
          .find(lastKnownAddress: '192.168.43.1', nsdName: _shop)
          .toList();

      expect(found, isEmpty);
      expect(lan.askedIps, isNot(contains('192.168.43.1')));
    });
  });

  group('first hit wins — and the next one follows when it was not the Hub',
      () {
    testInFakeTime('nothing is asked while the listener checks a candidate', () async {
      platform.info = const LanNetworkInfo(
        wifi: true,
        addresses: ['192.168.1.23'],
        gateway: '192.168.1.1',
      );
      platform.announced.add(
        const NsdService(name: _shop, host: '192.168.1.77', port: _port),
      );
      // The last known address answers, but it is somebody else today.
      lan.answering.addAll(['192.168.1.50:$_port', '192.168.1.77:$_port']);
      logProbes();

      final seen = <HubFoundBy>[];
      await for (final candidate in discovery().find(
        lastKnownAddress: '192.168.1.50',
        nsdName: _shop,
      )) {
        seen.add(candidate.how);
        final before = platform.calls.length;
        // The handshake.
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(platform.calls.length, before, reason: '${candidate.how}');
        if (candidate.how == HubFoundBy.nsd) break;
      }

      expect(seen, [HubFoundBy.lastKnown, HubFoundBy.nsd]);
      expect(platform.calls, isNot(contains('probe 192.168.1.1:$_port')));
      expect(platform.discovering, isFalse);
    });

    testInFakeTime('the walk waits too, and goes on to the next answer', () async {
      platform.info = const LanNetworkInfo(
        wifi: true,
        addresses: ['192.168.1.23'],
      );
      lan.answering.addAll(['192.168.1.10:$_port', '192.168.1.200:$_port']);

      final seen = <String>[];
      await for (final candidate in discovery().find()) {
        seen.add(candidate.address);
        final before = lan.asked.length;
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(lan.asked.length, before);
        if (candidate.address == '192.168.1.200') break;
      }

      expect(seen, ['192.168.1.10', '192.168.1.200']);
      // Stopped at the second: the rest of the /24 was never asked.
      final asked = lan.asked.length;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(lan.asked.length, asked);
      expect(asked, lessThan(253));
    });
  });

  group('cancelling', () {
    testInFakeTime('stops the mDNS search', () async {
      platform.info = const LanNetworkInfo(
        wifi: true,
        addresses: ['192.168.1.23'],
        gateway: '192.168.1.1',
      );
      final started = Completer<void>();
      platform.onDiscoverStart = started.complete;

      final subscription = discovery().find(nsdName: _shop).listen((_) {});
      await started.future;
      expect(platform.discovering, isTrue);
      expect(platform.nsdListeners, 1);

      await subscription.cancel();

      expect(platform.discovering, isFalse);
      expect(platform.discoverStops, 1);
      expect(platform.nsdListeners, 0);
      // And the later steps never start.
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(lan.asked, isEmpty);
    });

    testInFakeTime('stops the questions the walk has not asked yet', () async {
      platform.info = const LanNetworkInfo(
        wifi: true,
        addresses: ['192.168.1.23'],
      );
      late StreamSubscription<HubCandidate> subscription;
      lan.onAsk = (_, _) {
        if (lan.asked.length == 40) unawaited(subscription.cancel());
      };

      subscription = discovery().find().listen((_) {});
      await Future<void>.delayed(const Duration(milliseconds: 80));

      // The 40th question was the last one; those on their way ended.
      expect(lan.asked, hasLength(40));
      expect(lan.inFlight, 0);
    });

    testInFakeTime('first() gives up after its timeout and stops the search', () async {
      platform.info = const LanNetworkInfo(
        wifi: true,
        addresses: ['192.168.1.23'],
      );
      lan.takes = const Duration(milliseconds: 20);

      final hub = await discovery().first(
        nsdName: _shop,
        timeout: const Duration(milliseconds: 100),
      );

      expect(hub, isNull);
      expect(platform.discovering, isFalse);
      final asked = lan.asked.length;
      expect(asked, lessThan(253));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(lan.asked.length, asked);
    });

    testInFakeTime('a search nobody listens to asks nothing', () async {
      platform.info = const LanNetworkInfo(
        wifi: true,
        addresses: ['192.168.1.23'],
        gateway: '192.168.1.1',
      );
      discovery().find(lastKnownAddress: '192.168.1.50', nsdName: _shop);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(platform.calls, isEmpty);
      expect(lan.asked, isEmpty);
    });
  });

  group('the name', () {
    test('is souqi- and the first 8 characters of the shop id', () {
      expect(
        HubDiscovery.serviceNameFor('1a2b3c4d5e6f7a8b9c0d'),
        'souqi-1a2b3c4d',
      );
      expect(HubDiscovery.serviceNameFor('abc'), 'souqi-abc');
    });

    test('matches itself and Android\'s renamed copies, nothing else', () {
      bool matches(String found) => HubDiscovery.nameMatches(found, _shop);
      expect(matches('souqi-1a2b3c4d'), isTrue);
      expect(matches('SOUQI-1A2B3C4D'), isTrue);
      expect(matches('souqi-1a2b3c4d (2)'), isTrue);
      // The way old Android versions spell the space.
      expect(matches(r'souqi-1a2b3c4d\032(2)'), isTrue);
      expect(matches('souqi-1a2b3c4d5'), isFalse);
      expect(matches('souqi-1a2b3c4d-x'), isFalse);
      expect(matches('souqi-1a2b3c4'), isFalse);
      expect(matches('souqi-99999999'), isFalse);
      expect(matches(''), isFalse);
      expect(HubDiscovery.nameMatches('anything', ''), isFalse);
    });
  });
}
