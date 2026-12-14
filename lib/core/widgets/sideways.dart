import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// A PHONE HELD SIDEWAYS (app 1.4.5).
///
/// Sideways, a phone's window is wide and very short: 640×360 on a small one,
/// 780×360 or 870×390 on a tall modern one — and of those 360 the status bar
/// and the app bar take 80, a keyboard another 200. A screen laid out as one
/// column for an upright phone then has no height left for the part that
/// matters (the sale screen's cart was squeezed to nothing between the
/// favorites bar, the search box and the totals panel).
///
/// The few screens that have a layout of their own for it ask this ONE
/// question. It is deliberately not "is the window wider than tall":
///
/// * a tablet on its side has all the height the column needs, and keeps it
///   (under [sidewaysMaxHeight] of height is a phone);
/// * a narrow window — two apps side by side — is short but has no width to
///   split in two (at least [sidewaysMinWidth] wide);
/// * the size is the WINDOW's, with or without the keyboard, so the answer
///   never flips while typing.
bool isSidewaysPhone(BuildContext context) {
  if (debugSidewaysLayoutsOff) return false;
  final size = MediaQuery.sizeOf(context);
  return size.width > size.height &&
      size.height < sidewaysMaxHeight &&
      size.width >= sidewaysMinWidth;
}

/// See [isSidewaysPhone].
const double sidewaysMaxHeight = 500;
const double sidewaysMinWidth = 560;

/// TESTS ONLY: every screen keeps its upright layout whatever the window —
/// what a phone held sideways showed before app 1.4.5. The tests of the
/// sideways layouts turn it on to show the fault those layouts are for (a
/// test that passes with and without the fix guards nothing); nothing in
/// the app sets it.
@visibleForTesting
bool debugSidewaysLayoutsOff = false;

/// Keeps the whole app between what the phone has at its SIDES when it is
/// held sideways: the navigation bar of a phone with three buttons, and the
/// camera cutout. A `Scaffold` keeps only its app bar out of them — the
/// body, a form's fields, a sheet's buttons and a dialog would lie under
/// the buttons or behind the camera.
///
/// It sits in `MaterialApp.builder`, above every screen, dialog and sheet,
/// and paints the strips it leaves in the app's background. Upright, a phone
/// has nothing at its sides: the padding is zero and this is its child, in
/// the same place of the tree (the widgets are the same either way, so
/// turning the phone rebuilds nothing below).
///
/// DIALOGS, sideways only: a dialog keeps 24 dp free above and below itself
/// — of the 136 a raised keyboard leaves under the status bar that is a
/// third, and the field being typed in showed as a strip. Sideways they keep
/// [sidewaysDialogInsets] instead; upright the theme is the app's own,
/// untouched.
class SideSafeArea extends StatelessWidget {
  const SideSafeArea({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: SafeArea(
        top: false,
        bottom: false,
        // Always there, so that turning the phone changes a value and not
        // the shape of the tree above every screen.
        child: Theme(
          data: isSidewaysPhone(context)
              ? theme.copyWith(
                  dialogTheme: theme.dialogTheme.copyWith(
                    insetPadding: sidewaysDialogInsets,
                    actionsPadding: sidewaysDialogActionsPadding,
                  ),
                )
              : theme,
          child: child,
        ),
      ),
    );
  }
}

/// A PAGE THAT IS A COLUMN — fixed rows (a search box, a row of filters, a
/// summary), then a list that takes the rest — ON A PHONE HELD SIDEWAYS.
///
/// A column gives its list what the fixed rows leave. Sideways a page has
/// 280 dp, and 80 with the keyboard up: the invoices page's rows alone took
/// 244, so its list was a strip 36 dp high that could not be scrolled, and
/// with the keyboard up every such page overflowed (yellow and black stripes
/// over the search box being typed in).
///
/// It is used exactly like the [Column] it replaces — the same children,
/// ONE of them [Expanded] (the list) — and UPRIGHT IT IS THAT COLUMN: the
/// same boxes in the same places, nothing drawn differently.
///
/// SIDEWAYS the rows above the list FOLD AWAY: they scroll off with the
/// first drag on the list, which then has the whole page, and come back at
/// its top — one scroll, not a list inside a page that scrolls (which would
/// leave the list its strip). Nothing can overflow: the rows are in the
/// scroll view, however tall they are. What stands after the list in the
/// column (a bar at the foot of the page) stays where it is.
///
/// THE LIST must scroll with the page's own controller — a `ListView`
/// without a `controller:` does. One with a controller of its own still
/// works, but then only a drag on the rows above folds them away.
///
/// TURNING THE PHONE: every row hangs on a key of its own and is MOVED —
/// what is typed in a search box, its focus and the keyboard stay. The list
/// is drawn again (what it shows comes from the page, not from the list)
/// and scrolled back to where it was.
class FoldingColumn extends StatefulWidget {
  const FoldingColumn({
    super.key,
    this.crossAxisAlignment = CrossAxisAlignment.center,
    required this.children,
  });

