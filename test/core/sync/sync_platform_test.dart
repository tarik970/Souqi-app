import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/sync/sync_platform.dart';

import 'fake_sync_platform.dart';

const _channel = MethodChannel('souqi/sync');
const _nsdChannel = MethodChannel('souqi/sync/nsd');
const _codec = StandardMethodCodec();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// The Android side sends [event] on the event channel.
  Future<void> androidSends(ByteData envelope) => messenger
      .handlePlatformMessage('souqi/sync/nsd', envelope, (ByteData? _) {});

  group('ChannelSyncPlatform where nobody is behind the channel', () {
    // No mock handler: every call ends in a MissingPluginException, as on
    // Windows or in a widget test.
    test('answers "nothing here" instead of throwing', () async {
      final platform = ChannelSyncPlatform();

      final info = await platform.networkInfo();
      expect(info.wifi, isFalse);
      expect(info.hotspot, isFalse);
      expect(info.addresses, isEmpty);
      expect(info.gateway, isNull);
      expect(info.sdk, 0);

      expect(
        await platform.nsdRegister(name: 'souqi-1a2b3c4d', port: 48621),
        isNull,
      );
      await platform.nsdUnregister();
      expect(await platform.nsdDiscoverStart(), isFalse);
      await platform.nsdDiscoverStop();

      await platform.hubServiceStart(title: 'Souqi Hub', text: '1 device');
      expect(
        await platform.hubServiceUpdate(title: 'Souqi Hub', text: '2 devices'),
        isFalse,
      );
      await platform.hubServiceStop();

      expect(
        await platform.localNetworkPermission(),
        LocalNetworkPermission.notNeeded,
      );
      expect(
        await platform.localNetworkPermission(request: true),
        LocalNetworkPermission.notNeeded,
      );
      expect(await platform.bindToWifi(true), isFalse);
      expect(await platform.bindToWifi(false), isFalse);
    });

    test('the mDNS stream can be listened to and left; nothing comes',
        () async {
      final platform = ChannelSyncPlatform();
      final events = <NsdEvent>[];
      final errors = <Object>[];
      final subscription =
          platform.nsdEvents.listen(events.add, onError: errors.add);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await subscription.cancel();
      expect(events, isEmpty);
      expect(errors, isEmpty);
    });
  });

  group('ChannelSyncPlatform on Android', () {
    final calls = <MethodCall>[];
    final nsdCalls = <String>[];
    Object? Function(MethodCall call) answer = (_) => null;

    setUp(() {
      calls.clear();
      nsdCalls.clear();
      answer = (_) => null;
      messenger.setMockMethodCallHandler(_channel, (call) async {
        calls.add(call);
        return answer(call);
      });
      messenger.setMockMethodCallHandler(_nsdChannel, (call) async {
        nsdCalls.add(call.method);
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(_channel, null);
        messenger.setMockMethodCallHandler(_nsdChannel, null);
      });
    });

    test('networkInfo', () async {
      answer = (_) => {
            'wifi': true,
            'hotspot': true,
            'addresses': ['192.168.43.1', '', 7, '10.0.0.5'],
            'gateway': '10.0.0.1',
            'model': 'Samsung SM-A145F',
            'sdk': 34,
          };
      final info = await ChannelSyncPlatform().networkInfo();
      expect(calls.single.method, 'networkInfo');
      expect(info.wifi, isTrue);
      expect(info.hotspot, isTrue);
      expect(info.addresses, ['192.168.43.1', '10.0.0.5']);
      expect(info.gateway, '10.0.0.1');
      expect(info.model, 'Samsung SM-A145F');
      expect(info.sdk, 34);
    });

    test('networkInfo: an answer of another shape is "nothing known"',
        () async {
      answer = (_) => 'nonsense';
      final info = await ChannelSyncPlatform().networkInfo();
      expect(info.wifi, isFalse);
      expect(info.addresses, isEmpty);

      answer = (_) => {'wifi': 'yes', 'addresses': 'x', 'gateway': 5};
      final other = await ChannelSyncPlatform().networkInfo();
      expect(other.wifi, isFalse);
      expect(other.addresses, isEmpty);
      expect(other.gateway, isNull);
    });

    test('nsdRegister sends name, port and TXT; answers Android\'s name',
        () async {
      answer = (_) => 'souqi-1a2b3c4d (2)';
      final name = await ChannelSyncPlatform().nsdRegister(
        name: 'souqi-1a2b3c4d',
        port: 48621,
        txt: {'v': '1', 'e': '3'},
      );
      expect(name, 'souqi-1a2b3c4d (2)');
      expect(calls.single.method, 'nsdRegister');
      expect(calls.single.arguments, {
        'name': 'souqi-1a2b3c4d',
        'port': 48621,
        'txt': {'v': '1', 'e': '3'},
      });
    });

    test('a real failure is a SyncPlatformException with Android\'s code',
        () async {
      answer = (_) => throw PlatformException(
            code: 'NSD_REGISTER_FAILED',
            message: 'NsdManager error 0',
          );
      await expectLater(
        ChannelSyncPlatform().nsdRegister(name: 'souqi-x', port: 48621),
        throwsA(
          isA<SyncPlatformException>()
              .having((e) => e.code, 'code', 'NSD_REGISTER_FAILED')
              .having((e) => e.message, 'message', 'NsdManager error 0'),
        ),
      );
      answer = (_) => throw PlatformException(code: 'HUB_SERVICE_FAILED');
      await expectLater(
        ChannelSyncPlatform().hubServiceStart(title: 'a', text: 'b'),
        throwsA(isA<SyncPlatformException>()),
      );
    });

    test('the Hub\'s service: every text comes from Dart', () async {
      final platform = ChannelSyncPlatform();
      await platform.hubServiceStart(
        title: 'مركز سوقي',
        text: '٣ أجهزة',
        channelName: 'المزامنة',
      );
      answer = (_) => true;
      expect(await platform.hubServiceUpdate(title: 't', text: 'x'), isTrue);
      await platform.hubServiceStop();

      expect(
        [for (final call in calls) call.method],
        ['hubServiceStart', 'hubServiceUpdate', 'hubServiceStop'],
      );
      expect(calls[0].arguments, {
        'title': 'مركز سوقي',
        'text': '٣ أجهزة',
        'channelName': 'المزامنة',
      });
      expect(calls[1].arguments, {'title': 't', 'text': 'x'});
    });

    test('the local-network permission', () async {
      final platform = ChannelSyncPlatform();
      answer = (_) => 'denied';
      expect(
        await platform.localNetworkPermission(),
        LocalNetworkPermission.denied,
      );
      expect(calls.last.arguments, {'request': false});

      answer = (_) => 'granted';
      expect(
        await platform.localNetworkPermission(request: true),
        LocalNetworkPermission.granted,
      );
      expect(calls.last.arguments, {'request': true});

      answer = (_) => 'notNeeded';
      expect(
        await platform.localNetworkPermission(),
        LocalNetworkPermission.notNeeded,
      );
    });

    test('bindToWifi', () async {
      answer = (call) => (call.arguments as Map)['on'];
      final platform = ChannelSyncPlatform();
      expect(await platform.bindToWifi(true), isTrue);
      expect(await platform.bindToWifi(false), isFalse);
    });

    test('mDNS events: listen, found, lost, an error, cancel', () async {
      answer = (_) => true;
      final platform = ChannelSyncPlatform();
      final events = <NsdEvent>[];
      final errors = <Object>[];
      final subscription =
          platform.nsdEvents.listen(events.add, onError: errors.add);
      await Future<void>.delayed(Duration.zero);
      expect(nsdCalls, ['listen']);
      expect(await platform.nsdDiscoverStart(), isTrue);

      await androidSends(
        _codec.encodeSuccessEnvelope({
          'event': 'found',
          'name': 'souqi-1a2b3c4d',
          'host': '192.168.1.77',
          'hosts': ['192.168.1.77', '192.168.43.1'],
          'port': 48621,
          'txt': {'v': '1', 'e': '3'},
        }),
      );
      await androidSends(
        _codec.encodeSuccessEnvelope({'event': 'lost', 'name': 'souqi-1a2b3c4d'}),
      );
      // Not an event: dropped, not an error.
      await androidSends(_codec.encodeSuccessEnvelope('nonsense'));
      await androidSends(
        _codec.encodeErrorEnvelope(
          code: 'NSD_DISCOVERY_FAILED',
          message: 'NsdManager error 0',
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(2));
      expect(events[0].kind, NsdEventKind.found);
      expect(events[0].service.name, 'souqi-1a2b3c4d');
      expect(events[0].service.host, '192.168.1.77');
      expect(events[0].service.hosts, ['192.168.1.77', '192.168.43.1']);
      expect(events[0].service.port, 48621);
      expect(events[0].service.txt, {'v': '1', 'e': '3'});
      expect(events[1].kind, NsdEventKind.lost);
      expect(events[1].service.host, isNull);
      expect(
        errors.single,
        isA<SyncPlatformException>()
            .having((e) => e.code, 'code', 'NSD_DISCOVERY_FAILED'),
      );

      await subscription.cancel();
      expect(nsdCalls, ['listen', 'cancel']);

      // Listening again starts the platform stream again.
      final again = platform.nsdEvents.listen((_) {});
      await Future<void>.delayed(Duration.zero);
      await again.cancel();
      expect(nsdCalls, ['listen', 'cancel', 'listen', 'cancel']);
    });
  });

  group('parseNsdEvent trusts nothing', () {
    test('what is not an event is null', () {
      expect(ChannelSyncPlatform.parseNsdEvent(null), isNull);
      expect(ChannelSyncPlatform.parseNsdEvent(7), isNull);
      expect(ChannelSyncPlatform.parseNsdEvent(<Object?, Object?>{}), isNull);
      expect(
        ChannelSyncPlatform.parseNsdEvent({'event': 'found'}),
        isNull,
      );
      expect(
        ChannelSyncPlatform.parseNsdEvent({'event': 'seen', 'name': 'x'}),
        isNull,
      );
      expect(
        ChannelSyncPlatform.parseNsdEvent({'event': 'found', 'name': 5}),
        isNull,
      );
    });

    test('odd fields are left out, not passed on', () {
      final event = ChannelSyncPlatform.parseNsdEvent({
        'event': 'found',
        'name': 'souqi-1a2b3c4d',
        'host': 12,
        'hosts': ['10.0.0.9', 3],
        'port': 70000,
        'txt': {'v': 1, 'e': '3', 4: 'x'},
      })!;
      // The first usable address stands in for the missing "host".
      expect(event.service.host, '10.0.0.9');
      expect(event.service.hosts, ['10.0.0.9']);
      expect(event.service.port, 0);
      expect(event.service.txt, {'e': '3'});
    });
  });

  group('FakeSyncPlatform behaves like the real one', () {
    late FakeSyncPlatform fake;
    setUp(() {
      fake = FakeSyncPlatform();
      addTearDown(fake.dispose);
    });

    test('events only reach a running search', () async {
      const hub = NsdService(name: 'souqi-1a2b3c4d', host: '10.0.0.9');
      final events = <NsdEvent>[];
      final subscription = fake.nsdEvents.listen(events.add);

      fake.announce(hub);
      await Future<void>.delayed(Duration.zero);
      expect(events, isEmpty);

      // What is on the Wi-Fi is told to a search as it starts.
      expect(await fake.nsdDiscoverStart(), isTrue);
      expect(await fake.nsdDiscoverStart(), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(events.single.service, same(hub));
      expect(fake.discoverStarts, 1);

      fake.emit(const NsdEvent.lost(NsdService(name: 'souqi-1a2b3c4d')));
      await Future<void>.delayed(Duration.zero);
      expect(events.last.kind, NsdEventKind.lost);

      await fake.nsdDiscoverStop();
      await fake.nsdDiscoverStop();
      expect(fake.discoverStops, 1);
      fake.emit(NsdEvent.found(hub));
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(2));
      await subscription.cancel();
    });

    test('a listener that leaves stops the search', () async {
      final subscription = fake.nsdEvents.listen((_) {});
      await fake.nsdDiscoverStart();
      await subscription.cancel();
      expect(fake.discovering, isFalse);
      expect(fake.discoverStops, 1);
    });

    test('register, the service and the permission can be repeated',
        () async {
      fake.registeredAs = 'souqi-1a2b3c4d (2)';
      expect(
        await fake.nsdRegister(name: 'souqi-1a2b3c4d', port: 48621),
        'souqi-1a2b3c4d (2)',
      );
      expect(fake.registered?.port, 48621);
      await fake.nsdUnregister();
      await fake.nsdUnregister();
      expect(fake.registered, isNull);

      expect(await fake.hubServiceUpdate(title: 'a', text: 'b'), isFalse);
      await fake.hubServiceStart(title: 'Hub', text: '1', channelName: 'Sync');
      await fake.hubServiceStart(title: 'Hub', text: '2');
      expect(fake.hubService, (title: 'Hub', text: '2', channelName: 'Sync'));
      expect(await fake.hubServiceUpdate(title: 'Hub', text: '3'), isTrue);
      await fake.hubServiceStop();
      await fake.hubServiceStop();
      expect(fake.hubService, isNull);

      expect(
        await fake.localNetworkPermission(request: true),
        LocalNetworkPermission.notNeeded,
      );
      fake
        ..permission = LocalNetworkPermission.denied
        ..grantOnRequest = false;
      expect(
        await fake.localNetworkPermission(),
        LocalNetworkPermission.denied,
      );
      expect(fake.permissionRequests, 0);
      expect(
        await fake.localNetworkPermission(request: true),
        LocalNetworkPermission.denied,
      );
      fake.grantOnRequest = true;
      expect(
        await fake.localNetworkPermission(request: true),
        LocalNetworkPermission.granted,
      );
      expect(fake.permissionRequests, 2);
    });
  });

  // What cannot run without a phone can at least not drift apart on paper.
  group('the Android half matches', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    // Comments describe permissions too: they are not declarations.
    final declared = manifest.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
    final kotlin = File(
      'android/app/src/main/kotlin/com/souqi/souqi/SyncChannel.kt',
    ).readAsStringSync();
    final dart = File('lib/core/sync/sync_platform.dart').readAsStringSync();

    bool permission(String name) => RegExp(
          '<uses-permission\\s+android:name="android\\.permission\\.$name"',
        ).hasMatch(declared);

    test('the release manifest declares what the sync needs', () {
      for (final name in [
        'INTERNET',
        'ACCESS_NETWORK_STATE',
        'ACCESS_WIFI_STATE',
        'CHANGE_WIFI_MULTICAST_STATE',
        'WAKE_LOCK',
        'FOREGROUND_SERVICE',
        'FOREGROUND_SERVICE_CONNECTED_DEVICE',
      ]) {
        expect(permission(name), isTrue, reason: name);
      }
    });

    test('the Hub\'s service is private and of type connectedDevice', () {
      final service = RegExp(r'<service\b[^>]*>').allMatches(declared).map(
            (match) => match.group(0)!,
          );
      final hub = service.singleWhere((tag) => tag.contains('".HubService"'));
      expect(hub, contains('android:exported="false"'));
      expect(hub, contains('android:foregroundServiceType="connectedDevice"'));
    });

    test('nothing opens the app to plain internet traffic', () {
      expect(declared, isNot(contains('usesCleartextTraffic')));
      expect(declared, isNot(contains('networkSecurityConfig')));
    });

    test('ACCESS_LOCAL_NETWORK goes in only together with targetSdk 37', () {
      // Android's documentation: an app that targets API 36 or lower gets
      // the local network with INTERNET and must NOT declare or request
      // this permission. When Flutter's targetSdkVersion becomes 37 the
      // line is REQUIRED (SyncChannel.kt asks for it then): add it, and
      // turn this test round.
      expect(permission('ACCESS_LOCAL_NETWORK'), isFalse);
      expect(kotlin, contains('"android.permission.ACCESS_LOCAL_NETWORK"'));
    });

    test('channel and method names are the same on both sides', () {
      expect(kotlin, contains('const val NAME = "souqi/sync"'));
      expect(kotlin, contains('const val NSD_EVENTS = "souqi/sync/nsd"'));
      for (final method in [
        'networkInfo',
        'nsdRegister',
        'nsdUnregister',
        'nsdDiscoverStart',
        'nsdDiscoverStop',
        'hubServiceStart',
        'hubServiceUpdate',
        'hubServiceStop',
        'localNetworkPermission',
        'bindToWifi',
      ]) {
        expect(kotlin, contains('"$method" ->'), reason: method);
        expect(dart, contains("'$method'"), reason: method);
      }
    });
  });
}
