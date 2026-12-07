import 'dart:async';
import 'dart:io' show IOException;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/backup/backup_file.dart';
import '../../core/licensing/license_service.dart';
import '../../core/logging/error_log.dart';
import '../../core/platform/native_bridge.dart';
import '../../core/providers.dart';
import '../../core/sync/link.dart';
import '../../core/sync/pairing_code.dart';
import '../../core/sync/sync_platform.dart';
import '../../data/backup/backup_service.dart';
import '../../data/backup/restore_journal.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/counter_repository.dart';
import '../../data/repositories/sync_repository.dart';
import '../../data/sync/client_session.dart';
import '../../data/sync/device_repository.dart';
import '../../data/sync/shop_copy.dart';
import '../../data/sync/shop_joiner.dart';
import '../../data/sync/sync_protocol.dart';
import '../../data/sync/sync_runtime.dart';
import '../../l10n/generated/app_localizations.dart';
import '../backup/backup_actions.dart';
import '../backup/backup_dialogs.dart';
import '../backup/backup_providers.dart';
import '../backup/backup_screen.dart' show backupDownloadsFolder;
import '../debts/report/report_providers.dart';
import '../invoice/invoice_providers.dart';
import '../vouchers/code_scan_screen.dart';
import 'sync_dialogs.dart';
import 'sync_providers.dart';
import 'sync_text.dart';

/// Reads the main device's code with the camera (the scanner the card
/// codes use); null when the user backs out. Tests replace it.
final joinScannerProvider =
    Provider<Future<String?> Function(BuildContext context)>(
  (ref) => scanOneCode,
);

/// Whether this phone may reach the shop's Wi-Fi (Android 17 has a
/// permission of its own for it; the user is asked when it is needed).
/// Asked only where the owner just said they want several devices: never
/// on a phone that stays on its own.
Future<bool> syncNetworkAllowed(SyncPlatform platform) async {
  try {
    return await platform.localNetworkPermission(request: true) !=
        LocalNetworkPermission.denied;
  } on Object {
    // Not on a phone: nothing to ask.
    return true;
  }
}

/// Why a join ended with this phone untouched.
enum JoinFailure {
  /// Nobody answered with the code: it is wrong or over, or the two phones
  /// are not on the same Wi-Fi.
  notFound,

  /// The owner said no on the main device (or did not answer).
  declined,

  /// The shop's licence has no room for another device.
  full,

  /// The two apps are of different versions.
  version,

  /// The connection ended before the shop's data was here and checked.
  lost,

  /// This phone may not use its Wi-Fi for Souqi.
  noPermission,

  /// The daily job is writing its report right now.
  busy,

  other,
}

/// What [error] of a join means for the person holding the phone.
JoinFailure joinFailureOf(Object error) => switch (error) {
      SyncRefusedException(:final reason) => switch (reason) {
          SyncRefusal.notHub => JoinFailure.notFound,
          SyncRefusal.declined => JoinFailure.declined,
          SyncRefusal.full => JoinFailure.full,
          SyncRefusal.version => JoinFailure.version,
          _ => JoinFailure.other,
        },
      _JoinNotAllowed() => JoinFailure.noPermission,
      BackupBusyException() => JoinFailure.busy,
      SyncLinkClosed() ||
      ShopCopyException() ||
      IOException() ||
      TimeoutException() =>
        JoinFailure.lost,
      _ => JoinFailure.other,
    };

String joinFailureText(AppLocalizations l10n, JoinFailure failure) =>
    switch (failure) {
      JoinFailure.notFound => l10n.syncJoinFailNotFound,
      JoinFailure.declined => l10n.syncJoinFailDeclined,
      JoinFailure.full => l10n.syncJoinFailFull,
      JoinFailure.version => l10n.syncJoinFailVersion,
      JoinFailure.lost => l10n.syncJoinFailLost,
      JoinFailure.noPermission => l10n.syncNeedsLocalNetwork,
      JoinFailure.busy => l10n.restoreBusy,
      JoinFailure.other => l10n.syncJoinFailOther,
    };

class _JoinNotAllowed implements Exception {
  const _JoinNotAllowed();
}

