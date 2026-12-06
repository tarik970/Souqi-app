import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/users/authorize.dart';
import 'package:souqi/features/users/roles_screen.dart';
import 'package:souqi/features/users/user_form_screen.dart';
import 'package:souqi/features/users/user_lock.dart';
import 'package:souqi/features/users/users_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/db_test_utils.dart';
import '../turkish_test_kit.dart' show loadAppFonts;
import 'users_test_kit.dart';

/// THE USERS SCREENS ON THE SMALLEST PHONE (app 1.3.0): 360×640 at font
/// scale 1.3 with the REAL fonts and the app's theme, in Arabic, English
/// and Turkish, with names as long as real ones get and the keyboard up on
/// the forms — nothing may overflow.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    UserBackBlock.install();
    await loadAppFonts();
  });

  const phone = Size(360, 640);
  const keyboardInset = 280.0;
  const longNames = [
    'عبد الرحمن عبد اللطيف الحموي',
    'Muhammed Abdülkadir Şekeroğlu',
    'Christopher Montgomery-Smith',
    'سامي',
    'Çağla',
    'محمد نور الدين',
    'Li',
  ];
  const longRole = 'مسؤول الوردية المسائية والمستودع — Akşam vardiyası sorumlusu';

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
  UserRepository repository() => UserRepository(database.db);

  /// The Owner and [count] more users with long names — stopped ones among
  /// them when [withStopped] — and a role of the shop's own with a very
  /// long name. Returns the Owner.
  Future<AppUser> crowd(
    WidgetTester tester, {
    int count = 7,
    bool withStopped = true,
  }) =>
      onDb(tester, () async {
        final owner = await seedOwner(database, name: longNames.first);
        final roles = await repository().roles();
        final own = await repository().saveRole(const Role(
          name: longRole,
          permissions: {Permission.sell, Permission.discount},
          discountMaxBp: 1250,
        ));
        final roleIds = [
          own,
          roles[1].id!,
          roles[2].id!,
          roles[0].id!,
        ];
        for (var i = 0; i < count; i++) {
          // Straight into the table: seven slow PIN hashes per test and
          // language buy nothing here.
          final id = await database.db.insert('users', {
            'name': longNames[(i + 1) % longNames.length] +
                (i + 1 >= longNames.length ? ' $i' : ''),
            'role_id': roleIds[i % roleIds.length],
            'is_primary': 0,
            'pin_hash': 'x',
            'pin_salt': 'eA==',
            'color': userTileColors[(i + 1) % userTileColors.length],
            'is_active': withStopped && i.isOdd && i > 1 ? 0 : 1,
          });
          expect(id, greaterThan(0));
        }
        return owner;
      });

  Future<UsersApp> pumpPhone(
    WidgetTester tester,
    Widget screen, {
    required String locale,
    int? keepUserId,
  }) async {
    final app = await pumpUsersApp(
      tester,
      database,
      screen,
      locale: locale,
      size: phone,
      textScale: 1.3,
      realTheme: true,
      keepUserId: keepUserId,
    );
    await settle(tester, 12);
    expect(tester.takeException(), isNull, reason: 'first frame, $locale');
    return app;
  }

  Future<void> keyboard(WidgetTester tester, {required bool up}) async {
    tester.view.viewInsets = up
        ? FakeViewPadding(bottom: keyboardInset * tester.view.devicePixelRatio)
        : FakeViewPadding.zero;
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'keyboard up: $up');
  }

  Finder vertical() => find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      );

  /// Drags the page to its end: a lazy list only lays out what it reaches.
  Future<void> scrollThrough(WidgetTester tester) async {
    if (vertical().evaluate().isEmpty) return;
    final list = vertical().first;
    for (var i = 0; i < 80; i++) {
      final position = tester.state<ScrollableState>(list).position;
      if (position.pixels >= position.maxScrollExtent) break;
      await tester.drag(list, const Offset(0, -160));
      await settle(tester, 4);
      expect(tester.takeException(), isNull, reason: 'scrolled to step $i');
    }
  }

  /// Back to the top of the page (`reach` only ever scrolls down).
  Future<void> toTop(WidgetTester tester) async {
    tester.state<ScrollableState>(vertical().first).position.jumpTo(0);
    await settle(tester, 4);
    expect(tester.takeException(), isNull);
  }

  Widget dialogHost(Future<Object?> Function(BuildContext context) open) =>
      Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: FilledButton(
              key: const ValueKey('open'),
              onPressed: () => open(context),
              child: const Text('open'),
            ),
          ),
        ),
      );

  for (final locale in ['ar', 'en', 'tr']) {
    group(locale, () {
      usersTest('the users list, long names, stopped users', (tester) async {
        final owner = await crowd(tester);
        await pumpPhone(
          tester,
          const UsersScreen(),
          locale: locale,
          keepUserId: owner.id,
        );
        expect(find.byType(ListTile), findsWidgets);
        await scrollThrough(tester);
      });

      usersTest('the Owner alone, with the note', (tester) async {
        await onDb(tester, () => seedOwner(database, name: longNames.first));
        await pumpPhone(tester, const UsersScreen(), locale: locale);
        expect(key('users-single-note'), findsOneWidget);
        await scrollThrough(tester);
      });

      usersTest('the first visit: the Owner\'s name, keyboard up',
          (tester) async {
        await pumpPhone(tester, const UsersScreen(), locale: locale);
        expect(key('users-owner-setup'), findsOneWidget);
        await tester.tap(key('users-owner-name'));
        await keyboard(tester, up: true);
        await tester.enterText(key('users-owner-name'), '');
        await tester.tap(key('users-owner-create'));
        await settle(tester, 6);
        expect(tester.takeException(), isNull);
        await scrollThrough(tester);
        await keyboard(tester, up: false);
      });

      usersTest('a new user: every error showing, keyboard up',
          (tester) async {
        final owner = await crowd(tester, count: 1);
        await pumpPhone(
          tester,
          const UserFormScreen(),
          locale: locale,
          keepUserId: owner.id,
        );
        await keyboard(tester, up: true);
        await tester.enterText(key('user-form-name'), longNames[2]);
        await reach(tester, key('user-form-save'));
        await tester.tap(key('user-form-save'));
        await settle(tester, 6);
        expect(tester.takeException(), isNull);
        // The role picker with the long role in it.
        await toTop(tester);
        await reach(tester, key('user-form-role'));
        await tester.tap(key('user-form-role'));
        await animated(tester);
        expect(tester.takeException(), isNull);
        await tester.tap(find.textContaining('Akşam').last);
        await animated(tester);
        expect(tester.takeException(), isNull);
        await scrollThrough(tester);
        await keyboard(tester, up: false);
        await scrollThrough(tester);
      });

      usersTest('an existing user and the primary Owner', (tester) async {
        final owner = await crowd(tester, count: 2);
        final users = await onDb(tester, () => repository().users());
        final other = users.firstWhere((u) => !u.isPrimary);
        await pumpPhone(
          tester,
          UserFormScreen(user: other),
          locale: locale,
          keepUserId: owner.id,
        );
        await scrollThrough(tester);
        await pumpPhone(
          tester,
          UserFormScreen(user: owner),
          locale: locale,
          keepUserId: owner.id,
        );
        expect(key('user-form-owner-note'), findsOneWidget);
        await scrollThrough(tester);
      });

      usersTest('the new-PIN dialog, both errors, keyboard up', (tester) async {
        final owner = await crowd(tester, count: 1);
        await pumpPhone(
          tester,
          dialogHost(
            (context) => showDialog<bool>(
              context: context,
              builder: (_) => UserPinDialog(user: owner),
            ),
          ),
          locale: locale,
          keepUserId: owner.id,
        );
        await tester.tap(key('open'));
        await animated(tester);
        expect(key('user-pin-dialog'), findsOneWidget);
        await keyboard(tester, up: true);
        await tester.tap(key('user-pin-save'));
        await settle(tester, 6);
        expect(tester.takeException(), isNull);
        await tester.enterText(key('user-pin-new'), '1234');
        await tester.enterText(key('user-pin-again'), '4321');
        await tester.tap(key('user-pin-save'));
        await settle(tester, 6);
        expect(tester.takeException(), isNull);
        await keyboard(tester, up: false);
      });

      usersTest('the "remove user" question', (tester) async {
        final owner = await crowd(tester, count: 1);
        final other = (await onDb(tester, () => repository().users()))
            .firstWhere((u) => !u.isPrimary);
        await pumpPhone(
          tester,
          UserFormScreen(user: other),
          locale: locale,
          keepUserId: owner.id,
        );
        await reach(tester, key('user-form-remove'));
        await tester.tap(key('user-form-remove'));
        await animated(tester);
        expect(key('user-remove-dialog'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      usersTest('the roles list', (tester) async {
        final owner = await crowd(tester);
        await pumpPhone(
          tester,
          const RolesScreen(),
          locale: locale,
          keepUserId: owner.id,
        );
        expect(find.textContaining('Akşam'), findsOneWidget);
        await scrollThrough(tester);
      });

      usersTest('the permission matrix: a role of the shop\'s own, a preset, '
          'the Owner — keyboard up on the discount', (tester) async {
        final owner = await crowd(tester, count: 1);
        final roles = await onDb(tester, () => repository().roles());
        final own = roles.firstWhere((r) => !r.isPreset);

        await pumpPhone(
          tester,
          RoleEditScreen(role: own),
          locale: locale,
          keepUserId: owner.id,
        );
        await reach(tester, key('role-discount-max'));
        await tester.tap(key('role-discount-max'));
        await keyboard(tester, up: true);
        await tester.enterText(key('role-discount-max'), '250');
        await scrollThrough(tester);
        await tester.tap(key('role-save'));
        await settle(tester, 6);
        expect(tester.takeException(), isNull);
        await keyboard(tester, up: false);
        await scrollThrough(tester);

        for (final role in roles.where((r) => r.isPreset)) {
          await pumpPhone(
            tester,
            RoleEditScreen(role: role),
            locale: locale,
            keepUserId: owner.id,
          );
          await scrollThrough(tester);
        }
        await pumpPhone(
          tester,
          const RoleEditScreen(),
          locale: locale,
          keepUserId: owner.id,
        );
        await keyboard(tester, up: true);
        await scrollThrough(tester);
        await keyboard(tester, up: false);
      });

      usersTest('the sign-in screen with two users', (tester) async {
        final owner = await crowd(tester, count: 1, withStopped: false);
        final app = await pumpPhone(
          tester,
          const Scaffold(body: SizedBox.expand()),
          locale: locale,
        );
        expect(key('user-login'), findsOneWidget);
        await scrollThrough(tester);
        // The PIN step, a wrong PIN's message, the keyboard up.
        await tester.tap(key('user-tile-${owner.id}'));
        await settle(tester, 6);
        await keyboard(tester, up: true);
        expect(key('user-login-forgot'), findsOneWidget);
        // "Continue" is above the keyboard: nothing to scroll for.
        expect(
          tester.getRect(key('user-login-ok')).bottom,
          lessThanOrEqualTo(phone.height - keyboardInset),
        );
        await app.enterPin(owner.id!, '0000');
        expect(app.session.locked, isTrue);
        expect(tester.takeException(), isNull);
        await app.enterPin(owner.id!, '12');
        expect(tester.takeException(), isNull);
        await keyboard(tester, up: false);
      });

      usersTest('the sign-in screen with eight users', (tester) async {
        await crowd(tester, withStopped: false);
        await pumpPhone(
          tester,
          const Scaffold(body: SizedBox.expand()),
          locale: locale,
        );
        expect(key('user-login'), findsOneWidget);
        expect(find.byType(UserBadge), findsWidgets);
        await scrollThrough(tester);
        final last = (await onDb(tester, () => repository().users())).last;
        await reach(tester, key('user-tile-${last.id}'));
        await tester.tap(key('user-tile-${last.id}'));
        await settle(tester, 6);
        expect(key('user-login-pin'), findsOneWidget);
        await keyboard(tester, up: true);
        await keyboard(tester, up: false);
      });

      usersTest('"ask a manager": the dialog, a wrong PIN, keyboard up',
          (tester) async {
        final owner = await crowd(tester, count: 3, withStopped: false);
        final cashierRole =
            await onDb(tester, () => presetRole(database, RolePreset.cashier));
        final cashier = (await onDb(tester, () => repository().users()))
            .firstWhere((u) => u.roleId == cashierRole.id);
        final app = await pumpPhone(
          tester,
          dialogHost(
            (context) => authorizeBy(context, Permission.deleteInvoices),
          ),
          locale: locale,
          keepUserId: cashier.id,
        );
        expect(app.session.currentId, cashier.id);
        await tester.tap(key('open'));
        await animated(tester);
        expect(key('manager-override-dialog'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await keyboard(tester, up: true);
        await tester.enterText(key('manager-override-pin'), '0000');
        await tester.tap(key('manager-override-allow'));
        await settle(tester, 20);
        expect(key('manager-override-dialog'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await keyboard(tester, up: false);
        expect(owner.isPrimary, isTrue);
      });

      usersTest('the home screen\'s app bar with a long name', (tester) async {
        final owner = await crowd(tester, count: 1, withStopped: false);
        await pumpPhone(
          tester,
          const HomeScreen(),
          locale: locale,
          keepUserId: owner.id,
        );
        expect(key('user-switch'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      usersTest('the Users tile in the settings', (tester) async {
        final owner = await crowd(tester, count: 1);
        await pumpPhone(
          tester,
          const Scaffold(body: Column(children: [UsersSettingsTile()])),
          locale: locale,
          keepUserId: owner.id,
        );
        expect(key('setting-users'), findsOneWidget);
      });
    });
  }
}
