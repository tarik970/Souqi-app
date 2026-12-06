import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../domain/models/permission.dart';
import '../security/audit_providers.dart';
import 'user_session.dart';

/// Every user that was not removed — those who are stopped included — the
/// primary owner first.
final usersListProvider = FutureProvider<List<AppUser>>(
  (ref) => ref.watch(userRepositoryProvider).users(),
);

/// Every role: the three presets, then the shop's own.
final rolesListProvider = FutureProvider<List<Role>>(
  (ref) => ref.watch(userRepositoryProvider).roles(),
);

/// Call after a user or a role was added, changed or removed: the lists are
/// read again, and so is WHO IS SIGNED IN AND WHAT THEY MAY DO — a
/// permission switched off is off at once, and the second user that makes
/// this a multi-user shop does so the moment they are saved.
Future<void> refreshUsers(ProviderContainer container) async {
  container
    ..invalidate(usersListProvider)
    ..invalidate(rolesListProvider)
    ..invalidate(auditLogProvider);
  await container.read(userSessionProvider.notifier).reload();
}
