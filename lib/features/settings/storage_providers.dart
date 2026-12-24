import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../config/features.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/logging/error_log.dart';
import '../../core/platform/storage_space.dart';
import '../../core/providers.dart';
import '../../core/utils/date_ranges.dart';
import '../../core/utils/temp_files.dart';
import '../../data/repositories/archive_repository.dart';
import '../../data/repositories/maintenance_repository.dart';
import '../../data/repositories/schema14_followup.dart';
import '../../data/repositories/stock_levels.dart';
import '../../data/repositories/sync_repository.dart';
import '../../data/repositories/year_archive_repository.dart';
import '../../data/sync/archive_mirror.dart';
import '../year_archive/year_archive_providers.dart';
import '../archive/archive_providers.dart';
import '../customers/customers_providers.dart';
import '../invoice/invoice_output.dart';
import '../stock/stock_providers.dart';

final maintenanceRepositoryProvider = Provider<MaintenanceRepository>((ref) {
  final database = ref.watch(databaseProvider);
  return MaintenanceRepository(database.db, filePath: database.path);
});

/// How much storage is free where a directory lives, in bytes; null =
/// unknown (`freeStorageBytes`). Asked once, before the database file is
/// rewritten after schema 14. A test puts its own figure here.
final freeStorageBytesProvider =
    Provider<Future<int?> Function(String directory)>(
  (ref) => freeStorageBytes,
);

/// What Settings → About shows about storage.
class StorageStats {
  const StorageStats({required this.invoiceCount, required this.databaseBytes});

  final int invoiceCount;

  /// 0 when there is no file to measure (an in-memory database in tests).
  final int databaseBytes;
}

/// Re-read after any delete or VACUUM, so the figures in About are never the
/// ones from before the cleanup.
final storageStatsProvider = FutureProvider<StorageStats>((ref) async {
  final repository = ref.watch(maintenanceRepositoryProvider);
  return StorageStats(
    invoiceCount: await repository.invoiceCount(),
    databaseBytes: await repository.databaseSizeBytes(),
  );
});

/// Invoices that must be deleted at once before the file is rewritten.
///
/// A VACUUM costs a full copy of the database and the seller waits for it, so
/// it has to buy back real space. Below this many invoices the free pages are
/// a few hundred kilobytes that the next weeks of sales fill in again anyway.
const int vacuumInvoiceThreshold = 1000;

/// The longest retention the app accepts: a hundred years. A number beyond
/// it is a typo (or "never", which is the "keep everything" choice) — and a
/// huge one overflows the date arithmetic into a cutoff in the future.
const int maxRetentionDays = 36500;

/// A daily retention sweep that wants more than this many invoices AND more
/// than half of the archive is not believed (see [applyRetentionDaily]).
const int retentionSuspectCount = 100;

/// What housekeeping is doing right now.
enum HousekeepingPhase { idle, deleting, optimizing }

/// The single piece of state every cleanup shares — and the lock.
///
/// Anything but [HousekeepingPhase.idle] means a job owns the database: a
/// second delete, the retention sweep and a VACUUM all stand down rather
/// than interleave. That is what stopped the archive being cleared twice at
/// once when an impatient tap landed on "Delete" again.
class HousekeepingState {
  const HousekeepingState({
    this.phase = HousekeepingPhase.idle,
    this.done = 0,
    this.total = 0,
  });

  final HousekeepingPhase phase;

  /// Invoices deleted so far, and how many the job set out to delete.
  final int done;
  final int total;

  bool get busy => phase != HousekeepingPhase.idle;
  bool get deleting => phase == HousekeepingPhase.deleting;
  bool get optimizing => phase == HousekeepingPhase.optimizing;

  /// 0..1 for the progress bar, or null while the count is still unknown.
  double? get progress =>
      total <= 0 ? null : (done / total).clamp(0.0, 1.0).toDouble();

  @override
  bool operator ==(Object other) =>
      other is HousekeepingState &&
      other.phase == phase &&
      other.done == done &&
      other.total == total;

