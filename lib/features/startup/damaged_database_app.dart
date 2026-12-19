import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart' show buildTheme;
import '../../core/backup/backup_file.dart';
import '../../core/l10n/languages.dart';
import '../../core/platform/report_platform.dart';
import '../../core/providers.dart';
import '../../data/backup/backup_service.dart';
import '../../data/backup/restore_journal.dart';
import '../../data/db/app_database.dart';
import '../../data/db/database_health.dart';
import '../../l10n/generated/app_localizations.dart';
import '../backup/backup_actions.dart' show BackupBusyException;
import '../backup/backup_dialogs.dart';
import '../debts/report/debt_report_settings_screen.dart'
    show formatReportWhen;
import '../debts/report/report_settings.dart' show DebtReportStatus;
import 'startup_failure_app.dart' show shareErrorLogDirectly;

/// WHAT THE OWNER CAN DO when the shop's database was found damaged and
/// set aside (lib/data/db/database_health.dart) — the work behind the
/// buttons of [DamagedDatabaseApp], with everything that touches the phone
/// handed in, so the tests run the same code on real files.
///
/// NOTHING HERE DELETES A FILE. The damaged database stays where it was
/// set aside whatever is chosen; an empty database a choice created and
/// did not get to use is left in its place and used by the next choice.
class DamagedDatabaseFlow {
  DamagedDatabaseFlow({
    required this.health,
    required this.backups,
    required this.openDatabase,
    required this.startApp,
    required this.startAgain,
    required this.pickBackup,
    this.jobs,
    this.shareLog = shareErrorLogDirectly,
  });

  final DatabaseHealth health;
  final BackupService backups;

  /// Opens — and, there being none, creates — the database at the app's
  /// own path.
  final Future<AppDatabase> Function() openDatabase;

  /// Shows the app on [database]; [notice] is said once over its first
  /// screen.
  final Future<void> Function(AppDatabase database, AppRestartNotice? notice)
      startApp;

  /// Runs the app's whole start again (its check included).
  final Future<void> Function() startAgain;

  /// The system file picker: the path of a copy of the picked file, or
  /// null when nothing was picked.
  final Future<String?> Function() pickBackup;

  /// The daily job's run lock; null = there is no such job here (a test).
  final ReportPlatform? jobs;

  /// Hands the error log to the share sheet; false when it did not open.
  final Future<bool> Function() shareLog;

  /// The last automatic backup and where it was written — kept by Android,
  /// not in the database, so it is known although the database cannot be
  /// read. Null = none was ever made on this phone.
  Future<({DateTime at, String? where})?> latestBackup() async {
    try {
      final status = DebtReportStatus.fromJson(await jobs?.loadStatus());
      final at = status.lastBackupAt;
      return at == null ? null : (at: at, where: status.backupLocation);
    } on Object {
      return null;
    }
  }

  /// "TRY AGAIN": the set-aside file is checked once more. Null = it is
  /// sound and back in its place, and the app has been started on it.
  Future<DatabaseTrouble?> tryAgain() async {
    final still = await health.tryAgain();
    if (still != null) return still;
    await startAgain();
    return null;
  }

  /// "RESTORE A BACKUP": [backup] becomes the shop. It is restored the way
  /// every restore is ([BackupService.restore], with its checks and its
  /// atomic swap) over a NEW, EMPTY database at the app's path — what a
  /// phone has on the day the app is installed; the damaged file is not
  /// part of it and is not touched. Then the app starts on the result.
  ///
  /// Holds the daily job's run lock, like every restore, so the background
  /// engine never opens the file while it is swapped.
  Future<void> restore(UnlockedBackup backup) async {
    bool locked;
    try {
      locked = await jobs?.tryBeginRun() ?? true;
    } on Object {
      // No Android side: nothing else can run.
      locked = true;
    }
    if (!locked) throw const BackupBusyException();
    try {
      final fresh = await openDatabase();
      final AppDatabase restored;
      try {
        restored = await backups.restore(
          backup,
          live: fresh,
          closeLive: fresh.close,
        );
      } on RestoreFailedException<AppDatabase> catch (failed) {
        // The swap was undone: the empty database is back, and open.
        await failed.database.close();
        rethrow;
      } on Object {
        // Before the swap: the empty database is as it was.
        await fresh.close();
        rethrow;
      }
      await health.resolved();
      await startApp(restored, AppRestartNotice.restored);
    } finally {
      try {
        await jobs?.endRun();
      } on Object {
        // The lock goes stale after ten minutes anyway.
      }
    }
  }

