import 'package:flutter/widgets.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/logging/error_log.dart';
import '../../data/db/app_database.dart';
import '../../data/db/database_health.dart';
import '../../data/repositories/sync_repository.dart';

/// THE APP'S SIDE OF lib/data/db/database_health.dart: what the running
/// app writes into the health note (`souqi.health.json`), so that the next
/// start knows how far its look at the database has to go — and, should the
/// database ever be unreadable, what this device was in its shop.
///
/// - After every start and start-over ([opened]): the device's role and
///   whether the database holds a shop.
/// - As the app comes to the screen and leaves it: "in use" or not. A start
///   that finds "in use" knows the app did not leave by going to the
///   background — it was killed with the shop open, or the phone lost
///   power — and runs the full check.
///
/// THE MAIN DEVICE OF A SHOP stays "in use" in the background too: it goes
/// on serving the other devices there, and writes while it does.
///
/// Installed once, by `main`. Nothing here ever keeps the app from
/// working: a note that cannot be written costs a full check, no more.
class DatabaseGuard with WidgetsBindingObserver {
  DatabaseGuard._(this.health);

  final DatabaseHealth health;

  /// The shop's database the app runs on; null once it was closed for good
  /// (`RunningDamage`).
  AppDatabase? database;

  /// The guard of this process; null in tests and in the background
  /// engine, where every call site is then a no-op.
  static DatabaseGuard? instance;

  static DatabaseGuard install(DatabaseHealth health) {
    final old = instance;
    if (old != null) WidgetsBinding.instance.removeObserver(old);
    final guard = DatabaseGuard._(health);
    WidgetsBinding.instance.addObserver(guard);
    return instance = guard;
  }

  String _role = '';
  Future<void> _queue = Future<void>.value();

  /// One write after another, none of them ever an error of the app.
  void _enqueue(Future<void> Function() work) {
    _queue = _queue.then((_) => work()).catchError(
      (Object error, StackTrace stack) {
        reportError(error, stack, context: 'database health note');
      },
    );
  }

  bool get _onScreen {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  /// The database was opened and the app's start has read from it.
  void opened(AppDatabase database) {
    this.database = database;
    _enqueue(() async {
        final db = database.db;
        _role = (await SyncRepository(db).role()).db;
        await health.noteOpened(
          role: _role,
          hadData: await holdsAShop(db),
          inUse: _onScreen || _role == DeviceRole.hub.db,
        );
      });
  }

  /// A statement found the file damaged: the next start checks in full.
  Future<void> suspect() {
    _enqueue(health.noteSuspect);
    return _queue;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _enqueue(() => health.noteInUse(true));
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        if (_role == DeviceRole.hub.db) return;
        _enqueue(() => health.noteInUse(false));
      case AppLifecycleState.inactive:
        // Still on the screen (a system dialog, the notification shade).
        break;
    }
  }

  /// For the app's own shutdown paths and the tests: every note asked for
  /// so far is written.
  Future<void> settled() => _queue;
}

/// Whether [db] was set up or holds anything a shop makes — what the
/// damaged-database screen needs to know to tell "a shop's data is gone"
/// from "a new phone".
Future<bool> holdsAShop(DatabaseExecutor db) async {
  final rows = await db.rawQuery(
    "SELECT (SELECT value FROM settings WHERE key = 'setup_done') = '1' "
    'AS done, '
    'EXISTS (SELECT 1 FROM invoices) AS sold, '
    'EXISTS (SELECT 1 FROM products) AS listed, '
    'EXISTS (SELECT 1 FROM customers) AS known',
  );
  return rows.first.values.any((value) => value == 1);
}
