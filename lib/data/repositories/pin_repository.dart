import 'dart:convert';

import '../../core/constants/settings_keys.dart';
import '../../core/platform/boot_clock.dart';
import '../../core/security/lock_clock.dart';
import '../../core/security/pin_hash.dart';
import '../../domain/models/voucher.dart';
import 'activity_log.dart';
import 'audit_repository.dart';
import 'settings_repository.dart';

/// The settings rows of one lock-out: the count of wrong attempts, the
/// wall-clock moment older versions went by, and the timer that decides.
typedef _Guard = ({String attempts, String lockedUntil, String timer});

/// The answer to one PIN (or recovery code) attempt.
sealed class PinCheck {
  const PinCheck();
}

class PinCorrect extends PinCheck {
  const PinCorrect();
}

class PinWrong extends PinCheck {
  const PinWrong(this.attemptsLeft);

  /// Attempts left before the lock; 0 means this one caused it.
  final int attemptsLeft;
}

/// Too many wrong attempts: nothing is checked until the lock has run out.
///
/// HOW LONG THAT IS, is [remaining] — time that really has to pass, counted
/// on clocks nobody can set (lib/core/security/lock_clock.dart). [until] is
/// only that length laid on the phone's wall clock at the moment of the
/// check: an estimate for anything that wants a moment, and wrong as soon
/// as the phone's date is changed. A screen shows [remaining].
class PinLocked extends PinCheck {
  const PinLocked(this.until, {this.left});

  final DateTime until;

  /// What was left of the lock when it was checked; null only when made
  /// the way code older than 1.4.5 made it, from a moment alone.
  final Duration? left;

  /// What is left of the lock — what a screen shows.
  Duration get remaining => left ?? until.difference(DateTime.now());
}

/// A PIN reset authorised by the developer.
///
/// For the shop that lost both its PIN and its recovery code: the developer
/// issues a "PIN reset" code, signed with the licensing PRIVATE key and bound
/// to this device; the app checks it with the licensing PUBLIC key. The
/// implementation is licensing's (`LicenseService.pinReset`: the signature,
/// the device, single use, 48 hours), reached through
/// `signedPinResetProvider`. Without a license service in scope there is
/// none, and the app offers the recovery code only.
///
/// The "Forgot PIN?" dialog hands any text that is not shaped like a
/// recovery code to [verify], and [PinRepository.resetWithSignedCode] sets
/// the new PIN.
abstract class SignedPinReset {
  /// Whether [code] is a valid, unused reset code for THIS device.
  Future<bool> verify(String code);

  /// Called once the new PIN is saved, so the code cannot be used again.
  Future<void> consume(String code);
}

/// The PIN that guards the sensitive actions, and the recovery code that
/// replaces a forgotten one: two salted hashes in the settings table, each
/// with a lock-out that survives closing the app.
///
/// A LOCK-OUT RUNS OUT ONLY BY TIME THAT REALLY PASSED (app 1.4.5): what is
/// stored is how much of it is left, noted against the phone's boot clock
/// (`LockTimer` in `pin_lock_timer` / `pin_recovery_lock_timer`), and every
/// look takes off what that clock says has passed since the look before —
/// see lib/core/security/lock_clock.dart for the rules (a restart of the
/// phone counts only the time since it started; without the boot clock
/// only the time this run of the app has been running). The wall clock is
/// never asked whether a lock is over: moved forward it ends nothing, moved
/// back it lengthens nothing.
class PinRepository {
  PinRepository(
    this._settings, {
    DateTime Function()? clock,
    LockClock? lockClock,
  })  : _now = clock ?? DateTime.now,
        _lockClock = lockClock ?? const PlatformLockClock();

  final SettingsRepository _settings;

  /// The wall clock — only to say WHEN a lock would end if nobody touched
  /// the phone's date ([PinLocked.until]), and to judge once a lock that
  /// was stored before 1.4.5.
  final DateTime Function() _now;

  /// The clocks a lock-out is counted by.
  final LockClock _lockClock;

  /// Wrong attempts allowed before the first lock.
  static const int freeAttempts = 5;

  /// The first lock; each further wrong attempt doubles it, up to [maxLock].
  static const Duration firstLock = Duration(seconds: 30);
  static const Duration maxLock = Duration(minutes: 15);

