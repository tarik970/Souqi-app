import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/format/document_number.dart';
import '../../core/providers.dart';
import '../../data/repositories/sync_repository.dart';
import '../../l10n/generated/app_localizations.dart';

/// SETTINGS → "THIS DEVICE" (app 1.3.0): what this phone is called, the
/// prefix of the numbers it gives, and its id.
///
/// WHO SEES IT. Only a shop whose license has users or shifts — the two
/// features that make "which phone" a question at all (a shift is opened on
/// a phone; a second user often means a second phone). Every other shop
/// sees nothing new in its settings: its numbers have no prefix and nothing
/// ever asks for one. Not in demo mode either: the demo is a device of its
/// own that is thrown away.
///
/// The page sits behind the lock of the settings screen it is opened from
/// (the shop PIN, or the "settings" permission in a shop with users).
bool get deviceSettingsOffered =>
    featureOn(Feature.users) || FeatureGate.isAvailable(Feature.shifts);

/// This device as `local_state` holds it; null in a file that is no
/// device's own database.
final deviceIdentityProvider = FutureProvider<DeviceIdentity?>(
  (ref) => ref.watch(syncRepositoryProvider).identity(),
);

/// The tile on the settings screen.
class DeviceSettingsTile extends ConsumerWidget {
  const DeviceSettingsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!deviceSettingsOffered || ref.watch(demoModeProvider)) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    final identity = ref.watch(deviceIdentityProvider).value;
    final name = identity?.deviceName ?? '';
    final prefix = identity?.numberPrefix ?? '';
    final summary = [
      if (name.isNotEmpty) name,
      if (prefix.isNotEmpty) '${l10n.devicePrefix}: $prefix',
    ];
    return ListTile(
      key: const ValueKey('setting-device'),
      leading: const Icon(Icons.smartphone_outlined),
      title: Text(l10n.deviceTitle),
      subtitle: Text(
        summary.isEmpty ? l10n.deviceTileHint : summary.join(' · '),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const DeviceScreen()),
      ),
    );
  }
}

/// The page: name, number prefix, id.
class DeviceScreen extends ConsumerStatefulWidget {
  const DeviceScreen({super.key});

