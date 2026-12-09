import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/features/year_archive/archive_sync_widgets.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';

import 'turkish_test_kit.dart' show loadAppFonts;

/// ARCHIVE AND RESTORE IN A SHOP OF SEVERAL DEVICES (app 1.4.3) ON THE
/// SMALLEST PHONE AT THE LARGEST FONT — 360×640, font 1.3, the real fonts
/// and the app's theme, in Arabic, English and Turkish: the question before
/// an archive (with long device names), the warning before a restore on
/// the main device, the card wait. Nothing overflows; the buttons stay
/// reachable.
void main() {
  setUpAll(loadAppFonts);

  const phone = Size(360, 640);
  const longName = 'Counter 3 — the cashier by the back door of the warehouse';

  Future<void> pumpPhone(
    WidgetTester tester,
    Widget Function(BuildContext context) open, {
    required String locale,
    List<String> awaited = const [],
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
          cardsAwaitedProvider.overrideWith((ref) async => awaited),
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
                children: [
                  const CardsWaitBanner(),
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
    expect(button, findsOneWidget);
    await tester.ensureVisible(button);
    await tester.pump();
    final box = tester.getRect(button);
    expect(box.bottom, lessThanOrEqualTo(phone.height));
    expect(box.top, greaterThanOrEqualTo(0));
  }

  for (final locale in ['ar', 'en', 'tr']) {
    testWidgets('devices behind the year, $locale', (tester) async {
      await pumpPhone(
        tester,
        (_) => ArchiveDevicesBehindDialog(
          year: '2025',
          devices: [
            for (var i = 2; i < 6; i++)
              ShopDevice(
                deviceNo: i,
                installId: 'c$i',
                name: '$longName $i',
                prefix: 'C$i',
                isHub: false,
                pairedAt: DateTime(2025, 6),
                lastSeenAt: i == 5 ? null : DateTime(2025, 12, 28, 14),
                pendingUploads: i == 3 ? 12 : null,
              ),
          ],
        ),
        locale: locale,
      );
      await openDialog(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(ArchiveDevicesBehindDialog), findsOneWidget);
      await reachable(tester, 'archive-behind-go');
      await reachable(tester, 'archive-behind-cancel');
      expect(tester.takeException(), isNull);
    });

    testWidgets('restore warning on the main device, $locale', (tester) async {
      await pumpPhone(
        tester,
        (_) => HubRestoreWarningDialog(
          backupAt: DateTime(2026, 12, 7, 22),
          witnesses: [
            for (var i = 2; i < 6; i++)
              (
                name: '$longName $i',
                at: i == 5 ? null : DateTime(2026, 12, 8, 14, 2),
              ),
          ],
        ),
        locale: locale,
      );
      await openDialog(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(HubRestoreWarningDialog), findsOneWidget);
      await reachable(tester, 'hub-restore-go');
      await reachable(tester, 'hub-restore-cancel');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the card wait, $locale', (tester) async {
      await pumpPhone(
        tester,
        (_) => const SizedBox(),
        locale: locale,
        awaited: ['$longName 2', '$longName 3', 'Counter 4'],
      );
      expect(find.byKey(const ValueKey('cards-wait-banner')), findsOneWidget);
      final l10n = await AppLocalizations.delegate.load(Locale(locale));
      expect(find.textContaining('Counter 4'), findsOneWidget);
      expect(
        find.text(cardsWaitText(l10n, ['$longName 2', '$longName 3', 'Counter 4'])),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('no card wait: nothing shown, $locale', (tester) async {
      await pumpPhone(tester, (_) => const SizedBox(), locale: locale);
      expect(find.byKey(const ValueKey('cards-wait-banner')), findsNothing);
    });
  }
}