  /// The PIN's own attempt counter and lock.
  static const _Guard _pinGuard = (
    attempts: SettingsKeys.pinFailedAttempts,
    lockedUntil: SettingsKeys.pinLockedUntil,
    timer: SettingsKeys.pinLockTimer,
  );

  /// The recovery code's: the same rules, counted separately — a PIN that
  /// is locked out must not also lock the way back in, and guessing at one
  /// must not use up attempts at the other.
  static const _Guard _recoveryGuard = (
    attempts: SettingsKeys.pinRecoveryFailedAttempts,
    lockedUntil: SettingsKeys.pinRecoveryLockedUntil,
    timer: SettingsKeys.pinRecoveryLockTimer,
  );

  Future<bool> isSet() async =>
      (await _settings.getStringOrNull(SettingsKeys.pinHash) ?? '').isNotEmpty;

  /// Whether a recovery code exists for the current PIN. (A PIN chosen
  /// before recovery codes existed has none until it is changed.)
  Future<bool> hasRecoveryCode() async =>
      (await _settings.getStringOrNull(SettingsKeys.pinRecoveryHash) ?? '')
          .isNotEmpty;

  /// Sets or replaces the PIN and returns the NEW RECOVERY CODE that goes
  /// with it — the only time that code exists in the clear; only its hash is
  /// stored. Any earlier recovery code stops working, and every lock-out
  /// counter starts over.
  ///
  /// [pin] must already be valid (see [isValidPin]).
  Future<String> set(String pin) async {
    if (!isValidPin(pin)) {
      throw ArgumentError('a PIN is $pinMinLength to $pinMaxLength digits');
    }
    final salt = newPinSalt();
    final recovery = generateRecoveryCode();
    final recoverySalt = newPinSalt();
    await _settings.setMany({
      SettingsKeys.pinSalt: base64Encode(salt),
      SettingsKeys.pinHash: hashPin(pin, salt),
      SettingsKeys.pinFailedAttempts: '0',
      SettingsKeys.pinLockedUntil: '0',
      SettingsKeys.pinRecoverySalt: base64Encode(recoverySalt),
      SettingsKeys.pinRecoveryHash: hashRecoveryCode(recovery, recoverySalt),
      SettingsKeys.pinRecoveryFailedAttempts: '0',
      SettingsKeys.pinRecoveryLockedUntil: '0',
      ...await _noTimer(_pinGuard),
      ...await _noTimer(_recoveryGuard),
    });
    return recovery;
  }

  /// Removes the PIN and its recovery code.
  Future<void> clear() async {
    await _settings.setMany({
      SettingsKeys.pinSalt: '',
      SettingsKeys.pinHash: '',
      SettingsKeys.pinFailedAttempts: '0',
      SettingsKeys.pinLockedUntil: '0',
      SettingsKeys.pinRecoverySalt: '',
      SettingsKeys.pinRecoveryHash: '',
      SettingsKeys.pinRecoveryFailedAttempts: '0',
      SettingsKeys.pinRecoveryLockedUntil: '0',
      SettingsKeys.pinRecoveryOfferShown: '0',
      ...await _noTimer(_pinGuard),
      ...await _noTimer(_recoveryGuard),
    });
  }

  /// A PIN is set but nothing could replace it if it were forgotten: it was
  /// chosen before recovery codes existed. The settings show a banner for as
  /// long as this is true.
  Future<bool> lacksRecoveryCode() async =>
      await isSet() && !await hasRecoveryCode();

  /// Whether a PIN prompt should offer "create a recovery code now" — true
  /// exactly ONCE for a PIN without a code: asking marks the offer as made,
  /// so the prompts after it stay as short as they were.
  Future<bool> takeRecoveryOffer() async {
    if (!await lacksRecoveryCode()) return false;
    if (await _settings.getBool(SettingsKeys.pinRecoveryOfferShown)) {
      return false;
    }
    await _settings.setBool(SettingsKeys.pinRecoveryOfferShown, true);
    return true;
  }

