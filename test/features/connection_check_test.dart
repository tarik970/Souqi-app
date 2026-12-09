import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/core/sync/discovery.dart';
import 'package:souqi/core/sync/sync_platform.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/diagnostics.dart';
import 'package:souqi/data/sync/sync_runtime.dart';
import 'package:souqi/features/backup/backup_providers.dart';
import 'package:souqi/features/debts/report/report_providers.dart';
import 'package:souqi/features/sync/connection_check_screen.dart';
import 'package:souqi/features/sync/devices_screen.dart';
import 'package:souqi/features/sync/sync_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'report_test_utils.dart';
import 'sync_test_kit.dart';
import 'turkish_test_kit.dart' show loadAppFonts;

/// A device's running sync as the connection check asks it: what the test
/// says the last search found and what the main device answers.
class CheckClient extends FakeClient {
  CheckClient(this.state);

  final FakeSyncState state;

  final ClientTrace _trace = ClientTrace();

  @override
  ClientTrace get trace => _trace;

  /// The main device's answer to the one question; null = none.
  SyncEcho? answer;
  int asked = 0;

  /// What the search that "Check again" starts finds.
  void Function(HubSearch search)? onSearch;

  @override
  SyncStatus get status => state.status;

  @override
  Future<SyncEcho?> echo({
    Duration wait = const Duration(seconds: 5),
  }) async {
    asked++;
    return connected ? answer : null;
  }

  /// A search that is over, with what [found] put into it.
  void searched([void Function(HubSearch search)? found]) {
    final at = DateTime(2026, 12, 6, 14, 30);
    final search = trace.begin(at);
    found?.call(search);
    trace.end(search, at);
  }

  @override
  void syncNow() {
    super.syncNow();
    searched(onSearch);
  }
}

/// The main device's running sync as the connection check asks it.
class CheckHub extends FakeHub {
  CheckHub(super.database, super.state);

  /// The devices whose connection is open.
  final here = <int>{};

  @override
  HubNotice? get notice =>
      const HubNotice(title: 'T', text: 'X', channelName: 'C');

  @override
  bool isAnnounced = true;

  @override
  bool isConnected(int deviceNo) => here.contains(deviceNo);
}

