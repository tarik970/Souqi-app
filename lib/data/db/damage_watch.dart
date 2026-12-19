import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common/sqflite_logger.dart';

import 'database_health.dart';

/// THE DATABASE SAYS IT IS DAMAGED WHILE THE APP RUNS.
///
/// The check of an app start (database_health.dart) finds damage that was
/// there before. A page that goes bad later is first met by a statement:
/// a sale, a list, the sync. Android's own answer to that is to delete the
/// file; the app's copy of sqflite_android leaves it alone
/// (third_party/sqflite_android), and the statement fails with SQLite's
/// "malformed" error like any other failed statement — in whatever code
/// ran it, which may show it, retry it or swallow it.
///
/// So the error is heard HERE, below all of them: every database the app
/// opens through `AppDatabase.open` goes through [over], and an error in
/// which SQLite says "damaged" is handed to [onDamage] as well as to the
/// caller. What is done about it is `RunningDamage`
/// (lib/features/startup/running_damage.dart).
///
/// Without a listener — the tests, the background engine — [over] gives
/// the factory back as it is.
abstract final class DamageWatch {
  /// Told of every statement that failed because the file is damaged.
  static void Function(Object error)? onDamage;

  /// One watching factory per factory: sqflite's "one connection per path"
  /// is kept per factory object.
  static final Expando<DatabaseFactory> _watching = Expando();

  static DatabaseFactory over(DatabaseFactory factory) {
    if (onDamage == null) return factory;
    // Marked experimental by sqflite, which is pinned with the app's own
    // copy of its Android half; damage_watch_test.dart would see it change.
    // ignore: experimental_member_use
    return _watching[factory] ??= SqfliteDatabaseFactoryLogger(
      factory,
      options: SqfliteLoggerOptions(
        // Only the calls to the platform: nothing is made of the SQL text.
        type: SqfliteDatabaseFactoryLoggerType.invoke,
        log: (event) {
          final error = event.error;
          if (error != null && saysDatabaseIsDamaged(error)) {
            onDamage?.call(error);
          }
        },
      ),
    );
  }
}
