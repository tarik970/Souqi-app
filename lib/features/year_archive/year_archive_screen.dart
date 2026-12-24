import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/backup/archive_file.dart';
import '../../core/backup/backup_crypto.dart';
import '../../core/format/region_format.dart';
import '../../core/logging/error_log.dart';
import '../../core/money/money_format.dart';
import '../../core/platform/native_bridge.dart';
import '../../core/platform/report_platform.dart';
import '../../core/providers.dart';
import '../../core/utils/date_ranges.dart';
import '../../core/widgets/load_error_view.dart';
import '../../data/backup/year_archive_service.dart';
import '../../data/repositories/sync_repository.dart';
import '../../data/repositories/year_archive_repository.dart';
import '../../l10n/generated/app_localizations.dart';
import '../backup/backup_dialogs.dart';
import '../backup/backup_providers.dart';
import '../customers/customers_providers.dart';
import '../debts/debt_providers.dart';
import '../debts/report/report_providers.dart';
import '../debts/report/report_settings.dart';
import '../invoice/invoice_providers.dart';
import '../security/audit_providers.dart';
import '../security/pin_dialogs.dart';
import '../settings/storage_providers.dart';
import '../stats/stats_providers.dart';
import '../users/authorize.dart';
import 'archive_sync_widgets.dart';
import 'archive_viewer_screen.dart';
import 'year_archive_dialogs.dart';
import 'year_archive_providers.dart';

/// Settings → Archive → "Archive old years". Part of the license feature
/// "backup"; not offered while the app shows its demo data.
class YearArchiveSettingsTile extends ConsumerWidget {
  const YearArchiveSettingsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    if (!featureOn(Feature.backup) || ref.watch(demoModeProvider)) {
      return const SizedBox.shrink();
    }
    return ListTile(
      key: const ValueKey('setting-year-archive'),
      leading: const Icon(Icons.inventory_2_outlined),
      title: Text(l10n.archiveYearTitle),
      subtitle: Text(l10n.archiveYearTileHint),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const YearArchiveScreen()),
      ),
    );
  }
}