  /// "START WITH AN EMPTY SHOP", confirmed twice on the screen: a new
  /// database, as on a new phone.
  Future<void> startEmpty() async {
    final fresh = await openDatabase();
    await health.resolved();
    await startApp(fresh, null);
  }
}

/// THE SHOP'S DATABASE IS DAMAGED (or gone) — shown INSTEAD of the app,
/// before any database is opened, in the phone's language.
///
/// It says what happened and where the damaged file was kept, and offers:
/// "Restore a backup", "Try again", "Share error log", and — behind a
/// second confirmation with a tick — "Start with an empty shop". A device
/// that was a counter or the main device of a shop is told what that means
/// for it.
class DamagedDatabaseApp extends StatelessWidget {
  const DamagedDatabaseApp({
    super.key,
    required this.trouble,
    required this.flow,
    this.locale,
  });

  final DatabaseTrouble trouble;
  final DamagedDatabaseFlow flow;

  /// The language; null = the phone's when it is one of the app's, Arabic
  /// otherwise (the saved setting is in the database that cannot be read).
  final Locale? locale;

  @override
  Widget build(BuildContext context) {
    final language = locale ??
        Locale(
          normalizeLanguage(
            WidgetsBinding.instance.platformDispatcher.locale.languageCode,
          ),
        );
    // The backup dialogs this screen borrows ask the app's locale provider.
    return ProviderScope(
      overrides: [
        appLocaleProvider.overrideWith(() => AppLocaleNotifier(language)),
      ],
      child: MaterialApp(
        onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
        locale: language,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: buildTheme(language.languageCode),
        home: DamagedDatabaseScreen(trouble: trouble, flow: flow),
      ),
    );
  }
}

class DamagedDatabaseScreen extends StatefulWidget {
  const DamagedDatabaseScreen({
    super.key,
    required this.trouble,
    required this.flow,
  });

  final DatabaseTrouble trouble;
  final DamagedDatabaseFlow flow;

  @override
  State<DamagedDatabaseScreen> createState() => _DamagedDatabaseScreenState();
}

class _DamagedDatabaseScreenState extends State<DamagedDatabaseScreen> {
  late DatabaseTrouble _trouble = widget.trouble;
  bool _busy = false;

  /// "Try again" found the file as damaged as before.
  bool _still = false;

  ({DateTime at, String? where})? _latest;

  @override
  void initState() {
    super.initState();
    widget.flow.latestBackup().then((latest) {
      if (mounted && latest != null) setState(() => _latest = latest);
    });
  }

