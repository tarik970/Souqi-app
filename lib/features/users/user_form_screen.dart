import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/widgets/hub_only_notice.dart';
import '../../core/logging/error_log.dart';
import '../../core/providers.dart';
import '../../core/security/pin_hash.dart';
import '../../data/repositories/user_repository.dart';
import '../../domain/models/permission.dart';
import '../../l10n/generated/app_localizations.dart';
import 'permission_labels.dart';
import 'user_session.dart';
import 'users_providers.dart';

/// How the user form was left when something was written.
enum UserFormResult { saved, removed }

/// Digits only — Western, Arabic-Indic or Persian.
final _pinDigits = FilteringTextInputFormatter.allow(RegExp('[0-9٠-٩۰-۹]'));

class _PinInput extends StatelessWidget {
  const _PinInput({
    super.key,
    required this.controller,
    required this.label,
    this.errorText,
    this.enabled = true,
    this.focusNode,
    this.autofocus = false,
    this.textInputAction,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final String? errorText;
  final bool enabled;
  final FocusNode? focusNode;
  final bool autofocus;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        enabled: enabled,
        obscureText: true,
        enableSuggestions: false,
        autocorrect: false,
        keyboardType: TextInputType.number,
        textInputAction: textInputAction,
        textDirection: TextDirection.ltr,
        maxLength: pinMaxLength,
        inputFormatters: [_pinDigits],
        onSubmitted: onSubmitted,
        decoration: InputDecoration(
          labelText: label,
          errorText: errorText,
          errorMaxLines: 3,
          counterText: '',
        ),
      );
}

/// A user: new ([user] null) or one that exists.
///
/// - NEW: name, role, a PIN typed twice (4 to 6 digits — hashed with a salt
///   by the repository, never kept as typed), colour and letters.
/// - EXISTING: the same without the PIN — a new one is given with "New
///   PIN" — plus "Can sign in" and "Remove user".
/// - THE PRIMARY OWNER: only the name, colour and letters change. Role,
///   "Can sign in" and removal are locked, and there is no PIN to give
///   here: the Owner's PIN is the shop's (Settings → Security).
///
/// Pops a [UserFormResult] when something was written.
class UserFormScreen extends ConsumerStatefulWidget {
  const UserFormScreen({super.key, this.user});

  final AppUser? user;

  @override
  ConsumerState<UserFormScreen> createState() => _UserFormScreenState();
}

class _UserFormScreenState extends ConsumerState<UserFormScreen> {
  late final _name = TextEditingController(text: widget.user?.name ?? '');
  late final _initials =
      TextEditingController(text: widget.user?.initials ?? '');
  final _pin = TextEditingController();
  final _pinAgain = TextEditingController();
  final _pinFocus = FocusNode();
  final _pinAgainFocus = FocusNode();

  late int? _roleId = widget.user?.roleId;
  late int? _color = widget.user?.color;
  late bool _active = widget.user?.isActive ?? true;

  String? _nameError;
  String? _pinError;
  String? _pinAgainError;
  String? _roleError;
  bool _saving = false;

  bool get _isNew => widget.user == null;
  bool get _isPrimary => widget.user?.isPrimary ?? false;

  @override
  void dispose() {
    _name.dispose();
    _initials.dispose();
    _pin.dispose();
    _pinAgain.dispose();
    _pinFocus.dispose();
    _pinAgainFocus.dispose();
    super.dispose();
  }

