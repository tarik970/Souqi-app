import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/sync/hub_change.dart';
import 'package:souqi/features/sync/hub_change_widgets.dart';
import 'package:souqi/features/sync/sync_dialogs.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';

import 'turkish_test_kit.dart' show loadAppFonts;

/// THE MAIN DEVICE CHANGES (app 1.4.3) ON THE SMALLEST PHONE AT THE LARGEST
/// FONT — 360×640, font 1.3, the real fonts and the app's theme, in Arabic,
/// English and Turkish: the typed confirmation before a counter becomes the
/// main device, the main device's notices (a newer main device, the old
/// main device's locked cards, a move under way), a counter's two ways on,
/// the buttons on a device's row and the longest of the questions. Nothing
/// overflows; every button stays reachable.
void main() {
  setUpAll(loadAppFonts);

  const phone = Size(360, 640);
  const longName = 'Counter 3 — the cashier by the back door of the warehouse';

  Future<void> pumpPhone(
    WidgetTester tester,
    Widget body, {
    required String locale,
    Widget Function(BuildContext context)? open,
    HubChangeView? hubView,
    ({PromoteInfo? info, bool handOverDue, bool holdsLess})? client,
  }) async {
    const dpr = 2.0;
    tester.view.devicePixelRatio = dpr;
    tester.view.physicalSize = phone * dpr;
    tester.view.padding = const FakeViewPadding(top: 24 * dpr, bottom: 48 * dpr);
    tester.view.viewPadding = tester.view.padding;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          appLocaleProvider
              .overrideWith(() => AppLocaleNotifier(Locale(locale))),
          hubChangeProvider.overrideWith(
            (ref) async =>
                hubView ?? const HubChangeView(HubChangeState(), {}),
          ),
          hubChangeClientProvider.overrideWith(
            (ref) async => client ?? (info: null, handOverDue: false, holdsLess: false),
          ),
        ],
        child: MaterialApp(
          locale: Locale(locale),
          theme: buildTheme(locale),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  body,
                  if (open != null)
                    TextButton(
                      key: const ValueKey('open'),
                      onPressed: () => showDialog<bool>(
                        context: context,
                        builder: open,
                      ),
                      child: const Text('open'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.takeException(), isNull, reason: 'first frame, $locale');
  }

  Future<void> openDialog(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('open')));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// The button is on screen and can be tapped (scrolled to when needed).
  Future<void> reachable(WidgetTester tester, String key) async {
    final button = find.byKey(ValueKey(key));
    expect(button, findsOneWidget, reason: key);
    await tester.ensureVisible(button);
    await tester.pump();
    final box = tester.getRect(button);
    expect(box.bottom, lessThanOrEqualTo(phone.height), reason: key);
    expect(box.top, greaterThanOrEqualTo(0), reason: key);
  }

  bool enabled(WidgetTester tester, String key) =>
      tester.widget<ButtonStyleButton>(find.byKey(ValueKey(key))).enabled;

  for (final locale in ['ar', 'en', 'tr']) {
    testWidgets('the typed confirmation, $locale', (tester) async {
      await pumpPhone(
        tester,
        const SizedBox(),
        locale: locale,
        open: (_) => HubmPromoteDialog(
          hubName: longName,
          copyAt: DateTime.utc(2026, 12, 7, 18, 30),
          locale: locale,
        ),
      );
      await openDialog(tester);
      expect(tester.takeException(), isNull);
      final l10n = await AppLocalizations.delegate.load(Locale(locale));
      expect(find.byKey(const ValueKey('hubm-promote-copy')), findsOneWidget);
      await reachable(tester, 'hubm-promote-yes');
      await reachable(tester, 'hubm-promote-cancel');
      // Closed until the word is typed exactly — no case is changed.
      expect(enabled(tester, 'hubm-promote-yes'), isFalse);
      final word = find.byKey(const ValueKey('hubm-promote-word'));
      if (locale == 'en') {
        await tester.enterText(word, 'main');
        await tester.pump();
        expect(enabled(tester, 'hubm-promote-yes'), isFalse);
      }
      await tester.enterText(word, ' ${l10n.hubmPromoteWord} ');
      await tester.pump();
      expect(enabled(tester, 'hubm-promote-yes'), isTrue);
      await reachable(tester, 'hubm-promote-yes');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a copy that never had everything, $locale', (tester) async {
      await pumpPhone(
        tester,
        const SizedBox(),
        locale: locale,
        open: (_) => HubmPromoteDialog(
          hubName: 'Main',
          copyAt: null,
          locale: locale,
        ),
      );
      await openDialog(tester);
      final l10n = await AppLocalizations.delegate.load(Locale(locale));
      expect(find.text(l10n.hubmCopyUnknown), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a newer main device and locked cards, $locale',
        (tester) async {
      await pumpPhone(
        tester,
        const HubChangeHubPanel(),
        locale: locale,
        hubView: const HubChangeView(
          HubChangeState(
            replacedBy: 4,
            replacedSure: true,
            lockedPool: 1,
            lockedCodes: 1234,
          ),
          {4: longName, 1: '$longName 1'},
        ),
      );
      expect(find.byKey(const ValueKey('hubm-replaced')), findsOneWidget);
      expect(find.byKey(const ValueKey('hubm-locked-cards')), findsOneWidget);
      await reachable(tester, 'hubm-hand-in');
      await reachable(tester, 'hubm-import-key');
      await reachable(tester, 'hubm-write-off');
      expect(tester.takeException(), isNull);
    });

    testWidgets('replaced, not sure by whom yet: it waits, no button '
        '(app 1.4.4), $locale', (tester) async {
      await pumpPhone(
        tester,
        const HubChangeHubPanel(),
        locale: locale,
        hubView: const HubChangeView(
          HubChangeState(replacedBy: 4),
          {4: longName},
        ),
      );
      final l10n = await AppLocalizations.delegate.load(Locale(locale));
      expect(find.byKey(const ValueKey('hubm-replaced')), findsOneWidget);
      expect(find.text(l10n.hubrWaitingTitle), findsOneWidget);
      expect(find.byKey(const ValueKey('hubm-hand-in')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a move under way, $locale', (tester) async {
      await pumpPhone(
        tester,
        Column(
          children: [
            const HubChangeHubPanel(),
            HubChangeDeviceActions(deviceNo: 3, name: longName, enabled: true),
          ],
        ),
        locale: locale,
        hubView: const HubChangeView(
          HubChangeState(movingTo: 3),
          {3: longName},
        ),
      );
      expect(find.byKey(const ValueKey('hubm-moving')), findsOneWidget);
      await reachable(tester, 'hubm-cancel-move');
      // No second move, no replacement while one runs.
      expect(find.byKey(const ValueKey('hubm-move-3')), findsNothing);
      expect(find.byKey(const ValueKey('hubm-replace-3')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a device row\'s buttons, $locale', (tester) async {
      await pumpPhone(
        tester,
        HubChangeDeviceActions(deviceNo: 3, name: longName, enabled: true),
        locale: locale,
      );
      // Nothing to show on the main device's side: no height.
      await reachable(tester, 'hubm-move-3');
      await reachable(tester, 'hubm-replace-3');
      // No running sync in this test: nothing to move with.
      expect(enabled(tester, 'hubm-move-3'), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a counter\'s two ways on, $locale', (tester) async {
      await pumpPhone(
        tester,
        const HubChangeClientPanel(),
        locale: locale,
        client: (
          info: PromoteInfo(
            hubNo: 0,
            hubName: longName,
            copyAt: DateTime.utc(2026, 12, 7),
            unsent: 3,
          ),
          handOverDue: true,
          holdsLess: false,
        ),
      );
      expect(find.byKey(const ValueKey('hubm-handover-waiting')), findsOneWidget);
      await reachable(tester, 'hubm-follow');
      await reachable(tester, 'hubm-promote');
      expect(tester.takeException(), isNull);
    });

    testWidgets('nothing to show: no height, $locale', (tester) async {
      await pumpPhone(
        tester,
        const Column(children: [HubChangeHubPanel(), HubChangeClientPanel()]),
        locale: locale,
      );
      expect(find.byKey(const ValueKey('hubm-hub-panel')), findsNothing);
      expect(find.byKey(const ValueKey('hubm-client-panel')), findsNothing);
    });

    testWidgets('a device this phone does not know: what to do, $locale',
        (tester) async {
      final l10n = await AppLocalizations.delegate.load(Locale(locale));
      for (final unsent in [0, 1, 2, 12]) {
        await pumpPhone(
          tester,
          const SizedBox(),
          locale: locale,
          open: (_) => SyncMessageDialog(
            title: l10n.hubmFollowUnknownTitle,
            message: l10n.hubmFollowUnknownText(unsent),
          ),
        );
        await openDialog(tester);
        expect(find.byType(SyncMessageDialog), findsOneWidget);
        expect(tester.takeException(), isNull, reason: '$unsent');
      }
    });

    testWidgets('the longest question, $locale', (tester) async {
      final l10n = await AppLocalizations.delegate.load(Locale(locale));
      await pumpPhone(
        tester,
        const SizedBox(),
        locale: locale,
        open: (_) => SyncConfirmDialog(
          title: l10n.hubmReplaceTitle(longName),
          message: l10n.hubmReplaceText(longName),
          confirm: l10n.hubmReplaceConfirm,
          danger: true,
        ),
      );
      await openDialog(tester);
      await reachable(tester, 'sync-confirm-yes');
      await reachable(tester, 'sync-confirm-cancel');
      expect(tester.takeException(), isNull);
    });
  }
}
