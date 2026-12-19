import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../domain/models/permission.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';

/// What [checkOthersSale] found.
enum OthersSale {
  /// The signed-in user's own sale, or they may correct other users': what
  /// is being done still needs its own permission.
  ownCheck,

  /// A manager who may do BOTH entered their PIN: nothing more is asked.
  approved,

  /// Not allowed.
  refused,
}

/// RETURNING OR VOIDING ANOTHER USER'S SALE (app 1.4.6) is a permission of
/// its own (`Permission.correctOthers`). Asked in front of the check for
/// [action] (`Permission.returns`, `Permission.voidInvoices`); without it a
/// manager's PIN allows it once — one PIN for both questions when that
/// manager may do [action] too. Nothing is asked in a shop without users,
/// nor for a sale nobody was signed in for.
Future<OthersSale> checkOthersSale(
  BuildContext context, {
  required int invoiceId,
  required Permission action,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final session = container.read(userSessionProvider);
  if (!session.multiUser || session.allows(Permission.correctOthers)) {
    return OthersSale.ownCheck;
  }
  final soldBy =
      await container.read(archiveRepositoryProvider).soldBy(invoiceId);
  if (soldBy == null || soldBy == session.currentId) {
    return OthersSale.ownCheck;
  }
  if (!context.mounted) return OthersSale.refused;
  final approval = await authorizeBy(context, Permission.correctOthers);
  if (approval == null) return OthersSale.refused;
  final manager = session.users
      .where((user) => user.id == approval.approvedByUserId)
      .firstOrNull;
  return manager != null && (session.roleOf(manager)?.allows(action) ?? false)
      ? OthersSale.approved
      : OthersSale.ownCheck;
}
