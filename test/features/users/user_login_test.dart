import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/security/pin_dialogs.dart';
import 'package:souqi/features/settings/settings_screen.dart';
import 'package:souqi/features/users/user_lock.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/db_test_utils.dart';
import 'users_test_kit.dart';

/// SIGNING IN, SWITCHING USER, THE AUTO-LOCK (app 1.3.0) — and the shop
/// that never adds a second user, where none of it exists.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    // As `main` does, before the app's own observers.
    UserBackBlock.install();
  });

  late AppDatabase database;

  setUp(() async {
    database = await openTestDb();
  });

  tearDown(() async {
    FeatureGate.reset();
    RegionFormats.reset();
    await database.close();
  });

  Finder key(String value) => find.byKey(ValueKey(value));
  final login = key('user-login');
  const minutes = Duration(minutes: 1);

  /// A home with a way one screen deeper, and a button that asks for the
  /// PIN the way every protected action does.
  Widget host() => Builder(
        builder: (context) => Scaffold(
          key: const ValueKey('host-home'),
          appBar: AppBar(title: const Text('home')),
          body: Column(
            children: [
              TextButton(
                key: const ValueKey('go-deeper'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const Scaffold(
                      key: ValueKey('deep-page'),
                      body: Center(child: Text('deep')),
                    ),
                  ),
                ),
                child: const Text('deeper'),
              ),
              TextButton(
                key: const ValueKey('ask-pin'),
                onPressed: () => requirePin(context, reason: 'why'),
                child: const Text('pin'),
              ),
              TextButton(
                key: const ValueKey('ask-returns'),
                onPressed: () =>
                    requirePin(context, permission: Permission.returns),
                child: const Text('returns'),
              ),
            ],
          ),
        ),
      );

  Future<int> guardCount(WidgetTester tester, int userId) async =>
      onDb(tester, () async {
        final rows = await database.db.query(
          'user_pin_guards',
          where: 'user_id = ?',
          whereArgs: [userId],
        );
        return rows.isEmpty ? 0 : rows.first['failed_attempts']! as int;
      });

  group('a shop without a second user: no login, nothing new', () {
    usersTest('no users at all', (tester) async {
      final app = await pumpUsersApp(tester, database, const HomeScreen());
      expect(login, findsNothing);
      expect(key('user-switch'), findsNothing);
      expect(app.session.multiUser, isFalse);
      // Time passes, the app goes away and comes back: still nothing.
      await app.pass(minutes * 30);
      app.leave();
      app.asleepFor(minutes * 60);
      await app.comeBack();
      expect(login, findsNothing);
      expect(tester.takeException(), isNull);
    });

    usersTest('the Owner alone: signed in without being asked', (tester) async {
      final owner = await onDb(tester, () => seedOwner(database));
      final app = await pumpUsersApp(tester, database, const HomeScreen());
      expect(login, findsNothing);
      expect(key('user-switch'), findsNothing);
      expect(app.session.multiUser, isFalse);
      expect(app.session.currentId, owner.id);
      await app.pass(minutes * 30);
      app.leave();
      app.asleepFor(minutes * 60);
      await app.comeBack();
      expect(login, findsNothing);
      // What they write carries their name.
      expect(
        await onDb<Object>(
          tester,
          () async => await SyncRepository(database.db).currentUserId() ?? 0,
        ),
        owner.id,
      );
    });

    usersTest('two users but no license for the feature', (tester) async {
      await onDb(tester, () => seedOwner(database));
      await onDb(tester, () => seedUser(database, 'Sami'));
      FeatureGate.applyWithout([Feature.users]);
      final app = await pumpUsersApp(tester, database, const HomeScreen());
      expect(login, findsNothing);
      expect(key('user-switch'), findsNothing);
      expect(app.session.multiUser, isFalse);
      for (final permission in Permission.values) {
        expect(app.session.allows(permission), isTrue);
      }
    });

    usersTest('the second user is stopped', (tester) async {
      await onDb(tester, () => seedOwner(database));
      final sami = await onDb(tester, () => seedUser(database, 'Sami'));
      await tester.runAsync(
        () => UserRepository(database.db).setActive(sami.id!, false),
      );
      await pumpUsersApp(tester, database, const HomeScreen());
      expect(login, findsNothing);
      expect(key('user-switch'), findsNothing);
    });

    usersTest('the PIN is asked where it always was — also with the Owner as '
        'the only user', (tester) async {
      await onDb(tester, () => seedOwner(database));
      await pumpUsersApp(tester, database, host());
      await tester.tap(key('ask-pin'));
      await animated(tester);
      expect(key('pin-entry-dialog'), findsOneWidget);
      expect(key('manager-override-dialog'), findsNothing);
      await tester.enterText(key('pin-entry-field'), '1234');
      await tester.tap(key('pin-entry-ok'));
      await animated(tester);
      expect(key('pin-entry-dialog'), findsNothing);

      // And an action with a permission is the same PIN prompt.
      await tester.tap(key('ask-returns'));
      await animated(tester);
      expect(key('pin-entry-dialog'), findsOneWidget);
      expect(key('manager-override-dialog'), findsNothing);
    });

    usersTest('"PIN to open settings" still locks the settings, and its '
        'switches are where they were', (tester) async {
      await onDb(tester, () => seedOwner(database));
      await tester.runAsync(
        () => SettingsRepository(database.db)
            .setBool(SettingsKeys.adminRequirePin, true),
      );
      await pumpUsersApp(tester, database, const SettingsScreen());
      expect(key('admin-locked'), findsOneWidget);
      await tester.tap(key('admin-unlock'));
      await animated(tester);
      expect(key('pin-entry-dialog'), findsOneWidget);
      await tester.enterText(key('pin-entry-field'), '1234');
      await tester.tap(key('pin-entry-ok'));
      await animated(tester);
      expect(key('admin-locked'), findsNothing);
      await reach(tester, key('setting-admin-require-pin'));
      expect(key('setting-admin-require-pin'), findsOneWidget);
      await reach(tester, key('setting-debt-require-pin'));
      expect(key('setting-debt-require-pin'), findsOneWidget);
    });
  });

  group('signing in', () {
    late AppUser owner;
    late AppUser sami;

    Future<UsersApp> open(
      WidgetTester tester, {
      Widget home = const HomeScreen(),
      int? keepUserId,
      int idleMinutes = 5,
      bool askEveryTime = false,
    }) async {
      owner = await onDb(tester, () => seedOwner(database));
      sami = await onDb(tester, () => seedUser(database, 'Sami'));
      if (askEveryTime) {
        await onDb(tester, () async {
          await SettingsRepository(database.db)
              .setBool(SettingsKeys.askWhoEveryTime, true);
          return true;
        });
      }
      return pumpUsersApp(
        tester,
        database,
        home,
        keepUserId: keepUserId == -1
            ? owner.id
            : keepUserId == -2
                ? sami.id
                : null,
        idleMinutes: idleMinutes,
      );
    }

    usersTest('two users who can sign in: the app asks who is there',
        (tester) async {
      final app = await open(tester);
      expect(login, findsOneWidget);
      expect(key('user-tile-${owner.id}'), findsOneWidget);
      expect(key('user-tile-${sami.id}'), findsOneWidget);
      expect(find.text('Tarek'), findsOneWidget);
      expect(find.text('Sami'), findsOneWidget);
      expect(app.session.locked, isTrue);
      // Nobody is stamped on what is written meanwhile.
      expect(
        await onDb<Object>(
          tester,
          () async => await SyncRepository(database.db).currentUserId() ?? 0,
        ),
        0,
      );
      // What is under the sign-in screen takes no touch.
      expect(key('user-switch'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    usersTest('the right PIN lets the user in, and the app bar says who it is',
        (tester) async {
      final app = await open(tester);
      await app.signIn(sami.id!, '5678');
      expect(login, findsNothing);
      expect(app.session.current!.name, 'Sami');
      expect(key('user-switch'), findsOneWidget);
      expect(
        find.descendant(of: key('user-switch'), matching: find.text('Sami')),
        findsOneWidget,
      );
      expect(
        await onDb<Object>(
          tester,
          () async => await SyncRepository(database.db).currentUserId() ?? 0,
        ),
        sami.id,
      );
    });

    usersTest('the Owner signs in with the shop PIN — in any digits — and '
        'alone has "Forgot PIN?"', (tester) async {
      final app = await open(tester);
      await tester.tap(key('user-tile-${sami.id}'));
      await settle(tester, 6);
      expect(key('user-login-forgot'), findsNothing);
      await tester.tap(key('user-login-back'));
      await settle(tester, 6);
      await tester.tap(key('user-tile-${owner.id}'));
      await settle(tester, 6);
      expect(key('user-login-forgot'), findsOneWidget);
      await app.signIn(owner.id!, '١٢٣٤');
      expect(app.session.isOwner, isTrue);
      expect(login, findsNothing);
    });

    usersTest('a wrong PIN counts against the user it was typed for, and '
        'only them', (tester) async {
      final app = await open(tester);
      final l10n = textsOf('en');
      await app.enterPin(sami.id!, '0000');
      expect(login, findsOneWidget);
      expect(app.session.locked, isTrue);
      expect(
        find.text(l10n.pinWrong(PinRepository.freeAttempts - 1)),
        findsOneWidget,
      );
      expect(await guardCount(tester, sami.id!), 1);
      expect(await guardCount(tester, owner.id!), 0);

      // Not a PIN at all: not an attempt.
      await app.enterPin(sami.id!, '12');
      expect(find.text(l10n.pinInvalid), findsOneWidget);
      expect(await guardCount(tester, sami.id!), 1);

      for (var i = 2; i <= PinRepository.freeAttempts; i++) {
        await app.enterPin(sami.id!, '0000');
      }
      expect(await guardCount(tester, sami.id!), PinRepository.freeAttempts);
      expect(find.textContaining('0:'), findsOneWidget);
      // Locked out: the right PIN waits too.
      await app.enterPin(sami.id!, '5678');
      expect(app.session.locked, isTrue);

      // The Owner is not locked out by the cashier's mistakes.
      await tester.tap(key('user-login-back'));
      await settle(tester, 6);
      await app.signIn(owner.id!, '1234');
      expect(login, findsNothing);
    });

    usersTest('"Switch user" in the app bar: back to the sign-in screen, the '
        'next user enters their own PIN', (tester) async {
      final app = await open(tester, keepUserId: -1);
      expect(login, findsNothing);
      expect(app.session.currentId, owner.id);
      expect(
        find.descendant(of: key('user-switch'), matching: find.text('Tarek')),
        findsOneWidget,
      );
      await tester.tap(key('user-switch'));
      await settle(tester, 8);
      expect(login, findsOneWidget);
      expect(app.session.locked, isTrue);
      await app.signIn(sami.id!, '5678');
      expect(login, findsNothing);
      expect(
        find.descendant(of: key('user-switch'), matching: find.text('Sami')),
        findsOneWidget,
      );
    });

    usersTest('another user signing in lands on the home screen; the same '
        'user finds their screen as they left it', (tester) async {
      final app = await open(tester, home: host(), keepUserId: -1);
      await tester.tap(key('go-deeper'));
      await animated(tester);
      expect(key('deep-page'), findsOneWidget);

      await tester.runAsync(app.notifier.lock);
      await settle(tester, 8);
      expect(login, findsOneWidget);
      await app.signIn(owner.id!, '1234');
      expect(key('deep-page'), findsOneWidget);

      await tester.runAsync(app.notifier.lock);
      await settle(tester, 8);
      await app.signIn(sami.id!, '5678');
      await animated(tester);
      expect(key('deep-page'), findsNothing);
      expect(key('host-home'), findsOneWidget);
    });

    usersTest('the Android back button cannot dismiss the sign-in screen or '
        'what is under it', (tester) async {
      final app = await open(tester, home: host(), keepUserId: -1);
      await tester.tap(key('go-deeper'));
      await animated(tester);
      await tester.runAsync(app.notifier.lock);
      await settle(tester, 8);
      expect(login, findsOneWidget);

      // On the tiles: back does nothing.
      await tester.binding.handlePopRoute();
      await animated(tester);
      expect(login, findsOneWidget);
      expect(app.session.locked, isTrue);

      // On the PIN: back goes to the tiles.
      await tester.tap(key('user-tile-${sami.id}'));
      await settle(tester, 6);
      expect(key('user-login-pin'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await animated(tester);
      expect(key('user-login-pin'), findsNothing);
      expect(key('user-tile-${sami.id}'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await animated(tester);
      expect(login, findsOneWidget);

      // And the screen under the lock was not closed by any of it.
      await app.signIn(owner.id!, '1234');
      expect(key('deep-page'), findsOneWidget);
      // Signed in, back works again.
      await tester.binding.handlePopRoute();
      await animated(tester);
      expect(key('deep-page'), findsNothing);
    });

    usersTest('in a shop with users the PIN prompts are permission checks',
        (tester) async {
      final app = await open(tester, home: host(), keepUserId: -2);
      // The cashier may not take goods back: no PIN prompt — "ask a
      // manager".
      await tester.tap(key('ask-returns'));
      await animated(tester);
      expect(key('pin-entry-dialog'), findsNothing);
      expect(key('manager-override-dialog'), findsOneWidget);
      await tester.tap(key('manager-override-cancel'));
      await animated(tester);

      // The Owner is asked nothing at all.
      await tester.runAsync(app.notifier.lock);
      await settle(tester, 8);
      await app.signIn(owner.id!, '1234');
      await tester.tap(key('ask-returns'));
      await animated(tester);
      await tester.tap(key('ask-pin'));
      await animated(tester);
      expect(key('pin-entry-dialog'), findsNothing);
      expect(key('manager-override-dialog'), findsNothing);
    });

    usersTest('the settings are the Owner\'s; the two "PIN to open…" switches '
        'are gone', (tester) async {
      final app =
          await open(tester, home: const SettingsScreen(), keepUserId: -2);
      // Sami, a cashier, has no permission for the settings.
      expect(key('admin-locked'), findsOneWidget);
      await tester.runAsync(app.notifier.lock);
      await settle(tester, 8);
      await app.signIn(owner.id!, '1234');
      await animated(tester);
      expect(key('admin-locked'), findsNothing);
      await reach(tester, key('setting-pin'));
      expect(key('setting-admin-require-pin'), findsNothing);
      await reach(tester, key('setting-audit-log'));
      expect(key('setting-admin-require-pin'), findsNothing);
      // All the way down: the debts' switch is not there either.
      for (var i = 0; i < 12; i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -500));
        await settle(tester, 4);
        expect(key('setting-debt-require-pin'), findsNothing);
        expect(key('setting-admin-require-pin'), findsNothing);
      }
    });

    // (App 1.4.6: the device's switch "Ask who is selling every time"; what
    // happens without it is in remembered_user_test.dart.)
    group('the auto-lock', () {
      usersTest('locks after the "lock again after" time without a touch',
          (tester) async {
        final app = await open(
          tester,
          keepUserId: -2,
          idleMinutes: 5,
          askEveryTime: true,
        );
        await app.pass(minutes * 4);
        expect(login, findsNothing);
        await app.pass(minutes * 1 + const Duration(seconds: 1));
        await settle(tester, 8);
        expect(login, findsOneWidget);
        expect(app.session.locked, isTrue);
        // The same user comes back with their PIN.
        await app.signIn(sami.id!, '5678');
        expect(login, findsNothing);
      });

      usersTest('every touch starts the time over', (tester) async {
        final app = await open(
          tester,
          keepUserId: -2,
          idleMinutes: 5,
          askEveryTime: true,
        );
        await app.pass(minutes * 4);
        await tester.tapAt(const Offset(300, 60));
        await settle(tester, 2);
        await app.pass(minutes * 4);
        expect(login, findsNothing);
        await app.pass(minutes * 1 + const Duration(seconds: 1));
        await settle(tester, 8);
        expect(login, findsOneWidget);
      });

      usersTest('a short trip to the background does not lock', (tester) async {
        final app = await open(
          tester,
          keepUserId: -2,
          idleMinutes: 5,
          askEveryTime: true,
        );
        await app.pass(minutes * 1);
        app.leave();
        app.asleepFor(minutes * 2);
        await app.comeBack();
        expect(login, findsNothing);
        expect(app.session.currentId, sami.id);
      });

      usersTest('a phone left asleep longer than that is locked when it wakes',
          (tester) async {
        final app = await open(
          tester,
          keepUserId: -2,
          idleMinutes: 5,
          askEveryTime: true,
        );
        await app.pass(minutes * 1);
        app.leave();
        // No timer runs while Android has the app frozen.
        app.asleepFor(minutes * 10);
        await app.comeBack();
        await settle(tester, 8);
        expect(login, findsOneWidget);
        expect(app.session.locked, isTrue);
      });

      usersTest('the time is the "lock again after" setting of the PIN: 15 '
          'minutes means 15', (tester) async {
        final app = await open(
          tester,
          keepUserId: -2,
          idleMinutes: 15,
          askEveryTime: true,
        );
        await app.pass(minutes * 14);
        expect(login, findsNothing);
        await app.pass(minutes * 1 + const Duration(seconds: 1));
        await settle(tester, 8);
        expect(login, findsOneWidget);
      });
    });
  });
}
