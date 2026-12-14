import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/security/pin_session.dart';
import 'package:souqi/features/users/user_lock.dart';
import 'package:souqi/features/users/user_session.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';

import '../catalog_test_kit.dart';
import '../invoice_test_utils.dart';

export '../catalog_test_kit.dart' show settle, animated, onDb, reach;

/// What the USERS widget tests share (app 1.3.0).

/// A clock the test moves by hand — on its own (a phone asleep: time passes,
/// no timer fires) or together with the timers.
class FakePinClock extends PinClock {
  DateTime wall = DateTime(2026, 12, 5, 10);
  Duration running = Duration.zero;

  @override
  DateTime wallNow() => wall;

  @override
  Duration runningNow() => running;

  void advance(Duration by) {
    wall = wall.add(by);
    running += by;
  }
}

/// The shop PIN and the primary Owner made from it.
Future<AppUser> seedOwner(
  AppDatabase database, {
  String name = 'Tarek',
  String pin = '1234',
}) async {
  await PinRepository(SettingsRepository(database.db)).set(pin);
  // The roles as the app has them from its first start (app 1.4.5:
  // `AppStart.load` writes the presets nobody has yet the new way).
  await UserRepository(database.db).upgradeRoles();
  return UserRepository(database.db).createPrimaryOwner(name: name);
}

Future<Role> presetRole(AppDatabase database, String presetKey) async =>
    (await UserRepository(database.db).roles())
        .firstWhere((role) => role.presetKey == presetKey);

/// A user with the preset role [presetKey] and a PIN of their own.
Future<AppUser> seedUser(
  AppDatabase database,
  String name, {
  String presetKey = RolePreset.cashier,
  String pin = '5678',
}) async =>
    UserRepository(database.db).createUser(
      name: name,
      roleId: (await presetRole(database, presetKey)).id!,
      pin: pin,
    );

/// The app's own text, for a finder.
AppLocalizations textsOf(String locale) =>
    lookupAppLocalizations(Locale(locale));

/// The app around [home] the way `SouqiApp` builds it where users matter:
/// the navigator the lock pops to its first screen, and the sign-in gate
/// over every screen.
class _UsersTestApp extends ConsumerWidget {
  const _UsersTestApp({
    required this.home,
    required this.locale,
    required this.realTheme,
  });

  final Widget home;
  final String locale;
  final bool realTheme;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
        navigatorKey: ref.watch(appNavigatorKeyProvider),
        locale: Locale(locale),
        theme: realTheme ? buildTheme(locale) : null,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => UserLockGate(
          child: PinSessionObserver(child: child!),
        ),
        home: home,
      );
}

/// What a test holds of the pumped app.
class UsersApp {
  UsersApp(this.tester, this.database, this.clock);

  final WidgetTester tester;
  final AppDatabase database;
  final FakePinClock clock;

  ProviderContainer get container => ProviderScope.containerOf(
        tester.element(find.byType(MaterialApp)),
        listen: false,
      );

  UserSession get session => container.read(userSessionProvider);
  UserSessionNotifier get notifier =>
      container.read(userSessionProvider.notifier);
  PinBackgroundGuard get guard => container.read(pinBackgroundGuardProvider);

  /// Time passes and the timers run: the app is in front.
  Future<void> pass(Duration time) async {
    clock.advance(time);
    await tester.pump(time);
    await settle(tester, 4);
  }

  /// To the background — the home button, another app, the screen off.
  void leave() => guard
    ..lifecycle(AppLifecycleState.inactive)
    ..lifecycle(AppLifecycleState.hidden)
    ..lifecycle(AppLifecycleState.paused);

  /// Time passes and NO timer runs: the phone was asleep.
  void asleepFor(Duration time) => clock.advance(time);

  Future<void> comeBack() async {
    guard
      ..lifecycle(AppLifecycleState.hidden)
      ..lifecycle(AppLifecycleState.inactive)
      ..lifecycle(AppLifecycleState.resumed);
    await settle(tester, 6);
  }

  /// Pumps until [condition] holds (database work takes real time).
  Future<void> until(bool Function() condition, {String? what}) async {
    for (var i = 0; i < 80 && !condition(); i++) {
      await settle(tester, 4);
    }
    expect(condition(), isTrue, reason: what ?? 'waited for it');
  }

  /// The sign-in screen: [userId]'s tile, then [pin].
  Future<void> enterPin(int userId, String pin) async {
    final tile = find.byKey(ValueKey('user-tile-$userId'));
    if (tile.evaluate().isNotEmpty) {
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await settle(tester, 6);
    }
    await tester.enterText(find.byKey(const ValueKey('user-login-pin')), pin);
    // Under the keyboard on a small phone: scrolled to, as a thumb would.
    await tester.ensureVisible(find.byKey(const ValueKey('user-login-ok')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('user-login-ok')));
    await settle(tester, 20);
  }

  Future<void> signIn(int userId, String pin) async {
    await enterPin(userId, pin);
    await until(() => session.currentId == userId, what: 'signed in');
    await settle(tester, 6);
  }

  /// Takes the app off the screen: the session's timer goes with it (the
  /// test binding refuses a test that leaves one running).
  Future<void> close() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }
}

/// Pumps [home] in the app's shell, the session read from [database] the
/// way the app reads it on start ([keepUserId]: who was signed in;
/// [lockAtOpen]: a new start of the app — "ask for a PIN when the app
/// opens" applies, app 1.4.5).
Future<UsersApp> pumpUsersApp(
  WidgetTester tester,
  AppDatabase database,
  Widget home, {
  String locale = 'en',
  Size size = const Size(600, 1300),
  double textScale = 1.0,
  bool realTheme = false,
  int? keepUserId,
  int idleMinutes = 5,
  bool lockAtOpen = false,
}) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = size * 2;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final session = await onDb(
    tester,
    () => UserSession.load(
      database.db,
      keepUserId: keepUserId,
      lockAtOpen: lockAtOpen,
    ),
  );
  final clock = FakePinClock();
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        databaseProvider.overrideWithValue(database),
        appLocaleProvider.overrideWith(() => AppLocaleNotifier(Locale(locale))),
        nativeBridgeProvider.overrideWithValue(FakeNativeBridge()),
        secretKeyStoreProvider.overrideWithValue(InMemoryKeyStore()),
        pinClockProvider.overrideWithValue(clock),
        pinAutoLockMinutesProvider.overrideWith((ref) => idleMinutes),
        userSessionProvider.overrideWith(() => UserSessionNotifier(session)),
      ],
      child: _UsersTestApp(home: home, locale: locale, realTheme: realTheme),
    ),
  );
  await settle(tester);
  return UsersApp(tester, database, clock);
}

/// A widget test that takes its app down before it ends, pass or fail.
void usersTest(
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