  /// Makes a recovery code for the CURRENT PIN, which stays as it is, and
  /// returns it — for a PIN that has none, or to replace one that was lost.
  /// Any earlier recovery code stops working.
  ///
  /// The PIN is checked here (a wrong one counts as an attempt): a recovery
  /// code is a way in, so nobody gets one without the PIN. Returns null when
  /// the PIN is wrong or locked out.
  Future<String?> issueRecoveryCode(String pin) async {
    if (await verify(pin) is! PinCorrect) return null;
    final recovery = generateRecoveryCode();
    final salt = newPinSalt();
    await _settings.setMany({
      SettingsKeys.pinRecoverySalt: base64Encode(salt),
      SettingsKeys.pinRecoveryHash: hashRecoveryCode(recovery, salt),
      SettingsKeys.pinRecoveryFailedAttempts: '0',
      SettingsKeys.pinRecoveryLockedUntil: '0',
      ...await _noTimer(_recoveryGuard),
    });
    return recovery;
  }

  /// How much of the PIN's lock-out is left, or null while attempts are
  /// allowed.
  Future<Duration?> lockRemaining() => _lockRemaining(_pinGuard);

  /// The same for the recovery code.
  Future<Duration?> recoveryLockRemaining() => _lockRemaining(_recoveryGuard);

  /// When the PIN's lock would end by this phone's wall clock as it stands
  /// now ([lockRemaining] from now), or null while attempts are allowed. An
  /// estimate to show; the lock itself is not judged by it.
  Future<DateTime?> lockedUntil() => _lockedUntil(_pinGuard);

  /// The same for the recovery code.
  Future<DateTime?> recoveryLockedUntil() => _lockedUntil(_recoveryGuard);

  Future<DateTime?> _lockedUntil(_Guard guard) async {
    final left = await _lockRemaining(guard);
    return left == null ? null : _now().add(left);
  }

  /// ONE LOOK AT A LOCK: reads its timer, takes off the time that passed
  /// since the look before, and writes down what is left against the
  /// clocks of now — so the next look (after the app was closed, after the
  /// phone restarted) goes on from here. Null = not locked.
  ///
  /// The clocks are asked only when there is a lock to judge: a shop that
  /// types its PIN right never reaches the platform here.
  Future<Duration?> _lockRemaining(_Guard guard) async {
    final stored = await _settings.getStringOrNull(guard.timer);
    final LockTimer before;
    final LockTimer after;
    final timer = LockTimer.decode(stored);
    if (timer != null) {
      if (!timer.isLocked) return null;
      before = timer;
      after = observeLock(timer, await _lockClock.read());
    } else {
      // No timer: a lock made before 1.4.5, stored as a moment on the wall
      // clock. Judged that way once more, and by the timer from here on.
      final until = await _settings.getInt(guard.lockedUntil);
      if (until <= 0) return null;
      final attempts = await _settings.getInt(guard.attempts);
      before = LockTimer.none;
      after = lockFromWallClock(
        untilMs: until,
        wallNow: _now(),
        longest: lockFor(attempts),
        now: await _lockClock.read(),
      );
      if (!after.isLocked) {
        // Over by the rule it was made under: nothing is left to carry.
        await _settings.setInt(guard.lockedUntil, 0);
        return null;
      }
    }
    if (after != before) await _saveTimer(guard, after);
    return after.isLocked ? after.left : null;
  }

  /// Writes [timer], and beside it the moment it stands for on the wall
  /// clock as that is now ('0' once the lock is over).
  Future<void> _saveTimer(_Guard guard, LockTimer timer) =>
      _settings.setMany({
        guard.timer: timer.encode(),
        guard.lockedUntil: timer.isLocked
            ? '${_now().add(timer.left).millisecondsSinceEpoch}'
            : '0',
      });

  /// What blanks [guard]'s timer — nothing at all when there is none: the
  /// row is only ever made by a lock, so a shop that never locks itself
  /// out never has one.
  Future<Map<String, String>> _noTimer(_Guard guard) async =>
      (await _settings.getStringOrNull(guard.timer) ?? '').isEmpty
          ? const {}
          : {guard.timer: ''};

  /// Checks one PIN attempt and keeps the count of wrong ones.
  Future<PinCheck> verify(String pin) => _attempt(
        _pinGuard,
        hashKey: SettingsKeys.pinHash,
        saltKey: SettingsKeys.pinSalt,
        matches: (salt, stored) => verifyPin(pin, salt, stored),
      );

  /// Checks one recovery-code attempt, with its own count of wrong ones and
  /// the same lock-out as the PIN. A correct code is NOT used up by this: it
  /// stops working when the new PIN is set (see [resetWithRecovery]).
  Future<PinCheck> checkRecovery(String code) => _attempt(
        _recoveryGuard,
        hashKey: SettingsKeys.pinRecoveryHash,
        saltKey: SettingsKeys.pinRecoverySalt,
        matches: (salt, stored) => verifyRecoveryCode(code, salt, stored),
      );