/// THIS PHONE JOINS THE SHOP of [offer]: its data is REPLACED by the
/// shop's, and the app starts over on it.
///
/// The caller made the backup first and passes its file name
/// ([backupName]): the shop's audit log keeps where this phone's old data
/// went.
///
/// Everything it needs is read from [container] at the start, and nothing
/// of a screen is touched: the screen that called it may be gone before it
/// ends (the settings lock themselves when the app is left), and after the
/// swap it always is.
///
/// - Until the swap this phone is untouched: whatever is thrown then
///   ([joinFailureOf] says what it means) leaves everything as it was.
/// - The swap itself failed and was undone ([RestoreFailedException]): the
///   app starts over on its own data and says so; rethrown for the record.
/// - It worked: THE TRIAL DOES NOT START OVER — the invoices this phone
///   had used are carried onto the new database — and the app starts over
///   as a phone of the shop.
///
/// Holds the daily job's run lock throughout, like a restore: neither
/// engine opens the database while its file is swapped.
Future<void> joinShop(
  ProviderContainer container,
  PairingOffer offer, {
  required String backupName,
  void Function(JoinStep step)? onStep,
  void Function(int received, int total)? onProgress,
  void Function(String step)? fault,
}) async {
  final platform = container.read(syncPlatformProvider);
  final syncKeys = container.read(syncKeyStoreProvider);
  final secretKeys = container.read(secretKeyStoreProvider);
  final factory = container.read(databaseFactoryProvider);
  final live = container.read(databaseProvider);
  final restart = container.read(appRestartProvider);
  final license = container.read(licenseServiceProvider);
  final appVersion = container.read(appVersionProvider);
  final runLock = container.read(reportPlatformProvider);

  bool locked;
  try {
    locked = await runLock.tryBeginRun();
  } on Object {
    // No Android side (a test): nothing else can run.
    locked = true;
  }
  if (!locked) throw const BackupBusyException();
  try {
    final identity = await SyncRepository(live.db).identity();
    if (identity == null || identity.role != DeviceRole.standalone) {
      throw WrongDeviceRoleException(
        identity?.role ?? DeviceRole.standalone,
      );
    }
    if (!await syncNetworkAllowed(platform)) throw const _JoinNotAllowed();
    var model = '';
    try {
      model = (await platform.networkInfo()).model;
    } on Object {
      // Not on a phone.
    }
    final version = await appVersion();
    final publicKey = await syncKeys.devicePublicKey();
    // Before the swap: a license service made after it could not know.
    final usedBefore = license?.trialInvoicesUsed;

    final JoinedShop joined;
    try {
      final link = await PairingDialer.open(offer, platform: platform);
      joined = await ShopJoiner(factory: factory, keys: secretKeys).join(
        live: live,
        closeLive: live.close,
        session: JoinSession(link),
        request: PairRequest(
          installId: identity.deviceId,
          // What the main device's owner is asked about: the name this
          // phone was given, or what kind of phone it is.
          name: identity.deviceName.trim().isEmpty
              ? model
              : identity.deviceName.trim(),
          publicKey: publicKey,
          appVersion: version,
          schemaVersion: AppDatabase.schemaVersion,
          model: model,
        ),
        hubAddress: '${offer.addresses.first}:${offer.port}',
        backupName: backupName,
        expectHubKeyId: offer.hubKeyFingerprint,
        onStep: onStep,
        onProgress: onProgress,
        fault: fault,
      );
    } on RestoreFailedException<AppDatabase> catch (e) {
      await restart(e.database, AppRestartNotice.joinFailed);
      rethrow;
    } on Object {
      // Still a phone on its own: its connections are its own again.
      try {
        await platform.bindToWifi(false);
      } on Object {
        // Not on a phone.
      }
      rethrow;
    }
    if (license != null) {
      try {
        await LicenseService(
          db: joined.database.db,
          keys: secretKeys,
          platform: license.platform,
        ).rebaseTrialInvoices(
          await _invoiceCounter(joined.database),
          usedBefore: usedBefore,
        );
      } on Object catch (error, stack) {
        // The phone is in its shop either way; the start-over checks the
        // license again.
        reportError(error, stack, context: 'join: trial count');
      }
    }
    await restart(joined.database, AppRestartNotice.joinedShop);
  } finally {
    try {
      await runLock.endRun();
    } on Object {
      // The lock goes stale after ten minutes anyway.
    }
  }
}

/// Where the invoice numbers of [database] stand (0 = none given yet).
Future<int> _invoiceCounter(AppDatabase database) async {
  final rows = await database.db.query(
    'counters',
    columns: ['value'],
    where: 'name = ?',
    whereArgs: [CounterRepository.invoiceNo],
    limit: 1,
  );
  return rows.isEmpty ? 0 : (rows.first['value'] as int?) ?? 0;
}

