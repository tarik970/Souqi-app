import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/widgets/sideways.dart';

import 'landscape_kit.dart';

/// [FoldingColumn] (app 1.4.5): a page that is a column — a search box and
/// bars, then a list — on a phone held sideways. Upright it is that column,
/// to the pixel; sideways the rows above the list fold away with the first
/// drag, and turning the phone keeps what was typed and where the list was.
void main() {
  const rows = 40;

  /// A page like the invoices page: 244 dp of bars over a list.
  List<Widget> children(TextEditingController search) => [
        const SizedBox(key: ValueKey('bar-1'), height: 48, width: 300),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: TextField(key: const ValueKey('search'), controller: search),
        ),
        const SizedBox(key: ValueKey('bar-2'), height: 96, width: 200),
        const SizedBox(key: ValueKey('bar-3'), height: 40),
        Expanded(
          child: ListView.builder(
            key: const ValueKey('list'),
            itemCount: rows,
            itemBuilder: (context, index) => ListTile(
              key: ValueKey('row-$index'),
              title: Text('Row $index'),
              onTap: () {},
            ),
          ),
        ),
      ];

  Widget page(TextEditingController search, {bool folding = true}) =>
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(title: const Text('Invoices')),
          body: folding
              ? FoldingColumn(children: children(search))
              : Column(children: children(search)),
        ),
      );

  ScrollableState listOf(WidgetTester tester) => tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(const ValueKey('list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );

  void upright(WidgetTester tester) {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(360, 640) * 2;
    addTearDown(tester.view.reset);
  }

  testWidgets('upright it is the column it replaces: every box where it was',
      (tester) async {
    upright(tester);
    final search = TextEditingController();
    addTearDown(search.dispose);
    const keys = ['bar-1', 'search', 'bar-2', 'bar-3', 'list', 'row-0', 'row-3'];

    await tester.pumpWidget(page(search, folding: false));
    final column = {
      for (final key in keys) key: tester.getRect(find.byKey(ValueKey(key))),
    };
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(page(search));
    for (final key in keys) {
      expect(
        tester.getRect(find.byKey(ValueKey(key))),
        column[key],
        reason: key,
      );
    }
    expect(find.byType(NestedScrollView), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('before 1.4.5, a column on a phone held sideways: the list is '
      'a strip, and with the keyboard up the page overflows', (tester) async {
    resetSidewaysAtEnd(tester);
    turnSideways(tester, smallSideways);
    final search = TextEditingController();
    addTearDown(search.dispose);
    await tester.pumpWidget(page(search, folding: false));
    // 360 - 24 (status bar... not drawn here) - 56 (title bar) - the bars.
    expect(listOf(tester).position.viewportDimension, lessThan(60));
    final problems = SidewaysProblems();
    collectSqueezedLists(tester, problems, 'a column');
    expect(problems.toString(), contains('squeezed'));

    sidewaysKeyboardUp(tester, smallSideways, up: true);
    await tester.pump();
    expect('${tester.takeException()}', contains('overflowed'));
  });

  testWidgets('sideways the bars fold away with the first drag on the list, '
      'and come back at its top', (tester) async {
    resetSidewaysAtEnd(tester);
    turnSideways(tester, smallSideways);
    final search = TextEditingController();
    addTearDown(search.dispose);
    await tester.pumpWidget(page(search));
    expect(tester.takeException(), isNull);
    final problems = SidewaysProblems();
    collectSqueezedLists(tester, problems, 'folding');
    problems.expectNone();

    final body = tester.getRect(find.byType(FoldingColumn));
    expect(tester.getRect(find.byKey(const ValueKey('bar-1'))).top, body.top);
    // The top of the list shows under the bars.
    final first = find.byKey(const ValueKey('row-0'));
    expect(tester.getRect(first).top, lessThan(body.bottom));

    // One drag up, started on the list: the bars go first…
    await tester.dragFrom(
      Offset(body.center.dx, body.bottom - 16),
      const Offset(0, -200),
    );
    await tester.pump();
    expect(
      tester.getRect(find.byKey(const ValueKey('bar-1'))).bottom,
      lessThan(body.top - 100),
      reason: 'the bars scrolled away with the drag on the list',
    );
    expect(listOf(tester).position.pixels, 0, reason: 'the list not yet');

    // …then the list has the whole page and scrolls to its end.
    await tester.dragFrom(body.center, const Offset(0, -200));
    await tester.pump();
    expect(tester.getRect(find.byKey(const ValueKey('list'))).top, body.top);
    expect(listOf(tester).position.viewportDimension, body.height);
    expect(listOf(tester).position.pixels, greaterThan(0));
    final last = find.byKey(const ValueKey('row-${rows - 1}'));
    await tester.scrollUntilVisible(
      last,
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    // (The last step of "scroll until visible" is a jump: one frame draws
    // it.)
    await tester.pump();
    expect(tester.getRect(last).bottom, lessThanOrEqualTo(body.bottom + 0.5));

    // Back at the top of the list, the bars are back.
    for (var i = 0; i < 30; i++) {
      await tester.dragFrom(body.center, const Offset(0, 250));
      await tester.pump();
    }
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getRect(find.byKey(const ValueKey('bar-1'))).top, body.top);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sideways with the keyboard up nothing overflows, and the box '
      'being typed in is on the screen', (tester) async {
    resetSidewaysAtEnd(tester);
    turnSideways(tester, smallSideways);
    final search = TextEditingController();
    addTearDown(search.dispose);
    await tester.pumpWidget(page(search));
    await tester.tap(find.byKey(const ValueKey('search')));
    await tester.pump();
    sidewaysKeyboardUp(tester, smallSideways, up: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byKey(const ValueKey('search')), 'sugar');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    final usable = usableRect(tester);
    final field = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('search')),
        matching: find.byType(EditableText),
      ),
    );
    expect(field.top, greaterThanOrEqualTo(usable.top));
    expect(field.bottom, lessThanOrEqualTo(usable.bottom));
  });

  testWidgets('turning the phone moves the rows: what was typed, the focus '
      'and the place in the list stay', (tester) async {
    upright(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 1.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final search = TextEditingController();
    addTearDown(search.dispose);
    await tester.pumpWidget(page(search));
    await tester.enterText(find.byKey(const ValueKey('search')), 'sugar');
    await tester.pump();
    listOf(tester).position.jumpTo(300);
    await tester.pump();
    final field = tester.state<EditableTextState>(find.byType(EditableText));
    expect(field.widget.focusNode.hasFocus, isTrue);

    // Sideways…
    tester.view.physicalSize = smallSideways.size * 2;
    await tester.pump();
    await tester.pump();
    expect(find.byType(NestedScrollView), findsOneWidget);
    // The list is where it was — row 300 dp down — so the rows above it are
    // folded away: there, but off the screen (a finder skips what a scroll
    // view does not show unless it is told not to).
    expect(find.text('sugar', skipOffstage: false), findsOneWidget);
    expect(
      tester.state<EditableTextState>(
        find.byType(EditableText, skipOffstage: false),
      ),
      same(field),
      reason: 'the same search box, moved',
    );
    expect(field.widget.focusNode.hasFocus, isTrue);
    expect(listOf(tester).position.pixels, 300);

    // …and upright again.
    tester.view.physicalSize = const Size(360, 640) * 2;
    await tester.pump();
    await tester.pump();
    expect(find.byType(NestedScrollView), findsNothing);
    expect(
      tester.state<EditableTextState>(find.byType(EditableText)),
      same(field),
    );
    expect(field.widget.focusNode.hasFocus, isTrue);
    expect(listOf(tester).position.pixels, 300);
    expect(tester.takeException(), isNull);
  });
}
