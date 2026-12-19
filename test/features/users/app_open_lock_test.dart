import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/security/app_open_lock.dart';
import 'package:souqi/features/users/user_lock.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/db_test_utils.dart';
import '../hub_only_test_kit.dart' show As, become;
import 'users_test_kit.dart';

/// WHAT THE APP ASKS WHEN IT OPENS (app 1.4.5).
///
/// What real phones showed on 1.4.4: a counter, closed and opened again,
/// asked for the OWNER's PIN. A cashier must never need the owner's PIN to
/// sell:
/// - a shop WITH users opens on "Who is selling?" — everybody signs in
///   with their OWN PIN, on a counter as on the main device;
/// - a shop WITHOUT users opens straight on the home screen;
/// - "Ask for a PIN when the app opens" is a setting of each device, off
///   unless switched on: then the app starts behind the shop's PIN, and
///   goes behind it again after a long time away — never between two
///   customers.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    UserBackBlock.install();
  });

  const pin = '1234';
  const minutes = Duration(minutes: 1);
  late AppDatabase database;

  setUp(() async => database = await openTestDb());

  tearDown(() async {
    DeviceGate.reset();
    FeatureGate.reset();
    await database.close();
  });

  Finder key(String value) => find.byKey(ValueKey(value));
  final login = key('user-login');
  final l10n = textsOf('en');

  var taps = 0;

  /// A home that counts the taps that reach it.
  Widget host({Widget? tile}) => Scaffold(
        key: const ValueKey('host-home'),
        appBar: AppBar(title: const Text('home')),
        body: ListView(
          children: [
            TextButton(
              key: const ValueKey('sell'),
              onPressed: () => taps++,
              child: const Text('sell'),
            ),
            ?tile,
          ],
        ),
      );

  /// The shop's database on a device that is [device]. Written BEFORE the
  /// device becomes a client: the PIN reaches a client from the main
  /// device. "Ask for a PIN when the app opens" is the device's own.
  Future<void> shop(
    WidgetTester tester,
    As device, {
    bool withPin = true,
    bool askAtOpen = false,
  }) =>
      onDb(tester, () async {
        final settings = SettingsRepository(database.db);
        if (withPin) await PinRepository(settings).set(pin);
        if (askAtOpen) await settings.setBool(SettingsKeys.askPinOnOpen, true);
        // What every start of the app does: the device's own settings of
        // THIS version are known to the triggers (a counter writes them).
        await SyncRepository(database.db).refreshLocalSettingKeys();
        await database.db.update(
          'local_state',
          {
            'role': switch (device) {
              As.client => 'C',
              As.hub => 'H',
              As.standalone => 'S',
            },
            'device_no': device.isClient ? 1 : 0,
            'ro_mask': device.isClient ? SyncSchema.clientReadOnlyMask : 0,
          },
          where: 'id = 1',
        );
        become(device);
        return true;
      });

  Future<String> stored(WidgetTester tester) => onDb(
        tester,
        () => SettingsRepository(database.db)
            .getString(SettingsKeys.askPinOnOpen),
      );

  Future<void> typeLockPin(UsersApp app, String value) async {
    await app.tester.enterText(key('user-login-pin'), value);
    await app.tester.tap(key('user-login-ok'));
    await settle(app.tester, 20);
  }

  setUp(() => taps = 0);

  group('a shop without users', () {
    for (final device in As.values) {
      usersTest('${device.name}: the app opens straight to selling — a PIN '
          'exists, nobody is asked for it', (tester) async {
        await shop(tester, device);
        final app = await pumpUsersApp(
          tester,
          database,
          host(),
          lockAtOpen: true,
        );
        expect(login, findsNothing);
        expect(app.session.locked, isFalse);
        await tester.tap(key('sell'));
        expect(taps, 1);
        // Away for the night and back: still nothing.
        app.leave();
        app.asleepFor(minutes * 600);
        await app.comeBack();
        expect(login, findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    for (final device in As.values) {
      usersTest('${device.name}, "ask for a PIN when the app opens" ON: the '
          'app starts behind the shop\'s PIN; a wrong PIN stays out, the '
          'right one opens', (tester) async {
        await shop(tester, device, askAtOpen: true);
        final app = await pumpUsersApp(
          tester,
          database,
          host(),
          lockAtOpen: true,
        );
        expect(login, findsOneWidget);
        expect(app.session.locked, isTrue);
        // The shop's PIN — nobody to choose, no "Who is selling?".
        expect(key('app-lock-icon'), findsOneWidget);
        expect(find.text(l10n.prmAppLockTitle), findsOneWidget);
        expect(find.text(l10n.userLoginTitle), findsNothing);
        expect(
          find.byWidgetPredicate(
            (w) => w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith('user-tile-'),
          ),
          findsNothing,
        );
        expect(key('user-login-back'), findsNothing);
        // "Forgot PIN?" where the PIN can be reset; on a counter, where.
        expect(
          key('user-login-forgot'),
          device.isClient ? findsNothing : findsOneWidget,
        );
        expect(
          key('user-login-forgot-hub-only'),
          device.isClient ? findsOneWidget : findsNothing,
        );
        // What is under the lock takes no touch.
        await tester.tap(key('sell'), warnIfMissed: false);
        expect(taps, 0);

        await typeLockPin(app, '9999');
        expect(login, findsOneWidget);
        expect(find.text(l10n.pinWrong(4)), findsOneWidget);

        await typeLockPin(app, pin);
        await app.until(() => !app.session.locked, what: 'opened');
        await settle(tester, 6);
        expect(login, findsNothing);
        await tester.tap(key('sell'));
        expect(taps, 1);
      });
    }

    usersTest('ON: it locks again after a long time away — never while the '
        'app is in use, never after a short trip', (tester) async {
      await shop(tester, As.standalone, askAtOpen: true);
      final app = await pumpUsersApp(
        tester,
        database,
        host(),
        lockAtOpen: true,
        idleMinutes: 5,
      );
      await typeLockPin(app, pin);
      await app.until(() => !app.session.locked, what: 'opened');
      await settle(tester, 6);
      expect(login, findsNothing);

      // An hour in front of the till without a touch: a till does not lock
      // between two customers.
      await app.pass(minutes * 60);
      expect(login, findsNothing);

      // The screen slept for two minutes.
      app.leave();
      app.asleepFor(minutes * 2);
      await app.comeBack();
      expect(login, findsNothing);
      expect(app.session.locked, isFalse);

      // Left for longer than "lock again after" (5 minutes).
      app.leave();
      app.asleepFor(minutes * 6);
      await app.comeBack();
      await app.until(() => app.session.locked, what: 'locked again');
      await settle(tester, 6);
      expect(login, findsOneWidget);
      expect(key('app-lock-icon'), findsOneWidget);
      await tester.tap(key('sell'), warnIfMissed: false);
      expect(taps, 0);

      await typeLockPin(app, pin);
      await app.until(() => !app.session.locked, what: 'opened again');
      await settle(tester, 6);
      expect(login, findsNothing);
    });

    usersTest('ON but the shop has no PIN: there is nothing to ask for',
        (tester) async {
      await shop(tester, As.standalone, withPin: false, askAtOpen: true);
      final app = await pumpUsersApp(
        tester,
        database,
        host(),
        lockAtOpen: true,
      );
      expect(login, findsNothing);
      expect(app.session.locked, isFalse);
    });
  });

  group('a shop with users', () {
    for (final device in As.values) {
      usersTest('${device.name}: "Who is selling?" — the cashier signs in '
          'with their OWN PIN; the owner\'s PIN is not theirs',
          (tester) async {
        final owner = await onDb(tester, () => seedOwner(database, pin: pin));
        final cashier = await onDb(
          tester,
          () => seedUser(database, 'Sami', pin: '5678'),
        );
        // (After the users: a client cannot make them.)
        await shop(tester, device, withPin: false);
        final app = await pumpUsersApp(
          tester,
          database,
          host(),
          lockAtOpen: true,
        );
        expect(login, findsOneWidget);
        expect(find.text(l10n.userLoginTitle), findsOneWidget);
        expect(l10n.userLoginTitle, 'Who is selling?');
        expect(key('app-lock-icon'), findsNothing);
        expect(key('user-tile-${owner.id}'), findsOneWidget);
        expect(key('user-tile-${cashier.id}'), findsOneWidget);

        // The owner's PIN typed for the cashier is a wrong PIN.
        await app.enterPin(cashier.id!, pin);
        expect(app.session.currentId, isNull);
        expect(login, findsOneWidget);

        await app.signIn(cashier.id!, '5678');
        expect(login, findsNothing);
        expect(app.session.current!.name, 'Sami');
        await tester.tap(key('sell'));
        expect(taps, 1);
        // A cashier, not "everything is open".
        expect(app.session.allows(Permission.sell), isTrue);
        expect(app.session.allows(Permission.settings), isFalse);
      });
    }

    usersTest('a counter whose own licence has no users still asks who is '
        'selling: it follows its shop', (tester) async {
      await onDb(tester, () => seedOwner(database, pin: pin));
      final cashier = await onDb(
        tester,
        () => seedUser(database, 'Sami', pin: '5678'),
      );
      await shop(tester, As.client, withPin: false);
      FeatureGate.applyWithout([Feature.users]);
      final app = await pumpUsersApp(
        tester,
        database,
        host(),
        lockAtOpen: true,
      );
      expect(app.session.multiUser, isTrue);
      expect(login, findsOneWidget);
      await app.signIn(cashier.id!, '5678');
      expect(login, findsNothing);
      expect(app.session.allows(Permission.settings), isFalse);
    });
  });

  group('Settings → Security → "Ask for a PIN when the app opens"', () {
    final tile = key('setting-ask-pin-on-open');
    SwitchListTile widgetOf(WidgetTester tester) =>
        tester.widget<SwitchListTile>(tile);

    usersTest('off as a shop starts; switched on without a word when a PIN '
        'exists; switching it OFF asks for the PIN', (tester) async {
      await shop(tester, As.standalone);
      final app = await pumpUsersApp(
        tester,
        database,
        host(tile: const AskPinOnOpenTile()),
      );
      expect(widgetOf(tester).value, isFalse);
      expect(find.text(l10n.prmAskPinOnOpenTitle), findsOneWidget);
      expect(find.text(l10n.prmAskPinOnOpenSubtitle), findsOneWidget);
      expect(await stored(tester), isNot('1'));

      await tester.tap(tile);
      await app.until(() => app.session.pinAtOpen, what: 'switched on');
      await settle(tester, 6);
      expect(key('pin-entry-dialog'), findsNothing);
      expect(widgetOf(tester).value, isTrue);
      expect(await stored(tester), '1');
      // In force from the next opening: the app in hand stays open.
      expect(app.session.locked, isFalse);
      expect(login, findsNothing);

      // Off: the PIN — cancelled, it stays on.
      await tester.tap(tile);
      await animated(tester);
      expect(key('pin-entry-dialog'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, l10n.cancel));
      await animated(tester);
      expect(widgetOf(tester).value, isTrue);
      expect(await stored(tester), '1');

      await tester.tap(tile);
      await animated(tester);
      await tester.enterText(key('pin-entry-field'), pin);
      await tester.tap(key('pin-entry-ok'));
      await app.until(() => !app.session.pinAtOpen, what: 'switched off');
      await animated(tester);
      expect(widgetOf(tester).value, isFalse);
      expect(await stored(tester), '0');
    });

    usersTest('no PIN yet: switching it on asks to choose one first; '
        'cancelled, it stays off', (tester) async {
      await shop(tester, As.standalone, withPin: false);
      await pumpUsersApp(
        tester,
        database,
        host(tile: const AskPinOnOpenTile()),
      );
      await tester.tap(tile);
      await animated(tester);
      expect(key('pin-set-dialog'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, l10n.cancel));
      await animated(tester);
      expect(widgetOf(tester).value, isFalse);
      expect(await stored(tester), isNot('1'));
    });

    usersTest('a counter of a shop without a PIN: the PIN is chosen on the '
        'main device — said, not offered', (tester) async {
      await shop(tester, As.client, withPin: false);
      await pumpUsersApp(
        tester,
        database,
        host(tile: const AskPinOnOpenTile()),
      );
      await tester.tap(tile);
      await animated(tester);
      expect(key('pin-set-dialog'), findsNothing);
      expect(find.text(l10n.hubOnlyPinChoose), findsOneWidget);
      expect(widgetOf(tester).value, isFalse);
      expect(await stored(tester), isNot('1'));
    });

    usersTest('a counter switches it for ITSELF: the setting is the '
        'device\'s own', (tester) async {
      await shop(tester, As.client);
      final app = await pumpUsersApp(
        tester,
        database,
        host(tile: const AskPinOnOpenTile()),
      );
      expect(widgetOf(tester).onChanged, isNotNull);
      await tester.tap(tile);
      await app.until(() => app.session.pinAtOpen, what: 'switched on');
      expect(await stored(tester), '1');
      expect(tester.takeException(), isNull);
    });

    usersTest('a shop with users has the other question in its place: "Ask '
        'who is selling every time", off', (tester) async {
      final owner = await onDb(tester, () => seedOwner(database, pin: pin));
      await onDb(tester, () => seedUser(database, 'Sami', pin: '5678'));
      await pumpUsersApp(
        tester,
        database,
        host(tile: const AskPinOnOpenTile()),
        keepUserId: owner.id,
      );
      expect(tile, findsNothing);
      final who = tester.widget<SwitchListTile>(
        key('setting-ask-who-every-time'),
      );
      expect(who.value, isFalse);
      expect(who.onChanged, isNotNull);
      expect(find.text(l10n.fixAskWhoTitle), findsOneWidget);
    });
  });
}
