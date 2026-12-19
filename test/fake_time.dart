import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

/// A `test` whose timers run on a FAKE clock: `Future.delayed`, `Timer` and
/// `.timeout` fire in their order and at their times, and nothing is waited
/// for. "Nothing happened for 450 ms" is then a fact and not a race against
/// a busy machine — and costs nothing.
///
/// Only for code that waits on timers and futures. A database (sqflite), a
/// file, a socket or an isolate takes REAL time, and the fake clock does not
/// wait for it: such a test keeps the real one. `Stopwatch` and
/// `DateTime.now` still say the real time.
void testInFakeTime(String name, Future<void> Function() body) =>
    test(name, () async {
      Object? error;
      StackTrace? stack;
      var done = false;
      final time = FakeAsync();
      time.run((_) {
        unawaited(
          body().then(
            (_) => done = true,
            onError: (Object e, StackTrace s) {
              error = e;
              stack = s;
              done = true;
            },
          ),
        );
      });
      // (Longer than any test here means to wait: a body that is still not
      // done then waits for something that never comes.)
      const limit = Duration(minutes: 2);
      while (!done && time.elapsed < limit) {
        // Some futures of dart:async itself live outside every zone — what
        // `StreamSubscription.cancel` returns, for one — and go on only when
        // the real event loop turns. Twice, so that a millisecond of fake
        // time never passes while one of them is still on its way.
        for (var turn = 0; turn < 2; turn++) {
          time.flushMicrotasks();
          await Future<void>.delayed(Duration.zero);
        }
        time.elapse(const Duration(milliseconds: 1));
      }
      if (error != null) Error.throwWithStackTrace(error!, stack!);
      expect(done, isTrue,
          reason: 'still waiting after $limit of fake time: for something '
              'the fake clock cannot bring?');
    });
