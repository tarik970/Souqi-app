import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/widgets/sideways.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/features/invoice/invoice_providers.dart'
    show nativeBridgeProvider;
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/db_test_utils.dart';
import '../invoice_test_utils.dart' show FakeNativeBridge;
import '../turkish_test_kit.dart' show loadAppFonts;

/// A PHONE HELD SIDEWAYS (app 1.4.5) — THE KIT OF THE LANDSCAPE MATRIX.
///
/// Every screen, dialog and sheet of the app is drawn on a phone turned on
/// its side — a small one (640×360, three buttons at the side) and a tall
/// modern one (780×360, a camera cutout at one side and the gesture bar
/// below) — with the app's REAL fonts and theme, at the system font 1.0 and
/// 1.3, in English, Arabic and Turkish, and where there is a text field
/// with the keyboard up as well (200 dp of the 360). (English on both phones
/// at both fonts; Arabic and Turkish where the least fits — the small phone
/// at the large font. See [checkSideways].) It fails on:
///
///   * anything that overflows or throws while being laid out;
///   * a list squeezed to nothing between its neighbours (the sale screen's
///     cart could not be scrolled: it had no height left);
///   * a button, a field or a row that can be neither seen nor scrolled to —
///     lying under the keyboard, under the phone's own bars, or cut off by
///     the bottom of the screen.
///
/// TO ADD A SCREEN: one [SidewaysScreen] in the list of one of the
/// `…_screens_test.dart` files beside this one —
///
///     SidewaysScreen(
///       'who is selling',
///       seed: (database) => UserRepository(database.db).add(...),
///       build: () => const WhoIsSellingScreen(),
///     ),
///
/// A dialog or a sheet is added to test/features/dialogs_close_test.dart as
/// before: the `dialogs_sideways_N_test.dart` files run that list (see
/// dialogs_sideways_kit.dart), opened the same way and then turned sideways.

/// One phone on its side: the window and what the system draws over it.
class SidewaysPhone {
  const SidewaysPhone(this.name, this.size, this.bars);

  final String name;
  final Size size;

  /// The status bar (top), the navigation bar (a side with three buttons,
  /// the bottom with gestures) and the camera cutout (a side).
  final EdgeInsets bars;

  @override
  String toString() => name;
}

/// A small phone with three-button navigation: the buttons are at the side.
const smallSideways = SidewaysPhone(
  '640x360',
  Size(640, 360),
  EdgeInsets.only(top: 24, right: 48),
);

/// A tall modern phone: the camera cutout at the other side, the gesture
/// bar below.
const tallSideways = SidewaysPhone(
  '780x360',
  Size(780, 360),
  EdgeInsets.only(top: 24, left: 32, bottom: 20),
);

const sidewaysPhones = [smallSideways, tallSideways];
const sidewaysFontScales = [1.0, 1.3];
const sidewaysLanguages = ['en', 'ar', 'tr'];

/// What a keyboard takes of a phone on its side.
const double sidewaysKeyboard = 200;

const double _dpr = 2;

/// The fonts the app is drawn with; once per test file.
Future<void> setUpSideways() async {
  sqfliteFfiInit();
  await loadAppFonts();
}

/// Turns the test's window into [phone], on its side.
void turnSideways(WidgetTester tester, SidewaysPhone phone) {
  tester.view.devicePixelRatio = _dpr;
  tester.view.physicalSize = phone.size * _dpr;
  _setBars(tester, phone, keyboard: false);
}

void _setBars(
  WidgetTester tester,
  SidewaysPhone phone, {
  required bool keyboard,
  double height = sidewaysKeyboard,
}) {
  FakeViewPadding bars({required bool bottom}) => FakeViewPadding(
        left: phone.bars.left * _dpr,
        top: phone.bars.top * _dpr,
        right: phone.bars.right * _dpr,
        bottom: bottom ? phone.bars.bottom * _dpr : 0,
      );
  tester.view.viewPadding = bars(bottom: true);
  // Android: what the keyboard covers is no longer "padding".
  tester.view.padding = bars(bottom: !keyboard);
  tester.view.viewInsets = keyboard
      ? FakeViewPadding(bottom: height * _dpr)
      : FakeViewPadding.zero;
}

