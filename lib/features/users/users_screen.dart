import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/hub_only_notice.dart';
import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/logging/error_log.dart';
import '../../core/providers.dart';
import '../../data/repositories/user_repository.dart';
import '../../domain/models/permission.dart';
import '../../l10n/generated/app_localizations.dart';
import '../security/pin_dialogs.dart';
import 'authorize.dart';
import 'permission_labels.dart';
import 'roles_screen.dart';
import 'user_form_screen.dart';
import 'user_lock.dart';
import 'user_session.dart';
import 'users_providers.dart';

/// Opens Settings → Users.
///
/// - A shop with users: whoever is signed in needs the permission "manage
///   users" (or a manager who has it allows it, `authorize`).
/// - A shop without: THE SHOP PIN — asked when one is set, chosen now when
///   none is. There is always a PIN once this screen is open, and that is
///   what the first user is made from: the Owner's PIN is the shop's.
Future<void> openUsersScreen(BuildContext context) async {
  final navigator = Navigator.of(context);
  final l10n = AppLocalizations.of(context);
  final allowed = await requirePin(
    context,
    reason: l10n.usersPinReason,
    permission: Permission.manageUsers,
  );
  if (!allowed || !navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => const UsersScreen()),
  );
}

/// Settings → Security → "Users". Not there at all without the license
/// feature.
class UsersSettingsTile extends ConsumerWidget {
  const UsersSettingsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!featureOn(Feature.users)) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final count = ref.watch(usersListProvider).value?.length ?? 0;
    return ListTile(
      key: const ValueKey('setting-users'),
      leading: const Icon(Icons.group_outlined),
      title: Text(l10n.usersTitle),
      subtitle: Text(
        count == 0 ? l10n.usersSettingsHint : l10n.usersCount(count),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => openUsersScreen(context),
    );
  }
}

/// THE USERS OF THE SHOP: who they are, their role, whether they can sign
/// in — and the way to the roles.
///
/// A shop that opens this for the first time has no user at all: the screen
/// then asks only for the Owner's name and makes the primary Owner (whose
/// PIN is the shop's own, so the PIN the shop had keeps working). With the
/// Owner alone nothing in the app changes; the second user who can sign in
/// is what makes the app ask who is there.
class UsersScreen extends ConsumerStatefulWidget {
  const UsersScreen({super.key});

  @override
  ConsumerState<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends ConsumerState<UsersScreen> {
  void _say(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _openRoles() async {
    final navigator = Navigator.of(context);
    // The permission matrix is the Owner's.
    if (!await authorize(context, null) || !navigator.mounted) return;
    await navigator.push(
      MaterialPageRoute<void>(builder: (_) => const RolesScreen()),
    );
  }

  Future<void> _edit(AppUser? user, List<Role> roles) async {
    final l10n = AppLocalizations.of(context);
    final session = ref.read(userSessionProvider);
    if (user != null) {
      final role = roles.where((r) => r.id == user.roleId).firstOrNull;
      // Someone who manages users without being an Owner does not touch an
      // Owner.
      if ((role?.isOwner ?? false) && !session.isOwner) {
        _say(l10n.usersOwnerOnly);
        return;
      }
    }
    final result = await Navigator.of(context).push<UserFormResult>(
      MaterialPageRoute(builder: (_) => UserFormScreen(user: user)),
    );
    if (!mounted || result == null) return;
    _say(
      result == UserFormResult.removed ? l10n.userFormRemoved : l10n.entrySaved,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final users = ref.watch(usersListProvider);
    final roles = ref.watch(rolesListProvider).value ?? const <Role>[];
    final list = users.value;
    final hasUsers = list != null && list.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.usersTitle),
        actions: [
          if (hasUsers)
            IconButton(
              key: const ValueKey('users-roles'),
              tooltip: l10n.usersRoles,
              icon: const Icon(Icons.admin_panel_settings_outlined),
              onPressed: _openRoles,
            ),
        ],
      ),
      // (Not on a client of a shop: users, roles and PINs come from the
      // main device — the list is read here, under the banner.)
      floatingActionButton: hasUsers && !DeviceGate.isClient
          ? FloatingActionButton.extended(
              key: const ValueKey('users-add'),
              onPressed: () => _edit(null, roles),
              icon: const Icon(Icons.person_add_alt),
              label: Text(l10n.usersAdd),
            )
          : null,
      body: HubOnlyBody(
        child: users.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('$error', textAlign: TextAlign.center),
            ),
          ),
          data: (list) => list.isEmpty
              ? const OwnerSetupForm()
              : _UsersList(
                  users: list,
                  roles: roles,
                  onTap: (user) => _edit(user, roles),
                ),
        ),
      ),
    );
  }
}

