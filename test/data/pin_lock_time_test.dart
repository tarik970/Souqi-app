import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/security/lock_clock.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/lock_clock_kit.dart';
import 'db_test_utils.dart';

/// A PIN LOCK-OUT COUNTS TIME THAT REALLY PASSED, NOT THE DATE THE PHONE
/// SHOWS (app 1.4.5) — the same cases for each of the three locks the app
/// has: the shop PIN, its recovery code, and a user's own PIN.
///
/// Two clocks are in a test's hands, and they are moved SEPARATELY on
/// purpose: `now` is the wall clock (what the phone's date settings
/// change), `clock` is what the phone itself counts (lock_clock_kit.dart).
/// Until 1.4.4 `now = now.add(…)` alone ended a lock; here it must end
/// nothing and lengthen nothing.
enum _Lock {
  shopPin('the shop PIN'),
  recoveryCode('the recovery code'),
  userPin('a user\'s own PIN');

  const _Lock(this.label);
  final String label;
}

void main() {
  sqfliteFfiInit();

  late AppDatabase appDb;
  late Database db;
  late DateTime now;
  late FakeLockClock clock;
  late PinRepository pins;
  late UserRepository users;
  late String code;
  late int sami;

  /// The app is opened: new repositories on the same database.
  void open() {
    pins = PinRepository(
      SettingsRepository(db),
      clock: () => now,
      lockClock: clock,
    );
    users = UserRepository(db, clock: () => now, lockClock: clock);
  }

  setUp(() async {
    appDb = await openTestDb();
    db = appDb.db;
    now = DateTime(2026, 12, 13, 10);
    clock = FakeLockClock();
    open();
    code = await pins.set('2580');
    await users.createPrimaryOwner(name: 'Tarek');
    final cashier = (await users.roles())
        .firstWhere((role) => role.presetKey == RolePreset.cashier);
    sami = (await users.createUser(
      name: 'Sami',
      roleId: cashier.id!,
      pin: '5678',
    ))
        .id!;
  });

  tearDown(() async => appDb.close());

  String wrongCode() =>
      code.substring(0, 11) + (code.endsWith('0') ? '1' : '0');

  Future<PinCheck> attempt(_Lock lock, {required bool right}) =>
      switch (lock) {
        _Lock.shopPin => pins.verify(right ? '2580' : '0000'),
        _Lock.recoveryCode => pins.checkRecovery(right ? code : wrongCode()),
        _Lock.userPin => users.verifyPin(sami, right ? '5678' : '0000'),
      };

  Future<Duration?> left(_Lock lock) => switch (lock) {
        _Lock.shopPin => pins.lockRemaining(),
        _Lock.recoveryCode => pins.recoveryLockRemaining(),
        _Lock.userPin => users.lockRemaining(sami),
      };

  Future<DateTime?> until(_Lock lock) => switch (lock) {
        _Lock.shopPin => pins.lockedUntil(),
        _Lock.recoveryCode => pins.recoveryLockedUntil(),
        _Lock.userPin => users.lockedUntil(sami),
      };

  /// Five wrong attempts: the first lock, of [PinRepository.firstLock].
  Future<PinLocked> lockOut(_Lock lock) async {
    PinCheck? last;
    for (var i = 0; i < PinRepository.freeAttempts; i++) {
      last = await attempt(lock, right: false);
    }
    expect(last, isA<PinLocked>());
    return last! as PinLocked;
  }

  Future<void> expectLocked(_Lock lock, Duration remaining) async {
    final check = await attempt(lock, right: true);
    expect(check, isA<PinLocked>(), reason: 'still locked');
    expect((check as PinLocked).remaining, remaining);
    expect(check.until, now.add(remaining));
  }

  Future<String?> setting(String key) =>
      SettingsRepository(db).getStringOrNull(key);

  /// The timer as it is stored, or null when there is none.
  Future<LockTimer?> storedTimer(_Lock lock) async {
    switch (lock) {
      case _Lock.shopPin:
        return LockTimer.decode(await setting(SettingsKeys.pinLockTimer));
      case _Lock.recoveryCode:
        return LockTimer.decode(
          await setting(SettingsKeys.pinRecoveryLockTimer),
        );
      case _Lock.userPin:
        final text = await setting(SettingsKeys.pinUserLockTimers) ?? '';
        if (text.isEmpty) return null;
        return LockTimer.fromJson((jsonDecode(text) as Map)['$sami']);
    }
  }

  /// The moment on the wall clock stored beside it (0 = none).
  Future<int> storedMoment(_Lock lock) async {
    switch (lock) {
      case _Lock.shopPin:
        return int.parse(await setting(SettingsKeys.pinLockedUntil) ?? '0');
      case _Lock.recoveryCode:
        return int.parse(
          await setting(SettingsKeys.pinRecoveryLockedUntil) ?? '0',
        );
      case _Lock.userPin:
        final rows = await db.query(
          'user_pin_guards',
          where: 'user_id = ?',
          whereArgs: [sami],
        );
        return rows.isEmpty ? 0 : rows.first['locked_until']! as int;
    }
  }

  /// A lock exactly as 1.4.4 stored it: the count of wrong attempts and a
  /// moment on the wall clock, nothing else.
  Future<void> storeAsBefore145(
    _Lock lock, {
    required int attempts,
    required DateTime lockedUntil,
  }) async {
    final moment = lockedUntil.millisecondsSinceEpoch;
    switch (lock) {
      case _Lock.shopPin:
        await SettingsRepository(db).setMany({
          SettingsKeys.pinFailedAttempts: '$attempts',
          SettingsKeys.pinLockedUntil: '$moment',
        });
      case _Lock.recoveryCode:
        await SettingsRepository(db).setMany({
          SettingsKeys.pinRecoveryFailedAttempts: '$attempts',
          SettingsKeys.pinRecoveryLockedUntil: '$moment',
        });
      case _Lock.userPin:
        await db.insert('user_pin_guards', {
          'user_id': sami,
          'failed_attempts': attempts,
          'locked_until': moment,
        });
    }
  }

  const s30 = Duration(seconds: 30);

  for (final lock in _Lock.values) {
    group('${lock.label}:', () {
      test('the lock is the time that has to pass, and says so', () async {
        final locked = await lockOut(lock);
        expect(locked.remaining, s30);
        expect(locked.left, s30);
        expect(locked.until, now.add(s30));
        expect(await left(lock), s30);
        expect(await until(lock), now.add(s30));

        // Stored: what is left, against the phone's own clock — and the
        // moment that stands for on the wall clock, for what reads that.
        final timer = await storedTimer(lock);
        expect(timer!.leftMs, 30000);
        expect(timer.bootMs, const Duration(hours: 50).inMilliseconds);
        expect(await storedMoment(lock), now.add(s30).millisecondsSinceEpoch);
      });

      test('the phone\'s clock set FORWARD does not end it', () async {
        await lockOut(lock);
        // The date is moved two days on. No time has passed.
        now = now.add(const Duration(days: 2));
        await expectLocked(lock, s30);
        expect(await left(lock), s30);

        // Ten real seconds, and the date moved on again.
        clock.pass(const Duration(seconds: 10));
        now = now.add(const Duration(days: 300));
        await expectLocked(lock, const Duration(seconds: 20));

        // It ends when its time has really passed — to the second.
        clock.pass(const Duration(seconds: 19));
        await expectLocked(lock, const Duration(seconds: 1));
        clock.pass(const Duration(seconds: 1));
        expect(await attempt(lock, right: true), isA<PinCorrect>());
        expect(await left(lock), isNull);
      });

      test('the phone\'s clock set BACK does not lengthen it', () async {
        await lockOut(lock);
        clock.pass(const Duration(seconds: 10));
        // Three days back: by the wall clock the lock would now last three
        // days and twenty seconds.
        now = now.subtract(const Duration(days: 3));
        await expectLocked(lock, const Duration(seconds: 20));
        expect(await until(lock), now.add(const Duration(seconds: 20)));

        clock.pass(const Duration(seconds: 20));
        expect(await attempt(lock, right: true), isA<PinCorrect>());
      });

      test('closing and opening the app keeps it, and the time the app was '
          'closed counts', () async {
        await lockOut(lock);
        clock.pass(const Duration(seconds: 5));
        clock.reopenApp(away: const Duration(seconds: 10));
        open();
        await expectLocked(lock, const Duration(seconds: 15));

        // Closed again, with the date changed meanwhile: still its time.
        clock.reopenApp(away: const Duration(seconds: 14));
        now = now.add(const Duration(days: 1));
        open();
        await expectLocked(lock, const Duration(seconds: 1));

        clock.reopenApp(away: const Duration(seconds: 1));
        open();
        expect(await attempt(lock, right: true), isA<PinCorrect>());
      });

      test('the phone asleep with the app open: that time counts', () async {
        await lockOut(lock);
        clock.sleep(const Duration(seconds: 12));
        await expectLocked(lock, const Duration(seconds: 18));
      });

      test('a restart of the phone counts only the time since it started',
          () async {
        await lockOut(lock);
        // Ten seconds pass, the phone is switched off for a while and on
        // again, and the app is opened eight seconds after the start. Only
        // those eight are known to have passed.
        clock.pass(const Duration(seconds: 10));
        clock.restartPhone(up: const Duration(seconds: 8));
        now = now.add(const Duration(hours: 5));
        open();
        await expectLocked(lock, const Duration(seconds: 22));

        // Restarted once more: three seconds on.
        clock.restartPhone(up: const Duration(seconds: 3));
        open();
        await expectLocked(lock, const Duration(seconds: 19));

        // And from there it runs like any other.
        clock.pass(const Duration(seconds: 18));
        await expectLocked(lock, const Duration(seconds: 1));
        clock.pass(const Duration(seconds: 1));
        expect(await attempt(lock, right: true), isA<PinCorrect>());
      });

      test('a restart of the phone never restarts the lock from its full '
          'length either', () async {
        await lockOut(lock);
        clock.pass(const Duration(seconds: 25));
        await expectLocked(lock, const Duration(seconds: 5));
        clock.restartPhone(up: const Duration(seconds: 2));
        open();
        await expectLocked(lock, const Duration(seconds: 3));
      });

      test('a phone that does not say how long it has been on: only the '
          'time the app was running, and a new run of the app counts '
          'nothing', () async {
        clock = FakeLockClock.withoutBootClock();
        open();
        await lockOut(lock);
        clock.pass(const Duration(seconds: 10));
        now = now.add(const Duration(days: 2));
        await expectLocked(lock, const Duration(seconds: 20));

        // An hour away is an hour nobody counted: the lock is longer than
        // its time, never shorter.
        clock.reopenApp(away: const Duration(hours: 1));
        open();
        await expectLocked(lock, const Duration(seconds: 20));

        clock.pass(const Duration(seconds: 19));
        await expectLocked(lock, const Duration(seconds: 1));
        clock.pass(const Duration(seconds: 1));
        expect(await attempt(lock, right: true), isA<PinCorrect>());
      });

      test('the next lock is twice as long, counted the same way', () async {
        await lockOut(lock);
        clock.pass(const Duration(seconds: 30));
        final again = await attempt(lock, right: false);
        expect((again as PinLocked).remaining, const Duration(seconds: 60));
        now = now.add(const Duration(hours: 1));
        await expectLocked(lock, const Duration(seconds: 60));
        clock.pass(const Duration(seconds: 60));
        expect(await attempt(lock, right: true), isA<PinCorrect>());
      });

      test('once it is over nothing of it stays stored', () async {
        await lockOut(lock);
        clock.pass(s30);
        expect(await left(lock), isNull);
        expect(await storedTimer(lock), isNull);
        expect(await storedMoment(lock), 0);
        // The count of wrong attempts stays until a right one.
        final again = await attempt(lock, right: false);
        expect((again as PinLocked).remaining, const Duration(seconds: 60));
      });

      group('a lock stored by 1.4.4, as a moment on the wall clock:', () {
        test('judged by the wall clock once, and by time from then on',
            () async {
          await storeAsBefore145(
            lock,
            attempts: PinRepository.freeAttempts,
            lockedUntil: now.add(const Duration(seconds: 18)),
          );
          await expectLocked(lock, const Duration(seconds: 18));
          expect((await storedTimer(lock))!.leftMs, 18000);

          // From here the date changes nothing.
          now = now.add(const Duration(days: 1));
          await expectLocked(lock, const Duration(seconds: 18));
          clock.pass(const Duration(seconds: 18));
          expect(await attempt(lock, right: true), isA<PinCorrect>());
        });

        test('never longer than the whole lock its wrong attempts stand '
            'for', () async {
          // The clock was set back three days before the update.
          await storeAsBefore145(
            lock,
            attempts: PinRepository.freeAttempts + 1,
            lockedUntil: now.add(const Duration(days: 3)),
          );
          await expectLocked(lock, const Duration(seconds: 60));
        });

        test('over by the wall clock is over', () async {
          await storeAsBefore145(
            lock,
            attempts: PinRepository.freeAttempts,
            lockedUntil: now.subtract(const Duration(seconds: 1)),
          );
          expect(await left(lock), isNull);
          expect(await storedTimer(lock), isNull);
          expect(await storedMoment(lock), 0);
          expect(await attempt(lock, right: true), isA<PinCorrect>());
        });
      });
    });
  }

  group('what is kept, and where:', () {
    const timerKeys = [
      SettingsKeys.pinLockTimer,
      SettingsKeys.pinRecoveryLockTimer,
      SettingsKeys.pinUserLockTimers,
    ];

    Future<List<Object?>> timerRows() async => [
          for (final row in await db.query(
            'settings',
            where: 'key IN (?, ?, ?)',
            whereArgs: timerKeys,
          ))
            row['key'],
        ];

    test('a shop that never locks itself out has no timer and never asks '
        'the phone\'s clocks', () async {
      for (final lock in _Lock.values) {
        await attempt(lock, right: false);
        await attempt(lock, right: false);
        expect(await attempt(lock, right: true), isA<PinCorrect>());
        expect(await left(lock), isNull);
      }
      await pins.set('2580');
      await users.setPin(sami, '5678');
      await pins.clear();
      expect(await timerRows(), isEmpty);
      expect(clock.reads, 0);
    });

    test('the three timers belong to this device: they are never sent to '
        'another, and a user\'s is not carried into a shop that is joined',
        () {
      expect(SettingsKeys.deviceKeys, containsAll(timerKeys));
      expect(
        SettingsKeys.notCarriedIntoAShop,
        contains(SettingsKeys.pinUserLockTimers),
      );
      for (final key in timerKeys) {
        expect(SettingsKeys.defaults[key], '');
      }
    });

    test('the three locks run apart', () async {
      await lockOut(_Lock.shopPin);
      clock.pass(const Duration(seconds: 10));
      await lockOut(_Lock.recoveryCode);
      clock.pass(const Duration(seconds: 10));
      await lockOut(_Lock.userPin);
      clock.pass(const Duration(seconds: 5));

      expect(await left(_Lock.shopPin), const Duration(seconds: 5));
      expect(await left(_Lock.recoveryCode), const Duration(seconds: 15));
      expect(await left(_Lock.userPin), const Duration(seconds: 25));

      clock.pass(const Duration(seconds: 5));
      expect(await attempt(_Lock.shopPin, right: true), isA<PinCorrect>());
      expect(await left(_Lock.recoveryCode), const Duration(seconds: 10));
      expect(await left(_Lock.userPin), const Duration(seconds: 20));
    });

    test('a new PIN ends the PIN\'s lock and the recovery code\'s',
        () async {
      await lockOut(_Lock.recoveryCode);
      await lockOut(_Lock.shopPin);
      await pins.set('1357');
      expect(await left(_Lock.shopPin), isNull);
      expect(await left(_Lock.recoveryCode), isNull);
      expect(await storedTimer(_Lock.shopPin), isNull);
      expect(await storedTimer(_Lock.recoveryCode), isNull);
      expect(await pins.verify('1357'), isA<PinCorrect>());
    });

    test('the Owner\'s lock is the shop PIN\'s', () async {
      final owner = (await users.users()).firstWhere((u) => u.isPrimary);
      for (var i = 0; i < PinRepository.freeAttempts; i++) {
        await users.verifyPin(owner.id!, '0000');
      }
      now = now.add(const Duration(days: 1));
      clock.pass(const Duration(seconds: 12));
      expect(await users.lockRemaining(owner.id!), const Duration(seconds: 18));
      expect(await pins.lockRemaining(), const Duration(seconds: 18));
      final check = await users.verifyPin(owner.id!, '2580');
      expect((check as PinLocked).remaining, const Duration(seconds: 18));
    });
  });

  group('users, each with a timer of their own:', () {
    late int lina;

    setUp(() async {
      final cashier = (await users.roles())
          .firstWhere((role) => role.presetKey == RolePreset.cashier);
      lina = (await users.createUser(
        name: 'Lina',
        roleId: cashier.id!,
        pin: '1357',
      ))
          .id!;
    });

    Future<void> lockOutUser(int id) async {
      for (var i = 0; i < PinRepository.freeAttempts; i++) {
        await users.verifyPin(id, '0000');
      }
    }

    Future<Map<String, Object?>> timers() async {
      final text = await setting(SettingsKeys.pinUserLockTimers) ?? '';
      return text.isEmpty
          ? {}
          : (jsonDecode(text) as Map).cast<String, Object?>();
    }

    test('two users locked at different moments wait their own time',
        () async {
      await lockOutUser(sami);
      clock.pass(const Duration(seconds: 20));
      await lockOutUser(lina);
      now = now.add(const Duration(days: 9));
      expect(await users.lockRemaining(sami), const Duration(seconds: 10));
      expect(await users.lockRemaining(lina), s30);
      expect((await timers()).keys, unorderedEquals(['$sami', '$lina']));

      clock.pass(const Duration(seconds: 10));
      expect(await users.verifyPin(sami, '5678'), isA<PinCorrect>());
      expect(await users.lockRemaining(lina), const Duration(seconds: 20));
      // Sami's is gone, Lina's is not touched by that.
      expect((await timers()).keys, ['$lina']);
    });

    test('a new PIN from someone who manages users ends the lock and takes '
        'the timer away', () async {
      await lockOutUser(sami);
      await lockOutUser(lina);
      await users.setPin(sami, '2468');
      expect(await users.lockRemaining(sami), isNull);
      expect((await timers()).keys, ['$lina']);
      expect(await users.verifyPin(sami, '2468'), isA<PinCorrect>());
    });

    test('removing a user takes their timer away', () async {
      await lockOutUser(sami);
      await users.remove(sami);
      expect(await timers(), isEmpty);
      expect(await setting(SettingsKeys.pinUserLockTimers), '');
    });

    test('a timer without its row of wrong attempts locks nobody', () async {
      // What joining a shop leaves behind when it replaces the users: the
      // rows are gone, and a number may now belong to somebody else.
      await lockOutUser(sami);
      await db.delete('user_pin_guards');
      expect(await users.lockRemaining(sami), isNull);
      expect(await users.verifyPin(sami, '5678'), isA<PinCorrect>());
      expect(await timers(), isEmpty);
    });

    test('a timer that cannot be read falls back to the moment beside it, '
        'never to "not locked"', () async {
      await lockOutUser(sami);
      await SettingsRepository(db)
          .setString(SettingsKeys.pinUserLockTimers, '{"$sami":{"le');
      expect(await users.lockRemaining(sami), s30);
      // And it is a timer again.
      expect((await timers()).keys, ['$sami']);
      now = now.add(const Duration(days: 1));
      expect(await users.lockRemaining(sami), s30);
    });
  });

  group('the shop PIN\'s timer that cannot be read', () {
    test('falls back to the moment beside it, never to "not locked"',
        () async {
      await lockOut(_Lock.shopPin);
      await SettingsRepository(db)
          .setString(SettingsKeys.pinLockTimer, '{"left":30');
      expect(await pins.lockRemaining(), s30);
      now = now.add(const Duration(days: 1));
      expect(await pins.lockRemaining(), s30);
    });
  });
}