  @override
  int get hashCode => Object.hash(phase, done, total);
}

/// How a delete ended.
class DeleteOutcome {
  const DeleteOutcome({
    required this.deleted,
    required this.remaining,
    this.error,
    this.refused = false,
  });

  /// Another cleanup already owned the database; nothing was touched.
  const DeleteOutcome.refused()
      : deleted = 0,
        remaining = 0,
        error = null,
        refused = true;

  final int deleted;

  /// Invoices that still match the criteria. 0 on a clean finish.
  final int remaining;

  final Object? error;
  final bool refused;

  bool get complete => !refused && error == null && remaining == 0;
}

/// Runs the deletes that free space and the VACUUM that reclaims it.
///
/// Every cleanup in the app goes through here, which is what makes the lock
/// in [HousekeepingState] global. Deletes run in chunks so the screen can
/// show real progress and stay responsive; the SQL itself is executed by
/// sqflite on a native background thread, so it never blocks the UI isolate.
class HousekeepingController extends Notifier<HousekeepingState> {
  @override
  HousekeepingState build() => const HousekeepingState();

  MaintenanceRepository get _maintenance =>
      ref.read(maintenanceRepositoryProvider);

  ArchiveRepository get _archive => ref.read(archiveRepositoryProvider);

  /// What this device is in its shop (app 1.4.0), read from the database:
  /// a CLIENT never deletes invoices — not by hand and not by the
  /// retention setting (the Hub's sweep reaches it through the sync), and
  /// it archives nothing itself — it follows the main device's archive
  /// ([followArchive], app 1.4.3).
  Future<DeviceRole> _role() =>
      SyncRepository(ref.read(databaseProvider).db).role();

  /// Deletes every invoice matching [filter] — a date range, or no bounds at
  /// all for the whole archive — in chunks, reporting progress as it goes.
  ///
  /// The criteria are the archive's own, so the number the confirmation
  /// showed is the number that goes; the ids a screen has loaded never come
  /// into it. The loop ends only when nothing matches any more, and a final
  /// count says so, so a big clear can never stop half way in silence.
  Future<DeleteOutcome> deleteMatching(ArchiveFilter filter) async {
    if (state.busy) return const DeleteOutcome.refused();
    // Claimed synchronously, BEFORE the first await: two taps in the same
    // frame cannot both get past the check above.
    state = const HousekeepingState(phase: HousekeepingPhase.deleting);

    var deleted = 0;
    var remaining = 0;
    Object? failure;
    try {
      final total = await _archive.countMatching(filter);
      _publish(done: 0, total: total);
      while (true) {
        final gone = await _archive.deleteMatchingChunk(filter);
        if (gone == 0) break;
        deleted += gone;
        _publish(done: deleted, total: total);
        // Hand the frame back between chunks so the progress bar actually
        // moves and a tap on the barrier is not queued up for minutes.
        await Future<void>.delayed(Duration.zero);
        if (!ref.mounted) break;
      }
      remaining = await _archive.countMatching(filter);
    } on Object catch (error) {
      failure = error;
      // Each chunk was its own transaction, so what is left is consistent;
      // say how much of it there is.
      try {
        remaining = await _archive.countMatching(filter);
      } on Object {
        remaining = -1;
      }
    }

    // The lock is released before the VACUUM, which takes it again as
    // [HousekeepingPhase.optimizing] — a different indicator, and one the
    // seller may walk away from.
    _idle();
    _refresh();
    if (failure == null && deleted > vacuumInvoiceThreshold) {
      // The rewrite needs room for a second copy of the file. On a phone
      // that is nearly full it fails — and that must not turn a delete that
      // DID happen into an error: the space is simply reclaimed later.
      try {
        await vacuum();
      } on Object catch (error, stack) {
        reportError(error, stack, context: 'vacuum after delete');
      }
    }
    return DeleteOutcome(
      deleted: deleted,
      remaining: remaining,
      error: failure,
    );
  }