class _UsersList extends ConsumerWidget {
  const _UsersList({
    required this.users,
    required this.roles,
    required this.onTap,
  });

  final List<AppUser> users;
  final List<Role> roles;
  final ValueChanged<AppUser> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final session = ref.watch(userSessionProvider);
    final canSignIn = users.where((u) => u.canSignIn).length;
    return ListView(
      // Room for the button over the last row.
      padding: const EdgeInsets.only(top: 8, bottom: 96),
      children: [
        if (canSignIn < 2)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: DecoratedBox(
              key: const ValueKey('users-single-note'),
              decoration: BoxDecoration(
                color: theme.colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 20,
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.usersSingleNote,
                        style: TextStyle(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        for (final user in users)
          ListTile(
            key: ValueKey('user-row-${user.id}'),
            leading: Opacity(
              opacity: user.isActive ? 1 : 0.4,
              child: UserBadge(user: user, radius: 20),
            ),
            title: Text(
              user.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              [
                roleLabel(
                  l10n,
                  roles.where((r) => r.id == user.roleId).firstOrNull,
                ),
                if (user.isPrimary) l10n.usersShopPin,
                if (!user.isActive) l10n.usersStopped,
                if (session.multiUser && session.currentId == user.id)
                  l10n.usersSignedIn,
              ].where((part) => part.isNotEmpty).join(' · '),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => onTap(user),
          ),
      ],
    );
  }
}

/// The first visit: nothing but the Owner's name.
class OwnerSetupForm extends ConsumerStatefulWidget {
  const OwnerSetupForm({super.key});

  @override
  ConsumerState<OwnerSetupForm> createState() => _OwnerSetupFormState();
}

class _OwnerSetupFormState extends ConsumerState<OwnerSetupForm> {
  final _name = TextEditingController();
  bool _prefilled = false;
  bool _saving = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_prefilled) {
      // "Owner", in the app's language: right for most shops as it is.
      _name.text = AppLocalizations.of(context).roleOwner;
      _prefilled = true;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_saving) return;
    final l10n = AppLocalizations.of(context);
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = l10n.fieldRequired);
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final users = container.read(userRepositoryProvider);
      try {
        await users.createPrimaryOwner(name: name);
      } on OwnerPinRequiredException {
        // The PIN was removed while this page was open: chosen again now.
        if (!mounted || !await ensurePinIsSet(context)) return;
        await users.createPrimaryOwner(name: name);
      } on StateError {
        // Made meanwhile (a double tap): the list shows them.
      }
      await refreshUsers(container);
    } on Object catch (error, stack) {
      reportError(error, stack, context: 'create owner');
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SingleChildScrollView(
      key: const ValueKey('users-owner-setup'),
      padding: const EdgeInsets.all(16),
      // The first user of a shop is made on its main device.
      child: HubOnly(
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.usersOwnerIntro),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('users-owner-name'),
            controller: _name,
            enabled: !_saving,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _create(),
            decoration: InputDecoration(
              labelText: l10n.usersOwnerName,
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('users-owner-create'),
            onPressed: _saving ? null : _create,
            child: Text(l10n.continueAction),
          ),
          const SizedBox(height: 16),
          Text(
            l10n.usersSingleNote,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
      ),
    );
  }
}