  final CrossAxisAlignment crossAxisAlignment;

  /// As a [Column]'s: the fixed rows, the [Expanded] list, then at most the
  /// rows that stay at the foot of the page.
  final List<Widget> children;

  @override
  State<FoldingColumn> createState() => _FoldingColumnState();
}

class _FoldingColumnState extends State<FoldingColumn> {
  final _rows = <GlobalKey>[];

  /// The list is NOT moved when the phone is turned, as the rows are: a
  /// list that scrolls with the page's own controller cannot be handed to
  /// the folding scroll view's (Flutter refuses the scroll position of the
  /// one in the other — an assertion in a test, an error on a phone). It
  /// has one key upright and another sideways, so it is drawn again, and
  /// [_keepPlace] scrolls it back to where it was.
  final _uprightList = GlobalKey(debugLabel: 'folding column: list, upright');
  final _sidewaysList = GlobalKey(
    debugLabel: 'folding column: list, sideways',
  );

  /// How the column was drawn last; null before the first time.
  bool? _wasSideways;

  /// The least height the list is laid out in while the rows above it are
  /// not folded away (what does not scroll — "nothing found" under a
  /// picture, a spinner — needs some, also with the keyboard up, when the
  /// page itself has 80 dp; a list is given the page by the first drag).
  static const double _leastList = 200;

  GlobalKey _row(int index) {
    while (_rows.length <= index) {
      _rows.add(GlobalKey(debugLabel: 'folding column: row ${_rows.length}'));
    }
    return _rows[index];
  }

  /// The first thing under [key] that scrolls up and down: the list.
  static ScrollPosition? _listUnder(GlobalKey key) {
    ScrollPosition? found;
    void visit(Element element) {
      if (found != null) return;
      if (element is StatefulElement) {
        final state = element.state;
        if (state is ScrollableState &&
            axisDirectionToAxis(state.axisDirection) == Axis.vertical) {
          found = state.position;
          return;
        }
      }
      element.visitChildren(visit);
    }

    final under = key.currentContext;
    if (under is Element) under.visitChildren(visit);
    return found;
  }

  /// Called while the column is built: if the phone was turned since the
  /// last time, the list that is about to be drawn anew is scrolled to
  /// where the old one is (sideways that also folds the rows away — the
  /// place in the list is what the seller was looking at).
  void _keepPlace({required bool sideways}) {
    final was = _wasSideways;
    _wasSideways = sideways;
    if (was == null || was == sideways) return;
    final before = _listUnder(was ? _sidewaysList : _uprightList);
    if (before == null || !before.hasPixels || before.pixels <= 0) return;
    final place = before.pixels;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _wasSideways != sideways) return;
      final list = _listUnder(sideways ? _sidewaysList : _uprightList);
      if (list == null || !list.hasContentDimensions) return;
      list.jumpTo(
        place.clamp(list.minScrollExtent, list.maxScrollExtent).toDouble(),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final children = widget.children;
    final at = children.indexWhere((child) => child is Expanded);
    assert(
      at >= 0 && children.whereType<Flexible>().length == 1,
      'A FoldingColumn has exactly one Expanded child: its list.',
    );
    if (at < 0) {
      return Column(
        crossAxisAlignment: widget.crossAxisAlignment,
        children: children,
      );
    }
    final expanded = children[at] as Expanded;
    final sideways = isSidewaysPhone(context);
    _keepPlace(sideways: sideways);
    final list = KeyedSubtree(
      key: sideways ? _sidewaysList : _uprightList,
      child: expanded.child,
    );
    final above = [
      for (var i = 0; i < at; i++)
        KeyedSubtree(key: _row(i), child: children[i]),
    ];
    final below = [
      for (var i = at + 1; i < children.length; i++)
        KeyedSubtree(key: _row(i), child: children[i]),
    ];

    if (!sideways) {
      return Column(
        crossAxisAlignment: widget.crossAxisAlignment,
        children: [
          ...above,
          Expanded(flex: expanded.flex, child: list),
          ...below,
        ],
      );
    }
    final folding = LayoutBuilder(
      // [view]: what the page gives the rows and the list together.
      builder: (context, view) => NestedScrollView(
        headerSliverBuilder: (context, _) => [
          SliverToBoxAdapter(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: widget.crossAxisAlignment,
              children: above,
            ),
          ),
        ],
        body: LayoutBuilder(
          // [left]: what the rows leave the list — nothing at all while
          // they fill the page, the whole of [view] once they are folded
          // away.
          builder: (context, left) {
            // Folded away: the list has the page, to the pixel (its last
            // row is reached). Until then it is laid out in at least
            // [_leastList] and shows its top: a column inside it ("nothing
            // found" under a picture) does not overflow in a strip, and
            // the first drag gives it the page.
            final whole = left.maxHeight >= view.maxHeight - 0.5;
            final height =
                whole ? left.maxHeight : math.max(left.maxHeight, _leastList);
            return ClipRect(
              child: OverflowBox(
                alignment: Alignment.topCenter,
                minHeight: height,
                maxHeight: height,
                child: list,
              ),
            );
          },
        ),
      ),
    );
    if (below.isEmpty) return folding;
    return Column(
      crossAxisAlignment: widget.crossAxisAlignment,
      children: [Expanded(child: folding), ...below],
    );
  }
}