  /// Applies the `auto_delete_days` retention setting ('0' = keep
  /// everything) and returns how many invoices it dropped. Chunked and
  /// locked exactly like a manual delete.
  Future<int> applyRetention({DateTime? now}) async {
    final days = await ref
        .read(settingsRepositoryProvider)
        .getInt(SettingsKeys.autoDeleteDays);
    final cutoff = await retentionCutoff(days, now: now);
    if (cutoff == null) return 0;
    // The retention period is the shop's; its sweep is the Hub's (1.4a).
    if (await _role() == DeviceRole.client) return 0;
    final outcome = await deleteMatching(ArchiveFilter(to: cutoff));
    return outcome.deleted;
  }

  /// Invoices before this moment are what "auto-delete after [days] days"
  /// removes; null = nothing.
  ///
  /// THE PHONE'S CLOCK IS NOT TRUSTED ALONE. An offline phone has no network
  /// time: after a flat battery it may show a date a year ahead, and "older
  /// than 90 days" would then be the whole archive. So the days are counted
  /// back from the EARLIER of now and the newest invoice — a clock that is
  /// ahead deletes nothing extra, and the newest [days] days of sales always
  /// survive. For a shop that sells every day the two are the same moment.
  Future<DateTime?> retentionCutoff(int days, {DateTime? now}) async {
    if (days <= 0 || days > maxRetentionDays) return null;
    final newest = await _archive.newestInvoiceAt();
    if (newest == null) return null;
    final moment = now ?? DateTime.now();
    final reference = newest.isBefore(moment) ? newest : moment;
    return reference.subtract(Duration(days: days));
  }

  /// [applyRetention], but at most once a calendar day, and it announces
  /// what it dropped — once, at the end.
  ///
  /// Called from [runOnAppStart]. A shop that opens the app twenty times a
  /// day must not pay for twenty sweeps, and the seller gets ONE notice on
  /// the first launch of the day rather than one per launch.
  ///
  /// The day is stamped BEFORE the delete: if the delete fails halfway the
  /// invoices simply stay until tomorrow, which is the safe direction.
  Future<int> applyRetentionDaily({DateTime? now}) async {
    // Checked before the day is stamped: a sweep that never ran because a
    // manual delete held the lock must still be free to run later today.
    if (state.busy) return 0;
    final settings = ref.read(settingsRepositoryProvider);
    if (await settings.getInt(SettingsKeys.autoDeleteDays) <= 0) return 0;
    // SEVERAL DEVICES (1.4a): a client never deletes invoices. The shop's
    // retention sweep runs on the Hub, and what it removes there goes from
    // this device with the sync. Nothing is stamped, counted or deleted.
    if (await _role() == DeviceRole.client) return 0;
    final moment = now ?? DateTime.now();
    final last = await settings.getInt(SettingsKeys.autoDeleteLastRunAt);
    if (last > 0 &&
        startOfDay(DateTime.fromMillisecondsSinceEpoch(last)) ==
            startOfDay(moment)) {
      return 0;
    }
    await settings.setInt(
      SettingsKeys.autoDeleteLastRunAt,
      moment.millisecondsSinceEpoch,
    );
    // A DAILY sweep removes about one day of invoices. One that would take
    // most of the archive at once means the dates cannot be right (the
    // clock was ahead while the shop was selling): nothing is deleted, and
    // the invoices stay until the shop sets auto-delete again in Settings,
    // where the number is shown and confirmed.
    final days = await settings.getInt(SettingsKeys.autoDeleteDays);
    final cutoff = await retentionCutoff(days, now: moment);
    if (cutoff == null) return 0;
    final doomed = await _archive.countMatching(ArchiveFilter(to: cutoff));
    if (doomed > retentionSuspectCount) {
      final all = await _archive.countMatching(const ArchiveFilter());
      if (doomed * 2 > all) {
        reportError(
          StateError('retention sweep skipped: $doomed of $all invoices'),
          null,
          context: 'retention',
        );
        return 0;
      }
    }
    final deleted = await applyRetention(now: moment);
    if (deleted > 0 && ref.mounted) {
      ref.read(retentionNoticeProvider.notifier).report(deleted);
    }
    return deleted;
  }

