import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/providers.dart';
import '../../l10n/generated/app_localizations.dart';
import '../users/user_session.dart';
import 'pin_dialogs.dart';

/// "ASK FOR A PIN WHEN THE APP OPENS" as stored for THIS device (app 1.4.5;
/// off unless switched on).
final askPinOnOpenProvider = FutureProvider<bool>(
  (ref) => ref
      .watch(settingsRepositoryProvider)
      .getBool(SettingsKeys.askPinOnOpen),
);

/// Settings → Security → "Ask for a PIN when the app opens".
///
/// A setting of EACH DEVICE (the owner's phone may ask, the counter by the
/// door may not), so it is a switch on a counter too. What it does lives in
/// `UserSession` (`pinAtOpen`, `appLocked`) and `UserLockGate`:
///
/// - A shop WITHOUT users, switch off (the default): the app opens straight
///   on the home screen. Nobody needs the owner's PIN to sell.
/// - Switch on: the app starts behind the shop's PIN, and goes behind it
///   again when it comes back after longer than "lock again after" away.
///   Switching it ON makes sure there is a PIN to ask for (on a counter the
///   shop's PIN is chosen on the main device — said, not offered);
///   switching it OFF asks for the PIN: taking a lock off is what the lock
///   is for.
/// - A shop WITH users has no choice to make: whoever opens the app chooses
///   their name and enters their own PIN. The tile says so, on and greyed.
class AskPinOnOpenTile extends ConsumerWidget {
  const AskPinOnOpenTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final multiUser = ref.watch(multiUserProvider);
    final on = ref.watch(askPinOnOpenProvider).value ?? false;
    return SwitchListTile(
      key: const ValueKey('setting-ask-pin-on-open'),
      secondary: const Icon(Icons.lock_person_outlined),
      title: Text(l10n.prmAskPinOnOpenTitle),
      subtitle: Text(
        multiUser ? l10n.prmAskPinOnOpenUsers : l10n.prmAskPinOnOpenSubtitle,
      ),
      value: multiUser || on,
      onChanged: multiUser
          ? null
          : (value) async {
              // The screen can be closed while the PIN is asked.
              final container =
                  ProviderScope.containerOf(context, listen: false);
              final allowed = value
                  ? await ensurePinIsSet(
                      context,
                      reason: l10n.prmAskPinOnOpenTitle,
                    )
                  : await requirePin(
                      context,
                      reason: l10n.prmAskPinOnOpenTitle,
                    );
              if (!allowed) return;
              await container
                  .read(settingsRepositoryProvider)
                  .setBool(SettingsKeys.askPinOnOpen, value);
              container.invalidate(askPinOnOpenProvider);
              // In force from the next time the app opens; the session
              // knows it now.
              await container.read(userSessionProvider.notifier).reload();
            },
    );
  }
}
