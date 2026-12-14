import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/platform/native_bridge.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/hand_in.dart';
import 'package:souqi/data/sync/left_shop.dart';
import 'package:souqi/data/sync/sync_runtime.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/sync/devices_screen.dart';
import 'package:souqi/features/sync/left_shop_notice.dart';
import 'package:souqi/features/sync/removed_device.dart';
import 'package:souqi/features/sync/sync_providers.dart';
import 'package:souqi/features/users/user_session.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'invoice_test_utils.dart' show FakeNativeBridge;
import 'sync_test_kit.dart';
import 'turkish_test_kit.dart' show loadAppFonts;

/// "LEAVE THE SHOP" ON THE REMOVED NOTICE, AND WHAT COMES AFTER (app 1.4.5).
///
/// - A phone the main device removed leaves from the notice itself: no PIN
///   in front of the button, the same question and the same warning about
///   records that are only here as on Settings → Devices & sync.
/// - A phone that has left still holds the shop's users and its PIN: it
///   says so once in a dialog and then on a card, and offers "Reset users
///   and PIN" — the shop's PIN, a full backup first, then one transaction.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  const ownerPin = '2580';
  const backupPassword = 'left shop 42';
  const phone = Size(360, 640);

  late AppDatabase database;
  late Directory root;
  late FakeNativeBridge bridge;
  final restarts = <(AppDatabase, AppRestartNotice?)>[];

  setUp(() async {
    database = await openTestDb();
    root = await Directory.systemTemp.createTemp('souqi-left-shop-');
    bridge = FakeNativeBridge();
    restarts.clear();
  });

  tearDown(() async {
    FeatureGate.reset();
    DeviceGate.reset();
    await database.close();
    try {
      await root.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle for a moment.
    }
  });

  final en = syncTexts('en');
  Database db() => database.db;
  SettingsRepository settings() => SettingsRepository(db());
  PinRepository pins() => PinRepository(settings());

  /// THE SHOP THIS PHONE IS IN: a PIN ([pin]) and, with [users], an Owner
  /// and two cashiers. Returns the users' ids, the Owner first.
  Future<List<int>> shop({bool pin = true, bool users = false}) async {
    if (pin) await pins().set(ownerPin);
    if (!users) return const [];
    final repository = UserRepository(db());
    final owner = await repository.createPrimaryOwner(name: 'Abu Ali');
    final cashier = (await repository.roles())
        .firstWhere((role) => role.presetKey == RolePreset.cashier);
    final first = await repository.createUser(
      name: 'Sami',
      roleId: cashier.id!,
      pin: '1111',
    );
    final second = await repository.createUser(
      name: 'Huda',
      roleId: cashier.id!,
      pin: '2222',
    );
    return [owner.id!, first.id!, second.id!];
  }

  /// This phone becomes a counter of that shop, with nothing unsent.
  Future<void> counter() async {
    // As the app's start does: the database knows which settings are this
    // device's own (a counter may write no others).
    await SyncRepository(db()).refreshLocalSettingKeys();
    await makeClient(database);
    await allSent(database);
    DeviceGate.apply(await SyncRepository(db()).identity());
  }

  /// …and leaves it, the way the app does.
  Future<void> leave() async {
    await DeviceRepository(db()).leaveShop();
    DeviceGate.apply(await SyncRepository(db()).identity());
    DeviceGate.removed = false;
    DeviceGate.formerMain = false;
  }

  Future<String> noticeState() async =>
      await settings().getStringOrNull(SettingsKeys.leftShopNotice) ?? '';

  Future<List<Map<String, Object?>>> audit(String action) async => [
        for (final line in await db().query(
          'audit_log',
          where: 'action = ?',
          whereArgs: [action],
          orderBy: 'id ASC',
        ))
          (jsonDecode(line['details']! as String) as Map).cast<String, Object?>(),
      ];

  // ---- What the phone remembers, and the reset itself -------------------

  group('the phone that left: what it remembers', () {
    test('leaving a shop that has a PIN or users is noted; a shop with '
        'neither leaves no note at all', () async {
      await counter();
      await leave();
      expect(await noticeState(), '');
      expect((await LeftShop.notice(db())).isOn, isFalse);
      expect(
        await db().query(
          'settings',
          where: 'key = ?',
          whereArgs: [SettingsKeys.leftShopNotice],
        ),
        isEmpty,
        reason: 'no row for a phone that has nothing to say',
      );

      // A PIN came along.
      await shop();
      await counter();
      await leave();
      expect(await noticeState(), SettingsKeys.leftShopNew);
      final notice = await LeftShop.notice(db());
      expect(notice.isOn, isTrue);
      expect(notice.isNew, isTrue);
      expect(notice.onHome, isTrue);
      expect(notice.pinSet, isTrue);
      expect(notice.users, 0);
      // Leaving is still logged as it was.
      expect(await audit('DEVICE_LEAVE'), hasLength(2));
    });

    test('the note is this DEVICE\'s: a setting of the device that is not '
        'carried into a shop it joins', () {
      expect(SettingsKeys.deviceKeys, contains(SettingsKeys.leftShopNotice));
      expect(
        SettingsKeys.notCarriedIntoAShop,
        contains(SettingsKeys.leftShopNotice),
      );
    });

    test('shown, hidden on the home screen, dismissed', () async {
      final ids = await shop(users: true);
      await counter();
      await leave();
      var notice = await LeftShop.notice(db());
      expect(notice.users, 2);
      expect(notice.pinSet, isTrue);

      await LeftShop.markShown(db());
      notice = await LeftShop.notice(db());
      expect(notice.isNew, isFalse);
      expect(notice.onHome, isTrue);
      // (Said once: marking it again changes nothing.)
      await LeftShop.markShown(db());
      expect(await noticeState(), SettingsKeys.leftShopShown);

      await LeftShop.hide(db());
      notice = await LeftShop.notice(db());
      expect(notice.isOn, isTrue);
      expect(notice.onHome, isFalse);

      await LeftShop.dismiss(db());
      expect((await LeftShop.notice(db())).isOn, isFalse);
      // Nothing else was touched.
      expect(await pins().isSet(), isTrue);
      expect(await UserRepository(db()).users(), hasLength(ids.length));
      // …and a notice that is over is not brought back by "hide".
      await LeftShop.hide(db());
      expect(await noticeState(), '');
    });

    test('a notice whose reason is gone ends by itself: the users and the '
        'PIN were removed by hand — a PIN chosen later is not taken for the '
        'old shop\'s', () async {
      final ids = await shop(users: true);
      await counter();
      await leave();
      final repository = UserRepository(db());
      await repository.remove(ids[1]);
      await repository.remove(ids[2]);
      expect((await LeftShop.notice(db())).isOn, isTrue, reason: 'the PIN');
      await pins().clear();
      expect((await LeftShop.notice(db())).isOn, isFalse);
      expect(await noticeState(), '');

      await pins().set('9999');
      expect((await LeftShop.notice(db())).isOn, isFalse);
    });

    test('never on a counter, never on a main device', () async {
      await shop();
      await counter();
      await leave();
      expect((await LeftShop.notice(db())).isOn, isTrue);

      // A counter again (a note that came along all the same says nothing).
      await makeClient(database);
      expect((await LeftShop.notice(db())).isOn, isFalse);
      expect(await noticeState(), SettingsKeys.leftShopNew);

      // The main device of a shop of its own: the note is over.
      await db().update(
        'local_state',
        {'role': DeviceRole.standalone.db, 'shop_id': null},
        where: 'id = 1',
      );
      await makeHub(database);
      expect((await LeftShop.notice(db())).isOn, isFalse);
      expect(await noticeState(), '');
    });
  });

  group('"Reset users and PIN": the one transaction', () {
    test('every user but the Owner is taken off the lists the way a removal '
        'does it (no row deleted), the PIN and its recovery code are gone, '
        'every lock-out is forgotten, the notice is over, and the audit log '
        'has one line', () async {
      final ids = await shop(users: true);
      await counter();
      await leave();
      // Wrong PINs were typed on this phone, the shop's and a cashier's.
      expect(await pins().verify('0000'), isA<PinWrong>());
      expect(await pins().verify('0001'), isA<PinWrong>());
      await db().insert('user_pin_guards', {
        'user_id': ids[1],
        'failed_attempts': 5,
        'locked_until': 4102444800000,
      });
      await settings().setString(
        SettingsKeys.pinUserLockTimers,
        jsonEncode({
          '${ids[1]}': {'left': 30000},
        }),
      );
      final usersBefore = await db().query('users', orderBy: 'id ASC');
      final at = DateTime.utc(2026, 12, 13, 9, 30);

      final done = await LeftShop.reset(
        db(),
        backupFile: 'souqi-backup-2026-12-13-0930.souqi',
        clock: () => at,
      );
      expect(done.users, ['Huda', 'Sami']);
      expect(done.pinCleared, isTrue);

      // THE USERS: every row is still there.
      final usersAfter = await db().query('users', orderBy: 'id ASC');
      expect(usersAfter, hasLength(usersBefore.length));
      final owner = usersAfter.firstWhere((row) => row['id'] == ids[0]);
      expect(owner['is_primary'], 1);
      expect(owner['is_active'], 1);
      expect(owner['removed_at'], isNull);
      for (final id in ids.skip(1)) {
        final row = usersAfter.firstWhere((row) => row['id'] == id);
        expect(row['is_active'], 0, reason: '$id');
        expect(row['removed_at'], at.millisecondsSinceEpoch, reason: '$id');
        expect(row['pin_hash'], isNull, reason: '$id');
        expect(row['pin_salt'], isNull, reason: '$id');
        // What they sold keeps their name.
        expect(
          row['name'],
          usersBefore.firstWhere((before) => before['id'] == id)['name'],
        );
      }
      final repository = UserRepository(db());
      expect(await repository.users(), hasLength(1));
      expect((await repository.users()).single.isPrimary, isTrue);
      expect(await repository.users(includeRemoved: true), hasLength(3));

      // THE PIN and its recovery code, and what was counted against them.
      expect(await pins().isSet(), isFalse);
      expect(await pins().hasRecoveryCode(), isFalse);
      for (final key in const [
        SettingsKeys.pinHash,
        SettingsKeys.pinSalt,
        SettingsKeys.pinRecoveryHash,
        SettingsKeys.pinRecoverySalt,
      ]) {
        expect(await settings().getStringOrNull(key), '', reason: key);
      }
      expect(await settings().getInt(SettingsKeys.pinFailedAttempts), 0);
      expect(await settings().getInt(SettingsKeys.pinLockedUntil), 0);
      // EVERY USER'S LOCK-OUT.
      expect(await db().query('user_pin_guards'), isEmpty);
      expect(
        await settings().getStringOrNull(SettingsKeys.pinUserLockTimers),
        '',
      );

      // THE NOTICE is over.
      expect(await noticeState(), '');
      expect((await LeftShop.notice(db())).isOn, isFalse);

      // ONE LINE in the audit log — and none per user.
      expect(await audit('USERS_PIN_RESET'), [
        {
          'users_removed': 2,
          'names': 'Huda, Sami',
          'pin_cleared': 1,
          'file': 'souqi-backup-2026-12-13-0930.souqi',
        },
      ]);
      expect(await audit('USER_REMOVE'), isEmpty);

      // Nobody is asked who they are any more.
      final session = await UserSession.load(db());
      expect(session.multiUser, isFalse);
      expect(session.currentId, ids[0]);
      expect(session.locked, isFalse);
    });

    test('a shop without users: only the PIN goes — and a second reset '
        'finds nothing to do but says so in the log', () async {
      await shop();
      await counter();
      await leave();
      final first = await LeftShop.reset(db());
      expect(first.users, isEmpty);
      expect(first.pinCleared, isTrue);
      expect(await pins().isSet(), isFalse);
      final second = await LeftShop.reset(db());
      expect(second.users, isEmpty);
      expect(second.pinCleared, isFalse);
      expect(await audit('USERS_PIN_RESET'), [
        {'users_removed': 0, 'pin_cleared': 1},
        {'users_removed': 0},
      ]);
    });

    test('never on a phone that is in a shop: a counter and a main device '
        'are refused, and nothing changes', () async {
      final ids = await shop(users: true);
      await counter();
      await expectLater(
        LeftShop.reset(db()),
        throwsA(
          isA<NotOnItsOwnException>()
              .having((e) => e.role, 'role', DeviceRole.client),
        ),
      );
      await leave();
      await makeHub(database);
      await expectLater(
        LeftShop.reset(db()),
        throwsA(
          isA<NotOnItsOwnException>()
              .having((e) => e.role, 'role', DeviceRole.hub),
        ),
      );
      expect(await pins().isSet(), isTrue);
      expect(await UserRepository(db()).users(), hasLength(ids.length));
      expect(await audit('USERS_PIN_RESET'), isEmpty);
    });
  });

  // ---- The words --------------------------------------------------------

  group('the words say only what is true of the phone', () {
    LeftShopWords words({
      required int users,
      required bool pin,
      required bool asksWho,
    }) =>
        LeftShopWords.of(
          en,
          LeftShopNotice(
            state: SettingsKeys.leftShopShown,
            pinSet: pin,
            users: users,
          ),
          asksWho: asksWho,
        );

    test('what it holds: a PIN only — users and the PIN, asking who is '
        'selling or not — users without a PIN', () {
      // MOST SHOPS: a PIN and no users. Not a word about users or about
      // who is selling, whatever the license says.
      for (final asksWho in const [false, true]) {
        expect(
          words(users: 0, pin: true, asksWho: asksWho).text,
          en.sfxLeftTextPin,
        );
      }
      expect(en.sfxLeftTextPin, isNot(contains('users')));
      expect(en.sfxLeftTextPin, isNot(contains('who is selling')));
      expect(en.sfxLeftTextPin, contains('PIN'));

      // A shop with users, on a phone that asks who is selling.
      expect(
        words(users: 2, pin: true, asksWho: true).text,
        en.sfxLeftText,
      );
      expect(en.sfxLeftText, contains("the shop's users and the owner's PIN"));
      expect(en.sfxLeftText, contains('goes on asking who is selling'));

      // The same users on a phone whose own license has none: they are
      // there, but nobody is asked who is selling.
      expect(
        words(users: 2, pin: true, asksWho: false).text,
        en.sfxLeftTextQuiet,
      );
      expect(
        en.sfxLeftTextQuiet,
        contains("the shop's users and the owner's PIN"),
      );
      expect(en.sfxLeftTextQuiet, contains('does not ask who is selling'));

      // Users without a shop PIN (not a state the app makes).
      expect(
        words(users: 1, pin: false, asksWho: true).text,
        en.sfxLeftTextUsers,
      );
      expect(
        words(users: 1, pin: false, asksWho: false).text,
        en.sfxLeftTextUsersQuiet,
      );
      for (final text in [en.sfxLeftTextUsers, en.sfxLeftTextUsersQuiet]) {
        expect(text, isNot(contains('PIN')));
      }
    });

    test('the reset is worded as what it does: with no users to remove it '
        'removes the PIN, and says nothing else', () {
      final both = words(users: 3, pin: true, asksWho: true);
      expect(both.action, en.sfxResetAction);
      expect(both.keep, en.sfxLeftKeep);
      expect(both.resetHint, en.sfxLeftResetHint);
      expect(both.confirmTitle, en.sfxResetConfirmTitle);
      expect(both.confirmText, en.sfxResetConfirmText);
      expect(both.confirm, en.sfxResetBackUpAndReset);
      expect(both.pinReason, en.sfxResetPinReason);
      expect(both.backupSavedText, en.sfxResetBackupSavedText);
      expect(both.now, en.sfxResetNow);
      expect(both.backupFailed, en.sfxResetBackupFailed);

      final pinOnly = words(users: 0, pin: true, asksWho: false);
      expect(pinOnly.action, en.sfxResetActionPin);
      expect(pinOnly.keep, en.sfxLeftKeepPin);
      expect(pinOnly.resetHint, en.sfxLeftResetHintPin);
      expect(pinOnly.confirmTitle, en.sfxResetConfirmTitlePin);
      expect(pinOnly.confirmText, en.sfxResetConfirmTextPin);
      expect(pinOnly.confirm, en.sfxResetBackUpAndRemove);
      expect(pinOnly.pinReason, en.sfxResetPinReasonPin);
      expect(pinOnly.backupSavedText, en.sfxResetBackupSavedTextPin);
      expect(pinOnly.now, en.sfxResetNowPin);
      expect(pinOnly.backupFailed, en.sfxResetBackupFailedPin);
      for (final locale in const ['ar', 'en', 'tr']) {
        final l10n = syncTexts(locale);
        final said = LeftShopWords(
          l10n,
          users: false,
          pin: true,
          asksWho: false,
        );
        // The word for "users" of each language is in none of them.
        final usersWord = switch (locale) {
          'ar' => 'مستخدم',
          'tr' => 'ullanıcı',
          _ => 'user',
        };
        for (final text in [
          said.text,
          said.action,
          said.keep,
          said.resetHint,
          said.confirmTitle,
          said.confirmText,
          said.confirm,
          said.pinReason,
          said.backupSavedText,
          said.now,
          said.backupFailed,
          l10n.sfxResetDonePin,
          // What is said to both kinds of phone.
          l10n.sfxLeftTitle,
          l10n.sfxLeftNeedsPin,
          l10n.sfxResetNothingTitle,
          l10n.sfxLeftKept,
          l10n.sfxLeftHidden,
        ]) {
          expect(text, isNot(contains(usersWord)), reason: '$locale: $text');
        }
      }
      // What is said afterwards never claims the phone HAD asked who is
      // selling.
      expect(en.sfxResetDone, isNot(contains('no longer')));
      expect(en.sfxResetDone, contains('does not ask who is selling'));
      expect(
        en.sfxResetDonePin,
        'The PIN was removed. This phone has no PIN now.',
      );
    });
  });

  // ---- The screens ------------------------------------------------------

  List<Override> shell([List<Override> more = const []]) => [
        appRestartProvider.overrideWithValue((db, notice) async {
          restarts.add((db, notice));
        }),
        ...joinOverrides(root),
        ...more,
      ];

  /// What the home screen shows of all this, alone on a page.
  Widget homeLike() => Scaffold(
        body: ListView(
          children: const [RemovedDeviceBanner(), LeftShopCard()],
        ),
      );

  Future<void> tap(WidgetTester tester, String key) async {
    await reach(tester, syncKey(key));
    await tester.tap(syncKey(key));
    await animated(tester);
  }

  Future<DeviceRole> role(WidgetTester tester) => onDb(
        tester,
        () async => (await SyncRepository(db()).identity())!.role,
      );

  /// A counter of a shop ([pin], [users]) that the main device removed:
  /// [unsent] records are only here; [phase] is where its hand-in stands;
  /// [replacedBy]: it had been the main device.
  Future<List<int>> removedCounter(
    WidgetTester tester, {
    bool pin = true,
    bool users = false,
    int unsent = 0,
    RemovedPhase phase = RemovedPhase.handingIn,
    String? replacedBy,
  }) =>
      onDb(tester, () async {
        final ids = await shop(pin: pin, users: users);
        await counter();
        await unsentWork(database, unsent);
        if (replacedBy != null) {
          await SyncStore(db()).write(
            RemovedDevice.formerMainKey,
            jsonEncode({'by': 4, 'name': replacedBy}),
          );
        }
        await RemovedDevice.freeze(db());
        if (phase == RemovedPhase.handedIn) {
          await allSent(database);
          await RemovedDevice.refused(db(), const {'retired': 1});
        } else if (phase == RemovedPhase.stranded) {
          await RemovedDevice.refused(db(), const {'retired': 1});
        }
        DeviceGate.apply(await SyncRepository(db()).identity());
        DeviceGate.removed = await RemovedDevice.isRemoved(db());
        DeviceGate.formerMain = await RemovedDevice.wasMain(db());
        return ids;
      });

  /// A phone that was a counter of a shop ([pin], [users]) and has left it.
  Future<List<int>> leftPhone(
    WidgetTester tester, {
    bool pin = true,
    bool users = false,
    bool shown = false,
  }) =>
      onDb(tester, () async {
        final ids = await shop(pin: pin, users: users);
        await counter();
        await leave();
        if (shown) await LeftShop.markShown(db());
        return ids;
      });

  /// The session the app's start loads on this phone as it is now, for the
  /// screens ([signedIn]: who is selling, on a phone that asks).
  Future<Override> sessionNow(WidgetTester tester, {int? signedIn}) async {
    final loaded = await onDb(
      tester,
      () => UserSession.load(db(), keepUserId: signedIn),
    );
    return userSessionProvider.overrideWith(() => UserSessionNotifier(loaded));
  }

  group('the notice of a removed phone', () {
    syncTest('"Leave the shop" is on the notice, and no PIN stands in front '
        'of it: the question, then the phone is on its own — and says what '
        'it still holds', (tester) async {
      await removedCounter(tester, phase: RemovedPhase.handedIn);
      final client = FakeClient();
      await pumpSync(
        tester,
        database,
        homeLike(),
        bridge: bridge,
        overrides: shell([clientRuntimeProvider.overrideWith((ref) => client)]),
      );
      await until(
        tester,
        () => syncShown('removed-device-leave'),
        what: 'the button on the notice',
      );
      expect(
        find.descendant(
          of: syncKey('removed-device-leave'),
          matching: find.text(en.syncLeaveShop),
        ),
        findsOneWidget,
      );

      await tap(tester, 'removed-device-leave');
      await until(
        tester,
        () => syncShown('sync-leave-dialog'),
        what: 'the question',
      );
      // The question of Devices & sync, word for word — and no PIN.
      expect(find.text(en.syncLeaveConfirmText), findsOneWidget);
      expect(syncShown('pin-entry-dialog'), isFalse);
      // Cancel: still a phone of the shop.
      await tap(tester, 'sync-confirm-cancel');
      expect(await role(tester), DeviceRole.client);
      expect(restarts, isEmpty);

      await tap(tester, 'removed-device-leave');
      await until(
        tester,
        () => syncShown('sync-leave-dialog'),
        what: 'the question',
      );
      await tap(tester, 'sync-confirm-yes');
      await until(tester, () => restarts.isNotEmpty, what: 'the leave');
      expect(syncShown('pin-entry-dialog'), isFalse, reason: 'never asked');
      expect(await role(tester), DeviceRole.standalone);
      expect(restarts, hasLength(1));
      expect(identical(restarts.single.$1, database), isTrue);
      // Its cards went back first, as from Devices & sync.
      expect(client.returns, 1);
      expect(client.keeps, 0);
      expect(
        await onDb(tester, () => audit('DEVICE_LEAVE')),
        hasLength(1),
      );

      // AFTER THE LEAVE: the shop's PIN is still here, and the phone says
      // so at once.
      await until(
        tester,
        () => syncShown('left-shop-dialog'),
        what: 'the notice after leaving',
      );
      expect(find.text(en.sfxLeftTitle), findsWidgets);
      expect(syncShown('removed-device-banner'), isFalse);
    });

    syncTest('records that are only here: the warning with their number, as '
        'on Devices & sync — and leaving all the same is still the Owner\'s '
        '(the PIN)', (tester) async {
      await removedCounter(tester, unsent: 3);
      await pumpSync(
        tester,
        database,
        homeLike(),
        bridge: bridge,
        overrides: shell(),
      );
      await until(
        tester,
        () => syncShown('removed-device-leave'),
        what: 'the button on the notice',
      );
      await tap(tester, 'removed-device-leave');
      await until(
        tester,
        () => syncShown('sync-leave-blocked-dialog'),
        what: 'the warning',
      );
      expect(syncShown('sync-leave-dialog'), isFalse);
      expect(
        tester.widget<Text>(syncKey('sync-leave-unsent')).data,
        en.syncUpLeaveUnsent(3),
      );
      // No way through without the tick…
      expect(
        tester.widget<FilledButton>(syncKey('sync-leave-anyway')).onPressed,
        isNull,
      );
      // …and with it, the PIN.
      await tap(tester, 'sync-unsent-tick');
      await tap(tester, 'sync-leave-anyway');
      await until(tester, () => syncShown('pin-entry-dialog'), what: 'the PIN');
      await animated(tester);
      expect(find.text(en.syncUpLeavePinReason), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: syncKey('pin-entry-dialog'),
          matching: find.text(en.cancel),
        ),
      );
      await animated(tester);
      expect(await role(tester), DeviceRole.client);
      expect(restarts, isEmpty);
      expect(await onDb(tester, () => audit('DEVICE_UNSENT_LOST')), isEmpty);
    });

    for (final (phase, unsent, offered) in const [
      (RemovedPhase.handingIn, 4, false),
      (RemovedPhase.handingIn, 0, false),
      (RemovedPhase.stranded, 4, false),
      (RemovedPhase.handedIn, 0, true),
    ]) {
      syncTest('a phone that WAS THE MAIN DEVICE and was replaced gets the '
          'button once it has handed in — not before (${phase.name}, '
          '$unsent): ${offered ? 'offered' : 'not offered'}', (tester) async {
        await removedCounter(
          tester,
          unsent: unsent,
          phase: phase,
          replacedBy: 'Counter 2',
        );
        await pumpSync(tester, database, homeLike(), overrides: shell());
        await until(
          tester,
          () => syncShown('removed-device-banner'),
          what: 'the notice',
        );
        expect(find.text(en.hubrBannerTitle), findsOneWidget);
        expect(syncShown('removed-device-leave'), offered);
      });
    }

    syncTest('a removed counter gets it wherever its hand-in stands — what '
        'is still only here is the flow\'s to say', (tester) async {
      for (final (phase, unsent) in const [
        (RemovedPhase.handingIn, 0),
        (RemovedPhase.stranded, 2),
      ]) {
        expect(
          RemovedDeviceBanner.offersLeave(
            RemovedStatus(phase: phase, unsent: unsent),
          ),
          isTrue,
          reason: phase.name,
        );
      }
      expect(RemovedDeviceBanner.offersLeave(RemovedStatus.none), isFalse);
    });

    syncTest('not on the sale screen\'s strip, and not twice on Devices & '
        'sync, where the page\'s own button is right under the notice',
        (tester) async {
      await removedCounter(tester, phase: RemovedPhase.handedIn);
      await pumpSync(
        tester,
        database,
        Scaffold(
          body: ListView(children: const [RemovedDeviceBanner(flat: true)]),
        ),
        overrides: shell(),
      );
      await until(
        tester,
        () => syncShown('removed-device-banner'),
        what: 'the strip',
      );
      expect(syncShown('removed-device-leave'), isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      final state = FakeSyncState(
        const SyncStatus(
          role: DeviceRole.client,
          phase: SyncPhase.problem,
          problem: SyncProblem.removed,
        ),
      );
      addTearDown(state.close);
      await pumpSync(
        tester,
        database,
        const DevicesScreen(),
        overrides: shell([
          state.override,
          clientRuntimeProvider.overrideWith((ref) => FakeClient()),
        ]),
      );
      await until(
        tester,
        () => syncShown('removed-device-banner'),
        what: 'the notice on the page',
      );
      expect(syncShown('removed-device-leave'), isFalse);
      expect(syncKey('sync-leave'), findsOneWidget);
    });
  });

  group('after leaving', () {
    syncTest('the dialog once; then the card on the home screen until '
        '"Hide", and on Devices & sync until it is dismissed there',
        (tester) async {
      final ids = await leftPhone(tester, users: true);
      // (The shop had users; this phone's own license has none, so it holds
      // them without asking who is selling — the three kinds of phone have
      // a test each below.)
      FeatureGate.applyWithout(const [Feature.users]);
      await pumpSync(tester, database, homeLike(), overrides: shell());
      await until(
        tester,
        () => syncShown('left-shop-dialog'),
        what: 'the notice',
      );
      await animated(tester);
      // What it holds, what the reset does, and what it needs.
      final dialog = syncKey('left-shop-dialog');
      for (final text in [
        en.sfxLeftTitle,
        en.sfxLeftTextQuiet,
        en.sfxLeftResetHint,
        en.sfxLeftNeedsPin,
      ]) {
        expect(
          find.descendant(of: dialog, matching: find.text(text)),
          findsOneWidget,
          reason: text,
        );
      }
      expect(en.sfxLeftNeedsPin, contains("the shop's owner can do it"));
      expect(en.sfxLeftNeedsPin, contains("Android's settings"));
      // Owed once: it is written down before anybody answers.
      expect(
        await onDb(tester, noticeState),
        SettingsKeys.leftShopShown,
      );
      await tap(tester, 'left-shop-later');
      expect(syncShown('left-shop-dialog'), isFalse);

      // THE CARD on the home screen.
      expect(syncKey('left-shop-card'), findsOneWidget);
      expect(find.text(en.sfxLeftTitle), findsOneWidget);
      expect(find.text(en.sfxLeftTextQuiet), findsOneWidget);
      expect(
        find.descendant(
          of: syncKey('left-shop-reset'),
          matching: find.text(en.sfxResetAction),
        ),
        findsOneWidget,
      );

      // A NEW START of the app: no dialog again, the card is there.
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpSync(tester, database, homeLike(), overrides: shell());
      await until(tester, () => syncShown('left-shop-card'), what: 'the card');
      await settle(tester, 20);
      expect(syncShown('left-shop-dialog'), isFalse);

      // "HIDE" takes it off the home screen only.
      expect(
        find.descendant(
          of: syncKey('left-shop-hide'),
          matching: find.text(en.sfxLeftHide),
        ),
        findsOneWidget,
      );
      await tap(tester, 'left-shop-hide');
      await until(
        tester,
        () => !syncShown('left-shop-card'),
        what: 'the card to go',
      );
      expect(find.text(en.sfxLeftHidden), findsOneWidget);
      expect(
        await onDb(tester, noticeState),
        SettingsKeys.leftShopQuiet,
      );

      // DEVICES & SYNC still says it, in full.
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: shell());
      await until(tester, () => syncShown('left-shop-card'), what: 'the card');
      expect(syncKey('sync-alone'), findsOneWidget);
      expect(syncShown('left-shop-dialog'), isFalse);
      for (final text in [
        en.sfxLeftTextQuiet,
        en.sfxLeftResetHint,
        en.sfxLeftNeedsPin,
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(
        find.descendant(
          of: syncKey('left-shop-hide'),
          matching: find.text(en.sfxLeftKeep),
        ),
        findsOneWidget,
      );
      await tap(tester, 'left-shop-hide');
      await until(
        tester,
        () => !syncShown('left-shop-card'),
        what: 'the card to go',
      );
      expect(find.text(en.sfxLeftKept), findsOneWidget);
      expect(await onDb(tester, noticeState), '');
      // The page is the page of a phone on its own; nothing was reset.
      expect(syncKey('sync-make-hub'), findsOneWidget);
      expect(await onDb(tester, () => pins().isSet()), isTrue);
      expect(
        await onDb(tester, () => UserRepository(db()).users()),
        hasLength(ids.length),
      );
      expect(await onDb(tester, () => audit('USERS_PIN_RESET')), isEmpty);
    });

    // THE THREE KINDS OF PHONE. Most shops have no users, only a PIN: such
    // a phone holds no users and never asks who is selling, and nothing on
    // these screens may say it does.
    for (final (name, users, licensed) in const [
      ('only the shop\'s PIN (a shop without users)', false, true),
      ('the users and the PIN, and it asks who is selling', true, true),
      ('the users and the PIN, but its own license has no users', true, false),
    ]) {
      syncTest('says only what is true of this phone — $name: the dialog, '
          'the card on the home screen, the card on Devices & sync',
          (tester) async {
        final ids = await leftPhone(tester, users: users);
        if (!licensed) FeatureGate.applyWithout(const [Feature.users]);
        // The session as the app's start loads it; where somebody must be
        // signed in, the Owner is.
        final who = await sessionNow(tester, signedIn: users ? ids[0] : null);
        final asks = users && licensed;
        final text = !users
            ? en.sfxLeftTextPin
            : asks
                ? en.sfxLeftText
                : en.sfxLeftTextQuiet;
        final hint = users ? en.sfxLeftResetHint : en.sfxLeftResetHintPin;
        final action = users ? en.sfxResetAction : en.sfxResetActionPin;
        final keep = users ? en.sfxLeftKeep : en.sfxLeftKeepPin;
        // Every sentence of the other kinds of phone.
        final untrue = [
          for (final other in [
            en.sfxLeftTextPin,
            en.sfxLeftText,
            en.sfxLeftTextQuiet,
            en.sfxLeftTextUsers,
            en.sfxLeftTextUsersQuiet,
            en.sfxLeftResetHint,
            en.sfxLeftResetHintPin,
            en.sfxResetAction,
            en.sfxResetActionPin,
            en.sfxLeftKeep,
            en.sfxLeftKeepPin,
          ])
            if (!{text, hint, action, keep}.contains(other)) other,
        ];
        void nothingUntrue() {
          for (final other in untrue) {
            expect(find.text(other), findsNothing, reason: other);
          }
        }

        final container = await pumpSync(
          tester,
          database,
          homeLike(),
          overrides: shell([who]),
        );
        expect(container.read(multiUserProvider), asks);

        // THE DIALOG.
        await until(
          tester,
          () => syncShown('left-shop-dialog'),
          what: 'the notice',
        );
        await animated(tester);
        final dialog = syncKey('left-shop-dialog');
        expect(
          tester.widget<Text>(syncKey('left-shop-dialog-text')).data,
          text,
        );
        expect(
          find.descendant(of: dialog, matching: find.text(hint)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: dialog, matching: find.text(en.sfxLeftNeedsPin)),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: syncKey('left-shop-dialog-reset'),
            matching: find.text(action),
          ),
          findsOneWidget,
        );
        nothingUntrue();
        await tap(tester, 'left-shop-later');

        // THE CARD ON THE HOME SCREEN.
        expect(tester.widget<Text>(syncKey('left-shop-text')).data, text);
        expect(
          find.descendant(
            of: syncKey('left-shop-reset'),
            matching: find.text(action),
          ),
          findsOneWidget,
        );
        nothingUntrue();

        // THE CARD ON DEVICES & SYNC.
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpSync(
          tester,
          database,
          const DevicesScreen(),
          overrides: shell([who]),
        );
        await until(
          tester,
          () => syncShown('left-shop-card'),
          what: 'the card',
        );
        expect(tester.widget<Text>(syncKey('left-shop-text')).data, text);
        expect(find.text(hint), findsOneWidget);
        expect(find.text(en.sfxLeftNeedsPin), findsOneWidget);
        expect(
          find.descendant(
            of: syncKey('left-shop-hide'),
            matching: find.text(keep),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: syncKey('left-shop-reset'),
            matching: find.text(action),
          ),
          findsOneWidget,
        );
        nothingUntrue();
      });
    }

    syncTest('a phone that never left a shop says nothing — with a PIN and '
        'users of its own', (tester) async {
      await onDb(tester, () => shop(users: true));
      await pumpSync(tester, database, homeLike(), overrides: shell());
      await settle(tester, 30);
      expect(syncShown('left-shop-dialog'), isFalse);
      expect(syncShown('left-shop-card'), isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      await pumpSync(tester, database, const DevicesScreen(),
          overrides: shell());
      await settle(tester, 30);
      expect(syncKey('sync-alone'), findsOneWidget);
      expect(syncShown('left-shop-card'), isFalse);
    });

    /// On the card: "Reset users and PIN", "Back up and reset" — up to the
    /// PIN prompt. [users] false: a phone that holds no users of the shop,
    /// where all of it is worded "Remove the shop's PIN".
    Future<void> toThePin(WidgetTester tester, {bool users = true}) async {
      await tap(tester, 'left-shop-reset');
      await until(
        tester,
        () => syncShown('left-shop-reset-dialog'),
        what: 'the question',
      );
      final question = syncKey('left-shop-reset-dialog');
      for (final text in users
          ? [
              en.sfxResetConfirmTitle,
              en.sfxResetConfirmText,
              en.sfxResetBackUpAndReset,
            ]
          : [
              en.sfxResetConfirmTitlePin,
              en.sfxResetConfirmTextPin,
              en.sfxResetBackUpAndRemove,
            ]) {
        expect(
          find.descendant(of: question, matching: find.text(text)),
          findsOneWidget,
          reason: text,
        );
      }
      await tap(tester, 'sync-confirm-yes');
      await until(tester, () => syncShown('pin-entry-dialog'), what: 'the PIN');
      await animated(tester);
      expect(
        find.text(users ? en.sfxResetPinReason : en.sfxResetPinReasonPin),
        findsOneWidget,
      );
    }

    /// The PIN, then the backup's password — up to what the backup led to.
    Future<void> pinAndBackUp(WidgetTester tester) async {
      await tester.enterText(syncKey('pin-entry-field'), ownerPin);
      await tester.tap(syncKey('pin-entry-ok'));
      await until(
        tester,
        () => syncShown('backup-password-dialog'),
        what: 'the backup\'s password',
      );
      await animated(tester);
      await tester.enterText(syncKey('backup-password-1'), backupPassword);
      await tester.enterText(syncKey('backup-password-2'), backupPassword);
      await tester.tap(syncKey('backup-password-ok'));
      await until(
        tester,
        () =>
            syncShown('sync-join-backup-dialog') ||
            syncShown('left-shop-backup-failed'),
        what: 'the backup',
      );
      await animated(tester);
    }

    syncTest('a wrong PIN: refused and counted like any wrong PIN, no backup '
        'is made, nothing is reset — and it says what can be done instead',
        (tester) async {
      final ids = await leftPhone(tester, users: true, shown: true);
      await pumpSync(
        tester,
        database,
        homeLike(),
        bridge: bridge,
        overrides: shell(),
      );
      await until(tester, () => syncShown('left-shop-card'), what: 'the card');
      await toThePin(tester);

      await tester.enterText(syncKey('pin-entry-field'), '0000');
      await tester.tap(syncKey('pin-entry-ok'));
      await until(
        tester,
        () => find
            .text(en.pinWrong(PinRepository.freeAttempts - 1))
            .evaluate()
            .isNotEmpty,
        what: 'the refusal',
      );
      // A cashier's own PIN is not the shop's either.
      await tester.enterText(syncKey('pin-entry-field'), '1111');
      await tester.tap(syncKey('pin-entry-ok'));
      await until(
        tester,
        () => find
            .text(en.pinWrong(PinRepository.freeAttempts - 2))
            .evaluate()
            .isNotEmpty,
        what: 'the second refusal',
      );
      expect(
        await onDb(
          tester,
          () => settings().getInt(SettingsKeys.pinFailedAttempts),
        ),
        2,
      );
      expect(syncShown('backup-password-dialog'), isFalse);

      // Whoever holds the phone gives up: nothing happens, and it is said
      // who can do it and how the phone is emptied.
      await tester.tap(
        find.descendant(
          of: syncKey('pin-entry-dialog'),
          matching: find.text(en.cancel),
        ),
      );
      await until(
        tester,
        () => syncShown('left-shop-no-pin'),
        what: '"nothing was reset"',
      );
      await animated(tester);
      expect(find.text(en.sfxResetNothingTitle), findsOneWidget);
      expect(
        find.descendant(
          of: syncKey('left-shop-no-pin'),
          matching: find.text(en.sfxLeftNeedsPin),
        ),
        findsOneWidget,
      );
      await tap(tester, 'sync-message-ok');

      expect(bridge.saved, isEmpty);
      expect(await onDb(tester, () => pins().isSet()), isTrue);
      expect(
        await onDb(tester, () => UserRepository(db()).users()),
        hasLength(ids.length),
      );
      expect(await onDb(tester, () => audit('USERS_PIN_RESET')), isEmpty);
      expect(syncKey('left-shop-card'), findsOneWidget);
    });

    syncTest('the right PIN — the SHOP\'s, also while a cashier is signed '
        'in: a full backup is made FIRST and named; then "Reset now" leaves '
        'one user and no PIN, and nobody is asked anything', (tester) async {
      final ids = await leftPhone(tester, users: true, shown: true);
      // A shop with users, and the cashier Sami is selling.
      final session = await onDb(
        tester,
        () => UserSession.load(db(), keepUserId: ids[1]),
      );
      expect(session.multiUser, isTrue);
      expect(session.currentId, ids[1]);
      final container = await pumpSync(
        tester,
        database,
        homeLike(),
        bridge: bridge,
        overrides: shell([
          userSessionProvider.overrideWith(() => UserSessionNotifier(session)),
        ]),
      );
      await until(tester, () => syncShown('left-shop-card'), what: 'the card');

      // UP TO THE SAVED BACKUP.
      await toThePin(tester);
      await pinAndBackUp(tester);
      expect(syncKey('sync-join-backup-dialog'), findsOneWidget);
      // The backup exists, where backups go, before anything is reset.
      expect(bridge.saved, hasLength(1));
      final saved = bridge.saved.single;
      expect(saved.fileName, endsWith('.souqi'));
      expect(File(saved.path).existsSync(), isTrue);
      expect(
        tester.widget<Text>(syncKey('sync-join-backup-name')).data,
        saved.fileName,
      );
      expect(find.text(en.sfxResetBackupSavedText), findsOneWidget);
      expect(
        find.descendant(
          of: syncKey('sync-join-backup-continue'),
          matching: find.text(en.sfxResetNow),
        ),
        findsOneWidget,
      );
      expect(await onDb(tester, () => pins().isSet()), isTrue);
      expect(
        await onDb(tester, () => UserRepository(db()).users()),
        hasLength(3),
      );
      expect(await onDb(tester, () => audit('USERS_PIN_RESET')), isEmpty);

      // …AND THEN THE RESET.
      final file = saved.fileName;
      await tap(tester, 'sync-join-backup-continue');
      await until(
        tester,
        () => !syncShown('left-shop-card'),
        what: 'the reset',
      );
      expect(find.text(en.sfxResetDone), findsOneWidget);

      // ONE USER AND NO PIN.
      final users = await onDb(tester, () => UserRepository(db()).users());
      expect(users, hasLength(1));
      expect(users.single.id, ids[0]);
      expect(users.single.isPrimary, isTrue);
      expect(
        await onDb(
          tester,
          () => UserRepository(db()).users(includeRemoved: true),
        ),
        hasLength(3),
      );
      expect(await onDb(tester, () => pins().isSet()), isFalse);
      expect(await onDb(tester, () => pins().hasRecoveryCode()), isFalse);
      expect(await onDb(tester, noticeState), '');
      expect(await onDb(tester, () => audit('USERS_PIN_RESET')), [
        {
          'users_removed': 2,
          'names': 'Huda, Sami',
          'pin_cleared': 1,
          'file': file,
        },
      ]);

      // NOBODY IS ASKED ANYTHING: the session the screens see was read
      // again — a shop without users, not behind any PIN.
      final now = container.read(userSessionProvider);
      expect(now.multiUser, isFalse);
      expect(now.locked, isFalse);
      expect(now.currentId, ids[0]);
      expect(syncShown('pin-entry-dialog'), isFalse);
      expect(restarts, isEmpty, reason: 'no start-over is needed for it');
    });

    /// A phone that holds only the shop's PIN, on its card.
    Future<void> pinOnlyPhone(WidgetTester tester) async {
      await leftPhone(tester, shown: true);
      await pumpSync(
        tester,
        database,
        homeLike(),
        bridge: bridge,
        overrides: shell(),
      );
      await until(tester, () => syncShown('left-shop-card'), what: 'the card');
      expect(
        find.descendant(
          of: syncKey('left-shop-reset'),
          matching: find.text(en.sfxResetActionPin),
        ),
        findsOneWidget,
      );
    }

    syncTest('A PHONE THAT HOLDS ONLY THE SHOP\'S PIN: the reset is "Remove '
        'the shop\'s PIN" from the question to the saved backup — and '
        '"Cancel" under the backup changes nothing', (tester) async {
      await pinOnlyPhone(tester);
      await toThePin(tester, users: false);
      await pinAndBackUp(tester);
      expect(syncKey('sync-join-backup-dialog'), findsOneWidget);
      expect(bridge.saved, hasLength(1));
      expect(find.text(en.sfxResetBackupSavedTextPin), findsOneWidget);
      expect(
        find.descendant(
          of: syncKey('sync-join-backup-continue'),
          matching: find.text(en.sfxResetNowPin),
        ),
        findsOneWidget,
      );
      // Not a word of the reset of a shop with users.
      for (final text in [
        en.sfxResetBackupSavedText,
        en.sfxResetNow,
        en.sfxResetAction,
      ]) {
        expect(find.text(text), findsNothing, reason: text);
      }

      await tap(tester, 'sync-join-backup-cancel');
      expect(await onDb(tester, () => pins().isSet()), isTrue);
      expect(await onDb(tester, () => audit('USERS_PIN_RESET')), isEmpty);
      expect(
        await onDb(tester, noticeState),
        SettingsKeys.leftShopShown,
      );
      expect(syncKey('left-shop-card'), findsOneWidget);
    });

    syncTest('…and "Remove now" removes the PIN with its recovery code: the '
        'phone says so without a word about users, and the audit line counts '
        'no user', (tester) async {
      await pinOnlyPhone(tester);
      await toThePin(tester, users: false);
      await pinAndBackUp(tester);
      expect(syncKey('sync-join-backup-dialog'), findsOneWidget);
      final file = bridge.saved.single.fileName;
      await tap(tester, 'sync-join-backup-continue');
      await until(
        tester,
        () => !syncShown('left-shop-card'),
        what: 'the reset',
      );
      expect(find.text(en.sfxResetDonePin), findsOneWidget);
      expect(find.text(en.sfxResetDone), findsNothing);

      expect(await onDb(tester, () => pins().isSet()), isFalse);
      expect(await onDb(tester, () => pins().hasRecoveryCode()), isFalse);
      expect(await onDb(tester, noticeState), '');
      expect(await onDb(tester, () => audit('USERS_PIN_RESET')), [
        {'users_removed': 0, 'pin_cleared': 1, 'file': file},
      ]);
      expect(syncShown('pin-entry-dialog'), isFalse);
      expect(restarts, isEmpty);
    });

    syncTest('the backup cannot be written: the reset stops there, says so, '
        'and nothing was changed', (tester) async {
      bridge = _NoStorageBridge();
      final ids = await leftPhone(tester, users: true, shown: true);
      await pumpSync(
        tester,
        database,
        homeLike(),
        bridge: bridge,
        overrides: shell(),
      );
      await until(tester, () => syncShown('left-shop-card'), what: 'the card');
      await toThePin(tester);
      await pinAndBackUp(tester);

      expect(syncKey('left-shop-backup-failed'), findsOneWidget);
      expect(syncShown('sync-join-backup-dialog'), isFalse);
      expect(find.text(en.sfxResetNothingTitle), findsOneWidget);
      expect(find.textContaining(en.backupStorageDenied), findsOneWidget);
      expect(find.textContaining(en.sfxResetBackupFailed), findsOneWidget);
      await tap(tester, 'sync-message-ok');

      expect(await onDb(tester, () => pins().isSet()), isTrue);
      expect(
        await onDb(tester, () => UserRepository(db()).users()),
        hasLength(ids.length),
      );
      expect(await onDb(tester, () => audit('USERS_PIN_RESET')), isEmpty);
      expect(
        await onDb(tester, noticeState),
        SettingsKeys.leftShopShown,
      );
      expect(syncKey('left-shop-card'), findsOneWidget);
    });

    syncTest('the dialog\'s own button starts the same reset, in the same '
        'words', (tester) async {
      await leftPhone(tester);
      await pumpSync(tester, database, homeLike(), overrides: shell());
      await until(
        tester,
        () => syncShown('left-shop-dialog'),
        what: 'the notice',
      );
      await animated(tester);
      await tap(tester, 'left-shop-dialog-reset');
      await until(
        tester,
        () => syncShown('left-shop-reset-dialog'),
        what: 'the question',
      );
      expect(find.text(en.sfxResetConfirmTitlePin), findsOneWidget);
      expect(find.text(en.sfxResetConfirmTitle), findsNothing);
      await tap(tester, 'sync-confirm-cancel');
      expect(syncKey('left-shop-card'), findsOneWidget);
      expect(await onDb(tester, () => pins().isSet()), isTrue);
    });
  });

  // ---- The smallest phone, the largest font ----------------------------

  for (final locale in const ['ar', 'en', 'tr']) {
    final l10n = syncTexts(locale);

    Finder vertical() => find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        );

    /// On screen (scrolled to), inside the phone's width, and can be pressed.
    Future<void> reachable(WidgetTester tester, List<String> keys) async {
      for (final key in keys) {
        final button = syncKey(key);
        if (button.evaluate().isEmpty && vertical().evaluate().isNotEmpty) {
          // A lazy list has not built it: looked for from the top.
          tester.state<ScrollableState>(vertical().first).position.jumpTo(0);
          await settle(tester, 4);
          await tester.scrollUntilVisible(
            button,
            120,
            scrollable: vertical().first,
          );
        }
        expect(button, findsOneWidget, reason: key);
        await tester.ensureVisible(button);
        await settle(tester, 2);
        expect(button.hitTestable(), findsOneWidget, reason: key);
        final rect = tester.getRect(button);
        expect(rect.left, greaterThanOrEqualTo(0), reason: key);
        expect(rect.right, lessThanOrEqualTo(phone.width), reason: key);
      }
      expect(tester.takeException(), isNull);
    }

    group('360×640 at font 1.3 ($locale)', () {
      syncTest('the removed notice with its button', (tester) async {
        await removedCounter(tester, phase: RemovedPhase.handedIn);
        await pumpSync(
          tester,
          database,
          homeLike(),
          locale: locale,
          size: phone,
          textScale: 1.3,
          realTheme: true,
          overrides: shell(),
        );
        await until(
          tester,
          () => syncShown('removed-device-leave'),
          what: 'the button',
        );
        expect(tester.takeException(), isNull);
        expect(
          find.descendant(
            of: syncKey('removed-device-leave'),
            matching: find.text(l10n.syncLeaveShop),
          ),
          findsOneWidget,
        );
        await reachable(tester, ['removed-device-leave']);
      });

      for (final (name, users, licensed) in const [
        ('only the PIN', false, true),
        ('users and the PIN, asking who is selling', true, true),
        ('users and the PIN, not asking', true, false),
      ]) {
        syncTest('the card of a phone that left ($name), on the home screen '
            'and on Devices & sync', (tester) async {
          final ids = await leftPhone(tester, users: users, shown: true);
          if (!licensed) FeatureGate.applyWithout(const [Feature.users]);
          final who = await sessionNow(
            tester,
            signedIn: users ? ids[0] : null,
          );
          final text = !users
              ? l10n.sfxLeftTextPin
              : licensed
                  ? l10n.sfxLeftText
                  : l10n.sfxLeftTextQuiet;
          await pumpSync(
            tester,
            database,
            homeLike(),
            locale: locale,
            size: phone,
            textScale: 1.3,
            realTheme: true,
            overrides: shell([who]),
          );
          await until(
            tester,
            () => syncShown('left-shop-card'),
            what: 'the card',
          );
          expect(tester.takeException(), isNull);
          expect(find.text(l10n.sfxLeftTitle), findsOneWidget);
          expect(tester.widget<Text>(syncKey('left-shop-text')).data, text);
          await reachable(tester, ['left-shop-hide', 'left-shop-reset']);

          await tester.pumpWidget(const SizedBox.shrink());
          await pumpSync(
            tester,
            database,
            const DevicesScreen(),
            locale: locale,
            size: phone,
            textScale: 1.3,
            realTheme: true,
            overrides: shell([who]),
          );
          await until(
            tester,
            () => syncShown('left-shop-card'),
            what: 'the card',
          );
          expect(tester.takeException(), isNull);
          expect(tester.widget<Text>(syncKey('left-shop-text')).data, text);
          expect(find.text(l10n.sfxLeftNeedsPin), findsOneWidget);
          await reachable(tester, [
            'left-shop-hide',
            'left-shop-reset',
            'sync-make-hub',
            'sync-join',
          ]);
        });
      }
    });
  }
}

/// A phone that does not let the backup into its Downloads.
class _NoStorageBridge extends FakeNativeBridge {
  @override
  Future<String> saveToDownloads({
    required String filePath,
    required String fileName,
    required String mimeType,
    String? subfolder,
  }) async =>
      throw const OutputException(OutputFailure.storagePermissionDenied);
}