  /// ARCHIVING A YEAR (app 1.2.0): removes the invoices of [run] — whose
  /// archive file is written, checked and saved — chunk by chunk, locked
  /// and reported like a delete. Each chunk adds what it came to to
  /// `archived_days` in the transaction that deletes it
  /// (`YearArchiveRepository.removeChunk`), so the statistics read the same
  /// at every moment. A run cut short stays pending: [continueArchive].
  Future<DeleteOutcome> removeArchived(ArchiveRun run) async {
    if (state.busy) return const DeleteOutcome.refused();
    state = const HousekeepingState(phase: HousekeepingPhase.deleting);
    final result = await removeArchivedInvoices(
      ref.read(yearArchiveRepositoryProvider),
      run,
      publish: (done, total) => _publish(done: done, total: total),
      alive: () => ref.mounted,
      clock: ref.read(clockProvider),
    );
    _idle();
    _refresh();
    if (!ref.mounted) {
      return DeleteOutcome(
        deleted: result.deleted,
        remaining: result.remaining,
        error: result.error,
      );
    }
    ref
      ..invalidate(archivableYearsProvider)
      ..invalidate(archiveRunsProvider)
      ..invalidate(pendingArchiveProvider);
    if (result.error == null &&
        result.remaining == 0 &&
        run.invoiceCount > vacuumInvoiceThreshold) {
      try {
        await vacuum();
      } on Object catch (error, stack) {
        reportError(error, stack, context: 'vacuum after archive');
      }
    }
    return DeleteOutcome(
      deleted: result.deleted,
      remaining: result.remaining,
      error: result.error,
    );
  }

  /// Carries on with an archive whose removal was cut short (the app was
  /// closed half way). Its file exists: nothing is exported again. Null
  /// when there is none, or another cleanup owns the database.
  Future<DeleteOutcome?> continueArchive() async {
    if (state.busy) return null;
    // A COUNTER (app 1.4.3) archives nothing itself: it follows the main
    // device's finished runs ([followArchive]).
    // A MAIN DEVICE THAT WAS A COUNTER goes on with a year the one before it
    // had finished (app 2.0.7); there is nothing to follow on any other.
    final role = await _role();
    await followArchive();
    if (role == DeviceRole.client) return null;
    final run = await ref.read(yearArchiveRepositoryProvider).pendingRun();
    if (run == null || state.busy) return null;
    return removeArchived(run);
  }

  /// A COUNTER FOLLOWS THE MAIN DEVICE'S ARCHIVE (app 1.4.3,
  /// `ArchiveMirror`): once a run is complete and this device has taken
  /// everything the main device has, its own copy of that period's invoices
  /// goes, chunk by chunk — each chunk its own short transaction (a sale
  /// waits a moment at most), with the triggers standing still, never an
  /// invoice it has not sent. Cut short, it goes on at the next start or
  /// the next sync. Returns how many invoices went; 0 when there was
  /// nothing to do or another cleanup owns the database.
  Future<int> followArchive() async {
    if (state.busy) return 0;
    final mirror = ArchiveMirror(ref.read(databaseProvider).db);
    if (!await mirror.hasWork() || state.busy) return 0;
    state = const HousekeepingState(phase: HousekeepingPhase.deleting);
    var removed = 0;
    try {
      removed = (await mirror.run(
        alive: () => ref.mounted,
        publish: (done) => _publish(done: done, total: 0),
      ))
          .removed;
    } on Object catch (error, stack) {
      // Each chunk was its own transaction: what is left goes next time.
      reportError(error, stack, context: 'archive follow');
    } finally {
      _idle();
    }
    if (removed > 0 && ref.mounted) {
      _refresh();
      ref
        ..invalidate(archivableYearsProvider)
        ..invalidate(archiveRunsProvider)
        ..invalidate(pendingArchiveProvider);
    }
    return removed;
  }

