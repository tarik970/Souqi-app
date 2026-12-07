import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/hub_only_notice.dart';
import '../../config/device_gate.dart';
import '../../core/logging/error_log.dart';
import '../../core/providers.dart';
import '../../core/utils/normalize.dart';
import '../../data/repositories/user_repository.dart';
import '../../domain/models/permission.dart';
import '../../l10n/generated/app_localizations.dart';
import 'permission_labels.dart';
import 'users_providers.dart';

/// How the role form was left when something was written.
enum RoleEditResult { saved, deleted }

/// "12.5" for 1250 basis points, "10" for 1000.
String discountPercentText(int basisPoints) {
  final whole = basisPoints ~/ 100;
  final rest = basisPoints % 100;
  if (rest == 0) return '$whole';
  final digits = rest.toString().padLeft(2, '0');
  return '$whole.${digits.endsWith('0') ? digits[0] : digits}';
}

/// The basis points of a percentage as it is typed — "10", "12.5", "١٢٫٥",
/// "7,25" — or null when it is not a number from 0 to 100 with at most two
/// decimals. Whole numbers only inside: no rounding of a typed amount.
int? parseDiscountPercent(String input) {
  final text = normalizeDigits(input.trim())
      .replaceAll(',', '.')
      .replaceAll('٫', '.')
      .replaceAll('%', '')
      .trim();
  final match = RegExp(r'^(\d{1,3})(?:\.(\d{1,2}))?$').firstMatch(text);
  if (match == null) return null;
  final whole = int.parse(match.group(1)!);
  final fraction = (match.group(2) ?? '').padRight(2, '0');
  final basisPoints = whole * 100 + int.parse(fraction);
  return basisPoints > fullDiscountBp ? null : basisPoints;
}

/// What the preset roles are when the shop has changed nothing.
({Set<Permission> permissions, int discountMaxBp})? presetDefaults(Role role) =>
    switch (role.presetKey) {
      RolePreset.manager => (
          permissions: defaultManagerPermissions,
          discountMaxBp: fullDiscountBp,
        ),
      RolePreset.cashier => (
          permissions: defaultCashierPermissions,
          discountMaxBp: 0,
        ),
      _ => null,
    };

/// THE ROLES: Owner, Manager, Cashier and the shop's own — each with what
/// it may do. The Owner's alone is not editable.
class RolesScreen extends ConsumerStatefulWidget {
  const RolesScreen({super.key});

  @override
  ConsumerState<RolesScreen> createState() => _RolesScreenState();
}

class _RolesScreenState extends ConsumerState<RolesScreen> {
  Future<void> _open(Role? role) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final result = await Navigator.of(context).push<RoleEditResult>(
      MaterialPageRoute(builder: (_) => RoleEditScreen(role: role)),
    );
    if (result != RoleEditResult.saved) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.entrySaved)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final roles = ref.watch(rolesListProvider);
    final users = ref.watch(usersListProvider).value ?? const <AppUser>[];
    return Scaffold(
      appBar: AppBar(title: Text(l10n.usersRoles)),
      // Roles are the main device's on a client of a shop: no "add", and
      // a role opens read-only.
      floatingActionButton: DeviceGate.isClient ? null : FloatingActionButton.extended(
        key: const ValueKey('roles-add'),
        onPressed: () => _open(null),
        icon: const Icon(Icons.add),
        label: Text(l10n.roleEditAdd),
      ),
      body: HubOnlyBody(
        child: roles.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('$error')),
        data: (list) => ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 96),
          children: [
            for (final role in list)
              ListTile(
                key: ValueKey('role-row-${role.id}'),
                leading: Icon(
                  role.isOwner
                      ? Icons.verified_user_outlined
                      : role.isPreset
                          ? Icons.badge_outlined
                          : Icons.person_outline,
                ),
                title: Text(
                  roleLabel(l10n, role),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    role.isOwner
                        ? l10n.roleEditAll
                        : l10n.roleEditSummary(
                            role.permissions.length,
                            Permission.values.length,
                          ),
                    l10n.usersCount(
                      users.where((u) => u.roleId == role.id).length,
                    ),
                  ].join(' · '),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open(role),
              ),
          ],
        ),
        ),
      ),
    );
  }
}

/// ONE ROLE AND ITS PERMISSIONS — the matrix the Owner edits: a switch per
/// permission and, for "give a discount", the largest discount the role
/// may give.
///
/// The Owner role is shown with everything on and nothing to change. A
/// preset keeps its built-in name (in the app's language) unless the shop
/// types one; "Reset to defaults" puts Manager or Cashier back to what the
/// app shipped with — in the form, saved like any other change.
class RoleEditScreen extends ConsumerStatefulWidget {
  const RoleEditScreen({super.key, this.role});

  /// Null = a new role of the shop's own.
  final Role? role;

  @override
  ConsumerState<RoleEditScreen> createState() => _RoleEditScreenState();
}

class _RoleEditScreenState extends ConsumerState<RoleEditScreen> {
  late final _name = TextEditingController(text: widget.role?.name ?? '');
  late final _discount = TextEditingController(
    text: discountPercentText(widget.role?.discountMaxBp ?? 0),
  );
  late Set<Permission> _permissions = {...?widget.role?.permissions};
  String? _nameError;
  String? _discountError;
  bool _saving = false;

  bool get _isNew => widget.role == null;
  bool get _isOwner => widget.role?.isOwner ?? false;
  bool get _isPreset => widget.role?.isPreset ?? false;