/// A SEARCH BOX IN THE TITLE BAR of a phone held sideways: [decoration] as
/// a light box on the bar's colour, low enough for the bar's 56 dp at any
/// system font.
///
/// A page that opens with the keyboard up to search (a picker) has 80 dp
/// under its title bar sideways: with the search box in them, nothing it
/// finds can be seen. Such a page shows the box as the bar's title instead
/// (and its own title not at all), as the sale screen does.
InputDecoration sidewaysAppBarSearch(
  BuildContext context,
  InputDecoration decoration,
) =>
    decoration.copyWith(
      isDense: true,
      filled: true,
      fillColor: Theme.of(context).colorScheme.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
    );

/// What a dialog keeps free around itself on a phone held sideways (the
/// default is 40 at the sides and 24 above and below).
const EdgeInsets sidewaysDialogInsets = EdgeInsets.symmetric(
  horizontal: 40,
  vertical: 6,
);

/// Under a dialog's buttons on a phone held sideways (the default is 24):
/// with the keyboard up a dialog has 124 dp, and what the buttons do not
/// take is where its field is typed in.
const EdgeInsets sidewaysDialogActionsPadding = EdgeInsets.fromLTRB(
  24,
  0,
  24,
  8,
);

/// A BOTTOM SHEET WITH A FIELD, ON A PHONE HELD SIDEWAYS.
///
/// A sheet that scrolls usually makes room for the keyboard INSIDE its
/// scroll view (a bottom padding as high as the keyboard): the sheet's
/// colour then reaches down behind the keyboard, and upright the field
/// being typed in is well above it. Sideways the sheet is the whole window,
/// its scroll view reaches 200 dp under the keyboard — and "showing" the
/// focused field only means bringing it into that view: it stayed BEHIND
/// the keyboard, and what was typed could not be seen.
///
/// This is the sheet's scroll view — used like the `SingleChildScrollView`
/// it replaces. Sideways it ENDS AT THE KEYBOARD (a padding around it), so
/// a field that is shown is shown above the keyboard; the sheet's own
/// [padding] then leaves the keyboard out: it asks [keyboard] for what to
/// add. Upright nothing changes: the padding around is nothing, and
/// [keyboard] is the keyboard's height as before.
class SheetScrollView extends StatelessWidget {
  const SheetScrollView({super.key, this.padding, required this.child});

  /// The scroll view's own padding; its bottom is `… + keyboard(context)`.
  final EdgeInsetsGeometry? padding;
  final Widget child;

  /// What the sheet adds to its bottom padding for the keyboard: all of it
  /// upright, nothing sideways (see the class).
  static double keyboard(BuildContext context) =>
      isSidewaysPhone(context) ? 0 : MediaQuery.viewInsetsOf(context).bottom;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(
          bottom: isSidewaysPhone(context)
              ? MediaQuery.viewInsetsOf(context).bottom
              : 0,
        ),
        child: SingleChildScrollView(padding: padding, child: child),
      );
}
