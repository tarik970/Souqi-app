import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:sqflite/sqflite.dart' show DatabaseFactory;

import 'app.dart';
import 'config/device_gate.dart';
import 'config/features.dart';
import 'config/wholesale.dart';
import 'core/constants/settings_keys.dart';
import 'core/licensing/license_service.dart';
import 'core/platform/license_platform.dart';
import 'core/providers.dart';
import 'core/security/code_cipher.dart';
import 'core/security/secure_key_store.dart';
import 'core/utils/shop_clock.dart';
import 'data/db/app_database.dart';
import 'data/repositories/settings_repository.dart';
import 'data/repositories/sync_repository.dart';
import 'data/repositories/user_repository.dart';
import 'data/sync/hand_in.dart';
import 'features/activity/alert_notifier.dart';
import 'features/demo/demo_mode.dart';
import 'features/settings/storage_providers.dart';
import 'features/startup/database_guard.dart';
import 'features/sync/sync_providers.dart';
import 'features/users/user_session.dart';
import 'core/format/region_format.dart';
import 'core/l10n/languages.dart';

/// What the app starts from: the open database, the LICENSE CHECK of this
/// start, and the two settings the first frame needs.
class AppStart {
  const AppStart({
    required this.database,
    required this.license,
    required this.locale,
    required this.setupDone,
    this.session = UserSession.none,
    this.keys = const SecureStorageKeyStore(),
    this.platform = const MethodChannelLicensePlatform(),
  });

  final AppDatabase database;

  /// The license service of this database, already started: the stored
  /// activation code is verified, the trial and the clock are read, and
  /// `featureOn` answers by the result. There is no app without it.
  final LicenseService license;
  final Locale locale;
  final bool setupDone;

  /// The shop's users and who is signed in. A shop without a second user
  /// has nobody to ask: [UserSession.multiUser] is false and the app is as
  /// it always was.
  final UserSession session;

  /// What [license] reads the phone through — kept, so a start-over uses
  /// the same.
  final SecretKeyStore keys;
  final LicensePlatform platform;

  /// [keys] and [platform] are the phone's own; tests pass fakes.
  ///
  /// [keepSignedIn]: a start-over on the SAME database (an activation, a
  /// switch of the settings) keeps whoever is signed in; a new start of the
  /// app — and a restored database — asks who is there.
  static Future<AppStart> load(
    AppDatabase database, {
    SecretKeyStore keys = const SecureStorageKeyStore(),
    LicensePlatform platform = const MethodChannelLicensePlatform(),
    bool keepSignedIn = false,
  }) async {
    // THE LICENSE CHECK OF EVERY APP START — and of every start-over after
    // a restore: a restored database never brings a license with it, so
    // this is where the phone's own is put back, or found missing.
    final license = LicenseService(
      db: database.db,
      keys: keys,
      platform: platform,
    );
    final status = await license.start();
    FeatureGate.apply(status.featureMask);
    // THIS DEVICE IN ITS SHOP (app 1.4.0), read from the opened database on
    // every start and every start-over: standalone (every shop that never
    // paired — nothing is different), the Hub, or a client. The screens ask
    // `DeviceGate`; the repositories ask the database itself.
    final sync = SyncRepository(database.db);
    // Which settings stay on this device is this VERSION's knowledge
    // (`SettingsKeys.localKeys`): the table the sync triggers read is made
    // to agree at every start — it writes nothing when it already does.
    await sync.refreshLocalSettingKeys();
    // A CLIENT follows the rules of the app that runs (app 1.4.1): what it
    // may write, and — once, coming from 1.4.0 — that the sales it made
    // there are still its own to send. Nothing on any other device.
    await sync.adoptVersion();
    DeviceGate.apply(await sync.identity());
    // A phone the main device removed (app 1.4.3): its refusals say so.
    DeviceGate.removed = await RemovedDevice.isRemoved(database.db);
    DeviceGate.formerMain = await RemovedDevice.wasMain(database.db);
    // SHOP TIME: a client stamps what it writes with the Hub's clock from
    // its first moment, by the difference its last sync measured.
    ShopClock.apply(await sync.clockOffsetMs());

    final settings = SettingsRepository(database.db);
    // The wholesale features are the shop's own choice on top of the
    // license: read on every start, like the license itself.
    await loadFeatureSwitches(settings);
    // How numbers and dates are written and where the week starts: asked by
    // every formatter, so in force before the first frame.
    final language =
        normalizeLanguage(await settings.getString(SettingsKeys.appLanguage));
    RegionFormats.apply(
      RegionFormat.fromMap(await settings.getAll()),
      appLanguage: language,
    );
    // THIS DEVICE: a live database always knows which device it is (schema
    // version 13 gave it an identity; a file that somehow has none gets one
    // here, once — and is a standalone device, as the gate already says).
    await sync.ensureIdentity();
    // PERMISSIONS V2 (app 1.4.5): roles an older version stored are
    // written the new way, once, with everything they meant (never on a
    // client: its roles are the main device's). A database that refuses
    // the write is read as it is — the roles mean the same either way.
    try {
      await UserRepository(database.db).upgradeRoles();
    } on Object {
      // Read as stored (`RoleGrants.decode`).
    }
    // WHO IS THERE — after the license: users are a licensed feature.
    // A NEW START of the app (not a start-over on the same data) with "Ask
    // for a PIN when the app opens" on: a shop without users starts behind
    // its PIN.
    final session = await UserSession.load(
      database.db,
      keepUserId: keepSignedIn ? await sync.currentUserId() : null,
      lockAtOpen: !keepSignedIn,
    );
    return AppStart(
      database: database,
      license: license,
      locale: Locale(language),
      setupDone: await settings.getBool(SettingsKeys.setupDone),
      session: session,
      keys: keys,
      platform: platform,
    );
  }
}

