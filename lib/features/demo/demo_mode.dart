/// DEMO MODE (app 1.2.0): a made-up shop to try the app in — free, with or
/// without a license.
///
/// THE RULES
///
/// - A SEPARATE DATABASE FILE (`souqi_demo.db`, beside the shop's own),
///   created fresh on every entry and deleted on leaving. The shop's own
///   database is never written while the demo runs: the demo's whole
///   provider scope sits on the demo file.
/// - NEVER PERSISTED: nothing remembers that a demo was running. Starting
///   the app always opens the shop's own data, and deletes a demo file a
///   killed app left behind ([deleteDemoDatabase] in `main`).
/// - NO LICENSING: the demo scope has no license service, so nothing asks
///   for a trial or an activation, and every feature is on — the opt-in ones
///   by the DEMO shop's own switches. What was in force for the real shop is
///   put back on leaving (`SouqiRoot`).
/// - ITS OWN KEYS: card codes of the demo are encrypted with a key that
///   lives in memory for the session ([DemoSession.keys]); the phone's
///   Keystore is not read or written.
/// - NO BACKUP, NO DAILY JOBS: the tiles are hidden, the start-up hooks do
///   not run (`housekeepingOnStartProvider` stays off) and the platform side
///   of the daily job is [DemoReportPlatform], which does nothing.
/// - EVERY PAPER SAYS DEMO (`InvoiceSettings.demoNotice`, the mark on shared
///   texts) and every screen carries the banner (`DemoBanner`).
library;

import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../config/wholesale.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/format/region_format.dart';
import '../../core/l10n/languages.dart';
import '../../core/licensing/license_codec.dart';
import '../users/user_session.dart';
import '../../core/platform/report_platform.dart';
import '../../core/providers.dart';
import '../../core/security/code_cipher.dart';
import '../../core/utils/shop_clock.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/settings_repository.dart';
import '../../data/repositories/sync_repository.dart';
import '../debts/report/report_providers.dart';
import '../settings/storage_providers.dart';
import 'demo_catalog.dart';
import 'demo_seeder.dart';

/// The file of the demo database, beside the shop's own.
const String demoDatabaseFileName = 'souqi_demo.db';

/// What the owner chose on the demo sheet.
class DemoRequest {
  const DemoRequest({required this.type, required this.language});

  final DemoShopType type;

  /// 'ar', 'en' or 'tr': the language of the demo's screens, papers and
  /// names.
  final String language;
}

/// A running demo.
class DemoSession {
  DemoSession({
    required this.database,
    required this.request,
    required this.keys,
    required this.locale,
  });

  /// The demo database — never the shop's.
  final AppDatabase database;
  final DemoRequest request;

  /// The key store of this demo: in memory, gone with it.
  final InMemoryKeyStore keys;

  /// The app language of the demo, read again when it starts over.
  Locale locale;

  /// The demo shop's own users (none, until someone adds them there) and
  /// who is signed in to it — read again when it starts over.
  UserSession users = UserSession.none;
}

/// How the screens enter and leave the demo. Put in scope by `SouqiRoot`;
/// null where there is no root (a screen pumped alone in a test), and then
/// nothing about the demo is offered.
class DemoController {
  const DemoController({
    required this.active,
    required this.enter,
    required this.leave,
  });

  /// A demo is running in this scope.
  final bool active;

  /// Seeds a demo shop and starts the app over on it. Throws when the demo
  /// could not be prepared — the app then stays where it was.
  final Future<void> Function(DemoRequest request) enter;

  /// Back to the shop's own data, on its home screen; the demo file is
  /// deleted.
  final Future<void> Function() leave;
}

final demoControllerProvider = Provider<DemoController?>((ref) => null);

/// True in the scope the app starts over on when a demo is LEFT. That is
/// not a new start of the app: the start-up sweep and the daily job's
/// re-plan already ran when it was opened, and coming back from a demo must
/// not plan, cancel or delete anything of the shop's own.
final backFromDemoProvider = Provider<bool>((ref) => false);

/// Where the demo database of the shop at [realPath] lives.
Future<String> demoDatabasePath(
  String realPath, {
  DatabaseFactory? factory,
}) async {
  if (realPath == inMemoryDatabasePath) {
    return p.join(
      await (factory ?? databaseFactory).getDatabasesPath(),
      demoDatabaseFileName,
    );
  }
  return p.join(p.dirname(realPath), demoDatabaseFileName);
}