/// Raises or lowers the keyboard over [phone] ([height]: a taller or a
/// shorter one than [sidewaysKeyboard]).
void sidewaysKeyboardUp(
  WidgetTester tester,
  SidewaysPhone phone, {
  required bool up,
  double height = sidewaysKeyboard,
}) =>
    _setBars(tester, phone, keyboard: up, height: height);

/// Puts the window, the font and the bars back at the end of a test.
void resetSidewaysAtEnd(WidgetTester tester) {
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// Frames interleaved with real time, for what a sqflite future needs.
Future<void> sidewaysSettle(WidgetTester tester, [int rounds = 12]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  await tester.pump();
}

/// A change of window, font or keyboard, drawn to its end: the animations a
/// keyboard starts (a dialog moves up over 100 ms) and nothing from the
/// database.
Future<void> _redraw(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  // (And real time: a wider window draws rows that were not there, and a
  // row may read the database when it is first drawn.)
  await sidewaysSettle(tester, 2);
}

/// The app around a screen of the matrix: the theme and fonts of the real
/// app, its language taken from [appLocaleProvider] (so a test can change it
/// while a dialog is open), and the [SideSafeArea] the real app has above
/// every screen.
class SidewaysApp extends ConsumerWidget {
  const SidewaysApp({super.key, required this.home});

  final Widget home;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(appLocaleProvider);
    return MaterialApp(
      locale: locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildTheme(locale.languageCode),
      builder: (context, child) => SideSafeArea(child: child!),
      home: home,
    );
  }
}

/// What the matrix found wrong, kept until the end of the test so that one
/// run names everything.
class SidewaysProblems {
  final _lines = <String>[];

  void add(String where, String what) {
    final line = '[$where] $what';
    if (!_lines.contains(line)) _lines.add(line);
  }

  bool get isEmpty => _lines.isEmpty;

  @override
  String toString() => _lines.join('\n');

  void expectNone() {
    if (_lines.isEmpty) return;
    fail('${_lines.length} problem(s) on a phone held sideways:\n'
        '${_lines.join('\n')}');
  }
}

// ---------------------------------------------------------------------------
// The checks
// ---------------------------------------------------------------------------

/// Whatever was thrown while the last frames were drawn — an overflow names
/// the row that overflowed.
void collectExceptions(
  WidgetTester tester,
  SidewaysProblems problems,
  String where,
) {
  for (var i = 0; i < 8; i++) {
    final error = tester.takeException();
    if (error == null) return;
    final culprits = <String>[];
    void visit(RenderObject node) {
      if (node.toStringShort().contains('OVERFLOWING')) {
        final creator = node.debugCreator;
        final chain = creator is DebugCreator
            ? creator.element.debugGetCreatorChain(12)
            : '$creator';
        culprits.add('${node.paintBounds.size} in $chain');
      }
      node.visitChildren(visit);
    }

    visit(tester.binding.rootElement!.renderObject!);
    final text = '$error'.split('\n').take(3).join(' ');
    problems.add(
      where,
      culprits.isEmpty ? text : '$text <- ${culprits.join(' | ')}',
    );
  }
}

/// The part of the window a finger can use: between the status bar, the
/// phone's bars at the sides and below, and the keyboard.
Rect usableRect(WidgetTester tester) {
  final view = tester.view;
  final dpr = view.devicePixelRatio;
  final size = view.physicalSize / dpr;
  final bottom = [
    view.viewInsets.bottom,
    view.viewPadding.bottom,
  ].reduce((a, b) => a > b ? a : b);
  return Rect.fromLTRB(
    view.viewPadding.left / dpr,
    view.viewPadding.top / dpr,
    size.width - view.viewPadding.right / dpr,
    size.height - bottom / dpr,
  );
}