/// The top of the app: one [ProviderScope] on one database — and the way to
/// START OVER on another one after a restore, or on the same one after an
/// activation.
///
/// [_restart] swaps in a new [ProviderScope] under a new key: every provider
/// is created again (the card-code cipher, which keeps the keys it loaded
/// for the life of its scope, reads the restored ones; every `featureOn` is
/// asked again with the new license), and the whole app below — navigator,
/// screens, PIN sessions — is built from nothing, as at a cold start.
class SouqiRoot extends StatefulWidget {
  const SouqiRoot({
    super.key,
    required this.start,
    this.notice,
    this.demoFactory,
    this.testOverrides = const [],
    this.demoTestOverrides = const [],
  });

  final AppStart start;

  /// Said once over the first screen of THIS start: a backup restored
  /// from the damaged-database screen (app 1.4.5), which shows the app for
  /// the first time. Null on every ordinary start.
  final AppRestartNotice? notice;

  /// DEMO MODE: what the demo database file is opened with. Null = the
  /// phone's own sqflite; tests pass sqflite_common_ffi.
  final DatabaseFactory? demoFactory;

  /// For tests only: what stands in for the phone (the Android bridge) in
  /// the scope of the shop's own data, and in the scope of a demo. Never
  /// a provider the scope sets itself.
  final List<Override> testOverrides;
  final List<Override> demoTestOverrides;

  @override
  State<SouqiRoot> createState() => _SouqiRootState();
}

class _SouqiRootState extends State<SouqiRoot> {
  late AppStart _start = widget.start;
  Key _scope = UniqueKey();
  late AppRestartNotice? _notice = widget.notice;

  // ---- Demo mode (lib/features/demo/demo_mode.dart) ----------------------

  /// The running demo; null = the shop's own data. Only ever in memory: a
  /// new start of the app has none.
  DemoSession? _demo;
  bool _demoBusy = false;

  /// The scope on screen is the one a demo was LEFT to: not a new start of
  /// the app, so its start-up sweep and the daily job's re-plan do not run
  /// again (`backFromDemoProvider`).
  bool _backFromDemo = false;

  /// Seeds a demo database and starts the app over on it. [_start] — the
  /// shop's own database and its license service — is kept aside, open and
  /// untouched, for the way back.
  Future<void> _enterDemo(DemoRequest request) async {
    if (_demo != null || _demoBusy) return;
    _demoBusy = true;
    AlertNotifier.paused = true;
    try {
      final session = await openDemoSession(
        real: _start.database,
        request: request,
        factory: widget.demoFactory,
      );
      if (!mounted) {
        await closeDemoSession(session, factory: widget.demoFactory);
        return;
      }
      await applyDemoGlobals(session);
      setState(() {
        _demo = session;
        _notice = null;
        _scope = UniqueKey();
      });
    } finally {
      _demoBusy = false;
      // (It could not be prepared: the shop goes on.)
      if (_demo == null) AlertNotifier.paused = false;
    }
  }

  /// A start-over asked from inside the demo (its shop type, a switch of
  /// its settings): the demo again, never the real data.
  Future<void> _restartDemo(AppDatabase _, AppRestartNotice? notice) async {
    final session = _demo;
    if (session == null) return;
    await applyDemoGlobals(session);
    if (!mounted) return;
    setState(() => _scope = UniqueKey());
  }