/// A PHONE ON ITS OWN → "JOIN A SHOP".
///
/// 1. The main device's code: scanned, or typed.
/// 2. The warning, in plain words: joining REPLACES this phone's data.
/// 3. A full backup of this phone — with a password, like every backup —
///    saved to Download/Souqi/Backups; its file name is shown, and only
///    "Continue" goes on. Cancel, at any point up to here, keeps
///    everything.
/// 4. The join, step by step. Whatever goes wrong before the phone's data
///    is replaced leaves the phone as it was, and the page says what it
///    was.
///
/// A code is good for one try: "Try again" asks for a new one — but not
/// for a second backup; the one just made is this phone's data still.
class JoinShopScreen extends ConsumerStatefulWidget {
  const JoinShopScreen({super.key, this.fault});

  /// Breaks the join at a named step, for tests.
  final void Function(String step)? fault;

  @override
  ConsumerState<JoinShopScreen> createState() => _JoinShopScreenState();
}

enum _Stage { code, joining, failed }

class _JoinShopScreenState extends ConsumerState<JoinShopScreen> {
  final _address = TextEditingController();
  final _port = TextEditingController();
  final _code = TextEditingController();

  _Stage _stage = _Stage.code;
  bool _typing = false;
  bool _typedInvalid = false;
  bool _busy = false;

  /// The backup of this phone, once the owner said "Continue" under it.
  String? _backupName;

  JoinStep? _step;
  int? _percent;
  bool _joined = false;
  JoinFailure? _failure;

  @override
  void dispose() {
    _address.dispose();
    _port.dispose();
    _code.dispose();
    super.dispose();
  }

  ProviderContainer get _container =>
      ProviderScope.containerOf(context, listen: false);

