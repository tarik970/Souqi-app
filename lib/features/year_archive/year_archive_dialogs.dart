import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/backup/archive_file.dart';
import '../../core/backup/backup_crypto.dart';
import '../../core/format/region_format.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../data/backup/year_archive_service.dart';
import '../../data/repositories/year_archive_repository.dart';
import '../../l10n/generated/app_localizations.dart';
import '../settings/storage_providers.dart';

/// An amount of the BASE currency, for the archive's own pages.
String archiveBaseAmount(
  int minor, {
  required String code,
  required int decimals,
  required String locale,
}) =>
    formatMinor(minor, decimals: decimals, locale: locale, symbol: code);

/// "01/03/2025 – 30/06/2025": a period by its first and its LAST day.
String archivePeriodText(DateTime from, DateTime to, String locale) {
  final format = shortDateFormat(locale);
  final last = to.toLocal().subtract(const Duration(days: 1));
  return '${format.format(from.toLocal())} – ${format.format(last)}';
}

/// What an archive file says about itself, line by line.
List<String> archiveFileFacts(
  AppLocalizations l10n,
  ArchiveManifest manifest, {
  required String locale,
}) {
  String n(int value) => formatMinor(value, decimals: 0, locale: locale);
  final shop = manifest.shopName.trim();
  return [
    if (shop.isNotEmpty) l10n.archiveFileInfoShop(shop),
    l10n.archiveFileInfoPeriod(
      shortDateFormat(locale).format(manifest.rangeFrom.toLocal()),
      shortDateFormat(locale).format(
        manifest.rangeTo.toLocal().subtract(const Duration(days: 1)),
      ),
    ),
    l10n.archiveFileInfoCounts(
      n(manifest.counts.invoices),
      n(manifest.counts.returns),
    ),
    l10n.archiveFileInfoTotal(archiveBaseAmount(
      manifest.totalBaseMinor,
      code: manifest.baseCurrencyCode,
      decimals: manifest.baseDecimals,
      locale: locale,
    )),
    l10n.backupInfoDate(
      shortDateFormat(locale).add_jm().format(manifest.createdAt.toLocal()),
    ),
    l10n.backupInfoApp(manifest.appVersion),
  ];
}

/// THE LAST WORD BEFORE A YEAR IS ARCHIVED: what goes, that it is REMOVED
/// from the phone once the file is written, and what stays. Nothing happens
/// without the tick. Pops true, or false / null.
class ArchiveYearConfirmDialog extends ConsumerStatefulWidget {
  const ArchiveYearConfirmDialog({
    super.key,
    required this.label,
    required this.facts,
    required this.baseCode,
    required this.baseDecimals,
  });

  final String label;
  final ArchiveRangeFacts facts;
  final String baseCode;
  final int baseDecimals;

  @override
  ConsumerState<ArchiveYearConfirmDialog> createState() =>
      _ArchiveYearConfirmDialogState();
}

class _ArchiveYearConfirmDialogState
    extends ConsumerState<ArchiveYearConfirmDialog> {
  bool _understood = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);
    String n(int value) => formatMinor(value, decimals: 0, locale: locale);
    final facts = widget.facts;
    return AlertDialog(
      key: const ValueKey('archive-year-confirm-dialog'),
      icon: Icon(Icons.warning_amber, color: theme.colorScheme.error),
      title: Text(
        l10n.archiveYearConfirmTitle(localizeDigits(widget.label, locale)),
      ),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.archiveYearConfirmFacts(
              n(facts.invoices),
              n(facts.returns),
              archiveBaseAmount(
                facts.totalBaseMinor,
                code: widget.baseCode,
                decimals: widget.baseDecimals,
                locale: locale,
              ),
            ),
            key: const ValueKey('archive-year-confirm-facts'),
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 12),
          Text(
            l10n.archiveYearConfirmWarning,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          Text(l10n.archiveYearConfirmKeeps),
          const SizedBox(height: 8),
          CheckboxListTile(
            key: const ValueKey('archive-year-confirm-check'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _understood,
            title: Text(l10n.archiveYearConfirmCheck),
            onChanged: (v) => setState(() => _understood = v ?? false),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('archive-year-confirm-ok'),
          style: FilledButton.styleFrom(
            backgroundColor: theme.colorScheme.error,
            foregroundColor: theme.colorScheme.onError,
          ),
          onPressed:
              _understood ? () => Navigator.of(context).pop(true) : null,
          child: Text(l10n.archiveYearConfirmButton),
        ),
      ],
    );
  }
}

/// THE PASSWORD OF A NEW ARCHIVE FILE, typed twice — the backup's own rules
/// ([isValidBackupPassword]) — under the warning that a forgotten one
/// cannot be recovered. Pops the password, or null.
class ArchivePasswordDialog extends StatefulWidget {
  const ArchivePasswordDialog({super.key});