  void _say(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  /// Whether [widget.user] is the one who is signed in to a multi-user shop:
  /// nobody stops or removes themselves (they would be standing in a screen
  /// they may no longer be in).
  bool get _isSelf {
    final session = ref.read(userSessionProvider);
    return session.multiUser &&
        widget.user != null &&
        session.currentId == widget.user!.id;
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = AppLocalizations.of(context);
    final name = _name.text.trim();
    final roleId = _roleId;
    String? nameError;
    String? pinError;
    String? pinAgainError;
    String? roleError;
    if (name.isEmpty) nameError = l10n.fieldRequired;
    if (roleId == null) roleError = l10n.fieldRequired;
    if (_isNew) {
      if (!isValidPin(_pin.text)) {
        pinError = l10n.pinInvalid;
      } else if (normalizePin(_pinAgain.text) != normalizePin(_pin.text)) {
        pinAgainError = l10n.pinMismatch;
      }
    }
    if (!_isNew && !_active && widget.user!.isActive && _isSelf) {
      _say(l10n.userFormSelf);
      return;
    }
    if (nameError != null ||
        pinError != null ||
        pinAgainError != null ||
        roleError != null) {
      setState(() {
        _nameError = nameError;
        _pinError = pinError;
        _pinAgainError = pinAgainError;
        _roleError = roleError;
      });
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final navigator = Navigator.of(context);
    final users = container.read(userRepositoryProvider);
    setState(() {
      _saving = true;
      _nameError = _pinError = _pinAgainError = _roleError = null;
    });
    try {
      final user = widget.user;
      if (user == null) {
        await users.createUser(
          name: name,
          roleId: roleId!,
          pin: _pin.text,
          color: _color,
          initials: _initials.text,
        );
      } else {
        await users.updateUser(
          user.id!,
          name: name,
          roleId: roleId!,
          color: _color,
          initials: _initials.text,
        );
        if (!user.isPrimary && _active != user.isActive) {
          await users.setActive(user.id!, _active);
        }
      }
      await refreshUsers(container);
      if (navigator.mounted) navigator.pop(UserFormResult.saved);
    } on DuplicateUserNameException {
      if (mounted) setState(() => _nameError = l10n.userFormNameTaken);
    } on OwnerProtectedException {
      if (mounted) _say(l10n.userFormOwnerLocked);
    } on Object catch (error, stack) {
      reportError(error, stack, context: 'save user');
      if (mounted) _say('$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _newPin() async {
    final l10n = AppLocalizations.of(context);
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => UserPinDialog(user: widget.user!),
    );
    if (saved == true && mounted) _say(l10n.pinSaved);
  }

  Future<void> _remove() async {
    final l10n = AppLocalizations.of(context);
    final user = widget.user!;
    if (_isSelf) {
      _say(l10n.userFormSelf);
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final navigator = Navigator.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('user-remove-dialog'),
        scrollable: true,
        title: Text(l10n.userFormRemoveTitle(user.name)),
        content: Text(l10n.userFormRemoveMessage),
        actions: [
          TextButton(
            key: const ValueKey('user-remove-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey('user-remove-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.userFormRemove),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await container.read(userRepositoryProvider).remove(user.id!);
      await refreshUsers(container);
      if (navigator.mounted) navigator.pop(UserFormResult.removed);
    } on OwnerProtectedException {
      if (mounted) _say(l10n.userFormOwnerLocked);
    } on Object catch (error, stack) {
      reportError(error, stack, context: 'remove user');
      if (mounted) _say('$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final session = ref.watch(userSessionProvider);
    final allRoles = ref.watch(rolesListProvider).value ?? const <Role>[];
    // The roles on offer: the ones in use — and the Owner role only from an
    // Owner's hand. The role the user has is always there.
    final roles = [
      for (final role in allRoles)
        if (role.id == _roleId ||
            (role.isActive && (!role.isOwner || session.isOwner)))
          role,
    ];
    final roleKnown = roles.any((r) => r.id == _roleId);
    final palette = [
      ...userTileColors,
      if (_color != null && !userTileColors.contains(_color)) _color!,
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? l10n.userFormNew : l10n.userFormEdit),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          // On a client of a shop: read-only, under the banner, and without
          // Save, "New PIN" or "Remove" — users come from the main device.
          children: hubOnlyChildren([
            TextField(
              key: const ValueKey('user-form-name'),
              controller: _name,
              enabled: !_saving,
              autofocus: _isNew && !DeviceGate.isClient,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: l10n.userFormName,
                errorText: _nameError,
                errorMaxLines: 3,
              ),
            ),
            const SizedBox(height: 12),
            InputDecorator(
              decoration: InputDecoration(
                labelText: l10n.userFormRole,
                errorText: _roleError,
                enabled: !_isPrimary,
              ),
              child: DropdownButton<int>(
                key: const ValueKey('user-form-role'),
                value: roleKnown ? _roleId : null,
                isExpanded: true,
                isDense: true,
                underline: const SizedBox.shrink(),
                items: [
                  for (final role in roles)
                    DropdownMenuItem(
                      value: role.id,
                      child: Text(
                        roleLabel(l10n, role),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                // The primary owner keeps the Owner role.
                onChanged: _isPrimary || _saving
                    ? null
                    : (value) => setState(() {
                          _roleId = value;
                          _roleError = null;
                        }),
              ),
            ),
            if (_isPrimary) ...[
              const SizedBox(height: 8),
              Text(
                '${l10n.userFormOwnerLocked} ${l10n.userFormOwnerPin}',
                key: const ValueKey('user-form-owner-note'),
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (_isNew) ...[
              const SizedBox(height: 12),
              _PinInput(
                key: const ValueKey('user-form-pin'),
                controller: _pin,
                focusNode: _pinFocus,
                label: l10n.pinNewLabel,
                errorText: _pinError,
                enabled: !_saving,
                textInputAction: TextInputAction.next,
                onSubmitted: (_) => _pinAgainFocus.requestFocus(),
              ),
              const SizedBox(height: 12),
              _PinInput(
                key: const ValueKey('user-form-pin-again'),
                controller: _pinAgain,
                focusNode: _pinAgainFocus,
                label: l10n.pinConfirmLabel,
                errorText: _pinAgainError,
                enabled: !_saving,
                textInputAction: TextInputAction.done,
              ),
            ],
            if (!_isNew && !_isPrimary) ...[
              const SizedBox(height: 4),
              SwitchListTile(
                key: const ValueKey('user-form-active'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.userFormActive),
                subtitle: Text(l10n.userFormActiveHint),
                value: _active,
                onChanged:
                    _saving ? null : (value) => setState(() => _active = value),
              ),
            ],
            const SizedBox(height: 12),
            Text(l10n.userFormColor, style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final (index, value) in palette.indexed)
                  InkWell(
                    key: ValueKey('user-form-color-$index'),
                    customBorder: const CircleBorder(),
                    onTap: _saving
                        ? null
                        : () => setState(() => _color = value),
                    child: CircleAvatar(
                      radius: 18,
                      backgroundColor: Color(value),
                      child: _color == value
                          ? const Icon(
                              Icons.check,
                              size: 20,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('user-form-initials'),
              controller: _initials,
              enabled: !_saving,
              maxLength: 2,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: l10n.userFormInitials,
                counterText: '',
              ),
            ),
            if (!DeviceGate.isClient) ...[
              const SizedBox(height: 20),
              FilledButton(
                key: const ValueKey('user-form-save'),
                onPressed: _saving ? null : _save,
                child: Text(l10n.save),
              ),
            ],
            if (!DeviceGate.isClient && !_isNew && !_isPrimary) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const ValueKey('user-form-new-pin'),
                onPressed: _saving ? null : _newPin,
                icon: const Icon(Icons.password),
                label: Text(l10n.userFormNewPin),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                key: const ValueKey('user-form-remove'),
                style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
                onPressed: _saving ? null : _remove,
                icon: const Icon(Icons.person_remove_outlined),
                label: Text(l10n.userFormRemove),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

/// A new PIN for [user], typed twice — given by someone who manages users
/// (a forgotten PIN is replaced, never shown). Clears the user's lock-out.
/// Pops `true` when it was saved.
class UserPinDialog extends ConsumerStatefulWidget {
  const UserPinDialog({super.key, required this.user});

  final AppUser user;

  @override
  ConsumerState<UserPinDialog> createState() => _UserPinDialogState();
}

class _UserPinDialogState extends ConsumerState<UserPinDialog> {
  final _pin = TextEditingController();
  final _again = TextEditingController();
  final _againFocus = FocusNode();
  String? _pinError;
  String? _againError;
  bool _saving = false;

  @override
  void dispose() {
    _pin.dispose();
    _again.dispose();
    _againFocus.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = AppLocalizations.of(context);
    final pin = _pin.text;
    if (!isValidPin(pin)) {
      setState(() {
        _pinError = l10n.pinInvalid;
        _againError = null;
      });
      return;
    }
    if (normalizePin(_again.text) != normalizePin(pin)) {
      setState(() {
        _pinError = null;
        _againError = l10n.pinMismatch;
      });
      return;
    }
    // Finishes even if the dialog is dismissed while the hash is computed.
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() {
      _saving = true;
      _pinError = null;
      _againError = null;
    });
    try {
      await container
          .read(userRepositoryProvider)
          .setPin(widget.user.id!, pin);
      await refreshUsers(container);
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (error, stack) {
      reportError(error, stack, context: 'set user pin');
      if (!mounted) return;
      setState(() {
        _saving = false;
        _pinError = '$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('user-pin-dialog'),
      scrollable: true,
      title: Text(l10n.userFormPinTitle(widget.user.name)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PinInput(
            key: const ValueKey('user-pin-new'),
            controller: _pin,
            label: l10n.pinNewLabel,
            errorText: _pinError,
            autofocus: true,
            enabled: !_saving,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _againFocus.requestFocus(),
          ),
          const SizedBox(height: 8),
          _PinInput(
            key: const ValueKey('user-pin-again'),
            controller: _again,
            focusNode: _againFocus,
            label: l10n.pinConfirmLabel,
            errorText: _againError,
            enabled: !_saving,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('user-pin-cancel'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('user-pin-save'),
          onPressed: _saving ? null : _save,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