  void _say(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  // ---- 1. The code -------------------------------------------------------

  Future<void> _scan() async {
    final l10n = AppLocalizations.of(context);
    final scan = ref.read(joinScannerProvider);
    final text = await scan(context);
    if (text == null || !mounted) return;
    final offer = PairingOffer.parse(text);
    if (offer == null) {
      _say(l10n.syncJoinNotACode);
      return;
    }
    await _begin(offer);
  }

  Future<void> _useTyped() async {
    final portText = _port.text.trim();
    final port = portText.isEmpty ? defaultSyncPort : int.tryParse(portText);
    final offer = port == null
        ? null
        : PairingOffer.fromTyped(
            // A number keyboard writes the dot as the language does.
            address: _address.text.replaceAll(RegExp('[,٫،]'), '.'),
            port: port,
            code: _code.text,
          );
    if (offer == null) {
      setState(() => _typedInvalid = true);
      return;
    }
    FocusScope.of(context).unfocus();
    await _begin(offer);
  }

  // ---- 2. and 3. The warning and the backup ------------------------------

  Future<void> _begin(PairingOffer offer) async {
    if (_busy) return;
    final container = _container;
    setState(() => _busy = true);
    try {
      var backupName = _backupName;
      if (backupName == null) {
        final yes = await showDialog<bool>(
          context: context,
          builder: (_) => const JoinConfirmDialog(),
        );
        if (yes != true || !mounted) return;
        backupName = await _backUp(container);
        if (backupName == null || !mounted) return;
        final saved = backupName;
        final go = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => JoinBackupSavedDialog(name: saved),
        );
        if (go != true || !mounted) return;
        _backupName = backupName;
      }
      await _join(container, offer, backupName);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The backup's file name in Downloads, or null when there is none: the
  /// password was not given, or the backup failed (said here) — and then
  /// nothing goes on.
  Future<String?> _backUp(ProviderContainer container) async {
    final l10n = AppLocalizations.of(context);
    final bridge = container.read(nativeBridgeProvider);
    final password = await showDialog<String>(
      context: context,
      builder: (_) => BackupPasswordDialog(
        title: l10n.backupCreateTitle,
        intro: l10n.backupCreateIntro,
      ),
    );
    if (password == null || !mounted) return null;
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
      reportError(error, stack, context: 'join: backup');
      problem = l10n.backupCreateFailed;
    }
    if (!mounted) return null;
    final text = '$problem\n\n${l10n.syncJoinBackupFailed}';
    await showDialog<void>(
      context: context,
      builder: (_) => SyncMessageDialog(
        key: const ValueKey('sync-join-backup-failed'),
        icon: Icons.error_outline,
        title: l10n.syncJoinFailedTitle,
        message: text,
      ),
    );
    return null;
  }

  // ---- 4. The join -------------------------------------------------------

  Future<void> _join(
    ProviderContainer container,
    PairingOffer offer,
    String backupName,
  ) async {
    setState(() {
      _stage = _Stage.joining;
      _step = null;
      _percent = null;
      _failure = null;
      _joined = false;
    });
    try {
      await joinShop(
        container,
        offer,
        backupName: backupName,
        fault: widget.fault,
        onStep: (step) {
          if (mounted) setState(() => _step = step);
        },
        onProgress: (received, total) {
          if (!mounted || total <= 0) return;
          final percent = (received * 100 ~/ total).clamp(0, 100);
          if (percent != _percent) setState(() => _percent = percent);
        },
      );
      // The app has started over as a phone of the shop: this page is gone
      // (it is still here only where nothing restarts — a test).
      if (mounted) setState(() => _joined = true);
    } on RestoreFailedException<AppDatabase> {
      // Everything was put back and the app started over: the new start
      // says how it went.
    } on Object catch (error, stack) {
      final failure = joinFailureOf(error);
      if (failure == JoinFailure.other) {
        reportError(error, stack, context: 'join shop');
      }
      if (!mounted) return;
      setState(() {
        _stage = _Stage.failed;
        _failure = failure;
      });
    }
  }

  void _tryAgain() => setState(() {
        _stage = _Stage.code;
        _failure = null;
        _typedInvalid = false;
      });

  // ---- The page ----------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final identity = ref.watch(deviceIdentityProvider).value;
    // The main device or a phone of a shop has nothing to join: it leaves
    // its shop first. (After a join in a scope that does not restart, the
    // page stays on its last step.)
    final paired = identity != null &&
        identity.role != DeviceRole.standalone &&
        _stage == _Stage.code;
    return PopScope(
      // Not in the middle of replacing the phone's data.
      canPop: _stage != _Stage.joining || _joined,
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.syncJoinShop)),
        body: SafeArea(
          child: ListView(
            key: const ValueKey('sync-join'),
            padding: const EdgeInsets.all(16),
            children: paired
                ? [
                    Text(
                      l10n.syncJoinAlreadyPaired,
                      key: const ValueKey('sync-join-paired'),
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ]
                : switch (_stage) {
                    _Stage.code => _codeStage(l10n),
                    _Stage.joining => _joiningStage(l10n),
                    _Stage.failed => _failedStage(l10n),
                  },
          ),
        ),
      ),
    );
  }

  List<Widget> _codeStage(AppLocalizations l10n) {
    final theme = Theme.of(context);
    const ltr = TextDirection.ltr;
    return [
      Text(l10n.syncJoinIntro, style: theme.textTheme.bodyLarge),
      const SizedBox(height: 20),
      FilledButton.icon(
        key: const ValueKey('sync-join-scan'),
        onPressed: _busy ? null : _scan,
        icon: const Icon(Icons.qr_code_scanner),
        label: Text(l10n.syncJoinScan),
      ),
      const SizedBox(height: 4),
      TextButton(
        key: const ValueKey('sync-join-type'),
        onPressed: _busy ? null : () => setState(() => _typing = !_typing),
        child: Text(l10n.syncJoinType),
      ),
      if (_typing) ...[
        const SizedBox(height: 8),
        Text(l10n.syncJoinTypeHint, style: theme.textTheme.bodyMedium),
        const SizedBox(height: 12),
        // An address, a port and a code are Latin digits and letters
        // whatever the app's language: typed and shown left to right.
        TextField(
          key: const ValueKey('sync-join-address'),
          controller: _address,
          textDirection: ltr,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: l10n.syncAddressLabel,
            hintText: '192.168.1.20',
            hintTextDirection: ltr,
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() => _typedInvalid = false),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('sync-join-code'),
          controller: _code,
          textDirection: ltr,
          textCapitalization: TextCapitalization.characters,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: l10n.syncCodeLabel,
            border: const OutlineInputBorder(),
            errorText: _typedInvalid ? l10n.syncJoinTypedInvalid : null,
            errorMaxLines: 3,
          ),
          onChanged: (_) => setState(() => _typedInvalid = false),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('sync-join-port'),
          controller: _port,
          textDirection: ltr,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: l10n.syncPortLabel,
            hintText: '$defaultSyncPort',
            hintTextDirection: ltr,
            helperText: l10n.syncJoinPortHint,
            helperMaxLines: 3,
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() => _typedInvalid = false),
          onSubmitted: (_) => _useTyped(),
        ),
        const SizedBox(height: 12),
        FilledButton.tonal(
          key: const ValueKey('sync-join-typed-go'),
          onPressed: _busy ? null : _useTyped,
          child: Text(l10n.backupPasswordOk),
        ),
      ],
      const SizedBox(height: 24),
      const SyncLanOnlyNote(),
    ];
  }

  List<Widget> _joiningStage(AppLocalizations l10n) {
    final theme = Theme.of(context);
    final step = _step;
    final percent = _percent;
    String label(JoinStep s) => switch (s) {
          JoinStep.asking => l10n.syncJoinStepAsking,
          JoinStep.copying => s == step && percent != null
              ? l10n.syncJoinStepCopyingPercent(percent)
              : l10n.syncJoinStepCopying,
          JoinStep.checking => l10n.syncJoinStepChecking,
          JoinStep.replacing => l10n.syncJoinStepReplacing,
        };
    return [
      Text(l10n.syncJoinProgressTitle, style: theme.textTheme.titleLarge),
      const SizedBox(height: 16),
      for (final s in JoinStep.values)
        _StepLine(
          key: ValueKey('sync-join-step-${s.name}'),
          text: label(s),
          state: _joined || (step != null && s.index < step.index)
              ? _StepState.done
              : s == step
                  ? _StepState.now
                  : _StepState.later,
        ),
      const SizedBox(height: 16),
      Text(
        l10n.syncJoinKeepOpen,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    ];
  }

  List<Widget> _failedStage(AppLocalizations l10n) {
    final theme = Theme.of(context);
    return [
      const SizedBox(height: 16),
      Icon(Icons.error_outline, size: 40, color: theme.colorScheme.error),
      const SizedBox(height: 12),
      Text(
        joinFailureText(l10n, _failure ?? JoinFailure.other),
        key: const ValueKey('sync-join-failure'),
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyLarge,
      ),
      const SizedBox(height: 20),
      FilledButton(
        key: const ValueKey('sync-join-retry'),
        onPressed: _tryAgain,
        child: Text(l10n.retry),
      ),
    ];
  }
}