  /// Rewrites the database file, with the indicator up while it runs. Stands
  /// down if another cleanup owns the database.
  Future<void> vacuum() async {
    if (state.busy) return;
    state = const HousekeepingState(phase: HousekeepingPhase.optimizing);
    try {
      await _maintenance.vacuum();
    } finally {
      _idle();
      _refresh();
    }
  }

  /// Housekeeping done once per launch, off the first frame: retention
  /// cleanup and the share files left in the cache by earlier sessions.
  ///
  /// Neither one may ever take the app down with it, so each is tried on its
  /// own and a failure is simply left for the next launch.
  Future<void> runOnAppStart() async {
    try {
      // An archive cut short goes on first — before the retention sweep,
      // which would delete its invoices without keeping their totals.
      await continueArchive();
    } on Object {
      // It stays pending: the next launch, or the archive page, goes on.
    }
    try {
      // The decrypted copy of an archive file never outlives its session.
      await ref.read(yearArchiveServiceProvider).sweep();
    } on Object {
      // No temporary directory on this platform (or in a widget test).
    }
    try {
      await applyRetentionDaily();
    } on Object {
      // A locked or half-upgraded database: the archive keeps its invoices.
    }
    try {
      await pruneOldFiles(
        await ref.read(outputDirectoryProvider)(),
        maxAge: shareFileMaxAge,
      );
    } on Object {
      // No cache directory on this platform (or in a widget test).
    }
    try {
      await compactChangeLog();
    } on Object {
      // A locked database: the log is cut at the next launch.
    }
    await checkStockDaily();
    await afterSchema14();
  }

  /// THE STOCK NUMBERS, CHECKED ONCE A DAY (app 2.0.0, design §5.2): every
  /// number must be the sum of its movements; one that is not is put right,
  /// in small steps, so that a sale never waits for it. Nothing is read in a
  /// shop that keeps no stock. Null = not due. Never throws.
  Future<StockCheck?> checkStockDaily({DateTime? now}) async {
    if (!featureOn(Feature.inventory)) return null;
    try {
      final settings = ref.read(settingsRepositoryProvider);
      final moment = now ?? DateTime.now();
      final last = await settings.getInt(SettingsKeys.stockCheckedAt);
      if (last > 0 &&
          startOfDay(DateTime.fromMillisecondsSinceEpoch(last)) ==
              startOfDay(moment)) {
        return null;
      }
      await settings.setInt(
        SettingsKeys.stockCheckedAt,
        moment.millisecondsSinceEpoch,
      );
      final database = ref.read(databaseProvider).db;
      final check = await StockLevels.check(database);
      if (check.wrong > 0 || check.countFixes > 0) {
        reportError(
          StateError('stock: ${check.wrong} numbers put right, '
              '${check.countFixes} counts corrected'),
          StackTrace.current,
          context: 'stock check',
        );
        if (ref.mounted) {
          ref
            ..invalidate(stockListProvider)
            ..invalidate(stockLowCountProvider);
        }
      }
      return check;
    } on Object catch (error, stack) {
      reportError(error, stack, context: 'stock check');
      return null;
    }
  }

  /// WHAT SCHEMA 14 LEFT TO DO ONCE THE DATABASE IS OPEN (app 1.4.1;
  /// `Schema14Followup`) — each once per database, most starts two one-row
  /// reads:
  /// - the links that point at a wrong row are cleared, on a database app
  ///   1.4.0 had already migrated (one line in the audit log says how
  ///   many);
  /// - the file is rewritten, smaller, when the phone has free storage of
  ///   at least twice the database — with the same pill as any VACUUM. With
  ///   less room it is left to the VACUUM that follows a big delete.
  ///
  /// Never throws: neither may take the app down, and what could not be
  /// decided is asked again at the next start.
  Future<Schema14Vacuum?> afterSchema14() async {
    final database = ref.read(databaseProvider);
    final followup = Schema14Followup(database.db);
    try {
      await followup.repairLinksOnce();
    } on Object catch (error, stack) {
      reportError(error, stack, context: 'schema 14 links');
    }
    if (!ref.mounted) return null;
    final freeBytes = ref.read(freeStorageBytesProvider);
    final maintenance = _maintenance;
    return followup.vacuumOnce(
      databaseBytes: maintenance.databaseSizeBytes,
      freeBytes: () => freeBytes(p.dirname(database.path)),
      vacuum: () async {
        // Another cleanup owns the database: asked again at the next start.
        if (!ref.mounted || state.busy) return false;
        await vacuum();
        return true;
      },
    );
  }

