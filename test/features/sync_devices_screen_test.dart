import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/sync/sync_platform.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/reconcile.dart';
import 'package:souqi/data/sync/sync_runtime.dart';
import 'package:souqi/features/backup/backup_providers.dart';
import 'package:souqi/features/invoice/invoice_output.dart';
import 'package:souqi/features/settings/about_screen.dart';
import 'package:souqi/features/settings/settings_screen.dart';
import 'package:souqi/features/sync/add_device_screen.dart';
import 'package:souqi/features/sync/devices_screen.dart';
import 'package:souqi/features/sync/join_shop_screen.dart';
import 'package:souqi/features/sync/sync_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'sync_test_kit.dart';

/// SETTINGS → "DEVICES & SYNC" (app 1.4.0): what a phone on its own sees
/// (one tile, and nothing of the sync running), the main device's page,
/// and the page of a phone that follows it.
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late FakeSyncPlatform platform;
  final restarts = <(AppDatabase, AppRestartNotice?)>[];

  setUp(() async {
    database = await openTestDb();
    platform = FakeSyncPlatform()
      ..info = const LanNetworkInfo(
        wifi: true,
        addresses: ['192.168.1.20'],
        model: 'Samsung SM-A546B',
      );
    restarts.clear();
  });

  tearDown(() async {
    FeatureGate.reset();
    DeviceGate.reset();
    await database.close();
  });

  final en = syncTexts('en');

  /// What every test of these pages overrides: the app's version and the
  /// start-over, which is only written down.
  List<Override> shell([List<Override> more = const []]) => [
        appVersionProvider.overrideWithValue(() async => '1.4.0+9'),
        appRestartProvider.overrideWithValue((db, notice) async {
          restarts.add((db, notice));
        }),
        ...more,
      ];

  Future<DeviceIdentity> identity(WidgetTester tester) => onDb(
        tester,
        () async => (await SyncRepository(database.db).identity())!,
      );

  Future<List<ShopDevice>> devices(WidgetTester tester) =>
      onDb(tester, () => DeviceRepository(database.db).devices());

  Future<void> tap(WidgetTester tester, String key) async {
    await reach(tester, syncKey(key));
    await tester.tap(syncKey(key));
    await animated(tester);
  }

  /// Scrolls the settings list to its end, so that a lazily built tile at
  /// the bottom exists if it is there at all.
  Future<void> toBottom(WidgetTester tester) async {
    final list = find.byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    );
    for (var i = 0; i < 60; i++) {
      final position = tester.state<ScrollableState>(list.first).position;
      if (position.pixels >= position.maxScrollExtent) break;
      position.jumpTo(
        (position.pixels + 600).clamp(0, position.maxScrollExtent).toDouble(),
      );
      await settle(tester, 4);
    }
  }

  group('a phone on its own', () {
    syncTest('the settings show exactly one new tile, and nothing of the '
        'sync runs: no runtime, no call to the phone', (tester) async {
      final container = await pumpSync(
        tester,
        database,
        const SettingsScreen(),
        platform: platform,
        // As in the app's own scope: the sync is allowed to run — and
        // still does not, on a phone that never paired.
        overrides: shell([syncOnProvider.overrideWithValue(true)]),
      );
      await toBottom(tester);

      expect(syncKey('setting-devices'), findsOneWidget);
      expect(find.text(en.syncDevicesTitle), findsOneWidget);
      expect(find.text(en.syncTileAlone), findsOneWidget);
      // Last before "About", where every setting a shop knows stays put.
      expect(
        tester.getTopLeft(syncKey('setting-devices')).dy,
        lessThan(tester.getTopLeft(find.text('About Souqi')).dy),
      );
      // Nothing else of several devices is on the page.
      expect(find.textContaining('main device'), findsNothing);
      expect(find.byType(DevicesSettingsTile), findsOneWidget);

      expect(container.read(syncRuntimeProvider), isNull);
      expect(container.read(hubRuntimeProvider), isNull);
      expect(container.read(clientRuntimeProvider), isNull);
      // Listened to, as the chip above the app does: a stream nobody
      // listens to says nothing.
      final status = container.listen(syncStatusProvider, (_, _) {});
      addTearDown(status.close);
      await settle(tester);
      expect(container.read(syncStatusProvider).value?.role,
          DeviceRole.standalone);
      expect(container.read(syncStatusProvider).value?.phase, SyncPhase.off);
      expect(platform.calls, isEmpty);
    });

    syncTest('not in demo mode: the demo is a device that is thrown away',
        (tester) async {
      await pumpSync(
        tester,
        database,
        const SettingsScreen(),
        overrides: shell([demoModeProvider.overrideWithValue(true)]),
      );
      await toBottom(tester);
      expect(syncKey('setting-devices'), findsNothing);
    });

    syncTest('the tile opens the page: what several devices are, the '
        'sentence about the network, and the two ways in — without a call '
        'to the phone', (tester) async {
      await pumpSync(
        tester,
        database,
        const SettingsScreen(),
        platform: platform,
        overrides: shell(),
      );
      await toBottom(tester);
      await tester.tap(syncKey('setting-devices'));
      await animated(tester);

      expect(find.byType(DevicesScreen), findsOneWidget);
      expect(syncKey('sync-alone'), findsOneWidget);
      expect(find.text(en.syncAloneIntro), findsOneWidget);
      expect(
        find.text('Souqi only talks to devices in your shop; it never '
            'connects to the internet.'),
        findsOneWidget,
      );
      expect(syncKey('sync-make-hub'), findsOneWidget);
      expect(syncKey('sync-join'), findsOneWidget);
      expect(platform.calls, isEmpty);
    });

    syncTest('"Join a shop" opens the join page', (tester) async {
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: shell());
      await tap(tester, 'sync-join');
      expect(find.byType(JoinShopScreen), findsOneWidget);
    });

    syncTest('making it the main device: asked first; then the database '
        'says "hub", the phone is the first device of its list, and the '
        'app starts over on the same data', (tester) async {
      await onDb(tester, () async {
        await SyncRepository(database.db).setDeviceName('Front counter');
        return true;
      });
      await pumpSync(tester, database, const DevicesScreen(),
          platform: platform, overrides: shell());

      await tap(tester, 'sync-make-hub');
      expect(syncKey('sync-make-hub-dialog'), findsOneWidget);
      expect(find.text(en.syncMakeHubConfirmText), findsOneWidget);
      // Cancel keeps the phone on its own.
      await tap(tester, 'sync-confirm-cancel');
      expect((await identity(tester)).role, DeviceRole.standalone);
      expect(restarts, isEmpty);

      await tap(tester, 'sync-make-hub');
      await tap(tester, 'sync-confirm-yes');
      await settle(tester, 30);

      final own = await identity(tester);
      expect(own.role, DeviceRole.hub);
      expect(own.shopId, hasLength(16));
      final list = await devices(tester);
      expect(list, hasLength(1));
      expect(list.single.isHub, isTrue);
      expect(list.single.name, 'Front counter');
      expect(list.single.model, 'Samsung SM-A546B');
      expect(list.single.appVersion, '1.4.0+9');
      expect(restarts, hasLength(1));
      expect(identical(restarts.single.$1, database), isTrue);
      expect(restarts.single.$2, isNull);
      // The page follows the database.
      expect(syncKey('sync-hub'), findsOneWidget);
    });

    syncTest('a license for one device cannot: it is said why, nothing is '
        'asked of the phone and nothing changes', (tester) async {
      await pumpSync(
        tester,
        database,
        const DevicesScreen(),
        platform: platform,
        overrides: shell([licenseFor(1)]),
      );
      await tap(tester, 'sync-make-hub');

      expect(syncKey('sync-one-device-dialog'), findsOneWidget);
      expect(find.text(en.syncOneDeviceText), findsOneWidget);
      expect(syncKey('sync-make-hub-dialog'), findsNothing);
      await tap(tester, 'sync-message-ok');

      expect((await identity(tester)).role, DeviceRole.standalone);
      expect(await devices(tester), isEmpty);
      expect(restarts, isEmpty);
      expect(platform.calls, isEmpty);
    });

    syncTest('the phone does not allow the shop\'s Wi-Fi: said, and the '
        'phone stays on its own', (tester) async {
      platform
        ..permission = LocalNetworkPermission.denied
        ..grantOnRequest = false;
      await pumpSync(tester, database, const DevicesScreen(),
          platform: platform, overrides: shell());
      await tap(tester, 'sync-make-hub');
      await tap(tester, 'sync-confirm-yes');
      await settle(tester, 20);

      expect(find.text(en.syncNeedsLocalNetwork), findsOneWidget);
      expect(platform.permissionRequests, 1);
      expect((await identity(tester)).role, DeviceRole.standalone);
      expect(restarts, isEmpty);
    });
  });

  group('the main device', () {
    late FakeSyncState state;
    late FakeHub hub;
    late int counter2;

    const listening = SyncStatus(
      role: DeviceRole.hub,
      phase: SyncPhase.upToDate,
      addresses: ['192.168.1.20'],
      port: 48621,
      connected: 1,
    );

    setUp(() async {
      await makeHub(database);
      counter2 = (await admit(database, pairRequest())).deviceNo;
      // Seen five minutes ago.
      await database.db.update(
        'sync_peers',
        {
          'last_seen_at': syncNow
              .subtract(const Duration(minutes: 5))
              .toUtc()
              .millisecondsSinceEpoch,
        },
        where: 'device_no = ?',
        whereArgs: [counter2],
      );
      state = FakeSyncState(listening);
      hub = FakeHub(database, state);
    });

    tearDown(() => state.close());

    List<Override> running([List<Override> more = const []]) => shell([
          state.override,
          hubRuntimeProvider.overrideWith((ref) => hub),
          ...more,
        ]);

    syncTest('where it listens, who is connected, the seats, and every '
        'device with its name, number, prefix, version and last visit',
        (tester) async {
      // A third phone that was removed again.
      final gone = await onDb(tester, () async {
        final grant = await admit(
          database,
          pairRequest(installId: 'install-old', name: 'Old phone', model: ''),
        );
        await DeviceRepository(database.db).revoke(grant.deviceNo);
        return grant.deviceNo;
      });
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running([licenseFor(5)]));

      expect(syncKey('sync-hub'), findsOneWidget);
      expect(find.text(en.syncTileHub), findsOneWidget);
      expect(find.text(en.syncHubListening('192.168.1.20')), findsOneWidget);
      expect(find.text(en.syncHubConnected(1)), findsOneWidget);
      expect(find.text('Devices in use: 2 of 5'), findsOneWidget);

      Finder inRow(int deviceNo, String text) => find.descendant(
            of: syncKey('sync-device-$deviceNo'),
            matching: find.textContaining(text),
          );
      final own = await identity(tester);
      // The main device itself: both badges, no visit, nothing to remove.
      expect(inRow(own.deviceNo, 'Main'), findsWidgets);
      expect(inRow(own.deviceNo, en.syncMainDevice), findsOneWidget);
      expect(inRow(own.deviceNo, en.syncThisDevice), findsOneWidget);
      expect(inRow(own.deviceNo, 'Souqi 1.4.0+9'), findsOneWidget);
      expect(syncKey('sync-remove-${own.deviceNo}'), findsNothing);
      // The phone that follows it.
      expect(inRow(counter2, 'Counter 2'), findsOneWidget);
      expect(inRow(counter2, 'Device $counter2'), findsOneWidget);
      expect(inRow(counter2, 'Prefix B'), findsOneWidget);
      expect(inRow(counter2, 'Samsung SM-A145F'), findsOneWidget);
      expect(inRow(counter2, 'Last seen 5 minutes ago'), findsOneWidget);
      // It came, but never said what it still holds (an older Souqi).
      expect(inRow(counter2, en.syncUpDeviceUnknown), findsOneWidget);
      expect(en.syncUpDeviceUnknown, contains('update Souqi'));
      expect(inRow(counter2, en.syncThisDevice), findsNothing);
      expect(syncKey('sync-remove-$counter2'), findsOneWidget);
      // The removed one: said so, and nothing more to remove.
      expect(inRow(gone, 'Old phone'), findsOneWidget);
      expect(inRow(gone, en.syncDeviceRemoved), findsOneWidget);
      expect(syncKey('sync-remove-$gone'), findsNothing);

      // The hint about keeping the main device reachable.
      await reach(tester, find.text(en.syncKeepReachableTitle));
      expect(find.text(en.syncKeepReachableText), findsOneWidget);

      // "Add a device" opens the code.
      final add = tester.widget<FilledButton>(syncKey('sync-add-device'));
      expect(add.onPressed, isNotNull);
      expect(syncKey('sync-add-blocked'), findsNothing);
      await tap(tester, 'sync-add-device');
      expect(find.byType(AddDeviceScreen), findsOneWidget);
      expect(hub.opened, 1);
    });

    syncTest('without Wi-Fi it says what to do, and no device can be added',
        (tester) async {
      state.status = const SyncStatus(
        role: DeviceRole.hub,
        phase: SyncPhase.offline,
      );
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running());

      expect(find.text(en.syncHubNoWifi), findsOneWidget);
      expect(
        tester.widget<FilledButton>(syncKey('sync-add-device')).onPressed,
        isNull,
      );
      expect(find.text(en.syncAddNeedsWifi), findsOneWidget);

      // The Wi-Fi is back: the page follows.
      state.set(listening);
      await settle(tester);
      expect(find.text(en.syncHubNoWifi), findsNothing);
      expect(
        tester.widget<FilledButton>(syncKey('sync-add-device')).onPressed,
        isNotNull,
      );
    });

    syncTest('every seat of the license used: no device can be added, and '
        'it says why', (tester) async {
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running([licenseFor(2)]));
      expect(find.text('Devices in use: 2 of 2'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(syncKey('sync-add-device')).onPressed,
        isNull,
      );
      expect(find.text(en.syncSeatsFull), findsOneWidget);
    });

    syncTest('the sync did not start: the page says so instead of "no '
        'Wi-Fi"', (tester) async {
      // No running sync in this scope at all.
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: shell());
      expect(syncKey('sync-hub'), findsOneWidget);
      expect(find.text(en.syncNotRunning), findsWidgets);
      expect(
        tester.widget<FilledButton>(syncKey('sync-add-device')).onPressed,
        isNull,
      );
    });

    // ---- App 1.4b: what a device still holds ------------------------------

    Finder row(int deviceNo, String text) => find.descendant(
          of: syncKey('sync-device-$deviceNo'),
          matching: find.text(text),
        );

    /// The lines of the audit log that say work was lost, as (device, count).
    Future<List<(Object?, Object?)>> lost(WidgetTester tester) => onDb(
          tester,
          () async => [
            for (final line in await database.db.query(
              'audit_log',
              where: 'action = ?',
              whereArgs: ['DEVICE_UNSENT_LOST'],
            ))
              (
                (jsonDecode(line['details']! as String) as Map)['device_no'],
                (jsonDecode(line['details']! as String) as Map)['count'],
              ),
          ],
        );

    syncTest('every device says when it last synced and what it still has '
        'to upload — and the list follows the sync', (tester) async {
      await onDb(tester, () async {
        await deviceSaid(
          database,
          counter2,
          pending: 3,
          syncAt: syncNow.subtract(const Duration(minutes: 7)),
        );
        return true;
      });
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running([licenseFor(5)]));

      expect(
        row(counter2, 'Last synced 7 minutes ago (today 14:23)'),
        findsOneWidget,
      );
      expect(row(counter2, '3 waiting to upload'), findsOneWidget);
      expect(syncKey('sync-device-held-$counter2'), findsNothing);
      // The main device does not upload to itself.
      final own = await identity(tester);
      expect(syncKey('sync-device-uploads-${own.deviceNo}'), findsNothing);
      expect(syncKey('sync-device-last-${own.deviceNo}'), findsNothing);

      // It sent everything — but two rows of it arrived before the rows
      // they belong to.
      await onDb(tester, () async {
        await deviceSaid(
          database,
          counter2,
          pending: 0,
          syncAt: syncNow.subtract(const Duration(minutes: 1)),
          held: 2,
        );
        return true;
      });
      hub.bump();
      await settle(tester);
      expect(
        row(counter2, 'Last synced 1 minute ago (today 14:29)'),
        findsOneWidget,
      );
      expect(row(counter2, 'Everything uploaded'), findsOneWidget);
      expect(
        row(counter2, '2 records arrived incomplete and wait for the rest'),
        findsOneWidget,
      );

      // One record left.
      await onDb(tester, () async {
        await deviceSaid(database, counter2, pending: 1, syncAt: syncNow);
        return true;
      });
      hub.bump();
      await settle(tester);
      expect(row(counter2, '1 waiting to upload'), findsOneWidget);
    });

    syncTest('a device that never came says nothing about uploads',
        (tester) async {
      final fresh = await onDb(
        tester,
        () async => (await admit(
          database,
          pairRequest(installId: 'install-fresh', name: 'Fresh'),
        ))
            .deviceNo,
      );
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running([licenseFor(5)]));
      expect(row(fresh, en.syncNeverSeen), findsOneWidget);
      expect(syncKey('sync-device-uploads-$fresh'), findsNothing);
    });

    syncTest('removing a device: it is asked first what it still holds — '
        'the row says "Checking…" while a connected device sends',
        (tester) async {
      hub.sending = Completer<void>();
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running([licenseFor(5)]));

      await reach(tester, syncKey('sync-remove-$counter2'));
      await tester.tap(syncKey('sync-remove-$counter2'));
      await settle(tester);
      expect(hub.asked, [counter2]);
      expect(syncKey('sync-remove-checking-$counter2'), findsOneWidget);
      expect(find.text(en.syncUpChecking), findsOneWidget);
      // Nothing is asked of the owner yet, and nothing else can be started.
      expect(syncKey('sync-remove-dialog'), findsNothing);
      expect(syncKey('sync-remove-unsent-dialog'), findsNothing);
      expect(syncKey('sync-remove-$counter2'), findsNothing);
      expect(
        tester.widget<FilledButton>(syncKey('sync-add-device')).onPressed,
        isNull,
      );
      expect(hub.revoked, isEmpty);

      // It sent everything: the ordinary question.
      hub.sending!.complete();
      await animated(tester);
      expect(syncKey('sync-remove-checking-$counter2'), findsNothing);
      expect(syncKey('sync-remove-dialog'), findsOneWidget);
      await tap(tester, 'sync-confirm-cancel');
      expect(syncKey('sync-remove-$counter2'), findsOneWidget);
      expect(hub.revoked, isEmpty);
    });

    syncTest('removing a device that still holds work: the number first, a '
        'tick in front of the red button — and the audit log keeps the '
        'number', (tester) async {
      hub.uploads = const DeviceUploads(connected: true, pending: 3);
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running([licenseFor(2)]));

      await tap(tester, 'sync-remove-$counter2');
      expect(syncKey('sync-remove-dialog'), findsNothing);
      expect(syncKey('sync-remove-unsent-dialog'), findsOneWidget);
      expect(
        tester.widget<Text>(syncKey('sync-unsent-count')).data,
        // Not lost (app 1.4.3): handed in when it comes back.
        en.handinRemoveUnsent(3, 'Counter 2'),
      );
      expect(
        en.handinRemoveUnsent(3, 'Counter 2'),
        startsWith('3 records on «Counter 2» have not reached the main '
            'device. They are not lost'),
      );
      expect(find.text(en.handinRemoveTick), findsOneWidget);
      // It is connected: nothing about "as of".
      expect(find.textContaining('last heard'), findsNothing);
      expect(find.text(en.handinRemoveText), findsOneWidget);

      // The red button is dead until the owner ticked "I understand".
      FilledButton yes() =>
          tester.widget<FilledButton>(syncKey('sync-unsent-yes'));
      expect(yes().onPressed, isNull);
      await tester.tap(syncKey('sync-unsent-yes'), warnIfMissed: false);
      await animated(tester);
      expect(syncKey('sync-remove-unsent-dialog'), findsOneWidget);
      expect(hub.revoked, isEmpty);

      // Cancel removes nothing.
      await tap(tester, 'sync-unsent-cancel');
      expect(hub.revoked, isEmpty);
      expect(await lost(tester), isEmpty);

      await tap(tester, 'sync-remove-$counter2');
      // A tick does not carry over from the dialog before.
      expect(yes().onPressed, isNull);
      await tap(tester, 'sync-unsent-tick');
      expect(yes().onPressed, isNotNull);
      await tap(tester, 'sync-unsent-yes');
      await settle(tester, 20);

      expect(hub.revoked, [counter2]);
      expect(hub.unsentAtRemoval, [3]);
      expect(await lost(tester), [(counter2, 3)]);
      expect(find.text(en.syncRemovedDone('Counter 2')), findsOneWidget);
      final removed =
          (await devices(tester)).firstWhere((d) => d.deviceNo == counter2);
      expect(removed.isActive, isFalse);
    });

    syncTest('a device that cannot be reached: the number as of when it was '
        'last heard, rows that wait on the main device counted in',
        (tester) async {
      await onDb(tester, () async {
        await deviceSaid(database, counter2, pending: 2, held: 1);
        return true;
      });
      hub.uploads = DeviceUploads(
        connected: false,
        pending: 2,
        waiting: 1,
        lastSeenAt: syncNow.subtract(const Duration(minutes: 5)),
      );
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running([licenseFor(2)]));

      await tap(tester, 'sync-remove-$counter2');
      expect(syncKey('sync-remove-unsent-dialog'), findsOneWidget);
      expect(
        find.text(en.handinRemoveUnsent(3, 'Counter 2')),
        findsOneWidget,
      );
      expect(
        find.text(en.handinRemoveHeard('5 minutes ago')),
        findsOneWidget,
      );

      await tap(tester, 'sync-unsent-tick');
      await tap(tester, 'sync-unsent-yes');
      await settle(tester, 20);
      // What the device said; its waiting rows are counted by the removal.
      expect(hub.unsentAtRemoval, [2]);
      expect(await lost(tester), [(counter2, 3)]);
    });

    syncTest('a device that never said what it holds: "it is not known how '
        'much", and no number is invented', (tester) async {
      hub.uploads = const DeviceUploads(connected: true, pending: null);
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running([licenseFor(2)]));

      await tap(tester, 'sync-remove-$counter2');
      expect(syncKey('sync-remove-unsent-dialog'), findsOneWidget);
      expect(
        tester.widget<Text>(syncKey('sync-unsent-count')).data,
        en.handinRemoveUnknown('Counter 2'),
      );
      expect(en.handinRemoveUnknown('Counter 2'),
          startsWith('It is not known how much'));

      await tap(tester, 'sync-unsent-tick');
      await tap(tester, 'sync-unsent-yes');
      await settle(tester, 20);
      expect(hub.unsentAtRemoval, [null]);
      expect(await lost(tester), isEmpty);
    });

    syncTest('a device that had sent everything but is not here to say so '
        'now: still asked, with when it was last heard', (tester) async {
      hub.uploads = DeviceUploads(
        connected: false,
        pending: 0,
        lastSyncAt: syncNow.subtract(const Duration(days: 3)),
        lastSeenAt: syncNow.subtract(const Duration(days: 4)),
      );
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running([licenseFor(2)]));

      await tap(tester, 'sync-remove-$counter2');
      expect(syncKey('sync-remove-unsent-dialog'), findsOneWidget);
      expect(find.text(en.syncUpRemoveNotHere('Counter 2')), findsOneWidget);
      // The later of the two times it was heard.
      expect(find.text(en.handinRemoveHeard('3 days ago')), findsOneWidget);
    });

    syncTest('removing a device: asked with what it means; then it is out '
        'of the shop, its seat is free and the list says "Removed"',
        (tester) async {
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running([licenseFor(2)]));

      await tap(tester, 'sync-remove-$counter2');
      // It is here and has sent everything: the ordinary question.
      expect(hub.asked, [counter2]);
      expect(syncKey('sync-remove-unsent-dialog'), findsNothing);
      expect(syncKey('sync-remove-dialog'), findsOneWidget);
      expect(find.text(en.syncRemoveConfirmTitle('Counter 2')), findsOneWidget);
      expect(find.text(en.handinRemoveText), findsOneWidget);
      // Cancel removes nothing.
      await tap(tester, 'sync-confirm-cancel');
      expect(hub.revoked, isEmpty);

      await tap(tester, 'sync-remove-$counter2');
      await tap(tester, 'sync-confirm-yes');
      await settle(tester, 20);

      expect(hub.revoked, [counter2]);
      expect(hub.unsentAtRemoval, [0]);
      expect(await lost(tester), isEmpty);
      final removed =
          (await devices(tester)).firstWhere((d) => d.deviceNo == counter2);
      expect(removed.isActive, isFalse);
      expect(find.text(en.syncRemovedDone('Counter 2')), findsOneWidget);
      expect(find.text('Devices in use: 1 of 2'), findsOneWidget);
      expect(
        find.descendant(
          of: syncKey('sync-device-$counter2'),
          matching: find.text(en.syncDeviceRemoved),
        ),
        findsOneWidget,
      );
      expect(syncKey('sync-remove-$counter2'), findsNothing);
      // The seat is free: a device can be added again.
      expect(
        tester.widget<FilledButton>(syncKey('sync-add-device')).onPressed,
        isNotNull,
      );
    });

    syncTest('a distributor\'s phone (2.0.7): the owner is asked with what it '
        'means; then the device says so, cannot become the main device, and '
        'the way back is there', (tester) async {
      FeatureGate.switchOn([Feature.inventory, Feature.multiLocation]);
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: shell());
      expect(syncKey('hubm-move-$counter2'), findsOneWidget);
      expect(syncKey('field-badge-$counter2'), findsNothing);

      await tap(tester, 'field-make-$counter2');
      expect(syncKey('field-dialog'), findsOneWidget);
      expect(find.text(en.fieldMakeTitle('Counter 2')), findsOneWidget);
      expect(find.text(en.fieldMakeText), findsOneWidget);
      await tap(tester, 'sync-confirm-cancel');
      expect((await devices(tester)).any((d) => d.isField), isFalse);

      await tap(tester, 'field-make-$counter2');
      await tap(tester, 'sync-confirm-yes');
      await settle(tester, 20);
      expect(
        [for (final d in await devices(tester)) if (d.isField) d.deviceNo],
        [counter2],
      );
      expect(syncKey('field-badge-$counter2'), findsOneWidget);
      expect(syncKey('hubm-move-$counter2'), findsNothing);

      await tap(tester, 'field-stop-$counter2');
      expect(find.text(en.fieldStopText), findsOneWidget);
      await tap(tester, 'sync-confirm-yes');
      await settle(tester, 20);
      expect((await devices(tester)).any((d) => d.isField), isFalse);
    });

    syncTest('a shop with one place, and ordinary devices: nothing about '
        'distributors', (tester) async {
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running());
      expect(syncKey('field-make-$counter2'), findsNothing);
      expect(find.text(en.fieldMakeButton), findsNothing);
    });

    syncTest('removing a device while the sync is not running changes the '
        'list all the same — after the question about what it last said',
        (tester) async {
      await onDb(tester, () async {
        await deviceSaid(
          database,
          counter2,
          pending: 4,
          syncAt: syncNow.subtract(const Duration(hours: 2)),
        );
        return true;
      });
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: shell());
      await tap(tester, 'sync-remove-$counter2');
      // Nobody to ask: what it last said, as of then.
      expect(syncKey('sync-remove-dialog'), findsNothing);
      expect(syncKey('sync-remove-unsent-dialog'), findsOneWidget);
      expect(
        find.text(en.handinRemoveUnsent(4, 'Counter 2')),
        findsOneWidget,
      );
      // Heard five minutes ago (its last visit is later than its last sync).
      expect(find.text(en.handinRemoveHeard('5 minutes ago')), findsOneWidget);
      await tap(tester, 'sync-unsent-tick');
      await tap(tester, 'sync-unsent-yes');
      await settle(tester, 20);
      final removed =
          (await devices(tester)).firstWhere((d) => d.deviceNo == counter2);
      expect(removed.isActive, isFalse);
      expect(await lost(tester), [(counter2, 4)]);
    });

    syncTest('"Stop sharing" is refused while another device is in the '
        'shop — and works once it was removed', (tester) async {
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running());

      await tap(tester, 'sync-stop-sharing');
      expect(syncKey('sync-stop-blocked-dialog'), findsOneWidget);
      expect(find.text(en.syncStopBlockedText(1)), findsOneWidget);
      expect(syncKey('sync-stop-dialog'), findsNothing);
      await tap(tester, 'sync-message-ok');
      expect((await identity(tester)).role, DeviceRole.hub);
      expect(restarts, isEmpty);

      await onDb(tester, () => hub.revoke(counter2));
      await settle(tester);
      await tap(tester, 'sync-stop-sharing');
      expect(syncKey('sync-stop-dialog'), findsOneWidget);
      expect(find.text(en.syncStopConfirmText), findsOneWidget);
      await tap(tester, 'sync-confirm-yes');
      await settle(tester, 30);

      final own = await identity(tester);
      expect(own.role, DeviceRole.standalone);
      expect(own.shopId, isNull);
      expect(await devices(tester), isEmpty);
      expect(restarts, hasLength(1));
      expect(identical(restarts.single.$1, database), isTrue);
      expect(restarts.single.$2, isNull);
      // A phone on its own again.
      expect(syncKey('sync-alone'), findsOneWidget);
    });
  });

  group('a phone of a shop', () {
    late FakeSyncState state;
    late FakeClient client;

    final synced = SyncStatus(
      role: DeviceRole.client,
      phase: SyncPhase.upToDate,
      hubName: 'Main',
      hubAddress: '192.168.1.20:48621',
      lastSyncAt: syncNow.subtract(const Duration(minutes: 3)),
    );

    setUp(() async {
      await makeClient(database);
      state = FakeSyncState(synced);
      client = FakeClient();
    });

    tearDown(() => state.close());

    List<Override> running() => shell([
          state.override,
          clientRuntimeProvider.overrideWith((ref) => client),
        ]);

    syncTest('a distributor\'s phone says what it holds (2.0.7), and cannot be '
        'made the main device', (tester) async {
      await onDb(tester, () async {
        await database.db.update('local_state', {'field_copy': 1});
        return true;
      });
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running());
      await reach(tester, syncKey('field-note'));
      expect(find.text(en.fieldNote), findsOneWidget);
      await reach(tester, syncKey('hubm-promote'));
      expect(find.text(en.fieldNoPromote), findsOneWidget);
      expect(
        tester.widget<OutlinedButton>(syncKey('hubm-promote')).onPressed,
        isNull,
      );
    });

    syncTest('the main device, its address, the state and the last sync; '
        '"Sync now" asks the running sync', (tester) async {
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running());

      expect(syncKey('sync-client'), findsOneWidget);
      expect(find.text('Main device: Main'), findsOneWidget);
      expect(find.text('Address: 192.168.1.20:48621'), findsOneWidget);
      expect(find.text(en.syncStateUpToDate), findsOneWidget);
      expect(
        find.text('Last synced 3 minutes ago (today 14:27)'),
        findsOneWidget,
      );
      expect(syncKey('sync-status-waiting'), findsNothing);
      // Nothing of this phone waits to go up (the database says so).
      expect(find.text('Everything is on the main device'), findsOneWidget);
      expect(syncKey('sync-status-uploaded'), findsNothing);

      await tap(tester, 'sync-now');
      expect(client.syncNows, 1);
    });

    syncTest('"check everything against the main device" asks over the open '
        'connection and says what it found — offline it asks nobody',
        (tester) async {
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running());
      expect(find.text(en.reconCheckHint), findsOneWidget);

      await tap(tester, 'sync-check-everything');
      await settle(tester, 4);
      expect(client.checks, 1);
      expect(find.text(en.reconCheckSame), findsOneWidget);

      client.checkResult =
          const ReconcileResult(mode: 'same', down: 2, removed: 1);
      await tap(tester, 'sync-check-everything');
      await settle(tester, 4);
      expect(client.checks, 2);
      expect(find.text(en.reconCheckDone('3')), findsOneWidget);

      client.connected = false;
      await tap(tester, 'sync-check-everything');
      await settle(tester, 4);
      expect(client.checks, 2);
      expect(find.text(en.reconCheckNotConnected), findsOneWidget);
    });

    syncTest('every state has its sentence', (tester) async {
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running());
      String shown() =>
          tester.widget<Text>(syncKey('sync-status-state')).data!;

      for (final (phase, text) in [
        (SyncPhase.off, en.syncNotRunning),
        (SyncPhase.searching, en.syncStateSearching),
        (SyncPhase.connecting, en.syncStateConnecting),
        (SyncPhase.syncing, en.syncStateSyncing),
        (SyncPhase.upToDate, en.syncStateUpToDate),
        (SyncPhase.offline, en.syncStateOffline),
      ]) {
        state.set(synced.copyWith(phase: phase));
        await settle(tester, 4);
        expect(shown(), text, reason: phase.name);
      }

      // Rows of the main device that could not be written yet.
      state.set(synced.copyWith(waiting: 3));
      await settle(tester, 4);
      expect(find.text(en.syncWaitingRows(3)), findsOneWidget);

      // Never synced.
      state.set(const SyncStatus(
        role: DeviceRole.client,
        phase: SyncPhase.searching,
      ));
      await settle(tester, 4);
      expect(find.text(en.syncNeverSynced), findsOneWidget);
      // No name yet: still "the main device".
      expect(find.text(en.syncMainDevice), findsOneWidget);
    });

    syncTest('every problem says what happened and the way out — also '
        'while the main device is being asked again', (tester) async {
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running());
      String shown() =>
          tester.widget<Text>(syncKey('sync-status-state')).data!;

      for (final (problem, text) in [
        (SyncProblem.removed, en.syncProblemRemoved),
        (SyncProblem.notKnown, en.syncProblemNotKnown),
        (SyncProblem.updateNeeded, en.syncProblemUpdate),
      ]) {
        for (final phase in [SyncPhase.problem, SyncPhase.searching]) {
          state.set(synced.copyWith(phase: phase, problem: problem));
          await settle(tester, 4);
          expect(shown(), text, reason: '${problem.name} ${phase.name}');
          expect(
            find.text(en.syncProblemRechecking),
            phase == SyncPhase.searching ? findsOneWidget : findsNothing,
          );
          // "Sync now" stays there in every state.
          expect(syncKey('sync-now'), findsOneWidget);
          // Out and in again is the button that stands out — except where
          // an update is the way on.
          final leave = tester.widget<ButtonStyleButton>(syncKey('sync-leave'));
          expect(
            leave is FilledButton,
            problem != SyncProblem.updateNeeded,
            reason: problem.name,
          );
        }
      }
      for (final text in [
        en.syncProblemRemoved,
        en.syncProblemNotKnown,
      ]) {
        expect(text, contains('eave the shop'));
        expect(text, contains('join again'));
      }
      expect(en.syncProblemUpdate, contains('Update Souqi'));

      // The main device greeted it again: the problem is gone.
      state.set(synced);
      await settle(tester, 4);
      expect(shown(), en.syncStateUpToDate);

      // Away longer than the main device keeps its log (app 1.4.3): no
      // problem — it compares everything with the main device, and says so.
      state.set(synced.copyWith(phase: SyncPhase.syncing, checking: true));
      await settle(tester, 4);
      expect(shown(), en.reconStateChecking);
    });

    syncTest('without a running sync "Sync now" says that it is not running',
        (tester) async {
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: shell());
      expect(find.text(en.syncNotRunning), findsOneWidget);
      await tap(tester, 'sync-now');
      expect(find.text(en.syncNotRunning), findsNWidgets(2));
    });

    syncTest('leaving the shop: said plainly what it means; then the phone '
        'is on its own again and the app starts over on the same data',
        (tester) async {
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running());

      await tap(tester, 'sync-leave');
      expect(syncKey('sync-leave-dialog'), findsOneWidget);
      final text = en.syncLeaveConfirmText;
      expect(find.text(text), findsOneWidget);
      expect(text, contains('keeps the copy of the shop it has now'));
      expect(text, contains('the sales it made'));
      expect(text, contains('a phone on its own again'));
      expect(text, contains('no longer gets changes'));
      // Cancel: still a phone of the shop.
      await tap(tester, 'sync-confirm-cancel');
      expect((await identity(tester)).role, DeviceRole.client);

      await tap(tester, 'sync-leave');
      await tap(tester, 'sync-confirm-yes');
      await settle(tester, 30);

      final own = await identity(tester);
      expect(own.role, DeviceRole.standalone);
      expect(own.shopId, isNull);
      expect(restarts, hasLength(1));
      expect(identical(restarts.single.$1, database), isTrue);
      expect(restarts.single.$2, isNull);
      expect(syncKey('sync-alone'), findsOneWidget);
    });

    // ---- App 1.4b: work the main device has not got ------------------------

    /// The numbers the audit log holds of work that was lost.
    Future<List<Object?>> lost(WidgetTester tester) => onDb(
          tester,
          () async => [
            for (final line in await database.db.query(
              'audit_log',
              where: 'action = ?',
              whereArgs: ['DEVICE_UNSENT_LOST'],
            ))
              (jsonDecode(line['details']! as String) as Map)['count'],
          ],
        );

    String unsentText(WidgetTester tester) =>
        tester.widget<Text>(syncKey('sync-leave-unsent')).data!;

    syncTest('the card says what waits to be uploaded — also while the main '
        'device cannot be reached', (tester) async {
      await onDb(tester, () async {
        await unsentWork(database, 3);
        return true;
      });
      state.status = synced.copyWith(phase: SyncPhase.offline, pending: 3);
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running());
      expect(find.text('Waiting to upload: 3'), findsOneWidget);
      expect(find.text(en.syncUpAllOnHub), findsNothing);
      // The line about what came down is still there.
      expect(syncKey('sync-status-last'), findsOneWidget);
    });

    syncTest('leaving with work the main device has not got is blocked: the '
        'number, "Sync now", counted again as the sync moves — and an '
        'ordinary leave once everything arrived', (tester) async {
      await onDb(tester, () async {
        await unsentWork(database, 3);
        return true;
      });
      state.status = synced.copyWith(phase: SyncPhase.offline, pending: 3);
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running());

      await tap(tester, 'sync-leave');
      expect(syncKey('sync-leave-dialog'), findsNothing);
      expect(syncKey('sync-leave-blocked-dialog'), findsOneWidget);
      expect(find.text(en.syncUpLeaveBlockedTitle), findsOneWidget);
      expect(
        unsentText(tester),
        '3 records have not reached the main device yet. If this phone '
        'leaves the shop now, they will not be in the shop\'s books.',
      );
      expect(find.text(en.syncUpLeaveHow), findsOneWidget);
      // How the sync is doing, so that "Sync now" is not tapped in vain.
      expect(
        tester.widget<Text>(syncKey('sync-leave-state')).data,
        en.syncStateOffline,
      );
      // No way through without the tick.
      expect(
        tester.widget<FilledButton>(syncKey('sync-leave-anyway')).onPressed,
        isNull,
      );
      await tester.tap(syncKey('sync-leave-anyway'), warnIfMissed: false);
      await animated(tester);
      expect(syncKey('sync-leave-blocked-dialog'), findsOneWidget);

      // "Sync now" asks the running sync, and the phone stays in its shop.
      await tap(tester, 'sync-leave-sync-now');
      expect(client.syncNows, 1);
      expect(syncKey('sync-leave-blocked-dialog'), findsOneWidget);
      expect((await identity(tester)).role, DeviceRole.client);

      // One record went up: counted again, in the database.
      await onDb(tester, () async {
        await database.db.rawDelete(
          'DELETE FROM change_log WHERE seq = '
          '(SELECT MIN(seq) FROM change_log)',
        );
        return true;
      });
      state.set(synced.copyWith(phase: SyncPhase.syncing, pending: 2));
      await settle(tester);
      expect(unsentText(tester), en.syncUpLeaveUnsent(2));
      expect(
        tester.widget<Text>(syncKey('sync-leave-state')).data,
        en.syncStateSyncing,
      );

      // Everything arrived: the ordinary question, in the same dialog.
      await onDb(tester, () async {
        await allSent(database);
        return true;
      });
      state.set(synced);
      await settle(tester);
      expect(syncKey('sync-leave-all-sent'), findsOneWidget);
      expect(find.text(en.syncUpLeaveAllSent), findsOneWidget);
      expect(find.text(en.syncLeaveConfirmText), findsOneWidget);
      expect(syncKey('sync-leave-anyway'), findsNothing);
      expect(syncKey('sync-unsent-tick'), findsNothing);
      expect(restarts, isEmpty);

      await tap(tester, 'sync-leave-yes');
      await settle(tester, 30);
      expect((await identity(tester)).role, DeviceRole.standalone);
      expect(restarts, hasLength(1));
      // Nothing was lost, so nothing says so.
      expect(await lost(tester), isEmpty);
    });

    syncTest('leaving all the same is the Owner\'s decision: a tick, then '
        'the PIN — and the audit log keeps the number', (tester) async {
      await onDb(tester, () async {
        await PinRepository(SettingsRepository(database.db)).set('2580');
        // The PIN itself reached the main device long ago; three records
        // made since did not.
        await allSent(database);
        await unsentWork(database, 3);
        return true;
      });
      // Removed on the main device: nothing of it will ever go up.
      state.status = synced.copyWith(
        phase: SyncPhase.problem,
        problem: SyncProblem.removed,
        pending: 3,
      );
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running());

      Future<void> leaveAnyway() async {
        await tap(tester, 'sync-leave');
        expect(syncKey('sync-leave-blocked-dialog'), findsOneWidget);
        await tap(tester, 'sync-unsent-tick');
        await tap(tester, 'sync-leave-anyway');
        await until(
          tester,
          () => syncShown('pin-entry-dialog'),
          what: 'the PIN',
        );
        await animated(tester);
      }

      await leaveAnyway();
      expect(find.text(en.syncUpLeavePinReason), findsOneWidget);
      // Nothing happened yet.
      expect((await identity(tester)).role, DeviceRole.client);

      // Whoever holds the phone does not know the PIN: it stays in its shop.
      await tester.tap(
        find.descendant(
          of: syncKey('pin-entry-dialog'),
          matching: find.text(en.cancel),
        ),
      );
      await animated(tester);
      expect((await identity(tester)).role, DeviceRole.client);
      expect(restarts, isEmpty);
      expect(await lost(tester), isEmpty);
      expect(
        await onDb(
          tester,
          () async => (await SyncRepository(database.db).pendingUploads())
              .records,
        ),
        3,
      );

      // The Owner.
      await leaveAnyway();
      await tester.enterText(syncKey('pin-entry-field'), '2580');
      await tester.tap(syncKey('pin-entry-ok'));
      await until(tester, () => restarts.isNotEmpty, what: 'the leave');

      expect((await identity(tester)).role, DeviceRole.standalone);
      expect(restarts, hasLength(1));
      expect(await lost(tester), [3]);
      expect(syncKey('sync-alone'), findsOneWidget);
    });

    syncTest('a shop without a PIN: the tick is asked all the same, and the '
        'number is kept', (tester) async {
      await onDb(tester, () async {
        await unsentWork(database, 2);
        return true;
      });
      state.status = synced.copyWith(phase: SyncPhase.offline, pending: 2);
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running());

      await tap(tester, 'sync-leave');
      await tap(tester, 'sync-unsent-tick');
      await tap(tester, 'sync-leave-anyway');
      await until(tester, () => restarts.isNotEmpty, what: 'the leave');

      expect(syncShown('pin-entry-dialog'), isFalse);
      expect((await identity(tester)).role, DeviceRole.standalone);
      expect(await lost(tester), [2]);
    });

    syncTest('something made between the question and the answer: the '
        'phone does not leave, and the count is in front of the owner',
        (tester) async {
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: running());

      await tap(tester, 'sync-leave');
      expect(syncKey('sync-leave-dialog'), findsOneWidget);
      // A sale at the counter while the question is open.
      await onDb(tester, () async {
        await unsentWork(database, 1);
        return true;
      });
      await tap(tester, 'sync-confirm-yes');
      await animated(tester);

      expect(syncKey('sync-leave-blocked-dialog'), findsOneWidget);
      expect(unsentText(tester), en.syncUpLeaveUnsent(1));
      expect(unsentText(tester), startsWith('1 record has not reached'));
      expect((await identity(tester)).role, DeviceRole.client);
      expect(restarts, isEmpty);
      await tap(tester, 'sync-leave-cancel');
      expect(syncKey('sync-leave-blocked-dialog'), findsNothing);
      expect((await identity(tester)).role, DeviceRole.client);
    });
  });

  group('the sentence about the network', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('souqi_sync_about');
      PackageInfo.setMockInitialValues(
        appName: 'Souqi',
        packageName: 'com.souqi.souqi',
        version: '1.4.0',
        buildNumber: '9',
        buildSignature: '',
      );
    });

    tearDown(() async {
      try {
        await temp.delete(recursive: true);
      } on FileSystemException {
        // Windows may still hold a handle for a moment.
      }
    });

    for (final (locale, sentence) in const [
      (
        'en',
        'Souqi only talks to devices in your shop; it never connects to the '
            'internet.',
      ),
      (
        'ar',
        'سوقي يتواصل فقط مع الأجهزة الموجودة في محلك، ولا يتصل بالإنترنت '
            'أبداً.',
      ),
      (
        'tr',
        'Souqi yalnızca dükkânınızdaki cihazlarla konuşur; internete asla '
            'bağlanmaz.',
      ),
    ]) {
      syncTest('is in "About" on a phone that never paired ($locale)',
          (tester) async {
        await pumpSync(
          tester,
          database,
          const AboutScreen(showDeveloperTools: false),
          locale: locale,
          size: const Size(600, 3000),
          platform: platform,
          overrides: [
            outputDirectoryProvider.overrideWithValue(
              () async => Directory(p.join(temp.path, 'share')).create(),
            ),
            errorLogDirectoryProvider.overrideWithValue(
              () async => Directory(p.join(temp.path, 'logs')),
            ),
          ],
        );
        expect(syncTexts(locale).syncLanOnlyNote, sentence);
        expect(find.text(sentence), findsOneWidget);
        expect(platform.calls, isEmpty);
      });
    }
  });
}
