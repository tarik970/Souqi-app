import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
// ignore: implementation_imports
import 'package:sqflite_common/src/mixin/constant.dart'
    show methodGetDatabasesPath;
// ignore: implementation_imports
import 'package:sqflite_common/src/mixin/factory.dart'
    show SqfliteInvokeHandler;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// THE ONE WAIT OF THE WIDGET TESTS (inside `tester.runAsync`): the real
/// work the last frame started has been answered.
///
/// A widget test runs in fake time; only the database and the disk are real.
/// Until app 1.4.6 every round of every `settle` slept 5 ms of real time for
/// them — on Windows, whose timer ticks 64 times a second, 15 ms — although
/// the answer takes a fraction of that: most of the suite's hours were this
/// sleep. Now the round ASKS: the database isolate answers one question
/// after the other, so when the answer to this one is here, everything asked
/// before it has been answered too — also a slow query, which the fixed
/// sleep was sometimes too short for. The same for the disk.
///
/// Work of another kind (a picture drawn, a PDF built, another isolate) is
/// waited for by its EFFECT (an `until` with the thing that must appear),
/// never by a number of rounds.
Future<void> realWork() async {
  // Several times: one answer may lead straight to the next question (a
  // transaction, a lock, a query after a query).
  for (var i = 0; i < realWorkHops; i++) {
    await (databaseFactoryFfi as SqfliteInvokeHandler)
        .invokeMethod<Object?>(methodGetDatabasesPath);
    await Future<void>.delayed(Duration.zero);
  }
  await Directory.systemTemp.exists();
  await Future<void>.delayed(Duration.zero);
}

/// Questions one after the other that one round waits for.
const int realWorkHops = 5;

/// [rounds] frames of 16 ms (fake), the real work of each answered before
/// the next: for a query that leads to the next one, and for what slides in.
Future<void> settleRounds(WidgetTester tester, int rounds) async {
  for (var i = 0; i < rounds; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    await tester.runAsync(realWork);
  }
  await tester.pump();
}
