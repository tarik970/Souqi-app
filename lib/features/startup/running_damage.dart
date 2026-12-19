import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../core/platform/report_platform.dart';
import '../../data/db/database_health.dart';
import 'database_guard.dart';

/// THE SHOP'S DATABASE TURNS OUT DAMAGED WHILE THE APP RUNS: the same
/// screen as at a start (`DamagedDatabaseApp`), the same files — set aside,
/// never deleted — and the same ways on.
///
/// `DamageWatch` (lib/data/db/damage_watch.dart) hands over every statement
/// in which SQLite said "damaged". One statement is a reason to look, not a
/// verdict: it may have read another file (a backup being checked, the
/// demo's database). So:
///
///  1. the next start is told to check in full, whatever happens here;
///  2. the daily job's run lock is taken. A restore, a join and the nightly
///     job hold it while they work on the files, so none of them is looked
///     at half-way;
///  3. the shop's file is looked at, every page and every index, while the
///     app goes on. Sound: nothing more happens, and a further error within
///     [quiet] is not looked into again;
///  4. damaged: the app leaves the screen ([leaveApp] — its providers, the
///     sync and an open demo end with it), the database is closed, and
///     `DatabaseHealth.setAsideIfDamaged` looks once more with nobody using
///     the file and sets it aside;
///  5. [showTrouble]. A file that is sound after all starts the app again.
class RunningDamage {
  RunningDamage({
    required this.leaveApp,
    required this.showTrouble,
    required this.startAgain,
    this.jobs,
    this.quiet = const Duration(minutes: 1),
    this.lockPause = const Duration(seconds: 1),
    this.closeLimit = const Duration(seconds: 10),
  });

  /// Takes the app off the screen and completes when its widgets are gone.
  final Future<void> Function() leaveApp;

  final void Function(DatabaseHealth health, DatabaseTrouble trouble)
      showTrouble;

  /// Runs the app's whole start again (its check included).
  final Future<void> Function() startAgain;

  /// The daily job's run lock; null = there is no such job (a test).
  final ReportPlatform? jobs;

  final Duration quiet;
  final Duration lockPause;

  /// How long a close may take: a statement that never ends must not keep
  /// the owner from the screen.
  final Duration closeLimit;

  Future<void>? _work;
  final Stopwatch _sinceSound = Stopwatch();

  /// What is being done about an error; null = nothing. For the tests.
  Future<void>? get work => _work;

  /// A statement failed with SQLite's "damaged". Never throws, never waits.
  void heard(Object error) {
    final guard = DatabaseGuard.instance;
    // No database of the app's is open: a start that fails says so itself.
    if (guard == null || guard.database == null || _work != null) return;
    if (_sinceSound.isRunning && _sinceSound.elapsed < quiet) return;
    _work = _lookInto(guard, error).catchError((Object failure) {
      guard.health.onEvent?.call('running: damage not looked into: $failure');
    }).whenComplete(() => _work = null);
  }

  Future<bool> _tryLock() async {
    try {
      return await jobs?.tryBeginRun() ?? true;
    } on Object {
      // No Android side: nothing else can run.
      return true;
    }
  }

  Future<void> _lookInto(DatabaseGuard guard, Object error) async {
    final health = guard.health;
    health.onEvent?.call('running: a statement found damage: $error');
    await guard.suspect();
    // (A lock nobody gives back goes stale after ten minutes.)
    while (!await _tryLock()) {
      await Future<void>.delayed(lockPause);
    }
    DatabaseTrouble? trouble;
    try {
      final found = await health.look(
        health.dbPath,
        full: true,
        expectTables: true,
        deep: true,
      );
      if (found.state != FileState.damaged) {
        health.onEvent?.call('running: the shop\'s own file: $found');
        _sinceSound
          ..reset()
          ..start();
        return;
      }
      await leaveApp();
      final open = guard.database;
      guard.database = null;
      try {
        await open?.close().timeout(closeLimit);
      } on Object catch (failure) {
        health.onEvent?.call('running: closing the database: $failure');
      }
      trouble = await health.setAsideIfDamaged();
    } finally {
      try {
        await jobs?.endRun();
      } on Object {
        // It goes stale by itself.
      }
    }
    if (trouble == null) {
      await startAgain();
    } else {
      showTrouble(health, trouble);
    }
  }
}

/// What is on the screen between the app and the damaged-database screen:
/// no text, because no language can be read any more.
class ClosingApp extends StatelessWidget {
  const ClosingApp({super.key});

  @override
  Widget build(BuildContext context) =>
      const ColoredBox(color: Color(0xFFFAF6EC));
}
