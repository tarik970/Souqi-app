import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/security/app_open_lock.dart';
import 'package:souqi/features/security/pin_dialogs.dart';
import 'package:souqi/features/sync/sync_refresh.dart';
import 'package:souqi/features/users/user_session.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/db_test_utils.dart';
import '../hub_only_test_kit.dart' show As, become;
import 'users_test_kit.dart';

/// WHO STAYS SIGNED IN (app 1.4.6): the user is remembered when the app is
/// closed and opened again — until they close their shift, somebody taps
/// "Switch user", or the main device stops them or changes their PIN.
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late AppUser owner;
  late AppUser sami;

  Finder key(String value) => find.byKey(ValueKey(value));
  final login = key('user-login');

  setUp(() async {
    database = await openTestDb();
  });

  tearDown(() async {
    DeviceGate.reset();
    await database.close();
  });

  Future<void> users() async {
    owner = await seedOwner(database);
    sami = await seedUser(database, 'Sami');
  }

  Future<void> role(String role, int device, int mask) => database.db.update(
        'local_state',
        {'role': role, 'device_no': device, 'ro_mask': mask},
        where: 'id = 1',
      );

  Future<void> asClient() async {
    await SyncRepository(database.db).refreshLocalSettingKeys();
    await role('C', 1, SyncSchema.clientReadOnlyMask);
    become(As.client);
  }

  /// What the main device changed arrives here.
  Future<void> fromMainDevice(Future<void> Function(UserRepository) write) =>
      () async {
        await role('H', 0, 0);
        try {
          await write(UserRepository(database.db));
        } finally {
          await role('C', 1, SyncSchema.clientReadOnlyMask);
        }
      }();

  Widget home() => Scaffold(
        key: const ValueKey('home'),
        body: Builder(
          builder: (context) => Column(
            children: [
              TextButton(
                key: const ValueKey('ask-settings'),
                onPressed: () =>
                    requirePin(context, permission: Permission.settings),
                child: const Text('settings'),
              ),
              TextButton(
                key: const ValueKey('ask-sell'),
                onPressed: () =>
                    requirePin(context, permission: Permission.sell),
                child: const Text('sell'),
              ),
              const AskPinOnOpenTile(),
            ],
          ),
        ),
      );

  /// The app is closed and opened again.
  Future<UsersApp> start(WidgetTester tester) =>
      pumpUsersApp(tester, database, home(), lockAtOpen: true);

  group('the app is closed and opened again', () {
    usersTest('the cashier is still signed in; "Switch user" ends that',
        (tester) async {
      await onDb(tester, () => users().then((_) => true));
      var app = await start(tester);
      expect(login, findsOneWidget);
      await app.signIn(sami.id!, '5678');
      await app.close();

      app = await start(tester);
      expect(login, findsNothing);
      expect(app.session.currentId, sami.id);
      // Again, and after a day.
      await app.close();
      app = await start(tester);
      expect(app.session.currentId, sami.id);

      await tester.runAsync(app.notifier.lock);
      await settle(tester, 6);
      expect(login, findsOneWidget);
      await app.close();
      app = await start(tester);
      expect(login, findsOneWidget);
      expect(app.session.currentId, isNull);
    });

    usersTest('"Ask who is selling every time" on this device: asked at every '
        'start', (tester) async {
      await onDb(tester, () => users().then((_) => true));
      var app = await start(tester);
      await app.signIn(owner.id!, '1234');
      final tile = key('setting-ask-who-every-time');
      expect(tester.widget<SwitchListTile>(tile).value, isFalse);
      await tester.tap(tile);
      await app.until(() => app.session.askEveryTime, what: 'switched on');
      expect(app.session.currentId, owner.id, reason: 'not thrown out');
      await app.close();

      app = await start(tester);
      expect(login, findsOneWidget);
      await app.signIn(owner.id!, '1234');
      await tester.tap(tile);
      await app.until(() => !app.session.askEveryTime, what: 'switched off');
      await app.close();
      app = await start(tester);
      expect(login, findsNothing);
      expect(app.session.currentId, owner.id);
    });

    usersTest('whoever closed their shift is asked for at the next start — a '
        'shift opened after all undoes that', (tester) async {
      await onDb(tester, () => users().then((_) => true));
      var app = await start(tester);
      await app.signIn(sami.id!, '5678');
      await onDb(tester, () => app.notifier.remember(false).then((_) => true));
      // They still read the report of their shift.
      expect(app.session.currentId, sami.id);
      await app.close();
      app = await start(tester);
      expect(login, findsOneWidget);

      await app.signIn(sami.id!, '5678');
      await onDb(tester, () => app.notifier.remember(false).then((_) => true));
      await onDb(tester, () => app.notifier.remember(true).then((_) => true));
      await app.close();
      app = await start(tester);
      expect(app.session.currentId, sami.id);
    });

    usersTest('remembered is not having entered a PIN: the owner\'s part asks '
        'for it again, selling does not', (tester) async {
      await onDb(tester, () => users().then((_) => true));
      var app = await start(tester);
      await app.signIn(owner.id!, '1234');
      await tester.tap(key('ask-settings'));
      await animated(tester);
      expect(key('own-pin-dialog'), findsNothing);
      await app.close();

      app = await start(tester);
      expect(app.session.currentId, owner.id);
      await tester.tap(key('ask-sell'));
      await animated(tester);
      expect(key('own-pin-dialog'), findsNothing);
      await tester.tap(key('ask-settings'));
      await animated(tester);
      expect(key('own-pin-dialog'), findsOneWidget);
      await tester.enterText(key('own-pin-field'), '9999');
      await tester.tap(key('own-pin-ok'));
      await settle(tester, 20);
      expect(key('own-pin-dialog'), findsOneWidget);
      await tester.enterText(key('own-pin-field'), '1234');
      await tester.tap(key('own-pin-ok'));
      await settle(tester, 20);
      expect(key('own-pin-dialog'), findsNothing);
      // Entered: not asked again for a while.
      await tester.tap(key('ask-settings'));
      await animated(tester);
      expect(key('own-pin-dialog'), findsNothing);
      await app.pass(const Duration(minutes: 6));
      expect(app.session.currentId, owner.id);
      await tester.tap(key('ask-settings'));
      await animated(tester);
      expect(key('own-pin-dialog'), findsOneWidget);
    });
  });

  group('a counter, and the main device stops its cashier', () {
    Future<UsersApp> signedIn(WidgetTester tester) async {
      await onDb(tester, () async {
        await users();
        await seedUser(database, 'Mona', pin: '4321');
        await asClient();
        return true;
      });
      final app = await start(tester);
      await app.signIn(sami.id!, '5678');
      return app;
    }

    usersTest('switched off: signed out as soon as it arrives, and their PIN '
        'lets nobody in', (tester) async {
      final app = await signedIn(tester);
      await onDb(tester, () async {
        await fromMainDevice((users) => users.setActive(sami.id!, false));
        return true;
      });
      SyncRefresher.now(app.container, {'users'});
      await app.until(() => app.session.currentId == null, what: 'signed out');
      await settle(tester, 6);
      expect(login, findsOneWidget);
      expect(key('user-tile-${sami.id}'), findsNothing);
      expect(app.session.allows(Permission.sell), isFalse);
    });

    usersTest('another PIN: signed out, the old PIN does not let them in, the '
        'new one does', (tester) async {
      final app = await signedIn(tester);
      await onDb(tester, () async {
        await fromMainDevice((users) => users.setPin(sami.id!, '8888'));
        return true;
      });
      SyncRefresher.now(app.container, {'users'});
      await app.until(() => app.session.currentId == null, what: 'signed out');
      await settle(tester, 6);
      expect(login, findsOneWidget);
      await app.enterPin(sami.id!, '5678');
      expect(app.session.currentId, isNull);
      await app.signIn(sami.id!, '8888');
    });

    usersTest('something else about them changed: they stay', (tester) async {
      final app = await signedIn(tester);
      await onDb(tester, () async {
        await fromMainDevice(
          (users) => users.updateUser(
            sami.id!,
            name: 'Sami H.',
            roleId: sami.roleId,
          ),
        );
        return true;
      });
      SyncRefresher.now(app.container, {'users'});
      await app.until(() => app.session.current?.name == 'Sami H.',
          what: 'the new name');
      expect(app.session.currentId, sami.id);
      expect(login, findsNothing);
    });

    for (final what in ['switched off', 'another PIN']) {
      usersTest('the app was closed when it arrived ($what): nobody is signed '
          'in at the next start', (tester) async {
        final app = await signedIn(tester);
        await app.close();
        await onDb(tester, () async {
          await fromMainDevice(
            (users) => what == 'another PIN'
                ? users.setPin(sami.id!, '8888')
                : users.setActive(sami.id!, false),
          );
          return true;
        });
        final again = await start(tester);
        expect(again.session.currentId, isNull);
        expect(login, findsOneWidget);
      });
    }

    usersTest('the LAST cashier switched off: the counter asks who is there — '
        'it does not turn into an open till', (tester) async {
      await onDb(tester, () async {
        await users();
        await asClient();
        return true;
      });
      final app = await start(tester);
      await app.signIn(sami.id!, '5678');
      await onDb(tester, () async {
        await fromMainDevice((users) => users.setActive(sami.id!, false));
        return true;
      });
      SyncRefresher.now(app.container, {'users'});
      await app.until(() => app.session.currentId == null, what: 'signed out');
      await settle(tester, 6);
      expect(login, findsOneWidget);
      expect(app.session.multiUser, isTrue);
      expect(app.session.openCounter, isFalse);
    });
  });

  test('a setting of each device, off unless switched on', () {
    expect(SettingsKeys.deviceKeys, contains(SettingsKeys.askWhoEveryTime));
    expect(SettingsKeys.defaults[SettingsKeys.askWhoEveryTime], '0');
  });

  test('a restored or new database remembers nobody; a PIN changed while the '
      'app was closed ends it on the main device too', () async {
    await users();
    UserSession session =
        await UserSession.load(database.db, lockAtOpen: true);
    expect(session.currentId, isNull);
    await SessionMemory(
      sami.id!,
      await SessionMemory.pinMark(database.db, sami.id!),
    ).write(database.db);
    session = await UserSession.load(database.db, lockAtOpen: true);
    expect(session.currentId, sami.id);
    expect(session.remembered, isTrue);
    await UserRepository(database.db).setPin(sami.id!, '8888');
    session = await UserSession.load(database.db, lockAtOpen: true);
    expect(session.currentId, isNull);
    expect(
      await SettingsRepository(database.db)
          .getString(SettingsKeys.askWhoEveryTime),
      anyOf('', '0'),
    );
  });
}