/// Deletes the demo database at [path] with everything sqlite keeps beside
/// it. Safe when there is none.
Future<void> deleteDemoDatabase(String path, {DatabaseFactory? factory}) async {
  // Never anything but a demo file, whatever path it is handed.
  if (p.basename(path) != demoDatabaseFileName) return;
  try {
    await (factory ?? databaseFactory).deleteDatabase(path);
  } on Object {
    // Deleted below, or at the next start.
  }
  for (final suffix in const ['', '-wal', '-shm', '-journal']) {
    try {
      final file = File('$path$suffix');
      if (file.existsSync()) file.deleteSync();
    } on Object {
      // A leftover is deleted at the next start.
    }
  }
}

/// A demo file a killed app left behind: deleted at every start, before
/// the shop's own database is opened.
Future<void> deleteLeftoverDemo({DatabaseFactory? factory}) async {
  try {
    await deleteDemoDatabase(
      await demoDatabasePath(
        await AppDatabase.defaultPath(factory: factory),
        factory: factory,
      ),
      factory: factory,
    );
  } on Object {
    // Never a reason not to start.
  }
}

/// The settings of the real shop a demo takes over, READ ONLY: its printer,
/// so that a demo paper can be printed where the shop prints.
const List<String> _carriedSettings = [
  SettingsKeys.printerMac,
  SettingsKeys.printerName,
  SettingsKeys.paperWidthMm,
  SettingsKeys.printerDpi,
  SettingsKeys.sideMarginMm,
  SettingsKeys.printableDotsOverride,
  SettingsKeys.feedLines,
  SettingsKeys.cutPaper,
  SettingsKeys.printerLanguages,
  SettingsKeys.printerOffsets,
  SettingsKeys.escPosImageMode,
  SettingsKeys.printChunkSize,
  SettingsKeys.printChunkDelayMs,
  SettingsKeys.tsplOneIsBlack,
  SettingsKeys.keepPrinterConnected,
  SettingsKeys.cashDrawer,
  SettingsKeys.baseFontSize,
  SettingsKeys.shareWidthMm,
];

/// Creates the demo database of [request] beside [real] and fills it.
///
/// [real] is only READ (its printer settings). A demo file left from
/// before is deleted first; when anything fails, the half-made file is
/// deleted and the error is rethrown.
Future<DemoSession> openDemoSession({
  required AppDatabase real,
  required DemoRequest request,
  DatabaseFactory? factory,
  DateTime? now,
}) async {
  final path = await demoDatabasePath(real.path, factory: factory);
  await deleteDemoDatabase(path, factory: factory);

  final carried = <String, String>{};
  try {
    final rows = await real.db.query(
      'settings',
      columns: ['key', 'value'],
      where: 'key IN (${List.filled(_carriedSettings.length, '?').join(', ')})',
      whereArgs: _carriedSettings,
    );
    for (final row in rows) {
      carried[row['key'] as String] = row['value'] as String;
    }
    // With a printer the demo prints and shares the way the shop does.
    if ((carried[SettingsKeys.printerMac] ?? '').isNotEmpty) {
      final mode = await real.db.query(
        'settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: [SettingsKeys.outputMode],
        limit: 1,
      );
      carried[SettingsKeys.outputMode] = mode.isEmpty
          ? SettingsKeys.defaults[SettingsKeys.outputMode]!
          : mode.first['value'] as String;
    }
  } on Object {
    carried.clear();
  }

  AppDatabase? database;
  try {
    database = await AppDatabase.open(factory: factory, path: path);
    final keys = InMemoryKeyStore();
    await DemoSeeder(
      type: request.type,
      language: request.language,
      cipher: CodeCipher(keys),
      now: now,
      carried: carried,
    ).seed(database.db);
    return DemoSession(
      database: database,
      request: request,
      keys: keys,
      locale: Locale(normalizeLanguage(request.language)),
    );
  } on Object {
    await database?.close();
    await deleteDemoDatabase(path, factory: factory);
    rethrow;
  }
}

