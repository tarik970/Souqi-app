import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/widgets/number_pad.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/features/sale/quantity_sheet.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';

/// The quantity sheet on real phone sizes: every digit of the price, the
/// quantity and the line total stays visible, and on an ordinary phone the
/// whole keypad fits above the pinned Cancel / Add without scrolling.
///
/// Drawn with the app's own theme and its real font (Tajawal): the test
/// font's lines are far shorter than Tajawal's, and with it the sheet that
/// did not fit on the phone fitted easily in the test.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
    final tajawal = FontLoader('Tajawal');
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      final bytes = File('assets/fonts/Tajawal-$weight.ttf').readAsBytesSync();
      tajawal.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await tajawal.load();
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late AppDatabase database;
  setUp(() async => database = await openTestDb());
  tearDown(() async => database.close());

  Future<void> settle(WidgetTester tester, [int rounds = 12]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    await tester.pump();
  }

  Future<T> db<T extends Object>(
    WidgetTester tester,
    Future<T> Function() action,
  ) async {
    final result = await tester.runAsync(action);
    if (result == null) throw StateError('runAsync returned no result');
    return result;
  }

  /// A favorite on the sale screen. USD gets a rate, so it is sellable and
  /// the sheet also shows the currency picker — the tallest sheet there is.
  Future<void> seed(
    WidgetTester tester, {
    required String name,
    required int priceMinor,
    String currency = 'SYP',
  }) =>
      db(tester, () async {
        await database.db.update(
          'currencies',
          {'rate_num': 13000, 'rate_den': 1, 'rate_updated_at': 1},
          where: 'code = ?',
          whereArgs: ['USD'],
        );
        final unitId = await insertUnit(database.db);
        final now = DateTime.now().millisecondsSinceEpoch;
        return database.db.insert('products', {
          'name': name,
          'name_norm': name.toLowerCase(),
          'kind': 'GOODS',
          'unit_id': unitId,
          'price_minor': priceMinor,
          'currency_code': currency,
          'is_favorite': 1,
          'is_active': 1,
          'created_at': now,
          'updated_at': now,
        });
      });

  /// A phone: [size] in logical pixels at [dpr], with a status bar and a
  /// three-button navigation bar.
  Future<void> pumpSale(
    WidgetTester tester, {
    required Size size,
    double dpr = 2.625,
    double textScale = 1.0,
    String locale = 'en',
    double statusBar = 32,
    double navigationBar = 48,
  }) async {
    tester.view.devicePixelRatio = dpr;
    tester.view.physicalSize = size * dpr;
    tester.view.padding = FakeViewPadding(
      top: statusBar * dpr,
      bottom: navigationBar * dpr,
    );
    tester.view.viewPadding = tester.view.padding;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(database),
          appLocaleProvider.overrideWith(() => AppLocaleNotifier(Locale(locale))),
        ],
        child: MaterialApp(
          locale: Locale(locale),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(),
          home: const SaleScreen(),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> openSheet(WidgetTester tester, String name) async {
    await tester.tap(find.text(name).first);
    await settle(tester, 26);
    expect(find.byType(QuantitySheet), findsOneWidget);
  }

  Rect rectOf(WidgetTester tester, String key) =>
      tester.getRect(find.byKey(ValueKey(key)));

  /// [inner] lies inside [outer] (a pixel of rounding allowed).
  void expectInside(Rect inner, Rect outer, String what) {
    expect(
      inner.left >= outer.left - 1 &&
          inner.right <= outer.right + 1 &&
          inner.top >= outer.top - 1 &&
          inner.bottom <= outer.bottom + 1,
      isTrue,
      reason: '$what $inner is not inside $outer',
    );
  }

  String textOf(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(ValueKey(key))).data!;

  group('values are never cut', () {
    const cases = [
      // name, price minor, currency, shown price, suffix
      ('Rice', 1250000, 'SYP', '1,250,000', 'ل.س'),
      ('Kettle', 999999, 'USD', '9,999.99', r'$'),
      ('Tea', 2000, 'USD', '20.00', r'$'),
    ];
    for (final locale in ['en', 'ar', 'tr']) {
      for (final scale in [1.0, 1.3]) {
        for (final (name, price, currency, shown, suffix) in cases) {
          testWidgets('$shown $currency, $locale, font ×$scale',
              (tester) async {
            await seed(tester,
                name: name, priceMinor: price, currency: currency);
            await pumpSale(tester,
                size: const Size(360, 780), locale: locale, textScale: scale);
            await openSheet(tester, name);

            // Every digit is there: grouped (the Turkish way on a Turkish
            // screen: 1.250.000 and 9.999,99), nothing elided.
            expect(
              textOf(tester, 'price-value'),
              locale == 'tr'
                  ? shown.replaceAllMapped(
                      RegExp('[.,]'),
                      (m) => m[0] == ',' ? '.' : ',',
                    )
                  : shown,
            );
            final value = tester.widget<Text>(
                find.byKey(const ValueKey('price-value')));
            expect(value.overflow, isNot(TextOverflow.ellipsis));

            // …and drawn inside its field, the currency with it.
            final field = rectOf(tester, 'price-field');
            final number = rectOf(tester, 'price-value');
            final symbol = rectOf(tester, 'price-suffix');
            expectInside(number, field, 'the price');
            expectInside(symbol, field, 'the currency');
            expect(textOf(tester, 'price-suffix'), suffix);
            // One left-to-right unit, in Arabic too: "20.00 $".
            expect(symbol.left, greaterThanOrEqualTo(number.right - 1));

            // The quantity field, the same way.
            final qtyField = rectOf(tester, 'qty-field');
            expectInside(rectOf(tester, 'qty-value'), qtyField, 'the quantity');
            expectInside(rectOf(tester, 'qty-suffix'), qtyField, 'the unit');

            // Twelve of them: the line total grows to 15,000,000 ل.س or
            // 1,559,998,440 ل.س and still shows whole.
            await tester.tap(find.byKey(const ValueKey('qty-field')));
            await tester.pump();
            for (final digit in ['1', '2']) {
              await tester.tap(find.byKey(ValueKey('keypad-$digit')));
              await tester.pump();
            }
            await settle(tester, 2);
            final total = textOf(tester, 'qty-line-total');
            final expected = switch (currency) {
              'SYP' => '15,000,000 ل.س',
              _ => price == 999999 ? '1,559,998,440 ل.س' : '3,120,000 ل.س',
            };
            expect(
              total,
              locale == 'tr' ? expected.replaceAll(',', '.') : expected,
            );
            expectInside(
              rectOf(tester, 'qty-line-total'),
              rectOf(tester, 'qty-line-total-fit'),
              'the line total',
            );
            if (currency == 'USD') {
              expectInside(rectOf(tester, 'qty-line-price'),
                  tester.getRect(find.byType(QuantitySheet)), 'the USD price');
            }
            expect(tester.takeException(), isNull);
          });
        }
      }
    }
  });

  group('the keypad fits', () {
    /// The pad, its last row and the Add button, measured.
    void expectKeypadAboveButtons(WidgetTester tester, {required bool scrolls}) {
      final scrollable = tester.state<ScrollableState>(find.descendant(
        of: find.byKey(const ValueKey('qty-sheet-scroll')),
        matching: find.byType(Scrollable),
      ).first);
      final extent = scrollable.position.maxScrollExtent;
      if (!scrolls) {
        expect(extent, 0, reason: 'the sheet must not need scrolling');
      }
      final add = tester.getRect(find.descendant(
        of: find.byType(QuantitySheet),
        matching: find.byType(FilledButton),
      ));
      for (final key in ['keypad-separator', 'keypad-0', 'keypad-backspace']) {
        final rect = rectOf(tester, key);
        expect(rect.height, greaterThanOrEqualTo(NumberPad.minKeyHeight - 0.5),
            reason: '$key is a finger target');
        if (!scrolls) {
          expect(rect.bottom, lessThanOrEqualTo(add.top),
              reason: '$key is hidden behind the buttons');
        }
      }
      // The buttons themselves are always on the screen.
      final screen = Offset.zero &
          (tester.view.physicalSize / tester.view.devicePixelRatio);
      expectInside(add, screen, 'Add');
    }

    // Samsung 1080×2340: 411×891 dp at the default display size, 384×832
    // at the larger one.
    for (final (label, size, dpr) in [
      ('411×891', const Size(1080 / 2.625, 2340 / 2.625), 2.625),
      ('384×832', const Size(1080 / 2.8125, 2340 / 2.8125), 2.8125),
    ]) {
      for (final locale in ['en', 'ar', 'tr']) {
        testWidgets('a saved product on a Samsung $label, $locale',
            (tester) async {
          await seed(tester, name: 'Sugar', priceMinor: 1500);
          await pumpSale(tester, size: size, dpr: dpr, locale: locale);
          await openSheet(tester, 'Sugar');
          expectKeypadAboveButtons(tester, scrolls: false);
          expect(tester.takeException(), isNull);
        });

        testWidgets('a new typed item on a Samsung $label, $locale',
            (tester) async {
          await seed(tester, name: 'Sugar', priceMinor: 1500);
          await pumpSale(tester, size: size, dpr: dpr, locale: locale);
          await tester.enterText(
              find.byKey(const ValueKey('sale-search-field')), 'Bread');
          await settle(tester);
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await settle(tester, 26);
          // The keyboard goes away once the sheet's own keypad is up.
          tester.view.viewInsets = FakeViewPadding.zero;
          await settle(tester);
          expect(find.byType(QuantitySheet), findsOneWidget);
          expectKeypadAboveButtons(tester, scrolls: false);
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('from tall to short: full keys, smaller keys, then scrolling',
        (tester) async {
      // Every height of a 384 dp wide phone from roomy to cramped. The keys
      // shrink before anything scrolls, and scrolling starts only once
      // they are down to 44 dp.
      await seed(tester, name: 'Sugar', priceMinor: 1500);
      var shrunkWithoutScrolling = 0;
      var full = 0;
      var scrolled = 0;
      for (var height = 940.0; height >= 640; height -= 20) {
        await pumpSale(tester, size: Size(384, height), dpr: 2.8125);
        await openSheet(tester, 'Sugar');
        final key = rectOf(tester, 'keypad-0').height;
        final scrolls = tester
                .state<ScrollableState>(find
                    .descendant(
                      of: find.byKey(const ValueKey('qty-sheet-scroll')),
                      matching: find.byType(Scrollable),
                    )
                    .first)
                .position
                .maxScrollExtent >
            0;
        expect(key, greaterThanOrEqualTo(NumberPad.minKeyHeight - 0.5),
            reason: 'keys at $height dp');
        if (scrolls) {
          expect(key, closeTo(NumberPad.minKeyHeight, 0.5),
              reason: 'scrolling at $height dp with keys left to shrink');
          scrolled++;
        } else {
          expectKeypadAboveButtons(tester, scrolls: false);
          if (key < NumberPad.idealKeyHeight - 0.5) {
            shrunkWithoutScrolling++;
          } else {
            full++;
          }
        }
        await tester.tap(find.descendant(
          of: find.byType(QuantitySheet),
          matching: find.byType(OutlinedButton),
        ).last);
        await settle(tester, 26);
      }
      expect(full, greaterThan(0));
      expect(shrunkWithoutScrolling, greaterThan(0));
      expect(scrolled, greaterThan(0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tall phone keeps the full-size keys', (tester) async {
      await seed(tester, name: 'Sugar', priceMinor: 1500);
      await pumpSale(tester, size: const Size(412, 915));
      await openSheet(tester, 'Sugar');
      expect(rectOf(tester, 'keypad-0').height,
          closeTo(NumberPad.idealKeyHeight, 0.5));
    });

    testWidgets('a small phone at a large font scrolls, keys stay 44 dp',
        (tester) async {
      await seed(tester, name: 'Sugar', priceMinor: 1500);
      await pumpSale(tester,
          size: const Size(360, 640), dpr: 2, textScale: 1.3);
      await openSheet(tester, 'Sugar');
      expectKeypadAboveButtons(tester, scrolls: true);
      expect(tester.takeException(), isNull);
    });
  });
}