  @override
  void dispose() {
    _name.dispose();
    _discount.dispose();
    super.dispose();
  }

  void _say(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  void _reset() {
    final defaults = presetDefaults(widget.role!);
    if (defaults == null) return;
    setState(() {
      _permissions = {...defaults.permissions};
      _discount.text = discountPercentText(defaults.discountMaxBp);
      _discountError = null;
    });
  }

  Future<void> _save() async {
    if (_saving || _isOwner) return;
    final l10n = AppLocalizations.of(context);
    final name = _name.text.trim();
    String? nameError;
    String? discountError;
    if (!_isPreset && name.isEmpty) nameError = l10n.fieldRequired;
    var maxBp = widget.role?.discountMaxBp ?? 0;
    if (_permissions.contains(Permission.discount)) {
      final typed = parseDiscountPercent(_discount.text);
      if (typed == null) {
        discountError = l10n.roleEditDiscountInvalid;
      } else {
        maxBp = typed;
      }
    }
    if (nameError != null || discountError != null) {
      setState(() {
        _nameError = nameError;
        _discountError = discountError;
      });
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final navigator = Navigator.of(context);
    setState(() {
      _saving = true;
      _nameError = _discountError = null;
    });
    try {
      final before = widget.role;
      await container.read(userRepositoryProvider).saveRole(
            Role(
              id: before?.id,
              presetKey: before?.presetKey,
              name: name.isEmpty ? null : name,
              permissions: _permissions,
              discountMaxBp: maxBp,
              isActive: before?.isActive ?? true,
              sortOrder: before?.sortOrder ?? 0,
            ),
          );
      await refreshUsers(container);
      if (navigator.mounted) navigator.pop(RoleEditResult.saved);
    } on Object catch (error, stack) {
      reportError(error, stack, context: 'save role');
      if (mounted) _say('$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context);
    final role = widget.role!;
    final container = ProviderScope.containerOf(context, listen: false);
    final navigator = Navigator.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('role-delete-dialog'),
        scrollable: true,
        title: Text(l10n.roleEditDeleteTitle(roleLabel(l10n, role))),
        actions: [
          TextButton(
            key: const ValueKey('role-delete-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey('role-delete-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await container.read(userRepositoryProvider).deleteRole(role.id!);
      await refreshUsers(container);
      if (navigator.mounted) navigator.pop(RoleEditResult.deleted);
    } on RoleInUseException {
      if (mounted) _say(l10n.roleEditInUse);
    } on Object catch (error, stack) {
      reportError(error, stack, context: 'delete role');
      if (mounted) _say('$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final role = widget.role;
    final builtIn = role == null
        ? ''
        : roleLabel(l10n, Role(presetKey: role.presetKey));
    final canReset = role != null && presetDefaults(role) != null;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isNew ? l10n.roleEditNew : roleLabel(l10n, role),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: SafeArea(
        child: ListView(
          key: const ValueKey('role-edit-list'),
          padding: const EdgeInsets.only(top: 16, bottom: 24),
          // On a client of a shop: read-only, under the banner, no Save.
          children: hubOnlyChildren([
            if (_isOwner)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  l10n.roleEditOwnerNote,
                  key: const ValueKey('role-owner-note'),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  key: const ValueKey('role-name'),
                  controller: _name,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: l10n.roleEditName,
                    // A preset left without a name of its own is called
                    // what the app calls it.
                    hintText: builtIn.isEmpty ? null : builtIn,
                    floatingLabelBehavior: builtIn.isEmpty
                        ? null
                        : FloatingLabelBehavior.always,
                    errorText: _nameError,
                    errorMaxLines: 3,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Text(
                l10n.roleEditPermissions,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
            for (final permission in Permission.values) ...[
              SwitchListTile(
                key: ValueKey('perm-${permission.wire}'),
                title: Text(permissionLabel(l10n, permission)),
                value: _isOwner || _permissions.contains(permission),
                onChanged: _isOwner || _saving
                    ? null
                    : (on) => setState(() {
                          if (on) {
                            _permissions.add(permission);
                          } else {
                            _permissions.remove(permission);
                          }
                        }),
              ),
              if (permission == Permission.discount &&
                  !_isOwner &&
                  _permissions.contains(Permission.discount))
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    key: const ValueKey('role-discount-max'),
                    controller: _discount,
                    enabled: !_saving,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textDirection: TextDirection.ltr,
                    decoration: InputDecoration(
                      labelText: l10n.roleEditDiscountMax,
                      helperText: l10n.roleEditDiscountHint,
                      errorText: _discountError,
                      errorMaxLines: 3,
                    ),
                  ),
                ),
            ],
            if (!_isOwner && !DeviceGate.isClient)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton(
                      key: const ValueKey('role-save'),
                      onPressed: _saving ? null : _save,
                      child: Text(l10n.save),
                    ),
                    if (canReset) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: const ValueKey('role-reset'),
                        onPressed: _saving ? null : _reset,
                        icon: const Icon(Icons.restart_alt),
                        label: Text(l10n.roleEditReset),
                      ),
                    ],
                    if (!_isNew && !_isPreset) ...[
                      const SizedBox(height: 8),
                      TextButton.icon(
                        key: const ValueKey('role-delete'),
                        style: TextButton.styleFrom(
                          foregroundColor: theme.colorScheme.error,
                        ),
                        onPressed: _saving ? null : _delete,
                        icon: const Icon(Icons.delete_outline),
                        label: Text(l10n.roleEditDelete),
                      ),
                    ],
                  ],
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
