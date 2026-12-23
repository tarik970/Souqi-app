import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/hub_only_notice.dart';
import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/logging/error_log.dart';
import '../../core/providers.dart';
import '../../core/utils/normalize.dart';
import '../../data/repositories/user_repository.dart';
import '../../domain/models/permission.dart';
import '../../l10n/generated/app_localizations.dart';
import '../reports/report_device.dart' show reportDeviceLabel;
import '../security/audit_providers.dart' show activityRepositoryProvider;
import '../sync/sync_providers.dart' show shopDevicesProvider;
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
({
  Set<Permission> permissions,
  int discountMaxBp,
  Map<ScopeArea, DataScope> scopes,
})? presetDefaults(Role role) {
  final grants = RoleGrants.defaultsOf(role.presetKey);
  if (grants == null) return null;
  return (
    permissions: grants.permissions,
    discountMaxBp: RoleGrants.defaultDiscountOf(role.presetKey) ?? 0,
    scopes: grants.scopes,
  );
}

/// A shop that keeps no stock reads no word about it, and is not told of
/// permissions it cannot see (those of several places: app 2.0.2).
bool _shown(Permission permission) => purchasePermissions.contains(permission)
    ? featureOn(Feature.purchases)
    : locationPermissions.contains(permission)
        ? featureOn(Feature.multiLocation)
        : featureOn(Feature.inventory) ||
            !stockPermissions.contains(permission);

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
                            role.permissions.where(_shown).length,
                            Permission.values.where(_shown).length,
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
/// permission, grouped by the part of the shop it is about
/// (`permissionGroups`); for "give a discount", the largest discount the
/// role may give; and, under the switches, how much of each list the role
/// SEES — the whole shop, the device the user works on, or only what they
/// recorded themselves (`ScopeArea`, app 1.4.5).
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
  late Map<ScopeArea, DataScope> _scopes = {
    for (final area in ScopeArea.values)
      area: widget.role?.scopeOf(area) ?? DataScope.all,
  };

  /// What of the activity log the role sees (app 2.0.4).
  late ActivityScope _activity = widget.role?.activity ?? ActivityScope.all;
  String? _nameError;
  String? _discountError;
  bool _saving = false;

  /// Save stands at the foot of a list several screens long, the name at
  /// its head and the largest discount in the middle: a refused Save goes
  /// to what is wrong (see [_showWhatIsWrong]).
  final _scroll = ScrollController();
  final _discountField = GlobalKey();

  bool get _isNew => widget.role == null;
  bool get _isOwner => widget.role?.isOwner ?? false;
  bool get _isPreset => widget.role?.isPreset ?? false;

  @override
  void dispose() {
    _name.dispose();
    _discount.dispose();
    _scroll.dispose();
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
      _scopes = {
        for (final area in ScopeArea.values)
          area: defaults.scopes[area] ?? DataScope.all,
      };
      _activity = ActivityScope.all;
      _discount.text = discountPercentText(defaults.discountMaxBp);
      _discountError = null;
    });
  }

  /// Brings the field Save refused onto the screen — without this, a tap
  /// on Save at the foot of the list did nothing anybody could see.
  void _showWhatIsWrong({required bool name}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (name) {
        _scroll.animateTo(
          0,
          duration: kThemeAnimationDuration,
          curve: Curves.easeOut,
        );
        return;
      }
      final field = _discountField.currentContext;
      if (field == null) return;
      Scrollable.ensureVisible(
        field,
        alignment: 0.3,
        duration: kThemeAnimationDuration,
        curve: Curves.easeOut,
      );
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
      _showWhatIsWrong(name: nameError != null);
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
              scopes: _scopes,
              activity: _activity,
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
        // Not a lazy list: some forty rows, and a refused Save has to find
        // the field it speaks of wherever the list stands.
        child: SingleChildScrollView(
          key: const ValueKey('role-edit-list'),
          controller: _scroll,
          padding: const EdgeInsets.only(top: 16, bottom: 24),
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
            for (final MapEntry(key: group, value: members)
                in permissionGroups.entries)
              if (members.any(_shown)) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(
                  permissionGroupLabel(l10n, group),
                  key: ValueKey('perm-group-${group.name}'),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.outline,
                  ),
                ),
              ),
              for (final permission in members.where(_shown)) ...[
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
                  key: _discountField,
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
              // WHOSE LINES of the activity log (app 2.0.4): the owner gives
              // a manager one counter, an accountant everything.
              if (permission == Permission.viewActivityLog &&
                  !_isOwner &&
                  _permissions.contains(Permission.viewActivityLog))
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: _ActivityScopeField(
                    value: _activity,
                    onChanged: _saving
                        ? null
                        : (scope) => setState(() => _activity = scope),
                  ),
                ),
              ],
            ],
            // WHAT THE ROLE SEES in the lists (app 1.4.5). The Owner sees
            // everything: nothing to choose.
            if (!_isOwner) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                child: Text(
                  l10n.prmScopeTitle,
                  key: const ValueKey('role-scopes-title'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Text(
                  l10n.prmScopeHint,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              for (final area in ScopeArea.values)
                // The places of the stock (app 2.0.2): only in a shop that
                // has several.
                if (area != ScopeArea.stock ||
                    featureOn(Feature.multiLocation))
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: scopeAreaLabel(l10n, area),
                    ),
                    child: DropdownButton<DataScope>(
                      key: ValueKey('scope-${area.wire}'),
                      value: area.choices.contains(_scopes[area])
                          ? _scopes[area]
                          : DataScope.all,
                      isExpanded: true,
                      isDense: true,
                      underline: const SizedBox.shrink(),
                      items: [
                        for (final scope in area.choices)
                          DropdownMenuItem(
                            key: ValueKey('scope-${area.wire}-${scope.wire}'),
                            value: scope,
                            child: Text(
                              dataScopeLabel(l10n, scope),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: _saving
                          ? null
                          : (scope) => setState(() {
                                if (scope != null) _scopes[area] = scope;
                              }),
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
      ),
    );
  }
}

/// What a role can be given of the activity log: everything, their own, one
/// device, one user — with their names.
final _activityScopesProvider =
    FutureProvider.autoDispose<List<(ActivityScope, String)>>((ref) async {
  final l10n = lookupAppLocalizations(ref.watch(appLocaleProvider));
  final devices = await ref.watch(shopDevicesProvider.future);
  final repository = ref.watch(activityRepositoryProvider);
  return [
    (ActivityScope.all, l10n.actScopeAll),
    (ActivityScope.own, l10n.actScopeOwn),
    if (devices.length > 1)
      for (final device in devices)
        (
          ActivityScope.device(device.deviceNo),
          l10n.actScopeDevice(reportDeviceLabel(l10n, device)),
        ),
    for (final user in await ref.watch(userRepositoryProvider).users())
      if (await repository.scopeOfUser(user.id!) case final scope?)
        (scope, l10n.actScopeUser(user.name)),
  ];
});

class _ActivityScopeField extends ConsumerWidget {
  const _ActivityScopeField({required this.value, required this.onChanged});

  final ActivityScope value;
  final ValueChanged<ActivityScope>? onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final choices = [
      ...ref.watch(_activityScopesProvider).value ??
          [(ActivityScope.all, l10n.actScopeAll)],
    ];
    // A user or a device that is gone: still what the role has.
    if (!choices.any((choice) => choice.$1 == value)) {
      choices.add((
        value,
        value.deviceNo != null
            ? l10n.actScopeDevice(l10n.syncDeviceNo(value.deviceNo!))
            : l10n.actScopeUser('…'),
      ));
    }
    return InputDecorator(
      decoration: InputDecoration(labelText: l10n.actScopeLabel),
      child: DropdownButton<ActivityScope>(
        key: const ValueKey('role-activity-scope'),
        value: value,
        isExpanded: true,
        isDense: true,
        underline: const SizedBox.shrink(),
        items: [
          for (final (scope, label) in choices)
            DropdownMenuItem(
              key: ValueKey('role-activity-${scope.wire}'),
              value: scope,
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: onChanged == null
            ? null
            : (scope) {
                if (scope != null) onChanged!(scope);
              },
      ),
    );
  }
}
