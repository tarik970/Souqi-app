import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/device_gate.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/logging/error_log.dart';
import '../../core/providers.dart';
import '../../core/sync/sync_keys.dart';
import '../../core/sync/sync_platform.dart';
import '../../data/repositories/settings_repository.dart';
import '../../data/repositories/sync_repository.dart';
import '../../data/sync/device_repository.dart';
import '../../data/sync/review_list.dart';
import '../../data/sync/sync_runtime.dart';
import '../../data/sync/sync_store.dart';
import '../../domain/models/voucher.dart' show AuditEntry;
import '../../l10n/generated/app_localizations.dart';
import '../backup/backup_providers.dart';
import '../settings/device_settings.dart' as device_page;
import '../settings/storage_providers.dart' show followArchiveOf;
import 'live_apply.dart';
import 'sync_refresh.dart';

/// The Android side of the sync (network info, mDNS, the Hub's
/// notification). Tests override it with `FakeSyncPlatform`.
final syncPlatformProvider = Provider<SyncPlatform>(
  (ref) => ChannelSyncPlatform(),
);

/// This device's own sync key (made on first use, kept in the Keystore —
/// never in the database, never in a backup).
final syncKeyStoreProvider = Provider<SyncKeyStore>(
  (ref) => SecureSyncKeyStore(),
);

/// Whether the sync of a paired device runs in this scope. True only in
/// the real app's own scope (`SouqiRoot`): never in a demo, and never in a
/// widget test that did not ask for it.
final syncOnProvider = Provider<bool>((ref) => false);

/// What this device is in its shop, as the database says now.
final deviceIdentityProvider = FutureProvider<DeviceIdentity?>(
  (ref) => SyncRepository(ref.watch(databaseProvider).db).identity(),
);

/// THE RUNNING SYNC of this scope: the Hub's listener or a client's
/// connection — or null on a device that is on its own, where NOTHING
/// runs: no socket, no announcement, no notification.
///
/// It lives as long as the scope: a start-over of the app (a restore, a
/// join, leaving the shop) disposes this one and builds the next from what
/// the database then says.
final syncRuntimeProvider = Provider<SyncRuntime?>((ref) {
  if (!ref.watch(syncOnProvider) || !DeviceGate.isPaired) return null;
  final database = ref.watch(databaseProvider);
  final platform = ref.watch(syncPlatformProvider);
  final keys = ref.watch(syncKeyStoreProvider);
  final appVersion = ref.watch(appVersionProvider);
  // THE MAIN DEVICE CHANGED ON ITS OWN (app 1.4.3): a counter took over in
  // a move, or the main device it moved from became a counter. The app
  // starts over as what the database says it is now — after this turn,
  // since the start-over stops this very runtime.
  final restart = ref.read(appRestartProvider);
  void roleChanged() => Timer.run(
        () => unawaited(
          restart(database, null).catchError((Object error, StackTrace stack) {
            reportError(error, stack, context: 'sync role change');
          }),
        ),
      );
  final SyncRuntime runtime;
  if (DeviceGate.isHub) {
    final l10n = lookupAppLocalizations(ref.read(appLocaleProvider));
    final license = ref.watch(licenseServiceProvider);
    // What the other devices send up shows on the Hub's screens at once
    // (app 1.4b): the same reload a client does for the Hub's rows.
    final refresh = SyncRefresher(ref.container);
    ref.onDispose(refresh.dispose);
    runtime = _LateHub(
      (version) => HubRuntime(
        db: database.db,
        keys: keys,
        platform: platform,
        appVersion: version,
        // The main device's own key for card codes (app 1.4.2): with it it
        // tells a device the secrets of the codes it hands it.
        codeCipher: ref.read(codeCipherProvider),
        onReceived: refresh.tablesChanged,
        onRoleChanged: roleChanged,
        factory: ref.read(databaseFactoryProvider),
        workDir: ref.read(backupWorkDirProvider),
        // Asked when a device is added: the licence of that moment.
        maxDevices: () async => license?.maxDevices ?? 1,
        shopName: () => SettingsRepository(database.db)
            .getString(SettingsKeys.shopName),
        notice: HubNotice(
          title: l10n.syncHubNoticeTitle,
          text: l10n.syncHubNoticeText,
          channelName: l10n.syncHubNoticeChannel,
        ),
      ),
      appVersion,
    );
  } else {
    final container = ref.container;
    final refresh = SyncRefresher(container);
    ref.onDispose(refresh.dispose);
    final client = _LateClient(
      (version) => ClientRuntime(
        db: database.db,
        keys: keys,
        platform: platform,
        appVersion: version,
        codeCipher: ref.read(codeCipherProvider),
        onApplied: refresh.tablesChanged,
        onRoleChanged: roleChanged,
        // The main device gave this device another number prefix.
        onIdentity: () {
          try {
            container
              ..invalidate(deviceIdentityProvider)
              ..invalidate(device_page.deviceIdentityProvider);
          } on Object {
            // The scope is going away.
            return;
          }
          // …or made it a distributor's phone, or an ordinary counter again
          // (app 2.0.7).
          unawaited(
            applyDeviceKindLive(container)
                .catchError((Object error, StackTrace stack) {
              reportError(error, stack, context: 'device kind');
            }),
          );
        },
      ),
      appVersion,
    );
    runtime = client;
    // A COUNTER FOLLOWS THE MAIN DEVICE'S ARCHIVE (app 1.4.3) each time it
    // has caught up — what a finished archive removes here is known only
    // then (`HousekeepingController.followArchive`; mostly a three-row read).
    final following = runtime.changes
        .where((status) => status.phase == SyncPhase.upToDate)
        .listen((_) => unawaited(followArchiveOf(container)));
    ref.onDispose(following.cancel);
    // THE APP IS BACK ON THE SCREEN (app 1.4.5): the main device is looked
    // for now, not when the pause that was running is over — while the
    // phone slept the searches found nothing, and the pauses between them
    // had grown to half a minute. Nothing waits for it, and a counter that
    // is connected is not touched.
    try {
      final lifecycle = AppLifecycleListener(
        onResume: () => client.inner?.wake(),
      );
      ref.onDispose(lifecycle.dispose);
    } on Object {
      // No app around this scope (a test of the providers alone).
    }
  }
  ref.onDispose(() => unawaited(runtime.stop()));
  unawaited(
    runtime.start().catchError((Object error, StackTrace stack) {
      // The shop goes on without the sync; the Devices screen says that
      // it is not running.
      reportError(error, stack, context: 'sync start');
    }),
  );
  return runtime;
});

