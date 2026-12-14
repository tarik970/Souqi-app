import 'dart:math';

import 'package:flutter/services.dart';

import '../security/lock_clock.dart';

/// THE PHONE'S OWN CLOCKS for the PIN lock-outs (app 1.4.5) — see
/// lib/core/security/lock_clock.dart for the rules they are used by.
///
/// The boot clock is Android's `SystemClock.elapsedRealtime()`
/// (`elapsedRealtime` in MainActivity.kt, on the "souqi/native" channel):
/// milliseconds since the phone started, counting sleep, and not something
/// its owner can set. Where it cannot be read — no Android side (a test,
/// another platform), the background engine (which has no such channel and
/// asks for no PIN), a platform error — the reading has no boot clock, and
/// a lock-out is counted by the run clock alone: only while this run of the
/// app is running, so it can last longer than its time and never shorter.
///
/// Never throws.
class PlatformLockClock implements LockClock {
  const PlatformLockClock();

  /// Started with the first look of this run of the app.
  static final Stopwatch _stopwatch = Stopwatch()..start();

  /// The name of this run: random, so no stored reading of another run can
  /// ever be taken for one of this run.
  static final String _run = _newRunName();

  static String _newRunName() {
    final random = Random.secure();
    return [
      for (var i = 0; i < 8; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
  }

  @override
  Future<LockClockReading> read() async {
    final run = _run;
    final runMs = _stopwatch.elapsedMilliseconds;
    int? boot;
    try {
      boot = await const MethodChannel('souqi/native')
          .invokeMethod<int>('elapsedRealtime');
      if (boot != null && boot < 0) boot = null;
    } on Object {
      // No Android side, an answer of another shape, no binding at all (a
      // plain unit test): all the same — the phone did not say.
      boot = null;
    }
    return LockClockReading(bootMs: boot, runMs: runMs, run: run);
  }
}