  Future<PinCheck> _attempt(
    _Guard guard, {
    required String hashKey,
    required String saltKey,
    required bool Function(List<int> salt, String stored) matches,
  }) async {
    final locked = await _lockRemaining(guard);
    if (locked != null) return PinLocked(_now().add(locked), left: locked);

    final stored = await _settings.getStringOrNull(hashKey) ?? '';
    final saltText = await _settings.getStringOrNull(saltKey) ?? '';
    var ok = false;
    if (stored.isNotEmpty && saltText.isNotEmpty) {
      try {
        ok = matches(base64Decode(saltText), stored);
      } on FormatException {
        ok = false;
      }
    }
    if (ok) {
      await _settings.setMany({
        guard.attempts: '0',
        guard.lockedUntil: '0',
        ...await _noTimer(guard),
      });
      return const PinCorrect();
    }

    final failed = await _settings.getInt(guard.attempts) + 1;
    if (failed < freeAttempts) {
      await _failed(guard, failed, {guard.attempts: '$failed'});
      return PinWrong(freeAttempts - failed);
    }
    final length = lockFor(failed);
    final timer = LockTimer.starting(length, await _lockClock.read());
    final until = _now().add(length);
    await _failed(guard, failed, {
      guard.attempts: '$failed',
      guard.lockedUntil: '${until.millisecondsSinceEpoch}',
      guard.timer: timer.encode(),
    });
    return PinLocked(until, left: length);
  }

  /// Keeps the count of wrong attempts — and says each in the activity log
  /// (app 2.0.4): that it was wrong, never what was typed.
  Future<void> _failed(_Guard guard, int failed, Map<String, String> values) =>
      ActivityLog.atomic(_settings.executor, (db) async {
        await SettingsRepository(db).setMany(values);
        final owner = await db.query(
          'users',
          columns: ['id', 'name'],
          where: 'is_primary = 1',
          limit: 1,
        );
        await AuditRepository(db).log(
          AuditAction.pinFailed,
          entityType: owner.isEmpty ? null : 'user',
          entityId: owner.firstOrNull?['id'] as int?,
          details: {
            'user': owner.firstOrNull?['name'],
            'attempts': failed,
            'recovery': guard == _recoveryGuard ? 1 : null,
            'locked_minutes': failed < freeAttempts
                ? null
                : (lockFor(failed).inSeconds + 59) ~/ 60,
          },
        );
      });

  /// "Forgot PIN": replaces the PIN with [newPin] on the strength of the
  /// recovery [code], and returns the NEW recovery code. The old code stops
  /// working in the same write.
  ///
  /// The code is checked again here (and a wrong one counts as an attempt),
  /// so no caller can reset the PIN without it. Returns null when the code
  /// is wrong or the recovery is locked out; the PIN is then unchanged.
  Future<String?> resetWithRecovery({
    required String code,
    required String newPin,
  }) async {
    if (!isValidPin(newPin)) {
      throw ArgumentError('a PIN is $pinMinLength to $pinMaxLength digits');
    }
    if (await checkRecovery(code) is! PinCorrect) return null;
    return set(newPin);
  }

  /// Replaces the PIN on the strength of a developer-signed reset [code],
  /// verified by [authority] — and used up by it once the new PIN is saved.
  /// Returns the new recovery code, or null when the authority refuses the
  /// code.
  Future<String?> resetWithSignedCode({
    required String code,
    required String newPin,
    required SignedPinReset authority,
  }) async {
    if (!isValidPin(newPin)) {
      throw ArgumentError('a PIN is $pinMinLength to $pinMaxLength digits');
    }
    if (!await authority.verify(code)) return null;
    final recovery = await set(newPin);
    await authority.consume(code);
    return recovery;
  }

  /// 30 s after the fifth wrong attempt, then 1, 2, 4 … minutes, capped.
  static Duration lockFor(int failedAttempts) {
    final extra = failedAttempts - freeAttempts;
    if (extra <= 0) return firstLock;
    if (extra >= 10) return maxLock;
    final lock = firstLock * (1 << extra);
    return lock > maxLock ? maxLock : lock;
  }
}