/// Whether [element] belongs to the route on top (the page under a dialog
/// is not to be reached) and is not switched off by an ancestor.
bool _isLive(Element element) {
  var live = true;
  var inRoute = false;
  element.visitAncestorElements((ancestor) {
    final widget = ancestor.widget;
    if (widget is IgnorePointer && widget.ignoring ||
        widget is AbsorbPointer && widget.absorbing ||
        widget is Offstage && widget.offstage ||
        widget is Opacity && widget.opacity == 0 ||
        widget is Visibility && !widget.visible) {
      live = false;
      return false;
    }
    if (widget.runtimeType.toString() == '_ModalScopeStatus') {
      inRoute = true;
      // ignore: avoid_dynamic_calls
      live = (widget as dynamic).isCurrent as bool;
      return false;
    }
    return true;
  });
  return live && inRoute;
}

/// What a seller taps or types in.
bool _isControl(Widget widget) =>
    widget is ButtonStyleButton ||
    widget is EditableText ||
    widget is Switch ||
    widget is Checkbox ||
    widget is Radio ||
    widget is DropdownButton ||
    widget is PopupMenuButton ||
    widget is FloatingActionButton ||
    (widget is InkResponse &&
        (widget.onTap != null || widget.onLongPress != null)) ||
    (widget is GestureDetector && widget.onTap != null);

String _describe(Element element) {
  final texts = <String>[];
  void visit(Element child) {
    if (texts.length >= 2) return;
    final widget = child.widget;
    if (widget is Text && widget.data != null) texts.add(widget.data!);
    if (widget is Icon && texts.isEmpty) texts.add('${widget.icon}');
    if (widget is EditableText) texts.add('field "${widget.controller.text}"');
    child.visitChildren(visit);
  }

  if (element.widget is EditableText) {
    final field = element.findAncestorWidgetOfExactType<TextField>();
    final hint = field?.decoration?.labelText ?? field?.decoration?.hintText;
    texts.add('field ${hint ?? field?.key ?? ''}');
  } else {
    element.visitChildren(visit);
  }
  final key = element.widget.key;
  return '${element.widget.runtimeType}'
      '${key == null ? '' : ' $key'} "${texts.join(' / ')}"';
}

List<Element> _controls(WidgetTester tester) => [
      for (final element in find.byWidgetPredicate(_isControl).evaluate())
        if (_isLive(element)) element,
    ];

/// Whether a tap in the middle of [element] reaches it, inside [usable].
bool _tapReaches(WidgetTester tester, Element element, Rect usable) {
  final render = element.renderObject;
  if (render is! RenderBox || !render.attached || !render.hasSize) return false;
  if (render.size.isEmpty) return true; // nothing to tap: collapsed on purpose
  final center = render.localToGlobal(render.size.center(Offset.zero));
  if (!usable.contains(center)) return false;
  final result = tester.hitTestOnBinding(center);
  return result.path.any((entry) => entry.target == render);
}

/// The lists of the route on top that scroll up and down — not the inside of
/// a text field.
List<ScrollableState> _verticalScrollables(WidgetTester tester) => [
      for (final element in find.byType(Scrollable).evaluate())
        if (element is StatefulElement &&
            element.state is ScrollableState &&
            axisDirectionToAxis(
                  (element.state as ScrollableState).axisDirection,
                ) ==
                Axis.vertical &&
            element.findAncestorWidgetOfExactType<EditableText>() == null &&
            _isLive(element))
          element.state as ScrollableState,
    ];

/// A list with something to scroll and no height to scroll it in.
void collectSqueezedLists(
  WidgetTester tester,
  SidewaysProblems problems,
  String where,
) {
  for (final scrollable in _verticalScrollables(tester)) {
    final position = scrollable.position;
    if (!position.hasContentDimensions || !position.hasViewportDimension) {
      continue;
    }
    if (position.maxScrollExtent > 0 && position.viewportDimension < 40) {
      problems.add(
        where,
        'a list is squeezed to ${position.viewportDimension.toStringAsFixed(0)}'
        ' dp of height: ${scrollable.context.widget.key ?? ''} '
        '${(scrollable.context as Element).debugGetCreatorChain(8)}',
      );
    }
  }
}

