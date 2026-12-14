import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/backup/backup_file.dart';
import '../../core/logging/error_log.dart';
import '../../core/platform/native_bridge.dart';
import '../../data/backup/backup_service.dart';
import '../../l10n/generated/app_localizations.dart';
import '../backup/backup_actions.dart';
import '../backup/backup_dialogs.dart';
import '../backup/backup_screen.dart' show backupDownloadsFolder;
import '../invoice/invoice_providers.dart';
import 'sync_dialogs.dart';

/// "BACK UP FIRST": the full backup that comes before a step which changes
/// what this phone holds for good — joining a shop (its data is replaced,
/// app 1.4.0) and "Reset users and PIN" on a phone that left one (app
/// 1.4.5). One flow for both, the ordinary backup of Settings → Backup:
/// the password is asked, the file is written and saved where backups go
/// (Download/Souqi/Backups), and it counts as this phone's last backup.
///
/// Returns the file's name as it was saved — or null when there is no
/// backup: the password was not given, or the backup could not be written.
/// That is said here, in a dialog ([failedKey], [failedTitle], the reason
/// and under it [failedNote] — what did NOT happen because of it), and the
/// caller goes no further.
///
/// [what] names the step in the error log.
Future<String?> backUpFirst(
  BuildContext context,
  ProviderContainer container, {
  required String what,
  required Key failedKey,
  required String failedTitle,
  required String failedNote,
}) async {
  final l10n = AppLocalizations.of(context);
  final bridge = container.read(nativeBridgeProvider);
  final password = await showDialog<String>(
    context: context,
    builder: (_) => BackupPasswordDialog(
      title: l10n.backupCreateTitle,
      intro: l10n.backupCreateIntro,
    ),
  );
  if (password == null || !context.mounted) return null;
  String? problem;
  try {
    final CreatedBackup created = await runWithProgress(
      context,
      l10n.backupCreating,
      () => createBackupFile(container, password: password, record: false),
    );
    final where = await bridge.saveToDownloads(
      filePath: created.path,
      fileName: created.name,
      mimeType: backupMimeType,
      subfolder: backupDownloadsFolder,
    );
    // It is where it was sent: now it counts as this phone's last backup.
    await recordBackupCreated(container, created);
    // Android may have saved it under another name ("… (1)").
    final saved = where.split('/').last.trim();
    return saved.isEmpty ? created.name : saved;
  } on OutputException catch (e) {
    problem = e.failure == OutputFailure.storagePermissionDenied
        ? l10n.backupStorageDenied
        : l10n.backupSaveFailed;
  } on Object catch (error, stack) {
    reportError(error, stack, context: what);
    problem = l10n.backupCreateFailed;
  }
  if (!context.mounted) return null;
  await showDialog<void>(
    context: context,
    builder: (_) => SyncMessageDialog(
      key: failedKey,
      icon: Icons.error_outline,
      title: failedTitle,
      message: '$problem\n\n$failedNote',
    ),
  );
  return null;
}