/// Where the sync stands — `SyncStatus()` (off) on a device on its own.
///
/// WHAT IS SAID WHILE NOBODY LISTENS IS NOT LOST (app 1.4.6). Under the
/// sign-in screen ("Who is selling?") the app stands still, and Riverpod
/// pauses this stream with it — which is when a counter that was just
/// opened connects. Until 1.4.5 this was "yield the status, then follow the
/// changes": paused between the two, it began to follow only after somebody
/// had signed in, and the chip said "Connecting…" on a connected counter
/// until the main device had something new to say (a sale). Now the changes
/// are heard from the first moment, and whoever comes back is told where
/// the sync stands THEN — the last word, not everything in between.
final syncStatusProvider = StreamProvider<SyncStatus>((ref) {
  final runtime = ref.watch(syncRuntimeProvider);
  if (runtime == null) return Stream.value(const SyncStatus());
  late final StreamController<SyncStatus> out;
  var missed = false;
  void say() {
    if (out.isClosed) return;
    if (out.isPaused || !out.hasListener) {
      missed = true;
    } else {
      missed = false;
      out.add(runtime.status);
    }
  }

  out = StreamController<SyncStatus>(
    onListen: say,
    onResume: () {
      if (missed) say();
    },
  );
  final changes = runtime.changes.listen((_) => say(), onDone: out.close);
  ref.onDispose(() {
    unawaited(changes.cancel());
    unawaited(out.close());
  });
  return out.stream;
});

/// MAIN DEVICE: how many lines of the review list wait for the owner (the
/// badge). 0 on every other device.
final reviewCountProvider = FutureProvider<int>((ref) {
  if (!DeviceGate.isHub) return 0;
  return ReviewList(ref.watch(databaseProvider).db).count();
});

/// MAIN DEVICE: the lines that wait, newest first.
final reviewItemsProvider = FutureProvider<List<AuditEntry>>((ref) {
  if (!DeviceGate.isHub) return const <AuditEntry>[];
  return ReviewList(ref.watch(databaseProvider).db).items();
});

/// After a line was answered, or new ones may have come.
void refreshReview(ProviderContainer container) {
  container
    ..invalidate(reviewCountProvider)
    ..invalidate(reviewItemsProvider);
}