/// "2025-03-01 – 2025-06-30": the name of a period that is no calendar
/// year, as it is kept with the archive (the same on every phone).
String archiveRangeLabel(DateTime from, DateTime to) {
  String two(int v) => v.toString().padLeft(2, '0');
  String day(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';
  final last = to.subtract(const Duration(days: 1));
  return '${day(from)} – ${day(last)}';
}

/// ARCHIVE OLD YEARS: choose a past year (or a period), and its invoices —
/// with their returns — are written to an encrypted file, the file is read
/// back, saved, and only then are they removed from the phone. From here
/// too: open an archive file, read-only.
///
/// THE ORDER IS THE SAFETY: confirm → PIN → password → the file is written
/// and READ BACK → the file is SAVED where it stays → the run is recorded →
/// the invoices are removed in chunks. Whatever fails before the run is
/// recorded leaves the shop exactly as it was; whatever stops after it is
/// continued — on the next start, or when this page is opened.
class YearArchiveScreen extends ConsumerStatefulWidget {
  const YearArchiveScreen({super.key});

  @override
  ConsumerState<YearArchiveScreen> createState() => _YearArchiveScreenState();
}

class _YearArchiveScreenState extends ConsumerState<YearArchiveScreen> {
  bool _busy = false;

  ProviderContainer get _container =>
      ProviderScope.containerOf(context, listen: false);

  @override
  void initState() {
    super.initState();
    // An archive that was cut short goes on as soon as the page is up.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _continuePending(announce: false);
    });
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _message(String title, String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => BackupMessageDialog(title: title, message: message),
    );
  }

  /// Everything that showed the removed invoices, or counts them.
  void _refresh(ProviderContainer container) {
    refreshYearArchive(container);
    // The debts of the archived invoices stay; their link to the invoice
    // is gone, and the ledger on screen should say so.
    refreshDebtData(container);
    container
      ..invalidate(auditLogProvider)
      // The same figures, now marked "archived".
      ..invalidate(statsReportProvider);
  }

  String _refusalText(AppLocalizations l10n, ArchiveRefusal reason,
      {required DateTime boundary, required String locale}) =>
      switch (reason) {
        ArchiveRefusal.currentYear => l10n.archiveYearRefusedCurrent(
            shortDateFormat(locale).format(boundary),
          ),
        ArchiveRefusal.empty => l10n.archiveYearRefusedEmpty,
        ArchiveRefusal.runPending => l10n.archiveYearRefusedPending,
        ArchiveRefusal.changed => l10n.archiveYearRefusedChanged,
        ArchiveRefusal.stocktakeOpen => l10n.archiveYearRefusedStocktake,
      };

  // ---- Archive a period --------------------------------------------------

  Future<void> _pickPeriod() async {
    final container = _container;
    final repository = container.read(yearArchiveRepositoryProvider);
    final now = container.read(clockProvider)();
    final boundary = await repository.boundary(now: now);
    if (!mounted) return;
    // The last day that can be archived: the one before this year starts.
    final lastDay = boundary.subtract(const Duration(days: 1));
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: lastDay,
      initialDateRange: DateTimeRange(
        start: DateTime(lastDay.year),
        end: lastDay,
      ),
    );
    if (picked == null || !mounted) return;
    final from = startOfDay(picked.start);
    final to = DateTime(picked.end.year, picked.end.month, picked.end.day + 1);
    final wholeYear = from == DateTime(from.year) && to == DateTime(from.year + 1);
    await _archive(
      from: from,
      to: to,
      label: wholeYear ? '${from.year}' : archiveRangeLabel(from, to),
    );
  }

  Future<void> _archive({
    required DateTime from,
    required DateTime to,
    required String label,
  }) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final container = _container;
    final locale = container.read(appLocaleProvider).languageCode;
    final repository = container.read(yearArchiveRepositoryProvider);
    final clock = container.read(clockProvider);

    // 0. SEVERAL DEVICES (1.4.3): a counter archives nothing itself (the
    // repository refuses, `PairedDeviceException`) — it follows the main
    // device's archive. Said before a file is made.
    if (await SyncRepository(container.read(databaseProvider).db).role() ==
        DeviceRole.client) {
      await _message(l10n.archiveYearTitle, l10n.archCounterNotice);
      return;
    }

    // 1. May it be archived at all? (The repository asks again, inside the
    // transaction that records the run.)
    final refusal = await repository.refusalOf(from, to, now: clock());
    if (refusal != null) {
      final boundary = await repository.boundary(now: clock());
      await _message(
        l10n.archiveYearTitle,
        _refusalText(l10n, refusal, boundary: boundary, locale: locale),
      );
      return;
    }
    // 1b. THE MAIN DEVICE OF SEVERAL (1.4.3): the devices that may still
    // hold sales of the period are named, and the owner decides.
    final behind = await repository.devicesBehind(to);
    if (behind.isNotEmpty) {
      if (!mounted) return;
      final anyway = await showDialog<bool>(
        context: context,
        builder: (_) =>
            ArchiveDevicesBehindDialog(year: label, devices: behind),
      );
      if (anyway != true || !mounted) return;
    }
    final facts = await repository.facts(from, to);
    final base = await container.read(baseCurrencyProvider.future);
    if (!mounted) return;

    // 2. Said in full, ticked, and behind the PIN when one is set.
    final sure = await showDialog<bool>(
      context: context,
      builder: (_) => ArchiveYearConfirmDialog(
        label: label,
        facts: facts,
        baseCode: base.code,
        baseDecimals: base.decimalPlaces,
      ),
    );
    if (sure != true || !mounted) return;
    if (!await requirePinIfSet(context, reason: l10n.archiveYearPinReason, permission: Permission.deleteInvoices)) {
      return;
    }
    if (!mounted) return;

    // 3. The password, twice.
    final password = await showDialog<String>(
      context: context,
      builder: (_) => const ArchivePasswordDialog(),
    );
    if (password == null || !mounted) return;

    // 4. Where the file stays.
    final report = await container.read(debtReportSettingsProvider.future);
    if (!mounted) return;
    var destination = ArchiveDestination.phone;
    if (!report.usesDownloads) {
      final chosen = await showModalBottomSheet<ArchiveDestination>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => ArchiveDestinationSheet(
          folderName: (report.folderName?.isNotEmpty ?? false)
              ? report.folderName!
              : l10n.debtReportFolderLabel,
        ),
      );
      if (chosen == null || !mounted) return;
      destination = chosen;
    }

    setState(() => _busy = true);
    try {
      // 5. Written, and READ BACK with the password before anything else.
      final CreatedArchiveFile created;
      try {
        created = await runWithProgress(
          context,
          l10n.archiveYearWriting,
          () => _write(container, from: from, to: to, label: label,
              password: password),
        );
      } on ArchiveVerifyFailedException catch (error, stack) {
        reportError(error, stack, context: 'archive verify');
        await _message(l10n.archiveYearTitle, l10n.archiveYearVerifyFailed);
        return;
      } on Object catch (error, stack) {
        reportError(error, stack, context: 'archive write');
        await _message(l10n.archiveYearTitle, l10n.archiveYearWriteFailed);
        return;
      }

      // 6. Saved where it stays. Not saved = nothing is removed.
      final where = await _deliver(container, created, destination, report);
      if (where == null) return;

      // 7. The run is recorded — unless the period changed meanwhile.
      final ArchiveRun run;
      try {
        run = await repository.begin(
          from: from,
          to: to,
          label: label,
          fileName: created.name,
          exported: created.facts,
          now: clock(),
        );
      } on ArchiveRefusedException catch (e) {
        final boundary = await repository.boundary(now: clock());
        await _message(
          l10n.archiveYearTitle,
          _refusalText(l10n, e.reason, boundary: boundary, locale: locale),
        );
        return;
      }

      // 8. Its invoices go, chunk by chunk.
      final outcome = await _remove(container, run);
      if (!outcome.complete) {
        await _message(
          l10n.archiveYearTitle,
          outcome.refused
              ? l10n.housekeepingBusy
              // Left alone for a device that is correcting them (1.4.3).
              : outcome.error == null && outcome.remaining > 0
                  ? l10n.archWaitsCorrection(
                      localizeDigits('${outcome.remaining}', locale))
                  : l10n.archiveYearRemoveFailed,
        );
        return;
      }
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => ArchiveYearDoneDialog(
          label: label,
          invoices: run.invoiceCount,
          fileName: created.name,
          savedTo: where,
          onShare: () => _share(container, created.path),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Writes the archive file into the app's own folder and reads it back.
  static Future<CreatedArchiveFile> _write(
    ProviderContainer container, {
    required DateTime from,
    required DateTime to,
    required String label,
    required String password,
  }) async {
    final service = container.read(yearArchiveServiceProvider);
    final database = container.read(databaseProvider);
    final iterations = container.read(backupIterationsProvider);
    final workDir = container.read(archiveWorkDirProvider);
    final appVersion = container.read(appVersionProvider);
    final now = container.read(clockProvider)();

    final key = await newBackupKey(password, iterations: iterations);
    final out = Directory(
      p.join((await workDir()).path, 'out-${now.microsecondsSinceEpoch}'),
    );
    await out.create(recursive: true);
    final created = await service.export(
      database.db,
      from: from,
      to: to,
      label: label,
      key: key,
      appVersion: await appVersion(),
      outPath: p.join(out.path, archiveFileName(from, to)),
    );
    await service.verify(created, key: key);
    return created;
  }

  /// Where the file was saved, or null when it could not be (said already).
  Future<String?> _deliver(
    ProviderContainer container,
    CreatedArchiveFile created,
    ArchiveDestination destination,
    DebtReportSettings report,
  ) async {
    final l10n = AppLocalizations.of(context);
    final bridge = container.read(nativeBridgeProvider);
    try {
      switch (destination) {
        case ArchiveDestination.phone:
          return await bridge.saveToDownloads(
            filePath: created.path,
            fileName: created.name,
            mimeType: archiveFileMimeType,
            subfolder: archiveDownloadsFolder,
          );
        case ArchiveDestination.folder:
          return await container.read(reportPlatformProvider).writeFile(
                ReportDestination.folder(report.folderUri!),
                name: created.name,
                sourcePath: created.path,
                mimeType: archiveFileMimeType,
              );
      }
    } on ReportDestinationUnavailable {
      await _message(l10n.archiveYearTitle, l10n.backupFolderUnavailable);
    } on OutputException catch (e) {
      await _message(
        l10n.archiveYearTitle,
        e.failure == OutputFailure.storagePermissionDenied
            ? l10n.backupStorageDenied
            : l10n.archiveYearSaveFailed,
      );
    } on Object catch (error, stack) {
      reportError(error, stack, context: 'archive deliver');
      await _message(l10n.archiveYearTitle, l10n.archiveYearSaveFailed);
    }
    return null;
  }

  Future<void> _share(ProviderContainer container, String path) async {
    final l10n = AppLocalizations.of(context);
    try {
      await container.read(nativeBridgeProvider).shareFile(
            filePath: path,
            mimeType: archiveFileMimeType,
          );
    } on Object catch (error, stack) {
      reportError(error, stack, context: 'archive share');
      _say(l10n.archiveYearSaveFailed);
    }
  }

  /// Removes the invoices of [run] behind the progress dialog.
  Future<DeleteOutcome> _remove(
    ProviderContainer container,
    ArchiveRun run,
  ) async {
    // Blocking and un-dismissable: it closes itself when the job leaves
    // the deleting phase.
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ArchiveRemovingDialog(label: run.label),
    );
    final outcome =
        await container.read(housekeepingProvider.notifier).removeArchived(run);
    _refresh(container);
    return outcome;
  }

  /// Goes on with an archive that was cut short. With [announce], says how
  /// it ended; on opening the page it only does the work.
  Future<void> _continuePending({required bool announce}) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final container = _container;
    final run =
        await container.read(yearArchiveRepositoryProvider).pendingRun();
    if (run == null || !mounted || _busy) return;
    // A COUNTER does not go on with the main device's run (1.4.3): it
    // follows a finished one by itself (`followArchive`).
    if (await SyncRepository(container.read(databaseProvider).db).role() ==
        DeviceRole.client) {
      if (announce) await _message(l10n.archiveYearTitle, l10n.archCounterNotice);
      return;
    }
    if (!mounted || _busy) return;
    if (container.read(housekeepingProvider).busy) {
      if (announce) _say(l10n.housekeepingBusy);
      return;
    }
    setState(() => _busy = true);
    try {
      final outcome = await _remove(container, run);
      if (!announce && outcome.complete) return;
      _say(
        outcome.complete
            ? l10n.archiveYearDoneTitle(
                localizeDigits(
                  run.label,
                  container.read(appLocaleProvider).languageCode,
                ),
              )
            : outcome.refused
                ? l10n.housekeepingBusy
                : outcome.error == null && outcome.remaining > 0
                    ? l10n.archWaitsCorrection(localizeDigits(
                        '${outcome.remaining}',
                        container.read(appLocaleProvider).languageCode,
                      ))
                    : l10n.archiveYearRemoveFailed,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---- Open an archive file ------------------------------------------------

  Future<void> _open() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final container = _container;
    final bridge = container.read(nativeBridgeProvider);
    final service = container.read(yearArchiveServiceProvider);
    // PERMISSIONS (app 1.3.0): an archive file is "backup, restore, archive
    // files".
    if (!await authorize(context, Permission.backupRestore)) return;
    if (!mounted) return;
    final PickedFile? picked;
    try {
      picked = await bridge.pickFile();
    } on Object {
      _say(l10n.restorePickFailed);
      return;
    }
    if (picked == null || !mounted) return;

    setState(() => _busy = true);
    ExtractedArchiveFile? extracted;
    try {
      try {
        extracted = await runWithProgress(
          context,
          l10n.restoreChecking,
          () => service.inspect(picked!.path),
        );
      } on NewerArchiveFileException catch (e) {
        await _message(
          l10n.archiveFileNewerTitle,
          l10n.archiveFileNewerText(e.appVersion ?? '?'),
        );
        return;
      } on Object {
        await _message(l10n.archiveFileCorruptTitle, l10n.archiveFileCorruptText);
        return;
      }
      if (!mounted) return;

      final opened = await showDialog<Object>(
        context: context,
        builder: (_) => ArchiveUnlockDialog(
          manifest: extracted!.manifest,
          unlock: (password) => service.open(extracted!, password),
        ),
      );
      if (opened is NewerArchiveFileException) {
        await _message(
          l10n.archiveFileNewerTitle,
          l10n.archiveFileNewerText(opened.appVersion ?? '?'),
        );
        return;
      }
      if (opened is CorruptArchiveFileException) {
        await _message(l10n.archiveFileCorruptTitle, l10n.archiveFileCorruptText);
        return;
      }
      if (opened is! OpenedArchiveFile) return;
      if (!mounted) {
        await opened.close();
        return;
      }
      // The viewer closes the archive — and deletes its decrypted copy —
      // when it is left.
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ArchiveViewerScreen(opened: opened),
        ),
      );
      await opened.close();
    } finally {
      await extracted?.discard();
      // The copy the file picker made in the app's cache.
      try {
        await File(picked.path).delete();
      } on FileSystemException {
        // Gone already, or swept with the cache.
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---- The page ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final years = ref.watch(archivableYearsProvider);
    final runs = ref.watch(archiveRunsProvider).value ?? const <ArchiveRun>[];
    final pending = ref.watch(pendingArchiveProvider).value;
    final base = ref.watch(baseCurrencyProvider).value;
    final housekeeping = ref.watch(housekeepingProvider);
    final idle = !_busy && !housekeeping.busy;
    // SEVERAL DEVICES (1.4.3): a COUNTER archives nothing itself
    // (`PairedDeviceException`) — it follows the main device's archive. Said
    // at the top of the page and the choices greyed, BEFORE a year is
    // tapped; an archive file can still be opened and read. The main device
    // archives as a device on its own does.
    final shared = DeviceGate.isClient;

    String n(int value) => formatMinor(value, decimals: 0, locale: locale);
    String amount(int minor) => archiveBaseAmount(
          minor,
          code: base?.code ?? '',
          decimals: base?.decimalPlaces ?? 0,
          locale: locale,
        );
    Widget header(String text) => Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 4),
          child: Text(
            text,
            style: theme.textTheme.titleSmall
                ?.copyWith(color: theme.colorScheme.primary),
          ),
        );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.archiveYearTitle)),
      body: ListView(
        key: const ValueKey('year-archive-screen'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Text(l10n.archiveYearIntro),
          ),
          if (shared)
            Card(
              key: const ValueKey('archive-year-paired'),
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              color: theme.colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.phonelink_lock_outlined,
                      size: 20,
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        l10n.archCounterNotice,
                        style: TextStyle(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (pending != null)
            Card(
              key: const ValueKey('archive-year-pending'),
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.archiveYearPendingTitle,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: theme.colorScheme.onErrorContainer,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.archiveYearPendingText(
                        pending.left,
                        localizeDigits(pending.run.label, locale),
                        n(pending.left),
                      ),
                      style: TextStyle(
                        color: theme.colorScheme.onErrorContainer,
                      ),
                    ),
                    const SizedBox(height: 8),
                    FilledButton(
                      key: const ValueKey('archive-year-continue'),
                      onPressed: idle && !shared
                          ? () => _continuePending(announce: true)
                          : null,
                      child: Text(l10n.archiveYearPendingContinue),
                    ),
                  ],
                ),
              ),
            ),
          header(l10n.archiveYearChoose),
          ...years.when(
            skipLoadingOnReload: true,
            loading: () => const [
              Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
            ],
            error: (e, stack) => [LoadErrorView(e, stack)],
            data: (list) => [
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Text(
                    l10n.archiveYearNoYears,
                    key: const ValueKey('archive-year-none'),
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.colorScheme.outline),
                  ),
                ),
              for (final year in list)
                ListTile(
                  key: ValueKey('archive-year-${year.year}'),
                  enabled: idle && !shared,
                  leading: const Icon(Icons.calendar_month_outlined),
                  title: Text(
                    localizeDigits('${year.year}', locale),
                    style: theme.textTheme.titleMedium,
                  ),
                  subtitle: Text(
                    l10n.archiveYearRowFacts(
                      year.facts.invoices,
                      n(year.facts.invoices),
                      amount(year.facts.totalBaseMinor),
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _archive(
                    from: year.from,
                    to: year.to,
                    label: '${year.year}',
                  ),
                ),
            ],
          ),
          ListTile(
            key: const ValueKey('archive-year-custom'),
            enabled: idle && !shared,
            leading: const Icon(Icons.date_range_outlined),
            title: Text(l10n.archiveYearCustom),
            subtitle: Text(l10n.archiveYearCustomHint),
            onTap: _pickPeriod,
          ),
          const Divider(),
          ListTile(
            key: const ValueKey('archive-file-open'),
            enabled: idle,
            leading: const Icon(Icons.folder_open_outlined),
            title: Text(l10n.archiveFileOpen),
            subtitle: Text(l10n.archiveFileOpenHint),
            trailing: const Icon(Icons.chevron_right),
            onTap: _open,
          ),
          if (runs.isNotEmpty) ...[
            const Divider(),
            header(l10n.archiveYearRunsTitle),
            for (final run in runs)
              ListTile(
                key: ValueKey('archive-run-${run.id}'),
                leading: Icon(
                  run.isComplete
                      ? Icons.inventory_2_outlined
                      : Icons.hourglass_bottom,
                ),
                title: Text(localizeDigits(run.label, locale)),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.archiveYearRunFacts(
                        n(run.invoiceCount),
                        amount(run.totalBaseMinor),
                        shortDateFormat(locale).format(run.createdAt),
                      ),
                    ),
                    Text(run.fileName, textDirection: TextDirection.ltr),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
