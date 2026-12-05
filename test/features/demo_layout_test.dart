import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/licensing/license_service.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/features/demo/demo_catalog.dart';
import 'package:souqi/features/demo/demo_mode.dart';
import 'package:souqi/features/demo/demo_seeder.dart';
import 'package:souqi/features/demo/demo_sheet.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/license/license_screen.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/features/settings/about_screen.dart';
import 'package:souqi/features/settings/settings_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/licensing/license_test_kit.dart';
import '../data/db_test_utils.dart';
import 'invoice_test_utils.dart';
import 'turkish_test_kit.dart';

/// DEMO MODE ON A SMALL PHONE (app 1.2.0): 360 × 640, the system font at
/// 130 %, the fonts the phone really draws with — in Arabic, English and
/// Turkish. The banner takes its own room on top of every screen, says its
/// word in full, and nothing under it overflows for the room it took; the
/// sheet that starts a demo and the button on the activation screen fit
/// too.
void main() {
  const phone = Size(360, 640);
  const statusBar = 24.0;
  const banner = ValueKey('demo-banner');
  const bannerLabel = ValueKey('demo-banner-label');
  const bannerLeave = ValueKey('demo-banner-leave');

  /// What the banner says, and the way back it offers.
  const words = {
    'ar': ('وضع العرض', 'العودة إلى بياناتي'),
    'en': ('DEMO', 'Back to my data'),
    'tr': ('DEMO MODU', 'Verilerime dön'),
  };

  /// One shop type per language: all three are laid out.
  const shops = {
    'ar': DemoShopType.grocery,
    'en': DemoShopType.cards,
    'tr': DemoShopType.wholesale,
  };

  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });
  tearDown(() {
    FeatureGate.reset();
    RegionFormats.reset();
  });

  Future<void> settle(WidgetTester tester, [int rounds = 12]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    await tester.pump();
  }

  Future<void> animated(WidgetTester tester) async {
    await settle(tester, 28);
    for (var i = 0; i < 20 && tester.binding.transientCallbackCount > 0; i++) {
      await settle(tester, 4);
    }
  }

  void phoneWindow(WidgetTester tester) {
    const dpr = 2.0;
    tester.view.devicePixelRatio = dpr;
    tester.view.physicalSize = phone * dpr;
    tester.view.padding =
        const FakeViewPadding(top: statusBar * dpr, bottom: 48 * dpr);
    tester.view.viewPadding = tester.view.padding;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  /// Nothing overflowed since the last look — and when something did, WHAT.
  void expectNoOverflow(WidgetTester tester, String what) {
    final error = tester.takeException();
    if (error == null) return;
    final culprits = <String>[];
    void visit(RenderObject node) {
      if (node.toStringShort().contains('OVERFLOWING')) {
        culprits.add(
          '${node.toStringShort()} ${node.paintBounds}: ${node.debugCreator}',
        );
      }
      node.visitChildren(visit);
    }

    visit(tester.binding.rootElement!.renderObject!);
    fail([what, error, ...culprits].join('\n'));
  }

  /// Drags the page of [screen] to its end: every row is laid out on the
  /// way.
  Future<void> scrollThrough(
    WidgetTester tester,
    Finder screen,
    String what,
  ) async {
    final lists = find.descendant(
      of: screen,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      ),
    );
    if (lists.evaluate().isEmpty) return;
    final list = lists.first;
    for (var i = 0; i < 80; i++) {
      final position = tester.state<ScrollableState>(list).position;
      if (position.pixels >= position.maxScrollExtent) break;
      await tester.drag(list, const Offset(0, -220), warnIfMissed: false);
      await settle(tester, 4);
      expectNoOverflow(tester, '$what, drag $i');
    }
  }

  /// The banner as it must be on every screen: on top, under the status
  /// bar, its word and its way back whole and inside the screen.
  void expectBanner(WidgetTester tester, String language, String where) {
    final (word, back) = words[language]!;
    expect(find.byKey(banner), findsOneWidget, reason: where);
    final box = tester.getRect(find.byKey(banner));
    expect(box.top, 0, reason: where);
    expect(box.left, 0, reason: where);
    expect(box.width, phone.width, reason: where);
    // Its own strip, not half the screen.
    expect(box.height, lessThan(statusBar + 48), reason: where);

    final label = find.byKey(bannerLabel);
    expect(tester.widget<Text>(label).data, word, reason: where);
    final labelBox = tester.getRect(label);
    expect(labelBox.top, greaterThanOrEqualTo(statusBar), reason: where);
    expect(labelBox.bottom, lessThanOrEqualTo(box.bottom), reason: where);
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: label, matching: find.byType(RichText)),
    );
    expect(paragraph.didExceedMaxLines, isFalse, reason: '$where: "$word" cut');
    // Wide enough for the whole word.
    expect(
      labelBox.width,
      greaterThanOrEqualTo(
        paragraph.getMaxIntrinsicWidth(double.infinity).floorToDouble(),
      ),
      reason: '$where: "$word" squeezed',
    );

    final leave = find.byKey(bannerLeave);
    expect(tester.widget<Text>(leave).data, back, reason: where);
    final leaveBox = tester.getRect(leave);
    expect(leaveBox.left, greaterThanOrEqualTo(0), reason: where);
    expect(leaveBox.right, lessThanOrEqualTo(phone.width), reason: where);
    expect(leaveBox.top, greaterThanOrEqualTo(statusBar), reason: where);
    // The two do not run into each other.
    expect(labelBox.overlaps(leaveBox), isFalse, reason: where);
  }

  group('the banner over the screens of a demo', () {
    late AppDatabase database;
    late int left;

    /// The whole app in the scope of a demo of [language], as `SouqiRoot`
    /// builds it.
    Future<void> pumpDemo(WidgetTester tester, String language) async {
      phoneWindow(tester);
      final session = await tester.runAsync(() async {
        database = await openTestDb();
        final keys = InMemoryKeyStore();
        await DemoSeeder(
          type: shops[language]!,
          language: language,
          cipher: CodeCipher(keys),
        ).seed(database.db);
        final session = DemoSession(
          database: database,
          request: DemoRequest(type: shops[language]!, language: language),
          keys: keys,
          locale: Locale(language),
        );
        await applyDemoGlobals(session);
        return session;
      });
      addTearDown(database.close);
      left = 0;
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            ...demoScopeOverrides(
              session!,
              restart: (_, _) async {},
              controller: DemoController(
                active: true,
                enter: (_) async {},
                leave: () async => left++,
              ),
            ),
            platformBridgeProvider.overrideWithValue(FakeNativeBridge()),
          ],
          child: const SouqiApp(),
        ),
      );
      await settle(tester, 30);
      expectNoOverflow(tester, 'first frame, $language');
    }

    Future<void> open(WidgetTester tester, Widget screen) async {
      Navigator.of(tester.element(find.byType(HomeScreen))).push(
        MaterialPageRoute<void>(builder: (_) => screen),
      );
      await animated(tester);
    }

    Future<void> back(WidgetTester tester) async {
      await tester.binding.handlePopRoute();
      await animated(tester);
    }

    for (final language in words.keys) {
      testWidgets(
          'home, sale, settings and about under the banner, 360×640 at '
          '130 % ($language)', (tester) async {
        await pumpDemo(tester, language);

        // Home: the banner on top, the screen under it down to the bottom.
        expect(find.byType(HomeScreen), findsOneWidget);
        expectBanner(tester, language, 'home');
        final home = tester.getRect(find.byType(HomeScreen));
        expect(home.top, tester.getRect(find.byKey(banner)).bottom);
        expect(home.bottom, phone.height);
        // The app bar under the banner does not leave the status bar's room
        // a second time.
        final appBar = tester.getRect(find.byType(AppBar).first);
        expect(appBar.top, home.top);
        expect(appBar.height, lessThan(kToolbarHeight + statusBar));
        await scrollThrough(tester, find.byType(HomeScreen), 'home $language');
        expectNoOverflow(tester, 'home $language');

        // Sale.
        await open(tester, const SaleScreen());
        expect(find.byType(SaleScreen), findsOneWidget);
        expectNoOverflow(tester, 'sale $language');
        expectBanner(tester, language, 'sale');
        expect(
          tester.getRect(find.byType(SaleScreen)).top,
          tester.getRect(find.byKey(banner)).bottom,
        );
        await back(tester);

        // Settings, to its end.
        await open(tester, const SettingsScreen());
        expect(find.byType(SettingsScreen), findsOneWidget);
        expectNoOverflow(tester, 'settings $language');
        expectBanner(tester, language, 'settings');
        expect(find.byKey(const ValueKey('demo-settings-note')), findsOneWidget);
        await scrollThrough(
          tester,
          find.byType(SettingsScreen),
          'settings $language',
        );
        expectBanner(tester, language, 'settings, at its end');
        await back(tester);

        // About, to its end — where "Leave demo mode" is.
        await open(tester, const AboutScreen());
        expect(find.byType(AboutScreen), findsOneWidget);
        expectNoOverflow(tester, 'about $language');
        expectBanner(tester, language, 'about');
        await scrollThrough(tester, find.byType(AboutScreen), 'about $language');
        final leaveTile = find.byKey(const ValueKey('demo-leave-tile'));
        // Back up the page to the row (the list builds only what shows).
        await tester.scrollUntilVisible(
          leaveTile,
          -150,
          scrollable: find
              .descendant(
                of: find.byType(AboutScreen),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await settle(tester, 4);
        await tester.ensureVisible(leaveTile);
        await settle(tester, 4);
        expectNoOverflow(tester, 'about, leave tile $language');
        final l10n = lookupAppLocalizations(Locale(language));
        expect(find.text(l10n.demoTileLeave), findsOneWidget);
        expect(find.text(l10n.demoTileLeaveHint), findsOneWidget);

        // A dialog: under the banner, which still takes the tap.
        showDialog<void>(
          context: tester.element(find.byType(AboutScreen)),
          builder: (_) => AlertDialog(title: Text(l10n.demoTileTitle)),
        );
        await animated(tester);
        expectNoOverflow(tester, 'dialog $language');
        expectBanner(tester, language, 'above a dialog');
        expect(
          tester.getRect(find.byType(AlertDialog)).top,
          greaterThanOrEqualTo(tester.getRect(find.byKey(banner)).bottom),
        );
        expect(left, 0);
        await tester.tap(find.byKey(banner));
        await settle(tester, 4);
        expect(left, 1);
        expectNoOverflow(tester, 'after the tap $language');
      });
    }
  });

  group('the way in', () {
    late AppDatabase database;

    Future<void> pumpPhone(
      WidgetTester tester,
      Widget home, {
      required String language,
      LicenseService? service,
    }) async {
      phoneWindow(tester);
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            databaseProvider.overrideWithValue(database),
            if (service != null)
              licenseServiceProvider.overrideWithValue(service),
            appLocaleProvider
                .overrideWith(() => AppLocaleNotifier(Locale(language))),
            platformBridgeProvider.overrideWithValue(FakeNativeBridge()),
            demoControllerProvider.overrideWithValue(
              DemoController(
                active: false,
                // Never done: the sheet stays on "preparing".
                enter: (_) => Future<void>.delayed(const Duration(days: 1)),
                leave: () async {},
              ),
            ),
          ],
          child: MaterialApp(
            locale: Locale(language),
            theme: buildTheme(language),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: home,
          ),
        ),
      );
      await settle(tester, 24);
      expectNoOverflow(tester, 'first frame, $language');
    }

    setUp(() async => database = await openTestDb());
    tearDown(() async => database.close());

    for (final language in words.keys) {
      testWidgets(
          'the "Demo mode" row of About and its sheet, 360×640 at 130 % '
          '($language)', (tester) async {
        final l10n = lookupAppLocalizations(Locale(language));
        await pumpPhone(tester, const AboutScreen(), language: language);
        final tile = find.byKey(const ValueKey('demo-tile'));
        await tester.scrollUntilVisible(
          tile,
          200,
          scrollable: find
              .descendant(
                of: find.byType(AboutScreen),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await settle(tester, 4);
        expectNoOverflow(tester, 'about $language');
        expect(find.text(l10n.demoTileTitle), findsOneWidget);
        expect(find.text(l10n.demoTileHint), findsOneWidget);

        await tester.ensureVisible(tile);
        await settle(tester, 4);
        await tester.tap(tile);
        await animated(tester);
        expectNoOverflow(tester, 'sheet $language');
        final sheet = find.byType(DemoSheet);
        expect(sheet, findsOneWidget);
        // Inside the screen, clear of the status bar.
        final box = tester.getRect(sheet);
        expect(box.top, greaterThanOrEqualTo(statusBar));
        expect(box.bottom, lessThanOrEqualTo(phone.height));
        expect(find.text(l10n.demoSheetIntro), findsOneWidget);
        // Three shop types and three languages, each whole on the screen
        // (after the sheet's own scrolling, where it is that tall).
        for (final key in [
          for (final type in DemoShopType.values) 'demo-type-${type.name}',
          for (final code in demoLanguages) 'demo-language-$code',
          'demo-start',
          'demo-cancel',
        ]) {
          final target = find.byKey(ValueKey(key));
          expect(target, findsOneWidget, reason: key);
          await tester.ensureVisible(target);
          await settle(tester, 2);
          final rect = tester.getRect(target);
          expect(rect.left, greaterThanOrEqualTo(0), reason: key);
          expect(rect.right, lessThanOrEqualTo(phone.width), reason: key);
          expect(rect.top, greaterThanOrEqualTo(statusBar), reason: key);
          expect(rect.bottom, lessThanOrEqualTo(phone.height), reason: key);
        }
        expect(find.text(l10n.shopTypeGrocery), findsOneWidget);
        expect(find.text(l10n.shopTypeCards), findsOneWidget);
        expect(find.text(l10n.shopTypeWholesale), findsOneWidget);
        expect(find.text(l10n.demoSheetStart), findsOneWidget);
        // The app's own language is the one chosen to begin with.
        expect(
          tester
              .widget<ChoiceChip>(
                find.byKey(ValueKey('demo-language-$language')),
              )
              .selected,
          isTrue,
        );
        expectNoOverflow(tester, 'sheet, scrolled $language');

        // Another choice, then Start: the sheet says it is preparing.
        await tester.tap(find.byKey(const ValueKey('demo-type-wholesale')));
        await settle(tester, 4);
        expect(
          tester
              .widget<ChoiceChip>(
                find.byKey(const ValueKey('demo-type-wholesale')),
              )
              .selected,
          isTrue,
        );
        final start = find.byKey(const ValueKey('demo-start'));
        await tester.ensureVisible(start);
        await settle(tester, 2);
        await tester.tap(start);
        await settle(tester, 4);
        expectNoOverflow(tester, 'sheet, preparing $language');
        expect(find.byKey(const ValueKey('demo-progress')), findsOneWidget);
        expect(find.text(l10n.demoSheetPreparing), findsOneWidget);
        expect(start, findsNothing);
        // It cannot be closed half-way.
        await tester.binding.handlePopRoute();
        await animated(tester);
        expect(sheet, findsOneWidget);
        // The never-ending "enter" of this test is let go.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(days: 2));
      });

      testWidgets(
          '"Try the demo" on the activation screen, 360×640 at 130 % '
          '($language)', (tester) async {
        final l10n = lookupAppLocalizations(Locale(language));
        final service = await tester.runAsync(() async {
          final clock = TestClock(DateTime.utc(2026, 11, 26, 10));
          final service = testLicenseService(
            db: database.db,
            keys: InMemoryKeyStore(),
            platform: FakeLicensePlatform(),
            clock: clock,
            developer: await TestDeveloper.create(),
          );
          await service.start();
          clock.advance(const Duration(days: 8));
          await service.refresh();
          return service;
        });
        expect(service!.status.isUnlicensed, isTrue);
        await pumpPhone(
          tester,
          const LicenseScreen(gate: true),
          language: language,
          service: service,
        );
        await scrollThrough(
          tester,
          find.byType(LicenseScreen),
          'activation $language',
        );
        final button = find.byKey(const ValueKey('license-demo'));
        expect(button, findsOneWidget);
        await tester.ensureVisible(button);
        await settle(tester, 4);
        expectNoOverflow(tester, 'activation, the button $language');
        expect(find.text(l10n.demoLicenseButton), findsOneWidget);
        final rect = tester.getRect(button);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(phone.width));
        expect(rect.bottom, lessThanOrEqualTo(phone.height));

        await tester.tap(button);
        await animated(tester);
        expectNoOverflow(tester, 'sheet from activation $language');
        expect(find.byType(DemoSheet), findsOneWidget);
        expect(find.text(l10n.demoSheetIntro), findsOneWidget);
      });
    }
  });

  group('the words of the demo', () {
    test('are written in all three languages, none left in another', () {
      final texts = {
        for (final language in words.keys)
          language: () {
            final l10n = lookupAppLocalizations(Locale(language));
            return [
              l10n.demoBanner,
              l10n.demoBannerLeave,
              l10n.demoPaperMark,
              l10n.demoPaperLine,
              l10n.demoTileTitle,
              l10n.demoTileHint,
              l10n.demoTileLeave,
              l10n.demoTileLeaveHint,
              l10n.demoSheetIntro,
              l10n.demoSheetStart,
              l10n.demoSheetPreparing,
              l10n.demoStartFailed,
              l10n.demoLicenseButton,
              l10n.demoSettingsNote,
            ];
          }(),
      };
      bool arabic(String text) =>
          text.runes.any((rune) => rune >= 0x0600 && rune <= 0x06FF);
      for (final language in words.keys) {
        expect(texts[language], everyElement(isNotEmpty), reason: language);
      }
      // The mark on a paper is the one word everybody reads.
      expect({for (final list in texts.values) list[2]}, {'DEMO'});
      // Everything else is the language's own.
      for (var i = 0; i < texts['en']!.length; i++) {
        if (i == 2) continue;
        expect(arabic(texts['ar']![i]), isTrue, reason: texts['ar']![i]);
        expect(arabic(texts['en']![i]), isFalse, reason: texts['en']![i]);
        expect(arabic(texts['tr']![i]), isFalse, reason: texts['tr']![i]);
        if (i != 0) {
          expect(texts['tr']![i], isNot(texts['en']![i]));
        }
      }
      expect(texts['ar']![0], 'وضع العرض');
      expect(texts['en']![0], 'DEMO');
      expect(texts['tr']![0], 'DEMO MODU');
    });
  });
}