/// Every button, field and row of the route on top can be seen or scrolled
/// to — and tapped there: each list is scrolled from its top to its end
/// (which also draws the rows a lazy list had not built yet), then whatever
/// is still out of reach is asked to show itself.
Future<void> collectUnreachable(
  WidgetTester tester,
  SidewaysProblems problems,
  String where,
) async {
  final usable = usableRect(tester);
  final reached = <Element>{};

  void look() {
    for (final element in _controls(tester)) {
      if (reached.contains(element)) continue;
      if (_tapReaches(tester, element, usable)) reached.add(element);
    }
  }

  look();
  for (final scrollable in _verticalScrollables(tester).take(3)) {
    if (!scrollable.mounted) continue;
    final position = scrollable.position;
    if (!position.hasContentDimensions || position.maxScrollExtent <= 0) {
      continue;
    }
    final step = (position.viewportDimension * 0.7).clamp(24.0, 400.0);
    var target = position.minScrollExtent;
    for (var i = 0; i < 80; i++) {
      if (!scrollable.mounted) break;
      position.jumpTo(target.clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ));
      // (Real time too: a row that is first drawn now may read the
      // database.)
      await sidewaysSettle(tester, 2);
      collectExceptions(tester, problems, '$where, scrolled');
      look();
      if (target >= position.maxScrollExtent) break;
      target += step;
    }
  }

  for (final element in _controls(tester)) {
    if (reached.contains(element) || !element.mounted) continue;
    if (Scrollable.maybeOf(element) != null) {
      for (final alignment in [0.5, 0.0, 1.0]) {
        if (!element.mounted) break;
        Scrollable.ensureVisible(element, alignment: alignment);
        await sidewaysSettle(tester, 1);
        if (element.mounted && _tapReaches(tester, element, usable)) {
          reached.add(element);
          break;
        }
      }
    }
    if (!element.mounted || reached.contains(element)) continue;
    final render = element.renderObject;
    final rect = render is RenderBox && render.hasSize
        ? render.localToGlobal(Offset.zero) & render.size
        : Rect.zero;
    problems.add(
      where,
      'cannot be reached: ${_describe(element)} at '
      '${rect.left.toStringAsFixed(0)},${rect.top.toStringAsFixed(0)} '
      '${rect.width.toStringAsFixed(0)}x${rect.height.toStringAsFixed(0)} '
      '(usable ${usable.left.toStringAsFixed(0)},'
      '${usable.top.toStringAsFixed(0)} - '
      '${usable.right.toStringAsFixed(0)},'
      '${usable.bottom.toStringAsFixed(0)})',
    );
  }
  collectExceptions(tester, problems, '$where, reaching');
}

/// Whether the route on top has a field a keyboard would come up for.
bool hasTextField(WidgetTester tester) => find
    .byType(EditableText)
    .evaluate()
    .any((element) => _isLive(element));

/// What is on screen now, on every phone at every font size: in the
/// language it is shown in ([language] only names it in the messages).
///
/// Everywhere: nothing overflows, no list is squeezed away. On the small
/// phone at the large font — where the least fits — also: everything can be
/// reached, keyboard down and (with a text field on screen) keyboard up.
///
/// [everyPhone] false: only there, where the least fits. A phone held
/// sideways is short of HEIGHT, and a language changes the height of little
/// — so the matrix looks at every phone and font in English and only at the
/// tightest in the others (the time of a run is theirs to pay).
Future<void> checkSideways(
  WidgetTester tester,
  SidewaysProblems problems, {
  required String language,
  bool keyboard = true,
  bool everyPhone = true,
  List<SidewaysPhone> phones = sidewaysPhones,
  List<double> fontScales = sidewaysFontScales,
}) async {
  for (final phone in phones) {
    for (final scale in fontScales) {
      final deep = phone == phones.first && scale == fontScales.last;
      if (!deep && !everyPhone) continue;
      turnSideways(tester, phone);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      final where = '$language ${phone.name} x$scale';
      await _redraw(tester);
      collectExceptions(tester, problems, where);
      collectSqueezedLists(tester, problems, where);
      if (deep) await collectUnreachable(tester, problems, where);

      if (keyboard && hasTextField(tester)) {
        sidewaysKeyboardUp(tester, phone, up: true);
        await _redraw(tester);
        collectExceptions(tester, problems, '$where, keyboard');
        // (Not the squeezed lists: under a keyboard that takes 200 of the
        // 360 dp, a page with a search box above its list has room for the
        // box and little else — as on any phone held sideways. What it must
        // do is not overflow, and show the list again when the keyboard
        // goes. The sale screen is held to more in sale_sideways_test.)
        if (deep) {
          await collectUnreachable(tester, problems, '$where, keyboard');
        }
        sidewaysKeyboardUp(tester, phone, up: false);
        await _redraw(tester);
        collectExceptions(tester, problems, '$where, keyboard down again');
      }
    }
  }
}