  /// Back to the shop's own data: what its license and its own switches
  /// turn on is put back in force — READ from its database, nothing is
  /// written to it — and the demo file is deleted.
  Future<void> _leaveDemo() async {
    final session = _demo;
    if (session == null || _demoBusy) return;
    _demoBusy = true;
    try {
      final real = _start.database;
      FeatureGate.apply(_start.license.status.featureMask);
      // The demo was its own standalone device; the shop's own database
      // says again what THIS device is in its shop.
      DeviceGate.apply(await SyncRepository(real.db).identity());
      DeviceGate.removed = await RemovedDevice.isRemoved(real.db);
      DeviceGate.formerMain = await RemovedDevice.wasMain(real.db);
      ShopClock.apply(await SyncRepository(real.db).clockOffsetMs());
      final settings = SettingsRepository(real.db);
      await loadFeatureSwitches(settings);
      final language =
          normalizeLanguage(await settings.getString(SettingsKeys.appLanguage));
      RegionFormats.apply(
        RegionFormat.fromMap(await settings.getAll()),
        appLanguage: language,
      );
      final next = AppStart(
        database: real,
        license: _start.license,
        locale: Locale(language),
        setupDone: await settings.getBool(SettingsKeys.setupDone),
        // Whoever opened the demo comes back to their own session.
        session: await UserSession.load(
          real.db,
          keepUserId: _start.session.currentId,
        ),
        keys: _start.keys,
        platform: _start.platform,
      );
      final factory = widget.demoFactory;
      if (mounted) {
        AlertNotifier.paused = false;
        setState(() {
          _demo = null;
          _backFromDemo = true;
          _start = next;
          _notice = null;
          _scope = UniqueKey();
        });
        // Once the demo's screens are gone, so is its database.
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => closeDemoSession(session, factory: factory),
        );
      } else {
        _demo = null;
        await closeDemoSession(session, factory: factory);
      }
    } finally {
      _demoBusy = false;
    }
  }

  @override
  void dispose() {
    final session = _demo;
    if (session != null) {
      AlertNotifier.paused = false;
      closeDemoSession(session, factory: widget.demoFactory);
    }
    super.dispose();
  }

  Future<void> _restart(AppDatabase database, AppRestartNotice? notice) async {
    final next = await AppStart.load(
      database,
      keys: _start.keys,
      platform: _start.platform,
      // The same data: the same user. A restored database: the sign-in
      // screen (its device row names nobody).
      keepSignedIn: true,
    );
    // What this device is in its shop may just have changed (joined, left,
    // restored): noted for the day the database cannot be asked.
    DatabaseGuard.instance?.opened(database);
    if (!mounted) return;
    setState(() {
      // A restore or an activation: a start like the first one.
      _backFromDemo = false;
      _start = next;
      _notice = notice;
      _scope = UniqueKey();
    });
  }

  @override
  Widget build(BuildContext context) {
    final demo = _demo;
    if (demo != null) {
      // DEMO MODE: the whole app on the demo database, without licensing.
      return ProviderScope(
        key: _scope,
        overrides: [
          ...demoScopeOverrides(
            demo,
            restart: _restartDemo,
            controller: DemoController(
              active: true,
              enter: (_) async {},
              leave: _leaveDemo,
            ),
          ),
          ...widget.demoTestOverrides,
        ],
        child: const SouqiApp(),
      );
    }
    return ProviderScope(
      key: _scope,
      overrides: [
        // How the screens enter the demo (Settings → About).
        demoControllerProvider.overrideWithValue(
          DemoController(active: false, enter: _enterDemo, leave: () async {}),
        ),
        databaseProvider.overrideWithValue(_start.database),
        // Licensing is ON in the app: every repository and every output
        // asks this service before it sells, prints or writes a debt.
        licenseServiceProvider.overrideWithValue(_start.license),
        appLocaleProvider.overrideWith(() => AppLocaleNotifier(_start.locale)),
        setupDoneProvider
            .overrideWith(() => SetupDoneNotifier(_start.setupDone)),
        userSessionProvider
            .overrideWith(() => UserSessionNotifier(_start.session)),
        // Only the real app sweeps old invoices and stale share files.
        housekeepingOnStartProvider.overrideWithValue(true),
        // SEVERAL DEVICES (1.4.0): the sync of a paired device runs in the
        // shop's own scope only — never in a demo. On a device that never
        // paired it is nothing at all: no socket is ever opened.
        syncOnProvider.overrideWithValue(true),
        appRestartProvider.overrideWithValue(_restart),
        appStartNoticeProvider.overrideWithValue(_notice),
        backFromDemoProvider.overrideWithValue(_backFromDemo),
        ...widget.testOverrides,
      ],
      child: const SouqiApp(),
    );
  }
}
