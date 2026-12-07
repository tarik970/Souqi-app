import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/sync_runtime.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/features/sync/devices_screen.dart';
import 'package:souqi/features/sync/sync_providers.dart';
import 'package:souqi/features/sync/sync_status_chip.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'sync_test_kit.dart';
import 'turkish_test_kit.dart' show loadAppFonts;

/// The page under the chip in these tests: an app bar with an action, and
/// what it was told about its room.
class _Page extends StatefulWidget {
  const _Page();

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  int actions = 0;
  int bodyTaps = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
        key: const ValueKey('page'),
        appBar: AppBar(
          title: const Text('A page with a long title'),
          actions: [
            IconButton(
              key: const ValueKey('page-action'),
              icon: const Icon(Icons.search),
              onPressed: () => setState(() => actions++),
            ),
          ],
        ),
        body: GestureDetector(
          key: const ValueKey('page-body'),
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => bodyTaps++),
          child: const SizedBox.expand(),
        ),
      );
}

/// THE SYNC'S CHIP (app 1.4.0): nothing at all on a phone on its own; on a
/// paired phone a small chip in a band of its own — never over an app bar,
/// never in the way of a touch — and the sheet it opens.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  late AppDatabase database;
  late FakeSyncState state;

  const phone = Size(360, 640);
  const client = SyncStatus(
    role: DeviceRole.client,
    phase: SyncPhase.upToDate,
    hubName: 'Main',
    hubAddress: '192.168.1.20:48621',
  );
  const hub = SyncStatus(
    role: DeviceRole.hub,
    phase: SyncPhase.upToDate,
    addresses: ['192.168.1.20'],
    port: 48621,
    connected: 2,
  );

  setUp(() async {
    database = await openTestDb();
    state = FakeSyncState(client);
  });

  tearDown(() async {
    DeviceGate.reset();
    await state.close();
    await database.close();
  });

  final en = syncTexts('en');

  /// A phone with a status bar of 24 and a gesture bar of 16.
  void bars(WidgetTester tester) {
    const padding = FakeViewPadding(top: 48, bottom: 32);
    tester.view.padding = padding;
    tester.view.viewPadding = padding;
  }

  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget home, {
    String locale = 'en',
    double textScale = 1.0,
    bool realTheme = true,
    List<Override>? overrides,
    FakeSyncPlatform? platform,
  }) async {
    bars(tester);
    return pumpSync(
      tester,
      database,
      home,
      locale: locale,
      size: phone,
      textScale: textScale,
      realTheme: realTheme,
      chip: true,
      platform: platform,
      overrides: overrides ?? [state.override],
    );
  }

  String label(WidgetTester tester) =>
      tester.widget<Text>(syncKey('sync-chip-label')).data!;

  group('a phone on its own', () {
    syncTest('builds nothing but the app: no band, no chip, the whole '
        'screen and its status bar are the app\'s — and nothing is asked of '
        'the phone', (tester) async {
      final platform = FakeSyncPlatform();
      final container = await pump(
        tester,
        const _Page(),
        platform: platform,
        // The real providers, as in the app's own scope.
        overrides: [syncOnProvider.overrideWithValue(true)],
      );
      await settle(tester);

      expect(syncKey('sync-chip'), findsNothing);
      expect(tester.getSize(syncKey('page')), phone);
      final page = tester.element(syncKey('page'));
      expect(MediaQuery.of(page).padding.top, 24);
      expect(MediaQuery.of(page).size, phone);
      // Under the chip's widget there is the app and nothing else: no
      // band, no column to put one in.
      expect(tester.getRect(find.byType(SyncStatusChip)),
          tester.getRect(syncKey('page')));
      final navigator = find.descendant(
        of: find.byType(SyncStatusChip),
        matching: find.byType(Navigator),
      );
      expect(
        find.ancestor(
          of: navigator,
          matching: find.descendant(
            of: find.byType(SyncStatusChip),
            matching: find.byWidgetPredicate(
              (w) => w is Column || w is Material || w is MediaQuery,
            ),
          ),
        ),
        findsNothing,
      );
      expect(container.read(syncRuntimeProvider), isNull);
      expect(platform.calls, isEmpty);

      // Touches are the app's.
      await tester.tap(syncKey('page-action'));
      await tester.pump();
      expect(tester.state<_PageState>(find.byType(_Page)).actions, 1);
    });
  });

  group('a phone of a shop', () {
    syncTest('"Synced", "Syncing…", "Offline", "Needs attention": the few '
        'words and the dot follow the sync', (tester) async {
      await pump(tester, const _Page());
      expect(syncKey('sync-chip'), findsOneWidget);
      expect(label(tester), en.syncChipSynced);
      expect(syncKey('sync-chip-dot-good'), findsOneWidget);

      for (final (status, text, mark) in [
        (client.copyWith(phase: SyncPhase.syncing), 'Syncing…',
            'sync-chip-turning'),
        (client.copyWith(phase: SyncPhase.connecting), 'Syncing…',
            'sync-chip-turning'),
        (client.copyWith(phase: SyncPhase.searching), 'Offline',
            'sync-chip-dot-waiting'),
        (client.copyWith(phase: SyncPhase.offline), 'Offline',
            'sync-chip-dot-waiting'),
        (client.copyWith(phase: SyncPhase.off), 'Offline',
            'sync-chip-dot-waiting'),
        (
          client.copyWith(
            phase: SyncPhase.problem,
            problem: SyncProblem.removed,
          ),
          'Needs attention',
          'sync-chip-dot-attention',
        ),
        // A problem that is being asked about again is still a problem.
        (
          client.copyWith(
            phase: SyncPhase.searching,
            problem: SyncProblem.behind,
          ),
          'Needs attention',
          'sync-chip-dot-attention',
        ),
        (client, 'Synced', 'sync-chip-dot-good'),
      ]) {
        state.set(status);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(label(tester), text, reason: '${status.phase}');
        expect(syncKey(mark), findsOneWidget, reason: '${status.phase}');
      }
    });

    for (final locale in const ['en', 'ar', 'tr']) {
      for (final scale in const [1.0, 1.3]) {
        syncTest('the chip has a band of its own: above the app bar, under '
            'the status bar, at the start of the line, and the page is told '
            'its true room ($locale, font scale $scale)', (tester) async {
          await pump(tester, const _Page(), locale: locale, textScale: scale);
          expect(tester.takeException(), isNull);

          final chip = tester.getRect(syncKey('sync-chip'));
          final bar = tester.getRect(find.byType(AppBar));
          final page = tester.getRect(syncKey('page'));
          // Under the status bar, above the page — never over the app bar.
          expect(chip.top, greaterThanOrEqualTo(24));
          expect(chip.bottom, lessThanOrEqualTo(page.top));
          expect(bar.top, page.top);
          expect(chip.overlaps(bar), isFalse);
          // A slim band: the page keeps nearly all of the screen.
          expect(page.top - 24, lessThanOrEqualTo(32));
          expect(page.bottom, phone.height);
          expect(page.width, phone.width);
          // At the start of the line: left in English and Turkish, right
          // in Arabic.
          if (locale == 'ar') {
            expect(chip.right, closeTo(phone.width - 8, 0.5));
          } else {
            expect(chip.left, closeTo(8, 0.5));
          }
          expect(chip.width, lessThan(phone.width / 2));

          // The page's room is what it really has: the status bar is the
          // band's, the gesture bar still the page's.
          final media = MediaQuery.of(tester.element(syncKey('page')));
          expect(media.size, page.size);
          expect(media.padding.top, 0);
          expect(media.viewPadding.top, 0);
          expect(media.padding.bottom, 16);
          expect(media.viewPadding.bottom, 16);
        });
      }
    }

    syncTest('it is in nobody\'s way: the app bar\'s action and the page '
        'take their touches, and the page keeps its state when the band '
        'comes', (tester) async {
      // The first word of the sync comes after the first frame.
      state.status = const SyncStatus();
      await pump(tester, const _Page());
      expect(syncKey('sync-chip'), findsNothing);
      await tester.tap(syncKey('page-action'));
      await tester.pump();
      expect(tester.state<_PageState>(find.byType(_Page)).actions, 1);

      state.set(client);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(syncKey('sync-chip'), findsOneWidget);
      // The same page, not a new one.
      expect(tester.state<_PageState>(find.byType(_Page)).actions, 1);

      await tester.tap(syncKey('page-action'));
      await tester.tap(syncKey('page-body'));
      await tester.pump();
      final page = tester.state<_PageState>(find.byType(_Page));
      expect(page.actions, 2);
      expect(page.bodyTaps, 1);
      // Next to the chip, in its band, a touch opens nothing.
      await tester.tapAt(Offset(phone.width - 20, 34));
      await animated(tester);
      expect(syncKey('sync-sheet'), findsNothing);
    });

    syncTest('a tap opens the sheet: the state in words, "Sync now", and '
        'the way to "Devices & sync"', (tester) async {
      await onDb(tester, () async {
        await makeClient(database);
        return true;
      });
      final runtime = FakeClient();
      state.status = client.copyWith(
        lastSyncAt: syncNow.subtract(const Duration(hours: 2)),
        waiting: 2,
      );
      await pump(
        tester,
        const _Page(),
        overrides: [
          state.override,
          clientRuntimeProvider.overrideWith((ref) => runtime),
        ],
      );

      await tester.tap(syncKey('sync-chip'));
      await animated(tester);
      expect(tester.takeException(), isNull);
      expect(syncKey('sync-sheet'), findsOneWidget);
      expect(find.text('Main device: Main'), findsOneWidget);
      expect(find.text(en.syncStateUpToDate), findsOneWidget);
      expect(
        find.text('Last synced 2 hours ago (today 12:30)'),
        findsOneWidget,
      );
      expect(find.text(en.syncWaitingRows(2)), findsOneWidget);
      // The gesture bar is not the sheet's last button's.
      expect(
        tester.getRect(syncKey('sync-sheet-devices')).bottom,
        lessThanOrEqualTo(phone.height - 16),
      );

      await tester.tap(syncKey('sync-sheet-now'));
      await tester.pump();
      expect(runtime.syncNows, 1);

      // The sheet follows the sync while it is open.
      state.set(client.copyWith(phase: SyncPhase.offline));
      await settle(tester, 4);
      expect(find.text(en.syncStateOffline), findsOneWidget);

      await tester.tap(syncKey('sync-sheet-devices'));
      await animated(tester);
      expect(syncKey('sync-sheet'), findsNothing);
      expect(find.byType(DevicesScreen), findsOneWidget);
      expect(syncKey('sync-client'), findsOneWidget);
      // The chip is still there, over the page that opened.
      expect(syncKey('sync-chip'), findsOneWidget);
    });
  });

  group('the main device', () {
    syncTest('"Main device · n connected" — amber without a Wi-Fi address; '
        'its sheet has no "Sync now"', (tester) async {
      state.status = hub;
      await pump(tester, const _Page());
      expect(label(tester), 'Main device · 2 connected');
      expect(syncKey('sync-chip-dot-good'), findsOneWidget);

      state.set(const SyncStatus(role: DeviceRole.hub, phase: SyncPhase.offline));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(label(tester), 'Main device · 0 connected');
      expect(syncKey('sync-chip-dot-waiting'), findsOneWidget);

      await tester.tap(syncKey('sync-chip'));
      await animated(tester);
      expect(syncKey('sync-sheet'), findsOneWidget);
      expect(find.text(en.syncHubNoWifi), findsOneWidget);
      expect(find.text(en.syncHubConnected(0)), findsOneWidget);
      expect(syncKey('sync-sheet-now'), findsNothing);
      expect(syncKey('sync-sheet-devices'), findsOneWidget);
    });
  });

  group('on the app\'s own screens, 360×640', () {
    for (final (name, status) in const [('a phone of a shop', client),
        ('the main device', hub)]) {
      for (final locale in const ['en', 'ar', 'tr']) {
        for (final scale in const [1.0, 1.3]) {
          syncTest('the home screen: $name ($locale, font scale $scale)',
              (tester) async {
            state.status = status;
            await pump(
              tester,
              const HomeScreen(),
              locale: locale,
              textScale: scale,
              realTheme: false,
            );
            await settle(tester, 24);
            expect(tester.takeException(), isNull);

            final chip = tester.getRect(syncKey('sync-chip'));
            final bar = tester.getRect(find.byType(AppBar).first);
            expect(chip.overlaps(bar), isFalse);
            expect(chip.bottom, lessThanOrEqualTo(bar.top));
            expect(chip.right, lessThanOrEqualTo(phone.width));
            expect(chip.left, greaterThanOrEqualTo(0));
          });

          syncTest('the sale screen: $name ($locale, font scale $scale)',
              (tester) async {
            state.status = status;
            await pump(
              tester,
              const SaleScreen(),
              locale: locale,
              textScale: scale,
              realTheme: false,
            );
            await settle(tester, 24);
            expect(tester.takeException(), isNull);

            final chip = tester.getRect(syncKey('sync-chip'));
            final bar = tester.getRect(find.byType(AppBar).first);
            expect(chip.overlaps(bar), isFalse);
            expect(chip.bottom, lessThanOrEqualTo(bar.top));
            // The app bar's actions (scan, the menu) take their touches.
            final actions = find.descendant(
              of: find.byType(AppBar).first,
              matching: find.byWidgetPredicate(
                (w) => w is IconButton || w is PopupMenuButton,
              ),
            );
            expect(actions, findsWidgets);
            for (final element in actions.evaluate()) {
              expect(
                find.byWidget(element.widget).hitTestable(),
                findsOneWidget,
              );
            }
          });
        }
      }
    }
  });
}