enum _StepState { later, now, done }

/// One step of the join: done, under way, or still to come.
class _StepLine extends StatelessWidget {
  const _StepLine({super.key, required this.text, required this.state});

  final String text;
  final _StepState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 24,
            height: 24,
            child: switch (state) {
              _StepState.done =>
                Icon(Icons.check_circle, size: 24, color: scheme.primary),
              _StepState.now => const Padding(
                  padding: EdgeInsets.all(2),
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
              _StepState.later => Icon(
                  Icons.radio_button_unchecked,
                  size: 24,
                  color: scheme.outline,
                ),
            },
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: state == _StepState.later ? scheme.outline : null,
                fontWeight: state == _StepState.now ? FontWeight.w600 : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// THE WARNING before anything happens: joining replaces this phone's
/// data. Pops true for "Back up and join".
class JoinConfirmDialog extends StatelessWidget {
  const JoinConfirmDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('sync-join-confirm-dialog'),
      icon: const Icon(Icons.warning_amber_outlined),
      title: Text(l10n.syncJoinConfirmTitle),
      scrollable: true,
      content: Text(l10n.syncJoinConfirmText),
      actions: [
        TextButton(
          key: const ValueKey('sync-join-confirm-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('sync-join-confirm-yes'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.syncJoinBackUpAndJoin),
        ),
      ],
    );
  }
}

/// The backup is made: its file [name], so the owner can find this phone's
/// old data again — and the last moment at which Cancel keeps everything.
/// Pops true for "Continue".
class JoinBackupSavedDialog extends StatelessWidget {
  const JoinBackupSavedDialog({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      key: const ValueKey('sync-join-backup-dialog'),
      icon: const Icon(Icons.check_circle_outline),
      title: Text(l10n.syncJoinBackupSavedTitle),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            name,
            key: const ValueKey('sync-join-backup-name'),
            textDirection: TextDirection.ltr,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          Text(l10n.syncJoinBackupSavedText),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('sync-join-backup-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('sync-join-backup-continue'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.backupPasswordOk),
        ),
      ],
    );
  }
}