/// "CHECK THE CONNECTION" (app 1.4.3) and the "update the app" lines, on a
/// device of the shop and on its main device — in English, Arabic and
/// Turkish, on the smallest phone (360×640 at font scale 1.3) with the
/// real fonts and the app's theme.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  const phone = Size(360, 640);
  const appVersion = '1.4.3+11';
  const oldApp = '1.4.2+10';
  const longName = 'الكاشير الثاني عند الباب الخلفي';

  late AppDatabase database;
  late FakeSyncState state;
  late FakeSyncPlatform platform;
  late FakeReportPlatform report;
  String? copied;

  setUp(() async {
    database = await openTestDb();
    state = FakeSyncState(const SyncStatus());
    platform = FakeSyncPlatform()
      ..info = const LanNetworkInfo(
        wifi: true,
        addresses: ['192.168.100.123'],
        gateway: '192.168.100.1',
        model: 'Samsung Galaxy A14 5G SM-A146P/DSN',
        sdk: 34,
      );
    report = FakeReportPlatform();
    copied = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
      }
      return null;
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    DeviceGate.reset();
    await state.close();
    await database.close();
  });

  final clientStatus = SyncStatus(
    role: DeviceRole.client,
    phase: SyncPhase.upToDate,
    hubName: longName,
    hubAddress: '192.168.100.120:50123',
    lastSyncAt: syncNow.subtract(const Duration(minutes: 5)),
  );
  const hubStatus = SyncStatus(
    role: DeviceRole.hub,
    phase: SyncPhase.upToDate,
    addresses: ['192.168.100.120', '192.168.43.1'],
    port: 50123,
    connected: 1,
  );

  Future<void> pumpPhone(
    WidgetTester tester,
    Widget screen, {
    required String locale,
    List<Override> overrides = const [],
  }) async {
    await pumpSync(
      tester,
      database,
      screen,
      locale: locale,
      size: phone,
      textScale: 1.3,
      realTheme: true,
      platform: platform,
      overrides: [
        state.override,
        appVersionProvider.overrideWithValue(() async => appVersion),
        reportPlatformProvider.overrideWithValue(report),
        ...overrides,
      ],
    );
    await settle(tester, 12);
    expect(tester.takeException(), isNull, reason: 'first frame, $locale');
  }

  Finder vertical() => find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      );

  /// Drags the page to its end: a lazy list only lays out what it reaches.
  Future<void> scrollThrough(WidgetTester tester) async {
    final list = vertical().first;
    for (var i = 0; i < 80; i++) {
      final position = tester.state<ScrollableState>(list).position;
      if (position.pixels >= position.maxScrollExtent) break;
      await tester.drag(list, const Offset(0, -160));
      await settle(tester, 4);
      expect(tester.takeException(), isNull, reason: 'after $i drags');
    }
  }

  /// Scrolls the page from its top until [finder] is there.
  Future<void> see(WidgetTester tester, Finder finder) async {
    final position = tester.state<ScrollableState>(vertical().first).position;
    position.jumpTo(0);
    await settle(tester, 4);
    // Down the page a step at a time; what was on it is told when [finder]
    // never comes.
    final seen = <String>{};
    while (finder.evaluate().isEmpty) {
      for (final element in find.byType(Text).evaluate()) {
        final data = (element.widget as Text).data;
        if (data != null) seen.add(data);
      }
      if (position.pixels >= position.maxScrollExtent) {
        fail('not on the page: $finder\nthe page shows:\n${seen.join('\n')}');
      }
      position.jumpTo(
        (position.pixels + 200).clamp(0.0, position.maxScrollExtent),
      );
      await settle(tester, 2);
    }
    await tester.ensureVisible(finder);
    await settle(tester, 2);
    expect(finder, findsOneWidget);
    expect(tester.takeException(), isNull);
  }

  Future<void> seeText(WidgetTester tester, String text) =>
      see(tester, find.text(text));

  /// The button is there, on screen after scrolling to it, and inside the
  /// phone's width.
  Future<void> reachable(WidgetTester tester, String key) async {
    await see(tester, syncKey(key));
    await tester.ensureVisible(syncKey(key));
    await settle(tester, 2);
    expect(syncKey(key).hitTestable(), findsOneWidget, reason: key);
    final rect = tester.getRect(syncKey(key));
    expect(rect.left, greaterThanOrEqualTo(0), reason: key);
    expect(rect.right, lessThanOrEqualTo(phone.width), reason: key);
  }

  /// The page has its verdict, every line of it laid out without an
  /// overflow, and both buttons within reach.
  Future<void> pageFits(WidgetTester tester) async {
    await until(
      tester,
      () => syncShown('conn-verdict'),
      what: 'the verdict',
    );
    await scrollThrough(tester);
    await reachable(tester, 'conn-again');
    await reachable(tester, 'conn-copy');
    expect(tester.takeException(), isNull);
    // Back to the top: the lazy list drops the verdict once it is far off.
    tester.state<ScrollableState>(vertical().first).position.jumpTo(0);
    await settle(tester, 4);
  }

  /// The headline; '' while it is scrolled out of the lazy list — the list
  /// is then sent back to its top, and the next frame lays it out.
  String verdict(WidgetTester tester) {
    if (!syncShown('conn-verdict')) {
      tester.state<ScrollableState>(vertical().first).position.jumpTo(0);
      return '';
    }
    return tester.widget<Text>(syncKey('conn-verdict')).data!;
  }

  Future<void> asClient(WidgetTester tester) => onDb(tester, () async {
        // (No renaming here: it is an audited change, and it would wait to
        // go up like any other.)
        await makeClient(database);
        return true;
      });

  /// The main device of a shop with two devices; the numbers of the two.
  Future<(int, int)> asHub(WidgetTester tester) => onDb(tester, () async {
        await makeHub(database);
        final first = await admit(
          database,
          pairRequest(name: longName),
        );
        await DeviceRepository(database.db).noteVisit(
          first.deviceNo,
          address: '192.168.100.131',
          appVersion: appVersion,
          now: syncNow.subtract(const Duration(minutes: 1)),
        );
        final second = await admit(
          database,
          pairRequest(installId: 'install-3', name: 'Counter 3'),
        );
        await DeviceRepository(database.db).noteVisit(
          second.deviceNo,
          address: '192.168.100.132',
          appVersion: oldApp,
          now: syncNow.subtract(const Duration(days: 2)),
        );
        return (first.deviceNo, second.deviceNo);
      });

  for (final locale in const ['en', 'ar', 'tr']) {
    final l10n = syncTexts(locale);

    group('360×640 at font scale 1.3 ($locale)', () {
      syncTest('a connected device: the answer time, the clocks, how the '
          'main device was found — and the report that is copied',
          (tester) async {
        await asClient(tester);
        state.status = clientStatus;
        final client = CheckClient(state)
          ..answer = const SyncEcho(
            roundTrip: Duration(milliseconds: 38),
            hubAheadMs: 190000,
          )
          ..trace.foundBy = HubFoundBy.nsd
          ..trace.foundAt = '192.168.100.120:50123';
        await pumpPhone(
          tester,
          const ConnectionCheckScreen(),
          locale: locale,
          overrides: [clientRuntimeProvider.overrideWith((ref) => client)],
        );
        await pageFits(tester);
        expect(client.asked, 1, reason: 'one question, not one per frame');
        expect(verdict(tester), l10n.diagConnClientOk);

        await seeText(tester, l10n.diagConnRoundTrip('38'));
        await seeText(
          tester,
          l10n.diagConnClockBehind(l10n.diagConnDurMinutes(3)),
        );
        await seeText(tester, l10n.diagConnClockMeaning);
        await seeText(
          tester,
          l10n.diagConnFactFoundBy(l10n.diagConnStepNsd),
        );
        await seeText(tester, l10n.diagConnFactAt('192.168.100.120:50123'));
        await seeText(tester, l10n.diagConnFactWifi('192.168.100.123'));
        await seeText(tester, l10n.syncUpAllOnHub);
        await seeText(tester, l10n.diagConnReadOnly);
        // Nothing was looked for: there is no search to tell of.
        expect(find.text(l10n.diagConnSearchTitle), findsNothing);

        await reachable(tester, 'conn-copy');
        await tester.tap(syncKey('conn-copy'));
        await settle(tester, 8);
        expect(find.text(l10n.diagConnCopied), findsOneWidget);
        expect(tester.takeException(), isNull);
        final text = copied!;
        expect(text, startsWith('${l10n.diagConnReportTitle}\n2026-12-06 14:30'));
        expect(text, contains(l10n.diagConnReportRoleCounter('2')));
        expect(text, contains(l10n.diagConnClientOk));
        expect(text, contains(l10n.diagConnRoundTrip('38')));
        expect(text, contains(l10n.diagConnVersionMine(appVersion)));
        // The shop by the first characters of its id, never all of it.
        expect(text, contains(l10n.diagConnReportShop('0909')));
        expect(text, isNot(contains('09090909')));
        // No key, nothing of this install's id.
        final identity = await onDb(
          tester,
          () async => (await SyncRepository(database.db).identity())!,
        );
        expect(text, isNot(contains(identity.deviceId)));

        // A SLOW WI-FI is said, in words.
        client.answer = const SyncEcho(
          roundTrip: Duration(milliseconds: 1800),
          hubAheadMs: -400,
        );
        await reachable(tester, 'conn-again');
        await tester.tap(syncKey('conn-again'));
        await until(tester, () => client.asked == 2, what: 'the question');
        await settle(tester, 8);
        await seeText(tester, l10n.diagConnSlow);
        await seeText(tester, l10n.diagConnClockSame);
        expect(client.syncNows, 0, reason: 'connected: nothing to look for');
        await scrollThrough(tester);
      });

      syncTest('announced and unreachable: the router keeps the devices '
          'apart — and what to do about it', (tester) async {
        await asClient(tester);
        await onDb(tester, () async {
          await unsentWork(database, 3);
          return true;
        });
        state.status = clientStatus.copyWith(
          phase: SyncPhase.searching,
          pending: 3,
        );
        final client = CheckClient(state)
          ..connected = false
          ..searched((search) {
            search
              ..tried(HubFoundBy.lastKnown, '192.168.100.120', 50123, false)
              ..tried(HubFoundBy.nsd, '192.168.100.140', 50123, false)
              ..tried(HubFoundBy.gateway, '192.168.100.1', 48621, false);
            for (var last = 2; last < 120; last++) {
              search.tried(
                HubFoundBy.probe,
                '192.168.100.$last',
                48621,
                false,
              );
            }
          });
        await pumpPhone(
          tester,
          const ConnectionCheckScreen(),
          locale: locale,
          overrides: [clientRuntimeProvider.overrideWith((ref) => client)],
        );
        await pageFits(tester);
        expect(client.asked, 0, reason: 'nobody to ask');
        expect(verdict(tester), l10n.diagConnBlocked);
        await seeText(tester, l10n.diagConnBlockedHint);
        await seeText(tester, l10n.diagConnBlockedHotspot);
        await seeText(tester, l10n.diagConnKeepsSelling);
        await seeText(tester, l10n.syncUpWaitingToUpload(3));
        await seeText(
          tester,
          l10n.diagConnTryNoAnswer(
            l10n.diagConnStepNsd,
            '192.168.100.140:50123',
          ),
        );
        await seeText(tester, l10n.diagConnWalkNothing);
        await seeText(
          tester,
          l10n.diagConnFactLastAt('192.168.100.120:50123'),
        );
        expect(copied, isNull);
      });

      syncTest('not found, then "Check again": the device looks once more '
          'and says what it finds now', (tester) async {
        await asClient(tester);
        state.status = clientStatus.copyWith(phase: SyncPhase.searching);
        final client = CheckClient(state)
          ..connected = false
          ..searched();
        await pumpPhone(
          tester,
          const ConnectionCheckScreen(),
          locale: locale,
          overrides: [clientRuntimeProvider.overrideWith((ref) => client)],
        );
        await pageFits(tester);
        expect(verdict(tester), l10n.diagConnNotFound);
        await seeText(tester, l10n.diagConnNotFoundHint);
        await seeText(
          tester,
          l10n.diagConnBatteryHint(l10n.syncHubNoticeTitle),
        );

        // Something answers at the old address now, and is a stranger.
        client.onSearch = (search) => search
          ..tried(HubFoundBy.lastKnown, '192.168.100.120', 50123, true)
          ..refused(
            const HubCandidate(
              address: '192.168.100.120',
              port: 50123,
              how: HubFoundBy.lastKnown,
            ),
          );
        await reachable(tester, 'conn-again');
        await tester.tap(syncKey('conn-again'));
        await until(
          tester,
          () => verdict(tester) == l10n.diagConnStranger,
          what: 'the second check',
        );
        expect(client.syncNows, 1);
        await pageFits(tester);
        await seeText(tester, l10n.diagConnStrangerHint);

        // The Wi-Fi goes: said before anything about a search.
        platform.info = const LanNetworkInfo(
          wifi: false,
          addresses: [],
          sdk: 34,
        );
        await reachable(tester, 'conn-again');
        await tester.tap(syncKey('conn-again'));
        await until(
          tester,
          () => verdict(tester) == l10n.diagConnNoWifi,
          what: 'the third check',
        );
        await pageFits(tester);
        await seeText(tester, l10n.diagConnNoWifiHint);

        // And a phone that may not reach the local network.
        platform.permission = LocalNetworkPermission.denied;
        await reachable(tester, 'conn-again');
        await tester.tap(syncKey('conn-again'));
        await until(
          tester,
          () => verdict(tester) == l10n.diagConnNoPermission,
          what: 'the fourth check',
        );
        await pageFits(tester);
        await seeText(tester, l10n.diagConnNoPermissionHint);
        expect(platform.permissionRequests, 0,
            reason: 'the page asks for nothing');
      });

      syncTest('two versions, on the device: which one to update — on the '
          'Devices page and in the check; it opens from the page',
          (tester) async {
        await asClient(tester);
        await onDb(tester, () async {
          // What a main device of 1.4.2 said when it refused.
          await SyncSkew.noteHub(database.db, {
            'app': oldApp,
            'schema': AppDatabase.schemaVersion,
          });
          return true;
        });
        state.status = clientStatus.copyWith(
          phase: SyncPhase.problem,
          problem: SyncProblem.updateNeeded,
        );
        final client = CheckClient(state)
          ..connected = false
          ..searched();
        await pumpPhone(
          tester,
          const DevicesScreen(),
          locale: locale,
          overrides: [clientRuntimeProvider.overrideWith((ref) => client)],
        );
        final advice = l10n.diagConnSkewUpdateMain('1.4.3', '1.4.2');
        await until(
          tester,
          () => syncShown('sync-status-update-advice'),
          what: 'the advice',
        );
        expect(
          tester.widget<Text>(syncKey('sync-status-update-advice')).data,
          advice,
        );
        await scrollThrough(tester);
        await reachable(tester, 'sync-now');
        await reachable(tester, 'sync-leave');
        await reachable(tester, 'sync-check-connection');

        await tester.tap(syncKey('sync-check-connection'));
        await animated(tester);
        expect(find.byType(ConnectionCheckScreen), findsOneWidget);
        await until(
          tester,
          () => syncShown('conn-verdict'),
          what: 'the verdict',
        );
        expect(verdict(tester), l10n.syncProblemUpdate);
        expect(find.text(advice), findsOneWidget);
        expect(tester.takeException(), isNull);
        await scrollThrough(tester);
        await seeText(tester, l10n.diagConnVersions(appVersion, oldApp));
      });

      syncTest('the main device: where it listens, its notification, each '
          'device — and the one that needs the update', (tester) async {
        final (first, second) = await asHub(tester);
        await onDb(tester, () async {
          // The second device greeted with the app of 1.4.2.
          await SyncSkew.noteRefused(
            database.db,
            second,
            {
              'app': oldApp,
              'v': 3,
              'schema': AppDatabase.schemaVersion,
            },
            now: syncNow.subtract(const Duration(minutes: 4)),
          );
          return true;
        });
        state.status = hubStatus;
        platform.hubService = (title: 'T', text: 'X', channelName: 'C');
        report.batteryExempt = false;
        final hub = CheckHub(database, state)..here.add(first);
        final overrides = [
          hubRuntimeProvider.overrideWith((ref) => hub),
          licenseFor(3),
        ];
        await pumpPhone(
          tester,
          const ConnectionCheckScreen(),
          locale: locale,
          overrides: overrides,
        );
        await pageFits(tester);
        expect(verdict(tester), l10n.diagConnHubOk);
        final update =
            l10n.diagConnSkewDeviceOlder('Counter 3', '1.4.2', '1.4.3');
        // Said at the top, and again with the device.
        await see(tester, syncKey('conn-hint-0'));
        expect(tester.widget<Text>(syncKey('conn-hint-0')).data, update);
        await see(tester, syncKey('conn-device-skew-$second'));
        expect(
          tester.widget<Text>(syncKey('conn-device-skew-$second')).data,
          update,
        );
        await seeText(
          tester,
          l10n.diagConnHubAddresses('192.168.100.120 · 192.168.43.1'),
        );
        await seeText(tester, l10n.diagConnHubPort('50123'));
        await seeText(tester, l10n.diagConnNoticeOn);
        await seeText(tester, l10n.diagConnBatteryRisk);
        await seeText(tester, l10n.diagConnAnnounced);
        await seeText(
          tester,
          l10n.diagConnDevConnectedFrom('192.168.100.131'),
        );
        await seeText(
          tester,
          l10n.diagConnDevSeenFrom(l10n.syncAgoDays(2), '192.168.100.132'),
        );
        await seeText(tester, l10n.syncHubConnected(1));
        // Looking changed nothing of the notification.
        expect(platform.hubService, (title: 'T', text: 'X', channelName: 'C'));

        await reachable(tester, 'conn-copy');
        await tester.tap(syncKey('conn-copy'));
        await settle(tester, 8);
        expect(copied, contains(l10n.diagConnReportRoleMain));
        expect(copied, contains(update));
        expect(copied, contains('[Counter 3]'));

        // THE SAME LINE IN THE DEVICE LIST of "Devices & sync".
        await pumpPhone(
          tester,
          const DevicesScreen(),
          locale: locale,
          overrides: overrides,
        );
        await until(
          tester,
          () => syncShown('sync-device-$first'),
          what: 'the list',
        );
        await scrollThrough(tester);
        await see(tester, syncKey('sync-device-skew-$second'));
        expect(
          tester.widget<Text>(syncKey('sync-device-skew-$second')).data,
          update,
        );
        expect(syncKey('sync-device-skew-$first'), findsNothing);
        await reachable(tester, 'sync-check-connection');
        await reachable(tester, 'sync-stop-sharing');
      });

      syncTest('the main device whose notification a battery saver '
          'stopped, and one without Wi-Fi', (tester) async {
        await asHub(tester);
        state.status = hubStatus.copyWith(connected: 0);
        // The service is gone: `hubService` stays null.
        final hub = CheckHub(database, state);
        await pumpPhone(
          tester,
          const ConnectionCheckScreen(),
          locale: locale,
          overrides: [hubRuntimeProvider.overrideWith((ref) => hub)],
        );
        await pageFits(tester);
        expect(verdict(tester), l10n.diagConnServiceOff);
        await seeText(tester, l10n.diagConnServiceOffHint);
        await seeText(tester, l10n.diagConnNoticeOff);
        await seeText(tester, l10n.diagConnBatteryOk);
        expect(platform.hubService, isNull, reason: 'looking starts nothing');

        // The Wi-Fi goes: the page looks again by itself.
        state.set(
          hubStatus.copyWith(
            phase: SyncPhase.offline,
            addresses: const [],
            connected: 0,
          ),
        );
        await until(
          tester,
          () => verdict(tester) == l10n.syncHubNoWifi,
          what: 'the check after the change',
        );
        await pageFits(tester);
        await seeText(tester, l10n.diagConnFactNoWifi);
      });
    });
  }

  group('the words', () {
    final l10n = syncTexts('en');

    test('the hint for a router that keeps devices apart is the sentence '
        'support will ask about', () {
      expect(
        l10n.diagConnBlockedHint,
        'The router does not let devices talk to each other (often called '
        'AP isolation / guest network). Use the main Wi-Fi, not the guest '
        'one.',
      );
      expect(l10n.diagConnClockMeaning, contains('follow the main device'));
    });

    test('nothing calls a device "Hub" or shouts', () {
      for (final locale in const ['en', 'ar', 'tr']) {
        final texts = syncTexts(locale);
        for (final text in [
          texts.diagConnHint,
          texts.diagConnBlocked,
          texts.diagConnNotFoundHint,
          texts.diagConnServiceOffHint,
          texts.diagConnHubNobody,
          texts.diagConnSkewUpdateMain('1.4.3', '1.4.2'),
          texts.diagConnSkewUpdateThis('1.4.4', '1.4.3'),
          texts.diagConnSkewDeviceOlder('X', '1.4.2', '1.4.3'),
          texts.diagConnSkewHubOlder('X', '1.4.4', '1.4.3'),
        ]) {
          expect(text.toLowerCase(), isNot(contains('hub')), reason: text);
        }
      }
    });

    test('a device names itself or its main device; the main device names '
        'the device or itself', () {
      DeviceSkew skew(String app, SkewSide older) =>
          DeviceSkew(deviceNo: 2, app: app, older: older);
      expect(
        hubSkewText(l10n, skew('1.4.2+10', SkewSide.otherDevice), '1.4.3+11'),
        l10n.diagConnSkewUpdateMain('1.4.3', '1.4.2'),
      );
      expect(
        hubSkewText(l10n, skew('1.4.4+12', SkewSide.thisDevice), '1.4.3+11'),
        l10n.diagConnSkewUpdateThis('1.4.4', '1.4.3'),
      );
      expect(hubSkewText(l10n, null, '1.4.3+11'), isNull);
      expect(
        hubSkewText(l10n, skew('1.4.3+11', SkewSide.unknown), '1.4.3+11'),
        isNull,
      );
      expect(
        deviceSkewText(
          l10n,
          'Counter 2',
          skew('1.4.2+10', SkewSide.otherDevice),
          '1.4.3+11',
        ),
        l10n.diagConnSkewDeviceOlder('Counter 2', '1.4.2', '1.4.3'),
      );
      expect(
        deviceSkewText(
          l10n,
          'Counter 2',
          skew('1.4.4+12', SkewSide.thisDevice),
          '1.4.3+11',
        ),
        l10n.diagConnSkewHubOlder('Counter 2', '1.4.4', '1.4.3'),
      );
      // Only the build differs: it is shown, or the line would say
      // "1.4.3 … 1.4.3".
      expect(
        deviceSkewText(
          l10n,
          'Counter 2',
          skew('1.4.3+10', SkewSide.otherDevice),
          '1.4.3+11',
        ),
        l10n.diagConnSkewDeviceOlder('Counter 2', '1.4.3+10', '1.4.3+11'),
      );
      expect(
        deviceSkewText(l10n, 'Counter 2', skew('', SkewSide.unknown), 'x'),
        l10n.diagConnSkewUnknown('Counter 2'),
      );
    });
  });
}
