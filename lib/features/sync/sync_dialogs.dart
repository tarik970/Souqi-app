import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/providers.dart';
import '../../l10n/generated/app_localizations.dart';

/// The name of the shop this phone holds the data of (a phone that joined
/// holds the main device's): for the word after a join.
final _shopNameProvider = FutureProvider.autoDispose<String>(
  (ref) =>
      ref.watch(settingsRepositoryProvider).getString(SettingsKeys.shopName),
);

/// What the app says on its first screen after this phone joined a shop:
/// whose data it shows now, and where its own went. The page that did the
/// joining is gone by then, and so is the name it was told — it is read
/// from the shop's data, and left out while (or where) there is none.
class SyncJoinedText extends ConsumerWidget {
  const SyncJoinedText({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final shop = (ref.watch(_shopNameProvider).value ?? '').trim();
    return Text(
      shop.isEmpty ? l10n.syncJoinedTextNoName : l10n.syncJoinedText(shop),
      key: const ValueKey('sync-joined-text'),
    );
  }
}

/// The question in front of a step that changes what this phone is in its
/// shop (becoming the main device, removing a device, stopping, leaving).
/// Pops true for "yes"; null when it is dismissed.
///
/// [danger] paints the confirming button in the error colour: the step
/// takes something away.
class SyncConfirmDialog extends StatelessWidget {
  const SyncConfirmDialog({
    super.key,
    required this.title,
    required this.message,
    required this.confirm,
    this.danger = false,
    this.icon,
  });

  final String title;
  final String message;
  final String confirm;
  final bool danger;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      icon: icon == null ? null : Icon(icon),
      title: Text(title),
      scrollable: true,
      content: Text(message),
      actions: [
        TextButton(
          key: const ValueKey('sync-confirm-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('sync-confirm-yes'),
          style: danger
              ? FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                )
              : null,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirm),
        ),
      ],
    );
  }
}

/// Something the owner has to know before they can go on (the licence is
/// for one device, other devices are still in the shop): one button.
class SyncMessageDialog extends StatelessWidget {
  const SyncMessageDialog({
    super.key,
    required this.title,
    required this.message,
    this.icon = Icons.info_outline,
  });

  final String title;
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      icon: Icon(icon),
      title: Text(title),
      scrollable: true,
      content: Text(message),
      actions: [
        FilledButton(
          key: const ValueKey('sync-message-ok'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.done),
        ),
      ],
    );
  }
}
