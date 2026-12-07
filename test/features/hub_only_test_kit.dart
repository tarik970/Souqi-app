import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/widgets/hub_only_notice.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/features/customers/customers_providers.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/users/user_session.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';

import 'catalog_test_kit.dart';
import 'invoice_test_utils.dart';

export 'catalog_test_kit.dart' show settle, animated, onDb, reach;

/// What the "CHANGED ON THE MAIN DEVICE ONLY" widget tests share (app
/// 1.4.1): the three things a device can be, the app around a page, and the
/// sweep that lists every control somebody could still change something
/// with.

/// What the device is in its shop.
enum As {
  /// A client of a shop with several devices.
  client,

  /// The main device of a shop with several devices.
  hub,

  /// A shop with one device (every shop that never paired).
  standalone;

  bool get isClient => this == As.client;
}

const clientDevice = DeviceIdentity(
  deviceId: 'test-device',
  deviceNo: 1,
  role: DeviceRole.client,
);

const hubDevice = DeviceIdentity(deviceId: 'test-hub', role: DeviceRole.hub);

/// Puts [device] in force the way the app does on start
/// (`DeviceGate.apply`). A test's tearDown calls `DeviceGate.reset()`.
void become(As device) => DeviceGate.apply(
      switch (device) {
        As.client => clientDevice,
        As.hub => hubDevice,
        As.standalone => null,
      },
    );

/// "Now" on the screens of these tests: Saturday 5 December 2026, 10:30.
final hubOnlyNow = DateTime(2026, 12, 5, 10, 30);

/// The app's own text, for a finder.
AppLocalizations textsOf(String locale) =>
    lookupAppLocalizations(Locale(locale));

Finder key(String value) => find.byKey(ValueKey(value));

/// Pumps [home] alone on a device that is [device], with [userId] signed in
/// ([database] alone: a shop without users). Tall by default, so that
/// every tile of a long page is built and a finder that finds nothing
/// means "not there".
Future<ProviderContainer> pumpAs(
  WidgetTester tester,
  AppDatabase database,
  As device,
  Widget home, {
  int? userId,
  String locale = 'en',
  Size size = const Size(600, 5200),
  double textScale = 1.0,
  bool realTheme = false,
  SecretKeyStore? keyStore,
  List<Override> overrides = const [],
}) async {
  become(device);
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = size * 2;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final session = await onDb(
    tester,
    () => UserSession.load(database.db, keepUserId: userId),
  );
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        databaseProvider.overrideWithValue(database),
        appLocaleProvider.overrideWith(() => AppLocaleNotifier(Locale(locale))),
        clockProvider.overrideWithValue(() => hubOnlyNow),
        nativeBridgeProvider.overrideWithValue(FakeNativeBridge()),
        secretKeyStoreProvider
            .overrideWithValue(keyStore ?? InMemoryKeyStore()),
        userSessionProvider.overrideWith(() => UserSessionNotifier(session)),
        ...overrides,
      ],
      child: MaterialApp(
        locale: Locale(locale),
        theme: realTheme ? buildTheme(locale) : null,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    ),
  );
  await settle(tester);
  return ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
    listen: false,
  );
}

