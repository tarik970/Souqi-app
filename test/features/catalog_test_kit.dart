import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';

/// What the wholesale CATALOG widget tests share (price levels, the product
/// form's level prices and packages, the bulk change per level).
///
/// The screens read from a real sqflite database, whose futures only
/// progress in [WidgetTester.runAsync]; [settle] therefore interleaves real
/// async with pumped frames instead of using `pumpAndSettle`, which would
/// wait forever on a loading spinner.
Future<void> settle(WidgetTester tester, [int rounds = 12]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  await tester.pump();
}

/// Long enough for a dialog, a menu or a page to finish sliding in or out.
Future<void> animated(WidgetTester tester) async {
  await settle(tester, 28);
  for (var i = 0; i < 20 && tester.binding.transientCallbackCount > 0; i++) {
    await settle(tester, 4);
  }
}

/// Runs real database work, which only makes progress outside fake async.
Future<T> onDb<T extends Object>(
  WidgetTester tester,
  Future<T> Function() action,
) async {
  final result = await tester.runAsync(action);
  if (result == null) throw StateError('runAsync returned no result');
  return result;
}

/// Pumps [home] alone, in [locale], on a tall phone-shaped viewport ([size]
/// in logical pixels) so that nothing a test taps is below the fold.
Future<void> pumpCatalog(
  WidgetTester tester,
  AppDatabase database,
  Widget home, {
  String locale = 'en',
  Size size = const Size(600, 1300),
  double textScale = 1.0,
}) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = size * 2;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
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
        home: home,
      ),
    ),
  );
  await settle(tester);
}

/// Scrolls the first vertical list until [finder] is on screen, then taps
/// it and lets what it opens settle.
Future<void> reachAndTap(WidgetTester tester, Finder finder) async {
  await reach(tester, finder);
  await tester.tap(finder);
  await animated(tester);
}

Future<void> reach(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty || !_onScreen(tester, finder)) {
    await tester.scrollUntilVisible(
      finder,
      120,
      scrollable: find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .first,
    );
  }
  await tester.ensureVisible(finder);
  await settle(tester, 4);
}

bool _onScreen(WidgetTester tester, Finder finder) {
  final view = tester.view.physicalSize / tester.view.devicePixelRatio;
  final rect = tester.getRect(finder.first);
  return rect.top >= 0 && rect.bottom <= view.height;
}