  @override
  State<ArchivePasswordDialog> createState() => _ArchivePasswordDialogState();
}

class _ArchivePasswordDialogState extends State<ArchivePasswordDialog> {
  final _first = TextEditingController();
  final _second = TextEditingController();
  final _secondFocus = FocusNode();
  bool _visible = false;
  String? _error;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    _secondFocus.dispose();
    super.dispose();
  }

  void _submit() {
    final l10n = AppLocalizations.of(context);
    final first = _first.text;
    if (!isValidBackupPassword(first)) {
      setState(
        () => _error = l10n.backupPasswordTooShort(backupPasswordMinLength),
      );
      return;
    }
    if (normalizeBackupPassword(first) !=
        normalizeBackupPassword(_second.text)) {
      setState(() => _error = l10n.backupPasswordMismatch);
      return;
    }
    Navigator.of(context).pop(first);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      key: const ValueKey('archive-password-dialog'),
      title: Text(l10n.archiveYearPasswordTitle),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.archiveYearPasswordIntro),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('archive-password-1'),
            controller: _first,
            autofocus: true,
            obscureText: !_visible,
            enableSuggestions: false,
            autocorrect: false,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _secondFocus.requestFocus(),
            decoration: InputDecoration(
              labelText: l10n.archiveFilePasswordLabel,
              helperText: l10n.backupPasswordMin(backupPasswordMinLength),
              suffixIcon: IconButton(
                tooltip: _visible
                    ? l10n.backupPasswordHide
                    : l10n.backupPasswordShow,
                icon: Icon(_visible ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _visible = !_visible),
              ),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('archive-password-2'),
            controller: _second,
            focusNode: _secondFocus,
            obscureText: !_visible,
            enableSuggestions: false,
            autocorrect: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: l10n.backupPasswordAgain,
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber, color: theme.colorScheme.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.archiveYearPasswordWarning,
                  key: const ValueKey('archive-password-warning'),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.error),
                ),
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('archive-password-ok'),
          onPressed: _submit,
          child: Text(l10n.backupPasswordOk),
        ),
      ],
    );
  }
}

/// Where the archive file is kept: the phone's Downloads, or the folder of
/// the daily report. (Never the share sheet alone: what happens in it
/// cannot be seen, and the invoices are removed once the file is saved.)
enum ArchiveDestination { phone, folder }

/// Downloads/Souqi/Archives.
const String archiveDownloadsFolder = 'Souqi/Archives';

/// Choose where the archive file goes. Pops an [ArchiveDestination] or null.
class ArchiveDestinationSheet extends StatelessWidget {
  const ArchiveDestinationSheet({super.key, required this.folderName});

  /// The daily report's folder.
  final String folderName;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          key: const ValueKey('archive-destination-sheet'),
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                l10n.archiveYearDestinationTitle,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            ListTile(
              key: const ValueKey('archive-to-phone'),
              leading: const Icon(Icons.download_outlined),
              title: Text(l10n.backupToPhone),
              subtitle: const Text(
                'Download/$archiveDownloadsFolder',
                textDirection: TextDirection.ltr,
              ),
              onTap: () => Navigator.of(context).pop(ArchiveDestination.phone),
            ),
            ListTile(
              key: const ValueKey('archive-to-folder'),
              leading: const Icon(Icons.folder_outlined),
              title: Text(l10n.backupToFolder),
              subtitle: Text(folderName),
              onTap: () => Navigator.of(context).pop(ArchiveDestination.folder),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

/// "Archiving 2025 — 12,000 of 50,000", with a progress bar, while the
/// invoices of an archive are removed.
///
/// Blocks the back button and the barrier while it is up, and pops itself
/// as soon as the job leaves the deleting phase (the VACUUM carries on
/// behind the "optimizing…" pill).
class ArchiveRemovingDialog extends ConsumerStatefulWidget {
  const ArchiveRemovingDialog({super.key, required this.label});

  final String label;

  @override
  ConsumerState<ArchiveRemovingDialog> createState() =>
      _ArchiveRemovingDialogState();
}

class _ArchiveRemovingDialogState
    extends ConsumerState<ArchiveRemovingDialog> {
  bool _popped = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final state = ref.watch(housekeepingProvider);

    if (!state.deleting && !_popped) {
      // Done (or it never started). Leave after this build, never during
      // it — and take THIS dialog away, whatever is on top by then: the
      // page shows "archived" (or what went wrong) the moment the job
      // returns, and a plain pop() would close that one instead and leave
      // this dialog, which cannot be dismissed, on the screen for good.
      _popped = true;
      final route = ModalRoute.of(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || route == null || !route.isActive) return;
        final navigator = Navigator.of(context);
        if (route.isCurrent) {
          navigator.pop();
        } else {
          navigator.removeRoute(route);
        }
      });
    }

