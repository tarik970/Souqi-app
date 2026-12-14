import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/widgets/sideways.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/features/customers/customer_picker_screen.dart';
import 'package:souqi/features/products/product_picker_screen.dart';

import '../../data/db_test_utils.dart';
import 'landscape_kit.dart';
import 'landscape_seed.dart';

/// A PHONE HELD SIDEWAYS (app 1.4.5): THE PAGES THAT OPEN WITH THE KEYBOARD
/// UP TO SEARCH — the sale's customer picker and the product picker of a
/// barcode. Under the title bar the keyboard leaves 80 dp: with the search
/// box in them, what it found was a strip (the customers) or out of sight
/// (the products). Sideways the box is in the title bar and the 80 dp are
/// what was found.
void main() {
  setUpAll(setUpSideways);

  late AppDatabase database;
  setUp(() async => database = await openTestDb());
  tearDown(() async => database.close());

  /// The list under the search box: the one that is not the inside of a
  /// text field.
  ScrollableState results(WidgetTester tester) => [
        for (final element in find.byType(Scrollable).evaluate())
          if (element.findAncestorWidgetOfExactType<EditableText>() == null)
            tester.state<ScrollableState>(find.byWidget(element.widget)),
      ].first;

  /// Types [text] into the box [field] of [picker], the keyboard up over
  /// [phone], and waits for [found].
  Future<void> search(
    WidgetTester tester,
    SidewaysPhone phone,
    Widget picker, {
    required Finder field,
    required String text,
    required Finder found,
    double scale = 1.3,
    String language = 'en',
  }) async {
    resetSidewaysAtEnd(tester);
    await tester.runAsync(() => busyShop(database));
    turnSideways(tester, phone);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    await pumpSideways(tester, picker, database: database, language: language);
    sidewaysKeyboardUp(tester, phone, up: true);
    await sidewaysSettle(tester, 4);
    await tester.enterText(field, text);
    for (var i = 0; i < 200 && found.evaluate().isEmpty; i++) {
      await sidewaysSettle(tester, 1);
    }
    await sidewaysSettle(tester, 4);
    await tester.pump(const Duration(milliseconds: 400));
  }

  final customerField = find.byKey(const ValueKey('quick-search-field'));
  // "Customer number 2 of the shop" of [busyShop], by its account.
  final customerHit = find.byWidgetPredicate((widget) {
    final key = widget.key;
    return key is ValueKey<String> && key.value.startsWith('quick-hit-2-');
  });
  final productField = find.byKey(const ValueKey('product-picker-search'));
  final productHit = find.byKey(const ValueKey('product-picker-1'));

  // The fault itself, kept as tests: drawn as before 1.4.5 the list has no
  // room between the search box and the keyboard.
  testWidgets('before 1.4.5, the customer picker: the customers found are a '
      'strip under the search box', (tester) async {
    debugSidewaysLayoutsOff = true;
    addTearDown(() => debugSidewaysLayoutsOff = false);
    await search(
      tester,
      smallSideways,
      const CustomerPickerScreen(),
      field: customerField,
      text: 'number 2',
      found: customerHit,
    );
    while (tester.takeException() != null) {}
    expect(results(tester).position.viewportDimension, lessThan(30));
  });

  testWidgets('before 1.4.5, the product picker: the search box alone is '
      'taller than what the keyboard leaves', (tester) async {
    debugSidewaysLayoutsOff = true;
    addTearDown(() => debugSidewaysLayoutsOff = false);
    await search(
      tester,
      smallSideways,
      const ProductPickerScreen(title: 'Link the barcode'),
      field: productField,
      text: 'Sunflower oil 1 L',
      found: productHit,
    );
    final problems = SidewaysProblems();
    collectExceptions(tester, problems, 'the old layout');
    expect(problems.toString(), contains('overflowed'));
  });

  for (final phone in sidewaysPhones) {
    for (final language in sidewaysLanguages) {
      testWidgets('the customer picker: the search box is in the title bar '
          'and the customers found have the page ($phone, $language)',
          (tester) async {
        await search(
          tester,
          phone,
          const CustomerPickerScreen(),
          field: customerField,
          text: 'number 2',
          found: customerHit,
          language: language,
        );
        final problems = SidewaysProblems();
        collectExceptions(tester, problems, '$language $phone');
        problems.expectNone();
        expect(
          find.descendant(of: find.byType(AppBar), matching: customerField),
          findsOneWidget,
        );
        final usable = usableRect(tester);
        // Everything between the title bar and the keyboard is the list's.
        final list = results(tester);
        expect(list.position.viewportDimension, greaterThanOrEqualTo(75));
        // "New customer" first, as upright — and the customer found is a
        // drag away, above the keyboard.
        await tester.scrollUntilVisible(
          customerHit,
          40,
          scrollable: find.byWidget(list.widget),
        );
        await sidewaysSettle(tester, 2);
        await tester.ensureVisible(customerHit);
        await sidewaysSettle(tester, 2);
        final hit = tester.getRect(customerHit);
        expect(hit.top, greaterThanOrEqualTo(usable.top));
        expect(
          hit.center.dy,
          lessThan(usable.bottom),
          reason: 'the customer found at $hit, the keyboard at '
              '${usable.bottom}',
        );
        expect(
          tester
              .hitTestOnBinding(hit.center)
              .path
              .any((entry) => entry.target == tester.renderObject(customerHit)),
          isTrue,
          reason: 'a tap reaches the customer found',
        );
      });

      testWidgets('the product picker: the search box is in the title bar '
          'and the first product found is above the keyboard ($phone, '
          '$language)', (tester) async {
        await search(
          tester,
          phone,
          const ProductPickerScreen(title: 'Link the barcode'),
          field: productField,
          text: 'Sunflower oil 1 L',
          found: productHit,
          language: language,
        );
        final problems = SidewaysProblems();
        collectExceptions(tester, problems, '$language $phone');
        problems.expectNone();
        expect(
          find.descendant(of: find.byType(AppBar), matching: productField),
          findsOneWidget,
        );
        final usable = usableRect(tester);
        final hit = tester.getRect(productHit);
        expect(hit.top, greaterThanOrEqualTo(usable.top));
        // Its name is read whole, and a tap in its middle reaches it.
        final name = tester.getRect(
          find.descendant(
            of: productHit,
            matching: find.text(sidewaysProduct(1)),
          ),
        );
        expect(
          name.bottom,
          lessThanOrEqualTo(usable.bottom + 0.5),
          reason: 'the first product found at $hit (its name at $name), the '
              'keyboard at ${usable.bottom}',
        );
        expect(hit.center.dy, lessThan(usable.bottom));
        expect(
          tester
              .hitTestOnBinding(hit.center)
              .path
              .any((entry) => entry.target == tester.renderObject(productHit)),
          isTrue,
          reason: 'a tap reaches the first product found',
        );
      });
    }
  }

  testWidgets('turning the phone moves the search box: what was typed and '
      'the keyboard stay', (tester) async {
    resetSidewaysAtEnd(tester);
    await tester.runAsync(() => busyShop(database));
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(360, 640) * 2;
    await pumpSideways(
      tester,
      const CustomerPickerScreen(),
      database: database,
      language: 'en',
    );
    expect(
      find.descendant(of: find.byType(AppBar), matching: customerField),
      findsNothing,
      reason: 'upright the box is under the title, as it was',
    );
    await tester.enterText(customerField, 'number 2');
    await sidewaysSettle(tester, 6);
    final field = tester.state<EditableTextState>(
      find.descendant(of: customerField, matching: find.byType(EditableText)),
    );
    expect(field.widget.focusNode.hasFocus, isTrue);

    turnSideways(tester, smallSideways);
    await sidewaysSettle(tester, 6);
    expect(
      find.descendant(of: find.byType(AppBar), matching: customerField),
      findsOneWidget,
    );
    expect(
      tester.state<EditableTextState>(
        find.descendant(of: customerField, matching: find.byType(EditableText)),
      ),
      same(field),
      reason: 'the same box, moved',
    );
    expect(field.widget.controller.text, 'number 2');
    expect(field.widget.focusNode.hasFocus, isTrue);
    final problems = SidewaysProblems();
    collectExceptions(tester, problems, 'turned');
    problems.expectNone();
  });
}