// ---------------------------------------------------------------------------
// The matrix of screens
// ---------------------------------------------------------------------------

/// One screen of the app and what it needs to be drawn.
class SidewaysScreen {
  const SidewaysScreen(
    this.name, {
    required this.build,
    this.seed,
    this.features = const [],
    this.overrides,
    this.keyboard = true,
    this.ready,
  });

  final String name;

  /// The rows the screen shows, written before it is drawn (it runs outside
  /// the test's fake time: plain awaits).
  final Future<void> Function(AppDatabase database)? seed;

  /// The opt-in features ([FeatureGate.switchOn]) the screen belongs to.
  final List<Feature> features;

  final Widget Function() build;

  /// What the scope overrides besides the database, the language, the
  /// bridge to Android and the key store.
  final List<Override> Function(AppDatabase database)? overrides;

  /// False for a screen whose fields must not be given a keyboard here.
  final bool keyboard;

  /// What to do once the screen is drawn, before it is looked at (open a
  /// tab, fill the cart).
  final Future<void> Function(WidgetTester tester)? ready;
}

/// Where the card-code key lives in a test (the Android Keystore in the
/// app): one for a whole test, so that what a seed encrypts the screens of
/// every language can read. [sidewaysScreens] renews it for each test.
InMemoryKeyStore sidewaysKeys = InMemoryKeyStore();

/// Draws [home] over [database] in [language], as the app would.
Future<void> pumpSideways(
  WidgetTester tester,
  Widget home, {
  required AppDatabase database,
  required String language,
  List<Override> overrides = const [],
}) async {
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        databaseProvider.overrideWithValue(database),
        appLocaleProvider.overrideWith(
          () => AppLocaleNotifier(Locale(language)),
        ),
        nativeBridgeProvider.overrideWithValue(FakeNativeBridge()),
        secretKeyStoreProvider.overrideWithValue(sidewaysKeys),
        ...overrides,
      ],
      child: SidewaysApp(home: home),
    ),
  );
  await sidewaysSettle(tester);
}

/// One test per screen of [screens]: seeded once, then drawn in each
/// language and looked at on every phone at every font size.
void sidewaysScreens(List<SidewaysScreen> screens) {
  late AppDatabase database;

  setUp(() async {
    sidewaysKeys = InMemoryKeyStore();
    database = await openTestDb();
  });
  tearDown(() async {
    FeatureGate.reset();
    DeviceGate.reset();
    RegionFormats.reset();
    await database.close();
  });

  for (final screen in screens) {
    testWidgets('sideways: ${screen.name}', (tester) async {
      resetSidewaysAtEnd(tester);
      if (screen.features.isNotEmpty) FeatureGate.switchOn(screen.features);
      final seed = screen.seed;
      if (seed != null) await tester.runAsync(() => seed(database));
      final problems = SidewaysProblems();
      for (final language in sidewaysLanguages) {
        turnSideways(tester, sidewaysPhones.first);
        tester.platformDispatcher.textScaleFactorTestValue = 1.0;
        await pumpSideways(
          tester,
          screen.build(),
          database: database,
          language: language,
          overrides: screen.overrides?.call(database) ?? const [],
        );
        await screen.ready?.call(tester);
        collectExceptions(tester, problems, '$language, first frame');
        await checkSideways(
          tester,
          problems,
          language: language,
          keyboard: screen.keyboard,
          everyPhone: language == sidewaysLanguages.first,
        );
      }
      await sidewaysRest(tester);
      problems.expectNone();
    });
  }
}

/// The end of a test of the matrix: what the last frames asked the database
/// is answered before the test is over (a read that is still under way
/// leaves sqflite's timer behind, and the test fails for that alone).
Future<void> sidewaysRest(WidgetTester tester) => sidewaysSettle(tester);
