import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import 'user_lock.dart';
import 'user_session.dart';

/// The home screen's app bar, in a shop with users: who is signed in — and
/// one tap on it is "Switch user" (back to the sign-in screen; the next
/// user enters their own PIN).
///
/// NOTHING AT ALL in a shop that is not multi-user: no badge, no space.
class UserSwitchButton extends ConsumerWidget {
  const UserSwitchButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(userSessionProvider);
    final user = session.current;
    if (!session.multiUser || user == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 4),
      child: Tooltip(
        message: l10n.userSwitch,
        child: InkWell(
          key: const ValueKey('user-switch'),
          borderRadius: BorderRadius.circular(24),
          onTap: () => ref.read(userSessionProvider.notifier).lock(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 110),
                  child: Text(
                    user.name,
                    key: const ValueKey('user-switch-name'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    // The app bar's own foreground colour (its icons').
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: IconTheme.of(context).color,
                        ),
                  ),
                ),
                const SizedBox(width: 8),
                UserBadge(user: user, radius: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
