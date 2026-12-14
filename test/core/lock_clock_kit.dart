import 'package:souqi/core/security/lock_clock.dart';

/// THE PHONE'S CLOCKS IN A TEST'S HANDS — what `PlatformLockClock` reads on
/// a phone (lib/core/platform/boot_clock.dart): the boot clock, which
/// counts from the phone's start and through its sleep, and the stopwatch
/// of this run of the app.
///
/// The WALL clock is not here on purpose: a test moves that one on its own
/// (`now = …`), to show that a lock-out does not follow it.
class FakeLockClock implements LockClock {
  FakeLockClock({Duration? upFor = const Duration(hours: 50)})
      : _bootMs = upFor?.inMilliseconds;

  /// A phone that does not say how long it has been on (a test, another
  /// platform, an engine without the app's channel).
  FakeLockClock.withoutBootClock() : _bootMs = null;

  int? _bootMs;
  int _runMs = 0;
  int _run = 1;

  /// How often the clocks were asked.
  int reads = 0;

  /// Time passes with the app open and the phone awake.
  void pass(Duration time) {
    final boot = _bootMs;
    if (boot != null) _bootMs = boot + time.inMilliseconds;
    _runMs += time.inMilliseconds;
  }

  /// Time passes while the phone sleeps with the app still alive: the boot
  /// clock counts it, the app's stopwatch stands still.
  void sleep(Duration time) {
    final boot = _bootMs;
    if (boot != null) _bootMs = boot + time.inMilliseconds;
  }

  /// The app is closed, stays closed for [away], and is opened again: a
  /// new run, whose stopwatch starts at zero.
  void reopenApp({Duration away = Duration.zero}) {
    final boot = _bootMs;
    if (boot != null) _bootMs = boot + away.inMilliseconds;
    _run++;
    _runMs = 0;
  }

  /// The phone is switched off and on again; the app is opened when the
  /// phone has been on for [up]. How long it was off is not something any
  /// clock here knows.
  void restartPhone({required Duration up}) {
    if (_bootMs != null) _bootMs = up.inMilliseconds;
    _run++;
    _runMs = 0;
  }

  @override
  Future<LockClockReading> read() async {
    reads++;
    return LockClockReading(bootMs: _bootMs, runMs: _runMs, run: 'run-$_run');
  }
}