  /// KEEPS THE CHANGE LOG SMALL (app 1.3.0; the groundwork of the sync):
  /// one line per row, nothing older than `SyncRepository.keepFor`, never
  /// more than `SyncRepository.maxLines`. No screen shows it and nothing
  /// waits for it — most launches there is nothing due and it reads three
  /// rows. Returns how many lines went.
  Future<int> compactChangeLog({DateTime? now}) => ref
      .read(databaseProvider)
      .db
      .transaction((txn) => SyncRepository(txn).compactIfDue(now: now));

  void _publish({required int done, required int total}) {
    // The container can be torn down mid-job (the app closing).
    if (!ref.mounted) return;
    state = HousekeepingState(
      phase: HousekeepingPhase.deleting,
      done: done,
      total: total,
    );
  }

  void _idle() {
    if (ref.mounted) state = const HousekeepingState();
  }

  /// Everything that counts invoices is now wrong: the archive page, its
  /// summary line and the storage figures in About.
  void _refresh() {
    if (!ref.mounted) return;
    ref
      ..invalidate(storageStatsProvider)
      ..invalidate(archiveListProvider)
      ..invalidate(archiveRangeSummaryProvider)
      // A customer's purchase history and totals are read from the invoices
      // that are still there.
      ..invalidate(customerHistoryProvider)
      ..invalidate(customerTotalsProvider);
  }
}

final housekeepingProvider =
    NotifierProvider<HousekeepingController, HousekeepingState>(
  HousekeepingController.new,
);

/// [HousekeepingController.continueArchive] from outside a widget (after a
/// sync brought rows the archive may be waiting for). Never throws.
Future<void> continueArchiveOf(ProviderContainer container) async {
  try {
    await container.read(housekeepingProvider.notifier).continueArchive();
  } on Object {
    // The scope is going away, or the database is busy: next time.
  }
}

/// [HousekeepingController.followArchive] from outside a widget (the sync,
/// when a counter has caught up). Never throws.
Future<void> followArchiveOf(ProviderContainer container) async {
  try {
    await container.read(housekeepingProvider.notifier).followArchive();
  } on Object {
    // The scope is going away; the next start or sync goes on.
  }
}

/// Whether [HousekeepingController.runOnAppStart] runs when the app's first
/// frame is up. Overridden to true in `main()`; false everywhere else so a
/// widget test is never surprised by a delete or a file sweep it did not ask
/// for.
final housekeepingOnStartProvider = Provider<bool>((ref) => false);

/// How many invoices the last retention sweep deleted, until the notice has
/// been shown.
///
/// Null means "nothing to say". The sweep runs before any screen is up and
/// outlives whatever screen is, so the count waits in a provider instead of
/// being pushed at a widget that may not exist yet.
class RetentionNoticeNotifier extends Notifier<int?> {
  @override
  int? build() => null;

  void report(int deleted) => state = deleted;

  /// Called by the notice once the seller has seen (or dismissed) it.
  void clear() => state = null;
}

final retentionNoticeProvider =
    NotifierProvider<RetentionNoticeNotifier, int?>(
  RetentionNoticeNotifier.new,
);

/// The `auto_delete_days` retention setting. 0 is off.
final retentionDaysProvider = FutureProvider<int>(
  (ref) => ref
      .watch(settingsRepositoryProvider)
      .getInt(SettingsKeys.autoDeleteDays),
);
