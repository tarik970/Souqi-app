import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/security/lock_clock.dart';

/// THE RULES A PIN LOCK-OUT IS COUNTED BY (app 1.4.5), with no storage and
/// no phone: how much time a look at the clocks may take off a lock.
///
/// The one thing every case here says in its own way: NEVER MORE THAN
/// REALLY PASSED. A lock may last longer than its time, never shorter.
void main() {
  LockClockReading at({int? boot, int ran = 0, String run = 'a'}) =>
      LockClockReading(bootMs: boot, runMs: ran, run: run);

  LockTimer lock(int leftMs, {int? boot, int? ran, String? run = 'a'}) =>
      LockTimer(leftMs: leftMs, bootMs: boot, runMs: ran, run: run);

  group('with the phone\'s boot clock', () {
    test('the same start of the phone: exactly the time that passed',
        () {
      final timer = lock(30000, boot: 1000000, ran: 500);
      expect(lockTimeCredited(timer, at(boot: 1012000, ran: 12500)), 12000);
      // Also from another run of the app: the boot clock went on while the
      // app was closed.
      expect(
        lockTimeCredited(timer, at(boot: 1012000, ran: 40, run: 'b')),
        12000,
      );
      // And through the phone's sleep, which the app's stopwatch misses.
      expect(lockTimeCredited(timer, at(boot: 1020000, ran: 600)), 20000);
    });

    test('a reading that went backwards is a restart of the phone: only '
        'the time since that start', () {
      final timer = lock(30000, boot: 1000000, ran: 500);
      expect(lockTimeCredited(timer, at(boot: 8000, run: 'b')), 8000);
      expect(lockTimeCredited(timer, at(boot: 0, run: 'b')), 0);
    });

    test('a phone that restarted and has since been on for longer than '
        'before: the difference, which is less than what passed', () {
      // Locked 5 s after the phone started; restarted; looked at 12 s after
      // the new start. At least 12 s passed — 7 are counted.
      final timer = lock(30000, boot: 5000, ran: 100);
      expect(lockTimeCredited(timer, at(boot: 12000, run: 'b')), 7000);
    });

    test('backwards within ONE run of the app is not a restart: nothing',
        () {
      // Two checks that crossed: the older reading arrives second.
      final timer = lock(30000, boot: 1000000, ran: 900);
      expect(lockTimeCredited(timer, at(boot: 999000, ran: 950)), 0);
    });
  });

  group('without the boot clock (the fall-back)', () {
    test('only the time this run of the app has been running', () {
      final timer = lock(30000, ran: 2000);
      expect(lockTimeCredited(timer, at(ran: 9000)), 7000);
    });

    test('another run of the app counts nothing', () {
      final timer = lock(30000, ran: 2000);
      expect(lockTimeCredited(timer, at(ran: 60000, run: 'b')), 0);
    });

    test('a stopwatch that reads less counts nothing', () {
      final timer = lock(30000, ran: 2000);
      expect(lockTimeCredited(timer, at(ran: 1500)), 0);
    });

    test('the boot clock known on one side only is not compared: the '
        'stopwatch decides', () {
      // Locked without the boot clock, looked at with it …
      expect(
        lockTimeCredited(lock(30000, ran: 2000), at(boot: 777000, ran: 5000)),
        3000,
      );
      // … and the other way round.
      expect(
        lockTimeCredited(lock(30000, boot: 777000, ran: 2000), at(ran: 5000)),
        3000,
      );
      // In another run there is then nothing to go by.
      expect(
        lockTimeCredited(
          lock(30000, boot: 777000, ran: 2000),
          at(ran: 500000, run: 'b'),
        ),
        0,
      );
    });

    test('a timer that does not say whose run it was counts nothing', () {
      final timer = lock(30000, ran: 2000, run: null);
      expect(lockTimeCredited(timer, at(ran: 9000)), 0);
    });
  });

  group('one look at a lock', () {
    test('takes the time off and notes what is left against the clocks of '
        'the look', () {
      final after = observeLock(
        lock(30000, boot: 1000000, ran: 500),
        at(boot: 1012000, ran: 12500),
      );
      expect(after, lock(18000, boot: 1012000, ran: 12500));
      expect(after.isLocked, isTrue);
      expect(after.left, const Duration(seconds: 18));
    });

    test('two looks never count the same time twice', () {
      var timer = lock(30000, boot: 1000000, ran: 0);
      timer = observeLock(timer, at(boot: 1010000, ran: 10000));
      timer = observeLock(timer, at(boot: 1010000, ran: 10000));
      timer = observeLock(timer, at(boot: 1015000, ran: 15000));
      expect(timer.leftMs, 15000);
    });

    test('is over exactly when the time is', () {
      final timer = lock(30000, boot: 1000000, ran: 0);
      expect(
        observeLock(timer, at(boot: 1029999, ran: 29999)).leftMs,
        1,
      );
      expect(observeLock(timer, at(boot: 1030000, ran: 30000)), LockTimer.none);
      expect(observeLock(timer, at(boot: 9990000, ran: 30000)), LockTimer.none);
    });

    test('a restart of the phone keeps the lock and starts counting from '
        'the new start', () {
      var timer = lock(30000, boot: 1000000, ran: 0);
      timer = observeLock(timer, at(boot: 8000, run: 'b'));
      expect(timer, lock(22000, boot: 8000, ran: 0, run: 'b'));
      // The same start from here on.
      timer = observeLock(timer, at(boot: 20000, ran: 12000, run: 'b'));
      expect(timer.leftMs, 10000);
    });

    test('a reading taken BEFORE the timer was written leaves it as it is',
        () {
      final timer = lock(30000, boot: 1000000, ran: 900);
      expect(observeLock(timer, at(boot: 999000, ran: 850)), same(timer));
    });

    test('no lock stays no lock', () {
      expect(observeLock(LockTimer.none, at(boot: 5)), LockTimer.none);
      expect(observeLock(lock(0, boot: 1), at(boot: 5)), LockTimer.none);
      expect(observeLock(lock(-40, boot: 1), at(boot: 5)), LockTimer.none);
    });
  });

  group('a lock stored as a moment on the wall clock (before 1.4.5)', () {
    final wall = DateTime(2026, 12, 13, 10);

    LockTimer judged(
      DateTime until, {
      Duration longest = const Duration(seconds: 30),
    }) =>
        lockFromWallClock(
          untilMs: until.millisecondsSinceEpoch,
          wallNow: wall,
          longest: longest,
          now: at(boot: 400000, ran: 70),
        );

    test('what the wall clock says is left, noted against the clocks', () {
      expect(
        judged(wall.add(const Duration(seconds: 12))),
        lock(12000, boot: 400000, ran: 70),
      );
    });

    test('over by the wall clock is over', () {
      expect(judged(wall), LockTimer.none);
      expect(judged(wall.subtract(const Duration(hours: 1))), LockTimer.none);
    });

    test('never more than the whole lock: a clock set back cannot stretch '
        'it', () {
      expect(judged(wall.add(const Duration(days: 3))).leftMs, 30000);
      expect(
        judged(
          wall.add(const Duration(days: 3)),
          longest: const Duration(minutes: 15),
        ).leftMs,
        15 * 60 * 1000,
      );
    });
  });

  group('the stored form', () {
    test('goes there and back', () {
      final timer = lock(18000, boot: 1012000, ran: 12500);
      expect(LockTimer.decode(timer.encode()), timer);
      final bare = lock(18000, run: null);
      expect(LockTimer.decode(bare.encode()), bare);
      expect(bare.encode(), '{"left":18000}');
    });

    test('no lock is stored as nothing', () {
      expect(LockTimer.none.encode(), '');
      expect(lock(0, boot: 7).encode(), '');
    });

    test('anything that is not a timer reads as none stored', () {
      expect(LockTimer.decode(null), isNull);
      expect(LockTimer.decode(''), isNull);
      expect(LockTimer.decode('{"left":180'), isNull);
      expect(LockTimer.decode('[1,2]'), isNull);
      expect(LockTimer.decode('{"left":"soon"}'), isNull);
      expect(LockTimer.fromJson(12), isNull);
    });

    test('a reading of the wrong kind is left out, the lock stays', () {
      final timer =
          LockTimer.decode('{"left":5000,"boot":"x","at":1.5,"run":7}');
      expect(timer, lock(5000, run: null));
      expect(timer!.isLocked, isTrue);
    });

    test('the starting timer is the whole lock at the clocks of now', () {
      expect(
        LockTimer.starting(
          const Duration(seconds: 30),
          at(boot: 400000, ran: 70),
        ),
        lock(30000, boot: 400000, ran: 70),
      );
    });
  });
}