/// Closes the demo database and deletes its file.
Future<void> closeDemoSession(
  DemoSession session, {
  DatabaseFactory? factory,
}) async {
  final path = session.database.path;
  try {
    await session.database.close();
  } on Object {
    // Closed already.
  }
  await deleteDemoDatabase(path, factory: factory);
}

/// Puts the DEMO shop's switches and formats in force: every feature the
/// build has, the opt-in ones by the demo database's own settings, and its
/// numbers and dates. Reads the demo database only. Updates
/// [DemoSession.locale] — the demo's language can be changed in its
/// settings like any shop's.
Future<void> applyDemoGlobals(DemoSession session) async {
  FeatureGate.apply(allLicenseFeatures);
  // The demo database is a device of its own — standalone, whatever the
  // phone is in its real shop: nothing of a client's limits applies to it.
  DeviceGate.apply(await SyncRepository(session.database.db).identity());
  // …and tells its own time.
  ShopClock.reset();
  final settings = SettingsRepository(session.database.db);
  await loadFeatureSwitches(settings);
  final language =
      normalizeLanguage(await settings.getString(SettingsKeys.appLanguage));
  RegionFormats.apply(
    RegionFormat.fromMap(await settings.getAll()),
    appLanguage: language,
  );
  session.locale = Locale(language);
  session.users = await UserSession.load(
    session.database.db,
    keepUserId: session.users.currentId,
  );
}

/// What the provider scope of a demo is made of.
List<Override> demoScopeOverrides(
  DemoSession session, {
  required Future<void> Function(AppDatabase db, AppRestartNotice? notice)
      restart,
  required DemoController controller,
}) =>
    [
      databaseProvider.overrideWithValue(session.database),
      demoModeProvider.overrideWithValue(true),
      // No licensing: nothing checks, counts or asks.
      licenseServiceProvider.overrideWithValue(null),
      // The demo's own keys, in memory.
      secretKeyStoreProvider.overrideWithValue(session.keys),
      appLocaleProvider.overrideWith(() => AppLocaleNotifier(session.locale)),
      setupDoneProvider.overrideWith(() => SetupDoneNotifier(true)),
      userSessionProvider
          .overrideWith(() => UserSessionNotifier(session.users)),
      // No housekeeping and no daily job from a demo.
      housekeepingOnStartProvider.overrideWithValue(false),
      reportPlatformProvider.overrideWithValue(const DemoReportPlatform()),
      appRestartProvider.overrideWithValue(restart),
      appStartNoticeProvider.overrideWithValue(null),
      demoControllerProvider.overrideWithValue(controller),
    ];

/// The Android side of the daily jobs, in a demo: nothing is scheduled,
/// cancelled, written or shown, whatever asks.
class DemoReportPlatform implements ReportPlatform {
  const DemoReportPlatform();

  /// No run ever begins.
  @override
  Future<bool> tryBeginRun() async => false;

  @override
  Future<void> endRun() async {}

  @override
  Future<bool> folderAvailable(String treeUri) async => false;

  @override
  Future<String> writeFile(
    ReportDestination destination, {
    required String name,
    required String sourcePath,
    required String mimeType,
  }) async =>
      throw const ReportDestinationUnavailable('demo mode');

  @override
  Future<List<String>> listFiles(ReportDestination destination) async =>
      const [];

  @override
  Future<void> deleteFile(ReportDestination destination, String name) async {}

  @override
  Future<void> releaseFolder(String treeUri) async {}

  @override
  Future<void> schedule(int minuteOfDay, {bool replace = false}) async {}

  @override
  Future<void> cancelSchedule() async {}

  @override
  Future<void> showNotice(ReportNotice notice) async {}

  @override
  Future<bool> notificationsAllowed() async => true;

  @override
  Future<bool> batteryOptimizationIgnored() async => true;

  @override
  Future<Map<String, Object?>?> loadStatus() async => null;

  @override
  Future<void> saveStatus(Map<String, Object?> status) async {}

  @override
  Future<ReportLaunchAction?> takeLaunchAction() async => null;

  @override
  Future<int?> takeLaunchEntry() async => null;

  @override
  void setListener({
    void Function()? onLaunchAction,
    void Function()? onJobFinished,
  }) {}

  @override
  Future<void> workerFinished() async {}

  /// Anything the platform side learns to do later is not done in a demo
  /// either.
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}