  void _say(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _message(String title, String message) => showDialog<void>(
        context: context,
        builder: (_) => BackupMessageDialog(title: title, message: message),
      );

  Future<void> _retry() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _still = false;
    });
    DatabaseTrouble? still;
    try {
      // Null: the file is sound, and the app itself has replaced this
      // screen.
      still = await widget.flow.tryAgain();
    } on Object {
      still = _trouble;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (still != null) {
        _trouble = still;
        _still = true;
      }
    });
  }

  Future<void> _share() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    final opened = await widget.flow.shareLog();
    if (!mounted) return;
    setState(() => _busy = false);
    if (!opened) _say(l10n.errorLogShareFailed);
  }

  Future<void> _restore() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final flow = widget.flow;
    final String? picked;
    try {
      picked = await flow.pickBackup();
    } on Object {
      if (mounted) _say(l10n.restorePickFailed);
      return;
    }
    if (picked == null || !mounted) return;

    setState(() => _busy = true);
    ExtractedBackup? extracted;
    try {
      try {
        extracted = await runWithProgress(
          context,
          l10n.restoreChecking,
          () => flow.backups.inspect(picked!),
        );
      } on NewerBackupException catch (e) {
        await _message(
          l10n.restoreNewerTitle,
          l10n.restoreNewerText(e.appVersion ?? '?'),
        );
        return;
      } on Object {
        await _message(l10n.restoreCorruptTitle, l10n.restoreCorruptText);
        return;
      }
      if (!mounted) return;

      final opened = await showDialog<Object>(
        context: context,
        builder: (_) => BackupUnlockDialog(
          manifest: extracted!.manifest,
          unlock: (password) => flow.backups.unlock(extracted!, password),
        ),
      );
      if (opened is CorruptBackupException) {
        await _message(l10n.restoreCorruptTitle, l10n.restoreTamperedText);
        return;
      }
      if (opened is! UnlockedBackup || !mounted) return;

      try {
        await runWithProgress(
          context,
          l10n.restoreRunning,
          () => flow.restore(opened),
        );
        // The app has started on the restored data: this screen is gone.
        extracted = null;
      } on BackupBusyException {
        if (mounted) _say(l10n.restoreBusy);
      } on NewerBackupException catch (e) {
        await _message(
          l10n.restoreNewerTitle,
          l10n.restoreNewerText(e.appVersion ?? '?'),
        );
      } on RestoreCheckFailedException {
        await _message(l10n.restoreCorruptTitle, l10n.restoreCorruptText);
      } on Object {
        await _message(l10n.restoreFailedTitle, l10n.restoreFailedText);
      }
    } finally {
      await extracted?.discard();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startEmpty() async {
    if (_busy) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (_) => const StartEmptyDialog(),
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.flow.startEmpty();
    } on Object {
      if (mounted) {
        final l10n = AppLocalizations.of(context);
        await _message(l10n.grdStartEmptyTitle, l10n.startupFailedBody);
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final trouble = _trouble;
    final kept = trouble.keptAs;
    final note = switch (trouble.role) {
      'C' => l10n.grdDamagedCounterNote,
      'H' => l10n.grdDamagedMainNote,
      _ => null,
    };
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(
                  Icons.report_problem_outlined,
                  size: 56,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(height: 12),
                Text(
                  trouble.lost ? l10n.grdLostTitle : l10n.grdDamagedTitle,
                  key: const ValueKey('damaged-title'),
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Text(
                  trouble.lost ? l10n.grdLostBody : l10n.grdDamagedBody,
                  key: const ValueKey('damaged-body'),
                  style: theme.textTheme.bodyLarge,
                ),
                if (kept != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    l10n.grdDamagedKept(kept),
                    key: const ValueKey('damaged-kept'),
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
                if (note != null) ...[
                  const SizedBox(height: 12),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        note,
                        key: const ValueKey('damaged-device-note'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                FilledButton.icon(
                  key: const ValueKey('damaged-restore'),
                  onPressed: _busy ? null : _restore,
                  icon: const Icon(Icons.settings_backup_restore),
                  label: Text(l10n.grdDamagedRestore),
                ),
                const SizedBox(height: 4),
                Text(l10n.grdDamagedRestoreHint, style: small),
                if (_latest case final latest?) ...[
                  const SizedBox(height: 4),
                  Text(
                    [
                      l10n.backupAutoLast(
                        formatReportWhen(
                          l10n,
                          latest.at,
                          now: DateTime.now(),
                          locale: Localizations.localeOf(context).languageCode,
                        ),
                      ),
                      if (latest.where case final where?)
                        l10n.grdDamagedLatestWhere(where),
                    ].join('\n'),
                    key: const ValueKey('damaged-latest-backup'),
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  key: const ValueKey('damaged-retry'),
                  onPressed: _busy ? null : _retry,
                  icon: const Icon(Icons.refresh),
                  label: Text(l10n.retry),
                ),
                const SizedBox(height: 4),
                if (_still)
                  Text(
                    l10n.grdDamagedStill,
                    key: const ValueKey('damaged-still'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  )
                else
                  Text(l10n.grdDamagedRetryHint, style: small),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  key: const ValueKey('damaged-share-log'),
                  onPressed: _busy ? null : _share,
                  icon: const Icon(Icons.ios_share),
                  label: Text(l10n.errorLogShare),
                ),
                const SizedBox(height: 16),
                TextButton(
                  key: const ValueKey('damaged-start-empty'),
                  onPressed: _busy ? null : _startEmpty,
                  child: Text(l10n.grdDamagedStartEmpty),
                ),
                const SizedBox(height: 12),
                Text(
                  l10n.grdDamagedReason(trouble.reason),
                  key: const ValueKey('damaged-reason'),
                  style: small,
                ),
                if (_busy) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// THE SECOND CONFIRMATION of "Start with an empty shop": what it means,
/// and a tick without which the button does nothing. Pops true.
class StartEmptyDialog extends StatefulWidget {
  const StartEmptyDialog({super.key});

  @override
  State<StartEmptyDialog> createState() => _StartEmptyDialogState();
}

class _StartEmptyDialogState extends State<StartEmptyDialog> {
  bool _understood = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('start-empty-dialog'),
      title: Text(l10n.grdStartEmptyTitle),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.grdStartEmptyText),
          const SizedBox(height: 8),
          CheckboxListTile(
            key: const ValueKey('start-empty-check'),
            value: _understood,
            onChanged: (value) => setState(() => _understood = value ?? false),
            title: Text(l10n.grdStartEmptyCheck),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('start-empty-confirm'),
          onPressed:
              _understood ? () => Navigator.of(context).pop(true) : null,
          child: Text(l10n.grdStartEmptyConfirm),
        ),
      ],
    );
  }
}