  @override
  ConsumerState<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends ConsumerState<DeviceScreen> {
  void _say(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _editName(DeviceIdentity identity) async {
    // Read before the dialog: nothing is asked of `ref` after an await.
    final sync = ref.read(syncRepositoryProvider);
    final name = await showDialog<String>(
      context: context,
      builder: (_) => DeviceNameDialog(initial: identity.deviceName),
    );
    if (name == null || name.trim() == identity.deviceName) return;
    await sync.setDeviceName(name);
    if (mounted) ref.invalidate(deviceIdentityProvider);
  }

  Future<void> _editPrefix(DeviceIdentity identity) async {
    final sync = ref.read(syncRepositoryProvider);
    final prefix = await showDialog<String>(
      context: context,
      builder: (_) => DevicePrefixDialog(initial: identity.numberPrefix),
    );
    if (prefix == null || prefix == identity.numberPrefix) return;
    // The dialog only hands back what `normalizePrefix` accepts.
    await sync.setNumberPrefix(prefix);
    if (mounted) ref.invalidate(deviceIdentityProvider);
  }

  Future<void> _copyId(DeviceIdentity identity) async {
    final copied = AppLocalizations.of(context).deviceIdCopied;
    await Clipboard.setData(ClipboardData(text: identity.deviceId));
    if (mounted) _say(copied);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final identity = ref.watch(deviceIdentityProvider).value;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.deviceTitle)),
      body: SafeArea(
        child: identity == null
            ? const SizedBox.shrink()
            : ListView(
                children: [
                  ListTile(
                    key: const ValueKey('device-name'),
                    leading: const Icon(Icons.badge_outlined),
                    title: Text(l10n.deviceName),
                    subtitle: Text(
                      identity.deviceName.isEmpty
                          ? l10n.deviceNameNone
                          : identity.deviceName,
                    ),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: () => _editName(identity),
                  ),
                  ListTile(
                    key: const ValueKey('device-prefix'),
                    leading: const Icon(Icons.tag),
                    title: Text(l10n.devicePrefix),
                    subtitle: Text(
                      identity.numberPrefix.isEmpty
                          ? l10n.devicePrefixNone
                          : l10n.devicePrefixExample(
                              documentNumber('123', identity.numberPrefix),
                            ),
                    ),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: () => _editPrefix(identity),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: Text(
                      l10n.devicePrefixHelp,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const Divider(),
                  ListTile(
                    key: const ValueKey('device-id'),
                    leading: const Icon(Icons.fingerprint),
                    title: Text(l10n.deviceId),
                    // The short form on screen; the whole id is what is
                    // copied — it is what tells two phones apart for good.
                    subtitle: Text(
                      identity.shortId,
                      textDirection: TextDirection.ltr,
                    ),
                    trailing: IconButton(
                      key: const ValueKey('device-id-copy'),
                      tooltip: l10n.deviceIdCopy,
                      icon: const Icon(Icons.copy),
                      onPressed: () => _copyId(identity),
                    ),
                    onTap: () => _copyId(identity),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Asks for the device's name. Pops the text as typed (trimmed), '' = no
/// name; null when it is dismissed.
///
/// A widget of its own that owns its controller: the field lives exactly as
/// long as the dialog's exit animation needs it.
class DeviceNameDialog extends StatefulWidget {
  const DeviceNameDialog({super.key, required this.initial});

  final String initial;

  /// Long enough for "Counter by the door, upstairs"; short enough for a
  /// line of a report.
  static const int maxLength = 30;

  @override
  State<DeviceNameDialog> createState() => _DeviceNameDialogState();
}

class _DeviceNameDialogState extends State<DeviceNameDialog> {
  late final TextEditingController _name =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop(_name.text.trim());

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('device-name-dialog'),
      scrollable: true,
      title: Text(l10n.deviceName),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('device-name-field'),
            controller: _name,
            autofocus: true,
            maxLength: DeviceNameDialog.maxLength,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              hintText: l10n.deviceNameHint,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => _save(),
          ),
          Text(
            l10n.deviceNameHelp,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('device-name-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('device-name-save'),
          onPressed: _save,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

/// Asks for the number prefix. Pops it the way it is stored (upper case;
/// '' = none) — only ever what [SyncRepository.normalizePrefix] accepts —
/// or null when it is dismissed.
class DevicePrefixDialog extends StatefulWidget {
  const DevicePrefixDialog({super.key, required this.initial});

  final String initial;

  @override
  State<DevicePrefixDialog> createState() => _DevicePrefixDialogState();
}

class _DevicePrefixDialogState extends State<DevicePrefixDialog> {
  late final TextEditingController _prefix =
      TextEditingController(text: widget.initial);
  bool _invalid = false;

  @override
  void dispose() {
    _prefix.dispose();
    super.dispose();
  }

  /// The prefix as it would be stored, or null when it cannot be one.
  String? get _normalized {
    try {
      return SyncRepository.normalizePrefix(_prefix.text);
    } on InvalidNumberPrefixException {
      return null;
    }
  }

  void _save() {
    final prefix = _normalized;
    if (prefix == null) {
      setState(() => _invalid = true);
      return;
    }
    Navigator.of(context).pop(prefix);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final prefix = _normalized;
    return AlertDialog(
      key: const ValueKey('device-prefix-dialog'),
      scrollable: true,
      title: Text(l10n.devicePrefix),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('device-prefix-field'),
            controller: _prefix,
            autofocus: true,
            // A prefix is Latin letters and digits whatever the keyboard's
            // language: typed and shown left to right.
            textDirection: TextDirection.ltr,
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              hintText: 'B',
              border: const OutlineInputBorder(),
              errorText: _invalid ? l10n.devicePrefixInvalid : null,
              errorMaxLines: 3,
            ),
            onChanged: (_) => setState(() => _invalid = false),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 8),
          Text(
            key: const ValueKey('device-prefix-preview'),
            prefix == null || prefix.isEmpty
                ? l10n.devicePrefixNone
                : l10n.devicePrefixExample(documentNumber('123', prefix)),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(l10n.devicePrefixHelp, style: theme.textTheme.bodySmall),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('device-prefix-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('device-prefix-save'),
          onPressed: _save,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
