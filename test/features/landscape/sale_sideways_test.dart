import 'dart:convert';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/utils/normalize.dart';
import 'package:souqi/core/widgets/sideways.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/features/sale/quantity_sheet.dart';
import 'package:souqi/features/sale/sale_providers.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';

import '../../data/db_test_utils.dart';
import 'landscape_kit.dart';

/// THE SALE SCREEN ON A PHONE HELD SIDEWAYS (app 1.4.5).
///
/// Found on a phone: turned on its side, the cart could not be scrolled —
/// the favorites bar, the search box and the totals panel, one under the
/// other, left it no height at all. Sideways the screen now has a layout of
/// its own (see `SaleScreen`): the search box in the app bar, the favorites
/// and the cart in one list on one side, the totals over the whole height on
/// the other. These tests hold it to what the seller needs there:
///
///   * the cart has real height and scrolls to its last line;
///   * the total and Save are on the screen without scrolling, whatever the
///     panel carries (customer, discount, a second currency, cash received);
///   * typing a search with the keyboard up shows the results and the total;
///   * the search box keeps its state — its text, its focus, its keyboard —
///     when the phone is turned and when the keyboard comes and goes;
///   * the quantity sheet shows its number pad and its Add button at once.
///
/// Upright nothing changed; the tests of the upright screen are
/// sale_screen_test.dart, sale_focus_test.dart, layout_overflow_test.dart,
/// wholesale_sale_layout_test.dart and quantity_sheet_fit_test.dart.
void main() {
  setUpAll(() async {
    await setUpSideways();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late AppDatabase database;
  late int customerId;

  setUp(() async => database = await openTestDb());
  tearDown(() async {
    RegionFormats.reset();
    await database.close();
  });

  const longCustomer = 'عبد الرحمن محمد الأحمد — سوبر ماركت النور';
  const lines = 8;

  /// A busy grocery: dollars sellable (the currency picker and the rate
  /// shortcut), the total also in dollars, the "cash received" line, eight
  /// products with codes 1–8 (four of them favorites) and a customer with a
  /// long name.
  Future<void> seed(WidgetTester tester) async {
    await tester.runAsync(() async {
      final sql = database.db;
      await sql.update(
        'currencies',
        {'rate_num': 13000, 'rate_den': 1, 'rate_updated_at': 1},
        where: 'code = ?',
        whereArgs: ['USD'],
      );
      final settings = SettingsRepository(sql);
      await settings.setString(SettingsKeys.showCashReceived, '1');
      await settings.setString(
        SettingsKeys.extraTotalCurrencies,
        jsonEncode(['USD']),
      );
      final unitId = await insertUnit(sql);
      final now = DateTime.now().millisecondsSinceEpoch;
      for (var i = 1; i <= lines; i++) {
        final name = 'Sunflower oil $i L, imported';
        await sql.insert('products', {
          'name': name,
          'name_norm': name.toLowerCase(),
          'code': '$i',
          'kind': 'GOODS',
          'unit_id': unitId,
          'price_minor': 15250000 + i,
          'currency_code': 'SYP',
          'is_favorite': i <= 4 ? 1 : 0,
          'is_active': 1,
          'created_at': now,
          'updated_at': now,
        });
      }
      customerId = await CustomerRepository(sql).insert(
        const Customer(name: longCustomer, phone: '0944 123 456'),
      );
    });
  }

  Future<void> pumpSale(
    WidgetTester tester,
    SidewaysPhone phone, {
    required double scale,
    required String language,
  }) async {
    resetSidewaysAtEnd(tester);
    turnSideways(tester, phone);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    await pumpSideways(
      tester,
      const SaleScreen(),
      database: database,
      language: language,
    );
  }

  final searchField = find.byKey(const ValueKey('sale-search-field'));
  final save = find.byKey(const ValueKey('sale-save'));
  final total = find.byKey(const ValueKey('cart-total'));

  Future<void> sellByCode(WidgetTester tester, String code) async {
    await tester.enterText(searchField, code);
    await sidewaysSettle(tester, 4);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await sidewaysSettle(tester, 6);
  }

  Future<void> fillCart(WidgetTester tester) async {
    for (var i = 1; i <= lines; i++) {
      await sellByCode(tester, '$i');
    }
    // The search box gave its focus back: no keyboard.
    FocusManager.instance.primaryFocus?.unfocus();
    await sidewaysSettle(tester, 2);
  }

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(SaleScreen)));

  void expectNothingThrown(WidgetTester tester, String when) {
    final problems = SidewaysProblems();
    collectExceptions(tester, problems, when);
    problems.expectNone();
  }

  /// [finder] is wholly inside what a finger can use, and a tap in its
  /// middle reaches it.
  void expectUsable(WidgetTester tester, Finder finder, String what) {
    expect(finder, findsOneWidget, reason: what);
    final rect = tester.getRect(finder);
    final usable = usableRect(tester);
    expect(
      rect.left >= usable.left - 0.5 &&
          rect.right <= usable.right + 0.5 &&
          rect.top >= usable.top - 0.5 &&
          rect.bottom <= usable.bottom + 0.5,
      isTrue,
      reason: '$what is at $rect, the usable screen is $usable',
    );
    final hit = tester.hitTestOnBinding(rect.center);
    final render = tester.renderObject(finder);
    expect(
      hit.path.any((entry) => entry.target == render),
      isTrue,
      reason: '$what is covered at its middle',
    );
  }

  /// The list the cart lines scroll in.
  ScrollableState cartScrollable(WidgetTester tester) => Scrollable.of(
        tester.element(find.byKey(const ValueKey('cart-line-detail-1'))),
      );

  for (final phone in sidewaysPhones) {
    for (final scale in sidewaysFontScales) {
      for (final language in sidewaysLanguages) {
        final at = '($phone, font $scale, $language)';
        final l10n = lookupAppLocalizations(Locale(language));

        testWidgets('the cart scrolls and the total and Save stay $at',
            (tester) async {
          await seed(tester);
          await pumpSale(tester, phone, scale: scale, language: language);
          expectNothingThrown(tester, 'empty cart');
          expectUsable(tester, save, 'Save (empty cart)');

          await fillCart(tester);
          expectNothingThrown(tester, 'eight lines');
          expect(containerOf(tester).read(cartProvider).lines, hasLength(lines));

          // The cart has real height…
          final cart = cartScrollable(tester);
          expect(
            cart.position.viewportDimension,
            greaterThanOrEqualTo(150),
            reason: 'the height the cart scrolls in',
          );
          // …and scrolls to its last line.
          final last = find.byKey(const ValueKey('cart-line-detail-$lines'));
          await tester.scrollUntilVisible(
            last,
            80,
            scrollable: find.byWidget(cart.widget),
          );
          await sidewaysSettle(tester, 2);
          expectUsable(tester, last, 'the last cart line');
          expectUsable(tester, save, 'Save');
          expectUsable(tester, total, 'the total');
          expectNothingThrown(tester, 'scrolled to the last line');

          // The panel at its fullest: a customer with a long name and a
          // discount, on top of the second currency and "cash received".
          final container = containerOf(tester);
          container.read(saleCustomerProvider.notifier).attach(
                SaleCustomer(customerId: customerId, name: longCustomer),
              );
          container
              .read(cartProvider.notifier)
              .setDiscount(const Discount.percent(250));
          await sidewaysSettle(tester, 4);
          expectNothingThrown(tester, 'customer and discount');
          expectUsable(tester, save, 'Save (full panel)');
          expectUsable(tester, total, 'the total (full panel)');
          // The total is never cut short.
          final totalBox = tester.renderObject<RenderBox>(total);
          final totalText = tester.widget<Text>(total);
          final painter = TextPainter(
            text: TextSpan(text: totalText.data, style: totalText.style),
            textDirection: TextDirection.ltr,
            textScaler: TextScaler.linear(scale),
            maxLines: 1,
          )..layout();
          expect(
            totalBox.size.width,
            greaterThanOrEqualTo(painter.width.floorToDouble() - 1),
            reason: 'the total "${totalText.data}" is drawn in full',
          );
          painter.dispose();
          // What is above the total can be brought on screen: the customer,
          // the discount, the cash line.
          for (final key in ['sale-customer-chip', 'cash-received-button']) {
            final finder = find.byKey(ValueKey(key));
            await tester.ensureVisible(finder);
            await sidewaysSettle(tester, 2);
            expectUsable(tester, finder, key);
            expectUsable(tester, save, 'Save, with $key shown');
          }

          // A favorite: back at the top of the list, one tap away.
          cart.position.jumpTo(0);
          await sidewaysSettle(tester, 2);
          final favorite = find.widgetWithText(
            FilledButton,
            'Sunflower oil 1 L, imported',
          );
          expectUsable(tester, favorite, 'a favorite');
          await tester.tap(favorite);
          await sidewaysSettle(tester, 26);
          expect(find.byType(QuantitySheet), findsOneWidget);
          expectNothingThrown(tester, 'the quantity sheet');
          // The number pad and Add: there at once, nothing to scroll.
          for (final key in ['keypad-1', 'keypad-5', 'keypad-0']) {
            expectUsable(tester, find.byKey(ValueKey(key)), key);
          }
          final add = find.widgetWithText(FilledButton, l10n.addToCart);
          expectUsable(tester, add, 'Add');
          await tester.tap(find.byKey(const ValueKey('keypad-3')));
          await tester.pump();
          await tester.tap(add);
          await sidewaysSettle(tester, 26);
          expect(find.byType(QuantitySheet), findsNothing);
          expectNothingThrown(tester, 'the sheet closed');
          expect(
            containerOf(tester).read(cartProvider).lines.first.qtyThousandths,
            4000,
            reason: 'one from its code, three more from the sheet',
          );

          // Typing a search, the keyboard up: the results and the total.
          await tester.enterText(searchField, 'Sunf');
          await sidewaysSettle(tester, 4);
          sidewaysKeyboardUp(tester, phone, up: true);
          await sidewaysSettle(tester, 4);
          expectNothingThrown(tester, 'typing with the keyboard up');
          expectUsable(tester, searchField, 'the search box');
          expect(total, findsOneWidget);
          final usable = usableRect(tester);
          expect(
            tester.getRect(total).bottom,
            lessThanOrEqualTo(usable.bottom + 0.5),
            reason: 'the total above the keyboard',
          );
          // Between the search box and the keyboard there are 80 dp: "+ Add"
          // and, under it, the name of the first product found — read
          // whole, not guessed from its top. (With rows of the ordinary
          // height the name began 10 dp above the keyboard: this check
          // failed, at 150 of the 160.)
          expectUsable(
            tester,
            find.byKey(const ValueKey('add-new-item')),
            '"+ Add" above the keyboard',
          );
          final row = find.text('Sunflower oil 1 L, imported');
          expect(row, findsWidgets);
          // (Until 2.0.5 it took three lines at the large font in the narrow
          // half of the smallest phone, the last of them under the
          // keyboard.)
          expect(
            tester.getRect(row.first).bottom,
            lessThanOrEqualTo(usable.bottom + 0.5),
            reason: 'the name of the first product found, whole above the '
                'keyboard',
          );
          sidewaysKeyboardUp(tester, phone, up: false);
          await sidewaysSettle(tester, 4);
          expectNothingThrown(tester, 'keyboard down again');
        });
      }
    }
  }

  // A LONG NAME (app 2.0.5): 640×360 at font 1.3 with the keyboard up. What
  // tells two products apart is often the END of the name.
  for (final language in sidewaysLanguages) {
    for (final (name, typed) in const [
      ('زيت دوار الشمس المستورد 5 لتر — عبوة اقتصادية كبيرة', 'زيت'),
      (
        'زيت دوار الشمس المستورد 5 لتر — عبوة اقتصادية كبيرة',
        'زيت دوار الشمس المستورد 5 لتر — عبوة',
      ),
      ('Sunflower oil 5 L, imported, large family pack', 'Sunf'),
      (
        'Sunflower oil 5 L, imported, large family pack',
        'Sunflower oil 5 L, imported, large',
      ),
    ]) {
      testWidgets('a long name is read whole above the keyboard '
          '($language, «$typed»)', (tester) async {
        await seed(tester);
        await tester.runAsync(
          () async {
            await database.db.delete('products');
            await insertProduct(database.db, name: name, unitId: 1);
            await database.db
                .update('products', {'name_norm': normalizeName(name)});
          },
        );
        await pumpSale(tester, smallSideways, scale: 1.3, language: language);
        await tester.enterText(searchField, typed);
        await sidewaysSettle(tester, 4);
        sidewaysKeyboardUp(tester, smallSideways, up: true);
        await sidewaysSettle(tester, 6);
        expectNothingThrown(tester, 'typing with the keyboard up');
        final usable = usableRect(tester);
        final row = find.descendant(
          of: find.byType(ListTile),
          matching: find.text(name),
        );
        expect(row, findsOneWidget);
        final rect = tester.getRect(row);
        expect(rect.top, greaterThanOrEqualTo(usable.top - 0.5));
        expect(rect.bottom, lessThanOrEqualTo(usable.bottom + 0.5));
        final text = tester.renderObject<RenderParagraph>(
          find.descendant(of: row, matching: find.byType(RichText)),
        );
        expect(text.didExceedMaxLines, isFalse);
        expectUsable(
          tester,
          find.byKey(const ValueKey('add-new-item')),
          '"+ Add" above the keyboard',
        );
      });
    }
  }

  // THE FAULT ITSELF, kept as a test: with the sideways layouts switched off
  // the screen is drawn as it was before 1.4.5, and the checks above have to
  // find it wrong — the cart with no height to scroll in, the number pad
  // of the quantity sheet out of sight. (A check that also passes on the
  // old layout would guard nothing.)
  for (final phone in sidewaysPhones) {
    testWidgets('before 1.4.5, the upright layout on a phone held sideways: '
        'the cart cannot be scrolled and the number pad is out of sight '
        '($phone)', (tester) async {
      debugSidewaysLayoutsOff = true;
      addTearDown(() => debugSidewaysLayoutsOff = false);
      await seed(tester);
      await pumpSale(tester, phone, scale: 1.0, language: 'en');
      expect(
        find.descendant(of: find.byType(AppBar), matching: searchField),
        findsNothing,
        reason: 'the upright layout',
      );
      await fillCart(tester);
      expect(containerOf(tester).read(cartProvider).lines, hasLength(lines));

      // The list the cart is in: a few dp at most, eight lines to scroll.
      final problems = SidewaysProblems();
      collectExceptions(tester, problems, 'the old layout');
      collectSqueezedLists(tester, problems, 'the old layout');
      expect(
        problems.toString(),
        anyOf(contains('squeezed'), contains('overflowed')),
        reason: 'the old layout has to be found wrong',
      );

      // The quantity sheet: its number pad is under the fold.
      final favorite = find.widgetWithText(
        FilledButton,
        'Sunflower oil 1 L, imported',
      );
      if (favorite.hitTestable().evaluate().isNotEmpty) {
        await tester.tap(favorite);
        await sidewaysSettle(tester, 26);
        while (tester.takeException() != null) {}
        expect(find.byType(QuantitySheet), findsOneWidget);
        final usable = usableRect(tester);
        final zero = find.byKey(const ValueKey('keypad-0'));
        expect(
          zero.evaluate().isEmpty ||
              tester.getRect(zero).bottom > usable.bottom ||
              tester.getRect(zero).top < usable.top,
          isTrue,
          reason: 'upright, the number pad does not fit beside nothing: '
              'it is reached by scrolling',
        );
      }
      while (tester.takeException() != null) {}
    });
  }

  testWidgets('everything on the sale screen can be reached, in every '
      'language, on every phone', (tester) async {
    await seed(tester);
    final problems = SidewaysProblems();
    for (final language in sidewaysLanguages) {
      await pumpSale(tester, smallSideways, scale: 1.0, language: language);
      await fillCart(tester);
      containerOf(tester).read(saleCustomerProvider.notifier).attach(
            SaleCustomer(customerId: customerId, name: longCustomer),
          );
      containerOf(tester)
          .read(cartProvider.notifier)
          .setDiscount(const Discount.percent(250));
      await sidewaysSettle(tester, 4);
      await checkSideways(tester, problems, language: language);
    }
    problems.expectNone();
  });

  testWidgets('the search box keeps its state, its text and its focus when '
      'the phone is turned and when the keyboard comes and goes',
      (tester) async {
    await seed(tester);
    resetSidewaysAtEnd(tester);
    // Upright first.
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(360, 640) * 2;
    tester.view.padding = const FakeViewPadding(top: 48, bottom: 96);
    tester.view.viewPadding = tester.view.padding;
    await pumpSideways(
      tester,
      const SaleScreen(),
      database: database,
      language: 'en',
    );
    // Upright the box is where it always was: in the body, under the
    // favorites — not in the app bar.
    expect(
      find.descendant(of: find.byType(AppBar), matching: searchField),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('sale-search')), findsOneWidget);

    await tester.tap(searchField);
    await tester.pump();
    await tester.enterText(searchField, 'Sunf');
    await sidewaysSettle(tester, 4);
    final state = tester.state(searchField);
    final editable = tester.state<EditableTextState>(
      find.descendant(of: searchField, matching: find.byType(EditableText)),
    );
    bool focused() =>
        tester.widget<TextField>(searchField).focusNode?.hasFocus ?? false;
    expect(focused(), isTrue);

    void expectSame(String when) {
      expect(tester.state(searchField), same(state), reason: when);
      expect(
        tester.state<EditableTextState>(
          find.descendant(of: searchField, matching: find.byType(EditableText)),
        ),
        same(editable),
        reason: when,
      );
      expect(focused(), isTrue, reason: when);
      expect(
        tester.widget<TextField>(searchField).controller?.text,
        'Sunf',
        reason: when,
      );
      expect(tester.testTextInput.isVisible, isTrue, reason: when);
    }

    for (final phone in sidewaysPhones) {
      turnSideways(tester, phone);
      await sidewaysSettle(tester, 4);
      expectSame('turned sideways ($phone)');
      expect(
        find.descendant(of: find.byType(AppBar), matching: searchField),
        findsOneWidget,
        reason: 'sideways the search box is in the app bar',
      );
      for (var round = 0; round < 3; round++) {
        sidewaysKeyboardUp(tester, phone, up: true);
        await sidewaysSettle(tester, 2);
        expectSame('keyboard up ($phone, $round)');
        tester.testTextInput.enterText('Sunf');
        await sidewaysSettle(tester, 2);
        sidewaysKeyboardUp(tester, phone, up: false);
        await sidewaysSettle(tester, 2);
        expectSame('keyboard down ($phone, $round)');
      }
      // …and upright again.
      tester.view.physicalSize = const Size(360, 640) * 2;
      tester.view.padding = const FakeViewPadding(top: 48, bottom: 96);
      tester.view.viewPadding = tester.view.padding;
      tester.view.viewInsets = FakeViewPadding.zero;
      await sidewaysSettle(tester, 4);
      expectSame('upright again (after $phone)');
    }
    final problems = SidewaysProblems();
    collectExceptions(tester, problems, 'turning the phone');
    problems.expectNone();
  });

  testWidgets('a tablet on its side and a narrow window keep the upright '
      'layout', (tester) async {
    await seed(tester);
    resetSidewaysAtEnd(tester);
    for (final size in const [Size(1280, 800), Size(960, 600), Size(480, 360)]) {
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = size * 2;
      await pumpSideways(
        tester,
        const SaleScreen(),
        database: database,
        language: 'en',
      );
      expect(
        find.descendant(of: find.byType(AppBar), matching: searchField),
        findsNothing,
        reason: '$size',
      );
      expect(find.byKey(const ValueKey('sale-search')), findsOneWidget);
      if (size.height >= 600) {
        expectNothingThrown(tester, '$size');
      } else {
        // A window this small was never fitted (two apps side by side on a
        // phone): the upright layout as it is, whatever it does there.
        while (tester.takeException() != null) {}
      }
    }
  });
}
