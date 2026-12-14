/// THE TIME A PIN LOCK-OUT IS COUNTED BY (app 1.4.5): time that really
/// passed, never the date the phone shows.
///
/// Until 1.4.4 a lock-out was stored as a moment on the wall clock
/// ("locked until 14:32:10"), and moving the phone's clock forward ended it
/// at once. Now what is stored is HOW MUCH of the lock is left
/// ([LockTimer.leftMs]) together with the readings of two clocks nobody can
/// set, and every look at a lock ([observeLock]) takes off only the time
/// those clocks say has passed since the look before:
///
/// - THE BOOT CLOCK ([LockClockReading.bootMs]): Android's
///   `SystemClock.elapsedRealtime()` — milliseconds since the phone
///   started, sleep included. It starts again at zero with every restart of
///   the phone, so a reading that went BACKWARDS means "restarted", and
///   then only the time since that start is counted: whatever passed
///   between the last look and the restart is not known, and is not given.
/// - THE RUN CLOCK ([LockClockReading.runMs]), for when the phone does not
///   say (a test, an engine without the app's channel): a stopwatch of this
///   run of the app. It stands still while the phone sleeps and dies with
///   the app, so it counts only while the app is running, and a look from a
///   new run of the app counts nothing.
///
/// THE ONE DIRECTION OF EVERY DOUBT: each rule above can only take off LESS
/// than really passed, never more — a lock-out may last longer than its
/// time (after a restart of the phone, or without the boot clock), and
/// never shorter. The wall clock is not read at all: set forward, set back
/// or left alone, it changes nothing.
///
/// Pure: no storage and no platform here. `PinRepository` and
/// `UserRepository` keep the timers; lib/core/platform/boot_clock.dart
/// reads the phone.
library;

import 'dart:convert';

/// One look at the clocks.
class LockClockReading {
  const LockClockReading({
    required this.bootMs,
    required this.runMs,
    required this.run,
  });

  /// Milliseconds since the phone started, sleep included; null when the
  /// phone did not say.
  final int? bootMs;

  /// Milliseconds on the stopwatch of this run of the app.
  final int runMs;

  /// Which run of the app [runMs] belongs to: a name made anew by every
  /// start, so a reading of an earlier run is never compared with this one.
  final String run;
}

/// Where the readings come from.
abstract class LockClock {
  Future<LockClockReading> read();
}

/// What is left of a lock-out, and when that was true.
class LockTimer {
  const LockTimer({
    required this.leftMs,
    this.bootMs,
    this.runMs,
    this.run,
  });

  /// No lock.
  static const LockTimer none = LockTimer(leftMs: 0);

  /// A lock of [length] that begins at [now].
  factory LockTimer.starting(Duration length, LockClockReading now) =>
      LockTimer(
        leftMs: length.inMilliseconds,
        bootMs: now.bootMs,
        runMs: now.runMs,
        run: now.run,
      );

  /// Milliseconds of lock still to pass, as of the readings below.
  final int leftMs;

  /// The boot clock then; null = it was not known.
  final int? bootMs;

  /// The run clock then, and whose run it was.
  final int? runMs;
  final String? run;

  bool get isLocked => leftMs > 0;

  Duration get left => Duration(milliseconds: leftMs < 0 ? 0 : leftMs);

  Map<String, Object?> toJson() => {
        'left': leftMs,
        'boot': ?bootMs,
        'at': ?runMs,
        'run': ?run,
      };

  /// The stored form: a small JSON object, '' for no lock.
  String encode() => isLocked ? jsonEncode(toJson()) : '';

  /// Reads [encode]'s text. Null for anything that is not one — nothing
  /// stored, an empty text, a text cut short: the caller then falls back to
  /// what it knew before this timer existed.
  static LockTimer? decode(String? text) {
    if (text == null || text.isEmpty) return null;
    try {
      return fromJson(jsonDecode(text));
    } on FormatException {
      return null;
    }
  }

  /// Reads [toJson]'s object; null for anything else.
  static LockTimer? fromJson(Object? json) {
    if (json is! Map) return null;
    final left = json['left'];
    if (left is! int) return null;
    final boot = json['boot'];
    final at = json['at'];
    final run = json['run'];
    return LockTimer(
      leftMs: left,
      bootMs: boot is int ? boot : null,
      runMs: at is int ? at : null,
      run: run is String ? run : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LockTimer &&
      other.leftMs == leftMs &&
      other.bootMs == bootMs &&
      other.runMs == runMs &&
      other.run == run;

  @override
  int get hashCode => Object.hash(leftMs, bootMs, runMs, run);

  @override
  String toString() => 'LockTimer($leftMs ms, boot $bootMs, run $run@$runMs)';
}

/// How much time has certainly passed between [timer]'s readings and [now]
/// — never more than really did.
int lockTimeCredited(LockTimer timer, LockClockReading now) {
  final sameRun = timer.run != null && timer.run == now.run;
  final boot = now.bootMs;
  final was = timer.bootMs;
  if (boot != null && was != null) {
    // The same start of the phone: exactly what passed.
    if (boot >= was) return boot - was;
    // A reading that went backwards: the phone restarted, and all that is
    // known is that it has been on for `boot` milliseconds since. (Within
    // one run of the app the phone cannot have restarted: nothing.)
    return sameRun ? 0 : boot;
  }
  final ran = timer.runMs;
  if (sameRun && ran != null && now.runMs > ran) return now.runMs - ran;
  return 0;
}

/// Whether [now] was read BEFORE [timer] was written — two checks that
/// crossed each other in one run of the app. Such a reading has nothing to
/// tell the timer, and must not be noted in it either.
bool _readBefore(LockTimer timer, LockClockReading now) {
  final ran = timer.runMs;
  return ran != null && timer.run == now.run && now.runMs < ran;
}

/// Looks at [timer] with the clocks at [now]: the timer to remember from
/// here on — what is left, noted against these readings. [LockTimer.none]
/// once nothing is left.
LockTimer observeLock(LockTimer timer, LockClockReading now) {
  if (!timer.isLocked) return LockTimer.none;
  if (_readBefore(timer, now)) return timer;
  final left = timer.leftMs - lockTimeCredited(timer, now);
  if (left <= 0) return LockTimer.none;
  return LockTimer(
    leftMs: left,
    bootMs: now.bootMs,
    runMs: now.runMs,
    run: now.run,
  );
}

/// A LOCK THAT WAS STORED AS A MOMENT ON THE WALL CLOCK (every lock made
/// before 1.4.5, and a per-user lock whose timer did not travel with a
/// restored backup): judged ONE LAST TIME the way it was made — against the
/// wall clock — and from then on by [observeLock]. What is left is never
/// more than [longest], the whole lock its number of wrong attempts stands
/// for: a wall clock set back cannot stretch it.
LockTimer lockFromWallClock({
  required int untilMs,
  required DateTime wallNow,
  required Duration longest,
  required LockClockReading now,
}) {
  var left = untilMs - wallNow.millisecondsSinceEpoch;
  if (left <= 0) return LockTimer.none;
  if (left > longest.inMilliseconds) left = longest.inMilliseconds;
  return LockTimer(
    leftMs: left,
    bootMs: now.bootMs,
    runMs: now.runMs,
    run: now.run,
  );
}
