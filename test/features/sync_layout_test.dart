import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/sync/sync_platform.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/shop_joiner.dart' show JoinStep;
import 'package:souqi/data/sync/sync_runtime.dart';
import 'package:souqi/features/backup/restart_notice.dart';
import 'package:souqi/features/settings/settings_screen.dart';
import 'package:souqi/features/sync/add_device_screen.dart';
import 'package:souqi/features/sync/devices_screen.dart';
import 'package:souqi/features/sync/join_shop_screen.dart';
import 'package:souqi/features/sync/left_shop_notice.dart';
import 'package:souqi/features/sync/sync_dialogs.dart';
import 'package:souqi/features/sync/sync_providers.dart';
import 'package:souqi/features/sync/sync_text.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'sync_test_kit.dart';
import 'turkish_test_kit.dart' show loadAppFonts;

/// EVERY SCREEN, DIALOG AND SHEET OF "DEVICES & SYNC" FITS THE SMALLEST
/// PHONE (app 1.4.0): 360×640 at font scale 1.3, with the real fonts and
/// the app's theme, in Arabic, English and Turkish — long device names,
/// the longest sentences, the keyboard up where there is one.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  const phone = Size(360, 640);
  const keyboardInset = 280.0;
  const longName = 'الكاشير الثاني عند الباب الخلفي';
  const longModel = 'Samsung Galaxy A14 5G SM-A146P/DSN';

  late AppDatabase database;
  late FakeSyncState state;

  setUp(() async {
    database = await openTestDb();
    state = FakeSyncState(const SyncStatus());
  });

  tearDown(() async {
    DeviceGate.reset();
    await state.close();
    await database.close();
  });

  const hubStatus = SyncStatus(
    role: DeviceRole.hub,
    phase: SyncPhase.upToDate,
    addresses: ['192.168.100.120', '192.168.43.1'],
    port: 50123,
    connected: 3,
  );
  final clientStatus = SyncStatus(
    role: DeviceRole.client,
    phase: SyncPhase.upToDate,
    hubName: longName,
    hubAddress: '192.168.100.120:50123',
    lastSyncAt: syncNow.subtract(const Duration(days: 3)),
    waiting: 1234,
  );

  Future<void> pumpPhone(
    WidgetTester tester,
    Widget screen, {
    required String locale,
    List<Override> overrides = const [],
    FakeSyncPlatform? platform,
    bool chip = false,
  }) async {
    await pumpSync(
      tester,
      database,
      screen,
      locale: locale,
      size: phone,
      textScale: 1.3,
      realTheme: true,
      chip: chip,
      platform: platform,
      overrides: overrides,
    );
    await settle(tester, 12);
    expect(tester.takeException(), isNull, reason: 'first frame, $locale');
  }

  Future<void> keyboard(WidgetTester tester, {required bool up}) async {
    tester.view.viewInsets = up
        ? FakeViewPadding(bottom: keyboardInset * tester.view.devicePixelRatio)
        : FakeViewPadding.zero;
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'keyboard up: $up');
  }

  Finder vertical() => find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      );

  /// Drags the page to its end: a lazy list only lays out what it reaches.
  Future<void> scrollThrough(WidgetTester tester) async {
    if (vertical().evaluate().isEmpty) return;
    final list = vertical().first;
    for (var i = 0; i < 60; i++) {
      final position = tester.state<ScrollableState>(list).position;
      if (position.pixels >= position.maxScrollExtent) break;
      await tester.drag(list, const Offset(0, -160));
      await settle(tester, 4);
      expect(tester.takeException(), isNull, reason: 'after $i drags');
    }
  }

  /// A bare screen with one button that opens [show].
  Widget host(Future<void> Function(BuildContext context) show) => Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => TextButton(
              key: const ValueKey('open-it'),
              onPressed: () => show(context),
              child: const Text('open it'),
            ),
          ),
        ),
      );

  Future<void> openIt(WidgetTester tester) async {
    await tester.tap(syncKey('open-it'));
    await animated(tester);
    expect(tester.takeException(), isNull, reason: 'opened');
  }

  /// Every button of what is open can be reached and pressed: on screen,
  /// or scrolled to.
  Future<void> buttonsReachable(WidgetTester tester, List<String> keys) async {
    for (final key in keys) {
      final button = syncKey(key);
      if (button.evaluate().isEmpty && vertical().evaluate().isNotEmpty) {
        // A lazy list scrolled past it: looked for from the top.
        tester.state<ScrollableState>(vertical().first).position.jumpTo(0);
        await settle(tester, 4);
        await tester.scrollUntilVisible(
          button,
          120,
          scrollable: vertical().first,
        );
      }
      expect(button, findsOneWidget, reason: key);
      await tester.ensureVisible(button);
      await settle(tester, 2);
      expect(button.hitTestable(), findsOneWidget, reason: key);
      final rect = tester.getRect(button);
      expect(rect.left, greaterThanOrEqualTo(0), reason: key);
      expect(rect.right, lessThanOrEqualTo(phone.width), reason: key);
    }
    expect(tester.takeException(), isNull);
  }

  /// Scrolls the page until [finder] is there: a lazy list does not build
  /// what is far off screen.
  Future<void> see(WidgetTester tester, Finder finder) async {
    if (finder.evaluate().isEmpty && vertical().evaluate().isNotEmpty) {
      tester.state<ScrollableState>(vertical().first).position.jumpTo(0);
      await settle(tester, 4);
      await tester.scrollUntilVisible(
        finder,
        120,
        scrollable: vertical().first,
      );
    }
    expect(finder, findsOneWidget);
    expect(tester.takeException(), isNull);
  }

  /// The main device of a shop with long names, one phone removed.
  Future<void> seedShop(WidgetTester tester) => onDb(tester, () async {
        await makeHub(database, name: longName);
        await SyncRepository(database.db).setNumberPrefix('AB12');
        final first = await admit(
          database,
          pairRequest(name: longName, model: longModel),
        );
        await DeviceRepository(database.db).noteVisit(
          first.deviceNo,
          now: syncNow.subtract(const Duration(days: 12)),
        );
        // It holds a lot, and rows of it wait for the rest (app 1.4b).
        await deviceSaid(
          database,
          first.deviceNo,
          pending: 12345,
          syncAt: syncNow.subtract(const Duration(days: 12)),
          held: 111,
        );
        final second = await admit(
          database,
          pairRequest(installId: 'install-3', name: '', model: longModel),
        );
        // Came, and never said what it holds: "update Souqi on that device".
        await DeviceRepository(database.db).noteVisit(
          second.deviceNo,
          now: syncNow.subtract(const Duration(hours: 2)),
        );
        final gone = await admit(
          database,
          pairRequest(installId: 'install-4', name: 'Depo', model: ''),
        );
        await DeviceRepository(database.db).revoke(gone.deviceNo);
        return true;
      });

  for (final locale in const ['en', 'ar', 'tr']) {
    final l10n = syncTexts(locale);

    group('360×640 at font scale 1.3 ($locale)', () {
      syncTest('the tile in the settings', (tester) async {
        await pumpPhone(tester, const SettingsScreen(), locale: locale);
        await scrollThrough(tester);
        expect(syncKey('setting-devices'), findsOneWidget);
        expect(find.text(l10n.syncTileAlone), findsOneWidget);
      });

      syncTest('a phone on its own', (tester) async {
        await pumpPhone(tester, const DevicesScreen(), locale: locale);
        await scrollThrough(tester);
        await buttonsReachable(tester, ['sync-make-hub', 'sync-join']);
      });

      syncTest('the main device, its list and its buttons', (tester) async {
        await seedShop(tester);
        state.status = hubStatus;
        final hub = FakeHub(database, state);
        await pumpPhone(
          tester,
          const DevicesScreen(),
          locale: locale,
          overrides: [
            state.override,
            hubRuntimeProvider.overrideWith((ref) => hub),
            licenseFor(3),
          ],
        );
        await scrollThrough(tester);
        await buttonsReachable(tester, [
          'sync-add-device',
          'sync-remove-1',
          'sync-remove-2',
          'sync-stop-sharing',
        ]);
        // What each device still holds, in the longest words there are.
        await see(tester, find.text(l10n.syncUpDevicePending(12345)));
        await see(tester, find.text(l10n.syncUpDeviceHeld(111)));
        await see(tester, find.text(l10n.syncUpDeviceUnknown));
        await see(tester, syncKey('sync-remove-1'));

        // Removing the first: "Checking…" in its row while it is asked,
        // then the question with the number and its tick.
        hub
          ..sending = Completer<void>()
          ..uploads = DeviceUploads(
            connected: false,
            pending: 12345,
            waiting: 111,
            lastSeenAt: syncNow.subtract(const Duration(days: 12)),
          );
        await tester.ensureVisible(syncKey('sync-remove-1'));
        await settle(tester, 2);
        await tester.tap(syncKey('sync-remove-1'));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'checking');
        expect(syncKey('sync-remove-checking-1'), findsOneWidget);
        hub.sending!.complete();
        await animated(tester);
        expect(tester.takeException(), isNull, reason: 'the number');
        expect(syncKey('sync-remove-unsent-dialog'), findsOneWidget);
        expect(
          find.text(l10n.handinRemoveUnsent(12456, longName)),
          findsOneWidget,
        );
        await buttonsReachable(
          tester,
          ['sync-unsent-tick', 'sync-unsent-cancel', 'sync-unsent-yes'],
        );
        await tester.tap(syncKey('sync-unsent-tick'));
        await settle(tester, 4);
        expect(tester.takeException(), isNull, reason: 'ticked');
        await buttonsReachable(
          tester,
          ['sync-unsent-cancel', 'sync-unsent-yes'],
        );
        await tester.binding.handlePopRoute();
        await animated(tester);
        expect(tester.takeException(), isNull);
        hub.sending = null;

        // Without Wi-Fi, with the reason under the button.
        state.set(const SyncStatus(
          role: DeviceRole.hub,
          phase: SyncPhase.offline,
        ));
        await settle(tester);
        expect(tester.takeException(), isNull);
        await scrollThrough(tester);
      });

      syncTest('a phone of a shop, in every state', (tester) async {
        await onDb(tester, () async {
          await makeClient(database);
          return true;
        });
        state.status = clientStatus;
        await pumpPhone(
          tester,
          const DevicesScreen(),
          locale: locale,
          overrides: [state.override],
        );
        await scrollThrough(tester);
        await buttonsReachable(tester, ['sync-now', 'sync-leave']);

        for (final status in [
          clientStatus.copyWith(phase: SyncPhase.offline),
          for (final problem in SyncProblem.values) ...[
            clientStatus.copyWith(phase: SyncPhase.problem, problem: problem),
            clientStatus.copyWith(
              phase: SyncPhase.searching,
              problem: problem,
            ),
          ],
        ]) {
          state.set(status);
          await settle(tester, 6);
          expect(tester.takeException(), isNull,
              reason: '${status.phase} ${status.problem}');
          await scrollThrough(tester);
          await buttonsReachable(tester, ['sync-now', 'sync-leave']);
        }
      });

      syncTest('leaving with work the main device has not got: the number, '
          '"Sync now", the tick — and the ordinary question once it arrived',
          (tester) async {
        await onDb(tester, () async {
          await makeClient(database);
          await unsentWork(database, 1234);
          return true;
        });
        state.status = clientStatus.copyWith(
          phase: SyncPhase.offline,
          pending: 1234,
        );
        final client = FakeClient();
        await pumpPhone(
          tester,
          const DevicesScreen(),
          locale: locale,
          overrides: [
            state.override,
            clientRuntimeProvider.overrideWith((ref) => client),
          ],
        );
        expect(find.text(l10n.syncUpWaitingToUpload(1234)), findsOneWidget);
        await scrollThrough(tester);
        await tester.ensureVisible(syncKey('sync-leave'));
        await settle(tester, 2);
        await tester.tap(syncKey('sync-leave'));
        await animated(tester);
        expect(tester.takeException(), isNull, reason: 'blocked');
        expect(syncKey('sync-leave-blocked-dialog'), findsOneWidget);
        expect(find.text(l10n.syncUpLeaveUnsent(1234)), findsOneWidget);
        await buttonsReachable(tester, [
          'sync-leave-sync-now',
          'sync-unsent-tick',
          'sync-leave-cancel',
          'sync-leave-anyway',
        ]);
        await tester.tap(syncKey('sync-unsent-tick'));
        await settle(tester, 4);
        expect(tester.takeException(), isNull, reason: 'ticked');

        // Every state of the sync has its sentence in the dialog too.
        for (final status in [
          clientStatus.copyWith(phase: SyncPhase.searching, pending: 1234),
          clientStatus.copyWith(
            phase: SyncPhase.problem,
            problem: SyncProblem.removed,
            pending: 1234,
          ),
        ]) {
          state.set(status);
          await settle(tester, 6);
          expect(tester.takeException(), isNull, reason: '${status.phase}');
          await buttonsReachable(tester, [
            'sync-leave-sync-now',
            'sync-leave-cancel',
            'sync-leave-anyway',
          ]);
        }

        // Everything arrived.
        await onDb(tester, () async {
          await allSent(database);
          return true;
        });
        state.set(clientStatus);
        await settle(tester, 6);
        expect(tester.takeException(), isNull, reason: 'all sent');
        expect(syncKey('sync-leave-all-sent'), findsOneWidget);
        await buttonsReachable(tester, ['sync-leave-cancel', 'sync-leave-yes']);
        await tester.binding.handlePopRoute();
        await animated(tester);
        expect(tester.takeException(), isNull);
        await see(tester, find.text(l10n.syncUpAllOnHub));
        await see(tester, syncKey('sync-status-uploaded'));
      });

      syncTest('the questions and the notices', (tester) async {
        final dialogs = <(String, Widget, List<String>)>[
          (
            'one device',
            SyncMessageDialog(
              title: l10n.syncOneDeviceTitle,
              message: l10n.syncOneDeviceText,
            ),
            ['sync-message-ok'],
          ),
          (
            'make main device',
            SyncConfirmDialog(
              icon: Icons.hub_outlined,
              title: l10n.syncMakeHubConfirmTitle,
              message: l10n.syncMakeHubConfirmText,
              confirm: l10n.syncMakeHubConfirm,
            ),
            ['sync-confirm-cancel', 'sync-confirm-yes'],
          ),
          (
            'remove',
            SyncConfirmDialog(
              title: l10n.syncRemoveConfirmTitle(longName),
              message: l10n.handinRemoveText,
              confirm: l10n.syncRemoveConfirm,
              danger: true,
            ),
            ['sync-confirm-cancel', 'sync-confirm-yes'],
          ),
          (
            'remove, it never said what it holds',
            SyncUnsentDialog(
              title: l10n.syncRemoveConfirmTitle(longName),
              paragraphs: syncUnsentRemovalText(
                l10n,
                longName,
                const DeviceUploads(connected: false, pending: null),
                now: syncNow,
              ),
              confirm: l10n.syncUpRemoveAnyway,
            ),
            ['sync-unsent-tick', 'sync-unsent-cancel', 'sync-unsent-yes'],
          ),
          (
            'remove, it had sent everything but is not here',
            SyncUnsentDialog(
              title: l10n.syncRemoveConfirmTitle(longName),
              paragraphs: syncUnsentRemovalText(
                l10n,
                longName,
                DeviceUploads(
                  connected: false,
                  pending: 0,
                  lastSyncAt: syncNow.subtract(const Duration(days: 12)),
                ),
                now: syncNow,
              ),
              confirm: l10n.syncUpRemoveAnyway,
            ),
            ['sync-unsent-tick', 'sync-unsent-cancel', 'sync-unsent-yes'],
          ),
          (
            'stop blocked',
            SyncMessageDialog(
              title: l10n.syncStopBlockedTitle,
              message: l10n.syncStopBlockedText(11),
            ),
            ['sync-message-ok'],
          ),
          (
            'stop',
            SyncConfirmDialog(
              title: l10n.syncStopConfirmTitle,
              message: l10n.syncStopConfirmText,
              confirm: l10n.syncStopSharing,
              danger: true,
            ),
            ['sync-confirm-cancel', 'sync-confirm-yes'],
          ),
          (
            'leave',
            SyncConfirmDialog(
              title: l10n.syncLeaveConfirmTitle,
              message: l10n.syncLeaveConfirmText,
              confirm: l10n.syncLeaveConfirm,
              danger: true,
            ),
            ['sync-confirm-cancel', 'sync-confirm-yes'],
          ),
          (
            'approve',
            ApproveDeviceDialog(
              request: pairRequest(name: longName, model: longModel),
            ),
            ['sync-approve-deny', 'sync-approve-add'],
          ),
          (
            'join warning',
            const JoinConfirmDialog(),
            ['sync-join-confirm-cancel', 'sync-join-confirm-yes'],
          ),
          (
            'backup saved',
            const JoinBackupSavedDialog(
              name: 'souqi-backup-2026-12-06-1430 (1).souqi',
            ),
            ['sync-join-backup-cancel', 'sync-join-backup-continue'],
          ),
          (
            'backup failed',
            SyncMessageDialog(
              icon: Icons.error_outline,
              title: l10n.syncJoinFailedTitle,
              message:
                  '${l10n.backupStorageDenied}\n\n${l10n.syncJoinBackupFailed}',
            ),
            ['sync-message-ok'],
          ),
          // App 1.4.5: a phone that left its shop, and the reset of the
          // shop's users and PIN it offers.
          (
            'left the shop',
            const LeftShopNoticeDialog(pinSet: true),
            ['left-shop-later', 'left-shop-dialog-reset'],
          ),
          (
            'reset users and PIN',
            SyncConfirmDialog(
              icon: Icons.manage_accounts_outlined,
              title: l10n.sfxResetConfirmTitle,
              message: l10n.sfxResetConfirmText,
              confirm: l10n.sfxResetBackUpAndReset,
              danger: true,
            ),
            ['sync-confirm-cancel', 'sync-confirm-yes'],
          ),
          (
            'reset: no PIN, nothing reset',
            SyncMessageDialog(
              icon: Icons.lock_outline,
              title: l10n.sfxResetNothingTitle,
              message: l10n.sfxLeftNeedsPin,
            ),
            ['sync-message-ok'],
          ),
          (
            'reset: backup saved',
            JoinBackupSavedDialog(
              name: 'souqi-backup-2026-12-06-1430 (1).souqi',
              text: l10n.sfxResetBackupSavedText,
              confirm: l10n.sfxResetNow,
            ),
            ['sync-join-backup-cancel', 'sync-join-backup-continue'],
          ),
          (
            'reset: backup failed',
            SyncMessageDialog(
              icon: Icons.error_outline,
              title: l10n.sfxResetNothingTitle,
              message:
                  '${l10n.backupStorageDenied}\n\n${l10n.sfxResetBackupFailed}',
            ),
            ['sync-message-ok'],
          ),
          (
            'joined',
            const RestartNoticeDialog(notice: AppRestartNotice.joinedShop),
            ['restart-notice-ok'],
          ),
          (
            'join failed',
            const RestartNoticeDialog(notice: AppRestartNotice.joinFailed),
            ['restart-notice-ok'],
          ),
        ];
        await onDb(tester, () async {
          // The shop's name, as "you joined …" says it.
          await SettingsRepository(database.db)
              .setString(SettingsKeys.shopName, longName);
          return true;
        });
        var index = 0;
        await pumpPhone(
          tester,
          host((context) => showDialog<void>(
                context: context,
                builder: (_) => dialogs[index].$2,
              )),
          locale: locale,
        );
        for (index = 0; index < dialogs.length; index++) {
          await openIt(tester);
          expect(tester.takeException(), isNull, reason: dialogs[index].$1);
          await buttonsReachable(tester, dialogs[index].$3);
          await tester.binding.handlePopRoute();
          await animated(tester);
          expect(tester.takeException(), isNull, reason: dialogs[index].$1);
        }
      });

      syncTest('add a device: the code, and what became of the phone',
          (tester) async {
        await seedShop(tester);
        state.status = hubStatus;
        final hub = FakeHub(database, state, clock: () => syncNow)
          ..port = 50123;
        await pumpPhone(
          tester,
          const SyncHost(page: AddDeviceScreen()),
          locale: locale,
          overrides: [
            state.override,
            hubRuntimeProvider.overrideWith((ref) => hub),
            licenseFor(12),
          ],
        );
        await tester.tap(syncKey('host-open'));
        await animated(tester);
        expect(tester.takeException(), isNull);
        expect(syncKey('sync-add-qr'), findsOneWidget);
        // The whole code is on screen without scrolling sideways.
        final qr = tester.getRect(syncKey('sync-add-qr'));
        expect(qr.left, greaterThanOrEqualTo(0));
        expect(qr.right, lessThanOrEqualTo(phone.width));
        await scrollThrough(tester);
        final code = tester.getRect(syncKey('sync-add-code'));
        expect(code.left, greaterThanOrEqualTo(0));
        expect(code.right, lessThanOrEqualTo(phone.width));

        // A phone asks.
        final request = pairRequest(
          installId: 'install-new',
          name: longName,
          model: longModel,
        );
        hub.take();
        await settle(tester, 4);
        expect(tester.takeException(), isNull, reason: 'connecting');
        final answer = hub.ask(request);
        await animated(tester);
        expect(tester.takeException(), isNull, reason: 'question');
        await buttonsReachable(
          tester,
          ['sync-approve-deny', 'sync-approve-add'],
        );
        await tester.tap(syncKey('sync-approve-add'));
        await animated(tester);
        expect(await answer, isTrue);

        // The shop's data is going out…
        final no = await onDb(
          tester,
          () async => (await admit(database, request, maxDevices: 12)).deviceNo,
        );
        hub.bump();
        await settle(tester);
        expect(syncKey('sync-add-copying'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'copying');

        // …and never arrived.
        await onDb(tester, () async {
          await DeviceRepository(database.db).cancelAdmission(no);
          return true;
        });
        hub.bump();
        await settle(tester);
        expect(syncKey('sync-add-not-added'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'not added');
        await buttonsReachable(tester, ['sync-new-code']);
      });

      syncTest('add a device without Wi-Fi', (tester) async {
        await seedShop(tester);
        state.status = hubStatus;
        final hub = FakeHub(database, state)..noWifi = true;
        await pumpPhone(
          tester,
          const AddDeviceScreen(),
          locale: locale,
          overrides: [
            state.override,
            hubRuntimeProvider.overrideWith((ref) => hub),
          ],
        );
        await settle(tester);
        expect(tester.takeException(), isNull);
        await scrollThrough(tester);
        await buttonsReachable(tester, ['sync-new-code']);
      });

      syncTest('join a shop: the code, typed with the keyboard up',
          (tester) async {
        await pumpPhone(tester, const JoinShopScreen(), locale: locale);
        await scrollThrough(tester);
        await buttonsReachable(tester, ['sync-join-scan', 'sync-join-type']);

        await tester.tap(syncKey('sync-join-type'));
        await settle(tester);
        expect(tester.takeException(), isNull);
        await scrollThrough(tester);
        for (final field in [
          'sync-join-address',
          'sync-join-code',
          'sync-join-port',
        ]) {
          await tester.ensureVisible(syncKey(field));
          await tester.tap(syncKey(field));
          await keyboard(tester, up: true);
          await tester.enterText(syncKey(field), '192.168.100.120');
          await settle(tester, 4);
          expect(tester.takeException(), isNull, reason: field);
        }
        // What was typed is no address and code: said under the field.
        await tester.ensureVisible(syncKey('sync-join-typed-go'));
        await settle(tester, 2);
        await tester.tap(syncKey('sync-join-typed-go'));
        await settle(tester);
        expect(find.text(l10n.syncJoinTypedInvalid), findsOneWidget);
        expect(tester.takeException(), isNull);
        await keyboard(tester, up: false);
        await scrollThrough(tester);
      });

      syncTest('join a shop: the steps, and how it can end', (tester) async {
        // Shown as the page shows them, with the longest of each.
        await pumpPhone(
          tester,
          Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final failure in JoinFailure.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      joinFailureText(l10n, failure),
                      textAlign: TextAlign.center,
                    ),
                  ),
                const SyncLanOnlyNote(),
              ],
            ),
          ),
          locale: locale,
        );
        await scrollThrough(tester);
      });

      syncTest('join a shop: waiting for the main device', (tester) async {
        // The phone's answer about its Wi-Fi does not come: the page stays
        // on its steps for as long as the test looks at them.
        final platform = _SilentPlatform();
        final root = await onDb(
          tester,
          () => Directory.systemTemp.createTemp('souqi-sync-layout-'),
        );
        addTearDown(() {
          try {
            root.deleteSync(recursive: true);
          } on FileSystemException {
            // Windows may still hold a handle for a moment.
          }
        });
        await pumpPhone(
          tester,
          const JoinShopScreen(),
          locale: locale,
          platform: platform,
          overrides: joinOverrides(root, scanned: fakeOffer().toQrText()),
        );
        await scanAndBackUp(tester);
        expect(tester.takeException(), isNull, reason: 'the backup');
        await buttonsReachable(
          tester,
          ['sync-join-backup-cancel', 'sync-join-backup-continue'],
        );
        await tester.tap(syncKey('sync-join-backup-continue'));
        await until(
          tester,
          () => syncShown('sync-join-step-asking'),
          what: 'the steps',
        );
        await animated(tester);
        expect(tester.takeException(), isNull, reason: 'the steps');
        for (final step in JoinStep.values) {
          expect(syncKey('sync-join-step-${step.name}'), findsOneWidget);
        }
        await scrollThrough(tester);

        platform.answer.complete(LocalNetworkPermission.denied);
        await until(
          tester,
          () => syncShown('sync-join-failure'),
          what: 'the refusal',
        );
        expect(find.text(l10n.syncNeedsLocalNetwork), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'the refusal');
        await buttonsReachable(tester, ['sync-join-retry']);
      });

      syncTest('the sheet of the chip, on a phone of a shop and on the main '
          'device', (tester) async {
        for (final status in [
          clientStatus.copyWith(
            phase: SyncPhase.searching,
            problem: SyncProblem.removed,
          ),
          // Offline with work that waits to go up (app 1.4b).
          clientStatus.copyWith(phase: SyncPhase.offline, pending: 12345),
          hubStatus,
        ]) {
          state.status = status;
          await pumpPhone(
            tester,
            const Scaffold(body: SizedBox.expand()),
            locale: locale,
            chip: true,
            overrides: [state.override],
          );
          await tester.tap(syncKey('sync-chip'));
          await animated(tester);
          expect(tester.takeException(), isNull, reason: '${status.role}');
          expect(syncKey('sync-sheet'), findsOneWidget);
          await buttonsReachable(tester, [
            if (status.role == DeviceRole.client) 'sync-sheet-now',
            'sync-sheet-devices',
          ]);
          await tester.binding.handlePopRoute();
          await animated(tester);
          expect(tester.takeException(), isNull);
        }
      });
    });
  }
}

/// A phone that does not answer the question about its Wi-Fi until the
/// test says so.
class _SilentPlatform extends FakeSyncPlatform {
  final answer = Completer<LocalNetworkPermission>();

  @override
  Future<LocalNetworkPermission> localNetworkPermission({
    bool request = false,
  }) =>
      answer.future;
}