    return PopScope(
      canPop: false,
      child: AlertDialog(
        key: const ValueKey('archive-removing-dialog'),
        title: Text(
          l10n.archiveYearRemovingTitle(localizeDigits(widget.label, locale)),
        ),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              state.total <= 0
                  ? l10n.archiveCounting
                  : l10n.progressCount(
                      formatMinor(state.done, decimals: 0, locale: locale),
                      formatMinor(state.total, decimals: 0, locale: locale),
                    ),
              key: const ValueKey('archive-removing-progress'),
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(value: state.progress),
            const SizedBox(height: 12),
            Text(
              l10n.archiveYearRemovingHint,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// "2025 is archived": how many invoices went into the file, where the file
/// is — and that it should be copied somewhere safe. [onShare] hands the
/// file to the share sheet; the dialog stays open for it.
class ArchiveYearDoneDialog extends ConsumerWidget {
  const ArchiveYearDoneDialog({
    super.key,
    required this.label,
    required this.invoices,
    required this.fileName,
    required this.savedTo,
    this.onShare,
  });

  final String label;
  final int invoices;
  final String fileName;
  final String savedTo;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);
    return AlertDialog(
      key: const ValueKey('archive-year-done-dialog'),
      icon: Icon(Icons.inventory_2_outlined, color: theme.colorScheme.primary),
      title: Text(l10n.archiveYearDoneTitle(localizeDigits(label, locale))),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.archiveYearDoneText(
              formatMinor(invoices, decimals: 0, locale: locale),
            ),
            key: const ValueKey('archive-year-done-count'),
          ),
          const SizedBox(height: 8),
          // A file name is one left-to-right unit on an Arabic screen too.
          Text(
            fileName,
            textDirection: TextDirection.ltr,
            style: theme.textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            l10n.archiveYearDoneSavedTo(savedTo),
            key: const ValueKey('archive-year-done-where'),
          ),
          const SizedBox(height: 12),
          Text(l10n.archiveYearDoneKeep, style: theme.textTheme.bodySmall),
        ],
      ),
      actionsOverflowButtonSpacing: 4,
      actions: [
        if (onShare != null)
          TextButton.icon(
            key: const ValueKey('archive-year-done-share'),
            onPressed: onShare,
            icon: const Icon(Icons.share),
            label: Text(l10n.archiveYearShareFile),
          ),
        FilledButton(
          key: const ValueKey('archive-year-done-ok'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.done),
        ),
      ],
    );
  }
}

/// The password of the archive file being opened. Tries it itself, so a
/// wrong one is said in the dialog and can be typed again. Pops the
/// [OpenedArchiveFile]; the exception of a file that turned out damaged
/// ([CorruptArchiveFileException]) or too new ([NewerArchiveFileException]);
/// or null.
class ArchiveUnlockDialog extends ConsumerStatefulWidget {
  const ArchiveUnlockDialog({
    super.key,
    required this.manifest,
    required this.unlock,
  });

  final ArchiveManifest manifest;
  final Future<OpenedArchiveFile> Function(String password) unlock;

  @override
  ConsumerState<ArchiveUnlockDialog> createState() =>
      _ArchiveUnlockDialogState();
}

class _ArchiveUnlockDialogState extends ConsumerState<ArchiveUnlockDialog> {
  final _password = TextEditingController();
  bool _visible = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || _password.text.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final opened = await widget.unlock(_password.text);
      if (mounted) {
        Navigator.of(context).pop(opened);
      } else {
        // Nobody is left to look at it.
        await opened.close();
      }
    } on WrongBackupPasswordException {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.archiveFileWrongPassword;
      });
    } on NewerArchiveFileException catch (e) {
      if (mounted) Navigator.of(context).pop(e);
    } on Object catch (e) {
      if (mounted) {
        Navigator.of(context).pop(
          e is CorruptArchiveFileException
              ? e
              : CorruptArchiveFileException('$e'),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);
    return AlertDialog(
      key: const ValueKey('archive-unlock-dialog'),
      title: Text(l10n.archiveFileUnlockTitle),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            localizeDigits(widget.manifest.label, locale),
            style: theme.textTheme.titleMedium,
          ),
          for (final fact
              in archiveFileFacts(l10n, widget.manifest, locale: locale))
            Text(fact, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('archive-unlock-password'),
            controller: _password,
            autofocus: true,
            enabled: !_busy,
            obscureText: !_visible,
            enableSuggestions: false,
            autocorrect: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: l10n.archiveFilePasswordLabel,
              errorText: _error,
              errorMaxLines: 3,
              suffixIcon: IconButton(
                tooltip: _visible
                    ? l10n.backupPasswordHide
                    : l10n.backupPasswordShow,
                icon: Icon(_visible ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _visible = !_visible),
              ),
            ),
          ),
          if (_busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('archive-unlock-ok'),
          onPressed: _busy ? null : _submit,
          child: Text(l10n.archiveFileUnlockTitle),
        ),
      ],
    );
  }
}