/// The Hub's runtime, where this device is the Hub and it runs.
final hubRuntimeProvider = Provider<HubRuntime?>((ref) {
  final runtime = ref.watch(syncRuntimeProvider);
  return runtime is _LateHub ? runtime.inner : null;
});

/// A client's runtime, where this device is one and it runs.
final clientRuntimeProvider = Provider<ClientRuntime?>((ref) {
  final runtime = ref.watch(syncRuntimeProvider);
  return runtime is _LateClient ? runtime.inner : null;
});

/// The devices of the shop (the Hub's list; a client holds a copy of it).
/// Read again whenever the Hub says the list may have changed.
final shopDevicesProvider = FutureProvider<List<ShopDevice>>((ref) {
  ref.watch(syncStatusProvider.select((s) => s.value?.revision ?? 0));
  return DeviceRepository(ref.watch(databaseProvider).db).devices();
});

/// What a CLIENT still holds for the main device, as its own database says.
class SyncUploads {
  const SyncUploads({required this.unsent, this.lastCompleteAt});

  /// What this phone made and the main device has not acknowledged.
  final PendingUploads unsent;

  /// When everything this phone had made was last on the main device; null
  /// = never yet.
  final DateTime? lastCompleteAt;
}

/// A CLIENT'S UPLOADS (app 1.4b), read from the database — not from the
/// running sync, which says nothing while it is not running — and read
/// again whenever the sync says something moved.
final syncUploadsProvider = FutureProvider.autoDispose<SyncUploads>((
  ref,
) async {
  ref.watch(
    syncStatusProvider.select((s) {
      final status = s.value;
      return (status?.pending, status?.phase, status?.lastSyncAt);
    }),
  );
  final db = ref.watch(databaseProvider).db;
  final unsent = await SyncRepository(db).pendingUploads();
  final at = await SyncStore(db).readInt(SyncStore.lastPushAt);
  return SyncUploads(
    unsent: unsent,
    lastCompleteAt: at > 0
        ? DateTime.fromMillisecondsSinceEpoch(at, isUtc: true)
        : null,
  );
});

/// The app's version is only known after a platform call: these wrappers
/// are the runtime from the first moment, and start the real one as soon
/// as the version is there.
class _LateHub extends _Late<HubRuntime> {
  _LateHub(super.build, super.version) : super(role: DeviceRole.hub);
}

class _LateClient extends _Late<ClientRuntime> {
  // A COUNTER'S FIRST MOMENTS (app 1.4.5): it is about to look for its main
  // device, and says so — not "not running", which the chip words as
  // "Offline" before anything was tried.
  _LateClient(super.build, super.version)
      : super(role: DeviceRole.client, first: SyncPhase.searching);
}

abstract class _Late<T extends SyncRuntime> extends SyncRuntime {
  _Late(
    this._build,
    this._version, {
    required DeviceRole role,
    SyncPhase first = SyncPhase.off,
  })  : _first = SyncStatus(role: role, phase: first),
        super(SyncStatus(role: role, phase: first));

  final T Function(String appVersion) _build;
  final Future<String> Function() _version;
  T? _inner;
  bool _stopping = false;
  final StreamController<SyncStatus> _out =
      StreamController<SyncStatus>.broadcast();
  StreamSubscription<SyncStatus>? _forward;

  /// What is said until the real runtime has said something itself.
  SyncStatus _first;
  bool _spoke = false;

  /// The real runtime once it was built.
  T? get inner => _inner;

  @override
  SyncStatus get status => _spoke ? _inner?.status ?? _first : _first;

  @override
  Stream<SyncStatus> get changes => _out.stream;

  @override
  bool get isStopped => _stopping;

  @override
  Future<void> start() async {
    try {
      final version = await _version();
      if (_stopping) return;
      final inner = _inner = _build(version);
      _forward = inner.changes.listen((status) {
        _spoke = true;
        _out.add(status);
      });
      await inner.start();
    } finally {
      // Started, or not: from here on it is what the runtime says — and
      // one that did not start says "not running".
      _spoke = true;
      _first = SyncStatus(role: _first.role);
      if (!_stopping && !_out.isClosed) _out.add(status);
    }
  }

  @override
  Future<void> stop() async {
    if (_stopping) return;
    _stopping = true;
    await _inner?.stop();
    await _forward?.cancel();
    await _out.close();
  }
}