/// A widget test that takes its app down before it ends, pass or fail (a
/// signed-in session keeps an idle timer the binding refuses to leave
/// running).
void hubOnlyTest(
  String description,
  Future<void> Function(WidgetTester tester) body,
) {
  testWidgets(description, (tester) async {
    try {
      await body(tester);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });
}

/// Whether [finder]'s widget sits inside a `HubOnly` lock: greyed, inert,
/// and a tap on it says "Changed on the main device only".
bool isLocked(WidgetTester tester, Finder finder) {
  expect(finder, findsOneWidget);
  return _locked(tester.element(finder));
}

bool _locked(Element element) =>
    element.findAncestorWidgetOfExactType<HubOnlyLocked>() != null;

/// A control that would do something when touched: a switch that moves, a
/// field that takes text, a button, a chip or a row that reacts.
bool _reacts(Widget widget) {
  // (Read through `dynamic` where the callback's type has the widget's
  // type argument in it: a `DropdownButton<int>` read as
  // `DropdownButton<dynamic>` fails the cast of its own callback.)
  if (widget is Switch) return widget.onChanged != null;
  if (widget is Checkbox) return widget.onChanged != null;
  if (widget is Slider) return widget.onChanged != null;
  if (widget is TextField) return (widget.enabled ?? true) && !widget.readOnly;
  if (widget is ButtonStyleButton) return widget.onPressed != null;
  if (widget is FloatingActionButton) return widget.onPressed != null;
  if (widget is DropdownButton) {
    final dynamic dropdown = widget;
    return dropdown.onChanged != null; // ignore: avoid_dynamic_calls
  }
  if (widget is RawChip) {
    return widget.isEnabled &&
        (widget.onPressed != null ||
            widget.onSelected != null ||
            widget.onDeleted != null);
  }
  if (widget is ListTile) {
    return widget.enabled &&
        (widget.onTap != null || widget.onLongPress != null);
  }
  return false;
}

/// What a control is called in a failure and in a page's `allow` list: its
/// kind, the key the page gave it (often on a wrapper a few levels up) and
/// what is written on it — `FilledButton[currency-save] "Save"`.
String _nameOf(Element element) {
  Key? keyed = element.widget.key;
  String? tooltip;
  var kind = '${element.widget.runtimeType}';
  var steps = 0;
  element.visitAncestorElements((ancestor) {
    final widget = ancestor.widget;
    // Where one control ends and the page around it begins.
    if (widget is Flex ||
        widget is Scrollable ||
        widget is Scaffold ||
        widget is Stack ||
        widget is HubOnlyBody ||
        steps++ > 14) {
      return false;
    }
    if (widget is IconButton) {
      tooltip ??= widget.tooltip;
      kind = 'IconButton';
    }
    if (widget is SwitchListTile && element.widget is Switch) {
      kind = 'Switch';
    }
    if (keyed == null && widget.key is ValueKey) keyed = widget.key;
    return true;
  });
  final words = <String>[if (tooltip != null) tooltip!];
  // A switch is known by its tile (the key and the title are on it).
  if (element.widget is Switch) {
    final tile = element.findAncestorWidgetOfExactType<SwitchListTile>();
    if (tile != null) {
      keyed ??= tile.key;
      final title = tile.title;
      if (title is Text && title.data != null) words.add(title.data!);
    }
  }
  void read(Element child) {
    final widget = child.widget;
    if (widget is Text && widget.data != null) words.add(widget.data!);
    if (widget is Tooltip && widget.message != null) words.add(widget.message!);
    child.visitChildren(read);
  }

  element.visitChildren(read);
  final id = switch (keyed) {
    ValueKey(:final value) => '[$value]',
    _ => '',
  };
  final text = words.toSet().take(3).join(' | ');
  return '${kind.split('<').first}$id "$text"';
}

/// Every control on screen (or inside [within]) that still REACTS and is
/// not under a `HubOnly` lock, by name ([_nameOf]) — what a client could
/// still change something with.
///
/// A button that only opens a menu is left out: what its entries do is what
/// counts, and the tests of the menus open them. A control whose name
/// contains one of [allow] is left out too: what a page may keep open on a
/// client (opening a row to READ it, searching, a filter).
List<String> openControls(
  WidgetTester tester, {
  Finder? within,
  Iterable<Pattern> allow = const [],
}) {
  final all = find.byWidgetPredicate(_reacts, skipOffstage: false);
  final found = within == null
      ? all
      : find.descendant(of: within, matching: all, skipOffstage: false);
  final names = <String>[];
  for (final element in found.evaluate()) {
    if (_locked(element)) continue;
    var inMenuButton = false;
    element.visitAncestorElements((ancestor) {
      inMenuButton = ancestor.widget is PopupMenuButton;
      return !inMenuButton;
    });
    if (inMenuButton) continue;
    final name = _nameOf(element);
    if (allow.any(name.contains)) continue;
    names.add(name);
  }
  return names;
}

/// The switches a device may still move: every one that reacts and is not
/// under a `HubOnly` lock.
Finder openSwitches() => find.byElementPredicate(
      (element) {
        final widget = element.widget;
        return widget is Switch &&
            widget.onChanged != null &&
            !_locked(element);
      },
      description: 'a switch that still moves',
    );

/// The entries of the menu that is open, by their text: true = it can be
/// chosen.
Map<String, bool> menuEntries(WidgetTester tester) {
  final entries = <String, bool>{};
  for (final element
      in find.byWidgetPredicate((w) => w is PopupMenuItem).evaluate()) {
    final dynamic item = element.widget;
    final texts = <String>[];
    void read(Element child) {
      final widget = child.widget;
      if (widget is Text && widget.data != null) texts.add(widget.data!);
      child.visitChildren(read);
    }

    element.visitChildren(read);
    // ignore: avoid_dynamic_calls
    entries[texts.join(' | ')] = item.enabled as bool;
  }
  return entries;
}
